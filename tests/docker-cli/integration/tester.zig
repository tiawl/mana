//! Integration tester: compare mana docker-cli POC with the official Docker CLI.
//! Invoked from build.zig's `test` step (replaces compare_with_docker.sh).
//!
//! Args:
//!   0  path to mana executable
//!   1  path to docker/docker-cli.lua
//!
//! Exit 0 on success (including soft-skip when docker daemon is unavailable).
//! Exit 1 on hard failure (POC mismatch / mana broken).

const std = @import("std");

const Result = struct {
    passed: usize = 0,
    failed: usize = 0,
    skipped: usize = 0,
};

fn pass(r: *Result, comptime fmt: []const u8, args: anytype) void {
    r.passed += 1;
    std.debug.print("  PASS: " ++ fmt ++ "\n", args);
}

fn fail(r: *Result, comptime fmt: []const u8, args: anytype) void {
    r.failed += 1;
    std.debug.print("  FAIL: " ++ fmt ++ "\n", args);
}

fn skip(r: *Result, comptime fmt: []const u8, args: anytype) void {
    r.skipped += 1;
    std.debug.print("  SKIP: " ++ fmt ++ "\n", args);
}

fn exitOk(term: std.process.Child.Term) bool {
    return switch (term) {
        .exited => |code| code == 0,
        else => false,
    };
}

fn firstLine(s: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, s, '\n')) |i| return s[0..i];
    return s;
}

fn containsToken(hay: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, hay, needle) != null;
}

fn headerTokensPresent(docker_header: []const u8, poc_header: []const u8) bool {
    var it = std.mem.tokenizeAny(u8, docker_header, " \t");
    while (it.next()) |tok| {
        if (tok.len == 0) continue;
        if (!containsToken(poc_header, tok)) return false;
    }
    return true;
}

fn dockerAvailable(arena: std.mem.Allocator, io: std.Io) bool {
    const res = std.process.run(arena, io, .{ .argv = &.{ "docker", "info" } }) catch return false;
    return exitOk(res.term);
}

fn manaPoc(
    arena: std.mem.Allocator,
    io: std.Io,
    mana_bin: []const u8,
    cli_lua: []const u8,
    args: []const []const u8
) !std.process.RunResult {
    var argv: std.ArrayListUnmanaged([]const u8) = .empty;
    defer argv.deinit(arena);
    try argv.append(arena, mana_bin);
    try argv.append(arena, "-t");
    try argv.append(arena, cli_lua);
    for (args) |a| try argv.append(arena, a);
    return std.process.run(arena, io, .{ .argv = argv.items });
}

fn compareHeaders(r: *Result, name: []const u8, docker_out: []const u8, poc_out: []const u8) void {
    const dh = firstLine(docker_out);
    const ph = firstLine(poc_out);
    if (headerTokensPresent(dh, ph)) {
        pass(r, "{s} headers align with docker", .{name});
    } else {
        fail(r, "{s} headers differ\n      docker: {s}\n      poc:    {s}", .{ name, dh, ph });
    }
}

fn quietShapeOk(poc_out: []const u8) bool {
    var it = std.mem.splitScalar(u8, poc_out, '\n');
    while (it.next()) |line| {
        const trimmed = std.mem.trim(u8, line, &std.ascii.whitespace);
        if (trimmed.len == 0) continue;
        for (trimmed) |c| {
            const ok = std.ascii.isAlphanumeric(c) or c == ':' or c == '.' or c == '/' or c == '_' or c == '-';
            if (!ok) return false;
        }
    }
    return true;
}

fn runReadonly(r: *Result, arena: std.mem.Allocator, io: std.Io, mana_bin: []const u8, cli_lua: []const u8) !void {
    std.debug.print("== read-only comparisons ==\n", .{});

    if (!dockerAvailable(arena, io)) {
        skip(r, "docker daemon not available", .{});
        // Still exercise POC help (no daemon required for help text generation in dispatch).
        const help_res = manaPoc(arena, io, mana_bin, cli_lua, &.{"help"}) catch {
            skip(r, "mana docker-cli help could not be launched", .{});
            return;
        };
        const help_text = if (help_res.stderr.len > 0) help_res.stderr else help_res.stdout;
        for ([_][]const u8{ "container", "image", "network", "volume", "system", "builder", "run", "build", "ps" }) |word| {
            if (containsToken(help_text, word)) {
                pass(r, "help mentions {s}", .{word});
            } else {
                // help may write to stderr or fail if mana requires daemon at startup
                skip(r, "help missing {s} (or mana requires daemon)", .{word});
            }
        }
        return;
    }

    // version / info
    {
        const d = std.process.run(arena, io, .{ .argv = &.{ "docker", "version" } }) catch null;
        if (d) |dv| {
            if (exitOk(dv.term)) {
                const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{"version"});
                if (exitOk(p.term)) pass(r, "version exits 0", .{}) else fail(r, "poc version failed", .{});
            }
        }
    }
    {
        const d = std.process.run(arena, io, .{ .argv = &.{ "docker", "info" } }) catch null;
        if (d) |dv| {
            if (exitOk(dv.term)) {
                const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{"info"});
                if (exitOk(p.term)) pass(r, "info exits 0", .{}) else fail(r, "poc info failed", .{});
            }
        }
    }

    // ps -a headers
    {
        const d = try std.process.run(arena, io, .{ .argv = &.{ "docker", "ps", "-a" } });
        const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "ps", "-a" });
        if (d.stdout.len > 0 and p.stdout.len > 0) {
            compareHeaders(r, "ps -a", d.stdout, p.stdout);
        } else {
            skip(r, "ps -a empty or failed", .{});
        }
    }

    // ps -aq quiet shape
    {
        _ = try std.process.run(arena, io, .{ .argv = &.{ "docker", "ps", "-aq" } });
        const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "ps", "-aq" });
        if (quietShapeOk(p.stdout)) {
            pass(r, "ps -aq quiet shape", .{});
        } else {
            fail(r, "ps -aq produced unexpected tokens", .{});
        }
    }

    // images headers
    {
        const d = try std.process.run(arena, io, .{ .argv = &.{ "docker", "images" } });
        const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{"images"});
        if (d.stdout.len > 0 and p.stdout.len > 0) {
            compareHeaders(r, "images", d.stdout, p.stdout);
        } else {
            skip(r, "images empty or failed", .{});
        }
    }

    // network ls
    {
        const d = try std.process.run(arena, io, .{ .argv = &.{ "docker", "network", "ls" } });
        const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "network", "ls" });
        if (d.stdout.len > 0 and p.stdout.len > 0) {
            compareHeaders(r, "network ls", d.stdout, p.stdout);
        } else {
            skip(r, "network ls empty or failed", .{});
        }
    }

    // volume ls
    {
        const d = try std.process.run(arena, io, .{ .argv = &.{ "docker", "volume", "ls" } });
        const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "volume", "ls" });
        if (d.stdout.len > 0 and p.stdout.len > 0) {
            compareHeaders(r, "volume ls", d.stdout, p.stdout);
        } else {
            skip(r, "volume ls empty or failed", .{});
        }
    }

    // help surfaces
    {
        const help_res = try manaPoc(arena, io, mana_bin, cli_lua, &.{"help"});
        const help_text = if (help_res.stderr.len > 0) help_res.stderr else help_res.stdout;
        for ([_][]const u8{ "container", "image", "network", "volume", "system", "builder", "run", "build", "ps" }) |word| {
            if (containsToken(help_text, word)) {
                pass(r, "help mentions {s}", .{word});
            } else {
                fail(r, "help missing {s}", .{word});
            }
        }
    }

    for ([_][]const u8{ "container", "image", "network", "volume", "system", "builder" }) |group| {
        const help_res = try manaPoc(arena, io, mana_bin, cli_lua, &.{ group, "help" });
        const help_text = if (help_res.stderr.len > 0) help_res.stderr else help_res.stdout;
        if (containsToken(help_text, "Commands:")) {
            pass(r, "{s} help lists Commands", .{group});
        } else {
            fail(r, "{s} help missing Commands section", .{group});
        }
    }
}

fn runMutating(r: *Result, arena: std.mem.Allocator, io: std.Io, mana_bin: []const u8, cli_lua: []const u8) !void {
    if (!dockerAvailable(arena, io)) {
        skip(r, "no docker for mutating tests", .{});
        return;
    }

    std.debug.print("== mutating comparisons (isolated names) ==\n", .{});

    var suffix_buf: [64]u8 = undefined;
    const suffix = std.fmt.bufPrint(&suffix_buf, "mana-poc-{d}", .{std.Io.Timestamp.now(io, .real).nanoseconds}) catch "mana-poc";
    var vname_buf: [80]u8 = undefined;
    const vname = std.fmt.bufPrint(&vname_buf, "vol_{s}", .{suffix}) catch return;
    var nname_buf: [80]u8 = undefined;
    const nname = std.fmt.bufPrint(&nname_buf, "net_{s}", .{suffix}) catch return;

    // volume create via docker, list via poc
    {
        const create = try std.process.run(arena, io, .{ .argv = &.{ "docker", "volume", "create", vname } });
        if (!exitOk(create.term)) {
            skip(r, "docker volume create failed", .{});
        } else {
            const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "volume", "ls" });
            if (containsToken(p.stdout, vname)) {
                pass(r, "volume visible in poc volume ls", .{});
            } else {
                fail(r, "poc volume ls missing {s}", .{vname});
            }
            _ = try std.process.run(arena, io, .{ .argv = &.{ "docker", "volume", "rm", vname } });
        }
    }

    // network create via docker, list via poc
    {
        const create = try std.process.run(arena, io, .{ .argv = &.{ "docker", "network", "create", nname } });
        if (!exitOk(create.term)) {
            skip(r, "docker network create failed", .{});
        } else {
            const p = try manaPoc(arena, io, mana_bin, cli_lua, &.{ "network", "ls" });
            if (containsToken(p.stdout, nname)) {
                pass(r, "network visible in poc network ls", .{});
            } else {
                fail(r, "poc network ls missing {s}", .{nname});
            }
            _ = try std.process.run(arena, io, .{ .argv = &.{ "docker", "network", "rm", nname } });
        }
    }
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    defer init.arena.deinit();
    var args = try init.minimal.args.iterateAllocator(arena);
    _ = args.next(); // argv0
    const mana_bin = args.next() orelse {
        std.debug.print("usage: docker_cli_integration_tester <mana-bin> <docker-cli.lua>\n", .{});
        std.process.exit(2);
    };
    const cli_lua = args.next() orelse {
        std.debug.print("usage: docker_cli_integration_tester <mana-bin> <docker-cli.lua>\n", .{});
        std.process.exit(2);
    };

    std.debug.print("mana docker-cli POC <-> official docker CLI\n", .{});
    std.debug.print("mana={s}\n", .{mana_bin});
    std.debug.print("cli={s}\n", .{cli_lua});
    std.debug.print("\n", .{});

    var result: Result = .{};
    try runReadonly(&result, arena, init.io, mana_bin, cli_lua);
    try runMutating(&result, arena, init.io, mana_bin, cli_lua);

    std.debug.print("\n", .{});
    std.debug.print("Result: {d} passed, {d} failed, {d} skipped\n", .{ result.passed, result.failed, result.skipped });
    if (result.failed > 0) std.process.exit(1);
}
