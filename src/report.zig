//! Structured, colourised reporting and process termination.
//!
//! Defines the severity levels (verbose/debug/note/info/warning/error/fatal)
//! used throughout mana, maps them to process exit codes, and provides both
//! non-terminating reporters and noreturn helpers, plus a Lua-facing
//! `LuaError` userdata that carries source location and structured details
//! when a script fails.
//!
//! Intended import name is `report`, so public names avoid a redundant
//! `report.` prefix (e.g. `fail`, not `report.fail`).

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const pkg = @import("pkg");

const Color = enum {
    red,
    orange,
    yellow,
    green,
    cyan,
    blue,
    purple,
    pink,

    fn esc(self: @This()) []const u8 {
        return switch (self) {
            .red => "\x1b[38;5;196m",
            .orange => "\x1b[38;5;208m",
            .yellow => "\x1b[38;5;226m",
            .green => "\x1b[38;5;46m",
            .cyan => "\x1b[38;5;51m",
            .blue => "\x1b[38;5;33m",
            .purple => "\x1b[38;5;93m",
            .pink => "\x1b[38;5;201m",
        };
    }
};

// Process exit status used by the noreturn helpers below.
//
//   ok / warn -> 0  (warnings are non-fatal; the process continues or exits cleanly)
//   err       -> 1  (reproducible user/script error; user can fix it)
//   fatal     -> 2  (internal / unreproducible failure; open an issue)
//   info      -> 3  (clean early exit after --help / --version)
//
// Severity levels themselves (verbose/debug/note/info/warning/error/fatal)
// are described in DOC.md; only error and fatal terminate the process here.
pub const ExitCode = enum {
    ok,
    err,
    fatal,
    info,
    warn,

    pub fn backingInt(self: @This()) u8 {
        return switch (self) {
            .ok => 0,
            .err => 1,
            .fatal => 2,
            .info => 3,
            .warn => @This().ok.backingInt(),
        };
    }
};

fn init(writer: *std.Io.Writer) struct { std.zon.Serializer, std.Io.Terminal } {
    return .{
        .{
            .writer = writer,
            .options = .{ .whitespace = true },
        },
        .{
            .writer = writer,
            .mode = .escape_codes,
        },
    };
}

fn NonError(comptime Details: type, comptime color: Color, comptime name: [:0]const u8) type {
    return struct {
        details: Details,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var serializer, var term = init(writer);
            writer.writeAll(color.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            try outer.field(name, self.details, .{});
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
}

fn Info(comptime Details: type) type {
    return NonError(Details, Color.green, "info");
}

fn Note(comptime Details: type) type {
    return NonError(Details, Color.cyan, "note");
}

fn Debug(comptime Details: type) type {
    return NonError(Details, Color.blue, "debug");
}

fn Verbose(comptime Details: type) type {
    return NonError(Details, Color.purple, "verbose");
}

// Build a colourised, ZON-formatted log record type for a given severity.
// `tips` is an optional fixed string appended to fatal records (issue URL).
fn LevelMessage(comptime level_name: []const u8, comptime color: Color, comptime tips: ?[]const u8) fn (comptime Details: type) type {
    return struct {
        fn Type(comptime Details: type) type {
            return struct {
                id: anyerror,
                message: []const u8,
                details: Details,

                pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
                    var serializer, var term = init(writer);
                    writer.writeAll(color.esc()) catch return error.WriteFailed;
                    var outer = try serializer.beginStruct(.{});
                    var inner = try outer.beginStructField(level_name, .{});
                    try inner.fieldPrefix("id");
                    try serializer.ident(@errorName(self.id));
                    try inner.field("message", self.message, .{});
                    try inner.field("details", self.details, .{});
                    if (comptime tips) |t| try inner.field("tips", t, .{});
                    try inner.end();
                    try outer.end();
                    term.setColor(.reset) catch return error.WriteFailed;
                }
            };
        }
    }.Type;
}

const Warning = LevelMessage("warning", .yellow, null);
const Error = LevelMessage("error", .red, null);
const Fatal = LevelMessage("fatal", .orange, "Please open an issue here: " ++ pkg.issue_tracker_url);

// Non-terminating printers.  warn/debug return to the caller; the noreturn
// wrappers err() / fatal() below print and then exit.
pub const Logger = struct {
    pub fn err(e: anyerror, message: []const u8, details: anytype) void {
        std.debug.print("{f}\n", .{Error(@TypeOf(details)){
            .id = e,
            .message = message,
            .details = details,
        }});
    }

    pub fn fatal(e: anyerror, message: []const u8, details: anytype) void {
        std.debug.print("{f}\n", .{Fatal(@TypeOf(details)){
            .id = e,
            .message = message,
            .details = details,
        }});
    }

    pub fn warn(e: anyerror, message: []const u8, details: anytype) void {
        std.debug.print("{f}\n", .{Warning(@TypeOf(details)){
            .id = e,
            .message = message,
            .details = details,
        }});
    }

    pub fn info(details: anytype) void {
        std.debug.print("{f}\n", .{Info(@TypeOf(details)){ .details = details }});
    }

    pub fn note(details: anytype) void {
        std.debug.print("{f}\n", .{Note(@TypeOf(details)){ .details = details }});
    }

    pub fn debug(details: anytype) void {
        std.debug.print("{f}\n", .{Debug(@TypeOf(details)){ .details = details }});
    }

    pub fn verbose(details: anytype) void {
        std.debug.print("{f}\n", .{Verbose(@TypeOf(details)){ .details = details }});
    }
};

// Non-terminating public entry points (always go through the user callback when installed).

// User report callback
//
// If the user's mana.lua defines a global `function report(rec) ... end`, the
// scripting layer installs a Context.  Every structured record passes
// through that callback before (or instead of) the default ZON printer.
//
// `rec.details` is a **Lua table** (or JSON null) built from the Zig details
// value via std.json (Zig -> JSON text -> std.json.Value -> json.push).  The
// default ZON printer does **not** use this table; it formats the original
// Zig value when the callback returns 0 / is absent.
//
// Integer return codes from `report`:
//   0 (or nil / non-integer)  default     - mana prints the ZON record;
//                                           termination policy unchanged
//   1                         handled     - skip mana's printer; termination
//                                           policy unchanged
//   2                         claim_exit  - skip mana's printer AND skip
//                                           mana's process exit for this
//                                           event.  The callback is
//                                           then responsible for calling
//                                           os.exit if the process should die.
//
// For non-terminating reporters (`fail` / `severe` / `LuaError.consume`),
// claim_exit only suppresses the printer; the scheduler still marks the task
// failed and continues the DAG.  claim_exit matters for process-level
// `err` / `fatal` and for the final aggregated `exit()`.

pub const Action = enum(i32) {
    default = 0,
    handled = 1,
    claim_exit = 2,

    pub fn fromInt(n: i32) Action {
        return switch (n) {
            1 => .handled,
            2 => .claim_exit,
            else => .default,
        };
    }

    pub fn skipPrint(self: @This()) bool {
        return self != .default;
    }

    pub fn skipExit(self: @This()) bool {
        return self == .claim_exit;
    }
};

// Installed by the scripting layer when a global `report` function exists.
//
// `call` receives structured `details` as a `std.json.Value` so the scripting
// layer can push a real Lua table (via json.push).  The default ZON printer
// never uses this value - it always formats the original Zig `details`
// anytype.  `exit_code` is non-null only for the final process-exit report
// (`level == "exit"`).
pub const Context = struct {
    userdata: *anyopaque,
    call: *const fn (ctx: *Context, level: []const u8, id: []const u8, message: []const u8, details: *const std.json.Value, exit_code: ?u8) Action,
};

var report_mutex: std.Io.Mutex = .init;
var report_io: ?std.Io = null;
var report_context: ?*Context = null;
// Re-entrancy guard: a report callback must not trigger another report on the
// same thread (e.g. by calling a mana API that fails).  Nested attempts fall
// back to the default printer without re-entering Lua.
threadlocal var report_depth: u8 = 0;

pub fn install(ctx: *Context, io: std.Io) void {
    report_io = io;
    report_mutex.lock(io) catch {
        // Still install; concurrent reporters will fall back to default if
        // they cannot take the lock.
        report_context = ctx;
        return;
    };
    defer report_mutex.unlock(io);
    report_context = ctx;
}

pub fn clear() void {
    const io = report_io orelse {
        report_context = null;
        return;
    };
    report_mutex.lock(io) catch {
        report_context = null;
        report_io = null;
        return;
    };
    defer report_mutex.unlock(io);
    report_context = null;
    report_io = null;
}

// Dispatch a structured record to the user `report` callback when installed.
//
// - No callback / lock failure / nested report -> `.default` (caller prints ZON).
// - Callback present -> `details` is converted to JSON **only for Lua**; the
//   default printer still uses the original Zig value when action is `.default`.
fn dispatchStructured(level: []const u8, id: []const u8, message: []const u8, details: anytype, exit_code: ?u8) Action {
    // Nested report from inside a callback: skip both re-entry into the
    // user callback and the default printer (returning .handled).
    if (report_depth > 0) return .handled;
    const io = report_io orelse return .default;
    report_mutex.lock(io) catch return .default;
    defer report_mutex.unlock(io);
    const ctx = report_context orelse return .default;

    report_depth += 1;
    defer report_depth -= 1;

    // Short-lived arena for the JSON tree passed to Lua.  Freed when this
    // function returns (after the callback has finished reading it).
    var arena_instance: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena_instance.deinit();
    const arena = arena_instance.allocator();

    const json_details: std.json.Value = json.fromAny(arena, details) catch .{ .null = {} };
    return ctx.call(ctx, level, id, message, &json_details, exit_code);
}

// Like `dispatchStructured` but with no details payload (Lua gets JSON null).
fn dispatchEmpty(level: []const u8, id: []const u8, message: []const u8, exit_code: ?u8) Action {
    if (report_depth > 0) return .handled;
    const io = report_io orelse return .default;
    report_mutex.lock(io) catch return .default;
    defer report_mutex.unlock(io);
    const ctx = report_context orelse return .default;
    report_depth += 1;
    defer report_depth -= 1;
    const null_details: std.json.Value = .null;
    return ctx.call(ctx, level, id, message, &null_details, exit_code);
}

fn dispatchTyped(level: []const u8, id: anyerror, message: []const u8, details: anytype) Action {
    return dispatchStructured(level, @errorName(id), message, details, null);
}

// Non-terminating reporters.

// Error-level record without exiting the process (task-scoped failures).
pub fn fail(id: anyerror, comptime message: []const u8, details: anytype) void {
    const action = dispatchTyped("error", id, message, details);
    if (!action.skipPrint()) Logger.err(id, message, details);
}

// Fatal-level record without exiting the process (rare; scheduler bookkeeping).
pub fn severe(id: anyerror, comptime message: []const u8, details: anytype) void {
    const action = dispatchTyped("fatal", id, message, details);
    if (!action.skipPrint()) Logger.fatal(id, message, details);
}

pub fn warn(id: anyerror, comptime message: []const u8, details: anytype) void {
    const action = dispatchTyped("warning", id, message, details);
    if (!action.skipPrint()) Logger.warn(id, message, details);
}

fn nonError(comptime fn_name: [:0]const u8, details: anytype) void {
    const action = dispatchStructured(fn_name, "", "", details, null);
    if (!action.skipPrint()) @field(Logger, fn_name)(details);
}

pub fn info(details: anytype) void {
    nonError("info", details);
}

pub fn note(details: anytype) void {
    nonError("note", details);
}

pub fn debug(details: anytype) void {
    nonError("debug", details);
}

pub fn verbose(details: anytype) void {
    nonError("verbose", details);
}

// Reproducible error: print and exit with code 1, unless the user callback
// returns claim_exit (2) and takes over termination.
pub fn err(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    const action = dispatchTyped("error", id, message, details);
    if (!action.skipPrint()) Logger.err(id, message, details);
    if (action.skipExit()) {
        // Callback returned 2 and must have terminated the process itself.
        std.debug.panic("report() returned 2 (claim_exit) for a process-level error but did not terminate the process", .{});
    }
    exit(ExitCode.err);
}

// Unreproducible / internal failure: print and exit with code 2, unless the
// user callback claims termination.
pub fn fatal(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    const action = dispatchTyped("fatal", id, message, details);
    if (!action.skipPrint()) Logger.fatal(id, message, details);
    if (action.skipExit()) {
        std.debug.panic("report() returned 2 (claim_exit) for a process-level fatal but did not terminate the process", .{});
    }
    exit(ExitCode.fatal);
}

// Single exit path.  Emits a final `level = "exit"` report so the user can
// observe the aggregated code and optionally claim termination (return 2).
pub fn exit(code: ExitCode) noreturn {
    const action = dispatchEmpty("exit", "", "process exit", code.backingInt());
    if (action.skipExit()) {
        std.debug.panic("report() returned 2 (claim_exit) for process exit but did not terminate the process", .{});
    }
    std.process.exit(code.backingInt());
}

// Structured error raised into (or recovered from) Lua.
//
// Constructed by lua.err: allocates DebugInfo + typed details, attaches the
// `err` metatable, then calls lua_error.  If the error escapes back to Zig:
//   - raise()          reports, frees, and exits with code 1 (process-level)
//   - consume() reports, frees, and returns (task-scoped; scheduler
//                      marks the task failed and continues the DAG)
pub const LuaError = struct {
    gpa: std.mem.Allocator,
    id: anyerror,
    debug_info: ?*zlua.DebugInfo,
    details: ?*const anyopaque,
    format_fn: *const fn (@This(), writer: *std.Io.Writer) std.Io.Writer.Error!void,
    destroy_fn: *const fn (@This()) void,

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try self.format_fn(self, writer);
    }

    pub fn raise(self: *@This()) noreturn {
        // Details are already embedded in the formatted record; pass the error
        // name as id and let the default printer render the full structure.
        // Lua callback gets JSON null for details (structured payload is only
        // in the ZON printed form via format_fn).
        const action = dispatchEmpty("error", @errorName(self.id), "Lua error", null);
        if (!action.skipPrint()) std.debug.print("{f}\n", .{self.*});
        self.destroy_fn(self.*);
        self.debug_info = null;
        self.details = null;
        if (action.skipExit()) {
            std.debug.panic("report() returned 2 (claim_exit) for a LuaError.raise but did not terminate the process", .{});
        }
        exit(ExitCode.err);
    }

    // Report and free without exiting.  Used when a LuaError is recovered
    // inside a custom task so the scheduler can mark that task failed and
    // continue.  Nulls owned pointers so a later `__gc` does not double-free.
    pub fn consume(self: *@This()) void {
        const action = dispatchEmpty("error", @errorName(self.id), "Lua error", null);
        if (!action.skipPrint()) std.debug.print("{f}\n", .{self.*});
        self.destroy_fn(self.*);
        self.debug_info = null;
        self.details = null;
    }
};

// Type-specialised format/destroy pair baked into a LuaError at construction
// time so the userdata can print its details without carrying a generic type
// parameter at runtime.
fn LuaErrorFormatter(comptime Details: type, comptime message: []const u8) type {
    return struct {
        fn format(lua_err: LuaError, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            const details: *const Details = @ptrCast(@alignCast(lua_err.details.?));
            var serializer, var term = init(writer);
            writer.writeAll(Color.red.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            var inner = try outer.beginStructField("error", .{});
            var lines: std.ArrayList([]const u8) = .empty;
            defer lines.deinit(lua_err.gpa);
            var raw = false;
            var i: u32 = 1;
            var it = std.mem.splitScalar(u8, std.mem.trim(u8, lua_err.debug_info.?.source, "\n"), '\n');
            while (it.next()) |line| {
                lines.append(lua_err.gpa, lua_err.gpa.print("{d: <3}| {s}", .{ i, line }) catch {
                    raw = true;
                    break;
                }) catch {
                    raw = true;
                    break;
                };
                i += 1;
            }
            if (raw) {
                try inner.field("script", lua_err.debug_info.?.source, .{});
            } else try inner.field("script", lines.items, .{});

            try inner.field("line", lua_err.debug_info.?.current_line, .{});
            try inner.fieldPrefix("id");
            try serializer.ident(@errorName(lua_err.id));
            try inner.field("message", message, .{});
            try inner.field("details", details.*, .{});
            try inner.end();
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }

        fn destroy(lua_err: LuaError) void {
            if (lua_err.debug_info) |di| lua_err.gpa.destroy(di);
            if (lua_err.details) |d| {
                const details: *Details = @ptrCast(@alignCast(@constCast(d)));
                lua_err.gpa.destroy(details);
            }
        }
    };
}

pub const lua = struct {
    // Build a LuaError userdata, attach the `err` metatable, and longjmp into
    // the Lua error handler (lua_error).  Captures the caller's source line
    // via the debug API so the eventual printed record includes script context.
    pub fn err(vm: *zlua.Lua, id: anyerror, comptime message: []const u8, details: anytype) noreturn {
        const u = vm.newUserdata(LuaError, 0);
        u.gpa = vm.allocator();
        u.debug_info = u.gpa.create(zlua.DebugInfo) catch |e| fatal(e, "Occured when building Lua error", .{});
        u.debug_info.?.* = vm.getStack(1) catch |e| fatal(e, "Occured when requesting Lua debug info", .{});
        vm.getInfo(.{ .n = true, .S = true, .l = true }, u.debug_info.?);
        u.id = id;
        const d = u.gpa.create(@TypeOf(details)) catch |e| fatal(e, "Occured when building Lua error", .{});
        d.* = details;
        u.details = d;
        const Formatter = LuaErrorFormatter(@TypeOf(details), message);
        u.format_fn = Formatter.format;
        u.destroy_fn = Formatter.destroy;
        const ERROR_NPOS = -2;
        _ = vm.getField(zlua.registry_index, pkg.name ++ ".Err");
        vm.setMetatable(ERROR_NPOS);
        vm.raiseError();
    }
};
