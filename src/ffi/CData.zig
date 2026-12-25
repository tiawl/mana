//! Lua userdata wrapping a typed C value for the mana FFI.
//!
//! `ctype` is a retained handle to the shared type node; `value` points at
//! the actual bytes.

const std = @import("std");
const zlua = @import("zlua");
const aro = @import("aro");
const report = @import("report");

const errno = @import("errno.zig");
const CType = @import("CType.zig");
const meta = @import("meta.zig");
const storage_mod = @import("storage.zig");
const types = @import("types.zig");

const allocAligned = errno.allocAligned;
const pushFfiTable = meta.pushFfiTable;
const userdataMetatableIs = meta.userdataMetatableIs;
const Storage = storage_mod.Storage;
const luaFromC = types.luaFromC;

const CData = @This();

ctype: *CType,
value: *const anyopaque,
name: ?[]const u8 = null,
// Registry ref to a finalizer (Lua function or function cdata). 0 / no_ref = none.
// Set by ffi.gc; invoked from the CData metatable __gc metamethod.
gc_ref: c_int = 0,
// Runtime element count for incomplete array (VLA) cdata, or for the
// trailing flexible array of a VLS struct, created via
// ffi.cdata(ctype, nelem). null when not applicable. The CType stays
// incomplete; the concrete length lives here.
vla_len: ?u64 = null,
// Last field written via ffi.union_new_index (aliases the field name string
// stored on the CType; not owned). Used by tostring to show the active
// union member. null = show the first named field.
active_union_field: ?[]const u8 = null,

pub fn init(self: *@This(), ct: *CType, ptr: *const anyopaque) void {
    self.ctype = ct;
    self.value = ptr;
    // Leave name deterministic: callers often leave CData undefined before init.
    self.name = null;
    self.gc_ref = 0;
    self.vla_len = null;
    self.active_union_field = null;
}

// Element count for array/vector cdata: static length, or runtime VLA length.
pub fn elementCount(self: *const @This()) ?u64 {
    return switch (self.ctype.inner) {
        .array => |a| if (a.len != 0) a.len else self.vla_len,
        .vector => |v| v.len,
        else => null,
    };
}

// True when ctype is a struct with a trailing flexible array member.
pub fn ctypeIsVls(ct: *const CType) bool {
    return switch (ct.inner) {
        .@"struct" => |r| r.has_flexible_array,
        else => false,
    };
}

// Trailing flexible array field of a VLS struct, if any.
pub fn flexibleField(ct: *const CType) ?CType.Record.Field {
    const rec = switch (ct.inner) {
        .@"struct" => |r| r,
        else => return null,
    };
    if (!rec.has_flexible_array or rec.fields.len == 0) return null;
    const last = rec.fields[rec.fields.len - 1];
    if (last.type.inner != .array or last.type.inner.array.len != 0) return null;
    return last;
}

// Byte size of this cdata's payload (accounts for VLA / VLS runtime length).
pub fn byteSize(self: *const @This()) usize {
    if (self.vla_len) |n| {
        switch (self.ctype.inner) {
            .array => {
                const elem_sz = self.ctype.inner.array.item.sizeOf();
                return elem_sz *% @as(usize, @intCast(n));
            },
            .@"struct" => {
                // prefix size (offset of flexible array / sizeof incomplete struct)
                // plus nelem * flexible element size.
                if (flexibleField(self.ctype)) |flex| {
                    const elem_sz = flex.type.inner.array.item.sizeOf();
                    const tail = elem_sz *% @as(usize, @intCast(n));
                    return flex.offset +% tail;
                }
            },
            else => {},
        }
    }
    return self.ctype.sizeOf();
}

pub fn push(self: @This(), vm: *zlua.Lua) void {
    const TOP_OF_STACK = -1;
    const FFITABLE_NPOS = -2;
    const CDATA_NPOS = -2;
    // Lua CData userdata bumps CType ref. residual refs
    // force-freed in Ffi.deinit. Callers must not pre-retain solely for this push.
    _ = self.ctype.retain();
    const userdata = vm.newUserdata(@This(), 0);
    userdata.* = self;
    pushFfiTable(vm);
    _ = vm.getField(TOP_OF_STACK, "CData");
    vm.remove(FFITABLE_NPOS);
    vm.setMetatable(CDATA_NPOS);
}

pub fn is(vm: *zlua.Lua, index: i32) bool {
    return userdataMetatableIs(vm, index, "CData");
}

pub fn unwrapIntegerCase(vm: *zlua.Lua, int: *const aro.TypeStore.Type.Int, storage: *Storage, ptr: [*]u8) void {
    switch (int.*) {
        .char, .schar => storage.sint = @as(*align(1) const i8, @ptrCast(ptr)).*,
        .uchar => storage.uint = @as(*const u8, @ptrCast(ptr)).*,
        .short => storage.sint = @as(*align(1) const i16, @ptrCast(ptr)).*,
        .ushort => storage.uint = @as(*align(1) const u16, @ptrCast(ptr)).*,
        .int => storage.sint = @as(*align(1) const i32, @ptrCast(ptr)).*,
        .uint => storage.uint = @as(*align(1) const u32, @ptrCast(ptr)).*,
        .long => storage.sint = @as(*align(1) const c_long, @ptrCast(ptr)).*,
        .ulong => storage.uint = @as(*align(1) const c_ulong, @ptrCast(ptr)).*,
        .long_long => storage.sint = @as(*align(1) const i64, @ptrCast(ptr)).*,
        .ulong_long => storage.uint = @as(*align(1) const u64, @ptrCast(ptr)).*,
        else => report.lua.err(vm, error.LuaFromCDataUnsupportedFfiType, "Unsupported integer element type", .{}),
    }
}

pub fn unwrap(self: @This(), arena_allocator: std.mem.Allocator, vm: *zlua.Lua) void {
    const ptr: [*]u8 = @ptrCast(@constCast(self.value));
    var storage: Storage = undefined;
    var ct = self.ctype;
    switch (self.ctype.inner) {
        .int => |*i| unwrapIntegerCase(vm, i, &storage, ptr),
        .bool => storage.uint = if (@as(*const u8, @ptrCast(ptr)).* != 0) 1 else 0,
        .float => |f| switch (f) {
            .float => storage.f32 = @as(*align(1) const f32, @ptrCast(ptr)).*,
            .double => storage.f64 = @as(*align(1) const f64, @ptrCast(ptr)).*,
            .long_double => storage.ld = @as(*align(1) const c_longdouble, @ptrCast(ptr)).*,
            else => report.lua.err(vm, error.LuaFromCDataUnsupportedFfiType, "Unsupported float element type", .{}),
        },
        .pointer, .null => {
            storage.ptr = @as(*align(1) const ?*anyopaque, @ptrCast(ptr)).*;
            if (storage.ptr != null) report.lua.err(vm, error.LuaFromCDataUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) });
        },
        .@"enum" => |e| {
            unwrapIntegerCase(vm, &e.tag.inner.int, &storage, ptr);
            ct = e.tag;
        },
        else => report.lua.err(vm, error.LuaFromCDataUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
    }
    luaFromC(arena_allocator, vm, ct, &storage);
}

fn setIntegerCase(vm: *zlua.Lua, value_index: i32, int: *const aro.TypeStore.Type.Int, ptr: [*]u8) void {
    const n: i64 = blk: {
        if (vm.toInteger(value_index)) |v| break :blk v else |_| {}
        if (CData.is(vm, value_index)) {
            const src = vm.toUserdata(CData, value_index) catch |err| report.fatal(err, "Expected CData for integer write", .{});
            const src_ptr: [*]const u8 = @ptrCast(src.value);
            const src_int: aro.TypeStore.Type.Int = switch (src.ctype.inner) {
                .int => |i| i,
                .@"enum" => |e| e.tag.inner.int,
                .bool => break :blk if (src_ptr[0] != 0) @as(i64, 1) else 0,
                else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only integer/enum/bool cdata can be assigned to an integer field", .{}),
            };
            break :blk switch (src_int) {
                .char, .schar => @as(i64, @as(*align(1) const i8, @ptrCast(src_ptr)).*),
                .uchar => @as(i64, @as(*const u8, @ptrCast(src_ptr)).*),
                .short => @as(i64, @as(*align(1) const i16, @ptrCast(src_ptr)).*),
                .ushort => @as(i64, @as(*align(1) const u16, @ptrCast(src_ptr)).*),
                .int => @as(i64, @as(*align(1) const i32, @ptrCast(src_ptr)).*),
                .uint => @as(i64, @as(*align(1) const u32, @ptrCast(src_ptr)).*),
                .long => @as(i64, @as(*align(1) const c_long, @ptrCast(src_ptr)).*),
                .ulong => @as(i64, @intCast(@as(*align(1) const c_ulong, @ptrCast(src_ptr)).*)),
                .long_long => @as(*align(1) const i64, @ptrCast(src_ptr)).*,
                .ulong_long => @as(i64, @bitCast(@as(*align(1) const u64, @ptrCast(src_ptr)).*)),
                else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported source integer type for integer field write", .{}),
            };
        }
        report.lua.err(vm, error.ExpectedInteger, "Expected integer value", .{});
    };
    const bits: u64 = @bitCast(n);
    switch (int.*) {
        .char, .schar => @as(*align(1) i8, @ptrCast(ptr)).* = @truncate(n),
        .uchar => @as(*u8, @ptrCast(ptr)).* = @truncate(bits),
        .short => @as(*align(1) i16, @ptrCast(ptr)).* = @truncate(n),
        .ushort => @as(*align(1) u16, @ptrCast(ptr)).* = @truncate(bits),
        .int => @as(*align(1) i32, @ptrCast(ptr)).* = @truncate(n),
        .uint => @as(*align(1) u32, @ptrCast(ptr)).* = @truncate(bits),
        .long => @as(*align(1) c_long, @ptrCast(ptr)).* = @truncate(n),
        .ulong => @as(*align(1) c_ulong, @ptrCast(ptr)).* = @truncate(bits),
        .long_long => @as(*align(1) i64, @ptrCast(ptr)).* = n,
        .ulong_long => @as(*align(1) u64, @ptrCast(ptr)).* = bits,
        else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported integer element type", .{}),
    }
}

pub fn set(self: @This(), vm: *zlua.Lua, value_index: i32) void {
    const ptr: [*]u8 = @ptrCast(@constCast(self.value));
    switch (self.ctype.inner) {
        .int => |*i| setIntegerCase(vm, value_index, i, ptr),
        .bool => {
            // Lua toBoolean treats any non-nil/non-false value as true, including
            // the number 0 and all userdata. Accept explicit 0/1 from integers
            // and integer/bool CData so CData-only writers can store false.
            const bit: u8 = blk: {
                switch (vm.typeOf(value_index)) {
                    .boolean => break :blk if (vm.toBoolean(value_index)) 1 else 0,
                    .number => {
                        if (vm.toInteger(value_index)) |v| {
                            break :blk if (v != 0) @as(u8, 1) else 0;
                        } else |_| {
                            const n = vm.toNumber(value_index) catch 0;
                            break :blk if (n != 0) @as(u8, 1) else 0;
                        }
                    },
                    .userdata => {
                        if (CData.is(vm, value_index)) {
                            const src = vm.toUserdata(CData, value_index) catch |err| report.fatal(err, "Expected CData for bool write", .{});
                            const src_ptr: [*]const u8 = @ptrCast(src.value);
                            break :blk switch (src.ctype.inner) {
                                .bool => if (src_ptr[0] != 0) @as(u8, 1) else 0,
                                .int => |si| switch (si) {
                                    .char, .schar => if (@as(*align(1) const i8, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .uchar => if (src_ptr[0] != 0) @as(u8, 1) else 0,
                                    .short => if (@as(*align(1) const i16, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .ushort => if (@as(*align(1) const u16, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .int => if (@as(*align(1) const i32, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .uint => if (@as(*align(1) const u32, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .long => if (@as(*align(1) const c_long, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .ulong => if (@as(*align(1) const c_ulong, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .long_long => if (@as(*align(1) const i64, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    .ulong_long => if (@as(*align(1) const u64, @ptrCast(src_ptr)).* != 0) @as(u8, 1) else 0,
                                    else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported integer type for bool field write", .{}),
                                },
                                else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only bool or integer cdata can be assigned to a bool field", .{ .type = @tagName(src.ctype.inner) }),
                            };
                        }
                        report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only boolean, number, or bool/integer cdata supported as bool value", .{});
                    },
                    else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only boolean, number, or bool/integer cdata supported as bool value", .{}),
                }
            };
            @as(*u8, @ptrCast(ptr)).* = bit;
        },
        .float => |f| {
            // Accept a Lua number or float/integer CData (newindex helpers
            // require CData values; plain numbers remain allowed for set).
            const n: f64 = blk: {
                if (vm.toNumber(value_index)) |v| break :blk v else |_| {}
                if (CData.is(vm, value_index)) {
                    const src = vm.toUserdata(CData, value_index) catch |err| report.fatal(err, "Expected CData for float write", .{});
                    const src_ptr: [*]const u8 = @ptrCast(src.value);
                    break :blk switch (src.ctype.inner) {
                        .float => |sf| switch (sf) {
                            .float => @as(f64, @as(*align(1) const f32, @ptrCast(src_ptr)).*),
                            .double => @as(*align(1) const f64, @ptrCast(src_ptr)).*,
                            .long_double => @floatCast(@as(*align(1) const c_longdouble, @ptrCast(src_ptr)).*),
                            else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported source float type for float field write", .{}),
                        },
                        .int => |si| switch (si) {
                            .char, .schar => @floatFromInt(@as(*align(1) const i8, @ptrCast(src_ptr)).*),
                            .uchar => @floatFromInt(@as(*const u8, @ptrCast(src_ptr)).*),
                            .short => @floatFromInt(@as(*align(1) const i16, @ptrCast(src_ptr)).*),
                            .ushort => @floatFromInt(@as(*align(1) const u16, @ptrCast(src_ptr)).*),
                            .int => @floatFromInt(@as(*align(1) const i32, @ptrCast(src_ptr)).*),
                            .uint => @floatFromInt(@as(*align(1) const u32, @ptrCast(src_ptr)).*),
                            .long => @floatFromInt(@as(*align(1) const c_long, @ptrCast(src_ptr)).*),
                            .ulong => @floatFromInt(@as(*align(1) const c_ulong, @ptrCast(src_ptr)).*),
                            .long_long => @floatFromInt(@as(*align(1) const i64, @ptrCast(src_ptr)).*),
                            .ulong_long => @floatFromInt(@as(*align(1) const u64, @ptrCast(src_ptr)).*),
                            else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported source integer type for float field write", .{}),
                        },
                        else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only float or integer cdata can be assigned to a float field", .{ .type = @tagName(src.ctype.inner) }),
                    };
                }
                report.lua.err(vm, error.ExpectedNumber, "Expected number value", .{});
            };
            switch (f) {
                .float => @as(*align(1) f32, @ptrCast(ptr)).* = @floatCast(n),
                .double => @as(*align(1) f64, @ptrCast(ptr)).* = n,
                .long_double => @as(*align(1) c_longdouble, @ptrCast(ptr)).* = @floatCast(n),
                else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported float element type", .{}),
            }
        },
        .pointer, .null => {
            switch (vm.typeOf(value_index)) {
                // nil is rejected: use the explicit ffi.NULL cdata instead of
                // silently treating Lua nil as a null pointer.
                .light_userdata => @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = @ptrCast(@constCast(vm.toPointer(value_index))),
                .string => {
                    const s = vm.toString(value_index) catch |err| report.fatal(err, "Expected string value for pointer write", .{});
                    @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = @ptrCast(@constCast(s.ptr));
                },
                .userdata => if (@This().is(vm, value_index)) {
                    const src = vm.toUserdata(@This(), value_index) catch |err| report.fatal(err, "Expected CData for pointer write", .{});
                    // No array/aggregate-to-pointer decay; use address_of or pointer cdata.
                    const p: ?*anyopaque = switch (src.ctype.inner) {
                        .pointer, .null, .func => @as(*align(1) const ?*anyopaque, @ptrCast(src.value)).*,
                        else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "pointer store expects a pointer, null, or function cdata; use ffi.address_of for arrays/aggregates", .{ .type = @tagName(src.ctype.inner) }),
                    };
                    @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = p;
                } else report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only lightuserdata or pointer/null/func cdata supported as pointer value (use ffi.NULL for null)", .{}),
                else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Only lightuserdata or pointer/null/func cdata supported as pointer value (use ffi.NULL for null)", .{}),
            }
        },
        .@"struct", .@"union", .array, .vector => {
            if (!@This().is(vm, value_index)) report.lua.err(vm, error.CDataSetUnsupportedFfiType, "aggregate / vector write expects cdata (use ffi.arr_splat / ffi.vec_splat / ffi.struct_splat / ffi.union_splat to allocate a filled value)", .{});
            const src = vm.toUserdata(@This(), value_index) catch |err| report.fatal(err, "Expected CData for aggregate/vector write", .{});
            const sz = self.ctype.sizeOf();
            const src_bytes: [*]const u8 = @ptrCast(src.value);
            @memcpy(ptr[0..sz], src_bytes[0..sz]);
        },
        .@"enum" => |e| setIntegerCase(vm, value_index, &e.tag.inner.int, ptr),
        else => report.lua.err(vm, error.CDataSetUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
    }
}
