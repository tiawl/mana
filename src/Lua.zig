//! Dual-context Lua scripting state for mana.
//!
//! It owns the main VM, mutex slots, and build/run context flags.
//! Module `lua.zig` holds the singleton and free-function API.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const scheduler = @import("scheduler");
const pkg = @import("pkg");

const ffi = @import("ffi");

const user_config_path = pkg.name ++ ".lua";

pub const ConfigSelection = struct {
    path: ?[:0]const u8 = null,
};

const TaskHandle = struct {
    node: *scheduler.Task,
};

const MutexHandle = struct {
    index: u32,
};

fn validateDockerApiVersion(api_version: []const u8) enum { ok, missing_v_prefix, invalid_semver } {
    if (!std.mem.startsWith(u8, api_version, "v")) return .missing_v_prefix;
    var buf: [64]u8 = undefined;
    const sem_version_str = std.fmt.bufPrint(&buf, "{s}.0", .{api_version[1..]}) catch return .invalid_semver;
    _ = std.SemanticVersion.parse(sem_version_str) catch return .invalid_semver;
    return .ok;
}

// CFunction wrappers (bound into Lua tables) forwarding to `instance`.
const lua = struct {
    const err = struct {
        const Inner = struct {
            fn __eq(vm: *zlua.Lua) i32 {
                return instance.errEq(vm);
            }

            fn __gc(vm: *zlua.Lua) i32 {
                return instance.errGc(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return instance.errToString(vm);
            }
        };

        const __eq = zlua.wrap(@This().Inner.__eq);
        const __gc = zlua.wrap(@This().Inner.__gc);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
    };

    const task = struct {
        const Inner = struct {
            fn __index(vm: *zlua.Lua) i32 {
                return instance.taskIndex(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return instance.taskToString(vm);
            }

            fn dependsOn(vm: *zlua.Lua) i32 {
                return instance.taskDependsOnMethod(vm);
            }

            fn runsAfter(vm: *zlua.Lua) i32 {
                return instance.taskRunsAfterMethod(vm);
            }
        };

        const __index = zlua.wrap(@This().Inner.__index);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
        const dependsOn = zlua.wrap(@This().Inner.dependsOn);
        const runsAfter = zlua.wrap(@This().Inner.runsAfter);
    };

    const mutex = struct {
        const Inner = struct {
            fn __index(vm: *zlua.Lua) i32 {
                return instance.mutexIndex(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return instance.mutexToString(vm);
            }

            fn lock(vm: *zlua.Lua) i32 {
                return instance.mutexLockMethod(vm);
            }

            fn unlock(vm: *zlua.Lua) i32 {
                return instance.mutexUnlockMethod(vm);
            }
        };

        const __index = zlua.wrap(@This().Inner.__index);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
        const lock = zlua.wrap(@This().Inner.lock);
        const unlock = zlua.wrap(@This().Inner.unlock);
    };

    const Inner = struct {
        fn buildWrongContext(vm: *zlua.Lua) i32 {
            return instance.buildWrongContext(vm);
        }

        fn runWrongContext(vm: *zlua.Lua) i32 {
            return instance.runWrongContext(vm);
        }

        fn dockerRest(vm: *zlua.Lua) i32 {
            return instance.dockerRest(vm);
        }

        fn dockerRegistryRest(vm: *zlua.Lua) i32 {
            return instance.dockerRegistryRest(vm);
        }

        fn dockerRestRaw(vm: *zlua.Lua) i32 {
            return instance.dockerRestRaw(vm);
        }

        fn dockerRestHijack(vm: *zlua.Lua) i32 {
            return instance.dockerRestHijack(vm);
        }

        fn dockerBuildkit(vm: *zlua.Lua) i32 {
            return instance.dockerBuildkit(vm);
        }

        fn dockerSetHost(vm: *zlua.Lua) i32 {
            return instance.dockerSetHost(vm);
        }

        fn dockerRebindFromEnv(vm: *zlua.Lua) i32 {
            return instance.dockerRebindFromEnv(vm);
        }

        fn newDockerRestTask(vm: *zlua.Lua) i32 {
            return instance.newDockerRestTask(vm);
        }

        fn newRegistryRestTask(vm: *zlua.Lua) i32 {
            return instance.newRegistryRestTask(vm);
        }

        fn newDockerRestRawTask(vm: *zlua.Lua) i32 {
            return instance.newDockerRestRawTask(vm);
        }

        fn newDockerRestHijackTask(vm: *zlua.Lua) i32 {
            return instance.newDockerRestHijackTask(vm);
        }

        fn newDockerBuildkitTask(vm: *zlua.Lua) i32 {
            return instance.newDockerBuildkitTask(vm);
        }

        fn newCustomTask(vm: *zlua.Lua) i32 {
            return instance.newCustomTask(vm);
        }

        fn newMutex(vm: *zlua.Lua) i32 {
            return instance.newMutex(vm);
        }
    };

    const buildWrongContext = zlua.wrap(@This().Inner.buildWrongContext);
    const runWrongContext = zlua.wrap(@This().Inner.runWrongContext);
    const dockerRest = zlua.wrap(@This().Inner.dockerRest);
    const dockerRegistryRest = zlua.wrap(@This().Inner.dockerRegistryRest);
    const dockerRestRaw = zlua.wrap(@This().Inner.dockerRestRaw);
    const dockerRestHijack = zlua.wrap(@This().Inner.dockerRestHijack);
    const dockerBuildkit = zlua.wrap(@This().Inner.dockerBuildkit);
    const dockerSetHost = zlua.wrap(@This().Inner.dockerSetHost);
    const dockerRebindFromEnv = zlua.wrap(@This().Inner.dockerRebindFromEnv);
    const newDockerRestTask = zlua.wrap(@This().Inner.newDockerRestTask);
    const newRegistryRestTask = zlua.wrap(@This().Inner.newRegistryRestTask);
    const newDockerRestRawTask = zlua.wrap(@This().Inner.newDockerRestRawTask);
    const newDockerRestHijackTask = zlua.wrap(@This().Inner.newDockerRestHijackTask);
    const newDockerBuildkitTask = zlua.wrap(@This().Inner.newDockerBuildkitTask);
    const newCustomTask = zlua.wrap(@This().Inner.newCustomTask);
    const newMutex = zlua.wrap(@This().Inner.newMutex);
};

// Process-wide instance; set by the lua module facade before use.
const Lua = @This();

pub var instance: Lua = undefined;

gpa: std.mem.Allocator,
io: std.Io,
vm: *zlua.Lua,
refs: std.ArrayList(i32),
mutex_slots: std.ArrayList(std.Io.Mutex),
// Auto-incremented counter used to mint unique task ids.
next_task_seq: u32,
// True after the build context finishes and the run context begins.
// Task methods that mutate the DAG refuse to run when this is set;
// mutex lock/unlock refuse when it is clear.
in_run: bool,
// Registry ref of the user `report` function, or `ref_nil` if absent.
report_ref: i32,

pub fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    scheduler.init(gpa, io, environ, pool_size);
    ffi.init(gpa, io, environ);
    self.gpa = gpa;
    self.io = io;
    // The Lua VM uses the host GPA directly.  Errno after a foreign call
    // is preserved by mana's FFI layer (snapshot at ffi_call + save/restore
    // around host allocations such as allocAligned), not by wrapping every
    // VM frealloc.  See src/ffi.zig "errno model".
    self.vm = zlua.Lua.init(gpa) catch |err| report.fatal(err, "Occured when initializing main Lua VM", .{});
    self.vm.openLibs();
    self.refs = .empty;
    self.mutex_slots = .empty;
    self.next_task_seq = 0;
    self.in_run = false;
    self.report_ref = zlua.ref_nil;
    // Pool size matches the Io async limit used in main
    // so concurrent custom tasks can each hold a coroutine without
    // unbounded growth.  Must run after openLibs so threads inherit libs.
    scheduler.initLuaPool(self.vm, pool_size);
}

pub fn deinit(self: *@This()) void {
    report.clear();
    if (self.report_ref != zlua.ref_nil) {
        self.vm.unref(zlua.registry_index, self.report_ref);
        self.report_ref = zlua.ref_nil;
    }
    if (user_config_src.len > 0) self.gpa.free(user_config_src);
    for (0..self.refs.items.len) |i| self.vm.unref(zlua.registry_index, self.refs.items[i]);
    self.refs.deinit(self.gpa);
    self.mutex_slots.deinit(self.gpa);
    // Unref pooled threads while the main VM is still alive, then close VM.
    scheduler.deinit();
    self.vm.deinit();
    ffi.deinit();
}

var user_config_src: [:0]const u8 = "";

// Static context installed into report.zig when the user defines `report`.
// `userdata` points at the Lua singleton so the callback can reach the VM.
var report_context: report.Context = .{
    .userdata = undefined,
    .call = callUserReport,
};

fn callUserReport(ctx: *report.Context, level: []const u8, id: []const u8, message: []const u8, details: *const std.json.Value, exit_code: ?u8) report.Action {
    const self: *@This() = @ptrCast(@alignCast(ctx.userdata));
    if (self.report_ref == zlua.ref_nil) return .default;

    const vm = self.vm;
    const top = vm.getTop();
    defer vm.setTop(top);

    // report(rec)
    _ = vm.getIndexRaw(zlua.registry_index, self.report_ref);

    // Build the record table:
    //   { level, id, message, details [, exit_code] }
    // `details` is a structured Lua value (table / scalar / null sentinel)
    // produced by json.push from the std.json.Value built in report.zig.
    vm.createTable(0, 5);
    const rec = vm.getTop();

    _ = vm.pushString(level);
    vm.setField(rec, "level");
    _ = vm.pushString(id);
    vm.setField(rec, "id");
    _ = vm.pushString(message);
    vm.setField(rec, "message");
    json.push(vm, details) catch {
        // Failed to materialise details; fall back to default ZON printer.
        if (vm.getTop() > top) vm.pop(@intCast(vm.getTop() - top));
        return .default;
    };
    vm.setField(rec, "details");
    if (exit_code) |code| {
        vm.pushInteger(@intCast(code));
        vm.setField(rec, "exit_code");
    }

    vm.protectedCall(.{ .args = 1, .results = 1 }) catch {
        // Callback failure must not recurse into report; fall back silently
        // to the default printer for this record.
        if (vm.getTop() > top) vm.pop(@intCast(vm.getTop() - top));
        return .default;
    };

    // Integer return codes: 0/nil -> default, 1 -> handled, 2 -> claim_exit.
    const action: report.Action = blk: {
        if (vm.getTop() == top) break :blk .default;
        if (vm.typeOf(-1) != .number) {
            vm.pop(1);
            break :blk .default;
        }
        const n: i32 = @intCast(vm.toInteger(-1) catch 0);
        vm.pop(1);
        break :blk .fromInt(n);
    };
    return action;
}

// If the user defined a global `report` function, keep a registry ref and
// install it as the log report context.  Non-function values are ignored.
fn bindReportCallback(self: *@This()) void {
    _ = self.vm.getGlobal("report");
    if (self.vm.typeOf(-1) != .function) {
        self.vm.pop(1);
        return;
    }
    if (self.report_ref != zlua.ref_nil) {
        self.vm.unref(zlua.registry_index, self.report_ref);
    }
    self.report_ref = self.vm.ref(zlua.registry_index);
    report_context.userdata = self;
    report.install(&report_context, self.io);
}

// Build context: load the user script, install the *build-only* Lua API,
// then invoke the named rule function so it can register tasks and
// declare dependencies.
//
// Run-only globals (dockerRest, dockerBuildkit) are intentionally bound
// to buildWrongContext so misuse is caught early.  Build-only globals
// (new*Task, newMutex) are the real implementations; dependency and
// mutex lock/unlock are methods on the returned Task / Mutex objects.
// Stack-index constants below document the relative positions used while
// constructing the err / Task / Mutex / build / run metatables.
fn readConfigFile(self: *@This(), path: []const u8) [:0]const u8 {
    const cwd = std.Io.Dir.cwd();
    return cwd.readFileAllocOptions(self.io, path, self.gpa, .unlimited, .of(u8), 0) catch |err| switch (err) {
        error.AccessDenied => report.err(error.LuaAccessDenied, "Not allowed to read configuration file", .{ .path = path }),
        error.IsDir => report.err(error.LuaIsDir, "Configuration path should be a file", .{ .path = path }),
        error.FileNotFound => report.err(error.LuaMissing, "Did not find configuration file", .{ .path = path }),
        error.SymLinkLoop => report.err(error.LuaSymLinkLoop, "Configuration path is a loop symlink", .{ .path = path }),
        else => report.fatal(err, "Occured when reading configuration file", .{ .path = path }),
    };
}

pub fn build(self: *@This(), rule: [:0]const u8, args: []const []const u8, config: ConfigSelection) void {
    if (rule.len == 0) report.err(error.EmptyRule, "Empty rule", .{});

    if (user_config_src.len > 0) self.gpa.free(user_config_src);

    // Explicit CLI path, otherwise read `mana.lua` from the current working directory.
    if (config.path) |path| {
        user_config_src = self.readConfigFile(path);
    } else {
        const cwd = std.Io.Dir.cwd();
        user_config_src = cwd.readFileAllocOptions(self.io, user_config_path, self.gpa, .unlimited, .of(u8), 0) catch |err| switch (err) {
            error.AccessDenied => report.err(error.LuaAccessDenied, "Not allowed to read " ++ user_config_path, .{}),
            error.IsDir => report.err(error.LuaIsDir, user_config_path ++ " should be a file", .{}),
            error.FileNotFound => report.err(error.LuaMissing, "Did not find " ++ user_config_path, .{}),
            error.SymLinkLoop => report.err(error.LuaSymLinkLoop, user_config_path ++ " is a loop symlink", .{}),
            else => report.fatal(err, "Occured when reading " ++ user_config_path, .{}),
        };
    }
    errdefer self.gpa.free(user_config_src);

    const call_script = self.gpa.print(
        \\builder:{s}()
    , .{rule}) catch |err| report.fatal(err, "Occured when formatting calling script", .{});
    defer self.gpa.free(call_script);

    self.vm.pushAny(args) catch |err| report.fatal(err, "Occured when pushing args to main Lua VM stack", .{});
    self.vm.setGlobal("arg");

    // Relative stack positions used while building tables/metatables.
    // Negative indices are stable only for the duration of each
    // consecutive push/set pair below.
    const TOP_OF_STACK = -1;
    const ERR_MT_NPOS = -2;
    const TASK_MT_NPOS = -2;
    const MUTEX_MT_NPOS = -2;
    const BUILD_NS_NPOS = -2;
    const RUN_NS_NPOS = -2;
    const BUILD_INSTANCE_NPOS = -2;
    const BUILD_INSTANCE_LEN = 1;

    self.vm.newTable();
    self.vm.setGlobal(pkg.name);

    json.setGlobals(self.vm);
    ffi.setGlobals(self.vm);

    std.debug.assert(self.vm.getGlobal(pkg.name) == .table);

    // mana is on the stack for the build/run subtable installs below
    self.vm.newTable(); // mana.build
    self.vm.pushFunction(lua.newDockerRestTask);
    self.vm.setField(BUILD_NS_NPOS, "add_docker_rest_task");
    self.vm.pushFunction(lua.newRegistryRestTask);
    self.vm.setField(BUILD_NS_NPOS, "add_registry_rest_task");
    self.vm.pushFunction(lua.newDockerRestRawTask);
    self.vm.setField(BUILD_NS_NPOS, "add_docker_rest_raw_task");
    self.vm.pushFunction(lua.newDockerRestHijackTask);
    self.vm.setField(BUILD_NS_NPOS, "add_docker_rest_hijack_task");
    self.vm.pushFunction(lua.newDockerBuildkitTask);
    self.vm.setField(BUILD_NS_NPOS, "add_docker_buildkit_task");
    self.vm.pushFunction(lua.newCustomTask);
    self.vm.setField(BUILD_NS_NPOS, "add_custom_task");
    self.vm.pushFunction(lua.newMutex);
    self.vm.setField(BUILD_NS_NPOS, "add_mutex");
    self.vm.setField(BUILD_NS_NPOS, "build"); // mana.build = ...

    self.vm.newTable(); // mana.run
    // Run-only functions are wrong-context stubs during build
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "call_docker_rest");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "call_registry_rest");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "call_docker_rest_raw");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "call_docker_rest_hijack");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "call_docker_buildkit");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "docker_set_host");
    self.vm.pushFunction(lua.buildWrongContext);
    self.vm.setField(RUN_NS_NPOS, "docker_rebind_from_env");
    self.vm.setField(RUN_NS_NPOS, "run"); // mana.run = ...
    self.vm.pop(1); // pop mana

    // err metatable: structured errors raised back into Lua
    self.vm.newTable();
    self.vm.pushFunction(lua.err.__eq);
    self.vm.setField(ERR_MT_NPOS, "__eq");
    self.vm.pushFunction(lua.err.__gc);
    self.vm.setField(ERR_MT_NPOS, "__gc");
    self.vm.pushFunction(lua.err.__tostring);
    self.vm.setField(ERR_MT_NPOS, "__tostring");
    self.vm.setField(zlua.registry_index, pkg.name ++ ".Err");

    // Task metatable: userdata returned by mana.build.add_*_task constructors.
    // Methods live on the global table; __index routes field / method
    // lookup (output, status, error_id, depends_on, runs_after).
    self.vm.newTable();
    self.vm.pushFunction(lua.task.__index);
    self.vm.setField(TASK_MT_NPOS, "__index");
    self.vm.pushFunction(lua.task.__tostring);
    self.vm.setField(TASK_MT_NPOS, "__tostring");
    self.vm.pushFunction(lua.task.dependsOn);
    self.vm.setField(TASK_MT_NPOS, "depends_on");
    self.vm.pushFunction(lua.task.runsAfter);
    self.vm.setField(TASK_MT_NPOS, "runs_after");
    self.vm.setField(zlua.registry_index, pkg.name ++ ".Task");

    // Mutex metatable: userdata returned by mana.build.add_mutex.
    self.vm.newTable();
    self.vm.pushFunction(lua.mutex.__index);
    self.vm.setField(MUTEX_MT_NPOS, "__index");
    self.vm.pushFunction(lua.mutex.__tostring);
    self.vm.setField(MUTEX_MT_NPOS, "__tostring");
    self.vm.pushFunction(lua.mutex.lock);
    self.vm.setField(MUTEX_MT_NPOS, "lock");
    self.vm.pushFunction(lua.mutex.unlock);
    self.vm.setField(MUTEX_MT_NPOS, "unlock");
    self.vm.setField(zlua.registry_index, pkg.name ++ ".Mutex");

    // build / run tables become the __index of the instance tables that
    // user rule functions and custom tasks receive as their first argument.
    self.vm.newTable();
    self.vm.pushValue(TOP_OF_STACK);
    self.vm.setField(BUILD_NS_NPOS, "__index");
    self.vm.setGlobal("build");

    self.vm.newTable();
    self.vm.pushValue(TOP_OF_STACK);
    self.vm.setField(RUN_NS_NPOS, "__index");
    self.vm.setGlobal("run");

    self.vm.newTable();
    _ = self.vm.getGlobal("build");
    self.vm.setMetatable(BUILD_INSTANCE_NPOS);

    // Load user config.
    self.loadLuaConfig(user_config_src);

    // Optional user report callback: a global `function report(rec)` in
    // the user config.  No explicit registration API - presence of the
    // function is enough.  Installed before the rule runs so build-time
    // reports are also routed through it.
    self.bindReportCallback();

    _ = self.vm.getGlobal("build");
    if (self.vm.getField(TOP_OF_STACK, rule) != .function) {
        report.err(error.UnknownRule, "Can't find a lua function into the build context with this name", .{ .rule = rule });
    }
    self.vm.remove(BUILD_NS_NPOS);
    self.vm.pushValue(BUILD_INSTANCE_NPOS);
    self.vm.protectedCall(.{ .args = 1, .results = 0 }) catch {
        var msg: [:0]const u8 = "Unknown error";
        var lua_err: ?*report.LuaError = null;
        if (self.vm.getTop() > 0) {
            if (self.vm.typeOf(TOP_OF_STACK) == .userdata) {
                lua_err = self.vm.toUserdata(report.LuaError, TOP_OF_STACK) catch null;
            } else msg = self.vm.toString(TOP_OF_STACK) catch msg;
        }
        self.vm.pop(1);
        if (lua_err) |l| l.raise();
        report.err(error.BuildContextLuaError, "Lua error inside user config", .{ .message = msg });
    };
    self.vm.pop(BUILD_INSTANCE_LEN);
}

// Execute a plain Lua configuration string in the current VM.
fn loadLuaConfig(self: *@This(), source: [:0]const u8) void {
    const TOP_OF_STACK = -1;
    self.vm.doString(source) catch |err| {
        var msg: [:0]const u8 = "Unknown error";
        var lua_err: ?*report.LuaError = null;
        if (self.vm.getTop() > 0) {
            if (self.vm.typeOf(TOP_OF_STACK) == .userdata) {
                lua_err = self.vm.toUserdata(report.LuaError, TOP_OF_STACK) catch null;
            } else msg = self.vm.toString(TOP_OF_STACK) catch msg;
        }
        self.vm.pop(1);
        if (lua_err) |l| l.raise();
        switch (err) {
            error.LuaSyntax, error.LuaRuntime => report.err(error.BuildContextLuaDoString, "Occured when running the build script", .{ .script = source, .msg = msg, .err = @errorName(err) }),
            else => report.fatal(err, "Occured when running the build script", .{ .script = source, .msg = msg }),
        }
    };
}

// Run context: swap the mana.build / mana.run API surface so that
// build-only constructors become wrong-context stubs and the real Docker
// helpers become available, then hand control to the scheduler which
// executes the previously registered task graph and returns an aggregated
// exit code.
// Mutex lock/unlock are methods on Mutex userdata (always bound); they
// refuse to run unless `in_run` is set.  Task dependency methods refuse
// once `in_run` is set.
pub fn run(self: *@This()) report.ExitCode {
    self.in_run = true;

    // mana.build.* -> wrong-context stubs
    _ = self.vm.getGlobal(pkg.name);
    _ = self.vm.getField(-1, "build");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_docker_rest_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_registry_rest_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_docker_rest_raw_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_docker_rest_hijack_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_docker_buildkit_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_custom_task");
    self.vm.pushFunction(lua.runWrongContext);
    self.vm.setField(-2, "add_mutex");
    self.vm.pop(1); // pop mana.build

    // mana.run.* -> real implementations
    _ = self.vm.getField(-1, "run");
    self.vm.pushFunction(lua.dockerRest);
    self.vm.setField(-2, "call_docker_rest");
    self.vm.pushFunction(lua.dockerRegistryRest);
    self.vm.setField(-2, "call_registry_rest");
    self.vm.pushFunction(lua.dockerRestRaw);
    self.vm.setField(-2, "call_docker_rest_raw");
    self.vm.pushFunction(lua.dockerRestHijack);
    self.vm.setField(-2, "call_docker_rest_hijack");
    self.vm.pushFunction(lua.dockerBuildkit);
    self.vm.setField(-2, "call_docker_buildkit");
    self.vm.pushFunction(lua.dockerSetHost);
    self.vm.setField(-2, "docker_set_host");
    self.vm.pushFunction(lua.dockerRebindFromEnv);
    self.vm.setField(-2, "docker_rebind_from_env");
    self.vm.pop(2); // pop mana.run and mana

    return scheduler.run();
}

// Raised when a run-only global is called during the build context.
pub fn buildWrongContext(self: *@This(), vm: *zlua.Lua) i32 {
    _ = .{ self, vm };
    report.lua.err(vm, error.BuildContextWrongContext, "You can't run this function in the build context", .{});
    return 0;
}

// Raised when a build-only global is called during the run context.
pub fn runWrongContext(self: *@This(), vm: *zlua.Lua) i32 {
    _ = .{ self, vm };
    report.lua.err(vm, error.RunContextWrongContext, "You can't run this function in the run context", .{});
    return 0;
}

// Run-context only: issue a synchronous Docker REST request and push
// the JSON response onto the Lua stack.
pub fn dockerRest(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    // Optional 5th argument: string->string map of extra HTTP headers (e.g. X-Registry-Auth).
    const HEADERS = 5;
    const gpa = vm.allocator();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.ClientDockerRestApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.ClientDockerRestEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.ClientDockerRestHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.ClientDockerRestUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.ClientDockerRestUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.ClientDockerRestUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.ClientDockerRestParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .src = .{} });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    // Optional headers table (backward compatible: omitted or nil skips).
    if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) != .nil) {
        if (vm.typeOf(HEADERS) != .table) {
            report.lua.err(vm, error.ClientDockerRestHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(HEADERS) });
        }
        var headers = json.fromLua(vm, HEADERS) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.ClientDockerRestHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        // Values must be strings (X-Registry-Auth is base64 text).
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.ClientDockerRestHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }
    // Happy-path only: JSON in / JSON out. Advanced response modes and body
    // sources live on call_docker_rest_raw / call_docker_rest_hijack.
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{});
    // Recoverable Docker/network errors become Lua errors so the enclosing
    // custom task is marked failed without killing the process.  Allocator
    // / cancellation failures remain process-fatal.
    const output = scheduler.sendRequestValue(&req_body) catch |err| {
        if (scheduler.isTaskScopedRequestError(err)) {
            report.lua.err(vm, err, "Occured when trying to send a request", .{});
        }
        report.fatal(err, "Occured when trying to send a request", .{});
    };
    defer json.free(gpa, @constCast(&output));
    json.push(vm, &output) catch |err| report.fatal(err, "Occured when converting output from Json to Lua value", .{});
    json.free(gpa, &req_body);

    return 1;
}

// Run-context only: HTTP(S) request to an arbitrary registry / OCI host.
// call_registry_rest(base_url, path, method, params [, opts])
//
// On success returns a one-element array with the parsed JSON body (or a
// raw string when the body is not JSON), same shape as call_docker_rest.
//
// On HTTP 401/403 the array element is a structured challenge object:
//   {
//     status = 401 | 403,
//     www_authenticate = "<WWW-Authenticate header value>",  -- optional
//     body = <parsed JSON, raw string, or empty object>
//   }
// This is a normal Lua return value (not an error), so pcall succeeds and
// callers can drive Bearer token acquisition from the challenge without
// string-matching opaque error messages.  Other non-2xx statuses still
// raise a Lua error (RegistryHttpStatus).
pub fn dockerRegistryRest(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const BASE_URL = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const OPTS = 5;
    const gpa = vm.allocator();
    if (vm.typeOf(BASE_URL) != .string) report.lua.err(vm, error.ClientRegistryRestBaseUrlExpectedString, "Registry base_url argument should be a string", .{ .lua_type = vm.typeOf(BASE_URL) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.ClientRegistryRestEndpointExpectedString, "Registry path argument should be a string", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.ClientRegistryRestHttpMethodExpectedString, "HTTP method argument should be a string", .{ .lua_type = vm.typeOf(METHOD) });
    const base_url = vm.toString(BASE_URL) catch |err| report.fatal(err, "Occured when reading registry base_url", .{});
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading registry path", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.ClientRegistryRestUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });

    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.ClientRegistryRestParametersUnsupportedLuaType, "Occured when converting parameters argument", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientRegistryRestParametersUnsupportedLuaKeyType, "Occured when converting parameters argument", .{}),
        else => report.fatal(err, "Occured when converting parameters argument", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.ClientRegistryRestParametersUnexpectedJsonKind, "Parameters argument must be an object", .{ .json_kind = std.meta.activeTag(parameters) });
    }

    var registry_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &registry_body, "base_url", &.{ .string = base_url }) catch |err| report.fatal(err, "Occured when putting base_url", .{});
    json.putOwned(gpa, &registry_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint", .{});
    json.putOwned(gpa, &registry_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method", .{});
    registry_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters", .{});

    if (vm.getTop() >= OPTS and vm.typeOf(OPTS) == .table) {
        _ = vm.getField(OPTS, "headers");
        if (vm.typeOf(-1) != .nil) {
            var headers = json.fromLua(vm, -1) catch |err| switch (err) {
                error.UnsupportedLuaType => report.lua.err(vm, error.ClientRegistryRestHeadersUnsupportedLuaType, "Occured when converting headers", .{}),
                error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientRegistryRestHeadersUnsupportedLuaKeyType, "Occured when converting headers", .{}),
                else => report.fatal(err, "Occured when converting headers", .{}),
            };
            if (std.meta.activeTag(headers) != .object) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.ClientRegistryRestHeadersUnexpectedJsonKind, "headers must be an object", .{ .json_kind = std.meta.activeTag(headers) });
            }
            var hit = headers.object.iterator();
            while (hit.next()) |entry| {
                if (entry.value_ptr.* != .string) {
                    json.free(gpa, &headers);
                    report.lua.err(vm, error.ClientRegistryRestHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
                }
            }
            registry_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers", .{});
        }
        vm.pop(1);
        _ = vm.getField(OPTS, "insecure");
        if (vm.typeOf(-1) == .boolean) {
            const insecure = vm.toBoolean(-1);
            json.putOwned(gpa, &registry_body, "insecure", &.{ .bool = insecure }) catch |err| report.fatal(err, "Occured when putting insecure", .{});
        }
        vm.pop(1);
    }

    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "registry_rest") catch |err| report.fatal(err, "Occured when duping registry_rest key", .{}), registry_body) catch |err| report.fatal(err, "Occured when putting registry_rest body", .{});
    const output = scheduler.sendRequestValue(&req_body) catch |err| {
        if (scheduler.isTaskScopedRequestError(err)) {
            report.lua.err(vm, err, "Occured when trying to send a registry request", .{});
        }
        report.fatal(err, "Occured when trying to send a registry request", .{});
    };
    defer json.free(gpa, @constCast(&output));
    json.push(vm, &output) catch |err| report.fatal(err, "Occured when converting output from Json to Lua value", .{});
    json.free(gpa, &req_body);
    return 1;
}

// Parse optional tagged body table from an options/hijack_opts table at opts_index.
// Accepted shapes:
//   { kind = "file", path = "..." }          -- buffered body_file (size-capped)
//   { kind = "stdin" }                       -- buffered body_stdin (size-capped)
//   { kind = "stream", path = "..." }        -- streaming body_stream from file (no size cap)
//   { kind = "stream_stdin" }                -- streaming body_stream from process stdin (chunked, no size cap)
// On success writes "body_file", "body_stdin", or "body_stream" into docker_rest_body.
// body_stream is preferred for large uploads such as POST /images/load.
fn parseBodyOpt(vm: *zlua.Lua, opts_index: i32, gpa: std.mem.Allocator, docker_rest_body: *std.json.Value) void {
    _ = vm.getField(opts_index, "body");
    defer vm.pop(1);
    if (vm.typeOf(-1) == .nil) return;
    if (vm.typeOf(-1) != .table) {
        report.lua.err(vm, error.ClientDockerRestBodyExpectedTable, "body must be a table { kind = \"file\"|\"stdin\"|\"stream\"|\"stream_stdin\", path? = \"...\" }", .{ .lua_type = vm.typeOf(-1) });
    }
    const body_idx = vm.getTop();
    _ = vm.getField(body_idx, "kind");
    if (vm.typeOf(-1) != .string) {
        const t = vm.typeOf(-1);
        vm.pop(1);
        report.lua.err(vm, error.ClientDockerRestBodyKindExpectedString, "body.kind must be \"file\", \"stdin\", \"stream\", or \"stream_stdin\"", .{ .lua_type = t });
    }
    const kind = vm.toString(-1) catch |err| report.fatal(err, "Occured when reading body.kind", .{});
    vm.pop(1);
    if (std.mem.eql(u8, kind, "file")) {
        _ = vm.getField(body_idx, "path");
        if (vm.typeOf(-1) != .string) {
            const t = vm.typeOf(-1);
            vm.pop(1);
            report.lua.err(vm, error.ClientDockerRestBodyFilePathExpectedString, "body.path must be a string when kind is \"file\"", .{ .lua_type = t });
        }
        const path = vm.toString(-1) catch |err| report.fatal(err, "Occured when reading body.path", .{});
        vm.pop(1);
        json.putOwned(gpa, docker_rest_body, "body_file", &.{ .string = path }) catch |err| report.fatal(err, "Occured when putting body_file into the docker rest request body", .{});
    } else if (std.mem.eql(u8, kind, "stdin")) {
        json.putOwned(gpa, docker_rest_body, "body_stdin", &.{ .bool = true }) catch |err| report.fatal(err, "Occured when putting body_stdin into the docker rest request body", .{});
    } else if (std.mem.eql(u8, kind, "stream")) {
        _ = vm.getField(body_idx, "path");
        if (vm.typeOf(-1) != .string) {
            const t = vm.typeOf(-1);
            vm.pop(1);
            report.lua.err(vm, error.ClientDockerRestBodyFilePathExpectedString, "body.path must be a string when kind is \"stream\"", .{ .lua_type = t });
        }
        const path = vm.toString(-1) catch |err| report.fatal(err, "Occured when reading body.path for stream", .{});
        vm.pop(1);
        json.putOwned(gpa, docker_rest_body, "body_stream", &.{ .string = path }) catch |err| report.fatal(err, "Occured when putting body_stream into the docker rest request body", .{});
    } else if (std.mem.eql(u8, kind, "stream_stdin")) {
        json.putOwned(gpa, docker_rest_body, "body_stream", &.{ .string = "stdin" }) catch |err| report.fatal(err, "Occured when putting body_stream=stdin into the docker rest request body", .{});
    } else {
        report.lua.err(vm, error.ClientDockerRestBodyUnknownKind, "body.kind must be \"file\", \"stdin\", \"stream\", or \"stream_stdin\"", .{ .kind = kind });
    }
}

// Run-context only: REST with response_mode=raw.
// call_docker_rest_raw(api, endpoint, method, params, output_path [, headers] [, opts])
// opts may contain body = { kind = "file"|"stdin"|"stream"|"stream_stdin", path? = "..." }
// stream / stream_stdin write body_stream (no in-process size cap); file / stdin remain buffered.
pub fn dockerRestRaw(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const OUTPUT_PATH = 5;
    const HEADERS = 6;
    const OPTS = 7;
    const gpa = vm.allocator();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.ClientDockerRestRawApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.ClientDockerRestRawEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.ClientDockerRestRawHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    if (vm.typeOf(OUTPUT_PATH) != .string) report.lua.err(vm, error.ClientDockerRestRawOutputPathExpectedString, "output_path argument should be a string", .{ .lua_type = vm.typeOf(OUTPUT_PATH) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.ClientDockerRestRawUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.ClientDockerRestRawUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.ClientDockerRestRawUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    const output_path = vm.toString(OUTPUT_PATH) catch |err| report.fatal(err, "Occured when reading output_path argument", .{});
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestRawParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestRawParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.ClientDockerRestRawParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "response_mode", &.{ .string = "raw" }) catch |err| report.fatal(err, "Occured when putting response_mode into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "output_path", &.{ .string = output_path }) catch |err| report.fatal(err, "Occured when putting output_path into the docker rest request body", .{});

    // Arg 6 may be headers or opts; arg 7 is opts when headers present.
    var headers_idx: i32 = 0;
    var opts_idx: i32 = 0;
    if (vm.getTop() >= OPTS and vm.typeOf(OPTS) == .table) {
        headers_idx = HEADERS;
        opts_idx = OPTS;
    } else if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) == .table) {
        _ = vm.getField(HEADERS, "body");
        const looks_like_opts = vm.typeOf(-1) != .nil;
        vm.pop(1);
        if (looks_like_opts) {
            opts_idx = HEADERS;
        } else {
            headers_idx = HEADERS;
        }
    }
    if (headers_idx != 0) {
        if (vm.typeOf(headers_idx) != .table) report.lua.err(vm, error.ClientDockerRestRawHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(headers_idx) });
        var headers = json.fromLua(vm, headers_idx) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestRawHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestRawHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.ClientDockerRestRawHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.ClientDockerRestRawHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }
    if (opts_idx != 0) {
        vm.pushNil();
        while (vm.next(opts_idx)) {
            if (vm.typeOf(-2) == .string) {
                const key = vm.toString(-2) catch "";
                if (!std.mem.eql(u8, key, "body")) {
                    report.lua.err(vm, error.ClientDockerRestRawUnknownOption, "Unknown option key in opts; only \"body\" is allowed", .{ .key = key });
                }
            }
            vm.pop(1);
        }
        parseBodyOpt(vm, opts_idx, gpa, &docker_rest_body);
    }
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the request body", .{});
    const output = scheduler.sendRequestValue(&req_body) catch |err| {
        if (scheduler.isTaskScopedRequestError(err)) {
            report.lua.err(vm, err, "Occured when trying to send a request", .{});
        }
        report.fatal(err, "Occured when trying to send a request", .{});
    };
    defer json.free(gpa, @constCast(&output));
    json.push(vm, &output) catch |err| report.fatal(err, "Occured when converting output from Json to Lua value", .{});
    json.free(gpa, &req_body);
    return 1;
}

// Run-context only: REST with response_mode=hijack.
// call_docker_rest_hijack(api, endpoint, method, params, hijack_opts [, headers])
pub fn dockerRestHijack(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const HIJACK_OPTS = 5;
    const HEADERS = 6;
    const gpa = vm.allocator();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.ClientDockerRestHijackApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.ClientDockerRestHijackEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.ClientDockerRestHijackHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    if (vm.typeOf(HIJACK_OPTS) != .table) report.lua.err(vm, error.ClientDockerRestHijackOptsExpectedTable, "hijack_opts argument should be a table", .{ .lua_type = vm.typeOf(HIJACK_OPTS) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.ClientDockerRestHijackUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.ClientDockerRestHijackUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.ClientDockerRestHijackUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestHijackParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestHijackParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.ClientDockerRestHijackParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "response_mode", &.{ .string = "hijack" }) catch |err| report.fatal(err, "Occured when putting response_mode into the docker rest request body", .{});

    _ = vm.getField(HIJACK_OPTS, "mode");
    if (vm.typeOf(-1) == .string) {
        const mode = vm.toString(-1) catch |err| report.fatal(err, "Occured when reading hijack_opts.mode", .{});
        if (!std.mem.eql(u8, mode, "collect") and !std.mem.eql(u8, mode, "session")) {
            report.lua.err(vm, error.ClientDockerRestHijackUnknownMode, "hijack_opts.mode must be \"collect\" or \"session\"", .{ .mode = mode });
        }
        json.putOwned(gpa, &docker_rest_body, "hijack_mode", &.{ .string = mode }) catch |err| report.fatal(err, "Occured when putting hijack_mode into the docker rest request body", .{});
    } else if (vm.typeOf(-1) != .nil) report.lua.err(vm, error.ClientDockerRestHijackModeExpectedString, "hijack_opts.mode must be a string", .{ .lua_type = vm.typeOf(-1) });
    vm.pop(1);
    inline for (.{ "tty", "stdio", "stdin", "start_after_attach" }) |key| {
        _ = vm.getField(HIJACK_OPTS, key);
        if (vm.typeOf(-1) == .boolean) {
            const b = vm.toBoolean(-1);
            json.putOwned(gpa, &docker_rest_body, key, &.{ .bool = b }) catch |err| report.fatal(err, "Occured when putting option into the docker rest request body", .{});
        } else if (vm.typeOf(-1) != .nil) report.lua.err(vm, error.ClientDockerRestHijackBoolExpected, "hijack_opts boolean option expected", .{ .lua_type = vm.typeOf(-1) });
        vm.pop(1);
    }
    parseBodyOpt(vm, HIJACK_OPTS, gpa, &docker_rest_body);
    vm.pushNil();
    while (vm.next(HIJACK_OPTS)) {
        if (vm.typeOf(-2) == .string) {
            const key = vm.toString(-2) catch "";
            const allowed = std.mem.eql(u8, key, "mode") or std.mem.eql(u8, key, "tty") or std.mem.eql(u8, key, "stdio") or std.mem.eql(u8, key, "stdin") or std.mem.eql(u8, key, "start_after_attach") or std.mem.eql(u8, key, "body");
            if (!allowed) report.lua.err(vm, error.ClientDockerRestHijackUnknownOption, "Unknown key in hijack_opts", .{ .key = key });
        }
        vm.pop(1);
    }
    if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) != .nil) {
        if (vm.typeOf(HEADERS) != .table) report.lua.err(vm, error.ClientDockerRestHijackHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(HEADERS) });
        var headers = json.fromLua(vm, HEADERS) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerRestHijackHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerRestHijackHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.ClientDockerRestHijackHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.ClientDockerRestHijackHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the request body", .{});
    const output = scheduler.sendRequestValue(&req_body) catch |err| {
        if (scheduler.isTaskScopedRequestError(err)) {
            report.lua.err(vm, err, "Occured when trying to send a request", .{});
        }
        report.fatal(err, "Occured when trying to send a request", .{});
    };
    defer json.free(gpa, @constCast(&output));
    json.push(vm, &output) catch |err| report.fatal(err, "Occured when converting output from Json to Lua value", .{});
    json.free(gpa, &req_body);
    return 1;
}

// Run-context only: issue a synchronous Docker BuildKit build and push
// the JSON response onto the Lua stack.

pub fn dockerBuildkit(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const API_VERSION = 1;
    const CONTEXT = 2;
    const TAG = 3;
    const PARAMETERS = 4;
    const gpa = vm.allocator();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.ClientDockerBuildkitApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(CONTEXT) != .string) report.lua.err(vm, error.ClientDockerBuildkitContextExpectedString, "Docker context argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(CONTEXT) });
    if (vm.typeOf(TAG) != .string) report.lua.err(vm, error.ClientDockerBuildkitTagExpectedString, "Tag argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TAG) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.ClientDockerBuildkitUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.ClientDockerBuildkitUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const context = vm.toString(CONTEXT) catch |err| report.fatal(err, "Occured when reading Docker context argument from main Lua VM stack", .{});
    const tag = vm.toString(TAG) catch |err| report.fatal(err, "Occured when reading tag argument from main Lua VM stack", .{});
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.ClientDockerBuildkitParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.ClientDockerBuildkitParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.ClientDockerBuildkitParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .src = .{} });
    }
    var docker_buildkit_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_buildkit_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker build request body", .{});
    json.putOwned(gpa, &docker_buildkit_body, "ctx", &.{ .string = context }) catch |err| report.fatal(err, "Occured when putting context into the docker build request body", .{});
    json.putOwned(gpa, &docker_buildkit_body, "t", &.{ .string = tag }) catch |err| report.fatal(err, "Occured when putting tag into the docker build request body", .{});
    docker_buildkit_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker build request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker build request body", .{});
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_buildkit") catch |err| report.fatal(err, "Occured when duping docker_buildkit key for the request body", .{}), docker_buildkit_body) catch |err| report.fatal(err, "Occured when putting docker build body into the docker build request body", .{});
    const output = scheduler.sendRequestValue(&req_body) catch |err| {
        if (scheduler.isTaskScopedRequestError(err)) {
            report.lua.err(vm, err, "Occured when trying to send a request", .{});
        }
        report.fatal(err, "Occured when trying to send a request", .{});
    };
    defer json.free(gpa, @constCast(&output));
    json.push(vm, &output) catch |err| report.fatal(err, "Occured when converting output from Json to Lua value", .{});
    json.free(gpa, &req_body);
    return 1;
}

// Run-context: rebind the process-wide Docker client to `host_uri`.
// Example: mana.run.docker_set_host("unix://var/run/docker.sock")
pub fn dockerSetHost(self: *@This(), vm: *zlua.Lua) i32 {
    const HOST = 1;
    if (vm.typeOf(HOST) != .string) report.lua.err(vm, error.ClientDockerSetHostExpectedString, "docker_set_host argument should be a string (DOCKER_HOST URI)", .{ .lua_type = vm.typeOf(HOST) });
    const host_uri = vm.toString(HOST) catch |err| report.fatal(err, "Occured when reading docker_set_host argument", .{});
    scheduler.rebindHost(self.gpa, self.io, host_uri) catch |err| report.lua.err(vm, err, "Failed to rebind Docker host", .{});
    return 0;
}

// Run-context: re-bind DOCKER_HOST from the process environment and rebind.
pub fn dockerRebindFromEnv(self: *@This(), vm: *zlua.Lua) i32 {
    scheduler.rebindFromEnviron(self.gpa, self.io) catch |err| report.lua.err(vm, err, "Failed to rebind Docker host from environment", .{});
    return 0;
}

// --- Task / Mutex userdata helpers ---------------------------------

fn isTaskUserdata(vm: *zlua.Lua, index: i32) bool {
    vm.getMetatable(index) catch return false;
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Task");
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
    vm.pop(2);
    return ok;
}

fn isMutexUserdata(vm: *zlua.Lua, index: i32) bool {
    vm.getMetatable(index) catch return false;
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Mutex");
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
    vm.pop(2);
    return ok;
}

fn requireTaskHandle(self: *@This(), vm: *zlua.Lua, index: i32, comptime err_id: anyerror, comptime msg: []const u8) *TaskHandle {
    _ = self;
    if (!isTaskUserdata(vm, index)) report.lua.err(vm, err_id, msg, .{ .lua_type = vm.typeOf(index) });
    return vm.toUserdata(TaskHandle, index) catch |err| report.fatal(err, "Occured when reading Task userdata", .{});
}

fn requireMutexHandle(self: *@This(), vm: *zlua.Lua, index: i32, comptime err_id: anyerror, comptime msg: []const u8) *MutexHandle {
    _ = self;
    if (!isMutexUserdata(vm, index)) report.lua.err(vm, err_id, msg, .{ .lua_type = vm.typeOf(index) });
    return vm.toUserdata(MutexHandle, index) catch |err| report.fatal(err, "Occured when reading Mutex userdata", .{});
}

// Mint a unique task id (unsigned integer sequence, starting at 1).
// Zero is reserved for the synthetic init root in the scheduler.
fn nextTaskId(self: *@This()) u32 {
    self.next_task_seq += 1;
    return self.next_task_seq;
}

// Push a Task userdata bound to the scheduler node registered under `id`.
fn pushTask(self: *@This(), vm: *zlua.Lua, id: u32) void {
    _ = self;
    const node = scheduler.getTask(id) orelse report.fatal(error.UndefinedTaskId, "Task node missing after registration", .{});
    const ud = vm.newUserdata(TaskHandle, 0);
    ud.* = .{ .node = node };
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Task");
    vm.setMetatable(-2);
}

fn pushMutex(self: *@This(), vm: *zlua.Lua, index: u32) void {
    _ = self;
    const ud = vm.newUserdata(MutexHandle, 0);
    ud.* = .{ .index = index };
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Mutex");
    vm.setMetatable(-2);
}

// Task.__index: exposes `.output` / `.status` / `.error_id` and methods on
// the Task global table (`depends_on`, `runs_after`).
pub fn taskIndex(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const SELF = 1;
    const KEY = 2;
    if (!isTaskUserdata(vm, SELF)) {
        vm.pushNil();
        return 1;
    }
    if (vm.typeOf(KEY) == .string) {
        const key = vm.toString(KEY) catch {
            vm.pushNil();
            return 1;
        };
        const handle = vm.toUserdata(TaskHandle, SELF) catch {
            vm.pushNil();
            return 1;
        };
        const node = handle.node;
        if (std.mem.eql(u8, key, "output")) {
            if (node.getOutputRef()) |output_ref| {
                json.pushRef(vm, output_ref);
            } else {
                const null_val: std.json.Value = .null;
                json.push(vm, &null_val) catch |err| report.fatal(err, "Occured when pushing mana.json.NULL for a missing task output", .{});
            }
            return 1;
        }
        if (std.mem.eql(u8, key, "status")) {
            const st = node.status.load(.acquire);
            _ = vm.pushString(@tagName(st));
            return 1;
        }
        if (std.mem.eql(u8, key, "error_id")) {
            const st = node.status.load(.acquire);
            if (st == .failed) {
                if (node.fail_error) |eid| {
                    _ = vm.pushString(eid);
                    return 1;
                }
            } else if (st == .skipped) {
                _ = vm.pushString("DependencyFailedOrSkipped");
                return 1;
            }
            vm.pushNil();
            return 1;
        }
        if (std.mem.eql(u8, key, "id")) {
            // Prefer .output / .status for script logic.
            _ = vm.pushInteger(@intCast(node.id));
            return 1;
        }
    }
    // Fall through to the Task global table for methods (depends_on, ...).
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Task");
    vm.pushValue(KEY);
    _ = vm.getTable(-2);
    vm.remove(-2); // drop Task table, leave method or nil
    return 1;
}

pub fn taskToString(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    // Do not expose internal task ids in tostring/debug output.
    _ = vm.pushString("Task");
    return 1;
}

// Task:depends_on(parent) - build-context only.
pub fn taskDependsOnMethod(self: *@This(), vm: *zlua.Lua) i32 {
    if (self.in_run) report.lua.err(vm, error.RunContextWrongContext, "You can't run this function in the run context", .{});
    const SELF = 1;
    const PARENT = 2;
    const child = self.requireTaskHandle(vm, SELF, error.TaskDependsOnChildExpectedTask, "Receiver should be a Task object");
    const parent = self.requireTaskHandle(vm, PARENT, error.TaskDependsOnParentExpectedTask, "Parent argument should be a Task object");
    scheduler.taskDependsOn(child.node.id, parent.node.id) catch |err| switch (err) {
        error.UndefinedChildTaskId => report.lua.err(vm, err, "Undefined child task id", .{}),
        error.UndefinedParentTaskId => report.lua.err(vm, err, "Undefined parent task id", .{}),
    };
    return 0;
}

// Task:runs_after(parent) - build-context only.
pub fn taskRunsAfterMethod(self: *@This(), vm: *zlua.Lua) i32 {
    if (self.in_run) report.lua.err(vm, error.RunContextWrongContext, "You can't run this function in the run context", .{});
    const SELF = 1;
    const PARENT = 2;
    const child = self.requireTaskHandle(vm, SELF, error.TaskRunsAfterChildExpectedTask, "Receiver should be a Task object");
    const parent = self.requireTaskHandle(vm, PARENT, error.TaskRunsAfterParentExpectedTask, "Parent argument should be a Task object");
    scheduler.taskRunsAfter(child.node.id, parent.node.id) catch |err| switch (err) {
        error.UndefinedChildTaskId => report.lua.err(vm, err, "Undefined child task id", .{}),
        error.UndefinedParentTaskId => report.lua.err(vm, err, "Undefined parent task id", .{}),
    };
    return 0;
}

// Mutex.__index: routes method lookup to the Mutex global table.
pub fn mutexIndex(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const KEY = 2;
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".Mutex");
    vm.pushValue(KEY);
    _ = vm.getTable(-2);
    vm.remove(-2);
    return 1;
}

pub fn mutexToString(self: *@This(), vm: *zlua.Lua) i32 {
    _ = self;
    const SELF = 1;
    if (!isMutexUserdata(vm, SELF)) {
        _ = vm.pushString("Mutex");
        return 1;
    }
    const handle = vm.toUserdata(MutexHandle, SELF) catch {
        _ = vm.pushString("Mutex");
        return 1;
    };
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "Mutex({d})", .{handle.index}) catch "Mutex";
    _ = vm.pushString(s);
    return 1;
}

// Mutex:lock() - run-context only.
pub fn mutexLockMethod(self: *@This(), vm: *zlua.Lua) i32 {
    if (!self.in_run) report.lua.err(vm, error.BuildContextWrongContext, "You can't run this function in the build context", .{});
    const SELF = 1;
    const handle = self.requireMutexHandle(vm, SELF, error.LockMutexExpectedMutex, "Receiver should be a Mutex object");
    if (handle.index >= self.mutex_slots.items.len) report.lua.err(vm, error.LockMutexMutexIdUnknown, "Unknown mutex", .{ .index = handle.index });
    self.mutex_slots.items[handle.index].lock(self.io) catch |err| report.fatal(err, "Occured when trying to lock a mutex", .{ .index = handle.index });
    return 0;
}

// Mutex:unlock() - run-context only.
pub fn mutexUnlockMethod(self: *@This(), vm: *zlua.Lua) i32 {
    if (!self.in_run) report.lua.err(vm, error.BuildContextWrongContext, "You can't run this function in the build context", .{});
    const SELF = 1;
    const handle = self.requireMutexHandle(vm, SELF, error.UnlockMutexExpectedMutex, "Receiver should be a Mutex object");
    if (handle.index >= self.mutex_slots.items.len) report.lua.err(vm, error.UnlockMutexMutexIdUnknown, "Unknown mutex", .{ .index = handle.index });
    self.mutex_slots.items[handle.index].unlock(self.io);
    return 0;
}

// Build-context only: register a Docker REST request task; returns Task.
pub fn newDockerRestTask(self: *@This(), vm: *zlua.Lua) i32 {
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    // Optional 5th argument: string->string map of extra HTTP headers (e.g. X-Registry-Auth).
    const HEADERS = 5;
    const gpa = vm.allocator();
    const task_id = self.nextTaskId();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.NewDockerRestTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.NewDockerRestTaskEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.NewDockerRestTaskHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.NewDockerRestTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.NewDockerRestTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.NewDockerRestTaskUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.NewDockerRestTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) != .nil) {
        if (vm.typeOf(HEADERS) != .table) {
            report.lua.err(vm, error.NewDockerRestTaskHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(HEADERS) });
        }
        var headers = json.fromLua(vm, HEADERS) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestTaskHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestTaskHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.NewDockerRestTaskHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.NewDockerRestTaskHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }

    // Happy-path only: JSON in / JSON out. Advanced response modes and body
    // sources live on add_docker_rest_raw_task / add_docker_rest_hijack_task.
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker_rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{});
    const input_ref = json.Ref.init(gpa, req_body) catch |err| report.fatal(err, "Occured when wrapping docker rest request body in a refcounted document", .{});
    scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, err, "Duplicated task id", .{}),
    };
    // task_id is a plain unsigned integer key shared with the scheduler.
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: register a registry HTTP(S) REST task; returns Task.
// add_registry_rest_task(base_url, path, method, params [, opts])
pub fn newRegistryRestTask(self: *@This(), vm: *zlua.Lua) i32 {
    const BASE_URL = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const OPTS = 5;
    const gpa = vm.allocator();
    const task_id = self.nextTaskId();
    if (vm.typeOf(BASE_URL) != .string) report.lua.err(vm, error.NewRegistryRestTaskBaseUrlExpectedString, "Registry base_url argument should be a string", .{ .lua_type = vm.typeOf(BASE_URL) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.NewRegistryRestTaskEndpointExpectedString, "Registry path argument should be a string", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.NewRegistryRestTaskHttpMethodExpectedString, "HTTP method argument should be a string", .{ .lua_type = vm.typeOf(METHOD) });
    const base_url = vm.toString(BASE_URL) catch |err| report.fatal(err, "Occured when reading registry base_url", .{});
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading registry path", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.NewRegistryRestTaskUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });

    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.NewRegistryRestTaskParametersUnsupportedLuaType, "Occured when converting parameters", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewRegistryRestTaskParametersUnsupportedLuaKeyType, "Occured when converting parameters", .{}),
        else => report.fatal(err, "Occured when converting parameters", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.NewRegistryRestTaskParametersUnexpectedJsonKind, "Parameters argument must be an object", .{ .json_kind = std.meta.activeTag(parameters) });
    }

    var registry_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &registry_body, "base_url", &.{ .string = base_url }) catch |err| report.fatal(err, "Occured when putting base_url", .{});
    json.putOwned(gpa, &registry_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint", .{});
    json.putOwned(gpa, &registry_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method", .{});
    registry_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters", .{});

    if (vm.getTop() >= OPTS and vm.typeOf(OPTS) == .table) {
        _ = vm.getField(OPTS, "headers");
        if (vm.typeOf(-1) != .nil) {
            var headers = json.fromLua(vm, -1) catch |err| switch (err) {
                error.UnsupportedLuaType => report.lua.err(vm, error.NewRegistryRestTaskHeadersUnsupportedLuaType, "Occured when converting headers", .{}),
                error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewRegistryRestTaskHeadersUnsupportedLuaKeyType, "Occured when converting headers", .{}),
                else => report.fatal(err, "Occured when converting headers", .{}),
            };
            if (std.meta.activeTag(headers) != .object) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.NewRegistryRestTaskHeadersUnexpectedJsonKind, "headers must be an object", .{ .json_kind = std.meta.activeTag(headers) });
            }
            var hit = headers.object.iterator();
            while (hit.next()) |entry| {
                if (entry.value_ptr.* != .string) {
                    json.free(gpa, &headers);
                    report.lua.err(vm, error.NewRegistryRestTaskHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
                }
            }
            registry_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers", .{});
        }
        vm.pop(1);
        _ = vm.getField(OPTS, "insecure");
        if (vm.typeOf(-1) == .boolean) {
            const insecure = vm.toBoolean(-1);
            json.putOwned(gpa, &registry_body, "insecure", &.{ .bool = insecure }) catch |err| report.fatal(err, "Occured when putting insecure", .{});
        }
        vm.pop(1);
    }

    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "registry_rest") catch |err| report.fatal(err, "Occured when duping registry_rest key", .{}), registry_body) catch |err| report.fatal(err, "Occured when putting registry_rest body", .{});
    const input_ref = json.Ref.init(gpa, req_body) catch |err| report.fatal(err, "Occured when wrapping registry rest request body in a refcounted document", .{});
    scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, err, "Duplicated task id", .{}),
    };
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: register a Docker REST raw-response task; returns Task.
// Signature mirrors call_docker_rest_raw.
pub fn newDockerRestRawTask(self: *@This(), vm: *zlua.Lua) i32 {
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const OUTPUT_PATH = 5;
    const HEADERS = 6;
    const OPTS = 7;
    const gpa = vm.allocator();
    const task_id = self.nextTaskId();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.NewDockerRestRawTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.NewDockerRestRawTaskEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.NewDockerRestRawTaskHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    if (vm.typeOf(OUTPUT_PATH) != .string) report.lua.err(vm, error.NewDockerRestRawTaskOutputPathExpectedString, "output_path argument should be a string", .{ .lua_type = vm.typeOf(OUTPUT_PATH) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.NewDockerRestRawTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.NewDockerRestRawTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.NewDockerRestRawTaskUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    const output_path = vm.toString(OUTPUT_PATH) catch |err| report.fatal(err, "Occured when reading output_path argument", .{});
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestRawTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestRawTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.NewDockerRestRawTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "response_mode", &.{ .string = "raw" }) catch |err| report.fatal(err, "Occured when putting response_mode into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "output_path", &.{ .string = output_path }) catch |err| report.fatal(err, "Occured when putting output_path into the docker rest request body", .{});
    var headers_idx: i32 = 0;
    var opts_idx: i32 = 0;
    if (vm.getTop() >= OPTS and vm.typeOf(OPTS) == .table) {
        headers_idx = HEADERS;
        opts_idx = OPTS;
    } else if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) == .table) {
        _ = vm.getField(HEADERS, "body");
        const looks_like_opts = vm.typeOf(-1) != .nil;
        vm.pop(1);
        if (looks_like_opts) opts_idx = HEADERS else headers_idx = HEADERS;
    }
    if (headers_idx != 0) {
        if (vm.typeOf(headers_idx) != .table) report.lua.err(vm, error.NewDockerRestRawTaskHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(headers_idx) });
        var headers = json.fromLua(vm, headers_idx) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestRawTaskHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestRawTaskHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.NewDockerRestRawTaskHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.NewDockerRestRawTaskHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }
    if (opts_idx != 0) {
        vm.pushNil();
        while (vm.next(opts_idx)) {
            if (vm.typeOf(-2) == .string) {
                const key = vm.toString(-2) catch "";
                if (!std.mem.eql(u8, key, "body")) report.lua.err(vm, error.NewDockerRestRawTaskUnknownOption, "Unknown option key in opts; only \"body\" is allowed", .{ .key = key });
            }
            vm.pop(1);
        }
        parseBodyOpt(vm, opts_idx, gpa, &docker_rest_body);
    }
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker_rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{});
    const input_ref = json.Ref.init(gpa, req_body) catch |err| report.fatal(err, "Occured when wrapping docker rest request body in a refcounted document", .{});
    scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, err, "Duplicated task id", .{}),
    };
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: register a Docker REST hijack task; returns Task.
// Signature mirrors call_docker_rest_hijack.
pub fn newDockerRestHijackTask(self: *@This(), vm: *zlua.Lua) i32 {
    const API_VERSION = 1;
    const ENDPOINT = 2;
    const METHOD = 3;
    const PARAMETERS = 4;
    const HIJACK_OPTS = 5;
    const HEADERS = 6;
    const gpa = vm.allocator();
    const task_id = self.nextTaskId();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.NewDockerRestHijackTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(ENDPOINT) != .string) report.lua.err(vm, error.NewDockerRestHijackTaskEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
    if (vm.typeOf(METHOD) != .string) report.lua.err(vm, error.NewDockerRestHijackTaskHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
    if (vm.typeOf(HIJACK_OPTS) != .table) report.lua.err(vm, error.NewDockerRestHijackTaskOptsExpectedTable, "hijack_opts argument should be a table", .{ .lua_type = vm.typeOf(HIJACK_OPTS) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.NewDockerRestHijackTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.NewDockerRestHijackTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const endpoint = vm.toString(ENDPOINT) catch |err| report.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
    const method = vm.toString(METHOD) catch |err| report.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
    if (std.meta.stringToEnum(std.http.Method, method) == null) report.lua.err(vm, error.NewDockerRestHijackTaskUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestHijackTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestHijackTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.NewDockerRestHijackTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_rest_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| report.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| report.fatal(err, "Occured when putting method into the docker rest request body", .{});
    docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
    json.putOwned(gpa, &docker_rest_body, "response_mode", &.{ .string = "hijack" }) catch |err| report.fatal(err, "Occured when putting response_mode into the docker rest request body", .{});
    _ = vm.getField(HIJACK_OPTS, "mode");
    if (vm.typeOf(-1) == .string) {
        const mode = vm.toString(-1) catch |err| report.fatal(err, "Occured when reading hijack_opts.mode", .{});
        if (!std.mem.eql(u8, mode, "collect") and !std.mem.eql(u8, mode, "session")) {
            report.lua.err(vm, error.NewDockerRestHijackTaskUnknownMode, "hijack_opts.mode must be \"collect\" or \"session\"", .{ .mode = mode });
        }
        json.putOwned(gpa, &docker_rest_body, "hijack_mode", &.{ .string = mode }) catch |err| report.fatal(err, "Occured when putting hijack_mode into the docker rest request body", .{});
    } else if (vm.typeOf(-1) != .nil) report.lua.err(vm, error.NewDockerRestHijackTaskModeExpectedString, "hijack_opts.mode must be a string", .{ .lua_type = vm.typeOf(-1) });
    vm.pop(1);
    inline for (.{ "tty", "stdio", "stdin", "start_after_attach" }) |key| {
        _ = vm.getField(HIJACK_OPTS, key);
        if (vm.typeOf(-1) == .boolean) {
            const b = vm.toBoolean(-1);
            json.putOwned(gpa, &docker_rest_body, key, &.{ .bool = b }) catch |err| report.fatal(err, "Occured when putting option into the docker rest request body", .{});
        } else if (vm.typeOf(-1) != .nil) report.lua.err(vm, error.NewDockerRestHijackTaskBoolExpected, "hijack_opts boolean option expected", .{ .lua_type = vm.typeOf(-1) });
        vm.pop(1);
    }
    parseBodyOpt(vm, HIJACK_OPTS, gpa, &docker_rest_body);
    vm.pushNil();
    while (vm.next(HIJACK_OPTS)) {
        if (vm.typeOf(-2) == .string) {
            const key = vm.toString(-2) catch "";
            const allowed = std.mem.eql(u8, key, "mode") or std.mem.eql(u8, key, "tty") or std.mem.eql(u8, key, "stdio") or std.mem.eql(u8, key, "stdin") or std.mem.eql(u8, key, "start_after_attach") or std.mem.eql(u8, key, "body");
            if (!allowed) report.lua.err(vm, error.NewDockerRestHijackTaskUnknownOption, "Unknown key in hijack_opts", .{ .key = key });
        }
        vm.pop(1);
    }
    if (vm.getTop() >= HEADERS and vm.typeOf(HEADERS) != .nil) {
        if (vm.typeOf(HEADERS) != .table) report.lua.err(vm, error.NewDockerRestHijackTaskHeadersExpectedTable, "Headers argument should be a table of string keys to string values", .{ .lua_type = vm.typeOf(HEADERS) });
        var headers = json.fromLua(vm, HEADERS) catch |err| switch (err) {
            error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerRestHijackTaskHeadersUnsupportedLuaType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerRestHijackTaskHeadersUnsupportedLuaKeyType, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
            else => report.fatal(err, "Occured when reading and converting headers argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(headers) != .object) {
            json.free(gpa, &headers);
            report.lua.err(vm, error.NewDockerRestHijackTaskHeadersUnexpectedJsonKind, "Headers argument must be an object json kind", .{ .json_kind = std.meta.activeTag(headers) });
        }
        var hit = headers.object.iterator();
        while (hit.next()) |entry| {
            if (entry.value_ptr.* != .string) {
                json.free(gpa, &headers);
                report.lua.err(vm, error.NewDockerRestHijackTaskHeadersValueExpectedString, "Each headers value must be a string", .{ .key = entry.key_ptr.* });
            }
        }
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "headers") catch |err| report.fatal(err, "Occured when duping headers key for the docker rest request body", .{}), headers) catch |err| report.fatal(err, "Occured when putting headers into the docker rest request body", .{});
    }
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| report.fatal(err, "Occured when duping docker_rest key for the request body", .{}), docker_rest_body) catch |err| report.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{});
    const input_ref = json.Ref.init(gpa, req_body) catch |err| report.fatal(err, "Occured when wrapping docker rest request body in a refcounted document", .{});
    scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, err, "Duplicated task id", .{}),
    };
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: register a Docker BuildKit build task; returns Task.
pub fn newDockerBuildkitTask(self: *@This(), vm: *zlua.Lua) i32 {
    const API_VERSION = 1;
    const CONTEXT = 2;
    const TAG = 3;
    const PARAMETERS = 4;
    const gpa = vm.allocator();
    const task_id = self.nextTaskId();
    if (vm.typeOf(API_VERSION) != .string) report.lua.err(vm, error.NewDockerBuildkitTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
    if (vm.typeOf(CONTEXT) != .string) report.lua.err(vm, error.NewDockerBuildkitTaskContextExpectedString, "Context argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(CONTEXT) });
    if (vm.typeOf(TAG) != .string) report.lua.err(vm, error.NewDockerBuildkitTaskTagExpectedString, "Tag argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TAG) });
    const api_version = vm.toString(API_VERSION) catch |err| report.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
    switch (validateDockerApiVersion(api_version)) {
        .ok => {},
        .missing_v_prefix => report.lua.err(vm, error.NewDockerBuildkitTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
        .invalid_semver => report.lua.err(vm, error.NewDockerBuildkitTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
    }
    const context = vm.toString(CONTEXT) catch |err| report.fatal(err, "Occured when reading context argument from main Lua VM stack", .{});
    const tag = vm.toString(TAG) catch |err| report.fatal(err, "Occured when reading tag argument from main Lua VM stack", .{});
    var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
        error.UnsupportedLuaType => report.lua.err(vm, error.NewDockerBuildkitTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        error.UnsupportedLuaKeyType => report.lua.err(vm, error.NewDockerBuildkitTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        else => report.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
    };
    if (std.meta.activeTag(parameters) != .object) {
        json.free(gpa, &parameters);
        report.lua.err(vm, error.NewDockerBuildkitTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters) });
    }
    var docker_buildkit_body: std.json.Value = .{ .object = .empty };
    json.putOwned(gpa, &docker_buildkit_body, "version", &.{ .string = api_version }) catch |err| report.fatal(err, "Occured when putting version into the docker build request body", .{});
    json.putOwned(gpa, &docker_buildkit_body, "ctx", &.{ .string = context }) catch |err| report.fatal(err, "Occured when putting context into the docker build request body", .{});
    json.putOwned(gpa, &docker_buildkit_body, "t", &.{ .string = tag }) catch |err| report.fatal(err, "Occured when putting tag into the docker build request body", .{});
    docker_buildkit_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| report.fatal(err, "Occured when duping parameters key for the docker build request body", .{}), parameters) catch |err| report.fatal(err, "Occured when putting parameters into the docker build request body", .{});
    var req_body: std.json.Value = .{ .object = .empty };
    req_body.object.put(gpa, gpa.dupe(u8, "docker_buildkit") catch |err| report.fatal(err, "Occured when duping docker_buildkit key for the request body", .{}), docker_buildkit_body) catch |err| report.fatal(err, "Occured when putting docker build body into the docker build request body", .{});
    const input_ref = json.Ref.init(gpa, req_body) catch |err| report.fatal(err, "Occured when wrapping docker buildkit request body in a refcounted document", .{});
    scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, err, "Duplicated task id", .{}),
    };
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: register a custom Lua task; returns Task.
pub fn newCustomTask(self: *@This(), vm: *zlua.Lua) i32 {
    const LUA_FUNCTION = 1;
    const BUILD_DATA = 2;
    const task_id = self.nextTaskId();
    if (vm.typeOf(LUA_FUNCTION) != .function) report.lua.err(vm, error.NewCustomTaskFunctionExpectedFunction, "First argument should be a function from main Lua VM stack", .{ .lua_type = vm.typeOf(LUA_FUNCTION) });

    vm.pushValue(LUA_FUNCTION);
    const func_ref = vm.ref(zlua.registry_index);
    self.refs.append(self.gpa, func_ref) catch |err| report.fatal(err, "Occured when appending Lua ref into array list", .{});

    var build_data_ref: i32 = zlua.ref_nil;
    if (vm.getTop() >= BUILD_DATA and vm.typeOf(BUILD_DATA) != .nil) {
        vm.pushValue(BUILD_DATA);
        build_data_ref = vm.ref(zlua.registry_index);
        self.refs.append(self.gpa, build_data_ref) catch |err| report.fatal(err, "Occured when appending Lua ref into array list", .{});
    }

    scheduler.newCustomTask(task_id, func_ref, build_data_ref) catch |err| switch (err) {
        error.DuplicatedTaskId => report.lua.err(vm, error.DuplicatedTaskId, "Duplicated task id", .{}),
    };
    self.pushTask(vm, task_id);
    return 1;
}

// Build-context only: create a mutex; returns Mutex.
// Assigns a stable dense index; the Mutex lives in `mutex_slots`.
pub fn newMutex(self: *@This(), vm: *zlua.Lua) i32 {
    const index: u32 = @intCast(self.mutex_slots.items.len);
    self.mutex_slots.append(self.gpa, .init) catch |err| report.fatal(err, "Occured when allocating mutex slot", .{ .index = index });
    self.pushMutex(vm, index);
    return 1;
}

pub fn errEq(self: @This(), vm: *zlua.Lua) i32 {
    _ = self;
    const l = 1;
    const r = 2;
    const l_id = blk: {
        vm.getMetatable(l) catch break :blk "";
        _ = vm.getField(zlua.registry_index, pkg.name ++ ".Err");
        const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
        vm.pop(2);
        if (ok) {
            const l_err = vm.toUserdata(report.LuaError, l) catch break :blk "";
            break :blk @errorName(l_err.id);
        } else break :blk vm.toString(l) catch break :blk "";
    };
    const r_id = blk: {
        vm.getMetatable(r) catch break :blk "";
        _ = vm.getField(zlua.registry_index, pkg.name ++ ".Err");
        const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
        vm.pop(2);
        if (ok) {
            const r_err = vm.toUserdata(report.LuaError, r) catch break :blk "";
            break :blk @errorName(r_err.id);
        } else break :blk vm.toString(r) catch break :blk "";
    };

    vm.pushBoolean(if (l_id.len == 0 or r_id.len == 0) false else std.mem.eql(u8, l_id, r_id));
    return 1;
}

pub fn errGc(self: @This(), vm: *zlua.Lua) i32 {
    _ = self;
    const u = vm.toUserdata(report.LuaError, 1) catch return 0;
    u.destroy_fn(u.*);
    u.debug_info = null;
    u.details = null;
    return 0;
}

pub fn errToString(self: @This(), vm: *zlua.Lua) i32 {
    _ = self;
    const ERROR = 1;
    const is_err = blk: {
        vm.getMetatable(ERROR) catch break :blk false;
        _ = vm.getField(zlua.registry_index, pkg.name ++ ".Err");
        const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
        vm.pop(2);
        break :blk ok;
    };
    if (!is_err) report.lua.err(vm, error.FfiErrorIdErrorExpectedError, "Error argument should be an Error object from main Lua VM stack", .{ .lua_type = vm.typeOf(ERROR) });
    const err = vm.toUserdata(report.LuaError, ERROR) catch |e| report.fatal(e, "Occured when getting LuaError userdata", .{});
    _ = vm.pushString(@errorName(err.id));
    return 1;
}
