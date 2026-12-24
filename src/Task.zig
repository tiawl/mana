//! DAG node for the mana task scheduler.
//!
//! Each Task is a node in the dependency graph with
//! status, CSR adjacency ranges into a shared Graph, and a vtable for
//! request/custom/init implementations.
//!
//! Interactive Docker hijack sessions (`response_mode=hijack` with
//! `hijack_mode=session`) perform process-wide stdio I/O.  The Docker client
//! serialises those sessions so parallel workers do not interleave streams.
//! Graph authors should still prefer a single interactive task (or a clear
//! dependency chain) rather than many concurrent session tasks.
//!
//! Adjacency is stored in a single arena-backed CSR graph owned by the
//! Scheduler.  During the build context each task accumulates edges in
//! temporary lists; `seal` flattens them into contiguous arrays and drops
//! the per-task storage so the run context only walks index ranges.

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

// Shared CSR adjacency for the whole task graph.
// Owned by the Scheduler; tasks hold only index ranges into these arrays.
pub const Graph = struct {
    child_edges: []*Task = &.{},
    parent_edges: []*Task = &.{},
    // Parallel to `child_edges`: true when the edge is soft (`runsAfter`).
    child_is_soft: []bool = &.{},
};

ptr: *anyopaque,
vtable: *const VTable,
gpa: std.mem.Allocator,
io: std.Io,
// Task id (unsigned); also the key stored in Scheduler.tasks.
// Zero for the synthetic init root.
id: u32,

// CSR ranges into Graph (valid after seal).  child_end / parent_end exclusive.
child_begin: u32,
child_end: u32,
parent_begin: u32,
parent_end: u32,
graph: ?*const Graph,

// Temporary adjacency accumulated during the build context.
// Cleared and freed by `seal`; null after the graph is sealed.
build_children: ?std.ArrayList(*@This()),
build_parents: ?std.ArrayList(*@This()),
// Soft edges among build_children; O(1) membership via AutoHashMap.
build_soft: ?std.AutoHashMap(*@This(), void),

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
        .child_begin = 0,
        .child_end = 0,
        .parent_begin = 0,
        .parent_end = 0,
        .graph = null,
        .build_children = null,
        .build_parents = null,
        .build_soft = null,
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
    self.child_begin = 0;
    self.child_end = 0;
    self.parent_begin = 0;
    self.parent_end = 0;
    self.graph = null;
    self.build_children = std.ArrayList(*@This()).empty;
    self.build_parents = std.ArrayList(*@This()).empty;
    self.build_soft = std.AutoHashMap(*@This(), void).init(gpa);
}

pub fn deinit(self: *@This()) void {
    self.vtable.deinit_fn(self.ptr);
    self.clearBuildStorage();
}

fn clearBuildStorage(self: *@This()) void {
    if (self.build_children) |*list| {
        list.deinit(self.gpa);
        self.build_children = null;
    }
    if (self.build_parents) |*list| {
        list.deinit(self.gpa);
        self.build_parents = null;
    }
    if (self.build_soft) |*map| {
        map.deinit();
        self.build_soft = null;
    }
}

// Record that `self` depends on `child` (i.e. child must finish before
// self may run).  Edges are stored in both directions so that a finishing
// child can notify each of its parents.
// Only valid during the build context (before seal).
pub fn dependsOn(self: *@This(), child: *@This()) void {
    const children = if (self.build_children) |*list| list else {
        report.fatal(error.GraphAlreadySealed, "dependsOn called after the graph was sealed", .{});
    };
    const parents = if (child.build_parents) |*list| list else {
        report.fatal(error.GraphAlreadySealed, "dependsOn called after the graph was sealed", .{});
    };
    children.append(self.gpa, child) catch |err| report.fatal(err, "Occured when appending child dependency", .{});
    parents.append(child.gpa, self) catch |err| report.fatal(err, "Occured when appending parent dependency", .{});
}

// Soft edge: same ordering as dependsOn, but an unsuccessful child does
// not cause this task to be skipped.
// Only valid during the build context (before seal).
pub fn runsAfter(self: *@This(), child: *@This()) void {
    self.dependsOn(child);
    const soft = if (self.build_soft) |*map| map else {
        report.fatal(error.GraphAlreadySealed, "runsAfter called after the graph was sealed", .{});
    };
    soft.put(child, {}) catch |err| report.fatal(err, "Occured when recording soft dependency", .{});
}

fn isSoftDep(self: *const @This(), child: *const @This()) bool {
    // After seal, soft flags live in the CSR graph parallel to child_edges.
    if (self.graph) |g| {
        var i = self.child_begin;
        while (i < self.child_end) : (i += 1) {
            if (g.child_edges[i] == child) return g.child_is_soft[i];
        }
        return false;
    }
    // Build context (should not be needed at runtime).
    if (self.build_soft) |map| {
        return map.contains(@constCast(child));
    }
    return false;
}

fn childCount(self: *const @This()) usize {
    if (self.graph != null) return self.child_end - self.child_begin;
    if (self.build_children) |list| return list.items.len;
    return 0;
}

fn forEachChild(self: *const @This(), comptime Ctx: type, context: Ctx, comptime f: *const fn (Ctx, *Task) bool) void {
    if (self.graph) |g| {
        var i = self.child_begin;
        while (i < self.child_end) : (i += 1) {
            if (!f(context, g.child_edges[i])) return;
        }
        return;
    }
    if (self.build_children) |list| {
        for (list.items) |child| {
            if (!f(context, child)) return;
        }
    }
}

fn forEachParent(self: *const @This(), comptime Ctx: type, context: Ctx, comptime f: *const fn (Ctx, *Task) void) void {
    if (self.graph) |g| {
        var i = self.parent_begin;
        while (i < self.parent_end) : (i += 1) {
            f(context, g.parent_edges[i]);
        }
        return;
    }
    if (self.build_parents) |list| {
        for (list.items) |parent| f(context, parent);
    }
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

    const Ctx = struct {
        colour: *std.AutoHashMap(*const Task, Colour),
        ok: bool,
        fn visit(ctx: *@This(), child: *Task) bool {
            if (!child.isAcyclicInner(ctx.colour)) {
                ctx.ok = false;
                return false;
            }
            return true;
        }
    };
    var ctx: Ctx = .{ .colour = colour, .ok = true };
    self.forEachChild(*Ctx, &ctx, Ctx.visit);
    if (!ctx.ok) return false;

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

    self.pending = .init(self.childCount());
    self.ready = .unset;
    armed.append(self.gpa, self) catch |err| report.fatal(err, "Occured when collecting armed tasks for spawn", .{});

    const Ctx = struct {
        armed: *std.ArrayList(*Task),
        fn visit(ctx: *@This(), child: *Task) bool {
            child.arm(ctx.armed);
            return true;
        }
    };
    var ctx: Ctx = .{ .armed = armed };
    self.forEachChild(*Ctx, &ctx, Ctx.visit);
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
        if (self.graph) |g| {
            var i = self.child_begin;
            while (i < self.child_end) : (i += 1) {
                const child = g.child_edges[i];
                const child_status = child.status.load(.acquire);
                if (!child_status.isUnsuccessful()) continue;
                if (g.child_is_soft[i]) continue;
                skip = true;
                break;
            }
        } else {
            // Fallback if somehow unsealed (should not happen at run time).
            const Ctx = struct {
                self_task: *const Task,
                skip: bool,
                fn visit(ctx: *@This(), child: *Task) bool {
                    const child_status = child.status.load(.acquire);
                    if (!child_status.isUnsuccessful()) return true;
                    if (ctx.self_task.isSoftDep(child)) return true;
                    ctx.skip = true;
                    return false;
                }
            };
            var ctx: Ctx = .{ .self_task = self, .skip = false };
            self.forEachChild(*Ctx, &ctx, Ctx.visit);
            skip = ctx.skip;
        }
    }

    self.status.store(.running, .release);
    const outcome: Status = if (skip) blk: {
        report.warn(error.TaskSkippedDueToDependency, "Task skipped because a hard dependency was unsuccessful", .{});
        break :blk .skipped;
    } else self.vtable.run_fn(self.ptr, self);
    self.status.store(outcome, .release);
    self.finished.store(true, .release);

    const ParentCtx = struct {
        io: std.Io,
        fn notify(_: *@This(), parent: *Task) void {
            // fetchSub returns the previous value; when it was 1 we are the last child.
            if (parent.pending.fetchSub(1, .acq_rel) == 1) parent.ready.set(parent.io);
        }
    };
    var pctx: ParentCtx = .{ .io = self.io };
    self.forEachParent(*ParentCtx, &pctx, ParentCtx.notify);
}

// Flatten this task's build-time adjacency into the shared CSR buffers.
// Writes the index ranges on `self` and appends edges/flags into the
// provided ArrayLists.  Call once per task, then install the final
// slices on every task via `installGraph`.
pub fn appendToCsr(self: *@This(), child_edges: *std.ArrayList(*Task), parent_edges: *std.ArrayList(*Task), child_is_soft: *std.ArrayList(bool)) void {
    const children = if (self.build_children) |*list| list else {
        report.fatal(error.GraphAlreadySealed, "appendToCsr called without build storage", .{});
    };
    const parents = if (self.build_parents) |*list| list else {
        report.fatal(error.GraphAlreadySealed, "appendToCsr called without build storage", .{});
    };
    const soft = if (self.build_soft) |*map| map else {
        report.fatal(error.GraphAlreadySealed, "appendToCsr called without build storage", .{});
    };

    self.child_begin = @intCast(child_edges.items.len);
    for (children.items) |child| {
        child_edges.append(self.gpa, child) catch |err|
            report.fatal(err, "Occured when flattening child edge into CSR", .{});
        child_is_soft.append(self.gpa, soft.contains(child)) catch |err|
            report.fatal(err, "Occured when flattening soft flag into CSR", .{});
    }
    self.child_end = @intCast(child_edges.items.len);

    self.parent_begin = @intCast(parent_edges.items.len);
    for (parents.items) |parent| {
        parent_edges.append(self.gpa, parent) catch |err|
            report.fatal(err, "Occured when flattening parent edge into CSR", .{});
    }
    self.parent_end = @intCast(parent_edges.items.len);

    self.clearBuildStorage();
}

// Point this task at the sealed shared graph (ranges already set by appendToCsr).
pub fn installGraph(self: *@This(), graph: *const Graph) void {
    self.graph = graph;
}
