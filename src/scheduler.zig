//! Task scheduler and dependency-graph orchestrator.
//!
//! Owns the directed acyclic graph of tasks (request, custom, and the
//! synthetic init task).  Tasks run concurrently via `std.Io.Group`; a
//! parent is released only after all of its children have finished.  The
//! module exposes a thin public API used by the scripting layer to register
//! tasks and declare dependencies during the build context, then executes
//! the graph in the run context.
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
const log = @import("log");
const client = @import("docker");

var singleton: Scheduler = undefined;

pub fn init(arena: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    singleton.init(arena, gpa, io, environ, pool_size);
}

pub fn deinit() void {
    singleton.deinit();
}

/// Must be called once the main Lua VM exists (after `zlua.Lua.init` + `openLibs`).
/// Pre-creates `pool_size` coroutines anchored in the registry so custom tasks
/// can borrow them instead of allocating one thread per task.
pub fn initLuaPool(main_vm: *zlua.Lua, pool_size: usize) void {
    singleton.initLuaPool(main_vm, pool_size);
}

pub fn taskDependsOn(child_id: []const u8, parent_id: []const u8) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskDependsOn(child_id, parent_id);
}

// Takes ownership of `input_ref` (one retain held by the task).
pub fn newRequestTask(id: []const u8, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
    try singleton.newRequestTask(id, input_ref);
}

pub fn newCustomTask(id: []const u8, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
    try singleton.newCustomTask(id, func_ref, build_data_ref);
}

pub fn run() void {
    singleton.run();
}

pub fn sendRequestValue(input: *std.json.Value) client.SendRequestValueError!std.json.Value {
    return client.sendRequestValue(input) catch |err| switch (err) {
        error.UnexpectedInputJsonKind, error.UnsupportedParameterJsonKind, error.CtxIsNotDir => log.err(err, "Occured when trying to send a request", .{}),
        else => log.fatal(err, "Occured when trying to send a request", .{}),
    };
}

// User-defined task that runs an arbitrary Lua function on a pooled coroutine.
// The function receives a `run` instance and a table of *dependency* task
// outputs (not every finished task in the graph); its return value becomes
// this task's JSON output (refcounted).
//
// Coroutines are borrowed from `Scheduler.lua_pool` for the duration of run()
// and reset with `closeThread` before being returned.  They share the main
// VM's globals (standard libraries already opened) — `openLibs` is not called
// again.
const CustomTask = struct {
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    id: [:0]const u8,
    func_ref: i32,
    build_data_ref: i32,
    // Owning DAG node; `children` are the tasks that must finish before this
    // one runs (i.e. the only outputs the Lua function should see).
    node: *Task,
    output: ?*json.Ref,

    pub fn task(self: *@This(), arena: std.mem.Allocator, gpa: std.mem.Allocator, id: []const u8, func_ref: i32, build_data_ref: i32) std.mem.Allocator.Error!Task {
        self.arena = arena;
        self.gpa = gpa;
        self.id = try self.gpa.dupeSentinel(u8, id, 0);
        errdefer self.gpa.free(self.id);
        self.func_ref = func_ref;
        self.build_data_ref = build_data_ref;
        self.node = undefined; // set by newCustomTask once the Task wrapper exists
        self.output = null;
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(ptr));
        self.gpa.free(self.id);
        if (self.output) |out| out.release();
    }

    pub fn run(ptr: *anyopaque) void {
        var self: *@This() = @ptrCast(@alignCast(ptr));

        // Borrow a pooled coroutine for this run; always return it.
        const thread = singleton.lua_pool.acquire();
        defer singleton.lua_pool.release(thread);

        const RETURNED_VALUE = -1;
        const RUN_INSTANCE_NPOS = -2;

        _ = thread.getIndexRaw(zlua.registry_index, self.func_ref);

        thread.newTable();
        _ = thread.getGlobal("run");
        thread.setMetatable(RUN_INSTANCE_NPOS);

        // Only dependency outputs (DAG children): by the time run() is entered every child has finished (pending == 0).
        // Shared Ref handles (View userdata) avoid deep-copying each dependency's
        // JSON tree into Lua tables; scripts index fields lazily via __index.
        // Pre-size the hash part from the dependency count so Lua does not
        // rehash while we insert (typical graphs have few deps per task).
        const dep_count: i32 = @intCast(self.node.children.items.len);
        thread.createTable(0, dep_count);
        const table = thread.getTop();
        for (self.node.children.items) |dep| {
            if (dep.getOutputRef()) |output_ref| {
                _ = thread.pushString(dep.id);
                json.pushRef(thread, output_ref);
                thread.setTable(table);
            }
        }

        if (self.build_data_ref != zlua.ref_nil) {
            _ = thread.getIndexRaw(zlua.registry_index, self.build_data_ref);
        } else thread.pushNil();

        const TOP_OF_STACK = -1;
        const status, const nresults = thread.resumeThread(null, 3) catch |err| {
            var msg: [:0]const u8 = "Unknown error";
            var lua_err: ?*log.LuaError = null;
            if (thread.getTop() > 0) {
                if (thread.typeOf(TOP_OF_STACK) == .userdata) {
                    lua_err = thread.toUserdata(log.LuaError, TOP_OF_STACK) catch null;
                } else msg = thread.toString(TOP_OF_STACK) catch msg;
            }
            thread.pop(1);
            if (lua_err) |l| l.raise();
            switch (err) {
                error.LuaRuntime => log.err(error.RunContextLuaResumeThread, "Occured when running custom task", .{ .msg = msg, .task = self.id, .err = @errorName(err) }),
                else => log.fatal(err, "Occured when running custom task", .{ .msg = msg, .task = self.id }),
            }
        };
        if (status != .ok) log.fatal(error.RunContextYield, "The thread running the custom task yields", .{ .task = self.id });

        // fromLuaToRef retains a root View (passthrough of a dependency output)
        // instead of deep-cloning the whole document into a new tree.
        self.output = if (nresults == 0)
            json.Ref.init(self.gpa, .null) catch |err| log.fatal(err, "Occured when wrapping custom task output in a refcounted document", .{ .task = self.id })
        else blk: {
            const ref = json.fromLuaToRef(thread, RETURNED_VALUE) catch |err| switch (err) {
                error.UnsupportedLuaType => log.lua.err(thread, error.RunContextUnsupportedLuaType, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
                error.UnsupportedLuaKeyType => log.lua.err(thread, error.RunContextUnsupportedLuaKeyType, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
                else => log.fatal(err, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
            };
            thread.pop(nresults);
            break :blk ref;
        };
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
    id: []const u8,
    input: *json.Ref,
    output: ?*json.Ref,

    // Takes ownership of one retain on `input_ref`.
    pub fn task(self: *@This(), gpa: std.mem.Allocator, id: []const u8, input_ref: *json.Ref) std.mem.Allocator.Error!Task {
        self.gpa = gpa;
        self.id = try self.gpa.dupe(u8, id);
        errdefer self.gpa.free(self.id);
        self.input = input_ref;
        self.output = null;
        return .implement(@This(), self);
    }

    pub fn deinit(ptr: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(ptr));
        self.input.release();
        self.gpa.free(self.id);
        if (self.output) |out| out.release();
    }

    pub fn run(ptr: *anyopaque) void {
        var self: *@This() = @ptrCast(@alignCast(ptr));
        const result = client.sendRequestValue(self.input.getMut()) catch |err| switch (err) {
            error.UnexpectedInputJsonKind, error.UnsupportedParameterJsonKind, error.CtxIsNotDir => log.err(err, "Occured when trying to send a request", .{ .task = self.id }),
            else => log.fatal(err, "Occured when trying to send a request", .{ .task = self.id }),
        };
        self.output = json.Ref.init(self.gpa, result) catch |err| log.fatal(err, "Occured when wrapping request output in a refcounted document", .{ .task = self.id });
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

    pub fn run(ptr: *anyopaque) void {
        _ = ptr;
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
//   - pending            : number of children still running (atomic)
//   - ready              : event signalled when pending drops to zero
//   - spawned            : atomic flag; CAS makes the spawn walk idempotent
//                          without a per-task mutex (saves memory + lock cost)
//   - finished           : release-store after the vtable run_fn completes
//                          so other tasks can safely read the output
const Task = struct {
    const VTable = struct {
        deinit_fn: *const fn (*anyopaque) void,
        run_fn: *const fn (*anyopaque) void,
        get_output_ref_fn: *const fn (*const anyopaque) ?*json.Ref,
    };

    // White = unseen, Grey = on the current DFS path, Black = fully explored.
    // Single map replaces the previous pair of HashMaps for cycle detection.
    const Colour = enum(u8) { white, grey, black };

    ptr: *anyopaque,
    vtable: *const VTable,
    arena: *std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    // Task id string; aliases the key stored in Scheduler.tasks (not owned here).
    // Empty for the synthetic init root.
    id: []const u8,
    children: std.ArrayList(*@This()),
    parents: std.ArrayList(*@This()),
    pending: std.atomic.Value(usize),
    ready: std.Io.Event,
    spawned: std.atomic.Value(bool),
    finished: std.atomic.Value(bool),

    pub fn implement(comptime T: type, impl: *T) @This() {
        return .{
            .ptr = impl,
            .vtable = &.{
                .deinit_fn = T.deinit,
                .run_fn = T.run,
                .get_output_ref_fn = T.getOutputRef,
            },
            .arena = undefined,
            .gpa = undefined,
            .io = undefined,
            .id = "",
            .children = .empty,
            .parents = .empty,
            .pending = undefined,
            .ready = undefined,
            .spawned = undefined,
            .finished = undefined,
        };
    }

    pub fn init(self: *@This(), arena: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, id: []const u8) void {
        self.arena = arena;
        self.gpa = gpa;
        self.io = io;
        self.id = id;
        self.spawned = .init(false);
        self.finished = .init(false);
    }

    pub fn deinit(self: *@This()) void {
        self.vtable.deinit_fn(self.ptr);
        self.children.deinit(self.gpa);
        self.parents.deinit(self.gpa);
    }

    // Record that `self` depends on `child` (i.e. child must finish before
    // self may run).  Edges are stored in both directions so that a finishing
    // child can notify each of its parents.
    pub fn dependsOn(self: *@This(), child: *@This()) void {
        self.children.append(self.gpa, child) catch |err| log.fatal(err, "Occured when appending child dependency", .{});
        child.parents.append(self.gpa, self) catch |err| log.fatal(err, "Occured when appending parent dependency", .{});
    }

    /// Shared refcounted document produced by this task, if any.
    /// Callers that need the value tree use `ref.get()`; callers that hand the
    /// document to Lua should use `json.pushRef` so the tree is not deep-copied.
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

        colour.put(self, .grey) catch |err| log.fatal(err, "Occured when marking task grey during cycle detection", .{});

        for (self.children.items) |child| {
            if (!child.isAcyclicInner(colour)) return false;
        }

        colour.put(self, .black) catch |err| log.fatal(err, "Occured when marking task black during cycle detection", .{});
        return true;
    }

    // Recursively enqueue this task and all of its descendants into the
    // I/O group.  An atomic CAS on `spawned` makes the walk idempotent when
    // the same node is reached through multiple parents — no per-task mutex.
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

    // Wait until every child has finished, then execute the concrete task
    // body and notify each parent.
    //
    // Memory ordering:
    //   - acquire load on `pending` / wait on `ready` synchronises with the
    //     acq_rel fetchSub performed by finishing children;
    //   - release store on `finished` makes the task's output visible to
    //     any later reader that does an acquire load on `finished`.
    // When a child's fetchSub brings a parent's counter to zero, that
    // parent is woken via `ready.set`.
    fn run(self: *@This(), group: *std.Io.Group) void {
        if (self.pending.load(.acquire) > 0) self.ready.wait(self.io) catch |err| {
            group.cancel(self.io);
            switch (err) {
                error.Canceled => log.fatal(err, "Occured while event waits", .{}),
            }
        };

        self.vtable.run_fn(self.ptr);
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
        const slots = gpa.alloc(Slot, size) catch |err| log.fatal(err, "Occured when allocating Lua thread pool slots", .{});
        var free: std.ArrayList(*zlua.Lua) = .empty;
        free.ensureTotalCapacity(gpa, size) catch |err| log.fatal(err, "Occured when reserving Lua thread pool free list", .{});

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
        if (!self.initialized) log.fatal(error.LuaThreadPoolUninitialized, "Lua thread pool used before initLuaPool", .{});

        while (true) {
            self.mutex.lock(self.io) catch |err| log.fatal(err, "Occured while locking Lua thread pool", .{});
            if (self.free.items.len > 0) {
                const thread = self.free.pop().?;
                self.mutex.unlock(self.io);
                return thread;
            }
            // Arm the event while still holding the mutex so a concurrent
            // release cannot set-then-be-overwritten before we wait.
            self.available = .unset;
            self.mutex.unlock(self.io);
            self.available.wait(self.io) catch |err| log.fatal(err, "Occured while waiting for a free Lua thread", .{});
        }
    }

    // Reset the coroutine and return it to the free list.
    fn release(self: *@This(), thread: *zlua.Lua) void {
        // closeThread resets the coroutine to a fresh (suspended, empty stack)
        // state so it can be resumed with a new function on the next acquire.
        thread.closeThread(null) catch |err| log.fatal(err, "Occured when resetting a pooled Lua thread", .{});

        self.mutex.lock(self.io) catch |err| log.fatal(err, "Occured while locking Lua thread pool on release", .{});
        self.free.append(self.gpa, thread) catch |err| log.fatal(err, "Occured when returning Lua thread to pool", .{});
        // Always signal: waiters re-check free under the mutex, so extra
        // sets are harmless and avoid lost-wakeup edge cases.
        self.mutex.unlock(self.io);
        self.available.set(self.io);
    }
};

// Owns the task map, the synthetic init root, the Lua thread pool, and the
// I/O group used to run the graph.  Public methods are thin wrappers around
// the singleton; the real work lives in the methods below.
const Scheduler = struct {
    init_instance: InitTask,
    init_task: Task,
    tasks: std.StringHashMap(*Task),
    arena_instance: *std.heap.ArenaAllocator,
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    group: std.Io.Group,
    lua_pool: LuaThreadPool,

    pub fn init(self: *@This(), arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
        client.init(arena_instance, gpa, io, environ, pool_size);
        self.arena_instance = arena_instance;
        self.arena = self.arena_instance.allocator();
        self.gpa = gpa;
        self.io = io;
        self.init_instance = .{};
        self.init_task = self.init_instance.task();
        self.init_task.init(self.arena_instance, self.gpa, self.io, "");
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
            self.gpa.free(entry.key_ptr.*);
        }
        self.tasks.deinit();
        // Pool unrefs must run while the main VM is still alive (script deinit
        // order: unref pool, then vm.deinit).
        self.lua_pool.deinit();
        client.deinit();
    }

    // Declare that the task identified by `child_id` must finish before
    // the task identified by `parent_id` may run.  Both IDs must already
    // have been registered.
    fn taskDependsOn(self: *@This(), child_id: []const u8, parent_id: []const u8) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
        if (!self.tasks.contains(child_id)) return error.UndefinedChildTaskId;
        if (!self.tasks.contains(parent_id)) return error.UndefinedParentTaskId;
        self.tasks.get(child_id).?.dependsOn(self.tasks.get(parent_id).?);
    }

    // Insert a newly-created task into the map and attach it as a child of
    // the init root so that it participates in the single top-level spawn.
    fn addTask(self: *@This(), id: []const u8, task_ptr: *Task) error{DuplicatedTaskId}!void {
        if (self.tasks.contains(id)) {
            task_ptr.deinit();
            self.gpa.destroy(task_ptr);
            return error.DuplicatedTaskId;
        }
        const duped = self.gpa.dupe(u8, id) catch |err| log.fatal(err, "Occured when duping the task id", .{ .task = id });
        task_ptr.init(self.arena_instance, self.gpa, self.io, duped);
        self.init_task.dependsOn(task_ptr);
        self.tasks.put(duped, task_ptr) catch |err| log.fatal(err, "Occured when adding the task", .{ .task = id });
    }

    // Takes ownership of one retain on `input_ref`.
    pub fn newRequestTask(self: *@This(), id: []const u8, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
        const instance = self.arena.create(RequestTask) catch |err| log.fatal(err, "Occured when creating Request task: \"{s}\"", .{ .task = id });
        const task_ptr = self.gpa.create(Task) catch |err| log.fatal(err, "Occured when creating Request task interface: \"{s}\"", .{ .task = id });
        task_ptr.* = instance.task(self.gpa, id, input_ref) catch |err| log.fatal(err, "Occured when implementing Request task", .{ .task = id });
        try self.addTask(id, task_ptr);
    }

    pub fn newCustomTask(self: *@This(), id: []const u8, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
        const instance = self.arena.create(CustomTask) catch |err| log.fatal(err, "Occured when creating Custom task: \"{s}\"", .{ .task = id });
        const task_ptr = self.gpa.create(Task) catch |err| log.fatal(err, "Occured when creating Custom task interface: \"{s}\"", .{ .task = id });
        task_ptr.* = instance.task(self.arena, self.gpa, id, func_ref, build_data_ref) catch |err| log.fatal(err, "Occured when implementing Custom task", .{ .task = id });
        // Back-pointer so run() can walk only this node's dependency edges.
        instance.node = task_ptr;
        try self.addTask(id, task_ptr);
    }

    // Validate the DAG, then launch every task concurrently from the init
    // root and block until the whole group has finished (or been cancelled).
    pub fn run(self: *@This()) void {
        if (!self.init_task.isAcyclic()) log.err(error.DependencyLoopDetected, "Dependency loop detected between tasks", .{});

        self.group = .init;
        defer self.group.cancel(self.io);

        self.init_task.spawn(&self.group);
        self.group.await(self.io) catch |err| {
            self.group.cancel(self.io);
            switch (err) {
                error.Canceled => log.fatal(err, "Occured while group awaits", .{}),
            }
        };
    }
};
