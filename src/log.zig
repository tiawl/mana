//! Structured, colourised logging and error reporting.
//!
//! Defines the severity levels (verbose/debug/note/info/warning/error/fatal)
//! used throughout mana, maps them to process exit codes, and provides both
//! ordinary Zig logging helpers and a Lua-facing `LuaError` userdata that
//! carries source location and structured details when a script fails.

const std = @import("std");
const zlua = @import("zlua");

const Color = enum {
    red,
    orange,
    yellow,
    pink,

    fn esc(self: @This()) []const u8 {
        return switch (self) {
            .red => "\x1b[38;5;196m",
            .orange => "\x1b[38;5;208m",
            .yellow => "\x1b[38;5;226m",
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

fn Debug(comptime Details: type) type {
    return struct {
        details: Details,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var serializer, var term = init(writer);
            writer.writeAll(Color.pink.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            try outer.field("debug", self.details, .{});
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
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
const Fatal = LevelMessage("fatal", .orange, "Please open an issue here: https://github.com/tiawl/mana/issues");

// Non-terminating printers.  warn/debug return to the caller; the noreturn
// wrappers err() / fatal() below print and then exit.
pub const Logger = struct {
    pub fn debug(details: anytype) void {
        std.debug.print("{f}\n", .{Debug(@TypeOf(details)){ .details = details }});
    }

    pub fn warn(e: anyerror, message: []const u8, details: anytype) void {
        std.debug.print("{f}\n", .{Warning(@TypeOf(details)){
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

    pub fn err(e: anyerror, message: []const u8, details: anytype) void {
        std.debug.print("{f}\n", .{Error(@TypeOf(details)){
            .id = e,
            .message = message,
            .details = details,
        }});
    }
};

pub const debug = Logger.debug;
pub const warn = Logger.warn;

// Reproducible error: print and exit with code 1.
pub fn err(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    Logger.err(id, message, details);
    std.process.exit(ExitCode.err.backingInt());
}

// Structured error raised into (or recovered from) Lua.
//
// Constructed by lua.err: allocates DebugInfo + typed details, attaches the
// `err` metatable, then calls lua_error.  If the error escapes back to Zig
// (e.g. protectedCall failure), raise() prints the formatted record and
// exits with code 1, freeing the owned allocations via destroy_fn.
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
        std.debug.print("{f}\n", .{self.*});
        self.destroy_fn(self.*);
        std.process.exit(ExitCode.err.backingInt());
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
        _ = vm.getGlobal("err");
        vm.setMetatable(ERROR_NPOS);
        vm.raiseError();
    }
};

// Unreproducible / internal failure: print (with issue-tracker tip) and exit
// with code 2.
pub fn fatal(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    Logger.fatal(id, message, details);
    std.process.exit(ExitCode.fatal.backingInt());
}
