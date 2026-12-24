//! Core FFI types: CType / CData, marshalling (cFromLua / luaFromC), and
//! libffi callback support.
//!
//! Type nodes form a shared graph; CData userdata are typed views onto bytes.
//! Conversion between Lua and C is explicit - no silent integer promotions.

const std = @import("std");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const report = @import("report");
const pkg = @import("pkg");

const errno = @import("errno.zig");

// Canonical representation of a C type node.
//
// Type nodes form a shared graph: recursive structs/unions point at the same
// CType instance everywhere they appear.  Lua CType userdata are therefore
// handles to these live nodes, not deep copies - which is why CType.__eq is
// pointer identity and why ffi.metatype applies to every cdata of that type
// (including nested fields obtained via ffi.type_of).
//
// Lifetime: external holders (CData userdata, namespace defs, derived pointer
// types, callbacks) call retain/release.  Structural edges use the per-edge
// `owned` flag so that a shared pointee is not double-freed.

pub const CType = @import("CType.zig");
pub const CData = @import("CData.zig");

const allocAligned = errno.allocAligned;

pub fn userdataMetatableIs(vm: *zlua.Lua, index: i32, comptime metatable_name: [:0]const u8) bool {
    vm.getMetatable(index) catch return false;
    _ = vm.getField(zlua.registry_index, pkg.name ++ ".ffi." ++ metatable_name);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
    vm.pop(2);
    return ok;
}

// Scratch storage for libffi scalar marshalling.
pub const Storage = extern union {
    sint: c.ffi_sarg,
    uint: c.ffi_arg,
    i64: i64,
    u64: u64,
    f32: f32,
    f64: f64,
    ld: c_longdouble,
    ptr: ?*anyopaque,
    bytes: [@sizeOf(c.ffi_arg)]u8,
};

// Write a signed integer `n` into `storage` using the exact C integer kind
// `i`.  Truncates / zero-extends as needed; never performs C default
// promotions.  Returns a pointer suitable for an ffi_call argument slot.
pub fn storeInt(storage: *Storage, i: aro.TypeStore.Type.Int, n: i64) error{CFromLuaUnsupportedFfiType}!*anyopaque {
    const bits: u64 = @bitCast(n);
    switch (i) {
        .char, .schar => {
            storage.sint = @as(i8, @truncate(n));
            return &storage.sint;
        },
        .uchar => {
            storage.uint = @as(u8, @truncate(bits));
            return &storage.uint;
        },
        .short => {
            storage.sint = @as(i16, @truncate(n));
            return &storage.sint;
        },
        .ushort => {
            storage.uint = @as(u16, @truncate(bits));
            return &storage.uint;
        },
        .int => {
            storage.sint = @as(i32, @truncate(n));
            return &storage.sint;
        },
        .uint => {
            storage.uint = @as(u32, @truncate(bits));
            return &storage.uint;
        },
        .long => {
            storage.sint = if (@sizeOf(c_long) == 8) n else @as(i32, @truncate(n));
            return &storage.sint;
        },
        .ulong => {
            storage.uint = if (@sizeOf(c_ulong) == 8) bits else @as(u32, @truncate(bits));
            return &storage.uint;
        },
        .long_long => {
            storage.i64 = n;
            return &storage.i64;
        },
        .ulong_long => {
            storage.u64 = bits;
            return &storage.u64;
        },
        else => return error.CFromLuaUnsupportedFfiType,
    }
}

// Read the integer bits of a CData according to its declared integer kind
// and return them as a sign-extended i64.  Counterpart to storeInt.
pub fn readCDataInteger(cd: *const CData, src: aro.TypeStore.Type.Int) error{CFromLuaUnsupportedFfiType}!i64 {
    const p: [*]const u8 = @ptrCast(cd.value);
    return switch (src) {
        .char, .schar => @as(i8, @bitCast(p[0])),
        .uchar => p[0],
        .short => std.mem.readInt(i16, p[0..2], .native),
        .ushort => std.mem.readInt(u16, p[0..2], .native),
        .int => std.mem.readInt(i32, p[0..4], .native),
        .uint => std.mem.readInt(u32, p[0..4], .native),
        .long => if (@sizeOf(c_long) == 8) std.mem.readInt(i64, p[0..8], .native) else @as(i64, std.mem.readInt(i32, p[0..4], .native)),
        .ulong => if (@sizeOf(c_ulong) == 8) @bitCast(std.mem.readInt(u64, p[0..8], .native)) else @as(i64, @intCast(std.mem.readInt(u32, p[0..4], .native))),
        .long_long => std.mem.readInt(i64, p[0..8], .native),
        .ulong_long => @bitCast(std.mem.readInt(u64, p[0..8], .native)),
        else => return error.CFromLuaUnsupportedFfiType,
    };
}

pub fn cFromLuaCDataIntegerCase(storage: *Storage, cd: *const CData, src: aro.TypeStore.Type.Int, dst: aro.TypeStore.Type.Int) error{CFromLuaUnsupportedFfiType}!?*anyopaque {
    // Read source integer kind, then narrow/widen into the callee parameter type.
    return try storeInt(storage, dst, try readCDataInteger(cd, src));
}

// Convert scalar cdata (int/float/bool/enum) into dst_mem.
// Used only by the named conversion helpers (int_cast / float_cast / ...).
// Returns false for aggregates or unsupported pairs; callers must not fall
// back to a silent same-size byte copy.
pub fn tryCastScalarCData(dst_ct: *const CType, src_cd: *const CData, dst_mem: []u8) bool {
    const src_ptr: [*]const u8 = @ptrCast(src_cd.value);

    const src_as_i64: ?i64 = switch (src_cd.ctype.inner) {
        .int => |si| readCDataInteger(src_cd, si) catch null,
        .@"enum" => |e| readCDataInteger(src_cd, e.tag.inner.int) catch null,
        .bool => if (src_ptr[0] != 0) @as(i64, 1) else 0,
        else => null,
    };

    const src_as_f64: ?f64 = switch (src_cd.ctype.inner) {
        .float => |sf| switch (sf) {
            .float => @as(f64, @as(*align(1) const f32, @ptrCast(src_ptr)).*),
            .double => @as(*align(1) const f64, @ptrCast(src_ptr)).*,
            .long_double => @floatCast(@as(*align(1) const c_longdouble, @ptrCast(src_ptr)).*),
            else => null,
        },
        .int, .@"enum", .bool => if (src_as_i64) |n| @floatFromInt(n) else null,
        else => null,
    };

    // Saturate float -> i64 the same way pushScalarConverted does for Lua numbers,
    // so out-of-range / non-finite values do not panic on @intFromFloat.
    const floatToI64 = struct {
        fn convert(f: f64) i64 {
            if (std.math.isNan(f)) return 0;
            if (f >= @as(f64, @floatFromInt(std.math.maxInt(i64)))) return std.math.maxInt(i64);
            if (f <= @as(f64, @floatFromInt(std.math.minInt(i64)))) return std.math.minInt(i64);
            return @intFromFloat(f);
        }
    }.convert;

    switch (dst_ct.inner) {
        .int => |di| {
            const n: i64 = src_as_i64 orelse (if (src_as_f64) |f| floatToI64(f) else return false);
            const bits: u64 = @bitCast(n);
            switch (di) {
                .char, .schar => @as(*align(1) i8, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .uchar => dst_mem[0] = @truncate(bits),
                .short => @as(*align(1) i16, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .ushort => @as(*align(1) u16, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .int => @as(*align(1) i32, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .uint => @as(*align(1) u32, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .long => @as(*align(1) c_long, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .ulong => @as(*align(1) c_ulong, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .long_long => @as(*align(1) i64, @ptrCast(dst_mem.ptr)).* = n,
                .ulong_long => @as(*align(1) u64, @ptrCast(dst_mem.ptr)).* = bits,
                else => return false,
            }
            return true;
        },
        .@"enum" => |e| {
            const n: i64 = src_as_i64 orelse (if (src_as_f64) |f| floatToI64(f) else return false);
            const bits: u64 = @bitCast(n);
            switch (e.tag.inner.int) {
                .char, .schar => @as(*align(1) i8, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .uchar => dst_mem[0] = @truncate(bits),
                .short => @as(*align(1) i16, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .ushort => @as(*align(1) u16, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .int => @as(*align(1) i32, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .uint => @as(*align(1) u32, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .long => @as(*align(1) c_long, @ptrCast(dst_mem.ptr)).* = @truncate(n),
                .ulong => @as(*align(1) c_ulong, @ptrCast(dst_mem.ptr)).* = @truncate(bits),
                .long_long => @as(*align(1) i64, @ptrCast(dst_mem.ptr)).* = n,
                .ulong_long => @as(*align(1) u64, @ptrCast(dst_mem.ptr)).* = bits,
                else => return false,
            }
            return true;
        },
        .float => |df| {
            const f: f64 = src_as_f64 orelse return false;
            switch (df) {
                .float => @as(*align(1) f32, @ptrCast(dst_mem.ptr)).* = @floatCast(f),
                .double => @as(*align(1) f64, @ptrCast(dst_mem.ptr)).* = f,
                .long_double => @as(*align(1) c_longdouble, @ptrCast(dst_mem.ptr)).* = @floatCast(f),
                else => return false,
            }
            return true;
        },
        .bool => {
            const truthy = if (src_as_i64) |n| n != 0 else if (src_as_f64) |f| f != 0 else return false;
            dst_mem[0] = if (truthy) 1 else 0;
            return true;
        },
        else => return false,
    }
}

pub fn cFromLua(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *const CType) (std.mem.Allocator.Error || error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedUserdata })!?*anyopaque {
    if (CData.is(vm, index)) {
        const cd = try vm.toUserdata(CData, index);
        const same_tag = std.meta.activeTag(cd.ctype.inner) == std.meta.activeTag(ct.inner);

        if (same_tag) {
            switch (ct.inner) {
                .int => |i| {
                    // Exact integer kind only; use ffi.int_cast for signedness/width changes.
                    if (cd.ctype.inner.int != i) return error.CFromLuaUnsupportedFfiType;
                    const storage = try arena_allocator.create(Storage);
                    return cFromLuaCDataIntegerCase(storage, cd, i, i);
                },
                .float => |f| {
                    const cd_f = cd.ctype.inner.float;
                    if (cd_f != f) return error.CFromLuaUnsupportedFfiType;
                    var storage = try arena_allocator.create(Storage);
                    const size = ct.sizeOf();
                    @memcpy(std.mem.asBytes(storage)[0..size], @as([*]const u8, @ptrCast(cd.value))[0..size]);
                    return switch (f) {
                        .float => &storage.f32,
                        .double => &storage.f64,
                        .long_double => &storage.ld,
                        else => return error.CFromLuaUnsupportedFfiType,
                    };
                },
                .bool => {
                    var storage = try arena_allocator.create(Storage);
                    storage.uint = if (@as(*const u8, @ptrCast(cd.value)).* != 0) 1 else 0;
                    return &storage.uint;
                },
                .pointer, .null => {
                    var storage = try arena_allocator.create(Storage);
                    storage.ptr = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
                    return @ptrCast(&storage.ptr);
                },
                .@"struct", .@"union", .array, .vector => {
                    const size = ct.sizeOf();
                    if (size == 0) return @ptrCast(@constCast(cd.value));
                    const buf = try allocAligned(arena_allocator, ct.alignOf(), size);
                    @memcpy(buf[0..size], @as([*]const u8, @ptrCast(cd.value))[0..size]);
                    return @ptrCast(buf.ptr);
                },
                // Opaque va_list handle: same ABI as a pointer - libffi gets a
                // pointer to the handle slot (ffi_type_pointer).
                .va_list => {
                    var storage = try arena_allocator.create(Storage);
                    storage.ptr = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
                    return @ptrCast(&storage.ptr);
                },
                .@"enum" => |e| {
                    // Exact enum tag kind only; no cross-width/signedness conversion.
                    const tag_ct = cd.ctype.inner.@"enum".tag;
                    if (tag_ct.inner.int != e.tag.inner.int) return error.CFromLuaUnsupportedFfiType;
                    const storage = try arena_allocator.create(Storage);
                    return cFromLuaCDataIntegerCase(storage, cd, tag_ct.inner.int, e.tag.inner.int);
                },
                else => return error.CFromLuaUnsupportedFfiType,
            }
        }

        // No cross-tag int/enum/bool conversions; use ffi.int_cast for those.
        // No same-size aggregate/array byte-copy: require exact type identity or
        // an explicit ffi.bit_cast. Size-only reinterpretation is hidden control flow.

        // CData present but no conversion: avoid falling through to toInteger/toNumber
        // (those produce less specific errors).
        return error.CFromLuaUnsupportedFfiType;
    }

    // Residual implicit conversions (Lua number -> int/float/enum, Lua string ->
    // pointer) are deliberately rejected.  Callers must box values first with
    // ffi.cdata + ffi.int_cast / ffi.float_cast / ffi.string_from_arr so
    // every conversion is an explicit path into the FFI.  Only exact-type
    // CData, light userdata for pointers, and Lua tables for struct/union
    // initialisers remain accepted here.
    var storage = try arena_allocator.create(Storage);
    switch (ct.inner) {
        // Plain Lua numbers / booleans are not accepted for scalar
        // parameters.  Box with ffi.cdata / ffi.int_cast / ffi.float_cast /
        // ffi.enum_from_int first.
        .int, .float, .@"enum", .bool => return error.CFromLuaUnsupportedFfiType,
        .func => {
            if (!CData.is(vm, index)) return error.CFromLuaUnsupportedFfiType;
            const cd = try vm.toUserdata(CData, index);
            storage.ptr = switch (cd.ctype.inner) {
                .func => @ptrCast(@constCast(cd.value)),
                .pointer => @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*,
                else => return error.CFromLuaUnsupportedFfiType,
            };
            return @ptrCast(&storage.ptr);
        },
        .pointer, .null => {
            switch (vm.typeOf(index)) {
                // nil is rejected: use the explicit ffi.NULL cdata instead of
                // silently treating Lua nil as a null pointer.
                // Plain Lua strings are also rejected: use ffi.string_from_arr / boxing helpers (or an
                // explicit char* cdata) so the conversion is visible at the
                // call site.
                .light_userdata => storage.ptr = @ptrCast(@constCast(vm.toPointer(index))),
                .userdata => {
                    const cd = try vm.toUserdata(CData, index);
                    // No array/aggregate-to-pointer decay. Use ffi.address_of or
                    // ffi.ptr_cast for arrays and other aggregates.
                    storage.ptr = switch (cd.ctype.inner) {
                        .func => @ptrCast(@constCast(cd.value)),
                        .pointer, .null => @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*,
                        else => return error.CFromLuaUnsupportedFfiType,
                    };
                },
                else => return error.CFromLuaUnsupportedFfiType,
            }
            return @ptrCast(&storage.ptr);
        },
        .@"struct", .@"union" => |rec| {
            if (vm.typeOf(index) != .table) return error.CFromLuaUnsupportedFfiType;

            const size = ct.sizeOf();
            const buf = try allocAligned(arena_allocator, ct.alignOf(), if (size == 0) 1 else size);
            @memset(buf[0..size], 0);

            for (rec.fields, 0..) |field, i| {
                vm.pushValue(index);
                _ = vm.pushString(field.name);
                _ = vm.getTable(-2);
                const has_named = vm.typeOf(-1) != .nil;
                if (!has_named) {
                    vm.pop(1);
                    vm.pushInteger(@intCast(i + 1));
                    _ = vm.getTable(-2);
                }

                if (vm.typeOf(-1) != .nil) {
                    const field_val_index: i32 = -1;
                    const field_ptr = try cFromLua(arena_allocator, vm, field_val_index, field.type);
                    if (field_ptr) |src| {
                        const fsize = field.type.sizeOf();
                        if (fsize > 0) @memcpy(buf[field.offset .. field.offset + fsize], @as([*]const u8, @ptrCast(src))[0..fsize]);
                    }
                }
                vm.pop(2);
            }
            return @ptrCast(buf.ptr);
        },
        else => return error.CFromLuaUnsupportedFfiType,
    }
}

pub fn luaFromC(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, storage: *const Storage) void {
    switch (ct.inner) {
        .void => {},
        .int => |i| switch (i) {
            .char, .schar => vm.pushInteger(@intCast(@as(i8, @bitCast(@as(u8, @truncate(storage.uint)))))),
            .short => vm.pushInteger(@intCast(@as(i16, @bitCast(@as(u16, @truncate(storage.uint)))))),
            .int => vm.pushInteger(@intCast(@as(i32, @bitCast(@as(u32, @truncate(storage.uint)))))),
            .long => vm.pushInteger(if (@sizeOf(c_long) == 8) storage.i64 else @intCast(@as(i32, @bitCast(@as(u32, @truncate(storage.uint)))))),
            .long_long => vm.pushInteger(storage.i64),
            .uchar => vm.pushInteger(@intCast(@as(u8, @truncate(storage.uint)))),
            .ushort => vm.pushInteger(@intCast(@as(u16, @truncate(storage.uint)))),
            .uint => vm.pushInteger(@intCast(@as(u32, @truncate(storage.uint)))),
            .ulong => {
                const u: u64 = if (@sizeOf(c_ulong) == 8) storage.u64 else @as(u32, @truncate(storage.uint));
                if (u <= std.math.maxInt(i64)) {
                    vm.pushInteger(@intCast(u));
                } else vm.pushNumber(@floatFromInt(u));
            },
            .ulong_long => if (storage.u64 <= std.math.maxInt(i64)) {
                vm.pushInteger(@intCast(storage.u64));
            } else vm.pushNumber(@floatFromInt(storage.u64)),
            else => report.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported integer width for return conversion", .{ .type = @tagName(i) }),
        },
        .float => |f| switch (f) {
            .float => vm.pushNumber(storage.f32),
            .double => vm.pushNumber(storage.f64),
            .long_double => vm.pushNumber(@floatCast(storage.ld)),
            else => vm.pushNumber(0),
        },
        .bool => vm.pushBoolean(storage.uint != 0),
        .pointer, .null => if (storage.ptr) |p| {
            var cd: CData = undefined;
            const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "Occured when allocating memory for luaFromC pointer case", .{});
            ptr_storage.* = p;
            // Share the canonical type node so CType.__eq and ffi.metatype work
            // across all cdata of this type.
            cd.init(ct, @ptrCast(ptr_storage));
            cd.push(vm);
        } else vm.pushNil(),
        .@"struct", .@"union", .array => report.lua.err(vm, error.LuaFromCUnsupportedCtype, "aggregate must be pushed via CData, not luaFromC(Storage)", .{ .type = @tagName(ct.inner) }),
        else => report.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported C type for Lua conversion", .{ .type = @tagName(ct.inner) }),
    }
}

// Infer the libffi type and value pointer for a single vararg argument.
//
// Design rule (deliberately different from C / LuaJIT FFI):
//   - Every vararg must already be CData with the exact type the callee
//     expects.  There are no default argument promotions (float -> double,
//     short -> int, etc.).
//   - Aggregates are rejected; the caller must pass ffi.address_of(...) or a
//     pointer cdata instead.
// Use ffi.int_cast / ffi.float_cast / ffi.cdata to obtain the right representation.
pub fn inferVarargTypeAndValue(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32) (std.mem.Allocator.Error || error{CFromLuaUnsupportedFfiType})!struct { *c.ffi_type, ?*anyopaque } {
    if (!CData.is(vm, index)) return error.CFromLuaUnsupportedFfiType;

    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "Expected CData userdata for vararg", .{});

    switch (cd.ctype.inner) {
        .pointer, .null, .func => {
            var storage = try arena_allocator.create(Storage);
            storage.ptr = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
            return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
        },
        .bool, .int, .float, .@"enum" => {
            // Pass by value with the cdata's exact type (no promotion).
            const ft = cd.ctype.getFfiType() catch |err| report.fatal(err, "Occured when getting ffi_type for vararg cdata", .{});
            return .{ ft, @ptrCast(@constCast(cd.value)) };
        },
        // No array/aggregate-to-pointer decay for varargs; pass address_of or pointer cdata.
        else => return error.CFromLuaUnsupportedFfiType,
    }
}

// libffi closure trampoline: convert C arguments into Lua values, invoke the
// registered Lua function, then write the return value back into `ret`.
// Variadic C signatures are rejected at registration time; this path only
// handles fixed-arity callbacks.
pub fn writeReturnToC(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *CType, ret: *anyopaque) error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedString, ExpectedUserdata }!void {
    const p = cFromLua(arena_allocator, vm, index, ct) catch |err| switch (err) {
        error.CFromLuaUnsupportedFfiType, error.ExpectedInteger, error.ExpectedNumber, error.ExpectedUserdata => |e| return e,
        error.OutOfMemory => report.fatal(err, "callback return conversion failed", .{}),
    };
    if (p) |src| {
        const size = ct.sizeOf();
        if (size > 0) @memcpy(@as([*]u8, @ptrCast(ret))[0..size], @as([*]const u8, @ptrCast(src))[0..size]);
    }
}
