//! Parsed DOCKER_HOST endpoint (unix socket or TCP).

const std = @import("std");

const DockerHost = @This();

pub const DEFAULT_SCHEME: Scheme = .unix;
pub const DEFAULT_UNIX_HOST = "/var/run/docker.sock";
const DEFAULT_TCP_PORT = 2375;

pub const Scheme = enum {
    unix,
    tcp,
};

pub const default: @This() = .{
    .gpa = null,
    .scheme = DEFAULT_SCHEME,
    .name = DEFAULT_UNIX_HOST,
    .port = 0,
};

gpa: ?std.mem.Allocator,
scheme: Scheme,
name: []const u8,
port: u16,

pub fn unix(gpa: std.mem.Allocator, path: []const u8) std.mem.Allocator.Error!@This() {
    return .{
        .gpa = gpa,
        .scheme = .unix,
        .name = try gpa.dupe(u8, path),
        .port = 0,
    };
}

pub fn tcp(gpa: std.mem.Allocator, hostname: []const u8, port: ?u16) std.mem.Allocator.Error!@This() {
    return .{
        .gpa = gpa,
        .scheme = .tcp,
        .name = try gpa.dupe(u8, hostname),
        .port = port orelse DEFAULT_TCP_PORT,
    };
}

pub fn deinit(self: *@This()) void {
    if (self.gpa) |gpa| gpa.free(self.name);
    self.* = undefined;
}

// Parse a DOCKER_HOST-style string (full URI or bare path) into a DockerHost.
// Bare paths are treated as unix://path. Does not validate that a unix socket
// exists on disk (caller may do that).
pub fn parse(gpa: std.mem.Allocator, uri_or_host: []const u8) !@This() {
    const trimmed = std.mem.trim(u8, uri_or_host, &std.ascii.whitespace);
    if (trimmed.len == 0) return error.DockerHostEmpty;

    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const arena_alloc = arena.allocator();

    var prefixed_uri: []const u8 = undefined;
    const uri = std.Uri.parse(trimmed) catch blk: {
        prefixed_uri = try arena_alloc.print("{s}://{s}", .{ @tagName(DEFAULT_SCHEME), trimmed });
        break :blk std.Uri.parse(prefixed_uri) catch return error.UnparseableDockerHost;
    };

    const uri_path = try uri.path.toRawMaybeAlloc(gpa);
    defer gpa.free(uri_path);

    var host_buf: [std.Io.net.HostName.max_len]u8 = undefined;
    var uri_host_bytes: []const u8 = "";
    if (uri_path.len == 0) {
        const uri_host = std.Io.net.HostName.fromUri(uri, &host_buf) catch return error.UnparseableDockerUriHost;
        if (uri_host.bytes.len == 0) return error.EmptyDockerUriHost;
        uri_host_bytes = uri_host.bytes;
    }

    const scheme = std.meta.stringToEnum(Scheme, uri.scheme) orelse return error.UnknownSchemeDockerHost;
    return switch (scheme) {
        .unix => try unix(gpa, uri_path),
        .tcp => try tcp(gpa, uri_host_bytes, uri.port),
    };
}
