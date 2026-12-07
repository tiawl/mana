//! Dual-context Lua scripting layer that drives the scheduler from user
//! configuration.
//!
//! Loads the user's `mana.lua` (or Teal) script, exposes a restricted API
//! during the *build* context (task registration, dependency declaration,
//! mutex creation) and a different API during the *run* context (Docker
//! calls, mutex locking, custom-task execution).  Also wires the custom FFI
//! and JSON helpers into the Lua VM.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const log = @import("log");
const scheduler = @import("scheduler");
const build_options = @import("build");

const user_config = struct {
    const lua = build_options.name ++ ".lua";
    const teal = build_options.name ++ ".tl";
};

// Wrap a host allocator so that every alloc / free / resize leaves the
// thread-local errno unchanged.  The stock Lua VM (and its internal
// allocations during ordinary bytecode execution) otherwise clobber errno
// and break the practical guarantee that a C call's errno remains visible
// to the next Lua statement - the same guarantee LuaJIT provides.
const ErrnoPreservingAllocator = struct {
    underlying: std.mem.Allocator,

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
        const self: *ErrnoPreservingAllocator = @ptrCast(@alignCast(ctx));
        const saved = lua.ffi.errnoSave();
        defer lua.ffi.errnoRestore(saved);
        return self.underlying.rawAlloc(len, alignment, ret_addr);
    }

    fn resize(ctx: *anyopaque, buf: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) bool {
        const self: *ErrnoPreservingAllocator = @ptrCast(@alignCast(ctx));
        const saved = lua.ffi.errnoSave();
        defer lua.ffi.errnoRestore(saved);
        return self.underlying.rawResize(buf, alignment, new_len, ret_addr);
    }

    fn remap(ctx: *anyopaque, buf: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) ?[*]u8 {
        const self: *ErrnoPreservingAllocator = @ptrCast(@alignCast(ctx));
        const saved = lua.ffi.errnoSave();
        defer lua.ffi.errnoRestore(saved);
        return self.underlying.rawRemap(buf, alignment, new_len, ret_addr);
    }

    fn free(ctx: *anyopaque, buf: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
        const self: *ErrnoPreservingAllocator = @ptrCast(@alignCast(ctx));
        const saved = lua.ffi.errnoSave();
        defer lua.ffi.errnoRestore(saved);
        self.underlying.rawFree(buf, alignment, ret_addr);
    }

    const vtable: std.mem.Allocator.VTable = .{
        .alloc = alloc,
        .resize = resize,
        .remap = remap,
        .free = free,
    };

    fn allocator(self: *ErrnoPreservingAllocator) std.mem.Allocator {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }
};

var errno_preserving_allocator_instance: ErrnoPreservingAllocator = undefined;

var singleton: Script = undefined;

pub fn init(arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    singleton.init(arena_instance, gpa, io, environ, pool_size);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn build(rule: [:0]const u8, args: []const []const u8) void {
    singleton.build(rule, args);
}

pub fn run() void {
    singleton.run();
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

        fn taskDependsOn(vm: *zlua.Lua) i32 {
            return singleton.taskDependsOn(vm);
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

        fn lockMutex(vm: *zlua.Lua) i32 {
            return singleton.lockMutex(vm);
        }

        fn unlockMutex(vm: *zlua.Lua) i32 {
            return singleton.unlockMutex(vm);
        }
    };

    const buildWrongContext = zlua.wrap(@This().Inner.buildWrongContext);
    const runWrongContext = zlua.wrap(@This().Inner.runWrongContext);
    const dockerRest = zlua.wrap(@This().Inner.dockerRest);
    const dockerBuildkit = zlua.wrap(@This().Inner.dockerBuildkit);
    const taskDependsOn = zlua.wrap(@This().Inner.taskDependsOn);
    const newDockerRestTask = zlua.wrap(@This().Inner.newDockerRestTask);
    const newDockerBuildkitTask = zlua.wrap(@This().Inner.newDockerBuildkitTask);
    const newCustomTask = zlua.wrap(@This().Inner.newCustomTask);
    const newMutex = zlua.wrap(@This().Inner.newMutex);
    const lockMutex = zlua.wrap(@This().Inner.lockMutex);
    const unlockMutex = zlua.wrap(@This().Inner.unlockMutex);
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

// Owns the main Lua VM, registry references, and named mutexes used to
// serialise access to Lua globals across concurrent custom tasks.
//
// Named mutexes use a dense layout: a StringHashMap maps each name to a
// stable u32 index, while the actual `std.Io.Mutex` values live in a
// contiguous ArrayList.  This keeps lock/unlock traffic on tightly packed
// slots (better cache behaviour when many mutexes exist) and shrinks the
// hash-map value from a full Mutex to a u32.  Mutexes are only created in
// the build context and never removed, so indices stay stable for the run.
const Script = struct {
    arena: *std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    vm: *zlua.Lua,
    refs: std.ArrayList(i32),
    mutex_names: std.StringHashMap(u32),
    mutex_slots: std.ArrayList(std.Io.Mutex),

    pub fn init(self: *@This(), arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
        scheduler.init(arena_instance, gpa, io, environ, pool_size);
        lua.ffi.init(arena_instance, gpa, io, environ);
        self.arena = arena_instance;
        self.gpa = gpa;
        self.io = io;
        // Lua's own allocations (during bytecode, GC, stack growth, ...) must
        // not clobber errno left by a foreign call.  Route the VM through an
        // errno-preserving wrapper around the host GPA.
        errno_preserving_allocator_instance = .{ .underlying = gpa };
        self.vm = zlua.Lua.init(errno_preserving_allocator_instance.allocator()) catch |err| log.fatal(err, "Occured when initializing main Lua VM", .{});
        self.vm.openLibs();
        self.refs = .empty;
        self.mutex_names = .init(self.gpa);
        self.mutex_slots = .empty;
        // Pool size matches the Io async limit used in main
        // so concurrent custom tasks can each hold a coroutine without
        // unbounded growth.  Must run after openLibs so threads inherit libs.
        scheduler.initLuaPool(self.vm, pool_size);
    }

    pub fn deinit(self: *@This()) void {
        if (user_config_script.len > 0) self.gpa.free(user_config_script);
        for (0..self.refs.items.len) |i| self.vm.unref(zlua.registry_index, self.refs.items[i]);
        self.refs.deinit(self.gpa);
        var it = self.mutex_names.keyIterator();
        while (it.next()) |key| self.gpa.free(key.*);
        self.mutex_names.deinit();
        self.mutex_slots.deinit(self.gpa);
        // Unref pooled threads while the main VM is still alive, then close VM.
        scheduler.deinit();
        self.vm.deinit();
        lua.ffi.deinit();
    }

    var user_config_script: [:0]const u8 = "";

    // Build context: load the user script, install the *build-only* Lua API,
    // then invoke the named rule function so it can register tasks and
    // declare dependencies.
    //
    // Run-only globals (dockerRest, dockerBuildkit, lockMutex, unlockMutex)
    // are intentionally bound to buildWrongContext so misuse is caught early.
    // Build-only globals (taskDependsOn, new*Task, newMutex) are the real
    // implementations.  Stack-index constants below document the relative
    // positions used while constructing the err / build / run metatables.
    pub fn build(self: @This(), rule: [:0]const u8, args: []const []const u8) void {
        if (rule.len == 0) log.err(error.EmptyRule, "Empty rule", .{});

        const cwd = std.Io.Dir.cwd();
        if (user_config_script.len > 0) self.gpa.free(user_config_script);
        user_config_script = cwd.readFileAllocOptions(self.io, user_config.lua, self.gpa, .unlimited, .of(u8), 0) catch |err| switch (err) {
            error.AccessDenied => log.err(error.ScriptAccessDenied, "Not allowed to read " ++ user_config.lua, .{}),
            error.IsDir => log.err(error.ScriptIsDir, user_config.lua ++ " should be a file", .{}),
            error.FileNotFound => log.err(error.ScriptMissing, "Did not found " ++ user_config.lua, .{}),
            error.SymLinkLoop => log.err(error.ScriptSymLinkLoop, user_config.lua ++ " is a loop symlink", .{}),
            else => log.fatal(err, "Occured when reading " ++ user_config.lua, .{}),
        };
        errdefer self.gpa.free(user_config_script);

        const call_script = self.gpa.print(
            \\builder:{s}()
        , .{rule}) catch |err| log.fatal(err, "Occured when formatting calling script", .{});
        defer self.gpa.free(call_script);

        self.vm.pushAny(args) catch |err| log.fatal(err, "Occured when pushing args to main Lua VM stack", .{});
        self.vm.setGlobal("arg");
        json.setGlobals(self.vm);

        // --- install build-context API surface ---
        // Run-only functions -> wrong-context stubs
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setGlobal("dockerRest");
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setGlobal("dockerBuildkit");
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setGlobal("lockMutex");
        self.vm.pushFunction(lua.buildWrongContext);
        self.vm.setGlobal("unlockMutex");

        // Build-only functions -> real implementations
        self.vm.pushFunction(lua.taskDependsOn);
        self.vm.setGlobal("taskDependsOn");
        self.vm.pushFunction(lua.newDockerRestTask);
        self.vm.setGlobal("newDockerRestTask");
        self.vm.pushFunction(lua.newDockerBuildkitTask);
        self.vm.setGlobal("newDockerBuildkitTask");
        self.vm.pushFunction(lua.newCustomTask);
        self.vm.setGlobal("newCustomTask");
        self.vm.pushFunction(lua.newMutex);
        self.vm.setGlobal("newMutex");

        // Relative stack positions used while building tables/metatables.
        // Negative indices are stable only for the duration of each
        // consecutive push/set pair below.
        const TOP_OF_STACK = -1;
        const ERRTABLE_NPOS = -2;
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

        self.vm.doString(user_config_script) catch |err| {
            var msg: [:0]const u8 = "Unknown error";
            var lua_err: ?*log.LuaError = null;
            if (self.vm.getTop() > 0) {
                if (self.vm.typeOf(TOP_OF_STACK) == .userdata) {
                    lua_err = self.vm.toUserdata(log.LuaError, TOP_OF_STACK) catch null;
                } else msg = self.vm.toString(TOP_OF_STACK) catch msg;
            }
            self.vm.pop(1);
            if (lua_err) |l| l.raise();
            switch (err) {
                error.LuaSyntax, error.LuaRuntime => log.err(error.BuildContextLuaDoString, "Occured when running the build script", .{ .script = user_config_script, .msg = msg, .err = @errorName(err) }),
                else => log.fatal(err, "Occured when running the build script", .{ .script = user_config_script, .msg = msg }),
            }
        };

        _ = self.vm.getGlobal("build");
        if (self.vm.getField(TOP_OF_STACK, rule) != .function) {
            log.err(error.UnknownRule, "Can't find a lua function into the build context with this name", .{ .rule = rule });
        }
        self.vm.remove(BUILDTABLE_NPOS);
        self.vm.pushValue(BUILD_INSTANCE_NPOS);
        self.vm.protectedCall(.{ .args = 1, .results = 0 }) catch {
            var msg: [:0]const u8 = "Unknown error";
            var lua_err: ?*log.LuaError = null;
            if (self.vm.getTop() > 0) {
                if (self.vm.typeOf(TOP_OF_STACK) == .userdata) {
                    lua_err = self.vm.toUserdata(log.LuaError, TOP_OF_STACK) catch null;
                } else msg = self.vm.toString(TOP_OF_STACK) catch msg;
            }
            self.vm.pop(1);
            if (lua_err) |l| l.raise();
            log.err(error.BuildContextLuaError, "Lua error inside user config", .{ .message = msg });
        };
        self.vm.pop(BUILD_INSTANCE_LEN);
    }

    // Run context: swap the global API surface so that build-only functions
    // become wrong-context stubs and the real Docker / mutex implementations
    // become available, then hand control to the scheduler which executes
    // the previously registered task graph.
    pub fn run(self: @This()) void {
        // Build-only functions -> wrong-context stubs
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setGlobal("taskDependsOn");
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setGlobal("newDockerRestTask");
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setGlobal("newDockerBuildkitTask");
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setGlobal("newCustomTask");
        self.vm.pushFunction(lua.runWrongContext);
        self.vm.setGlobal("newMutex");

        // Run-only functions -> real implementations
        self.vm.pushFunction(lua.dockerRest);
        self.vm.setGlobal("dockerRest");
        self.vm.pushFunction(lua.dockerBuildkit);
        self.vm.setGlobal("dockerBuildkit");
        self.vm.pushFunction(lua.lockMutex);
        self.vm.setGlobal("lockMutex");
        self.vm.pushFunction(lua.unlockMutex);
        self.vm.setGlobal("unlockMutex");

        lua.ffi.setRunGlobals(self.vm, lua.runWrongContext);

        scheduler.run();
    }

    // Raised when a run-only global is called during the build context.
    pub fn buildWrongContext(self: *@This(), vm: *zlua.Lua) i32 {
        _ = .{ self, vm };
        log.lua.err(vm, error.BuildContextWrongContext, "You can't run this function in the build context", .{});
        return 0;
    }

    // Raised when a build-only global is called during the run context.
    pub fn runWrongContext(self: *@This(), vm: *zlua.Lua) i32 {
        _ = .{ self, vm };
        log.lua.err(vm, error.RunContextWrongContext, "You can't run this function in the run context", .{});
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
        if (vm.typeOf(API_VERSION) != .string) log.lua.err(vm, error.ClientDockerRestApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
        if (vm.typeOf(ENDPOINT) != .string) log.lua.err(vm, error.ClientDockerRestEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(ENDPOINT) });
        if (vm.typeOf(METHOD) != .string) log.lua.err(vm, error.ClientDockerRestHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(METHOD) });
        const api_version = vm.toString(API_VERSION) catch |err| log.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
        switch (validateDockerApiVersion(api_version)) {
            .ok => {},
            .missing_v_prefix => log.lua.err(vm, error.ClientDockerRestUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
            .invalid_semver => log.lua.err(vm, error.ClientDockerRestUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
        }
        const endpoint = vm.toString(ENDPOINT) catch |err| log.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{});
        const method = vm.toString(METHOD) catch |err| log.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{});
        if (std.meta.stringToEnum(std.http.Method, method) == null) log.lua.err(vm, error.ClientDockerRestUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .method = method });
        var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
            error.UnsupportedLuaType => log.lua.err(vm, error.ClientDockerRestParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => log.lua.err(vm, error.ClientDockerRestParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
            else => log.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(parameters) != .object) {
            json.free(gpa, &parameters);
            log.lua.err(vm, error.ClientDockerRestParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .src = .{} });
        }
        var docker_rest_body: std.json.Value = .{ .object = .empty };
        json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| log.fatal(err, "Occured when putting version into the docker rest request body", .{});
        json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| log.fatal(err, "Occured when putting endpoint into the docker rest request body", .{});
        json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| log.fatal(err, "Occured when putting method into the docker rest request body", .{});
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| log.fatal(err, "Occured when duping parameters key for the docker rest request body", .{}), parameters) catch |err| log.fatal(err, "Occured when putting parameters into the docker rest request body", .{});
        var req_body: std.json.Value = .{ .object = .empty };
        req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| log.fatal(err, "Occured when duping docker rest key for the request body", .{}), docker_rest_body) catch |err| log.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{});
        const output = scheduler.sendRequestValue(&req_body) catch |err| log.fatal(err, "Occured when trying to send a request", .{});
        defer json.free(gpa, @constCast(&output));
        json.push(vm, &output) catch |err| log.fatal(err, "Occured when converting output from Json to Lua value", .{});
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
        if (vm.typeOf(API_VERSION) != .string) log.lua.err(vm, error.ClientDockerBuildkitApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(API_VERSION) });
        if (vm.typeOf(CONTEXT) != .string) log.lua.err(vm, error.ClientDockerBuildkitContextExpectedString, "Docker context argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(CONTEXT) });
        if (vm.typeOf(TAG) != .string) log.lua.err(vm, error.ClientDockerBuildkitTagExpectedString, "Tag argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TAG) });
        const api_version = vm.toString(API_VERSION) catch |err| log.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{});
        switch (validateDockerApiVersion(api_version)) {
            .ok => {},
            .missing_v_prefix => log.lua.err(vm, error.ClientDockerBuildkitUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .version = api_version }),
            .invalid_semver => log.lua.err(vm, error.ClientDockerBuildkitUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .version = api_version }),
        }
        const context = vm.toString(CONTEXT) catch |err| log.fatal(err, "Occured when reading Docker context argument from main Lua VM stack", .{});
        const tag = vm.toString(TAG) catch |err| log.fatal(err, "Occured when reading tag argument from main Lua VM stack", .{});
        var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
            error.UnsupportedLuaType => log.lua.err(vm, error.ClientDockerBuildkitParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
            error.UnsupportedLuaKeyType => log.lua.err(vm, error.ClientDockerBuildkitParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
            else => log.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{}),
        };
        if (std.meta.activeTag(parameters) != .object) {
            json.free(gpa, &parameters);
            log.lua.err(vm, error.ClientDockerBuildkitParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .src = .{} });
        }
        var docker_buildkit_body: std.json.Value = .{ .object = .empty };
        json.putOwned(gpa, &docker_buildkit_body, "version", &.{ .string = api_version }) catch |err| log.fatal(err, "Occured when putting version into the docker build request body", .{});
        json.putOwned(gpa, &docker_buildkit_body, "ctx", &.{ .string = context }) catch |err| log.fatal(err, "Occured when putting context into the docker build request body", .{});
        json.putOwned(gpa, &docker_buildkit_body, "t", &.{ .string = tag }) catch |err| log.fatal(err, "Occured when putting tag into the docker build request body", .{});
        docker_buildkit_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| log.fatal(err, "Occured when duping parameters key for the docker build request body", .{}), parameters) catch |err| log.fatal(err, "Occured when putting parameters into the docker build request body", .{});
        var req_body: std.json.Value = .{ .object = .empty };
        req_body.object.put(gpa, gpa.dupe(u8, "docker_buildkit") catch |err| log.fatal(err, "Occured when duping docker_buildkit key for the request body", .{}), docker_buildkit_body) catch |err| log.fatal(err, "Occured when putting docker build body into the docker build request body", .{});
        const output = scheduler.sendRequestValue(&req_body) catch |err| log.fatal(err, "Occured when trying to send a request", .{});
        defer json.free(gpa, @constCast(&output));
        json.push(vm, &output) catch |err| log.fatal(err, "Occured when converting output from Json to Lua value", .{});
        json.free(gpa, &req_body);
        return 1;
    }

    // Build-context only: declare that the task named by CHILD_ID must
    // finish before the task named by PARENT_ID may run.
    pub fn taskDependsOn(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CHILD_ID = 1;
        const PARENT_ID = 2;
        if (vm.typeOf(CHILD_ID) != .string) log.lua.err(vm, error.TaskDependsOnChildIdExpectedString, "Child argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(CHILD_ID) });
        const child_id = vm.toString(CHILD_ID) catch |err| log.fatal(err, "Occured when reading child argument from main Lua VM stack", .{});
        if (vm.typeOf(PARENT_ID) != .string) log.lua.err(vm, error.TaskDependsOnParentIdExpectedString, "Parent argument should be a string from main Lua VM stack", .{ .id = child_id, .lua_type = vm.typeOf(PARENT_ID) });
        const parent_id = vm.toString(PARENT_ID) catch |err| log.fatal(err, "Occured when reading parent argument from main Lua VM stack", .{ .id = child_id });
        scheduler.taskDependsOn(child_id, parent_id) catch |err| switch (err) {
            error.UndefinedChildTaskId => log.lua.err(vm, err, "Undefined child task id", .{ .task = child_id }),
            error.UndefinedParentTaskId => log.lua.err(vm, err, "Undefined parent task id", .{ .task = parent_id }),
        };
        return 0;
    }

    // Build-context only: register a Docker REST request task.
    pub fn newDockerRestTask(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        const TASK_ID = 1;
        const API_VERSION = 2;
        const ENDPOINT = 3;
        const METHOD = 4;
        const PARAMETERS = 5;
        const gpa = vm.allocator();
        if (vm.typeOf(TASK_ID) != .string) log.lua.err(vm, error.NewDockerRestTaskTaskIdExpectedString, "Task id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TASK_ID) });
        const task_id = vm.toString(TASK_ID) catch |err| log.fatal(err, "Occured when reading task id argument from main Lua VM stack", .{});
        if (vm.typeOf(API_VERSION) != .string) log.lua.err(vm, error.NewDockerRestTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(API_VERSION) });
        if (vm.typeOf(ENDPOINT) != .string) log.lua.err(vm, error.NewDockerRestTaskEndpointExpectedString, "Docker endpoint argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(ENDPOINT) });
        if (vm.typeOf(METHOD) != .string) log.lua.err(vm, error.NewDockerRestTaskHttpMethodExpectedString, "HTTP method argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(METHOD) });
        const api_version = vm.toString(API_VERSION) catch |err| log.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{ .task = task_id });
        switch (validateDockerApiVersion(api_version)) {
            .ok => {},
            .missing_v_prefix => log.lua.err(vm, error.NewDockerRestTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .task = task_id, .version = api_version }),
            .invalid_semver => log.lua.err(vm, error.NewDockerRestTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .task = task_id, .version = api_version }),
        }
        const endpoint = vm.toString(ENDPOINT) catch |err| log.fatal(err, "Occured when reading Docker endpoint argument from main Lua VM stack", .{ .task = task_id });
        const method = vm.toString(METHOD) catch |err| log.fatal(err, "Occured when reading HTTP method argument from main Lua VM stack", .{ .task = task_id });
        if (std.meta.stringToEnum(std.http.Method, method) == null) log.lua.err(vm, error.NewDockerRestTaskUnknownHttpMethod, "HTTP method argument is not a known HTTP method", .{ .task = task_id, .method = method });
        var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
            error.UnsupportedLuaType => log.lua.err(vm, error.NewDockerRestTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
            error.UnsupportedLuaKeyType => log.lua.err(vm, error.NewDockerRestTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
            else => log.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
        };
        if (std.meta.activeTag(parameters) != .object) {
            json.free(gpa, &parameters);
            log.lua.err(vm, error.NewDockerRestTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .task = task_id });
        }
        var docker_rest_body: std.json.Value = .{ .object = .empty };
        json.putOwned(gpa, &docker_rest_body, "version", &.{ .string = api_version }) catch |err| log.fatal(err, "Occured when putting version into the docker rest request body", .{ .task = task_id });
        json.putOwned(gpa, &docker_rest_body, "endpoint", &.{ .string = endpoint }) catch |err| log.fatal(err, "Occured when putting endpoint into the docker rest request body", .{ .task = task_id });
        json.putOwned(gpa, &docker_rest_body, "method", &.{ .string = method }) catch |err| log.fatal(err, "Occured when putting method into the docker rest request body", .{ .task = task_id });
        docker_rest_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| log.fatal(err, "Occured when duping parameters key for the docker rest request body", .{ .task = task_id }), parameters) catch |err| log.fatal(err, "Occured when putting parameters into the docker rest request body", .{ .task = task_id });
        var req_body: std.json.Value = .{ .object = .empty };
        req_body.object.put(gpa, gpa.dupe(u8, "docker_rest") catch |err| log.fatal(err, "Occured when duping docker_rest key for the request body", .{ .task = task_id }), docker_rest_body) catch |err| log.fatal(err, "Occured when putting docker rest body into the docker rest request body", .{ .task = task_id });
        // Transfer ownership into a refcounted document; the task holds the retain.
        // On DuplicatedTaskId, addTask already deinits the task (which releases
        // input_ref) - do not release again here.
        const input_ref = json.Ref.init(gpa, req_body) catch |err| log.fatal(err, "Occured when wrapping docker rest request body in a refcounted document", .{ .task = task_id });
        scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
            error.DuplicatedTaskId => log.lua.err(vm, err, "Duplicated task id", .{ .task = task_id }),
        };
        return 0;
    }

    // Build-context only: register a Docker BuildKit build task.
    pub fn newDockerBuildkitTask(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        const TASK_ID = 1;
        const API_VERSION = 2;
        const CONTEXT = 3;
        const TAG = 4;
        const PARAMETERS = 5;
        const gpa = vm.allocator();
        if (vm.typeOf(TASK_ID) != .string) log.lua.err(vm, error.NewDockerBuildkitTaskTaskIdExpectedString, "Task id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TASK_ID) });
        const task_id = vm.toString(TASK_ID) catch |err| log.fatal(err, "Occured when reading task id argument from main Lua VM stack", .{});
        if (vm.typeOf(API_VERSION) != .string) log.lua.err(vm, error.NewDockerBuildkitTaskApiVersionExpectedString, "Docker API version argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(API_VERSION) });
        if (vm.typeOf(CONTEXT) != .string) log.lua.err(vm, error.NewDockerBuildkitTaskContextExpectedString, "Context argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(CONTEXT) });
        if (vm.typeOf(TAG) != .string) log.lua.err(vm, error.NewDockerBuildkitTaskTagExpectedString, "Tag argument should be a string from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(TAG) });
        const api_version = vm.toString(API_VERSION) catch |err| log.fatal(err, "Occured when reading Docker API version argument from main Lua VM stack", .{ .task = task_id });
        switch (validateDockerApiVersion(api_version)) {
            .ok => {},
            .missing_v_prefix => log.lua.err(vm, error.NewDockerBuildkitTaskUnknownDockerApiVersion, "Docker API version argument must start with 'v'", .{ .task = task_id, .version = api_version }),
            .invalid_semver => log.lua.err(vm, error.NewDockerBuildkitTaskUnknownDockerApiVersion, "Docker API version argument is not a valid version", .{ .task = task_id, .version = api_version }),
        }
        const ctx = vm.toString(CONTEXT) catch |err| log.fatal(err, "Occured when reading context argument from main Lua VM stack", .{ .task = task_id });
        const t = vm.toString(TAG) catch |err| log.fatal(err, "Occured when reading tag argument from main Lua VM stack", .{ .task = task_id });
        var parameters = json.fromLua(vm, PARAMETERS) catch |err| switch (err) {
            error.UnsupportedLuaType => log.lua.err(vm, error.NewDockerBuildkitTaskParametersUnsupportedLuaType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
            error.UnsupportedLuaKeyType => log.lua.err(vm, error.NewDockerBuildkitTaskParametersUnsupportedLuaKeyType, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
            else => log.fatal(err, "Occured when reading and converting to Json the parameters argument from main Lua VM stack", .{ .task = task_id }),
        };
        if (std.meta.activeTag(parameters) != .object) {
            json.free(gpa, &parameters);
            log.lua.err(vm, error.NewDockerBuildkitTaskParametersUnexpectedJsonKind, "Parameters argument must be an object json kind", .{ .json_kind = std.meta.activeTag(parameters), .task = task_id });
        }
        var docker_buildkit_body: std.json.Value = .{ .object = .empty };
        json.putOwned(gpa, &docker_buildkit_body, "version", &.{ .string = api_version }) catch |err| log.fatal(err, "Occured when putting version into the docker build request body", .{ .task = task_id });
        json.putOwned(gpa, &docker_buildkit_body, "ctx", &.{ .string = ctx }) catch |err| log.fatal(err, "Occured when putting context into the docker build request body", .{ .task = task_id });
        json.putOwned(gpa, &docker_buildkit_body, "t", &.{ .string = t }) catch |err| log.fatal(err, "Occured when putting tag into the docker build request body", .{ .task = task_id });
        docker_buildkit_body.object.put(gpa, gpa.dupe(u8, "parameters") catch |err| log.fatal(err, "Occured when duping parameters key for the docker build request body", .{ .task = task_id }), parameters) catch |err| log.fatal(err, "Occured when putting parameters into the docker build request body", .{ .task = task_id });
        var req_body: std.json.Value = .{ .object = .empty };
        req_body.object.put(gpa, gpa.dupe(u8, "docker_buildkit") catch |err| log.fatal(err, "Occured when duping docker_buildkit key for the request body", .{ .task = task_id }), docker_buildkit_body) catch |err| log.fatal(err, "Occured when putting docker buildkit body into the docker buildkit request body", .{ .task = task_id });
        // Transfer ownership into a refcounted document; the task holds the retain.
        // On DuplicatedTaskId, addTask already deinits the task (which releases
        // input_ref) - do not release again here.
        const input_ref = json.Ref.init(gpa, req_body) catch |err| log.fatal(err, "Occured when wrapping docker buildkit request body in a refcounted document", .{ .task = task_id });
        scheduler.newRequestTask(task_id, input_ref) catch |err| switch (err) {
            error.DuplicatedTaskId => log.lua.err(vm, err, "Duplicated task id", .{ .task = task_id }),
        };
        return 0;
    }

    // Build-context only: register a custom Lua task.
    // The function and optional build-data are stored as registry references
    // so they remain reachable when the task later runs on a pooled coroutine.
    pub fn newCustomTask(self: *@This(), vm: *zlua.Lua) i32 {
        const TASK_ID = 1;
        const LUA_FUNCTION = 2;
        const BUILD_DATA = 3;
        if (vm.typeOf(TASK_ID) != .string) log.lua.err(vm, error.NewCustomTaskTaskIdExpectedString, "Task id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(TASK_ID) });
        const task_id = vm.toString(TASK_ID) catch |err| log.fatal(err, "Occured when reading task id argument from main Lua VM stack", .{});
        if (vm.typeOf(LUA_FUNCTION) != .function) log.lua.err(vm, error.NewCustomTaskFunctionExpectedFunction, "Second argument should be a function from main Lua VM stack", .{ .task = task_id, .lua_type = vm.typeOf(LUA_FUNCTION) });

        vm.pushValue(LUA_FUNCTION);
        const func_ref = vm.ref(zlua.registry_index);
        self.refs.append(self.gpa, func_ref) catch |err| log.fatal(err, "Occured when appending Lua ref into array list", .{ .task = task_id });

        var build_data_ref: i32 = zlua.ref_nil;
        if (vm.getTop() >= BUILD_DATA and vm.typeOf(BUILD_DATA) != .nil) {
            vm.pushValue(BUILD_DATA);
            build_data_ref = vm.ref(zlua.registry_index);
            self.refs.append(self.gpa, build_data_ref) catch |err| log.fatal(err, "Occured when appending Lua ref into array list", .{ .task = task_id });
        }

        scheduler.newCustomTask(task_id, func_ref, build_data_ref) catch |err| switch (err) {
            error.DuplicatedTaskId => log.lua.err(vm, error.DuplicatedTaskId, "Duplicated task id", .{ .task = task_id }),
        };
        return 0;
    }

    // Build-context only: create a named mutex that custom tasks can later
    // lock/unlock in the run context to serialise access to shared Lua globals.
    // Assigns a stable dense index; the Mutex lives in `mutex_slots`.
    pub fn newMutex(self: *@This(), vm: *zlua.Lua) i32 {
        const MUTEX_ID = 1;
        if (vm.typeOf(MUTEX_ID) != .string) log.lua.err(vm, error.NewMutexMutexIdExpectedString, "Mutex id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(MUTEX_ID) });
        const mutex_id = vm.toString(MUTEX_ID) catch |err| log.fatal(err, "Occured when reading mutex id argument from main Lua VM stack", .{});
        if (self.mutex_names.contains(mutex_id)) log.lua.err(vm, error.NewMutexMutexIdAlreadyExists, "This mutex ID already exists", .{ .mutex = mutex_id });
        const duped = self.gpa.dupe(u8, mutex_id) catch |err| log.fatal(err, "Occured when duping the mutex id", .{ .mutex = mutex_id });
        const index: u32 = @intCast(self.mutex_slots.items.len);
        self.mutex_slots.append(self.gpa, .init) catch |err| log.fatal(err, "Occured when allocating mutex slot", .{ .mutex = mutex_id });
        self.mutex_names.put(duped, index) catch |err| {
            // Roll back the slot so names and slots stay in sync.
            _ = self.mutex_slots.pop();
            self.gpa.free(duped);
            log.fatal(err, "Occured when adding the mutex", .{ .mutex = mutex_id });
        };
        return 0;
    }

    // Run-context only: acquire a previously created named mutex.
    // Lookup is name -> dense index, then lock the packed slot.
    pub fn lockMutex(self: *@This(), vm: *zlua.Lua) i32 {
        const MUTEX_ID = 1;
        if (vm.typeOf(MUTEX_ID) != .string) log.lua.err(vm, error.LockMutexMutexIdExpectedString, "Mutex id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(MUTEX_ID) });
        const mutex_id = vm.toString(MUTEX_ID) catch |err| log.fatal(err, "Occured when reading mutex id argument from main Lua VM stack", .{});
        const index = self.mutex_names.get(mutex_id) orelse log.lua.err(vm, error.LockMutexMutexIdUnknown, "Unknown mutex id", .{ .mutex = mutex_id });
        self.mutex_slots.items[index].lock(self.io) catch |err| log.fatal(err, "Occured when trying to lock a mutex", .{ .mutex = mutex_id });
        return 0;
    }

    // Run-context only: release a previously acquired named mutex.
    pub fn unlockMutex(self: *@This(), vm: *zlua.Lua) i32 {
        const MUTEX_ID = 1;
        if (vm.typeOf(MUTEX_ID) != .string) log.lua.err(vm, error.UnlockMutexMutexIdExpectedString, "Mutex id argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(MUTEX_ID) });
        const mutex_id = vm.toString(MUTEX_ID) catch |err| log.fatal(err, "Occured when reading mutex id argument from main Lua VM stack", .{});
        const index = self.mutex_names.get(mutex_id) orelse log.lua.err(vm, error.UnlockMutexMutexIdUnknown, "Unknown mutex id", .{ .mutex = mutex_id });
        self.mutex_slots.items[index].unlock(self.io);
        return 0;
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
                const l_err = vm.toUserdata(log.LuaError, l) catch break :blk "";
                break :blk @errorName(l_err.id);
            } else break :blk vm.toString(l) catch break :blk "";
        };
        const r_id = blk: {
            vm.getMetatable(r) catch break :blk "";
            _ = vm.getGlobal("err");
            const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
            vm.pop(2);
            if (ok) {
                const r_err = vm.toUserdata(log.LuaError, r) catch break :blk "";
                break :blk @errorName(r_err.id);
            } else break :blk vm.toString(r) catch break :blk "";
        };

        vm.pushBoolean(if (l_id.len == 0 or r_id.len == 0) false else std.mem.eql(u8, l_id, r_id));
        return 1;
    }

    pub fn errGc(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const u = vm.toUserdata(log.LuaError, 1) catch return 0;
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
        if (!is_err) log.lua.err(vm, error.FfiErrorIdErrorExpectedError, "Error argument should be an Error object from main Lua VM stack", .{ .lua_type = vm.typeOf(ERROR) });
        const err = vm.toUserdata(log.LuaError, ERROR) catch |e| log.fatal(e, "Occured when getting LuaError userdata", .{});
        _ = vm.pushString(@errorName(err.id));
        return 1;
    }
};
