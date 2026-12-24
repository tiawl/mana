//! Unit tests for the report module: Action codes, user Context callbacks,
//! non-terminating reporters (`fail` / `severe`), re-entrancy guard, and
//! claim_exit behaviour on print-only paths.
//!
//! Process-terminating paths (`err` / `fatal` / `exit`) are covered by the
//! Lua integration suite under `tests/mana/integration/**/report/`.
//!
//! Mock callbacks return `.handled` / `.claim_exit` so the default ZON printer
//! never writes to stderr (Zig's test protocol uses stderr with `--listen=-`).

const std = @import("std");
const report = @import("report");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const CallRecord = struct {
    level: [32]u8 = undefined,
    level_len: usize = 0,
    id: [64]u8 = undefined,
    id_len: usize = 0,
    message: [128]u8 = undefined,
    message_len: usize = 0,
    exit_code: ?u8 = null,

    fn levelSlice(self: *const @This()) []const u8 {
        return self.level[0..self.level_len];
    }

    fn idSlice(self: *const @This()) []const u8 {
        return self.id[0..self.id_len];
    }

    fn messageSlice(self: *const @This()) []const u8 {
        return self.message[0..self.message_len];
    }
};

const Fixture = struct {
    calls: [8]CallRecord = undefined,
    n_calls: usize = 0,
    // Action the mock callback returns for every call.
    // Defaults to `.handled` so unit tests stay silent on stderr.
    next_action: report.Action = .handled,
    // When true, the callback re-enters report.fail to exercise the depth guard.
    reenter: bool = false,
};

fn mockCall(ctx: *report.Context, level: []const u8, id: []const u8, message: []const u8, details: *const std.json.Value, exit_code: ?u8) report.Action {
    _ = details;
    const fix: *Fixture = @ptrCast(@alignCast(ctx.userdata));
    if (fix.n_calls < fix.calls.len) {
        var rec = &fix.calls[fix.n_calls];
        const lv = @min(level.len, rec.level.len);
        @memcpy(rec.level[0..lv], level[0..lv]);
        rec.level_len = lv;
        const idn = @min(id.len, rec.id.len);
        @memcpy(rec.id[0..idn], id[0..idn]);
        rec.id_len = idn;
        const ms = @min(message.len, rec.message.len);
        @memcpy(rec.message[0..ms], message[0..ms]);
        rec.message_len = ms;
        rec.exit_code = exit_code;
        fix.n_calls += 1;
    }
    if (fix.reenter) {
        // Nested report must not re-enter this callback (depth guard) and
        // must not print (dispatch returns .handled while depth > 0).
        report.fail(error.NestedProbe, "re-entrancy probe", .{});
    }
    return fix.next_action;
}

fn withIo(comptime body: *const fn (io: std.Io) anyerror!void) !void {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    try body(threaded.io());
}

test "Action.fromInt maps integer codes" {
    try expectEqual(report.Action.default, report.Action.fromInt(0));
    try expectEqual(report.Action.handled, report.Action.fromInt(1));
    try expectEqual(report.Action.claim_exit, report.Action.fromInt(2));
    try expectEqual(report.Action.default, report.Action.fromInt(-1));
    try expectEqual(report.Action.default, report.Action.fromInt(3));
    try expectEqual(report.Action.default, report.Action.fromInt(99));
}

test "Action.skipPrint and skipExit" {
    try expect(!report.Action.default.skipPrint());
    try expect(!report.Action.default.skipExit());
    try expect(report.Action.handled.skipPrint());
    try expect(!report.Action.handled.skipExit());
    try expect(report.Action.claim_exit.skipPrint());
    try expect(report.Action.claim_exit.skipExit());
}

test "ExitCode.backingInt" {
    try expectEqual(@as(u8, 0), report.ExitCode.ok.backingInt());
    try expectEqual(@as(u8, 0), report.ExitCode.warn.backingInt());
    try expectEqual(@as(u8, 1), report.ExitCode.err.backingInt());
    try expectEqual(@as(u8, 2), report.ExitCode.fatal.backingInt());
    try expectEqual(@as(u8, 3), report.ExitCode.info.backingInt());
}

test "fail dispatches to installed Context and does not exit" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{};
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.fail(error.UnitTestFail, "task-scoped failure", .{ .n = 1 });

            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqualStrings("error", fix.calls[0].levelSlice());
            try expectEqualStrings("UnitTestFail", fix.calls[0].idSlice());
            try expectEqualStrings("task-scoped failure", fix.calls[0].messageSlice());
            try expect(fix.calls[0].exit_code == null);
        }
    }.body);
}

test "severe dispatches fatal level without exiting" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{};
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.severe(error.UnitTestSevere, "bookkeeping", .{});

            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqualStrings("fatal", fix.calls[0].levelSlice());
            try expectEqualStrings("UnitTestSevere", fix.calls[0].idSlice());
        }
    }.body);
}

test "handled suppresses default printer path (callback still invoked)" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{ .next_action = .handled };
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.warn(error.UnitTestWarn, "suppressed warning", .{});
            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqualStrings("warning", fix.calls[0].levelSlice());
        }
    }.body);
}

test "claim_exit on fail only affects print, not process lifetime" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{ .next_action = .claim_exit };
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.fail(error.UnitTestClaim, "claimed", .{});
            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqualStrings("error", fix.calls[0].levelSlice());
        }
    }.body);
}

test "re-entrancy guard: nested fail does not invoke callback again" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{ .reenter = true };
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.fail(error.Outer, "outer", .{});
            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqualStrings("Outer", fix.calls[0].idSlice());
        }
    }.body);
}

test "clear removes Context so subsequent fails use a new Context" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{};
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            report.fail(error.BeforeClear, "before", .{});
            try expectEqual(@as(usize, 1), fix.n_calls);

            report.clear();

            // Re-install so we stay off the default printer (stderr-safe).
            var fix2: Fixture = .{};
            var ctx2: report.Context = .{
                .userdata = &fix2,
                .call = mockCall,
            };
            report.install(&ctx2, io);
            defer report.clear();

            report.fail(error.AfterClear, "after", .{});
            try expectEqual(@as(usize, 1), fix.n_calls);
            try expectEqual(@as(usize, 1), fix2.n_calls);
            try expectEqualStrings("AfterClear", fix2.calls[0].idSlice());
        }
    }.body);
}

test "warn and debug dispatch with correct levels" {
    try withIo(struct {
        fn body(io: std.Io) !void {
            var fix: Fixture = .{};
            var ctx: report.Context = .{
                .userdata = &fix,
                .call = mockCall,
            };
            report.install(&ctx, io);
            defer report.clear();

            report.warn(error.W, "w", .{});
            report.debug(.{ .k = "v" });
            try expectEqual(@as(usize, 2), fix.n_calls);
            try expectEqualStrings("warning", fix.calls[0].levelSlice());
            try expectEqualStrings("debug", fix.calls[1].levelSlice());
        }
    }.body);
}
