const std = @import("std");
const zlua = @import("zlua");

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
            .green, .cyan, .blue, .purple => unreachable,
            .pink => "\x1b[38;5;201m",
        };
    }
};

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

fn Warning(comptime Details: type) type {
    return struct {
        id: anyerror,
        message: []const u8,
        details: Details,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var serializer, var term = init(writer);
            writer.writeAll(Color.yellow.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            var inner = try outer.beginStructField("warning", .{});
            try inner.fieldPrefix("id");
            try serializer.ident(@errorName(self.id));
            try inner.field("message", self.message, .{});
            try inner.field("details", self.details, .{});
            try inner.end();
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
}

fn Error(comptime Details: type) type {
    return struct {
        id: anyerror,
        message: []const u8,
        details: Details,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var serializer, var term = init(writer);
            writer.writeAll(Color.red.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            var inner = try outer.beginStructField("error", .{});
            try inner.fieldPrefix("id");
            try serializer.ident(@errorName(self.id));
            try inner.field("message", self.message, .{});
            try inner.field("details", self.details, .{});
            try inner.end();
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
}

fn Fatal(comptime Details: type) type {
    return struct {
        id: anyerror,
        message: []const u8,
        details: Details,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var serializer, var term = init(writer);
            writer.writeAll(Color.orange.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            var inner = try outer.beginStructField("fatal", .{});
            try inner.fieldPrefix("id");
            try serializer.ident(@errorName(self.id));
            try inner.field("message", self.message, .{});
            try inner.field("details", self.details, .{});
            try inner.field("tips", "Please open an issue here: https://github.com/tiawl/mana/issues", .{});
            try inner.end();
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
}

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

pub fn err(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    Logger.err(id, message, details);
    std.process.exit(ExitCode.err.backingInt());
}

pub const LuaError = struct {
    gpa: std.mem.Allocator,
    err: anyerror,
    script: []const []const u8,
    line: ?i32,
    details: *const anyopaque,
    format_fn: *const fn (@This(), writer: *std.Io.Writer) std.Io.Writer.Error!void,

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try self.format_fn(self, writer);
    }

    pub fn raise(self: *@This(), script: []const []const u8) noreturn {
        self.script = script;
        std.debug.print("{f}\n", .{self.*});
        std.process.exit(ExitCode.err.backingInt());
    }
};

fn LuaErrorFormatter(comptime Details: type, comptime message: []const u8) type {
    return struct {
        fn format(lua_err: LuaError, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            const details: *const Details = @ptrCast(@alignCast(lua_err.details));
            defer lua_err.gpa.destroy(details);
            var serializer, var term = init(writer);
            writer.writeAll(Color.red.esc()) catch return error.WriteFailed;
            var outer = try serializer.beginStruct(.{});
            var inner = try outer.beginStructField("error", .{});
            try inner.fieldPrefix("id");
            try serializer.ident(@errorName(lua_err.err));
            try inner.field("message", message, .{});
            if (lua_err.script.len == 1) {
                try inner.field("script", lua_err.script[0], .{});
            } else try inner.field("script", lua_err.script, .{});
            try inner.field("line", lua_err.line, .{});
            try inner.field("details", details.*, .{});
            try inner.end();
            try outer.end();
            term.setColor(.reset) catch return error.WriteFailed;
        }
    };
}

pub const lua = struct {
    pub fn err(vm: *zlua.Lua, id: anyerror, comptime message: []const u8, details: anytype) noreturn {
        var debug_info = vm.getStack(1) catch unreachable;
        vm.getInfo(.{ .n = true, .S = true, .l = true }, &debug_info);
        const u = vm.newUserdata(LuaError, 0);
        u.err = id;
        u.line = debug_info.current_line;
        u.script = &.{};
        u.gpa = vm.allocator();
        const d = u.gpa.create(@TypeOf(details)) catch |e| fatal(e, "Occured when building Lua error", .{});
        d.* = details;
        u.details = d;
        u.format_fn = LuaErrorFormatter(@TypeOf(details), message).format;
        vm.raiseError();
    }
};

pub fn fatal(id: anyerror, comptime message: []const u8, details: anytype) noreturn {
    Logger.fatal(id, message, details);
    std.process.exit(ExitCode.fatal.backingInt());
}
