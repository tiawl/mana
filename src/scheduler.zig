//! Task scheduler and dependency-graph orchestrator.
//!
//! Owns the directed acyclic graph of tasks (request, custom, and the
//! synthetic init task).  Tasks run concurrently via `std.Io.Group`; a
//! parent is released only after all of its children have finished.  The
//! module exposes a thin public API used by the scripting layer to register
//! tasks and declare dependencies during the build context, then executes
//! the graph in the run context.
//!
//! Task failure isolation:
//! - Each task ends in one of: ok, failed, skipped.
//! - Recoverable failures (script errors, selected Docker/network errors)
//!   mark the task failed, store the error id on the node, report via
//!   `report.fail` (no process exit), and let independent siblings continue.
//! - Dependents of a failed or skipped task are themselves skipped (still
//!   spawned, but their body is not run), unless the edge was declared soft
//!   with `taskRunsAfter`.
//! - Custom tasks inspect dependency outcomes via `Task.output` / `Task.status`
//!   / `Task.error_id` on the Task userdata they closed over (or received in
//!   build_data).  By the time a custom task body runs, every dependency has
//!   reached a terminal status.
//! - After the whole group finishes, statuses are aggregated into a single
//!   process exit code (`report.ExitCode`) with a per-task summary.  The
//!   user Lua `report` callback may intercept printing and claim termination.
//!
//! Performance notes (task model):
//! - Spawn idempotency uses an atomic CAS on `spawned` (no per-task mutex).
//! - Cycle detection uses a single colour map instead of two HashMaps.
//! - Custom-task dependency tables are pre-sized from the child count.
//! - Task outputs are shared via refcounted `json.Ref` / lazy `View` userdata;
//!   avoid materialising large trees into Lua unless the script needs them.
//! - Custom tasks borrow a coroutine from a fixed-size Lua thread pool instead
//!   of allocating one `newThread()` per task; threads are reset with
//!   `closeThread` and returned to the free list after each run.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const client = @import("docker");

var singleton: Scheduler = undefined;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    singleton.init(gpa, io, environ, pool_size);
}

pub fn deinit() void {
    singleton.deinit();
}

// Must be called once the main Lua VM exists (after `zlua.Lua.init` + `openLibs`).
// Pre-creates `pool_size` coroutines anchored in the registry so custom tasks
// can borrow them instead of allocating one thread per task.
pub fn initLuaPool(main_vm: *zlua.Lua, pool_size: usize) void {
    singleton.initLuaPool(main_vm, pool_size);
}

pub fn taskDependsOn(child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskDependsOn(child_id, parent_id);
}

// Soft dependency: child still waits for parent, but a failed/skipped parent
// does not force the child to be skipped.  The child body runs and can inspect
// statuses[parent].status / .error_id.
pub fn taskRunsAfter(child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskRunsAfter(child_id, parent_id);
}

// Takes ownership of `input_ref` (one retain held by the task).
pub fn newRequestTask(id: u32, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
    try singleton.newRequestTask(id, input_ref);
}

pub fn newCustomTask(id: u32, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
    try singleton.newCustomTask(id, func_ref, build_data_ref);
}

// Look up a registered task node by id.  Used by the scripting layer to
// back `Task.output` / `Task.status` / `Task.error_id` on Lua userdata.
pub fn getTask(id: u32) ?*Task {
    return singleton.tasks.get(id);
}

// Run the task graph and return the aggregated process exit code.
// Callers (script / main) should pass this to `report.exit` so a future Lua
// report callback can intercept termination in one place.
pub fn run() report.ExitCode {
    return singleton.run();
}

// Forward Docker client errors to the caller.  Classification into
// task-failed vs process-fatal happens at the call site (RequestTask or
// the run-context Lua helpers) so recoverable failures can be isolated.
pub fn sendRequestValue(input: *std.json.Value) client.SendRequestValueError!std.json.Value {
    return client.sendRequestValue(input);
}

// Classify a `SendRequestValueError` as task-scoped (recoverable) or
// process-fatal (allocator / cancellation).  Shared by RequestTask and the
// run-context Lua helpers so a future report callback can key off the same
// distinction.
pub fn isTaskScopedRequestError(err: client.SendRequestValueError) bool {
    return switch (err) {
        error.OutOfMemory => false,
        error.Canceled => false,
        else => true,
    };
}

// User-defined task that runs an arbitrary Lua function on a pooled coroutine.
// The function receives a `run` instance and a table of *dependency* task
// outputs (not every finished task in the graph); its return value becomes
// this task's JSON output (refcounted).
//
// Coroutines are borrowed from `Scheduler.lua_pool` for the duration of run()
// and reset with `closeThread` before being returned.  They share the main
// VM's globals (standard libraries already opened) - `openLibs` is not called
// again.
const CustomTask = struct {
    gpa: std.mem.Allocator,
    id: u32,
    func_ref: i32,
    build_data_ref: i32,
    // Owning DAG node; `children` are the tasks that must finish before this
    // one runs (i.e. the only outputs the Lua function should see).
    node: *Task,
    output: ?*json.Ref,

    pub fn task(self: *@This(), gpa: std.mem.Allocator, id: u32, func_ref: i32, build_data_ref: i32) std.mem.Allocator.Error!Task {
        self.gpa = gpa;
        self.id = id;
        self.func_ref = func_ref;
        self.build_data_ref = build_data_ref;
        self.node = undefined; // set by newCustomTask once the Task wrapper exists
        self.output = null;
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(ptr));
        if (self.output) |out| out.release();
    }

    pub fn run(ptr: *anyopaque) Task.Status {
        var self: *@This() = @ptrCast(@alignCast(ptr));

        // Borrow a pooled coroutine for this run; always return it.
        const thread = singleton.lua_pool.acquire();
        defer singleton.lua_pool.release(thread);

        const RETURNED_VALUE = -1;

        _ = thread.getIndexRaw(zlua.registry_index, self.func_ref);

        // Run instance (arg 1).  Dependency results are read from Task userdata
        // the script closed over (`dep.output` / `dep.status` / `dep.error_id`);
        // by the time this body runs every dependency has finished.
        thread.newTable();
        const run_instance = thread.getTop();
        _ = thread.getGlobal("run");
        thread.setMetatable(run_instance);

        // build_data (arg 2): optional immutable value from declaration time.
        if (self.build_data_ref != zlua.ref_nil) {
            _ = thread.getIndexRaw(zlua.registry_index, self.build_data_ref);
        } else thread.pushNil();

        // Args: run_instance, build_data.
        const TOP_OF_STACK = -1;
        const resume_status, const nresults = thread.resumeThread(null, 2) catch |err| {
            var msg: [:0]const u8 = "Unknown error";
            var lua_err: ?*report.LuaError = null;
            if (thread.getTop() > 0) {
                if (thread.typeOf(TOP_OF_STACK) == .userdata) {
                    lua_err = thread.toUserdata(report.LuaError, TOP_OF_STACK) catch null;
                } else msg = thread.toString(TOP_OF_STACK) catch msg;
            }
            thread.pop(1);
            // Structured LuaError from report.lua.err: report without exiting so
            // the task can be marked failed and siblings can continue.
            if (lua_err) |l| {
                self.node.fail_error = @errorName(l.id);
                l.consume();
                return .failed;
            }
            switch (err) {
                error.LuaRuntime => {
                    self.node.fail_error = @errorName(error.RunContextLuaResumeThread);
                    report.fail(error.RunContextLuaResumeThread, "Occured when running custom task", .{ .msg = msg, .err = @errorName(err) });
                    return .failed;
                },
                // Non-runtime resume failures are internal invariants.
                else => report.fatal(err, "Occured when running custom task", .{ .msg = msg }),
            }
        };
        if (resume_status != .ok) report.fatal(error.RunContextYield, "The thread running the custom task yields", .{});

        // fromLuaToRef retains a root View (passthrough of a dependency output)
        // instead of deep-cloning the whole document into a new tree.
        self.output = if (nresults == 0)
            json.Ref.init(self.gpa, .null) catch |err| report.fatal(err, "Occured when wrapping custom task output in a refcounted document", .{})
        else blk: {
            const ref = json.fromLuaToRef(thread, RETURNED_VALUE) catch |err| switch (err) {
                error.UnsupportedLuaType => {
                    self.node.fail_error = @errorName(error.RunContextUnsupportedLuaType);
                    report.fail(error.RunContextUnsupportedLuaType, "Occured when reading and converting to Json the returned value from function used by custom task from Lua thread stack", .{});
                    thread.pop(nresults);
                    return .failed;
                },
                error.UnsupportedLuaKeyType => {
                    self.node.fail_error = @errorName(error.RunContextUnsupportedLuaKeyType);
                    report.fail(error.RunContextUnsupportedLuaKeyType, "Occured when reading and converting to Json the returned value from function used by custom task from Lua thread stack", .{});
                    thread.pop(nresults);
                    return .failed;
                },
                else => report.fatal(err, "Occured when reading and converting to Json the returned value from function used by custom task from Lua thread stack", .{}),
            };
            thread.pop(nresults);
            break :blk ref;
        };
        return .ok;
    }

    pub fn getOutputRef(ptr: *const anyopaque) ?*json.Ref {
        const self: *const @This() = @ptrCast(@alignCast(ptr));
        return self.output;
    }
};

// Built-in task that issues a single Docker Engine request (REST or
// BuildKit build) and stores the JSON response as a refcounted document.
const RequestTask = struct {
    gpa: std.mem.Allocator,
    id: u32,
    input: *json.Ref,
    output: ?*json.Ref,

    // Takes ownership of one retain on `input_ref`.
    pub fn task(self: *@This(), gpa: std.mem.Allocator, id: u32, input_ref: *json.Ref) std.mem.Allocator.Error!Task {
        self.gpa = gpa;
        self.id = id;
        self.input = input_ref;
        self.output = null;
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(ptr));
        self.input.release();
        if (self.output) |out| out.release();
    }

    pub fn run(ptr: *anyopaque) Task.Status {
        var self: *@This() = @ptrCast(@alignCast(ptr));
        const result = client.sendRequestValue(self.input.getMut()) catch |err| {
            if (isTaskScopedRequestError(err)) {
                if (singleton.tasks.get(self.id)) |node| node.fail_error = @errorName(err);
                report.fail(err, "Occured when trying to send a request", .{});
                return .failed;
            }
            report.fatal(err, "Occured when trying to send a request", .{});
        };
        self.output = json.Ref.init(self.gpa, result) catch |err| report.fatal(err, "Occured when wrapping request output in a refcounted document", .{});
        return .ok;
    }

    pub fn getOutputRef(ptr: *const anyopaque) ?*json.Ref {
        const self: *const @This() = @ptrCast(@alignCast(ptr));
        return self.output;
    }
};

// Synthetic root of the dependency graph.  Every real task is registered
// as a child of the init task, so spawning from init walks the entire DAG.
// Its own run() is a no-op; it exists only to provide a single entry point
// for cycle detection and concurrent launch.
const InitTask = struct {
    pub fn task(self: *@This()) Task {
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        _ = ptr;
    }

    pub fn run(ptr: *anyopaque) Task.Status {
        _ = ptr;
        return .ok;
    }

    pub fn getOutputRef(ptr: *const anyopaque) ?*json.Ref {
        _ = ptr;
        return null;
    }
};

// Polymorphic task node in the dependency graph.
//
// Concrete behaviour (CustomTask / RequestTask / InitTask) is provided
// through a small vtable.  Concurrency state lives here:
//   - children / parents : adjacency lists of the DAG
//   - soft_deps          : subset of children whose failure does not skip self
//   - pending            : number of children still terminal (atomic)
//   - ready              : event signalled when pending drops to zero
//   - spawned            : atomic flag; CAS makes the spawn walk idempotent
//                          without a per-task mutex (saves memory + lock cost)
//   - finished           : release-store after the task reaches a terminal
//                          status so other tasks can safely read status/output
//   - status             : pending ->  running ->  ok | failed | skipped
//   - fail_error         : @errorName of the task-scoped failure (static)
pub const Task = struct {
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
        run_fn: *const fn (*anyopaque) Status,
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
    // `pending` is initialised to the number of children that must finish
    // before this task is allowed to run; `ready` starts unset and will be
    // signalled by the last finishing child.
    fn spawn(self: *@This(), group: *std.Io.Group) void {
        // Only the first arriver does the real work; others bail out.
        if (self.spawned.cmpxchgStrong(false, true, .acq_rel, .acquire) != null) return;

        self.pending = .init(self.children.items.len);
        self.ready = .unset;

        group.async(self.io, @This().run, .{ self, group });
        for (self.children.items) |child| child.spawn(group);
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
        if (self.pending.load(.acquire) > 0) self.ready.wait(self.io) catch |err| {
            group.cancel(self.io);
            switch (err) {
                error.Canceled => report.fatal(err, "Occured while event waits", .{}),
            }
        };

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
        } else self.vtable.run_fn(self.ptr);
        self.status.store(outcome, .release);
        self.finished.store(true, .release);

        for (self.parents.items) |parent| {
            if (parent.pending.fetchSub(1, .acq_rel) == 1) parent.ready.set(self.io);
        }
    }
};

// Fixed-size pool of Lua coroutines shared by all custom tasks.
//
// Each slot is a coroutine created with `main_vm.newThread()` and anchored in
// the registry so the GC cannot collect it.  After a task finishes, the
// coroutine is reset with `closeThread` (Lua 5.4+) and returned to `free`.
// When the free list is empty, acquire waits on `available` until a release.
//
// Pool size is typically the Io async limit (cpu_count + 1) so concurrent
// custom tasks can each hold a thread without unbounded growth.
const LuaThreadPool = struct {
    const Slot = struct {
        thread: *zlua.Lua,
        // Registry ref that keeps the thread object alive across GC cycles.
        reg_ref: i32,
    };

    gpa: std.mem.Allocator,
    io: std.Io,
    main_vm: *zlua.Lua,
    slots: []Slot,
    free: std.ArrayList(*zlua.Lua),
    mutex: std.Io.Mutex,
    available: std.Io.Event,
    initialized: bool,

    fn initEmpty(self: *@This()) void {
        self.* = .{
            .gpa = undefined,
            .io = undefined,
            .main_vm = undefined,
            .slots = &.{},
            .free = .empty,
            .mutex = .init,
            .available = .unset,
            .initialized = false,
        };
    }

    fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, main_vm: *zlua.Lua, pool_size: usize) void {
        const size = if (pool_size == 0) 1 else pool_size;
        const slots = gpa.alloc(Slot, size) catch |err| report.fatal(err, "Occured when allocating Lua thread pool slots", .{});
        var free: std.ArrayList(*zlua.Lua) = .empty;
        free.ensureTotalCapacity(gpa, size) catch |err| report.fatal(err, "Occured when reserving Lua thread pool free list", .{});

        for (slots) |*slot| {
            // newThread pushes the thread object on the main VM stack; ref
            // pops it into the registry so the coroutine stays alive.
            const thread = main_vm.newThread();
            const reg_ref = main_vm.ref(zlua.registry_index);
            slot.* = .{ .thread = thread, .reg_ref = reg_ref };
            free.appendAssumeCapacity(thread);
        }

        self.* = .{
            .gpa = gpa,
            .io = io,
            .main_vm = main_vm,
            .slots = slots,
            .free = free,
            .mutex = .init,
            .available = .unset,
            .initialized = true,
        };
    }

    fn deinit(self: *@This()) void {
        if (!self.initialized) return;
        // Unref so the main VM can GC the thread objects on its own deinit.
        for (self.slots) |slot| self.main_vm.unref(zlua.registry_index, slot.reg_ref);
        self.free.deinit(self.gpa);
        self.gpa.free(self.slots);
        self.initialized = false;
    }

    // Block until a free coroutine is available, then take exclusive ownership.
    // The loop tolerates spurious wakes and the race where a release runs
    // between unlock and wait (re-check free after every wake).
    fn acquire(self: *@This()) *zlua.Lua {
        if (!self.initialized) report.fatal(error.LuaThreadPoolUninitialized, "Lua thread pool used before initLuaPool", .{});

        while (true) {
            self.mutex.lock(self.io) catch |err| report.fatal(err, "Occured while locking Lua thread pool", .{});
            if (self.free.items.len > 0) {
                const thread = self.free.pop().?;
                self.mutex.unlock(self.io);
                return thread;
            }
            // Arm the event while still holding the mutex so a concurrent
            // release cannot set-then-be-overwritten before we wait.
            self.available = .unset;
            self.mutex.unlock(self.io);
            self.available.wait(self.io) catch |err| report.fatal(err, "Occured while waiting for a free Lua thread", .{});
        }
    }

    // Reset the coroutine and return it to the free list.
    fn release(self: *@This(), thread: *zlua.Lua) void {
        // closeThread resets the coroutine to a fresh (suspended, empty stack)
        // state so it can be resumed with a new function on the next acquire.
        // After a Lua runtime error the coroutine may be non-resettable; replace
        // that pool slot instead of aborting so task-failure isolation can
        // finish the rest of the graph.
        thread.closeThread(null) catch {
            self.replaceBrokenThread(thread);
            return;
        };

        self.mutex.lock(self.io) catch |err| report.fatal(err, "Occured while locking Lua thread pool on release", .{});
        self.free.append(self.gpa, thread) catch |err| report.fatal(err, "Occured when returning Lua thread to pool", .{});
        // Always signal: waiters re-check free under the mutex, so extra
        // sets are harmless and avoid lost-wakeup edge cases.
        self.mutex.unlock(self.io);
        self.available.set(self.io);
    }

    fn replaceBrokenThread(self: *@This(), dead: *zlua.Lua) void {
        self.mutex.lock(self.io) catch |err| report.fatal(err, "Occured while locking Lua thread pool to replace a broken thread", .{});
        defer self.mutex.unlock(self.io);

        for (self.slots) |*slot| {
            if (slot.thread != dead) continue;

            self.main_vm.unref(zlua.registry_index, slot.reg_ref);
            const fresh = self.main_vm.newThread();
            // newThread pushes the thread object; ref pops and anchors it.
            const reg_ref = self.main_vm.ref(zlua.registry_index);
            slot.* = .{ .thread = fresh, .reg_ref = reg_ref };
            self.free.append(self.gpa, fresh) catch |err| report.fatal(err, "Occured when returning a replacement Lua thread to the pool", .{});
            self.available.set(self.io);
            return;
        }
        report.severe(error.LuaThreadPoolUnknownThread, "Tried to replace a Lua thread that is not in the pool", .{});
    }
};

// Owns the task map, the synthetic init root, the Lua thread pool, and the
// I/O group used to run the graph.  Public methods are thin wrappers around
// the singleton; the real work lives in the methods below.
const Scheduler = struct {
    init_instance: InitTask,
    init_task: Task,
    tasks: std.AutoHashMap(u32, *Task),
    arena: std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    group: std.Io.Group,
    lua_pool: LuaThreadPool,

    pub fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
        client.init(gpa, io, environ, pool_size);
        self.arena = .init(std.heap.page_allocator);
        self.gpa = gpa;
        self.io = io;
        self.init_instance = .{};
        self.init_task = self.init_instance.task();
        self.init_task.init(self.gpa, self.io, 0);
        self.tasks = .init(self.gpa);
        self.lua_pool.initEmpty();
    }

    pub fn initLuaPool(self: *@This(), main_vm: *zlua.Lua, pool_size: usize) void {
        self.lua_pool.init(self.gpa, self.io, main_vm, pool_size);
    }

    pub fn deinit(self: *@This()) void {
        self.init_task.deinit();
        var it = self.tasks.iterator();
        while (it.next()) |entry| {
            entry.value_ptr.*.deinit();
            self.gpa.destroy(entry.value_ptr.*);
        }
        self.tasks.deinit();
        // Pool unrefs must run while the main VM is still alive (script deinit
        // order: unref pool, then vm.deinit).
        self.lua_pool.deinit();
        self.arena.deinit();
        client.deinit();
    }

    // Declare that the task identified by `child_id` must finish before
    // the task identified by `parent_id` may run.  Both IDs must already
    // have been registered.
    fn taskDependsOn(self: *@This(), child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
        if (!self.tasks.contains(child_id)) return error.UndefinedChildTaskId;
        if (!self.tasks.contains(parent_id)) return error.UndefinedParentTaskId;
        self.tasks.get(child_id).?.dependsOn(self.tasks.get(parent_id).?);
    }

    fn taskRunsAfter(self: *@This(), child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
        if (!self.tasks.contains(child_id)) return error.UndefinedChildTaskId;
        if (!self.tasks.contains(parent_id)) return error.UndefinedParentTaskId;
        self.tasks.get(child_id).?.runsAfter(self.tasks.get(parent_id).?);
    }

    // Insert a newly-created task into the map and attach it as a child of
    // the init root so that it participates in the single top-level spawn.
    fn addTask(self: *@This(), id: u32, task_ptr: *Task) error{DuplicatedTaskId}!void {
        if (self.tasks.contains(id)) {
            task_ptr.deinit();
            self.gpa.destroy(task_ptr);
            return error.DuplicatedTaskId;
        }
        task_ptr.init(self.gpa, self.io, id);
        self.init_task.dependsOn(task_ptr);
        self.tasks.put(id, task_ptr) catch |err| report.fatal(err, "Occured when adding the task", .{});
    }

    // Takes ownership of one retain on `input_ref`.
    pub fn newRequestTask(self: *@This(), id: u32, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
        const instance = self.arena.allocator().create(RequestTask) catch |err| report.fatal(err, "Occured when creating Request task", .{});
        const task_ptr = self.gpa.create(Task) catch |err| report.fatal(err, "Occured when creating Request task interface", .{});
        task_ptr.* = instance.task(self.gpa, id, input_ref) catch |err| report.fatal(err, "Occured when implementing Request task", .{});
        try self.addTask(id, task_ptr);
    }

    pub fn newCustomTask(self: *@This(), id: u32, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
        const instance = self.arena.allocator().create(CustomTask) catch |err| report.fatal(err, "Occured when creating Custom task", .{});
        const task_ptr = self.gpa.create(Task) catch |err| report.fatal(err, "Occured when creating Custom task interface", .{});
        task_ptr.* = instance.task(self.gpa, id, func_ref, build_data_ref) catch |err| report.fatal(err, "Occured when implementing Custom task", .{});
        // Back-pointer so run() can walk only this node's dependency edges.
        instance.node = task_ptr;
        try self.addTask(id, task_ptr);
    }

    // Validate the DAG, launch every task from the init root, wait for the
    // group, then aggregate terminal statuses into a process exit code.
    //
    // Aggregation (not individual task failures) is the place a future Lua
    // report callback would decide whether to take over termination.
    pub fn run(self: *@This()) report.ExitCode {
        if (!self.init_task.isAcyclic()) report.err(error.DependencyLoopDetected, "Dependency loop detected between tasks", .{});

        self.group = .init;
        defer self.group.cancel(self.io);

        self.init_task.spawn(&self.group);
        self.group.await(self.io) catch |err| {
            self.group.cancel(self.io);
            switch (err) {
                error.Canceled => report.fatal(err, "Occured while group awaits", .{}),
            }
        };

        return self.aggregateExitCode();
    }

    // Scan every registered task and map outcomes to an exit code.
    // - any `.failed` ->  `err` (1)
    // - only ok/skipped ->  `ok` (0); skipped alone does not fail the process
    //   (the original failure already counted as `.failed`)
    // Emits a summary of counts and failed error ids (task ids are not exposed).
    fn aggregateExitCode(self: *const @This()) report.ExitCode {
        var any_failed = false;
        var n_ok: usize = 0;
        var n_failed: usize = 0;
        var n_skipped: usize = 0;

        var failed_errors: std.ArrayList([]const u8) = .empty;
        defer failed_errors.deinit(self.gpa);

        var it = self.tasks.iterator();
        while (it.next()) |entry| {
            const task = entry.value_ptr.*;
            const st = task.status.load(.acquire);
            switch (st) {
                .ok => n_ok += 1,
                .failed => {
                    n_failed += 1;
                    any_failed = true;
                    failed_errors.append(self.gpa, task.fail_error orelse "unknown") catch {};
                },
                .skipped => {
                    n_skipped += 1;
                },
                .pending, .running => {
                    // Should not remain non-terminal after a successful await.
                    report.severe(error.TaskNotTerminal, "Task did not reach a terminal status after the group finished", .{ .status = @tagName(st) });
                    any_failed = true;
                },
            }
        }

        if (n_failed > 0 or n_skipped > 0) {
            report.fail(error.TaskGraphSummary, "Task graph finished with failures and/or skipped dependents", .{
                .ok = n_ok,
                .failed = n_failed,
                .skipped = n_skipped,
                .failed_error_ids = failed_errors.items,
            });
        }

        return if (any_failed) .err else .ok;
    }
};
