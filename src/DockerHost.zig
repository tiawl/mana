//! Parsed DOCKER_HOST endpoint (unix socket or TCP).

const std = @import("std");

const DockerHost = @This();

pub const DEFAULT_SCHEME: Scheme = .unix;
const DEFAULT_UNIX_HOST = "/var/run/docker.sock";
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

fn deinit(self: *@This()) void {
    if (self.gpa) |gpa| gpa.free(self.name);
}
