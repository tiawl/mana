//! DAG node for the mana task scheduler.
//!
//! Each Task is a node in the dependency graph with
//! status, children/parents, and a vtable for request/custom/init implementations.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const client = @import("docker");

const Task = @This();

// Terminal and intermediate outcomes for a task node.
// `skipped` means a hard dependency failed/skipped so this body was not run.
pub const Status = enum(u8) {
    pending,
    running,
    ok,
    failed,
    skipped,

    pub fn isTerminal(self: @This()) bool {
        return switch (self) {
            .ok, .failed, .skipped => true,
            .pending, .running => false,
        };
    }

    pub fn isUnsuccessful(self: @This()) bool {
        return switch (self) {
            .failed, .skipped => true,
            else => false,
        };
    }
};

const VTable = struct {
    deinit_fn: *const fn (*anyopaque) void,
    run_fn: *const fn (*anyopaque, *Task) Status,
    get_output_ref_fn: *const fn (*const anyopaque) ?*json.Ref,
};

// White = unseen, Grey = on the current DFS path, Black = fully explored.
// Single map replaces the previous pair of HashMaps for cycle detection.
const Colour = enum(u8) { white, grey, black };

ptr: *anyopaque,
vtable: *const VTable,
gpa: std.mem.Allocator,
io: std.Io,
// Task id (unsigned); also the key stored in Scheduler.tasks.
// Zero for the synthetic init root.
id: u32,
children: std.ArrayList(*@This()),
parents: std.ArrayList(*@This()),
// Soft dependency edges: unsuccessful children listed here do not force skip.
soft_deps: std.ArrayList(*@This()),
pending: std.atomic.Value(usize),
ready: std.Io.Event,
spawned: std.atomic.Value(bool),
finished: std.atomic.Value(bool),
status: std.atomic.Value(Status),
// Static @errorName string set before status is stored as .failed.
fail_error: ?[:0]const u8,

pub fn implement(comptime T: type, impl: *T) @This() {
    return .{
        .ptr = impl,
        .vtable = &.{
            .deinit_fn = T.deinit,
            .run_fn = T.run,
            .get_output_ref_fn = T.getOutputRef,
        },
        .gpa = undefined,
        .io = undefined,
        .id = 0,
        .children = .empty,
        .parents = .empty,
        .soft_deps = .empty,
        .pending = undefined,
        .ready = undefined,
        .spawned = undefined,
        .finished = undefined,
        .status = undefined,
        .fail_error = null,
    };
}

pub fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, id: u32) void {
    self.gpa = gpa;
    self.io = io;
    self.id = id;
    self.spawned = .init(false);
    self.finished = .init(false);
    self.status = .init(.pending);
    self.fail_error = null;
    // Safe defaults until `arm` sets the real child count.  Prevents a
    // finishing child from `fetchSub`-ing an undefined pending counter if
    // it ever races ahead of arm (arm still runs before any schedule).
    self.pending = .init(0);
    self.ready = .unset;
}

pub fn deinit(self: *@This()) void {
    self.vtable.deinit_fn(self.ptr);
    self.children.deinit(self.gpa);
    self.parents.deinit(self.gpa);
    self.soft_deps.deinit(self.gpa);
}

// Record that `self` depends on `child` (i.e. child must finish before
// self may run).  Edges are stored in both directions so that a finishing
// child can notify each of its parents.
pub fn dependsOn(self: *@This(), child: *@This()) void {
    self.children.append(self.gpa, child) catch |err| report.fatal(err, "Occured when appending child dependency", .{});
    child.parents.append(self.gpa, self) catch |err| report.fatal(err, "Occured when appending parent dependency", .{});
}

// Soft edge: same ordering as dependsOn, but an unsuccessful child does
// not cause this task to be skipped.
pub fn runsAfter(self: *@This(), child: *@This()) void {
    self.dependsOn(child);
    self.soft_deps.append(self.gpa, child) catch |err| report.fatal(err, "Occured when appending soft dependency", .{});
}

fn isSoftDep(self: *const @This(), child: *const @This()) bool {
    for (self.soft_deps.items) |s| {
        if (s == child) return true;
    }
    return false;
}

// Shared refcounted document produced by this task, if any.
// Callers that need the value tree use `ref.get()`; callers that hand the
// document to Lua should use `json.pushRef` so the tree is not deep-copied.
pub fn getOutputRef(self: *const @This()) ?*json.Ref {
    return self.vtable.get_output_ref_fn(self.ptr);
}

// White/grey/black DFS cycle detection over the children edges using a
// single colour map (was two HashMaps).  Grey = recursion stack; a
// back-edge into grey means a cycle.  Black nodes are fully explored.
pub fn isAcyclic(self: *@This()) bool {
    var colour = std.AutoHashMap(*const @This(), Colour).init(self.gpa);
    defer colour.deinit();
    return self.isAcyclicInner(&colour);
}

fn isAcyclicInner(self: *@This(), colour: *std.AutoHashMap(*const @This(), Colour)) bool {
    if (colour.get(self)) |c| switch (c) {
        .grey => return false, // back-edge -> cycle
        .black => return true,
        .white => unreachable,
    };

    colour.put(self, .grey) catch |err| report.fatal(err, "Occured when marking task grey during cycle detection", .{});

    for (self.children.items) |child| {
        if (!child.isAcyclicInner(colour)) return false;
    }

    colour.put(self, .black) catch |err| report.fatal(err, "Occured when marking task black during cycle detection", .{});
    return true;
}

// Recursively enqueue this task and all of its descendants into the
// I/O group.  An atomic CAS on `spawned` makes the walk idempotent when
// the same node is reached through multiple parents - no per-task mutex.
//
// Two phases are required for correctness under concurrency:
//   1. Arm every reachable node (`pending` + `ready`) before any run body
//      is scheduled.  Otherwise a leaf can finish and `fetchSub` a parent's
//      still-undefined `pending`, losing the notification; the parent then
//      arms with a stale count and waits forever.
//   2. Schedule run bodies only after the full subgraph is armed.
//
// `pending` is the number of children that must finish before this task may
// run; `ready` is signalled by the last finishing child.
pub fn spawn(self: *@This(), group: *std.Io.Group) void {
    var armed: std.ArrayList(*@This()) = .empty;
    defer armed.deinit(self.gpa);
    self.arm(&armed);
    for (armed.items) |node| {
        group.async(node.io, @This().run, .{ node, group });
    }
}

// Phase 1: initialise pending/ready for this node and every descendant.
// Collects nodes in visit order so the caller can schedule them after the
// whole subgraph is armed.
fn arm(self: *@This(), armed: *std.ArrayList(*@This())) void {
    // Only the first arriver arms; diamond DAGs are visited once.
    if (self.spawned.cmpxchgStrong(false, true, .acq_rel, .acquire) != null) return;

    self.pending = .init(self.children.items.len);
    self.ready = .unset;
    armed.append(self.gpa, self) catch |err| report.fatal(err, "Occured when collecting armed tasks for spawn", .{});

    for (self.children.items) |child| child.arm(armed);
}

// Wait until every child has reached a terminal status, then either skip
// (if any hard dependency failed/skipped) or execute the concrete task body.
// Always notify parents so the DAG cannot deadlock.
//
// Memory ordering:
//   - acquire load on `pending` / wait on `ready` synchronises with the
//     acq_rel fetchSub performed by finishing children;
//   - release store on `finished` (after status is set) makes status and
//     output visible to any later reader that does an acquire load on
//     `finished` or `status`.
// When a child's fetchSub brings a parent's counter to zero, that
// parent is woken via `ready.set`.
//
// Siblings are never cancelled on task failure: independent branches keep
// running so the final aggregation can report every failure.
fn run(self: *@This(), group: *std.Io.Group) void {
    // Loop: a child may finish (and `ready.set`) between the pending load
    // and `wait`.  Re-check pending after every wake so a lost/edge-triggered
    // wakeup cannot leave this task blocked forever.
    //
    // `std.Io.Event` is sticky: `wait` returns while the event remains `.is_set`.
    // Without `reset`, a subsequent iteration would see `.is_set` and return
    // immediately, spinning forever if `pending` is still > 0.
    while (self.pending.load(.acquire) > 0) {
        self.ready.wait(self.io) catch |err| {
            group.cancel(self.io);
            switch (err) {
                error.Canceled => report.fatal(err, "Occured while event waits", .{}),
            }
        };
        self.ready.reset();
    }

    // Status-aware gate: an unsuccessful dependency skips this task body
    // unless the edge is soft (`taskRunsAfter`).
    // Skipped tasks still count as terminal for their parents.
    // The synthetic init root (id == 0) always runs its no-op body so it
    // stays `.ok`; only real tasks are skipped.
    var skip = false;
    if (self.id != 0) {
        for (self.children.items) |child| {
            const child_status = child.status.load(.acquire);
            if (!child_status.isUnsuccessful()) continue;
            if (self.isSoftDep(child)) continue;
            skip = true;
            break;
        }
    }

    self.status.store(.running, .release);
    const outcome: Status = if (skip) blk: {
        report.warn(error.TaskSkippedDueToDependency, "Task skipped because a hard dependency was unsuccessful", .{});
        break :blk .skipped;
    } else self.vtable.run_fn(self.ptr, self);
    self.status.store(outcome, .release);
    self.finished.store(true, .release);

    for (self.parents.items) |parent| {
        if (parent.pending.fetchSub(1, .acq_rel) == 1) parent.ready.set(self.io);
    }
}
