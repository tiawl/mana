//! Process-wide task graph orchestrator for mana.
//!
//! It owns the DAG, Lua thread pool, and run loop.
//! The module `scheduler.zig` holds the singleton and free-function API.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const client = @import("docker");

const Task = @import("Task.zig");

const Scheduler = @This();

// Classify a `SendRequestValueError` as task-scoped (recoverable) or
// process-fatal (allocator / cancellation).  Shared by RequestTask and the
// run-context Lua helpers so recovery vs process exit stays consistent.
pub fn isTaskScopedRequestError(err: client.SendRequestValueError) bool {
    return switch (err) {
        error.OutOfMemory => false,
        error.Canceled => false,
        else => true,
    };
}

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
//   - status             : pending -> running -> ok | failed | skipped
//   - fail_error         : @errorName of the task-scoped failure (static)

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
    lua_pool: *LuaThreadPool,
    id: u32,
    func_ref: i32,
    build_data_ref: i32,
    output: ?*json.Ref,

    pub fn task(self: *@This(), gpa: std.mem.Allocator, lua_pool: *LuaThreadPool, id: u32, func_ref: i32, build_data_ref: i32) std.mem.Allocator.Error!Task {
        self.gpa = gpa;
        self.id = id;
        self.func_ref = func_ref;
        self.build_data_ref = build_data_ref;
        self.lua_pool = lua_pool;
        self.output = null;
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(ptr));
        if (self.output) |out| out.release();
    }

    pub fn run(ptr: *anyopaque, node: *Task) Task.Status {
        var self: *@This() = @ptrCast(@alignCast(ptr));

        // Borrow a pooled coroutine for this run; always return it.
        const thread = self.lua_pool.acquire();
        defer self.lua_pool.release(thread);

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
                node.fail_error = @errorName(l.id);
                l.consume();
                return .failed;
            }
            switch (err) {
                error.LuaRuntime => {
                    node.fail_error = @errorName(error.RunContextLuaResumeThread);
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
                    node.fail_error = @errorName(error.RunContextUnsupportedLuaType);
                    report.fail(error.RunContextUnsupportedLuaType, "Occured when reading and converting to Json the returned value from function used by custom task from Lua thread stack", .{});
                    thread.pop(nresults);
                    return .failed;
                },
                error.UnsupportedLuaKeyType => {
                    node.fail_error = @errorName(error.RunContextUnsupportedLuaKeyType);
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

    pub fn run(ptr: *anyopaque, node: *Task) Task.Status {
        var self: *@This() = @ptrCast(@alignCast(ptr));
        const result = client.sendRequestValue(self.input.getMut()) catch |err| {
            if (isTaskScopedRequestError(err)) {
                node.fail_error = @errorName(err);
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

    pub fn run(ptr: *anyopaque, node: *Task) Task.Status {
        _ = .{ ptr, node };
        return .ok;
    }

    pub fn getOutputRef(ptr: *const anyopaque) ?*json.Ref {
        _ = ptr;
        return null;
    }
};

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
pub fn taskDependsOn(self: *@This(), child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    if (!self.tasks.contains(child_id)) return error.UndefinedChildTaskId;
    if (!self.tasks.contains(parent_id)) return error.UndefinedParentTaskId;
    self.tasks.get(child_id).?.dependsOn(self.tasks.get(parent_id).?);
}

pub fn taskRunsAfter(self: *@This(), child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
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
    task_ptr.* = instance.task(self.gpa, &self.lua_pool, id, func_ref, build_data_ref) catch |err| report.fatal(err, "Occured when implementing Custom task", .{});
    try self.addTask(id, task_ptr);
}

// Validate the DAG, launch every task from the init root, wait for the
// group, then aggregate terminal statuses into a process exit code.
//
// The aggregated code is returned to `report.exit`, where the user Lua
// `report` callback can claim termination if installed.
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
// - any `.failed` -> `err` (1)
// - only ok/skipped -> `ok` (0); skipped alone does not fail the process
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
