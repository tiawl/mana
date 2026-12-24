//! Command-line option parser for the mana binary.
//!
//! Recognises the short and long flags defined by the `Options` enum,
//! populates an arena-allocated structure, and prints help / version text
//! when requested.  The resulting options are consumed by the entry point
//! to select the rule and pass arguments into the build context.

const std = @import("std");
const build = @import("build");
const report = @import("report");

fn enumConcatenatedBackingInt(comptime T: type) []const u8 {
    std.debug.assert(std.meta.activeTag(@typeInfo(T)) == .@"enum");
    std.debug.assert(@typeInfo(T).@"enum".tag_type == noreturn or @typeInfo(T).@"enum".tag_type == u8);
    const field_values = @typeInfo(T).@"enum".field_values;
    var result: [field_values.len]u8 = undefined;
    for (&result, field_values) |*r, f_value| r.* = @intCast(f_value);
    const final = result;
    return &final;
}

fn short(comptime field: Options) []const u8 {
    return "-" ++ std.fmt.comptimePrint("{c}", .{@backingInt(field)});
}

fn long(comptime field: Options) []const u8 {
    return "--" ++ @tagName(field);
}

fn isUsed(comptime field: Options, arg: [:0]const u8) bool {
    return std.mem.eql(u8, arg, short(field)) or std.mem.eql(u8, arg, long(field));
}

fn desc(self: Options) []const u8 {
    return switch (self) {
        .help => "Print help information",
        .version => "Print version information",
        .file => "Use PATH as the configuration file",
    };
}

fn param(comptime self: Options) []const u8 {
    return switch (self) {
        .help, .version => "",
        .file => "PATH",
    };
}

const Options = @Enum(
    u8,
    .exhaustive,
    @typeInfo(OptionsWith1Param).@"enum".field_names ++ @typeInfo(OptionsWithoutParam).@"enum".field_names,
    enumConcatenatedBackingInt(OptionsWith1Param) ++ enumConcatenatedBackingInt(OptionsWithoutParam),
);

const OptionsWith1Param = enum(u8) {
    const tags = enumConcatenatedBackingInt(@This());

    file = 'f',

    fn is(str: []const u8) bool {
        return std.meta.stringToEnum(@This(), str) != null;
    }
};

const OptionsWithoutParam = enum(u8) {
    const tags = enumConcatenatedBackingInt(@This());

    help = 'h',
    version = 'V',
};

const ArgIterator = struct {
    gpa: std.mem.Allocator,
    deque: std.Deque([:0]const u8),
    args: []const [:0]const u8,
    i: usize,

    pub fn init(gpa: std.mem.Allocator, args: []const [:0]const u8) @This() {
        return .{
            .gpa = gpa,
            .deque = .empty,
            .args = args,
            .i = 0,
        };
    }

    pub fn deinit(self: *@This()) void {
        while (self.deque.len > 0) self.popFront();
        self.deque.deinit(self.gpa);
    }

    fn popFront(self: *@This()) void {
        std.debug.assert(self.deque.len > 0);
        self.gpa.free(self.deque.popFront().?);
    }

    fn append(self: *@This(), comptime fmt: []const u8, args: anytype) std.mem.Allocator.Error!void {
        std.debug.assert(self.deque.len < 2);
        try self.deque.pushBack(self.gpa, try self.gpa.printSentinel(fmt, args, 0));
    }

    // Handle '-abc' the same as '-a -bc' for short-form no-arg options
    fn handleContractedShortOptionWithoutParam(self: *@This()) void {
        var arg = if (self.deque.len > 0) self.deque.front().? else self.args[self.i];

        if (!std.mem.startsWith(u8, arg, "-") or arg.len <= 2 or std.mem.findAny(u8, arg[1..], OptionsWithoutParam.tags) != 0) return;

        var allocated = false;
        defer if (allocated) self.gpa.free(arg);
        if (self.deque.len > 0) {
            arg = self.gpa.dupeSentinel(u8, self.deque.front().?, 0) catch |err| switch (err) {
                error.OutOfMemory => report.fatal(err, "Occured when duping contracted short option without paramater", .{ .arg = arg }),
            };
            allocated = true;
            self.popFront();
        }

        self.append("{s}", .{arg[0..2]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Occured when splitting contracted short option without paramater and appending the first part", .{ .arg = arg }),
        };
        self.append("-{s}", .{arg[2..]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Out of memory when splitting contracted short option without paramater and appending the second part", .{ .arg = arg }),
        };
    }

    // Handle '-foo' the same as '-f oo' for short-form 1-arg options
    fn handleContractedShortOptionWith1Param(self: *@This()) void {
        var arg = if (self.deque.len > 0) self.deque.front().? else self.args[self.i];

        if (!std.mem.startsWith(u8, arg, "-") or arg.len <= 2 or std.mem.findAny(u8, arg[1..], OptionsWith1Param.tags) != 0) return;

        var allocated = false;
        defer if (allocated) self.gpa.free(arg);
        if (self.deque.len > 0) {
            arg = self.gpa.dupeSentinel(u8, self.deque.front().?, 0) catch |err| switch (err) {
                error.OutOfMemory => report.fatal(err, "Occured when duping contracted short option with 1 paramater", .{ .arg = arg }),
            };
            allocated = true;
            self.popFront();
        }

        self.append("{s}", .{arg[0..2]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Occured when splitting contracted short option with 1 paramater and appending the first part", .{ .arg = arg }),
        };
        self.append("{s}", .{arg[2..]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Occured when splitting contracted short option without paramater and appending the second part", .{ .arg = arg }),
        };
    }

    // Handle '--file=file1' the same as '--file file1' for long-form 1-arg options
    fn handleEqualLongOptionWith1Param(self: *@This()) void {
        var arg = if (self.deque.len > 0) self.deque.front().? else self.args[self.i];
        const equal_index = std.mem.findScalar(u8, arg, '=');

        if (!std.mem.startsWith(u8, arg, "--") or arg.len <= 3 or equal_index == null or !OptionsWith1Param.is(arg[2..equal_index.?])) return;

        var allocated = false;
        defer if (allocated) self.gpa.free(arg);
        if (self.deque.len > 0) {
            arg = self.gpa.dupeSentinel(u8, self.deque.front().?, 0) catch |err| switch (err) {
                error.OutOfMemory => report.fatal(err, "Occured when duping equal long option with 1 paramater", .{ .arg = arg }),
            };
            allocated = true;
            self.popFront();
        }

        self.append("{s}", .{arg[0..equal_index.?]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Occured when splitting equal long option with 1 paramater and appending the first part", .{ .arg = arg }),
        };
        if (arg[equal_index.? + 1 ..].len > 0) self.append("{s}", .{arg[equal_index.? + 1 ..]}) catch |err| switch (err) {
            error.OutOfMemory => report.fatal(err, "Occured when splitting equal long option with 1 paramater and appending the second part", .{ .arg = arg }),
        };
    }

    pub fn next(self: *@This()) ?[:0]const u8 {
        if (self.deque.len == 2) {
            self.popFront();
        } else if (self.deque.len == 1) {
            self.popFront();
            self.i += 1;
        }

        if (self.i >= self.args.len and self.deque.len == 0) return null;

        self.handleContractedShortOptionWithoutParam();
        if (self.deque.len < 2) self.handleContractedShortOptionWith1Param();
        if (self.deque.len < 2) self.handleEqualLongOptionWith1Param();

        if (self.deque.len > 0) {
            return self.deque.front().?;
        } else {
            defer self.i += 1;
            return self.args[self.i];
        }
    }
};

pub const OptionsParser = struct {
    arena: std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    help: bool,
    version: bool,
    // Explicit config path from `-f` / `--file`.
    file: ?[:0]const u8,
    rule: [:0]const u8,
    rule_caught: bool,
    args: std.ArrayList([]const u8),

    pub fn init(gpa: std.mem.Allocator) @This() {
        return .{
            .arena = .init(std.heap.page_allocator),
            .gpa = gpa,
            .help = false,
            .version = false,
            .file = null,
            .rule = "",
            .rule_caught = false,
            .args = .empty,
        };
    }

    pub fn deinit(self: *@This()) void {
        if (self.rule.len > 0) self.gpa.free(self.rule);
        if (self.file) |p| self.gpa.free(p);
        for (0..self.args.items.len) |i| self.gpa.free(self.args.items[i]);
        self.args.deinit(self.gpa);
        self.arena.deinit();
    }

    fn needHelp(self: *@This()) void {
        self.help = true;
    }

    fn needVersion(self: *@This()) void {
        self.version = true;
    }

    fn takeParam(self: *@This(), it: *ArgIterator, comptime opt: Options) [:0]const u8 {
        const path_z = it.next() orelse report.err(error.MissingOptionArgument, "Option requires a path argument", .{ .option = long(opt) });
        return self.gpa.dupeSentinel(u8, std.mem.span(path_z.ptr), 0) catch |err| report.fatal(err, "Occured when duping option path argument", .{ .option = long(opt), .path = path_z });
    }

    pub fn parse(self: *@This(), init_args: *const std.process.Args) void {
        const args = init_args.toSlice(self.arena.allocator()) catch |err| switch (err) {
            error.OutOfMemory, error.Unexpected => report.fatal(err, "Occured when allocating a slice for arguments", .{}),
        };

        var it = ArgIterator.init(self.gpa, args);
        defer it.deinit();

        _ = it.next();
        while (it.next()) |arg_z| {
            const arg = std.mem.span(arg_z.ptr);

            if (self.rule.len == 0) {
                if (isUsed(.help, arg_z)) {
                    self.needHelp();
                    continue;
                } else if (isUsed(.version, arg_z)) {
                    self.needVersion();
                    continue;
                } else if (isUsed(.file, arg_z)) {
                    if (self.file) |old| self.gpa.free(old);
                    self.file = self.takeParam(&it, .file);
                    continue;
                }
            }

            if (self.help or self.version) continue;

            if (!self.rule_caught) {
                self.rule = self.gpa.dupeSentinel(u8, arg, 0) catch |err| report.fatal(err, "Occured when duping rule name", .{ .arg = arg });
                self.rule_caught = true;
                continue;
            }
            self.args.append(self.gpa, self.gpa.dupe(u8, arg) catch |err| report.fatal(err, "Occured when duping rule argument", .{ .arg = arg })) catch |err| report.fatal(err, "Occured when appending rule argument", .{ .arg = arg, .args_len = self.args.items.len });
        }
    }

    pub fn printVersion(self: @This()) void {
        _ = self;
        std.debug.print("{s} {s}\n", .{ build.name, build.version });
    }

    pub fn printHelp(self: @This()) void {
        _ = self;
        comptime var max: usize = 0;
        std.debug.print(
            \\{s}
            \\
            \\Usage:
            \\    {s} [options] rule [rule-arguments]
            \\
            \\Options:
            \\
        , .{ build.description, build.name });
        inline for (std.enums.values(Options)) |opt| max = @max(@tagName(opt).len + 1 + comptime param(opt).len, max);
        inline for (std.enums.values(Options)) |opt| {
            const nb_spaces = max - @tagName(opt).len - 1 - comptime param(opt).len;
            const spaces: [nb_spaces]u8 = @splat(' ');
            std.debug.print("    -{c}, -{s} {s}{s}   {s}\n", .{
                @backingInt(opt), @tagName(opt), param(opt), spaces, desc(opt),
            });
        }
    }
};
