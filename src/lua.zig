//! Dual-context Lua scripting layer that drives the scheduler from user
//! configuration.
//!
//! Loads the user's `mana.lua` script, exposes a restricted API
//! under the `mana` namespace during the *build* context
//! (`mana.build.add_*_task` / `mana.build.add_mutex` constructors that return
//! `Task` and `Mutex` userdata; ordering via `Task:depends_on` /
//! `Task:runs_after`) and a different API during the *run* context
//! (`mana.run.call_docker_*`, `Mutex:lock` / `Mutex:unlock`, custom-task
//! execution).  Also wires the custom FFI (`mana.ffi`) and JSON helpers into
//! the Lua VM.

const std = @import("std");
const report = @import("report");

const Lua = @import("Lua.zig");

pub const ConfigSelection = Lua.ConfigSelection;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    Lua.instance.init(gpa, io, environ, pool_size);
}

pub fn deinit() void {
    Lua.instance.deinit();
}

pub fn build(rule: [:0]const u8, args: []const []const u8, config: ConfigSelection) void {
    Lua.instance.build(rule, args, config);
}

pub fn run() report.ExitCode {
    return Lua.instance.run();
}
