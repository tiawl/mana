const std = @import("std");
const report = @import("report");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();

    // argv[0] = harness itself
    // argv[1..] = the real command + its arguments
    const child_argv = (try init.minimal.args.toSlice(arena))[1..];

    if (child_argv.len == 0) {
        std.log.err("usage: test_harness <command> [args...]", .{});
        std.process.exit(2);
    }

    const result = std.process.run(arena, init.io, .{
        .argv = child_argv,
    }) catch |err| {
        std.log.err("failed to run child: {s}", .{@errorName(err)});
        std.process.exit(1);
    };

    const failed = switch (result.term) {
        .exited => |code| (code != report.ExitCode.ok.backingInt() and code != report.ExitCode.info.backingInt()),
        .signal, .stopped, .unknown => true,
    };

    // Always surface the captured stderr on failure
    if (failed and result.stderr.len > 0) std.debug.print("{s}", .{result.stderr});

    // Propagate the original exit status so the build system still sees a failure
    switch (result.term) {
        .exited => |code| std.process.exit(code),
        .signal => |sig| std.process.exit(@as(u8, @intCast(128 +% @backingInt(sig)))),
        else => std.process.exit(1),
    }
}
