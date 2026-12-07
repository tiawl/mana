//! Task scheduler and dependency-graph orchestrator.
//!
//! Owns the directed acyclic graph of tasks (request, custom, and the
//! synthetic init task).  Tasks run concurrently via `std.Io.Group`; a
//! parent is released only after all of its children have finished.  The
//! module exposes a thin public API used by the scripting layer to register
//! tasks and declare dependencies during the build context, then executes
//! the graph in the run context.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const log = @import("log");
const client = @import("docker");

var singleton: Scheduler = undefined;

pub fn init(arena: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
    singleton.init(arena, gpa, io, environ);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn taskDependsOn(child_id: []const u8, parent_id: []const u8) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskDependsOn(child_id, parent_id);
}

// Takes ownership of `input_ref` (one retain held by the task).
pub fn newRequestTask(id: []const u8, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
    try singleton.newRequestTask(id, input_ref);
}

pub fn newCustomTask(id: []const u8, thread: *zlua.Lua, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
    try singleton.newCustomTask(id, thread, func_ref, build_data_ref);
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

// User-defined task that runs an arbitrary Lua function in its own thread.
// The function receives a `run` instance and a table of *dependency* task
// outputs (not every finished task in the graph); its return value becomes
// this task's JSON output (refcounted).
//
// The Lua thread is a coroutine created with `newThread()` on the main VM, so
// it already shares the opened standard libraries — `openLibs` is not called
// again.
const CustomTask = struct {
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    id: [:0]const u8,
    thread: *zlua.Lua,
    func_ref: i32,
    build_data_ref: i32,
    // Owning DAG node; `children` are the tasks that must finish before this
    // one runs (i.e. the only outputs the Lua function should see).
    node: *Task,
    output: ?*json.Ref,

    pub fn task(self: *@This(), arena: std.mem.Allocator, gpa: std.mem.Allocator, id: []const u8, thread: *zlua.Lua, func_ref: i32, build_data_ref: i32) std.mem.Allocator.Error!Task {
        self.arena = arena;
        self.gpa = gpa;
        self.thread = thread;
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

        const RETURNED_VALUE = -1;
        const RUN_INSTANCE_NPOS = -2;

        _ = self.thread.getIndexRaw(zlua.registry_index, self.func_ref);

        self.thread.newTable();
        _ = self.thread.getGlobal("run");
        self.thread.setMetatable(RUN_INSTANCE_NPOS);

        // Only dependency outputs (DAG children): by the time run() is entered every child has finished (pending == 0).
        self.thread.newTable();
        const table = self.thread.getTop();
        for (self.node.children.items) |dep| {
            if (dep.getOutput()) |output| {
                _ = self.thread.pushString(dep.id);
                json.push(self.thread, output) catch |err| log.fatal(err, "Occured when converting Json to Lua value", .{ .task = self.id });
                self.thread.setTable(table);
            }
        }

        if (self.build_data_ref != zlua.ref_nil) {
            _ = self.thread.getIndexRaw(zlua.registry_index, self.build_data_ref);
        } else self.thread.pushNil();

        const TOP_OF_STACK = -1;
        const status, const nresults = self.thread.resumeThread(null, 3) catch |err| {
            var msg: [:0]const u8 = "Unknown error";
            var lua_err: ?*log.LuaError = null;
            if (self.thread.getTop() > 0) {
                if (self.thread.typeOf(TOP_OF_STACK) == .userdata) {
                    lua_err = self.thread.toUserdata(log.LuaError, TOP_OF_STACK) catch null;
                } else msg = self.thread.toString(TOP_OF_STACK) catch msg;
            }
            self.thread.pop(1);
            if (lua_err) |l| l.raise();
            switch (err) {
                error.LuaRuntime => log.err(error.RunContextLuaResumeThread, "Occured when running custom task", .{ .msg = msg, .task = self.id, .err = @errorName(err) }),
                else => log.fatal(err, "Occured when running custom task", .{ .msg = msg, .task = self.id }),
            }
        };
        if (status != .ok) log.fatal(error.RunContextYield, "The thread running the custom task yields", .{ .task = self.id });

        const result: std.json.Value = if (nresults == 0) .null else blk: {
            const v = json.fromLua(self.thread, RETURNED_VALUE) catch |err| switch (err) {
                error.UnsupportedLuaType => log.lua.err(self.thread, error.RunContextUnsupportedLuaType, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
                error.UnsupportedLuaKeyType => log.lua.err(self.thread, error.RunContextUnsupportedLuaKeyType, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
                else => log.fatal(err, "Occured when reading and converting to Json the returned value from function used by custom stask from Lua thread stack", .{ .task = self.id }),
            };
            self.thread.pop(nresults);
            break :blk v;
        };
        self.output = json.Ref.init(self.gpa, result) catch |err| log.fatal(err, "Occured when wrapping custom task output in a refcounted document", .{ .task = self.id });
    }

    pub fn getOutput(ptr: *const anyopaque) ?*const std.json.Value {
        const self: *const @This() = @ptrCast(@alignCast(ptr));
        if (self.output) |out| return out.get();
        return null;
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

    pub fn getOutput(ptr: *const anyopaque) ?*const std.json.Value {
        const self: *const @This() = @ptrCast(@alignCast(ptr));
        if (self.output) |out| return out.get();
        return null;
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

    pub fn getOutput(ptr: *const anyopaque) ?*const std.json.Value {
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
//   - spawned            : guards against double-enqueue under the mutex
//   - finished           : release-store after the vtable run_fn completes
//                          so other tasks can safely read the output
const Task = struct {
    const VTable = struct {
        deinit_fn: *const fn (*anyopaque) void,
        run_fn: *const fn (*anyopaque) void,
        get_output_fn: *const fn (*const anyopaque) ?*const std.json.Value,
    };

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
    spawned: bool,
    mutex: std.Io.Mutex,
    finished: std.atomic.Value(bool),

    pub fn implement(comptime T: type, impl: *T) @This() {
        return .{
            .ptr = impl,
            .vtable = &.{
                .deinit_fn = T.deinit,
                .run_fn = T.run,
                .get_output_fn = T.getOutput,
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
            .mutex = undefined,
            .finished = undefined,
        };
    }

    pub fn init(self: *@This(), arena: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, id: []const u8) void {
        self.arena = arena;
        self.gpa = gpa;
        self.io = io;
        self.id = id;
        self.spawned = false;
        self.mutex = .init;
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

    pub fn getOutput(self: *const @This()) ?*const std.json.Value {
        return self.vtable.get_output_fn(self.ptr);
    }

    // Classic white/grey/black DFS cycle detection over the children edges.
    // `on_path` is the recursion stack (grey); `visited` is the set of nodes
    // already fully explored (black).  A back-edge into the stack means a cycle.
    pub fn isAcyclic(self: *@This()) bool {
        var visited = std.AutoHashMap(*const @This(), void).init(self.gpa);
        defer visited.deinit();
        var on_path = std.AutoHashMap(*const @This(), void).init(self.gpa);
        defer on_path.deinit();

        return self.isAcyclicInner(&visited, &on_path);
    }

    fn isAcyclicInner(self: *@This(), visited: *std.AutoHashMap(*const @This(), void), on_path: *std.AutoHashMap(*const @This(), void)) bool {
        if (on_path.contains(self)) return false; // back-edge -> cycle
        if (visited.contains(self)) return true;

        visited.put(self, {}) catch |err| log.fatal(err, "Occured memory when trying to add a new key into visited HashMap to determine if dependency graph is acyclic", .{});
        on_path.put(self, {}) catch |err| log.fatal(err, "Occured when trying to add a new key into on_path HashMap to determine if dependency graph is acyclic", .{});

        for (self.children.items) |child| {
            if (!child.isAcyclicInner(visited, on_path)) return false;
        }

        _ = on_path.remove(self);
        return true;
    }

    // Recursively enqueue this task and all of its descendants into the
    // I/O group.  The mutex + `spawned` flag make the walk idempotent when
    // the same node is reached through multiple parents.
    //
    // `pending` is initialised to the number of children that must finish
    // before this task is allowed to run; `ready` starts unset and will be
    // signalled by the last finishing child.
    fn spawn(self: *@This(), group: *std.Io.Group) void {
        self.mutex.lock(self.io) catch |err| {
            group.cancel(self.io);
            switch (err) {
                error.Canceled => log.fatal(err, "Occured while mutex was locked", .{}),
            }
        };
        defer self.mutex.unlock(self.io);
        if (self.spawned) return;
        self.spawned = true;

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

// Owns the task map, the synthetic init root, and the I/O group used to
// run the graph.  Public methods are thin wrappers around the singleton;
// the real work lives in the methods below.
const Scheduler = struct {
    init_instance: InitTask,
    init_task: Task,
    tasks: std.StringHashMap(*Task),
    arena_instance: *std.heap.ArenaAllocator,
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    group: std.Io.Group,

    pub fn init(self: *@This(), arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
        client.init(arena_instance, gpa, io, environ);
        self.arena_instance = arena_instance;
        self.arena = self.arena_instance.allocator();
        self.gpa = gpa;
        self.io = io;
        self.init_instance = .{};
        self.init_task = self.init_instance.task();
        self.init_task.init(self.arena_instance, self.gpa, self.io, "");
        self.tasks = .init(self.gpa);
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

    pub fn newCustomTask(self: *@This(), id: []const u8, thread: *zlua.Lua, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
        const instance = self.arena.create(CustomTask) catch |err| log.fatal(err, "Occured when creating Custom task: \"{s}\"", .{ .task = id });
        const task_ptr = self.gpa.create(Task) catch |err| log.fatal(err, "Occured when creating Custom task interface: \"{s}\"", .{ .task = id });
        task_ptr.* = instance.task(self.arena, self.gpa, id, thread, func_ref, build_data_ref) catch |err| log.fatal(err, "Occured when implementing Custom task", .{ .task = id });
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
