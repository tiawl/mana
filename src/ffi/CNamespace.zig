//! One loaded shared library (or the process default) plus the set of type
//! and symbol definitions obtained from ffi.cdef / ffi.load for that library.
//! Lookups via the CNamespace __index metamethod resolve symbol names to
//! function/data cdata using `defs` and `dynlib`.

const std = @import("std");
const pkg = @import("pkg");

const types = @import("types.zig");

const CType = types.CType;

pub const CNAMESPACE_MT_NAME = pkg.name ++ ".ffi.CNamespace";

const DynLib = union(enum) {
    named: std.DynLib,
    default: *anyopaque,
};

gpa: std.mem.Allocator,
dynlib: ?DynLib,
defs: std.StringHashMap(*CType),
cdef_sources: std.ArrayList(u8),

pub fn init(self: *@This(), gpa: std.mem.Allocator) void {
    self.gpa = gpa;
    self.defs = .init(self.gpa);
    self.dynlib = null;
    self.cdef_sources = .empty;
}

pub fn deinit(self: *@This()) void {
    if (self.dynlib) |*dynlib| switch (dynlib.*) {
        .named => |*n| n.close(),
        .default => {},
    };
    var it = self.defs.iterator();
    while (it.next()) |entry| {
        self.gpa.free(entry.key_ptr.*);
        // Force-free residual refs left by Lua userdata
        entry.value_ptr.*.forceFree();
    }
    self.defs.deinit();
    self.cdef_sources.deinit(self.gpa);
}
