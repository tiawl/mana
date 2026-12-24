//! Dual-context Lua scripting layer that drives the scheduler from user
//! configuration.
//!
//! Loads the user's `mana.lua` script, exposes a restricted API
//! under the `mana` namespace during the *build* context
//! (`mana.build.add_*_task` / `mana.build.add_mutex` constructors that return
//! `Task` and `Mutex` userdata; dependencies via `Task:depends_on`) and a
//! different API during the *run* context (`mana.run.call_docker_*`,
//! `Mutex:lock` / `Mutex:unlock`, custom-task execution).  Also wires the
//! custom FFI (`mana.ffi`) and JSON helpers into the Lua VM.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const scheduler = @import("scheduler");
const build_options = @import("build");

// Optional explicit config path from CLI (`-f` / `--file`).
// When `path` is null, the loader reads `mana.lua` from the current working directory.
pub const ConfigSelection = struct {
    path: ?[:0]const u8 = null,
};

const user_config = struct {
    const lua = build_options.name ++ ".lua";
};

var singleton: Script = undefined;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    singleton.init(gpa, io, environ, pool_size);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn build(rule: [:0]const u8, args: []const []const u8, config: ConfigSelection) void {
    singleton.build(rule, args, config);
}

pub fn run() report.ExitCode {
    return singleton.run();
}

// Thin CFunction wrappers that forward into the Script singleton.
// Separating the zlua.wrap layer from the real methods keeps the Lua
// binding surface in one place and makes the dual-context swap (build vs
// run) a matter of which of these functions is installed as a global.
const lua = struct {
    const ffi = @import("ffi");

    // Metamethods for the `err` userdata that Lua scripts receive when a
    // structured error is raised from Zig.
    const err = struct {
        const Inner = struct {
            fn __eq(vm: *zlua.Lua) i32 {
                return singleton.errEq(vm);
            }

            fn __gc(vm: *zlua.Lua) i32 {
                return singleton.errGc(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return singleton.errToString(vm);
            }
        };

        const __eq = zlua.wrap(@This().Inner.__eq);
        const __gc = zlua.wrap(@This().Inner.__gc);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
    };

    // Metamethods / methods for the `Task` userdata returned by new*Task.
    const task = struct {
        const Inner = struct {
            fn __index(vm: *zlua.Lua) i32 {
                return singleton.taskIndex(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return singleton.taskToString(vm);
            }

            fn dependsOn(vm: *zlua.Lua) i32 {
                return singleton.taskDependsOnMethod(vm);
            }

            fn runsAfter(vm: *zlua.Lua) i32 {
                return singleton.taskRunsAfterMethod(vm);
            }
        };

        const __index = zlua.wrap(@This().Inner.__index);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
        const dependsOn = zlua.wrap(@This().Inner.dependsOn);
        const runsAfter = zlua.wrap(@This().Inner.runsAfter);
    };

    // Metamethods / methods for the `Mutex` userdata returned by newMutex.
    const mutex = struct {
        const Inner = struct {
            fn __index(vm: *zlua.Lua) i32 {
                return singleton.mutexIndex(vm);
            }

            fn __tostring(vm: *zlua.Lua) i32 {
                return singleton.mutexToString(vm);
            }

            fn lock(vm: *zlua.Lua) i32 {
                return singleton.mutexLockMethod(vm);
            }

            fn unlock(vm: *zlua.Lua) i32 {
                return singleton.mutexUnlockMethod(vm);
            }
        };

        const __index = zlua.wrap(@This().Inner.__index);
        const __tostring = zlua.wrap(@This().Inner.__tostring);
        const lock = zlua.wrap(@This().Inner.lock);
        const unlock = zlua.wrap(@This().Inner.unlock);
    };

    const Inner = struct {
        // Stubs installed under the *opposite* context's function names so
        // that calling a run-only API during build (or vice-versa) raises a
        // clear Lua error instead of silently doing the wrong thing.
        fn buildWrongContext(vm: *zlua.Lua) i32 {
            return singleton.buildWrongContext(vm);
        }

        fn runWrongContext(vm: *zlua.Lua) i32 {
            return singleton.runWrongContext(vm);
        }

        fn dockerRest(vm: *zlua.Lua) i32 {
            return singleton.dockerRest(vm);
        }

        fn dockerBuildkit(vm: *zlua.Lua) i32 {
            return singleton.dockerBuildkit(vm);
        }

        fn newDockerRestTask(vm: *zlua.Lua) i32 {
            return singleton.newDockerRestTask(vm);
        }

        fn newDockerBuildkitTask(vm: *zlua.Lua) i32 {
            return singleton.newDockerBuildkitTask(vm);
        }

        fn newCustomTask(vm: *zlua.Lua) i32 {
            return singleton.newCustomTask(vm);
        }

        fn newMutex(vm: *zlua.Lua) i32 {
            return singleton.newMutex(vm);
        }
    };

    const buildWrongContext = zlua.wrap(@This().Inner.buildWrongContext);
    const runWrongContext = zlua.wrap(@This().Inner.runWrongContext);
    const dockerRest = zlua.wrap(@This().Inner.dockerRest);
    const dockerBuildkit = zlua.wrap(@This().Inner.dockerBuildkit);
    const newDockerRestTask = zlua.wrap(@This().Inner.newDockerRestTask);
    const newDockerBuildkitTask = zlua.wrap(@This().Inner.newDockerBuildkitTask);
    const newCustomTask = zlua.wrap(@This().Inner.newCustomTask);
    const newMutex = zlua.wrap(@This().Inner.newMutex);
};

// Opaque handles stored inside Lua userdata.
const TaskHandle = struct {
    // Borrowed pointer to the scheduler DAG node; stable for the process
    // lifetime (tasks are never removed after registration).
    node: *scheduler.Task,
};

const MutexHandle = struct {
    index: u32,
};

// Validates a Docker API version string of the form `vMAJOR.MINOR`.
// Returns `.ok`, `.missing_v_prefix`, or `.invalid_semver`.
fn validateDockerApiVersion(api_version: []const u8) enum { ok, missing_v_prefix, invalid_semver } {
    if (!std.mem.startsWith(u8, api_version, "v")) return .missing_v_prefix;
    var buf: [64]u8 = undefined;
    const sem_version_str = std.fmt.bufPrint(&buf, "{s}.0", .{api_version[1..]}) catch return .invalid_semver;
    _ = std.SemanticVersion.parse(sem_version_str) catch return .invalid_semver;
    return .ok;
}

// Owns the main Lua VM, registry references, and mutex slots used to
// serialise access to Lua globals across concurrent custom tasks.
//
// Mutexes are anonymous dense slots: each `newMutex()` allocates the next
// index in `mutex_slots` and returns a `Mutex` userdata holding that index.
// Tasks are likewise anonymous at construction: each `new*Task()` gets an
// auto-generated stable id (`task_N`) used for the DAG, reports, and the
// `outputs` table key; the constructor returns a `Task` userdata so scripts
// express dependencies via `:depends_on` and read results via `.output` / `.status` / `.error_id`.
// Mutexes and tasks are only created in the build context and never removed,
// so indices and ids stay stable for the run.
const Script = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    vm: *zlua.Lua,
    refs: std.ArrayList(i32),
    mutex_slots: std.ArrayList(std.Io.Mutex),
    // Auto-incremented counter used to mint unique task ids (`task_N`).
    next_task_seq: u32,
    // True after the build context finishes and the run context begins.
    // Task methods that mutate the DAG refuse to run when this is set;
    // mutex lock/unlock refuse when it is clear.
    in_run: bool,
    // Registry ref of the user `report` function, or `ref_nil` if absent.
    report_ref: i32,

    pub fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
        scheduler.init(gpa, io, environ, pool_size);
        lua.ffi.init(gpa, io, environ);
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
        if (user_config_script.len > 0) self.gpa.free(user_config_script);
        for (0..self.refs.items.len) |i| self.vm.unref(zlua.registry_index, self.refs.items[i]);
        self.refs.deinit(self.gpa);
        self.mutex_slots.deinit(self.gpa);
        // Unref pooled threads while the main VM is still alive, then close VM.
        scheduler.deinit();
        self.vm.deinit();
        lua.ffi.deinit();
    }

    var user_config_script: [:0]const u8 = "";

    // Static context installed into report.zig when the user defines `report`.
    // `userdata` points at the Script singleton so the callback can reach the VM.
    var report_context: report.Context = .{
        .userdata = undefined,
        .call = callUserReport,
    };

    fn callUserReport(ctx: *report.Context, level: []const u8, id: []const u8, message: []const u8, details: []const u8, exit_code: ?u8) report.Action {
        const self: *Script = @ptrCast(@alignCast(ctx.userdata));
        if (self.report_ref == zlua.ref_nil) return .default;

        const vm = self.vm;
        const top = vm.getTop();
        defer vm.setTop(top);

        // report(rec)
        _ = vm.getIndexRaw(zlua.registry_index, self.report_ref);

        // Build the record table:
        //   { level, id, message, details [, exit_code] }
        vm.createTable(0, 5);
        const rec = vm.getTop();

        _ = vm.pushString(level);
        vm.setField(rec, "level");
        _ = vm.pushString(id);
        vm.setField(rec, "id");
        _ = vm.pushString(message);
        vm.setField(rec, "message");
        _ = vm.pushString(details);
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

        // Integer return codes: 0/nil ->  default, 1 ->  handled, 2 ->  claim_exit.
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
            error.AccessDenied => report.err(error.ScriptAccessDenied, "Not allowed to read configuration file", .{ .path = path }),
            error.IsDir => report.err(error.ScriptIsDir, "Configuration path should be a file", .{ .path = path }),
            error.FileNotFound => report.err(error.ScriptMissing, "Did not find configuration file", .{ .path = path }),
            error.SymLinkLoop => report.err(error.ScriptSymLinkLoop, "Configuration path is a loop symlink", .{ .path = path }),
            else => report.fatal(err, "Occured when reading configuration file", .{ .path = path }),
        };
    }

    pub fn build(self: *@This(), rule: [:0]const u8, args: []const []const u8, config: ConfigSelection) void {
        if (rule.len == 0) report.err(error.EmptyRule, "Empty rule", .{});

        if (user_config_script.len > 0) self.gpa.free(user_config_script);

        // Explicit CLI path, otherwise read `mana.lua` from the current working directory.
        if (config.path) |path| {
            user_config_script = self.readConfigFile(path);
        } else {
            const cwd = std.Io.Dir.cwd();
            user_config_script = cwd.readFileAllocOptions(self.io, user_config.lua, self.gpa, .unlimited, .of(u8), 0) catch |err| switch (err) {
                error.AccessDenied => report.err(error.ScriptAccessDenied, "Not allowed to read " ++ user_config.lua, .{}),
                error.IsDir => report.err(error.ScriptIsDir, user_config.lua ++ " should be a file", .{}),
                error.FileNotFound => report.err(error.ScriptMissing, "Did not find " ++ user_config.lua, .{}),
                error.SymLinkLoop => report.err(error.ScriptSymLinkLoop, user_config.lua ++ " is a loop symlink", .{}),
                else => report.fatal(err, "Occured when reading " ++ user_config.lua, .{}),
            };
        }
        errdefer self.gpa.free(user_config_script);

        const call_script = self.gpa.print(
            \\builder:{s}()
        , .{rule}) catch |err| report.fatal(err, "Occured when formatting calling script", .{});
        defer self.gpa.free(call_script);

        self.vm.pushAny(args) catch |err| report.fatal(err, "Occured when pushing args to main Lua VM stack", .{});
        self.vm.setGlobal("arg");
        json.setGlobals(self.vm);

        // --- install build-context API surface under mana.{build,run,ffi} ---
        // Ensure the top-level mana table exists (ffi.setBuildGlobals will also
        // attach mana.ffi to it).
        self.vm.newTable();
        self.vm.setGlobal("mana");

        // mana.build / mana.run subtables
        _ = self.vm.getGlobal("mana");
        self.vm.newTable(); // mana.build
        self.vm.pushFunction(lua.newDockerRestTask);
        self.vm.setField(-2, "add_docker_rest_task");
        self.vm.pushFunction(lua.newDockerBuildkitTask);
        self.vm.setField(-2, "add_docker_buildkit_task");
        self.vm.pushFunction(lua.newCustomTask);
        self.vm.setField(-2, "add_custom_task");
        self.vm.pushFunction(lua.newMutex);
        self.vm.setField(-2, "add_mutex");
        self.vm.setField(-2, "build"); // mana.build = ...

        self.vm.newTable(); // mana.run
        // Run-only functions are wrong-context stubs during build
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setField(-2, "call_docker_rest");
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setField(-2, "call_docker_buildkit");
        self.vm.setField(-2, "run"); // mana.run = ...
        self.vm.pop(1); // pop mana

        // Relative stack positions used while building tables/metatables.
        // Negative indices are stable only for the duration of each
        // consecutive push/set pair below.
        const TOP_OF_STACK = -1;
        const ERRTABLE_NPOS = -2;
        const TASKTABLE_NPOS = -2;
        const MUTEXTABLE_NPOS = -2;
        const BUILDTABLE_NPOS = -2;
        const RUNTABLE_NPOS = -2;
        const BUILD_INSTANCE_NPOS = -2;
        const BUILD_INSTANCE_LEN = 1;

        lua.ffi.setBuildGlobals(self.vm);

        // err metatable: structured errors raised back into Lua
        self.vm.newTable();
        self.vm.pushFunction(lua.err.__eq);
        self.vm.setField(ERRTABLE_NPOS, "__eq");
        self.vm.pushFunction(lua.err.__gc);
        self.vm.setField(ERRTABLE_NPOS, "__gc");
        self.vm.pushFunction(lua.err.__tostring);
        self.vm.setField(ERRTABLE_NPOS, "__tostring");
        self.vm.setGlobal("err");

        // Task metatable: userdata returned by mana.build.add_*_task constructors.
        // Methods live on the global table; __index routes field / method
        // lookup (output, status, error_id, depends_on, runs_after).
        self.vm.newTable();
        self.vm.pushFunction(lua.task.__index);
        self.vm.setField(TASKTABLE_NPOS, "__index");
        self.vm.pushFunction(lua.task.__tostring);
        self.vm.setField(TASKTABLE_NPOS, "__tostring");
        self.vm.pushFunction(lua.task.dependsOn);
        self.vm.setField(TASKTABLE_NPOS, "depends_on");
        self.vm.pushFunction(lua.task.runsAfter);
        self.vm.setField(TASKTABLE_NPOS, "runs_after");
        self.vm.setGlobal("Task");

        // Mutex metatable: userdata returned by mana.build.add_mutex.
        self.vm.newTable();
        self.vm.pushFunction(lua.mutex.__index);
        self.vm.setField(MUTEXTABLE_NPOS, "__index");
        self.vm.pushFunction(lua.mutex.__tostring);
        self.vm.setField(MUTEXTABLE_NPOS, "__tostring");
        self.vm.pushFunction(lua.mutex.lock);
        self.vm.setField(MUTEXTABLE_NPOS, "lock");
        self.vm.pushFunction(lua.mutex.unlock);
        self.vm.setField(MUTEXTABLE_NPOS, "unlock");
        self.vm.setGlobal("Mutex");

        // build / run tables become the __index of the instance tables that
        // user rule functions and custom tasks receive as their first argument.
        self.vm.newTable();
        self.vm.pushValue(TOP_OF_STACK);
        self.vm.setField(BUILDTABLE_NPOS, "__index");
        self.vm.setGlobal("build");

        self.vm.newTable();
        self.vm.pushValue(TOP_OF_STACK);
        self.vm.setField(RUNTABLE_NPOS, "__index");
        self.vm.setGlobal("run");

        self.vm.newTable();
        _ = self.vm.getGlobal("build");
        self.vm.setMetatable(BUILD_INSTANCE_NPOS);

        // Load user config.
        self.loadLuaConfig(user_config_script);

        // Optional user report callback: a global `function report(rec)` in
        // the user config.  No explicit registration API - presence of the
        // function is enough.  Installed before the rule runs so build-time
        // reports are also routed through it.
        self.bindReportCallback();

        _ = self.vm.getGlobal("build");
        if (self.vm.getField(TOP_OF_STACK, rule) != .function) {
            report.err(error.UnknownRule, "Can't find a lua function into the build context with this name", .{ .rule = rule });
        }
        self.vm.remove(BUILDTABLE_NPOS);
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
        _ = self.vm.getGlobal("mana");
        _ = self.vm.getField(-1, "build");
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setField(-2, "add_docker_rest_task");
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
        self.vm.pushFunction(lua.dockerBuildkit);
        self.vm.setField(-2, "call_docker_buildkit");
        self.vm.pop(2); // pop mana.run and mana

        lua.ffi.setRunGlobals(self.vm, lua.runWrongContext);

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

    // --- Task / Mutex userdata helpers ---------------------------------

    fn isTaskUserdata(vm: *zlua.Lua, index: i32) bool {
        vm.getMetatable(index) catch return false;
        _ = vm.getGlobal("Task");
        const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
        vm.pop(2);
        return ok;
    }

    fn isMutexUserdata(vm: *zlua.Lua, index: i32) bool {
        vm.getMetatable(index) catch return false;
        _ = vm.getGlobal("Mutex");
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
        _ = vm.getGlobal("Task");
        vm.setMetatable(-2);
    }

    fn pushMutex(self: *@This(), vm: *zlua.Lua, index: u32) void {
        _ = self;
        const ud = vm.newUserdata(MutexHandle, 0);
        ud.* = .{ .index = index };
        _ = vm.getGlobal("Mutex");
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
                    json.push(vm, &null_val) catch |err| report.fatal(err, "Occured when pushing JSON_NULL for a missing task output", .{});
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
        _ = vm.getGlobal("Task");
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
        _ = vm.getGlobal("Mutex");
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
            _ = vm.getGlobal("err");
            const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
            vm.pop(2);
            if (ok) {
                const l_err = vm.toUserdata(report.LuaError, l) catch break :blk "";
                break :blk @errorName(l_err.id);
            } else break :blk vm.toString(l) catch break :blk "";
        };
        const r_id = blk: {
            vm.getMetatable(r) catch break :blk "";
            _ = vm.getGlobal("err");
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
            _ = vm.getGlobal("err");
            const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
            vm.pop(2);
            break :blk ok;
        };
        if (!is_err) report.lua.err(vm, error.FfiErrorIdErrorExpectedError, "Error argument should be an Error object from main Lua VM stack", .{ .lua_type = vm.typeOf(ERROR) });
        const err = vm.toUserdata(report.LuaError, ERROR) catch |e| report.fatal(e, "Occured when getting LuaError userdata", .{});
        _ = vm.pushString(@errorName(err.id));
        return 1;
    }
};
