//! Custom Foreign Function Interface for Lua, built on libffi and the Aro
//! C parser.
//!
//! Provides an explicit, lower-level alternative to the LuaJIT FFI.  There
//! are no silent integer promotions, array decays, or C-syntax sugar; every
//! conversion and call must be expressed with the dedicated helpers
//! (`ffi.intcast`, `ffi.call`, etc.).  Types are first-class userdata
//! (CType / CData) with predictable lifetime and metatype sharing for
//! recursive structures.  The module is initialised once and then exposes
//! distinct globals for the build and run contexts.

const std = @import("std");
const builtin = @import("builtin");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const log = @import("log");
const build = @import("build");

fn allocAligned(allocator: std.mem.Allocator, alignment: std.mem.Alignment, size: usize) std.mem.Allocator.Error![]u8 {
    if (size == 0) return try allocator.alloc(u8, 0);
    const ptr = allocator.rawAlloc(size, alignment, @returnAddress()) orelse return error.OutOfMemory;
    return ptr[0..size];
}

var singleton: Ffi = undefined;

pub fn init(arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
    singleton.init(arena_instance, gpa, io, environ);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn setBuildGlobals(vm: *zlua.Lua) void {
    singleton.setBuildGlobals(vm);
}

pub fn setRunGlobals(vm: *zlua.Lua, run_wrong_context_fn: zlua.CFn) void {
    singleton.setRunGlobals(vm, run_wrong_context_fn);
}

// Lua CFunction wrappers that forward into the Ffi singleton.  The same
// set of names is installed in both build and run contexts; setRunGlobals
// can replace individual entries with a wrong-context stub when needed.
const ffi = struct {
    fn addressof(vm: *zlua.Lua) i32 {
        return singleton.addressof(vm);
    }

    fn intcast(vm: *zlua.Lua) i32 {
        return singleton.intcast(vm);
    }

    fn enumfromint(vm: *zlua.Lua) i32 {
        return singleton.enumfromint(vm);
    }

    fn intfromenum(vm: *zlua.Lua) i32 {
        return singleton.intfromenum(vm);
    }

    fn floatcast(vm: *zlua.Lua) i32 {
        return singleton.floatcast(vm);
    }

    fn intfromfloat(vm: *zlua.Lua) i32 {
        return singleton.intfromfloat(vm);
    }

    fn floatfromint(vm: *zlua.Lua) i32 {
        return singleton.floatfromint(vm);
    }

    fn bitcast(vm: *zlua.Lua) i32 {
        return singleton.bitcast(vm);
    }

    fn ptrcast(vm: *zlua.Lua) i32 {
        return singleton.ptrcast(vm);
    }

    fn ptrfromint(vm: *zlua.Lua) i32 {
        return singleton.ptrfromint(vm);
    }

    fn intfromptr(vm: *zlua.Lua) i32 {
        return singleton.intfromptr(vm);
    }

    fn callback(vm: *zlua.Lua) i32 {
        return singleton.callback(vm);
    }

    fn cdata(vm: *zlua.Lua) i32 {
        return singleton.cdata(vm);
    }

    fn cdef(vm: *zlua.Lua) i32 {
        return singleton.cdef(vm);
    }

    fn ctype(vm: *zlua.Lua) i32 {
        return singleton.ctype(vm);
    }

    fn load(vm: *zlua.Lua) i32 {
        return singleton.load(vm);
    }

    fn namespace(vm: *zlua.Lua) i32 {
        return singleton.namespace(vm);
    }

    fn set(vm: *zlua.Lua) i32 {
        return singleton.set(vm);
    }

    fn splat(vm: *zlua.Lua) i32 {
        return singleton.splat(vm);
    }

    fn abi(vm: *zlua.Lua) i32 {
        return singleton.abi(vm);
    }

    fn sizeof(vm: *zlua.Lua) i32 {
        return singleton.sizeof(vm);
    }

    fn alignof(vm: *zlua.Lua) i32 {
        return singleton.alignof(vm);
    }

    fn offsetof(vm: *zlua.Lua) i32 {
        return singleton.offsetof(vm);
    }

    fn string(vm: *zlua.Lua) i32 {
        return singleton.string(vm);
    }

    fn typeof(vm: *zlua.Lua) i32 {
        return singleton.typeof(vm);
    }

    fn typeinfo(vm: *zlua.Lua) i32 {
        return singleton.typeinfo(vm);
    }

    fn unwrap(vm: *zlua.Lua) i32 {
        return singleton.unwrap(vm);
    }

    fn metatype(vm: *zlua.Lua) i32 {
        return singleton.metatype(vm);
    }

    fn call(vm: *zlua.Lua) i32 {
        return singleton.call(vm);
    }

    fn get(vm: *zlua.Lua) i32 {
        return singleton.get(vm);
    }

    fn deref(vm: *zlua.Lua) i32 {
        return singleton.deref(vm);
    }

    fn isctype(vm: *zlua.Lua) i32 {
        return singleton.isctype(vm);
    }

    fn iscdata(vm: *zlua.Lua) i32 {
        return singleton.iscdata(vm);
    }

    const CType = struct {
        fn __eq(vm: *zlua.Lua) i32 {
            return singleton.ctypeEq(vm);
        }
    };

    const CData = struct {
        fn __tostring(vm: *zlua.Lua) i32 {
            return singleton.cdataToString(vm);
        }
        fn __index(vm: *zlua.Lua) i32 {
            return singleton.cdataIndex(vm);
        }
        fn __newindex(vm: *zlua.Lua) i32 {
            return singleton.cdataNewIndex(vm);
        }
        fn __call(vm: *zlua.Lua) i32 {
            return singleton.cdataCall(vm);
        }
        fn __len(vm: *zlua.Lua) i32 {
            return singleton.cdataUnaryOp(vm, .__len);
        }
        fn __unm(vm: *zlua.Lua) i32 {
            return singleton.cdataUnaryOp(vm, .__unm);
        }
        fn __bnot(vm: *zlua.Lua) i32 {
            return singleton.cdataUnaryOp(vm, .__bnot);
        }
        fn __add(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__add);
        }
        fn __sub(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__sub);
        }
        fn __mul(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__mul);
        }
        fn __div(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__div);
        }
        fn __mod(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__mod);
        }
        fn __pow(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__pow);
        }
        fn __concat(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__concat);
        }
        fn __eq(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__eq);
        }
        fn __lt(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__lt);
        }
        fn __le(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__le);
        }
        fn __band(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__band);
        }
        fn __bor(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__bor);
        }
        fn __bxor(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__bxor);
        }
        fn __shl(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__shl);
        }
        fn __shr(vm: *zlua.Lua) i32 {
            return singleton.cdataBinaryOp(vm, .__shr);
        }
    };

    const CNamespace = struct {
        fn __index(vm: *zlua.Lua) i32 {
            return singleton.cnamespaceIndex(vm);
        }
    };

    const Index = struct {
        fn __index(vm: *zlua.Lua) i32 {
            return singleton.indexIndex(vm);
        }
    };
};

// Scratch storage large enough for any scalar that libffi may pass by value.
// Used when marshalling Lua/CData values into (and out of) ffi_call slots.
const Storage = extern union {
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
fn storeInt(storage: *Storage, i: aro.TypeStore.Type.Int, n: i64) error{CFromLuaUnsupportedFfiType}!*anyopaque {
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
fn readCDataInteger(cd: *const CData, src: aro.TypeStore.Type.Int) error{CFromLuaUnsupportedFfiType}!i64 {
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

fn cFromLuaCDataIntegerCase(storage: *Storage, cd: *const CData, src: aro.TypeStore.Type.Int, dst: aro.TypeStore.Type.Int) error{CFromLuaUnsupportedFfiType}!?*anyopaque {
    // Read source integer kind, then narrow/widen into the callee parameter type.
    return try storeInt(storage, dst, try readCDataInteger(cd, src));
}

// Convert scalar cdata (int/float/bool/enum) into dst_mem. Returns false for aggregates
// or unsupported pairs so the caller can fall back to a raw byte copy.
fn tryCastScalarCData(dst_ct: *const CType, src_cd: *const CData, dst_mem: []u8) bool {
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

    switch (dst_ct.inner) {
        .int => |di| {
            const n: i64 = src_as_i64 orelse (if (src_as_f64) |f| @intFromFloat(f) else return false);
            const bits: u64 = @bitCast(n);
            switch (di) {
                .char, .schar => {
                    @as(*align(1) i8, @ptrCast(dst_mem.ptr)).* = @truncate(n);
                },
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
            const n: i64 = src_as_i64 orelse (if (src_as_f64) |f| @intFromFloat(f) else return false);
            const bits: u64 = @bitCast(n);
            switch (e.tag.inner.int) {
                .char, .schar => {
                    @as(*align(1) i8, @ptrCast(dst_mem.ptr)).* = @truncate(n);
                },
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

const Callback = struct {
    cif: c.ffi_cif,
    arg_ffi_types: []?*c.ffi_type,
    closure: *c.ffi_closure,
    code: *anyopaque,
    func_ct: *CType,
    lua_ref: c_int,
    vm: *zlua.Lua,
};

fn cFromLua(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *const CType) (std.mem.Allocator.Error || error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedUserdata })!?*anyopaque {
    if (CData.is(vm, index)) {
        const cd = try vm.toUserdata(CData, index);
        const same_tag = std.meta.activeTag(cd.ctype.inner) == std.meta.activeTag(ct.inner);

        if (same_tag) {
            switch (ct.inner) {
                .int => |i| {
                    // Exact integer kind only; use ffi.intcast for signedness/width changes.
                    if (cd.ctype.inner.int != i) return error.CFromLuaUnsupportedFfiType;
                    const storage = try arena.create(Storage);
                    return cFromLuaCDataIntegerCase(storage, cd, i, i);
                },
                .float => |f| {
                    const cd_f = cd.ctype.inner.float;
                    if (cd_f != f) return error.CFromLuaUnsupportedFfiType;
                    var storage = try arena.create(Storage);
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
                    var storage = try arena.create(Storage);
                    storage.uint = if (@as(*const u8, @ptrCast(cd.value)).* != 0) 1 else 0;
                    return &storage.uint;
                },
                .pointer, .null => {
                    var storage = try arena.create(Storage);
                    storage.ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                    return @ptrCast(&storage.ptr);
                },
                .@"struct", .@"union", .array, .vector => {
                    const size = ct.sizeOf();
                    if (size == 0) return @ptrCast(@constCast(cd.value));
                    const buf = try allocAligned(arena, ct.alignOf(), size);
                    @memcpy(buf[0..size], @as([*]const u8, @ptrCast(cd.value))[0..size]);
                    return @ptrCast(buf.ptr);
                },
                .@"enum" => |e| {
                    // Exact enum tag kind only; no cross-width/signedness conversion.
                    const tag_ct = cd.ctype.inner.@"enum".tag;
                    if (tag_ct.inner.int != e.tag.inner.int) return error.CFromLuaUnsupportedFfiType;
                    const storage = try arena.create(Storage);
                    return cFromLuaCDataIntegerCase(storage, cd, tag_ct.inner.int, e.tag.inner.int);
                },
                else => return error.CFromLuaUnsupportedFfiType,
            }
        }

        // No cross-tag int/enum/bool conversions; use ffi.intcast for those.

        if ((ct.inner == .@"struct" or ct.inner == .@"union") and (cd.ctype.inner == .@"struct" or cd.ctype.inner == .@"union" or cd.ctype.inner == .array)) {
            const dst_size = ct.sizeOf();
            const src_size = cd.ctype.sizeOf();
            if (dst_size == src_size and dst_size > 0) {
                const buf = try allocAligned(arena, ct.alignOf(), dst_size);
                @memcpy(buf[0..dst_size], @as([*]const u8, @ptrCast(cd.value))[0..src_size]);
                return @ptrCast(buf.ptr);
            }

            return error.CFromLuaUnsupportedFfiType;
        }

        // CData present but no conversion: avoid falling through to toInteger/toNumber
        // (those produce less specific errors).
        return error.CFromLuaUnsupportedFfiType;
    }

    var storage = try arena.create(Storage);
    switch (ct.inner) {
        .int => |i| {
            return try storeInt(storage, i, try vm.toInteger(index));
        },
        .float => |f| {
            const n = try vm.toNumber(index);
            switch (f) {
                .float => {
                    storage.f32 = @floatCast(n);
                    return &storage.f32;
                },
                .double => {
                    storage.f64 = n;
                    return &storage.f64;
                },
                .long_double => {
                    storage.ld = @floatCast(n);
                    return &storage.ld;
                },
                else => return error.CFromLuaUnsupportedFfiType,
            }
        },
        .bool => {
            storage.uint = if (vm.toBoolean(index)) 1 else 0;
            return &storage.uint;
        },
        .func => {
            if (!CData.is(vm, index)) return error.CFromLuaUnsupportedFfiType;
            const cd = try vm.toUserdata(CData, index);
            storage.ptr = switch (cd.ctype.inner) {
                .func => @ptrCast(@constCast(cd.value)),
                .pointer => @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*,
                else => return error.CFromLuaUnsupportedFfiType,
            };
            return @ptrCast(&storage.ptr);
        },
        .pointer, .null => {
            switch (vm.typeOf(index)) {
                .nil => storage.ptr = null,
                .light_userdata => storage.ptr = @ptrCast(@constCast(vm.toPointer(index))),
                .string => {
                    const s = vm.toString(index) catch unreachable;
                    storage.ptr = @ptrCast(@constCast(s.ptr));
                },
                .userdata => {
                    const cd = try vm.toUserdata(CData, index);
                    // No array/aggregate-to-pointer decay. Use ffi.addressof or
                    // ffi.ptrcast for arrays and other aggregates.
                    storage.ptr = switch (cd.ctype.inner) {
                        .func => @ptrCast(@constCast(cd.value)),
                        .pointer, .null => @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*,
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
            const buf = try allocAligned(arena, ct.alignOf(), if (size == 0) 1 else size);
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
                    const field_ptr = try cFromLua(arena, vm, field_val_index, field.type);
                    if (field_ptr) |src| {
                        const fsize = field.type.sizeOf();
                        if (fsize > 0) @memcpy(buf[field.offset .. field.offset + fsize], @as([*]const u8, @ptrCast(src))[0..fsize]);
                    }
                }
                vm.pop(2);
            }
            return @ptrCast(buf.ptr);
        },
        .@"enum" => |e| {
            return try storeInt(storage, e.tag.inner.int, try vm.toInteger(index));
        },
        else => return error.CFromLuaUnsupportedFfiType,
    }
}

fn luaFromC(arena: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, storage: *const Storage) void {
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
            else => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported integer width for return conversion", .{ .type = @tagName(i) }),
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
            const ptr_storage = arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating memory for luaFromC pointer case", .{});
            ptr_storage.* = p;
            // Share the canonical type node so CType.__eq and ffi.metatype work
            // across all cdata of this type.
            cd.init(ct, @ptrCast(ptr_storage));
            cd.push(vm);
        } else vm.pushNil(),
        .@"struct", .@"union", .array => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "aggregate must be pushed via CData, not luaFromC(Storage)", .{ .type = @tagName(ct.inner) }),
        else => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported C type for Lua conversion", .{ .type = @tagName(ct.inner) }),
    }
}

// Infer the libffi type and value pointer for a single vararg argument.
//
// Design rule (deliberately different from C / LuaJIT FFI):
//   - Every vararg must already be CData with the exact type the callee
//     expects.  There are no default argument promotions (float -> double,
//     short -> int, etc.).
//   - Aggregates are rejected; the caller must pass ffi.addressof(...) or a
//     pointer cdata instead.
// Use ffi.intcast / ffi.floatcast / ffi.cdata to obtain the right representation.
fn inferVarargTypeAndValue(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32) (std.mem.Allocator.Error || error{CFromLuaUnsupportedFfiType})!struct { *c.ffi_type, ?*anyopaque } {
    if (!CData.is(vm, index)) return error.CFromLuaUnsupportedFfiType;

    const cd = vm.toUserdata(CData, index) catch |err| log.fatal(err, "Expected CData userdata for vararg", .{});

    switch (cd.ctype.inner) {
        .pointer, .null, .func => {
            var storage = try arena.create(Storage);
            storage.ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
            return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
        },
        .bool, .int, .float, .@"enum" => {
            // Pass by value with the cdata's exact type (no promotion).
            const ft = cd.ctype.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for vararg cdata", .{});
            return .{ ft, @ptrCast(@constCast(cd.value)) };
        },
        // No array/aggregate-to-pointer decay for varargs; pass addressof or pointer cdata.
        else => return error.CFromLuaUnsupportedFfiType,
    }
}

fn pushArgFromC(arena: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, arg_storage: *anyopaque) void {
    var storage: Storage = undefined;
    switch (ct.inner) {
        .int => |i| switch (i) {
            .char, .schar => storage.sint = @as(*const i8, @ptrCast(@alignCast(arg_storage))).*,
            .short => storage.sint = @as(*const i16, @ptrCast(@alignCast(arg_storage))).*,
            .int => storage.sint = @as(*const i32, @ptrCast(@alignCast(arg_storage))).*,
            .long => storage.sint = @as(*const c_long, @ptrCast(@alignCast(arg_storage))).*,
            .long_long => storage.i64 = @as(*const i64, @ptrCast(@alignCast(arg_storage))).*,
            .uchar => storage.uint = @as(*const u8, @ptrCast(arg_storage)).*,
            .ushort => storage.uint = @as(*const u16, @ptrCast(@alignCast(arg_storage))).*,
            .uint => storage.uint = @as(*const u32, @ptrCast(@alignCast(arg_storage))).*,
            .ulong => storage.uint = @as(*const c_ulong, @ptrCast(@alignCast(arg_storage))).*,
            .ulong_long => storage.u64 = @as(*const u64, @ptrCast(@alignCast(arg_storage))).*,
            else => {
                singleton.freeAllPendingCallArenas();
                log.lua.err(vm, error.FfiCallbackUnsupportedType, "unsupported callback arg int", .{});
            },
        },
        .float => |f| switch (f) {
            .float => storage.f32 = @as(*const f32, @ptrCast(@alignCast(arg_storage))).*,
            .double => storage.f64 = @as(*const f64, @ptrCast(@alignCast(arg_storage))).*,
            .long_double => storage.ld = @as(*const c_longdouble, @ptrCast(@alignCast(arg_storage))).*,
            else => {},
        },
        .bool => storage.uint = if (@as(*const u8, @ptrCast(arg_storage)).* != 0) 1 else 0,
        .pointer, .null => {
            const p = @as(*const ?*anyopaque, @ptrCast(@alignCast(arg_storage))).*;
            storage.ptr = p;
            var cd: CData = undefined;
            const ptr_storage = arena.create(?*anyopaque) catch |err| log.fatal(err, "callback pointer arg storage allocation failed", .{});
            ptr_storage.* = p;
            cd.init(ct, @ptrCast(ptr_storage));
            cd.push(vm);
            return;
        },
        .@"struct", .@"union", .array => {
            const size = ct.sizeOf();
            const alignment = ct.alignOf();

            const src: [*]const u8 = @ptrCast(arg_storage);

            const buf = allocAligned(arena, alignment, if (size == 0) 1 else size) catch |err| log.fatal(err, "callback aggregate arg allocation failed", .{});
            if (size > 0) @memcpy(buf[0..size], src[0..size]);

            var cd: CData = undefined;
            cd.init(ct, buf.ptr);
            cd.push(vm);
            return;
        },
        else => {
            singleton.freeAllPendingCallArenas();
            log.lua.err(vm, error.FfiCallbackUnsupportedType, "unsupported callback arg type", .{ .type = @tagName(ct.inner) });
        },
    }
    luaFromC(arena, vm, ct, &storage);
}

fn writeReturnToC(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *CType, ret: *anyopaque) error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedString, ExpectedUserdata }!void {
    const p = cFromLua(arena, vm, index, ct) catch |err| switch (err) {
        error.CFromLuaUnsupportedFfiType, error.ExpectedInteger, error.ExpectedNumber, error.ExpectedUserdata => |e| return e,
        error.OutOfMemory => log.fatal(err, "callback return conversion failed", .{}),
    };
    if (p) |src| {
        const size = ct.sizeOf();
        if (size > 0) @memcpy(@as([*]u8, @ptrCast(ret))[0..size], @as([*]const u8, @ptrCast(src))[0..size]);
    }
}

// libffi closure trampoline: convert C arguments into Lua values, invoke the
// registered Lua function, then write the return value back into `ret`.
// Variadic C signatures are rejected at registration time; this path only
// handles fixed-arity callbacks.
fn callLuaCallback(cif: [*c]c.ffi_cif, ret: ?*anyopaque, args: [*c]?*anyopaque, user_data: ?*anyopaque) callconv(.c) void {
    _ = cif;
    const cb: *Callback = @ptrCast(@alignCast(user_data.?));
    const vm = cb.vm;
    const func = cb.func_ct.inner.func;

    _ = vm.getIndexRaw(zlua.registry_index, cb.lua_ref);

    var tmp_arena_instance = std.heap.ArenaAllocator.init(singleton.gpa);
    const tmp = tmp_arena_instance.allocator();

    singleton.pushPendingCallArena(&tmp_arena_instance);

    for (func.params, 0..) |param, i| {
        const slot = args[i] orelse {
            singleton.freeAllPendingCallArenas();
            log.lua.err(vm, error.FfiCallbackNullArgSlot, "libffi passed a null argument slot", .{ .index = i });
        };
        pushArgFromC(tmp, vm, param.type, slot);
    }

    const nret: i32 = if (func.return_type.inner == .void) 0 else 1;

    vm.protectedCall(.{ .args = @intCast(func.params.len), .results = nret }) catch {
        const msg = vm.toString(-1) catch "unknown error in FFI callback";
        vm.pop(1);
        singleton.freeAllPendingCallArenas();
        log.lua.err(vm, error.FfiCallbackLuaError, "Lua error inside FFI callback", .{ .message = msg });
    };

    if (func.return_type.inner == .void) {
        singleton.popPendingCallArena();
        tmp_arena_instance.deinit();
        return;
    }

    writeReturnToC(tmp, vm, -1, func.return_type, ret.?) catch |err| {
        singleton.freeAllPendingCallArenas();
        log.lua.err(vm, err, "Unexpected type for callback return data", .{});
    };
    vm.pop(1);
    singleton.popPendingCallArena();
    tmp_arena_instance.deinit();
}

fn userdataMetatableIs(vm: *zlua.Lua, index: i32, metatable_name: [:0]const u8) bool {
    vm.getMetatable(index) catch return false;
    _ = vm.getGlobal("ffi");
    _ = vm.getField(-1, metatable_name);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -3);
    vm.pop(3);
    return ok;
}

// Canonical representation of a C type node.
//
// Type nodes form a shared graph: recursive structs/unions point at the same
// CType instance everywhere they appear.  Lua CType userdata are therefore
// handles to these live nodes, not deep copies — which is why CType.__eq is
// pointer identity and why ffi.metatype applies to every cdata of that type
// (including nested fields obtained via ffi.typeof).
//
// Lifetime: external holders (CData userdata, namespace defs, derived pointer
// types, callbacks) call retain/release.  Structural edges use the per-edge
// `owned` flag so that a shared pointee is not double-freed.
const CType = struct {
    const Attr = struct {
        is_const: bool,
        is_volatile: bool,
    };

    const Func = struct {
        return_type: *CType,
        params: []const Param,
        is_variadic: bool,
        cc: aro.TypeStore.Type.Func.CallingConvention = .default,

        pub const Param = struct {
            type: *CType,
            attr: Attr,
        };
    };

    const Pointer = struct {
        item: *CType,
        attr: Attr,
        // false = shared with another CType; do not deinit/destroy here.
        owned: bool = true,
    };

    const Array = struct {
        item: *CType,
        len: u64,
        // false = shared with another CType; do not deinit/destroy here.
        owned: bool = true,
    };

    const Vector = struct {
        item: *CType,
        len: u64,
        // false = shared with another CType; do not deinit/destroy here.
        owned: bool = true,
    };

    const Record = struct {
        fields: []const Field,
        is_union: bool,
        size: usize,
        alignment: std.mem.Alignment = .@"1",
        has_flexible_array: bool = false,

        const Field = struct {
            name: []const u8,
            type: *CType,
            attr: Attr,
            offset: usize,
            bit_width: ?u32 = null,
            offset_bits: u64 = 0,
            // false = shared with another CType; do not deinit/destroy here.
            owned: bool = true,
        };
    };

    const Enum = struct {
        tag: *CType,
        fields: []const Field,

        const Field = struct {
            name: []const u8,
            // Enumerator value (C default: consecutive from 0 unless explicit).
            value: i64,
        };
    };

    const Inner = union(enum) {
        void,
        bool,
        null,

        int: aro.TypeStore.Type.Int,
        float: aro.TypeStore.Type.Float,

        func: Func,
        pointer: Pointer,
        array: Array,
        vector: Vector,

        @"struct": Record,
        @"union": Record,
        @"enum": Enum,
    };

    gpa: std.mem.Allocator,
    inner: Inner,
    ffi_type: ?*c.ffi_type,
    metatable_ref: c_int = 0,
    // External refcount. Structural edges use per-edge `owned`; external holders
    // (CData, namespace, derived types, callbacks) use retain/release.
    ref_count: usize = 1,

    fn init(self: *@This(), gpa: std.mem.Allocator, qt: aro.QualType, comp: *const aro.Compilation, tree: ?*const aro.Tree) !void {
        var seen: std.AutoHashMapUnmanaged(u32, *@This()) = .empty;
        defer seen.deinit(gpa);
        try self.initInner(gpa, qt, comp, &seen, tree);
    }

    fn initInner(self: *@This(), gpa: std.mem.Allocator, qt: aro.QualType, comp: *const aro.Compilation, seen: *std.AutoHashMapUnmanaged(u32, *@This()), tree: ?*const aro.Tree) !void {
        if (qt.isInvalid()) return error.InvalidAroType;

        const base = qt.base(comp);
        const ty = base.type;

        const type_key: u32 = @bitCast(base.qt);
        switch (ty) {
            .@"struct", .@"union" => try seen.put(gpa, type_key, self),
            else => {},
        }

        self.gpa = gpa;
        self.ffi_type = null;
        self.metatable_ref = 0;
        self.ref_count = 1;
        self.inner = switch (ty) {
            .void => .void,
            .bool => .bool,
            .nullptr_t => .null,
            .int => |i| .{ .int = i },
            .float => |f| .{ .float = f },
            .pointer => |p| blk: {
                const child_base = p.child.base(comp);
                const child_key: u32 = @bitCast(child_base.qt);
                var owned: bool = true;
                const item: *@This() = if (seen.get(child_key)) |existing| blk_existing: {
                    owned = false;
                    break :blk_existing existing;
                } else item_blk: {
                    const new_item = try self.gpa.create(@This());
                    switch (child_base.type) {
                        .@"struct", .@"union" => try seen.put(gpa, child_key, new_item),
                        else => {},
                    }
                    try new_item.initInner(self.gpa, p.child, comp, seen, tree);
                    break :item_blk new_item;
                };
                // C pointer CV quals bind to the pointee (`const T *`), not the
                // pointer itself (`T * const`). Read them from the child QualType.
                break :blk .{
                    .pointer = .{
                        .item = item,
                        .attr = .{
                            .is_const = p.child.@"const",
                            .is_volatile = p.child.@"volatile",
                        },
                        .owned = owned,
                    },
                };
            },
            .array => |a| blk: {
                const len: u64 = switch (a.len) {
                    .fixed, .static => |n| n,
                    .incomplete, .variable, .unspecified_variable => 0,
                };
                const inner: Inner = .{
                    .array = .{
                        .item = try self.gpa.create(@This()),
                        .len = len,
                    },
                };
                try inner.array.item.initInner(self.gpa, a.elem, comp, seen, tree);
                break :blk inner;
            },
            .vector => |v| blk: {
                const inner: Inner = .{
                    .vector = .{
                        .item = try self.gpa.create(@This()),
                        .len = v.len,
                    },
                };
                try inner.vector.item.initInner(self.gpa, v.elem, comp, seen, tree);
                break :blk inner;
            },
            .func => |f| blk: {
                const params = try self.gpa.alloc(@This().Func.Param, f.params.len);
                for (0..f.params.len) |i| {
                    const param_qt = f.params[i].qt;
                    const param_base = param_qt.base(comp);
                    const param_quals = param_base.qt;

                    params[i] = .{
                        .type = try self.gpa.create(@This()),
                        .attr = .{
                            .is_const = param_quals.@"const",
                            .is_volatile = param_quals.@"volatile",
                        },
                    };
                    try params[i].type.initInner(self.gpa, param_qt, comp, seen, tree);
                }
                const inner: Inner = .{
                    .func = .{
                        .return_type = try self.gpa.create(@This()),
                        .params = params,
                        .is_variadic = f.kind == .variadic,
                        .cc = f.cc,
                    },
                };
                try inner.func.return_type.initInner(self.gpa, f.return_type, comp, seen, tree);
                break :blk inner;
            },
            .@"struct", .@"union" => |rec| rec_blk: {
                const fields = try self.gpa.alloc(@This().Record.Field, rec.fields.len);
                for (0..rec.fields.len) |i| {
                    const aro_field = rec.fields[i];
                    const field_base = aro_field.qt.base(comp);
                    const field_quals = field_base.qt;
                    fields[i] = .{
                        .name = try self.gpa.dupe(u8, aro_field.name.lookup(comp)),
                        .type = try self.gpa.create(@This()),
                        .attr = .{
                            .is_const = field_quals.@"const",
                            .is_volatile = field_quals.@"volatile",
                        },
                        .offset = 0,
                        .bit_width = aro_field.bit_width.unpack(),
                        .offset_bits = 0,
                    };
                    try fields[i].type.initInner(self.gpa, aro_field.qt, comp, seen, tree);
                }

                var total_size: usize = 0;
                var record_align: std.mem.Alignment = .@"1";
                var has_flexible = false;

                if (rec.layout) |layout| {
                    total_size = @intCast(layout.size_bits / 8);
                    const align_bytes = @max(@as(u32, 1), layout.pointer_alignment_bits / 8);
                    record_align = .fromByteUnits(align_bytes);
                    for (fields, 0..) |*field, i| {
                        const aro_field = rec.fields[i];
                        const off_bits = aro_field.layout.offset_bits;
                        const is_invalid = off_bits == std.math.maxInt(u64);
                        field.offset_bits = if (is_invalid) 0 else off_bits;
                        field.offset = if (is_invalid) 0 else @intCast(off_bits / 8);
                    }
                } else {
                    var offset: usize = 0;
                    var max_field_size: usize = 0;
                    for (fields) |*field| {
                        const field_size = field.type.sizeOf();
                        if (ty == .@"struct") {
                            const field_align = field.type.alignOf();
                            offset = alignForward(offset, field_align);
                            field.offset = offset;
                            field.offset_bits = offset * 8;
                            offset += field_size;
                        } else {
                            field.offset = 0;
                            field.offset_bits = 0;
                            max_field_size = @max(max_field_size, field_size);
                        }
                    }
                    for (fields) |field| record_align = std.mem.Alignment.max(record_align, field.type.alignOf());
                    total_size = if (ty == .@"struct") alignForward(offset, record_align) else alignForward(max_field_size, record_align);
                }

                if (ty == .@"struct" and fields.len > 0) {
                    const last = fields[fields.len - 1];
                    if (last.type.inner == .array and last.type.inner.array.len == 0) has_flexible = true;
                }

                break :rec_blk if (ty == .@"struct") .{ .@"struct" = .{
                    .fields = fields,
                    .is_union = false,
                    .size = total_size,
                    .alignment = record_align,
                    .has_flexible_array = has_flexible,
                } } else .{ .@"union" = .{
                    .fields = fields,
                    .is_union = true,
                    .size = total_size,
                    .alignment = record_align,
                    .has_flexible_array = false,
                } };
            },
            .@"enum" => |e| blk: {
                // Prefer signed int tag: unsigned compiler tags break negative
                // round-trips (enumfromint(-1) -> 0xFFFFFFFF). C enum consts are int.
                const tag_qt = aro.QualType.int;
                _ = e.tag;
                const tag_ct = try self.gpa.create(@This());
                try tag_ct.initInner(self.gpa, tag_qt, comp, seen, tree);
                const fields = try self.gpa.alloc(@This().Enum.Field, e.fields.len);
                // Values come from tree.value_map on enum_field nodes. Skip
                // incomplete/forward enums — Node.get on them can panic.
                var next_value: i64 = 0;
                const field_nodes: []const aro.Tree.Node.Index = blk_nodes: {
                    if (e.fields.len == 0 or e.incomplete) break :blk_nodes &.{};
                    const t = tree orelse break :blk_nodes &.{};
                    const idx = @backingInt(e.decl_node);
                    if (idx >= t.nodes.len) break :blk_nodes &.{};
                    switch (e.decl_node.get(t)) {
                        .enum_decl => |decl| break :blk_nodes decl.fields,
                        else => break :blk_nodes &.{},
                    }
                };
                for (0..e.fields.len) |i| {
                    const val: i64 = blk_val: {
                        if (i < field_nodes.len) {
                            if (tree) |t| {
                                if (t.value_map.get(field_nodes[i])) |v| {
                                    if (v.toInt(i64, comp)) |n| break :blk_val n;
                                }
                            }
                        }
                        break :blk_val next_value;
                    };
                    fields[i] = .{
                        .name = try self.gpa.dupe(u8, e.fields[i].name.lookup(comp)),
                        .value = val,
                    };
                    next_value = val + 1;
                }
                break :blk .{ .@"enum" = .{ .tag = tag_ct, .fields = fields } };
            },
            .typedef, .typeof, .bit_int, .storage_float, .complex, .atomic, .block => return error.CTypeInitTypeUnsupportedAroType,
        };
    }

    // Free local resources and release owned children. Does not destroy `self`.
    // Prefer `release` so the node is destroyed when the last external ref drops.
    fn deinit(self: *@This()) void {
        if (self.ffi_type) |ft| {
            if (ft.type == c.FFI_TYPE_STRUCT) {
                if (ft.elements) |elems| {
                    var i: usize = 0;
                    while (elems[i] != null) : (i += 1) {}
                    self.gpa.free(elems[0 .. i + 1]);
                }
                self.gpa.destroy(ft);
            }
            self.ffi_type = null;
        }

        switch (self.inner) {
            .pointer => |p| if (p.owned) p.item.release(),
            .array => |a| if (a.owned) a.item.release(),
            .vector => |v| if (v.owned) v.item.release(),
            .func => |f| {
                for (0..f.params.len) |i| f.params[i].type.release();
                self.gpa.free(f.params);
                f.return_type.release();
            },
            .@"struct", .@"union" => |rec| {
                for (0..rec.fields.len) |i| {
                    self.gpa.free(rec.fields[i].name);
                    if (rec.fields[i].owned) rec.fields[i].type.release();
                }
                self.gpa.free(rec.fields);
            },
            .@"enum" => |e| {
                for (0..e.fields.len) |i| self.gpa.free(e.fields[i].name);
                self.gpa.free(e.fields);
                e.tag.release();
            },
            else => {},
        }
    }

    // Bump external refcount; returns self for fluent use.
    fn retain(self: *@This()) *@This() {
        self.ref_count += 1;
        return self;
    }

    // Drop external ref; when zero, deinit children and destroy the node.
    fn release(self: *@This()) void {
        std.debug.assert(self.ref_count > 0);
        self.ref_count -= 1;
        if (self.ref_count > 0) return;
        const gpa = self.gpa;
        self.deinit();
        gpa.destroy(self);
    }

    // Force-free node + owned subgraph, ignoring residual refcounts from Lua userdata
    fn forceFree(self: *@This()) void {
        // DFS force-free owned children regardless of external refs, then self.
        if (self.ffi_type) |ft| {
            if (ft.type == c.FFI_TYPE_STRUCT) {
                if (ft.elements) |elems| {
                    var i: usize = 0;
                    while (elems[i] != null) : (i += 1) {}
                    self.gpa.free(elems[0 .. i + 1]);
                }
                self.gpa.destroy(ft);
            }
            self.ffi_type = null;
        }

        switch (self.inner) {
            .pointer => |p| if (p.owned) p.item.forceFree(),
            .array => |a| if (a.owned) a.item.forceFree(),
            .vector => |v| if (v.owned) v.item.forceFree(),
            .func => |f| {
                for (0..f.params.len) |i| f.params[i].type.forceFree();
                self.gpa.free(f.params);
                f.return_type.forceFree();
            },
            .@"struct", .@"union" => |rec| {
                for (0..rec.fields.len) |i| {
                    self.gpa.free(rec.fields[i].name);
                    if (rec.fields[i].owned) rec.fields[i].type.forceFree();
                }
                self.gpa.free(rec.fields);
            },
            .@"enum" => |e| {
                for (0..e.fields.len) |i| self.gpa.free(e.fields[i].name);
                self.gpa.free(e.fields);
                e.tag.forceFree();
            },
            else => {},
        }

        self.gpa.destroy(self);
    }

    fn getFfiType(self: *@This()) !*c.ffi_type {
        if (self.ffi_type) |ft| return ft;

        const ft: *c.ffi_type = switch (self.inner) {
            .void => &c.ffi_type_void,
            .bool => &c.ffi_type_uint8,
            .null => &c.ffi_type_pointer,
            .int => |i| switch (i) {
                .char, .schar => &c.ffi_type_sint8,
                .uchar => &c.ffi_type_uint8,
                .short => &c.ffi_type_sint16,
                .ushort => &c.ffi_type_uint16,
                .int => &c.ffi_type_sint32,
                .uint => &c.ffi_type_uint32,
                .long => if (@sizeOf(c_long) == 8) &c.ffi_type_sint64 else &c.ffi_type_sint32,
                .ulong => if (@sizeOf(c_ulong) == 8) &c.ffi_type_uint64 else &c.ffi_type_uint32,
                .long_long => &c.ffi_type_sint64,
                .ulong_long => &c.ffi_type_uint64,
                else => return error.CTypeGetFfiTypeUnsupportedFfiType,
            },
            .float => |f| switch (f) {
                .float => &c.ffi_type_float,
                .double => &c.ffi_type_double,
                .long_double => &c.ffi_type_longdouble,
                else => return error.CTypeGetFfiTypeUnsupportedFfiType,
            },
            .pointer, .func => &c.ffi_type_pointer,
            .@"enum" => |e| try e.tag.getFfiType(),
            .@"struct", .@"union" => |rec| blk: {
                const has_bitfields = for (rec.fields) |f| {
                    if (f.bit_width != null) break true;
                } else false;

                if (rec.is_union) {
                    var best: ?*CType = null;
                    var best_size: usize = 0;
                    var best_align: std.mem.Alignment = .@"1";
                    for (rec.fields) |field| {
                        if (field.bit_width != null) continue;
                        const sz = field.type.sizeOf();
                        const al = field.type.alignOf();
                        if (best == null or sz > best_size or (sz == best_size and al.toByteUnits() > best_align.toByteUnits())) {
                            best = field.type;
                            best_size = sz;
                            best_align = al;
                        }
                    }
                    if (best == null and rec.size > 0) {
                        const elements = try self.gpa.alloc(?*c.ffi_type, rec.size + 1);
                        errdefer self.gpa.free(elements);
                        for (0..rec.size) |i| elements[i] = &c.ffi_type_uint8;
                        elements[rec.size] = null;
                        const ft_struct = try self.gpa.create(c.ffi_type);
                        errdefer self.gpa.destroy(ft_struct);
                        ft_struct.* = .{
                            .size = 0,
                            .alignment = 0,
                            .type = c.FFI_TYPE_STRUCT,
                            .elements = elements.ptr,
                        };
                        break :blk ft_struct;
                    }
                    const elements = try self.gpa.alloc(?*c.ffi_type, 2);
                    errdefer self.gpa.free(elements);
                    elements[0] = if (best) |b| try b.getFfiType() else &c.ffi_type_void;
                    elements[1] = null;
                    const ft_struct = try self.gpa.create(c.ffi_type);
                    errdefer self.gpa.destroy(ft_struct);
                    ft_struct.* = .{
                        .size = 0,
                        .alignment = 0,
                        .type = c.FFI_TYPE_STRUCT,
                        .elements = elements.ptr,
                    };
                    break :blk ft_struct;
                }

                // Struct path
                var n_fields: usize = rec.fields.len;
                if (rec.has_flexible_array and n_fields > 0) n_fields -= 1;

                if (has_bitfields) {
                    var element_list: std.ArrayList(?*c.ffi_type) = .empty;
                    defer element_list.deinit(self.gpa);

                    var i: usize = 0;
                    while (i < n_fields) {
                        const field = rec.fields[i];
                        if (field.bit_width != null) {
                            const unit_bits = field.type.sizeOf() * 8;
                            const unit_start = field.offset_bits - (field.offset_bits % unit_bits);
                            const unit_end = unit_start + unit_bits;
                            try element_list.append(self.gpa, try field.type.getFfiType());
                            i += 1;
                            while (i < n_fields) : (i += 1) {
                                const next = rec.fields[i];
                                if (next.bit_width == null) break;
                                if (next.offset_bits >= unit_end) break;
                            }
                        } else {
                            try element_list.append(self.gpa, try field.type.getFfiType());
                            i += 1;
                        }
                    }
                    try element_list.append(self.gpa, null);

                    const elements = try element_list.toOwnedSlice(self.gpa);
                    errdefer self.gpa.free(elements);

                    const ft_struct = try self.gpa.create(c.ffi_type);
                    errdefer self.gpa.destroy(ft_struct);
                    ft_struct.* = .{
                        .size = 0,
                        .alignment = 0,
                        .type = c.FFI_TYPE_STRUCT,
                        .elements = elements.ptr,
                    };
                    break :blk ft_struct;
                } else {
                    const elements = try self.gpa.alloc(?*c.ffi_type, n_fields + 1);
                    errdefer self.gpa.free(elements);
                    for (0..n_fields) |fi| elements[fi] = try rec.fields[fi].type.getFfiType();
                    elements[n_fields] = null;

                    const ft_struct = try self.gpa.create(c.ffi_type);
                    errdefer self.gpa.destroy(ft_struct);
                    ft_struct.* = .{
                        .size = 0,
                        .alignment = 0,
                        .type = c.FFI_TYPE_STRUCT,
                        .elements = elements.ptr,
                    };
                    break :blk ft_struct;
                }
            },
            // Arrays/vectors-by-value: emulate as FFI_TYPE_STRUCT (libffi has no
            // native array type). Pointers-to-array already use the pointer path.
            .array => |a| blk: {
                const len: usize = @intCast(a.len);
                const elements = try self.gpa.alloc(?*c.ffi_type, len + 1);
                errdefer self.gpa.free(elements);
                const elem_ft = try a.item.getFfiType();
                for (0..len) |i| elements[i] = elem_ft;
                elements[len] = null;

                const ft_struct = try self.gpa.create(c.ffi_type);
                errdefer self.gpa.destroy(ft_struct);
                ft_struct.* = .{
                    .size = 0,
                    .alignment = 0,
                    .type = c.FFI_TYPE_STRUCT,
                    .elements = elements.ptr,
                };
                break :blk ft_struct;
            },
            .vector => |v| blk: {
                const len: usize = @intCast(v.len);
                const elements = try self.gpa.alloc(?*c.ffi_type, len + 1);
                errdefer self.gpa.free(elements);
                const elem_ft = try v.item.getFfiType();
                for (0..len) |i| elements[i] = elem_ft;
                elements[len] = null;

                const ft_struct = try self.gpa.create(c.ffi_type);
                errdefer self.gpa.destroy(ft_struct);
                ft_struct.* = .{
                    .size = 0,
                    .alignment = 0,
                    .type = c.FFI_TYPE_STRUCT,
                    .elements = elements.ptr,
                };
                break :blk ft_struct;
            },
        };

        self.ffi_type = ft;
        return ft;
    }

    // Push CType userdata holding a pointer to `self` (must outlive the userdata).
    // Pointer (not copy) keeps ffi.metatype and identity __eq working on shared nodes.
    fn push(self: *const @This(), vm: *zlua.Lua) void {
        const TOP_OF_STACK = -1;
        const FFITABLE_NPOS = -2;
        const CTYPE_NPOS = -2;
        // Every Lua CType userdata bumps an external ref.
        // residual refs are force-freed in Ffi/CNamespace.deinit after lua_close.
        const retained = @constCast(self).retain();
        const userdata = vm.newUserdata(*@This(), 0);
        userdata.* = retained;
        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CType");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(CTYPE_NPOS);
    }

    fn alignForward(offset: usize, alignment: std.mem.Alignment) usize {
        const a = alignment.toByteUnits();
        return std.mem.alignForward(usize, offset, a);
    }

    fn alignOf(self: *const @This()) std.mem.Alignment {
        return switch (self.inner) {
            .void => .@"1",
            .bool => .@"1",
            .null, .pointer, .func => .of(*anyopaque),
            .int => |i| switch (i) {
                .char, .schar, .uchar => .@"1",
                .short, .ushort => .@"2",
                .int, .uint => .@"4",
                .long => .of(c_long),
                .ulong => .of(c_ulong),
                .long_long, .ulong_long => .@"8",
                .int24, .uint24 => .@"1",
                .int128, .uint128 => .@"16",
            },
            .float => |f| switch (f) {
                .float => .@"4",
                .double => .@"8",
                .long_double => .of(c_longdouble),
                else => .@"1",
            },
            .array => |a| a.item.alignOf(),
            .vector => |v| v.item.alignOf(),
            .@"struct", .@"union" => |r| r.alignment,
            .@"enum" => |e| e.tag.alignOf(),
        };
    }

    fn sizeOf(self: *const @This()) usize {
        return switch (self.inner) {
            .void => 0,
            .bool => 1,
            .null => @sizeOf(*anyopaque),
            .int => |i| switch (i) {
                .char, .schar, .uchar => 1,
                .short, .ushort => 2,
                .int, .uint => 4,
                .long => @sizeOf(c_long),
                .ulong => @sizeOf(c_ulong),
                .long_long, .ulong_long => 8,
                .int24, .uint24 => 3,
                .int128, .uint128 => 16,
            },
            .float => |f| switch (f) {
                .float => 4,
                .double => 8,
                .long_double => @sizeOf(c_longdouble),
                else => 0,
            },
            .pointer, .func => @sizeOf(*anyopaque),
            .array => |a| a.item.sizeOf() * @as(usize, @intCast(a.len)),
            .vector => |v| v.item.sizeOf() * @as(usize, @intCast(v.len)),
            .@"struct", .@"union" => |r| r.size,
            .@"enum" => |e| e.tag.sizeOf(),
        };
    }

    fn is(vm: *zlua.Lua, index: i32) bool {
        return userdataMetatableIs(vm, index, "CType");
    }
};

// Lua userdata wrapping a typed C value (or pointer to one).
//
// `ctype` is a retained handle to the shared type node; `value` points at
// the actual bytes (stack storage, heap allocation, or an interior field).
// Metamethods (__index, __newindex, arithmetic, comparisons, __call, __len)
// are implemented on the Ffi singleton and dispatched via the CData metatable.
const CData = struct {
    ctype: *CType,
    value: *const anyopaque,
    name: ?[]const u8 = null,

    fn init(self: *@This(), ct: *CType, ptr: *const anyopaque) void {
        self.ctype = ct;
        self.value = ptr;
        // Leave name deterministic: callers often leave CData undefined before init.
        self.name = null;
    }

    fn push(self: @This(), vm: *zlua.Lua) void {
        const TOP_OF_STACK = -1;
        const FFITABLE_NPOS = -2;
        const CDATA_NPOS = -2;
        // Lua CData userdata bumps CType ref. residual refs
        // force-freed in Ffi.deinit. Callers must not pre-retain solely for this push.
        _ = self.ctype.retain();
        const userdata = vm.newUserdata(@This(), 0);
        userdata.* = self;
        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CData");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(CDATA_NPOS);
    }

    fn is(vm: *zlua.Lua, index: i32) bool {
        return userdataMetatableIs(vm, index, "CData");
    }

    fn unwrapIntegerCase(vm: *zlua.Lua, int: *const aro.TypeStore.Type.Int, storage: *Storage, ptr: [*]u8) void {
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
            else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported integer element type", .{}),
        }
    }

    fn unwrap(self: @This(), arena: std.mem.Allocator, vm: *zlua.Lua) void {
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
                else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported float element type", .{}),
            },
            .pointer, .null => storage.ptr = @as(*align(1) const ?*anyopaque, @ptrCast(ptr)).*,
            .@"struct", .@"union", .array, .vector => {
                var view: @This() = undefined;
                view.init(@constCast(self.ctype), ptr);
                view.push(vm);
                return;
            },
            .@"enum" => |e| {
                unwrapIntegerCase(vm, &e.tag.inner.int, &storage, ptr);
                ct = e.tag;
            },
            else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
        }
        luaFromC(arena, vm, ct, &storage);
    }

    fn setIntegerCase(vm: *zlua.Lua, value_index: i32, int: *const aro.TypeStore.Type.Int, ptr: [*]u8) void {
        const n: i64 = blk: {
            if (vm.toInteger(value_index)) |v| break :blk v else |_| {}
            if (CData.is(vm, value_index)) {
                const src = vm.toUserdata(CData, value_index) catch |err| log.fatal(err, "Expected CData for integer write", .{});
                const src_ptr: [*]const u8 = @ptrCast(src.value);
                const src_int: aro.TypeStore.Type.Int = switch (src.ctype.inner) {
                    .int => |i| i,
                    .@"enum" => |e| e.tag.inner.int,
                    .bool => break :blk if (src_ptr[0] != 0) @as(i64, 1) else 0,
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Only integer/enum/bool cdata can be assigned to an integer field", .{}),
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
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported source integer type for integer field write", .{}),
                };
            }
            log.lua.err(vm, error.ExpectedInteger, "Expected integer value", .{});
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
            else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported integer element type", .{}),
        }
    }

    fn set(self: @This(), vm: *zlua.Lua, value_index: i32) void {
        const ptr: [*]u8 = @ptrCast(@constCast(self.value));
        switch (self.ctype.inner) {
            .int => |*i| setIntegerCase(vm, value_index, i, ptr),
            .bool => @as(*u8, @ptrCast(ptr)).* = if (vm.toBoolean(value_index)) 1 else 0,
            .float => |f| {
                const n = vm.toNumber(value_index) catch |err| log.fatal(err, "Expected number value", .{});
                switch (f) {
                    .float => @as(*align(1) f32, @ptrCast(ptr)).* = @floatCast(n),
                    .double => @as(*align(1) f64, @ptrCast(ptr)).* = n,
                    .long_double => @as(*align(1) c_longdouble, @ptrCast(ptr)).* = @floatCast(n),
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported float element type", .{}),
                }
            },
            .pointer, .null => {
                switch (vm.typeOf(value_index)) {
                    .nil => @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = null,
                    .light_userdata => @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = @ptrCast(@constCast(vm.toPointer(value_index))),
                    .string => {
                        const s = vm.toString(value_index) catch |err| log.fatal(err, "Expected string value for pointer write", .{});
                        @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = @ptrCast(@constCast(s.ptr));
                    },
                    .userdata => if (@This().is(vm, value_index)) {
                        const src = vm.toUserdata(@This(), value_index) catch |err| log.fatal(err, "Expected CData for pointer write", .{});
                        // No array/aggregate-to-pointer decay; use addressof or pointer cdata.
                        const p: ?*anyopaque = switch (src.ctype.inner) {
                            .pointer, .null, .func => @as(*align(1) const ?*anyopaque, @ptrCast(src.value)).*,
                            else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "pointer store expects a pointer, null, or function cdata; use ffi.addressof for arrays/aggregates", .{ .type = @tagName(src.ctype.inner) }),
                        };
                        @as(*align(1) ?*anyopaque, @ptrCast(ptr)).* = p;
                    } else log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Only nil, lightuserdata or cdata supported as pointer value", .{}),
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Only nil, lightuserdata or cdata supported as pointer value", .{}),
                }
            },
            .@"struct", .@"union", .array, .vector => {
                if (!@This().is(vm, value_index)) {
                    log.lua.err(vm, error.FfiSetUnsupportedFfiType, "aggregate / vector write expects cdata (use ffi.splat to fill with a scalar)", .{});
                }
                const src = vm.toUserdata(@This(), value_index) catch |err| log.fatal(err, "Expected CData for aggregate/vector write", .{});
                const sz = self.ctype.sizeOf();
                if (src.ctype.sizeOf() != sz) log.lua.err(vm, error.FfiSetUnexpectedSize, "aggregate / vector unexpected size", .{ .expected = sz, .got = src.ctype.sizeOf() });
                const src_bytes: [*]const u8 = @ptrCast(src.value);
                @memcpy(ptr[0..sz], src_bytes[0..sz]);
            },
            .@"enum" => |e| setIntegerCase(vm, value_index, &e.tag.inner.int, ptr),
            else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
        }
    }
};

// Bounded Levenshtein distance for "did you mean" suggestions.
fn editDistance(a: []const u8, b: []const u8, max_dist: usize) usize {
    if (a.len == 0) return b.len;
    if (b.len == 0) return a.len;
    // Fast reject when length difference alone exceeds budget.
    if (@max(a.len, b.len) - @min(a.len, b.len) > max_dist) return max_dist + 1;

    // Rolling two-row DP; sizes are small (symbol names).
    var prev: [64]usize = undefined;
    var curr: [64]usize = undefined;
    if (b.len >= prev.len) {
        // Fallback for unusually long names: treat as far away.
        return max_dist + 1;
    }
    for (0..b.len + 1) |j| prev[j] = j;
    for (0..a.len) |i| {
        curr[0] = i + 1;
        var row_min: usize = curr[0];
        for (0..b.len) |j| {
            const cost: usize = if (a[i] == b[j]) 0 else 1;
            const del = prev[j + 1] + 1;
            const ins = curr[j] + 1;
            const sub = prev[j] + cost;
            curr[j + 1] = @min(del, @min(ins, sub));
            row_min = @min(row_min, curr[j + 1]);
        }
        if (row_min > max_dist) return max_dist + 1;
        @memcpy(prev[0 .. b.len + 1], curr[0 .. b.len + 1]);
    }
    return prev[b.len];
}

// Collect up to max_suggestions names from defs closest to needle (gpa-owned slice).
fn suggestSimilarNames(gpa: std.mem.Allocator, defs: *const std.StringHashMap(*CType), needle: []const u8, max_suggestions: usize) []const []const u8 {
    if (needle.len == 0 or max_suggestions == 0) return &.{};

    // Distance budget scaled with name length, kept tight.
    const max_dist: usize = @max(1, @min(3, needle.len / 3 + 1));

    const Candidate = struct {
        name: []const u8,
        dist: usize,
    };
    var best: [8]Candidate = undefined;
    var best_len: usize = 0;

    var it = defs.iterator();
    while (it.next()) |entry| {
        const name = entry.key_ptr.*;
        if (std.mem.eql(u8, name, needle)) continue;
        const dist = editDistance(needle, name, max_dist);
        if (dist > max_dist) continue;

        // Insert sorted by distance, then name.
        var pos: usize = 0;
        while (pos < best_len and (best[pos].dist < dist or (best[pos].dist == dist and std.mem.order(u8, best[pos].name, name) == .lt))) : (pos += 1) {}
        if (best_len < best.len) {
            var k = best_len;
            while (k > pos) : (k -= 1) best[k] = best[k - 1];
            best[pos] = .{ .name = name, .dist = dist };
            best_len += 1;
        } else if (pos < best_len) {
            var k = best_len - 1;
            while (k > pos) : (k -= 1) best[k] = best[k - 1];
            best[pos] = .{ .name = name, .dist = dist };
        }
    }

    const n = @min(best_len, max_suggestions);
    if (n == 0) return &.{};
    const out = gpa.alloc([]const u8, n) catch return &.{};
    for (0..n) |i| out[i] = best[i].name;
    return out;
}

// Extract a C identifier from a type string for suggestions ("foo_t *" -> "foo_t").
fn extractTypeNeedle(type_str: []const u8) []const u8 {
    var s = std.mem.trim(u8, type_str, " \t\n\r");
    // Strip common C type prefixes (repeat for e.g. "const struct foo").
    const prefixes = [_][]const u8{ "struct ", "union ", "enum ", "const ", "volatile ", "restrict " };
    var changed = true;
    while (changed) {
        changed = false;
        for (prefixes) |prefix| {
            if (std.mem.startsWith(u8, s, prefix)) {
                s = std.mem.trimStart(u8, s[prefix.len..], " \t");
                changed = true;
            }
        }
    }
    // Take the leading identifier characters.
    var end: usize = 0;
    while (end < s.len) : (end += 1) {
        if (!(std.ascii.isAlphanumeric(s[end]) or s[end] == '_')) break;
    }
    if (end == 0) return type_str;
    return s[0..end];
}

// One loaded shared library (or the process default) plus the set of type
// and symbol definitions obtained from ffi.cdef / ffi.load for that library.
// Lookups via the CNamespace __index metamethod resolve symbol names to
// function/data cdata using `defs` and `dynlib`.
const CNamespace = struct {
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
};

// Process-wide FFI state (singleton).
//
// `index` maps namespace names (e.g. "C") to CNamespace instances.
// `pending_call_arenas` tracks per-call temporary arenas so that a Lua error
// raised mid-call can still free marshalling storage via freeAllPendingCallArenas.
// `callbacks` owns libffi closures; `orphan_ctypes` holds type nodes that are
// not reachable from any namespace (e.g. pointer types created by addressof).
const Ffi = struct {
    arena_instance: *std.heap.ArenaAllocator,
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    environ: *const std.process.Environ,
    index: std.StringHashMap(CNamespace),
    end_implicit_defs: usize,
    pending_call_arenas: std.ArrayList(*std.heap.ArenaAllocator) = .empty,
    callbacks: std.ArrayList(*Callback),
    // gpa-allocated CType nodes not in a namespace (e.g. addressof). Freed after lua_close.
    orphan_ctypes: std.ArrayList(*CType),

    fn pushPendingCallArena(self: *@This(), arena: *std.heap.ArenaAllocator) void {
        self.pending_call_arenas.append(self.gpa, arena) catch |err| log.fatal(err, "pending_call_arenas append failed", .{});
    }

    fn popPendingCallArena(self: *@This()) void {
        if (self.pending_call_arenas.items.len > 0) _ = self.pending_call_arenas.pop();
    }

    fn freeAllPendingCallArenas(self: *@This()) void {
        while (self.pending_call_arenas.items.len > 0) {
            const arena = self.pending_call_arenas.pop().?;
            arena.deinit();
        }
    }

    pub fn init(self: *@This(), arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
        self.arena_instance = arena_instance;
        self.arena = self.arena_instance.allocator();
        self.gpa = gpa;
        self.io = io;
        self.environ = environ;
        self.index = .init(self.gpa);
        self.pending_call_arenas = .empty;
        self.callbacks = .empty;
        self.orphan_ctypes = .empty;

        self.end_implicit_defs = blk: {
            var diag: aro.Diagnostics = .{ .output = .ignore };
            var comp = aro.Compilation.init(.{
                .gpa = self.gpa,
                .arena = self.arena,
                .io = self.io,
                .diagnostics = &diag,
                .environ_map = null,
            }) catch |err| log.fatal(err, "Occured when initializing a compilation unit to compute end of implicit definitions", .{});
            defer comp.deinit();
            comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});
            const dummy_source = self.gpa.dupeSentinel(u8, "", 0) catch |err| log.fatal(err, "Occured when duping an empty string to compute end of implicit definitions", .{});
            const src = comp.addSourceFromOwnedBuffer("<dummy>", dummy_source, .user) catch |err| log.fatal(err, "Occured when adding C source to compute end of implicit definitions", .{});
            var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor to compute end of implicit definitions", .{});
            defer pp.deinit();
            const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source to compute end of implicit definitions", .{});
            pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token to compute end of implicit definitions", .{});
            var c_tree = pp.parse() catch |err| log.fatal(err, "Occured when parsing C into an AST to compute end of implicit definitions", .{});
            defer c_tree.deinit();
            break :blk c_tree.root_decls.items.len;
        };
    }

    pub fn deinit(self: *@This()) void {
        // Free libffi closures. Do not release func_ct here; residual refs are
        // force-freed via orphan_ctypes / namespaces after the VM is gone.
        for (self.callbacks.items) |cb| {
            c.ffi_closure_free(cb.closure);
            // lua_ref is process-lifetime; skip unref if VM is already gone.
            // arg_ffi_types / Callback live on the Ffi arena.
        }
        self.callbacks.deinit(self.gpa);

        for (self.orphan_ctypes.items) |ct| {
            // Force-free residual Lua retains. Orphan pointer nodes must not
            // free their pointee (shared with namespace defs).
            switch (ct.inner) {
                .pointer => |*p| p.owned = false,
                .array => |*a| a.owned = false,
                .vector => |*v| v.owned = false,
                else => {},
            }
            ct.forceFree();
        }
        self.orphan_ctypes.deinit(self.gpa);

        var it = self.index.iterator();
        while (it.next()) |entry| {
            self.gpa.free(entry.key_ptr.*);
            entry.value_ptr.deinit();
        }
        self.index.deinit();
        self.pending_call_arenas.deinit(self.gpa);
    }

    pub fn setBuildGlobals(self: @This(), vm: *zlua.Lua) void {
        _ = self;
        const TABLE = -2;

        const setFn = struct {
            fn call(l: *zlua.Lua, name: [:0]const u8, f: zlua.CFn) void {
                l.pushFunction(f);
                l.setField(TABLE, name);
            }
        }.call;

        // ffi root table
        vm.newTable();

        // CData metatable
        vm.newTable();
        setFn(vm, "__tostring", zlua.wrap(ffi.CData.__tostring));
        setFn(vm, "__index", zlua.wrap(ffi.CData.__index));
        setFn(vm, "__newindex", zlua.wrap(ffi.CData.__newindex));
        setFn(vm, "__call", zlua.wrap(ffi.CData.__call));
        setFn(vm, "__len", zlua.wrap(ffi.CData.__len));
        setFn(vm, "__unm", zlua.wrap(ffi.CData.__unm));
        setFn(vm, "__bnot", zlua.wrap(ffi.CData.__bnot));
        setFn(vm, "__add", zlua.wrap(ffi.CData.__add));
        setFn(vm, "__sub", zlua.wrap(ffi.CData.__sub));
        setFn(vm, "__mul", zlua.wrap(ffi.CData.__mul));
        setFn(vm, "__div", zlua.wrap(ffi.CData.__div));
        setFn(vm, "__mod", zlua.wrap(ffi.CData.__mod));
        setFn(vm, "__pow", zlua.wrap(ffi.CData.__pow));
        setFn(vm, "__concat", zlua.wrap(ffi.CData.__concat));
        setFn(vm, "__eq", zlua.wrap(ffi.CData.__eq));
        setFn(vm, "__lt", zlua.wrap(ffi.CData.__lt));
        setFn(vm, "__le", zlua.wrap(ffi.CData.__le));
        setFn(vm, "__band", zlua.wrap(ffi.CData.__band));
        setFn(vm, "__bor", zlua.wrap(ffi.CData.__bor));
        setFn(vm, "__bxor", zlua.wrap(ffi.CData.__bxor));
        setFn(vm, "__shl", zlua.wrap(ffi.CData.__shl));
        setFn(vm, "__shr", zlua.wrap(ffi.CData.__shr));
        vm.setField(TABLE, "CData");

        // CType metatable
        vm.newTable();
        setFn(vm, "__eq", zlua.wrap(ffi.CType.__eq));
        vm.setField(TABLE, "CType");

        // Index metatable
        vm.newTable();
        setFn(vm, "__index", zlua.wrap(ffi.Index.__index));
        vm.setField(TABLE, "Index");

        // CNamespace metatable
        vm.newTable();
        setFn(vm, "__index", zlua.wrap(ffi.CNamespace.__index));
        vm.setField(TABLE, "CNamespace");

        // API functions
        setFn(vm, "abi", zlua.wrap(ffi.abi));
        setFn(vm, "addressof", zlua.wrap(ffi.addressof));
        setFn(vm, "call", zlua.wrap(ffi.call));
        setFn(vm, "intcast", zlua.wrap(ffi.intcast));
        setFn(vm, "enumfromint", zlua.wrap(ffi.enumfromint));
        setFn(vm, "intfromenum", zlua.wrap(ffi.intfromenum));
        setFn(vm, "floatcast", zlua.wrap(ffi.floatcast));
        setFn(vm, "intfromfloat", zlua.wrap(ffi.intfromfloat));
        setFn(vm, "floatfromint", zlua.wrap(ffi.floatfromint));
        setFn(vm, "bitcast", zlua.wrap(ffi.bitcast));
        setFn(vm, "ptrcast", zlua.wrap(ffi.ptrcast));
        setFn(vm, "ptrfromint", zlua.wrap(ffi.ptrfromint));
        setFn(vm, "intfromptr", zlua.wrap(ffi.intfromptr));
        setFn(vm, "callback", zlua.wrap(ffi.callback));
        setFn(vm, "cdata", zlua.wrap(ffi.cdata));
        setFn(vm, "cdef", zlua.wrap(ffi.cdef));
        setFn(vm, "ctype", zlua.wrap(ffi.ctype));
        setFn(vm, "deref", zlua.wrap(ffi.deref));
        setFn(vm, "get", zlua.wrap(ffi.get));
        setFn(vm, "isctype", zlua.wrap(ffi.isctype));
        setFn(vm, "iscdata", zlua.wrap(ffi.iscdata));
        setFn(vm, "load", zlua.wrap(ffi.load));
        setFn(vm, "namespace", zlua.wrap(ffi.namespace));
        setFn(vm, "set", zlua.wrap(ffi.set));
        setFn(vm, "splat", zlua.wrap(ffi.splat));
        setFn(vm, "sizeof", zlua.wrap(ffi.sizeof));
        setFn(vm, "alignof", zlua.wrap(ffi.alignof));
        setFn(vm, "offsetof", zlua.wrap(ffi.offsetof));
        setFn(vm, "string", zlua.wrap(ffi.string));
        setFn(vm, "typeof", zlua.wrap(ffi.typeof));
        setFn(vm, "typeinfo", zlua.wrap(ffi.typeinfo));
        setFn(vm, "unwrap", zlua.wrap(ffi.unwrap));
        setFn(vm, "metatype", zlua.wrap(ffi.metatype));

        // Platform constants
        _ = vm.pushString(@tagName(builtin.cpu.arch));
        vm.setField(TABLE, "arch");
        _ = vm.pushString(@tagName(builtin.os.tag));
        vm.setField(TABLE, "os");

        // ffi.C = {} with Index metatable
        vm.newTable();
        _ = vm.getField(TABLE, "Index");
        vm.setMetatable(TABLE);
        vm.setField(TABLE, "C");
        vm.setGlobal("ffi");
    }

    pub fn setRunGlobals(self: @This(), vm: *zlua.Lua, run_wrong_context_fn: zlua.CFn) void {
        _ = self;
        const FFITABLE_NPOS = -2;
        _ = vm.getGlobal("ffi");
        vm.pushFunction(run_wrong_context_fn);
        vm.setField(FFITABLE_NPOS, "load");
        vm.pop(1);
    }

    pub fn ctype(self: @This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const TYPE_STR = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiCtypeNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        if (vm.typeOf(TYPE_STR) != .string) log.lua.err(vm, error.FfiCtypeExpectedString, "ctype argument should be a string", .{ .lua_type = vm.typeOf(TYPE_STR) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});
        const type_str = vm.toString(TYPE_STR) catch |err| log.fatal(err, "Occured when reading ctype type string from main Lua VM stack", .{});

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        if (self.index.getPtr(ns).?.defs.get(type_str)) |existing| {
            existing.push(vm);
            return 1;
        }

        // Resolve T into a typedef for the C frontend.
        // - void: plain typedef.
        // - Array types ("int[10]", "char[1]") or function declarators ("int (*)(int)"):
        //   compound literal (T){0}. Plain `typedef T name` is invalid for these
        //   declarator forms, and *(((T*)0)) is invalid for arrays (must be T(*)[N]).
        // - Everything else (structs including empty / nested-empty, data pointers,
        //   scalars): plain `typedef T name`, which avoids (T){0} — empty aggregates
        //   reject that initializer ("requires explicit braces").
        const source = if (std.mem.eql(u8, type_str, "void"))
            std.fmt.allocPrint(self.gpa, "{s}\ntypedef void __" ++ build.name ++ "_ffi_ctype;\n", .{self.index.getPtr(ns).?.cdef_sources.items}) catch |err| log.fatal(err, "Occured when formatting ctype source", .{})
        else if (std.mem.indexOfScalar(u8, type_str, '[') != null or std.mem.indexOfScalar(u8, type_str, '(') != null)
            std.fmt.allocPrint(self.gpa, "{s}\ntypedef __typeof__( ({s}){{0}} ) __" ++ build.name ++ "_ffi_ctype;\n", .{ self.index.getPtr(ns).?.cdef_sources.items, type_str }) catch |err| log.fatal(err, "Occured when formatting ctype source", .{})
        else
            std.fmt.allocPrint(self.gpa, "{s}\ntypedef {s} __" ++ build.name ++ "_ffi_ctype;\n", .{ self.index.getPtr(ns).?.cdef_sources.items, type_str }) catch |err| log.fatal(err, "Occured when formatting ctype source", .{});
        defer self.gpa.free(source);

        const owned = self.gpa.dupeSentinel(u8, source, 0) catch |err| log.fatal(err, "Occured when duping the ctype source", .{});
        var diag: aro.Diagnostics = .{
            .output = .{
                .to_list = .{
                    .messages = .empty,
                    .arena = self.arena_instance.*,
                },
            },
        };

        var environ_map = self.environ.createMap(self.gpa) catch |err| log.fatal(err, "Occured when creating Environ Map", .{});
        defer environ_map.deinit();

        var comp = aro.Compilation.init(.{
            .gpa = self.gpa,
            .arena = self.arena,
            .io = self.io,
            .diagnostics = &diag,
            .environ_map = &environ_map,
        }) catch |err| log.fatal(err, "Occured when initializing a compilation unit for ctype", .{});
        defer comp.deinit();
        comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});

        const src = comp.addSourceFromOwnedBuffer("<ffi.ctype>", owned, .user) catch |err| log.fatal(err, "Occured when adding C source for ctype", .{});

        var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor for ctype", .{});
        defer pp.deinit();

        const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source for ctype", .{});
        pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token for ctype", .{});

        var c_tree = pp.parse() catch |err| {
            pp.deinit();
            comp.deinit();
            environ_map.deinit();
            self.gpa.free(source);
            log.lua.err(vm, err, "Occured when parsing C into an AST for ctype", .{});
        };
        defer c_tree.deinit();

        if (comp.diagnostics.errors != 0) {
            const messages = comp.diagnostics.output.to_list.messages.items;
            for (messages) |*msg| {
                if (msg.location) |*loc| {
                    loc.path = self.arena.dupe(u8, loc.path) catch |err| log.fatal(err, "Occured when duplicating diagnostic path", .{});
                    loc.line = self.arena.dupe(u8, loc.line) catch |err| log.fatal(err, "Occured when duplicating diagnostic line", .{});
                }
            }
            // Prefer actionable Lua error over opaque compiler dump; aro diagnostics secondary.
            const ns_ptr = self.index.getPtr(ns).?;
            const needle = extractTypeNeedle(type_str);
            const suggestions = suggestSimilarNames(self.gpa, &ns_ptr.defs, needle, 5);
            // suggestions may be gpa-owned; leaks on raise are fine (error path).
            c_tree.deinit();
            pp.deinit();
            comp.deinit();
            environ_map.deinit();
            self.gpa.free(source);
            log.lua.err(vm, error.FfiCtypeCompilationFailed, "unknown type in namespace; did you mean one of the suggestions?", .{
                .namespace = ns,
                .type = type_str,
                .did_you_mean = suggestions,
                .aro_diagnostics = messages,
            });
        }

        for (self.end_implicit_defs..c_tree.root_decls.items.len) |i| {
            switch (c_tree.root_decls.items[i].get(&c_tree)) {
                .typedef => |td| {
                    const name = c_tree.tokSlice(td.name_tok);
                    if (std.mem.eql(u8, name, "__" ++ build.name ++ "_ffi_ctype")) {
                        var ct = self.arena.create(CType) catch |err| log.fatal(err, "Occured when allocating to translate ctype qualtype", .{ .type = type_str });
                        ct.init(self.arena, td.qt, &comp, &c_tree) catch |err| log.fatal(err, "Occured when translating ctype qualtype", .{ .type = type_str });
                        ct.push(vm); // retains for Lua userdata
                        ct.release(); // drop construction ownership; residual refs force-freed at Ffi.deinit (arena-backed)
                        return 1;
                    }
                },
                else => continue,
            }
        }
        c_tree.deinit();
        pp.deinit();
        comp.deinit();
        environ_map.deinit();
        self.gpa.free(source);
        {
            const ns_ptr = self.index.getPtr(ns).?;
            const needle = extractTypeNeedle(type_str);
            const suggestions = suggestSimilarNames(self.gpa, &ns_ptr.defs, needle, 5);
            log.lua.err(vm, error.FfiCtypeTypeNotFound, "unknown type in namespace; did you mean one of the suggestions?", .{
                .namespace = ns,
                .type = type_str,
                .did_you_mean = suggestions,
            });
        }
    }

    // Initialize cd from Lua stack values first_arg..last_arg (LuaJIT-style).
    fn initCDataFromArgs(self: @This(), vm: *zlua.Lua, cd: *const CData, first_arg: i32, last_arg: i32) void {
        if (last_arg < first_arg) return;
        const nargs = last_arg - first_arg + 1;

        switch (cd.ctype.inner) {
            .int, .float, .bool, .@"enum", .pointer, .null => {
                if (nargs > 1) log.lua.err(vm, error.FfiCdataExcessInitializers, "scalar cdata accepts at most one initializer", .{ .type = @tagName(cd.ctype.inner) });
                cd.set(vm, first_arg);
            },
            .array, .vector => {
                const len: u64 = switch (cd.ctype.inner) {
                    .array => |arr| arr.len,
                    .vector => |vec| vec.len,
                    else => unreachable,
                };
                const item_ct: *CType = switch (cd.ctype.inner) {
                    .array => |arr| arr.item,
                    .vector => |vec| vec.item,
                    else => unreachable,
                };

                // Copy-construct aggregate from compatible cdata.
                if (nargs == 1 and CData.is(vm, first_arg)) {
                    cd.set(vm, first_arg);
                    return;
                }

                // Byte array from Lua string: copy + trailing NUL (truncate if fixed).
                if (nargs == 1 and vm.typeOf(first_arg) == .string) {
                    const is_byte_elem = switch (item_ct.inner) {
                        .int => |i| i == .char or i == .schar or i == .uchar,
                        else => false,
                    };
                    if (is_byte_elem) {
                        const s = vm.toString(first_arg) catch |err| log.fatal(err, "Occured when reading string initializer for ffi.cdata", .{});
                        const base: [*]u8 = @ptrCast(@constCast(cd.value));
                        const capacity: usize = if (len == 0) s.len + 1 else @as(usize, @intCast(len));
                        const ncopy = @min(s.len, capacity);
                        if (ncopy > 0) @memcpy(base[0..ncopy], s[0..ncopy]);
                        if (ncopy < capacity) base[ncopy] = 0;
                        return;
                    }
                }

                if (nargs == 1 and vm.typeOf(first_arg) == .table) {
                    self.initArrayFromTable(vm, cd, first_arg, len);
                    return;
                }

                if (nargs == 1) {
                    // Single non-table init: set element 0, then repeat for the rest.
                    self.initElement(vm, cd, 0, first_arg);
                    if (len > 1) {
                        const elem0 = self.cdataItem(vm, cd, 0);
                        const sz = elem0.ctype.sizeOf();
                        if (sz > 0) {
                            const src_b: [*]const u8 = @ptrCast(elem0.value);
                            var i: u64 = 1;
                            while (i < len) : (i += 1) {
                                const dest = self.cdataItem(vm, cd, @intCast(i));
                                const dst_b: [*]u8 = @ptrCast(@constCast(dest.value));
                                @memcpy(dst_b[0..sz], src_b[0..sz]);
                            }
                        }
                    }
                    return;
                }

                // Flat list of initializers; excess is an error, remainder stays zero.
                if (len != 0 and @as(u64, @intCast(nargs)) > len) {
                    log.lua.err(vm, error.FfiCdataExcessInitializers, "excess initializers for array cdata", .{ .len = len, .got = nargs });
                }
                const nfill: i32 = if (len == 0) nargs else @intCast(@min(@as(u64, @intCast(nargs)), len));
                var i: i32 = 0;
                while (i < nfill) : (i += 1) {
                    self.initElement(vm, cd, i, first_arg + i);
                }
            },
            .@"struct", .@"union" => |rec| {
                // Copy-construct aggregate from compatible cdata.
                if (nargs == 1 and CData.is(vm, first_arg)) {
                    cd.set(vm, first_arg);
                    return;
                }
                if (nargs == 1 and vm.typeOf(first_arg) == .table) {
                    self.initRecordFromTable(vm, cd, first_arg, rec);
                    return;
                }
                // Flat list in declaration order. Union takes only the first field;
                // excess struct initializers are ignored (LuaJIT semantics).
                const max_fields: i32 = if (cd.ctype.inner == .@"union") 1 else @intCast(rec.fields.len);
                const nfill = @min(nargs, max_fields);
                var i: i32 = 0;
                while (i < nfill) : (i += 1) {
                    const field = rec.fields[@intCast(i)];
                    var child: CData = .{
                        .ctype = field.type,
                        .value = @ptrCast(@as([*]u8, @ptrCast(@constCast(cd.value))) + field.offset),
                    };
                    self.initCDataFromArgs(vm, &child, first_arg + i, first_arg + i);
                }
            },
            else => log.lua.err(vm, error.FfiCdataInitUnsupportedType, "cannot initialize cdata of this type with initializer arguments", .{ .type = @tagName(cd.ctype.inner) }),
        }
    }

    fn initElement(self: @This(), vm: *zlua.Lua, parent: *const CData, index: i64, arg: i32) void {
        const elem = self.cdataItem(vm, parent, index);
        if (vm.typeOf(arg) == .table and (elem.ctype.inner == .@"struct" or elem.ctype.inner == .@"union" or elem.ctype.inner == .array or elem.ctype.inner == .vector)) {
            self.initCDataFromArgs(vm, &elem, arg, arg);
        } else {
            elem.set(vm, arg);
        }
    }

    fn initArrayFromTable(self: @This(), vm: *zlua.Lua, cd: *const CData, table_index: i32, len: u64) void {
        const abs: i32 = if (table_index < 0) vm.getTop() + table_index + 1 else table_index;

        var start: i64 = 1;
        vm.pushValue(abs);
        vm.pushInteger(0);
        _ = vm.getTable(-2);
        if (vm.typeOf(-1) != .nil) start = 0;
        vm.pop(1);

        var filled: u64 = 0;
        var ti: i64 = start;
        while (true) : (ti += 1) {
            if (len != 0 and filled >= len) {
                vm.pushInteger(ti);
                _ = vm.getTable(-2);
                const excess = vm.typeOf(-1) != .nil;
                vm.pop(2); // value + table
                if (excess) log.lua.err(vm, error.FfiCdataExcessInitializers, "excess initializers for array cdata", .{ .len = len });
                return;
            }
            vm.pushInteger(ti);
            _ = vm.getTable(-2);
            if (vm.typeOf(-1) == .nil) {
                vm.pop(1);
                break;
            }
            // Value is at top; init element `filled` from it.
            const elem = self.cdataItem(vm, cd, @intCast(filled));
            if (vm.typeOf(-1) == .table and (elem.ctype.inner == .@"struct" or elem.ctype.inner == .@"union" or elem.ctype.inner == .array or elem.ctype.inner == .vector)) {
                self.initCDataFromArgs(vm, &elem, vm.getTop(), vm.getTop());
            } else {
                elem.set(vm, vm.getTop());
            }
            vm.pop(1);
            filled += 1;
        }
        vm.pop(1); // table

        // Single initialized element is repeated for the rest of a fixed-size array.
        if (filled == 1 and len > 1) {
            const first_elem = self.cdataItem(vm, cd, 0);
            const sz = first_elem.ctype.sizeOf();
            if (sz > 0) {
                const src_b: [*]const u8 = @ptrCast(first_elem.value);
                var i: u64 = 1;
                while (i < len) : (i += 1) {
                    const dest = self.cdataItem(vm, cd, @intCast(i));
                    const dst_b: [*]u8 = @ptrCast(@constCast(dest.value));
                    @memcpy(dst_b[0..sz], src_b[0..sz]);
                }
            }
        }
    }

    fn initRecordFromTable(self: @This(), vm: *zlua.Lua, cd: *const CData, table_index: i32, rec: CType.Record) void {
        const abs: i32 = if (table_index < 0) vm.getTop() + table_index + 1 else table_index;

        vm.pushValue(abs);
        vm.pushInteger(0);
        _ = vm.getTable(-2);
        const has0 = vm.typeOf(-1) != .nil;
        vm.pop(1);
        vm.pushInteger(1);
        _ = vm.getTable(-2);
        const has1 = vm.typeOf(-1) != .nil;
        vm.pop(1);

        if (!has0 and !has1) {
            // Named field initialization from table key.
            for (rec.fields) |field| {
                if (isAnonymousFieldName(field.name)) continue;
                _ = vm.pushString(field.name);
                _ = vm.getTable(-2);
                const has = vm.typeOf(-1) != .nil;
                if (has) {
                    var child: CData = .{
                        .ctype = field.type,
                        .value = @ptrCast(@as([*]u8, @ptrCast(@constCast(cd.value))) + field.offset),
                    };
                    // Aggregates use initCDataFromArgs (table/string/cdata); scalars use set.
                    switch (child.ctype.inner) {
                        .@"struct", .@"union", .array, .vector => self.initCDataFromArgs(vm, &child, vm.getTop(), vm.getTop()),
                        else => child.set(vm, vm.getTop()),
                    }
                }
                vm.pop(1);
                if (has and cd.ctype.inner == .@"union") break;
            }
            vm.pop(1); // table
            return;
        }

        // Positional table initializers; accept 0- or 1-based indexing.
        const start: i64 = if (has0) 0 else 1;
        var fi: usize = 0;
        var ti: i64 = start;
        while (fi < rec.fields.len) : ({
            fi += 1;
            ti += 1;
        }) {
            const field = rec.fields[fi];
            vm.pushInteger(ti);
            _ = vm.getTable(-2);
            if (vm.typeOf(-1) == .nil) {
                vm.pop(1);
                break;
            }
            var child: CData = .{
                .ctype = field.type,
                .value = @ptrCast(@as([*]u8, @ptrCast(@constCast(cd.value))) + field.offset),
            };
            switch (child.ctype.inner) {
                .@"struct", .@"union", .array, .vector => self.initCDataFromArgs(vm, &child, vm.getTop(), vm.getTop()),
                else => child.set(vm, vm.getTop()),
            }
            vm.pop(1);
            if (cd.ctype.inner == .@"union") break;
        }
        vm.pop(1); // table
    }

    pub fn cdata(self: @This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiCdataCtypeExpectedCType, "cdata first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
        const item_ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.cdata", .{})).*;

        const top = vm.getTop();
        if (top > INIT) log.lua.err(vm, error.FfiCdataExcessInitializers, "cdata accepts at most one initializer (use a table for aggregates)", .{});
        const has_init = top >= INIT;

        // Optional second arg is always a value initializer (never a length).
        // VLA tails / multi-element arrays must be in the ctype or an explicit buffer.
        const alignment = item_ct.alignOf();
        const item_size = item_ct.sizeOf();
        const total: usize = if (item_size == 0) 1 else item_size;

        const mem = allocAligned(self.arena, alignment, total) catch |err| log.fatal(err, "Occured when allocating memory for ffi.cdata", .{});
        @memset(mem, 0);

        var cd: CData = undefined;
        cd.init(item_ct, mem.ptr);

        if (has_init) self.initCDataFromArgs(vm, &cd, INIT, INIT);

        cd.push(vm);
        return 1;
    }

    pub fn string(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const PTR = 1;
        const LEN = 2;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiStringMissingArg, "string expects a pointer or cdata argument", .{});

        const has_len = vm.getTop() >= LEN and vm.typeOf(LEN) != .nil;
        var explicit_len: ?usize = null;
        if (has_len) {
            if (vm.typeOf(LEN) != .number) log.lua.err(vm, error.FfiStringLenExpectedNumber, "string length argument should be a number", .{ .lua_type = vm.typeOf(LEN) });
            const n = vm.toInteger(LEN) catch |err| log.fatal(err, "Occured when reading length for ffi.string", .{});
            if (n < 0) log.lua.err(vm, error.FfiStringNegativeLen, "string length must be non-negative", .{ .len = n });
            explicit_len = @intCast(n);
        }

        const raw_ptr: ?*const anyopaque = switch (vm.typeOf(PTR)) {
            .nil => null,
            .light_userdata => @ptrCast(vm.toPointer(PTR)),
            .userdata => blk: {
                const cd = vm.toUserdata(CData, PTR) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.string", .{});
                break :blk switch (cd.ctype.inner) {
                    .pointer, .null => @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*,
                    else => cd.value,
                };
            },
            .string => {
                if (explicit_len) |len| {
                    const s = vm.toString(PTR) catch |err| log.fatal(err, "Occured when reading string for ffi.string", .{});
                    const take = @min(len, s.len);
                    _ = vm.pushString(s[0..take]);
                } else vm.pushValue(PTR);
                return 1;
            },
            else => log.lua.err(vm, error.FfiStringBadArg, "string expects nil, lightuserdata, cdata or string", .{ .lua_type = vm.typeOf(PTR) }),
        };

        if (raw_ptr) |p| {
            const bytes: [*]const u8 = @ptrCast(p);
            if (explicit_len) |len| {
                _ = vm.pushString(bytes[0..len]);
            } else {
                const cstr: [*:0]const u8 = @ptrCast(p);
                const slice = std.mem.span(cstr);
                _ = vm.pushString(slice);
            }
        } else _ = vm.pushString("");
        return 1;
    }

    pub fn cdef(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const SOURCE = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiCdefNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        if (vm.typeOf(SOURCE) != .string) log.lua.err(vm, error.FfiCdefSourceExpectedString, "Source argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(SOURCE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});
        const source = vm.toString(SOURCE) catch |err| log.fatal(err, "Occured when reading source argument from main Lua VM stack", .{});

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        const owned = self.gpa.dupeSentinel(u8, source, 0) catch |err| log.fatal(err, "Occured when duping the cdef source", .{});
        var diag: aro.Diagnostics = .{
            .output = .{
                .to_list = .{
                    .messages = .empty,
                    .arena = self.arena_instance.*,
                },
            },
        };

        var environ_map = self.environ.createMap(self.gpa) catch |err| log.fatal(err, "Occured when creating Environ Map", .{});
        defer environ_map.deinit();

        var comp = aro.Compilation.init(.{
            .gpa = self.gpa,
            .arena = self.arena,
            .io = self.io,
            .diagnostics = &diag,
            .environ_map = &environ_map,
        }) catch |err| log.fatal(err, "Occured when initializing a compilation unit", .{});
        defer comp.deinit();
        comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});

        const src = comp.addSourceFromOwnedBuffer("<ffi.cdef>", owned, .user) catch |err| log.fatal(err, "Occured when adding C source", .{});

        var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor", .{});
        defer pp.deinit();

        const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source", .{});
        pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token", .{});

        var c_tree = pp.parse() catch |err| {
            pp.deinit();
            comp.deinit();
            environ_map.deinit();
            log.lua.err(vm, err, "Occured when parsing C into an AST", .{});
        };
        defer c_tree.deinit();

        if (comp.diagnostics.errors != 0) {
            const messages = comp.diagnostics.output.to_list.messages.items;
            for (messages) |*msg| {
                if (msg.location) |*loc| {
                    loc.path = self.arena.dupe(u8, loc.path) catch |err| log.fatal(err, "Occured when duplicating diagnostic path", .{});
                    loc.line = self.arena.dupe(u8, loc.line) catch |err| log.fatal(err, "Occured when duplicating diagnostic line", .{});
                }
            }
            c_tree.deinit();
            pp.deinit();
            comp.deinit();
            environ_map.deinit();
            // Actionable summary first; full aro diagnostics as secondary detail.
            log.lua.err(vm, error.CdefCompilationFailed, "cdef failed to parse C declarations in namespace; see aro_diagnostics for details", .{
                .namespace = ns,
                .aro_diagnostics = messages,
            });
        }

        var name: []const u8 = undefined;
        var name_tok: aro.Tree.TokenIndex = undefined;
        var qt: aro.QualType = undefined;
        var ct: *CType = undefined;
        for (self.end_implicit_defs..c_tree.root_decls.items.len) |i| {
            const decl = c_tree.root_decls.items[i].get(&c_tree);

            switch (decl) {
                .function => |f| {
                    name_tok = f.name_tok;
                    qt = f.qt;
                },
                .variable => |v| {
                    name_tok = v.name_tok;
                    qt = v.qt;
                },
                .typedef => |td| {
                    name_tok = td.name_tok;
                    qt = td.qt;
                },
                .struct_decl, .union_decl, .enum_decl => |cd| {
                    name_tok = cd.name_or_kind_tok;
                    const raw = c_tree.tokSlice(name_tok);
                    if (std.mem.eql(u8, raw, "enum") or std.mem.eql(u8, raw, "struct") or std.mem.eql(u8, raw, "union")) continue;
                    qt = cd.container_qt;
                },
                else => continue,
            }

            const name_slice = c_tree.tokSlice(name_tok);
            if (self.index.getPtr(ns).?.defs.contains(name_slice)) {
                c_tree.deinit();
                pp.deinit();
                comp.deinit();
                environ_map.deinit();
                log.lua.err(vm, error.FfiCdefDefinitionsAlreadyExists, "You can't redefined a definition", .{ .namespace = ns, .key = name_slice });
            }

            ct = self.gpa.create(CType) catch |err| log.fatal(err, "Occured when creating pointer CType for cdef", .{});
            ct.init(self.gpa, qt, &comp, &c_tree) catch |err| log.fatal(err, "Occured when translating qualtype", .{ .name = name_slice });
            name = self.gpa.dupe(u8, name_slice) catch |err| log.fatal(err, "Occured when allocating CType name", .{});

            self.index.getPtr(ns).?.defs.put(name, ct) catch |err| log.fatal(err, "Occured when adding CType definition", .{ .namespace = ns, .key = name });
        }
        self.index.getPtr(ns).?.cdef_sources.appendSlice(self.gpa, owned) catch |err| log.fatal(err, "Occured when concatenating definitions", .{ .namespace = ns, .key = name });

        return 0;
    }

    pub fn load(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const PATH = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiLoadNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

        var path: ?[:0]const u8 = null;
        const has_path = vm.getTop() >= PATH;
        if (has_path and (vm.typeOf(PATH) != .nil)) {
            if (vm.typeOf(PATH) != .string) log.lua.err(vm, error.FfiLoadPathExpectedStringOrNil, "Path argument should be a string or nil from main Lua VM stack", .{ .lua_type = vm.typeOf(PATH) });
            path = vm.toString(PATH) catch |err| log.fatal(err, "Occured when reading path argument from main Lua VM stack", .{});
        }

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiLoadUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        self.index.getPtr(ns).?.dynlib = if ((path != null) and (path.?.len > 0)) .{
            .named = std.DynLib.open(path.?) catch |err| switch (err) {
                error.FileNotFound, error.NameTooLong, error.AccessDenied, error.NotElfFile, error.NotDynamicLibrary => log.lua.err(vm, error.FfiLoadDynLibOpenFailed, "Failed to open dynamic library", .{ .path = path.? }),
                else => log.fatal(err, "Occured when opening dynamic library", .{ .path = path }),
            },
        } else .{
            .default = std.c.dlopen(null, .{ .LAZY = true }) orelse log.lua.err(vm, error.FfiLoadDlOpenNullFailed, "dlopen(null) failed", .{}),
        };

        return 0;
    }

    pub fn namespace(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiNamespaceNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

        if (self.index.contains(ns)) log.lua.err(vm, error.FfiNamespaceNamespaceAlreadyExist, "This namespace is already used", .{ .key = ns });

        const duped = self.gpa.dupe(u8, ns) catch |err| log.fatal(err, "Occured when duping namespace key", .{});

        self.index.put(duped, undefined) catch |err| log.fatal(err, "Occured when adding namespace", .{});
        self.index.getPtr(ns).?.init(self.gpa);

        return 0;
    }

    pub fn cnamespaceIndex(self: @This(), vm: *zlua.Lua) i32 {
        const NAMESPACE_TABLE = 1;
        const NAME = 2;
        if (vm.typeOf(NAMESPACE_TABLE) != .table) log.lua.err(vm, error.FfiCNamespaceIndexNamespaceTableExpectedTable, "Namespace table argument should be a table from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE_TABLE) });
        if (vm.typeOf(NAME) != .string) log.lua.err(vm, error.FfiCNamespaceIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAME) });
        const name = vm.toString(NAME) catch |err| log.fatal(err, "Occured when reading name argument from main Lua VM stack", .{});

        const TOP_OF_STACK = -1;
        _ = vm.getField(NAMESPACE_TABLE, "__name");
        if (vm.typeOf(TOP_OF_STACK) != .string) log.lua.err(vm, error.FfiCNamespaceIndexMissingName, "cnamespace table is missing its __name field", .{});
        const ns = vm.toString(TOP_OF_STACK) catch |err| log.fatal(err, "Occured when reading __name from cnamespace table", .{});
        vm.pop(1);

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCnamespaceIndexUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        const ns_ptr = self.index.getPtr(ns).?;
        const ct = ns_ptr.defs.get(name) orelse {
            const suggestions = suggestSimilarNames(self.gpa, &ns_ptr.defs, name, 5);
            log.lua.err(vm, error.FfiCNamespaceIndexMissingDefinition, "unknown type or symbol in namespace; did you mean one of the suggestions?", .{
                .namespace = ns,
                .symbol = name,
                .did_you_mean = suggestions,
            });
        };

        if (ct.inner != .func) {
            ct.push(vm);
            return 1;
        }

        if (ns_ptr.dynlib == null) log.lua.err(vm, error.FfiCnamespaceIndexUnloadedLibrary, "You must load a dynamic library before using it", .{ .key = ns });

        const ptr = switch (ns_ptr.dynlib.?) {
            .named => |*n| n.lookup(*const anyopaque, name),
            .default => |d| std.c.dlsym(d, name.ptr),
        };

        var cd: CData = undefined;
        cd.init(ct, ptr orelse log.lua.err(vm, error.FfiCNamespaceIndexSymbolNotFound, "symbol not found in loaded library (definition exists but dlsym failed)", .{
            .namespace = ns,
            .symbol = name,
        }));
        cd.name = name;
        cd.push(vm);
        return 1;
    }

    pub fn indexIndex(self: @This(), vm: *zlua.Lua) i32 {
        const INDEX = 1;
        const NAME = 2;
        if (vm.typeOf(INDEX) != .table) log.lua.err(vm, error.FfiIndexIndexIndexExpectedTable, "Index argument should be a table from main Lua VM stack", .{ .lua_type = vm.typeOf(INDEX) });
        if (!userdataMetatableIs(vm, INDEX, "Index")) log.lua.err(vm, error.FfiIndexIndexIndexExpectedIndexMetatable, "Index argument should be a table with the ffi.Index metatable", .{ .src = .{} });
        if (vm.typeOf(NAME) != .string) log.lua.err(vm, error.FfiIndexIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAME) });
        const name = vm.toString(NAME) catch |err| log.fatal(err, "Occured when reading name argument from main Lua VM stack", .{});

        if (!self.index.contains(name)) log.lua.err(vm, error.FfiIndexIndexUnknownNamespace, "This namespace does not exist", .{ .key = name });

        const TOP_OF_STACK = -1;
        const FFI_CNAMESPACETABLE_INSTANCE_NPOS = -2;
        const FFITABLE_NPOS = -2;
        vm.newTable();
        _ = vm.pushString(name);
        vm.setField(FFI_CNAMESPACETABLE_INSTANCE_NPOS, "__name");

        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CNamespace");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(FFI_CNAMESPACETABLE_INSTANCE_NPOS);

        return 1;
    }

    // Invoke a C function (or function-pointer) cdata via libffi.
    //
    // Arguments must all be CData — plain Lua numbers/booleans/strings are
    // rejected.  Fixed parameters must match the declared types exactly
    // (use ffi.intcast / ffi.floatcast / etc. for conversions).  Variadic
    // tail arguments go through inferVarargTypeAndValue, which likewise
    // requires exact-typed CData and performs no C default promotions.
    pub fn call(self: *@This(), vm: *zlua.Lua) i32 {
        const CDATA = 1;

        if (!CData.is(vm, CDATA)) log.fatal(error.FfiCallCdataExpectedCData, "ffi.call expected a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.call", .{});
        // Cast/callback cdata may lack a symbol name; never force-unwrap.
        const fn_name: []const u8 = cd.name orelse "<anonymous>";

        const func: CType.Func, const fn_ptr: *const fn () callconv(.c) void = switch (cd.ctype.inner) {
            .func => .{ cd.ctype.inner.func, @ptrCast(cd.value) },
            .pointer => |p| blk: {
                if (p.item.inner != .func) log.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{ .name = fn_name });
                const stored = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                if (stored == null) log.lua.err(vm, error.FfiCdataCallNullFunction, "null function pointer", .{ .name = fn_name });
                break :blk .{ p.item.inner.func, @ptrCast(stored.?) };
            },
            else => log.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{ .name = fn_name }),
        };

        const fixed = func.params.len;
        const got: usize = @intCast(vm.getTop() - 1);

        if (func.is_variadic) {
            if (got < fixed) log.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got, .function = fn_name });
        } else {
            if (got != fixed) log.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got, .function = fn_name });
        }

        var tmp_arena_instance = std.heap.ArenaAllocator.init(self.gpa);
        var arena_owned = true;
        defer {
            if (arena_owned) tmp_arena_instance.deinit();
        }
        const tmp_arena = tmp_arena_instance.allocator();

        var arg_types: std.ArrayList(?*c.ffi_type) = .empty;
        var arg_values: std.ArrayList(?*anyopaque) = .empty;

        for (0..func.params.len) |i| {
            arg_types.append(tmp_arena, func.params[i].type.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for parameter", .{ .function = fn_name })) catch |err| log.fatal(err, "Occured when adding ffi_type for parameter", .{ .function = fn_name });
            const lua_index: i32 = @intCast(i + 2);
            // ffi.call accepts only CData arguments (no plain Lua values).
            if (!CData.is(vm, lua_index)) {
                tmp_arena_instance.deinit();
                arena_owned = false;
                log.lua.err(vm, error.FfiCallArgExpectedCData, "ffi.call argument must be a CData userdata", .{ .function = fn_name, .arg = i + 1, .lua_type = vm.typeOf(lua_index) });
            }
            arg_values.append(tmp_arena, cFromLua(tmp_arena, vm, lua_index, func.params[i].type) catch |err| switch (err) {
                error.CFromLuaUnsupportedFfiType, error.ExpectedInteger, error.ExpectedNumber, error.ExpectedUserdata => {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    log.lua.err(vm, err, "Unexpected type for argument", .{ .function = fn_name });
                },
                error.OutOfMemory => log.fatal(err, "callback return conversion failed", .{ .function = fn_name }),
            }) catch |err| log.fatal(err, "Occured when adding value for parameter", .{ .function = fn_name });
        }

        if (func.is_variadic) {
            for (fixed..got) |i| {
                const lua_index: i32 = @intCast(i + 2);
                // ffi.call accepts only CData args, including variadic ones.
                if (!CData.is(vm, lua_index)) {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    log.lua.err(vm, error.FfiCallArgExpectedCData, "ffi.call argument must be a CData userdata", .{ .function = fn_name, .arg = i + 1, .lua_type = vm.typeOf(lua_index) });
                }
                const vararg_type, const vararg_value = inferVarargTypeAndValue(tmp_arena, vm, lua_index) catch |err| {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    log.lua.err(vm, err, "Occured when inferring variadic argument type and value", .{ .function = fn_name });
                };
                arg_types.append(tmp_arena, vararg_type) catch |err| log.fatal(err, "Occured when adding ffi_type for variadic argument", .{ .function = fn_name });
                arg_values.append(tmp_arena, vararg_value) catch |err| log.fatal(err, "Occured when adding value for variadic argument", .{ .function = fn_name });
            }
        }

        const ret_type = func.return_type.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for return type", .{ .function = fn_name });

        var cif: c.ffi_cif = undefined;
        const status = if (func.is_variadic)
            c.ffi_prep_cif_var(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), @intCast(got), ret_type, if (got > 0) @ptrCast(arg_types.items) else null)
        else
            c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), ret_type, if (fixed > 0) @ptrCast(arg_types.items) else null);
        if (status != c.FFI_OK) {
            tmp_arena_instance.deinit();
            arena_owned = false;
            log.fatal(error.CdataCallFfiPrepCifFailed, "ffi_prep_cif failed", .{ .status = status, .function = fn_name });
        }

        const ret_size = func.return_type.sizeOf();
        const ret_align = func.return_type.alignOf();
        const ret_ptr: ?*anyopaque = if (func.return_type.inner == .void)
            null
        else blk: {
            const min_abi_size = @sizeOf(c.ffi_arg);
            const alloc_size = @max(if (ret_size == 0) 1 else ret_size, min_abi_size);
            const abi_align: std.mem.Alignment = .fromByteUnits(@alignOf(c.ffi_arg));
            const alloc_align = std.mem.Alignment.max(ret_align, abi_align);
            const bytes = allocAligned(self.arena, alloc_align, alloc_size) catch |err| log.fatal(err, "Occured when allocating return storage", .{ .function = fn_name });
            @memset(bytes, 0);
            break :blk @ptrCast(bytes.ptr);
        };

        self.pushPendingCallArena(&tmp_arena_instance);

        c.ffi_call(&cif, fn_ptr, ret_ptr, if (got > 0) @ptrCast(arg_values.items) else null);

        self.popPendingCallArena();

        if (func.return_type.inner == .void) return 0;

        var ret_cd: CData = undefined;
        ret_cd.init(func.return_type, ret_ptr.?);
        ret_cd.push(vm);
        return 1;
    }

    fn cdataItem(self: @This(), vm: *zlua.Lua, cd: *const CData, index: i64) CData {
        _ = self;
        const item_ct: *CType = switch (cd.ctype.inner) {
            .array => |a| a.item,
            .vector => |v| v.item,
            .pointer => |p| p.item,
            else => log.lua.err(vm, error.FfiCdataItemNotIndexable, "cdata is not an array, vector or pointer", .{ .type = @tagName(cd.ctype.inner) }),
        };

        switch (cd.ctype.inner) {
            .array => |a| if (a.len != 0 and (index < 0 or @as(u64, @intCast(index)) >= a.len)) log.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = a.len }),
            .vector => |v| if (index < 0 or @as(u64, @intCast(index)) >= v.len) log.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = v.len }),
            else => {},
        }

        const item_size = item_ct.sizeOf();
        if (item_size == 0) log.lua.err(vm, error.FfiCdataItemZeroSize, "cannot index zero-sized element type", .{});

        const base: [*]u8 = switch (cd.ctype.inner) {
            .array, .vector => @ptrCast(@constCast(cd.value)),
            .pointer => blk: {
                const ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                if (ptr == null) log.lua.err(vm, error.FfiCdataItemNullPointer, "cannot index a null pointer", .{});
                break :blk @ptrCast(@constCast(ptr.?));
            },
            else => unreachable,
        };

        const byte_off: isize = @as(isize, @intCast(index)) *% @as(isize, @intCast(item_size));
        const elem_ptr: [*]u8 = if (byte_off >= 0) base + @as(usize, @intCast(byte_off)) else base - @as(usize, @intCast(-byte_off));
        return .{ .value = @ptrCast(elem_ptr), .ctype = item_ct };
    }

    fn isAnonymousFieldName(name: []const u8) bool {
        return name.len == 0 or name[0] == '(';
    }

    fn findFieldInRecord(record: CType.Record, name: []const u8, base_offset: usize) ?struct { ctype: *CType, offset: usize } {
        for (record.fields) |f| {
            if (std.mem.eql(u8, f.name, name)) return .{ .ctype = f.type, .offset = base_offset + f.offset };
            if (isAnonymousFieldName(f.name)) {
                switch (f.type.inner) {
                    .@"struct", .@"union" => |nested| if (findFieldInRecord(nested, name, base_offset + f.offset)) |found| return found,
                    else => {},
                }
            }
        }
        return null;
    }

    fn tryCdataField(self: @This(), cd: *const CData, name: []const u8) ?CData {
        _ = self;
        // Field access only on struct/union values; do not auto-deref pointers.
        const record: CType.Record = switch (cd.ctype.inner) {
            .@"struct", .@"union" => |r| r,
            else => return null,
        };
        const base: [*]u8 = @ptrCast(@constCast(cd.value));

        const found = findFieldInRecord(record, name, 0) orelse return null;
        return .{ .value = @ptrCast(base + found.offset), .ctype = found.ctype };
    }

    const FieldAccessKind = enum { record, not_record };

    fn fieldAccessKind(cd: *const CData) FieldAccessKind {
        // Field access only on struct/union values; do not auto-deref pointers.
        return switch (cd.ctype.inner) {
            .@"struct", .@"union" => .record,
            else => .not_record,
        };
    }

    fn formatCTypeName(ct: *const CType, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (ct.inner) {
            .void => try writer.writeAll("void"),
            .bool => try writer.writeAll("_Bool"),
            .null => try writer.writeAll("void *"),
            .int => |i| try writer.writeAll(switch (i) {
                .char => "char",
                .schar => "signed char",
                .uchar => "unsigned char",
                .short => "short",
                .ushort => "unsigned short",
                .int => "int",
                .uint => "unsigned int",
                .long => "long",
                .ulong => "unsigned long",
                .long_long => "long long",
                .ulong_long => "unsigned long long",
                .int24 => "int24",
                .uint24 => "uint24",
                .int128 => "__int128",
                .uint128 => "unsigned __int128",
            }),
            .float => |f| try writer.writeAll(switch (f) {
                .float => "float",
                .double => "double",
                .long_double => "long double",
                else => "float",
            }),
            .pointer => |p| {
                try formatCTypeName(p.item, writer);
                if (p.attr.is_const) try writer.writeAll(" const");
                if (p.attr.is_volatile) try writer.writeAll(" volatile");
                try writer.writeAll(" *");
            },
            .array => |a| {
                try formatCTypeName(a.item, writer);
                try writer.print("[{d}]", .{a.len});
            },
            .vector => |v| {
                try formatCTypeName(v.item, writer);
                try writer.print(" __vector[{d}]", .{v.len});
            },
            .func => |f| {
                try formatCTypeName(f.return_type, writer);
                try writer.writeAll(" (*)(");
                for (f.params, 0..) |param, i| {
                    if (i > 0) try writer.writeAll(", ");
                    try formatCTypeName(param.type, writer);
                }
                if (f.is_variadic) {
                    if (f.params.len > 0) try writer.writeAll(", ");
                    try writer.writeAll("...");
                }
                try writer.writeAll(")");
            },
            .@"struct" => try writer.writeAll("struct"),
            .@"union" => try writer.writeAll("union"),
            .@"enum" => try writer.writeAll("enum"),
        }
    }

    fn formatCDataString(cd: *const CData, out_buf: *[320]u8) []const u8 {
        switch (cd.ctype.inner) {
            .int => |i| switch (i) {
                .long_long => {
                    const v = @as(*align(1) const i64, @ptrCast(cd.value)).*;
                    return std.fmt.bufPrint(out_buf, "{d}LL", .{v}) catch return "cdata<long long>";
                },
                .ulong_long => {
                    const v = @as(*align(1) const u64, @ptrCast(cd.value)).*;
                    return std.fmt.bufPrint(out_buf, "{d}ULL", .{v}) catch return "cdata<unsigned long long>";
                },
                else => {},
            },
            else => {},
        }

        var name_buf: [256]u8 = undefined;
        var name_writer: std.Io.Writer = .fixed(&name_buf);
        // Truncated type name is still useful for display on format error.
        formatCTypeName(cd.ctype, &name_writer) catch {};
        const type_name = name_writer.buffer[0..name_writer.end];
        const addr: usize = @intFromPtr(cd.value);
        return std.fmt.bufPrint(out_buf, "cdata<{s}>: 0x{x}", .{ type_name, addr }) catch return "cdata<?>";
    }

    // Push ctype.metatable_ref[name] if present. True leaves value on stack; false leaves unchanged.
    fn getMetatypeField(vm: *zlua.Lua, cd: *const CData, name: [:0]const u8) bool {
        const ref = cd.ctype.metatable_ref;
        if (ref == 0 or ref == zlua.no_ref) return false;
        _ = vm.getIndexRaw(zlua.registry_index, ref);
        if (vm.typeOf(-1) != .table) {
            vm.pop(1);
            return false;
        }
        _ = vm.getField(-1, name);
        vm.remove(-2); // drop mt, leave field
        return true;
    }

    fn cdataToString(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiCdataToStringMissingArg, "tostring expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiCdataToStringBadArg, "tostring expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for __tostring", .{});

        if (getMetatypeField(vm, cd, "__tostring")) {
            if (vm.typeOf(-1) == .function) {
                vm.pushValue(ARG);
                vm.call(.{ .args = 1, .results = 1 });
                return 1;
            }
            vm.pop(1);
        }

        var out_buf: [320]u8 = undefined;
        const s = formatCDataString(cd, &out_buf);
        _ = vm.pushString(s);
        return 1;
    }

    // CData.__index: use metatype __index (function call or table index).
    fn cdataIndex(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const KEY = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiCdataIndexMissingArgs, "cdata __index expects a CData and a key", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataIndexExpectedCData, "cdata __index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for __index", .{});

        if (getMetatypeField(vm, cd, "__index")) {
            if (vm.typeOf(-1) == .function) {
                vm.pushValue(CDATA);
                vm.pushValue(KEY);
                vm.call(.{ .args = 2, .results = 1 });
                return 1;
            } else if (vm.typeOf(-1) == .table) {
                vm.pushValue(KEY);
                _ = vm.getTable(-2);
                vm.remove(-2); // drop __index table
                return 1;
            }
            vm.pop(1);
        }
        log.lua.err(vm, error.FfiCdataIndexNoMetamethod, "no metatype __index for cdata", .{ .type = @tagName(cd.ctype.inner) });
    }

    // CData.__newindex: use metatype __newindex (function call or table store).
    fn cdataNewIndex(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const KEY = 2;
        const VALUE = 3;
        if (vm.getTop() < 3) log.lua.err(vm, error.FfiCdataNewIndexMissingArgs, "cdata __newindex expects a CData, a key and a value", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataNewIndexExpectedCData, "cdata __newindex first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for __newindex", .{});

        if (getMetatypeField(vm, cd, "__newindex")) {
            if (vm.typeOf(-1) == .function) {
                vm.pushValue(CDATA);
                vm.pushValue(KEY);
                vm.pushValue(VALUE);
                vm.call(.{ .args = 3, .results = 0 });
                return 0;
            } else if (vm.typeOf(-1) == .table) {
                vm.pushValue(KEY);
                vm.pushValue(VALUE);
                vm.setTable(-3); // t[key] = value
                vm.pop(1); // drop __newindex table
                return 0;
            }
            vm.pop(1);
        }
        log.lua.err(vm, error.FfiCdataNewIndexNoMetamethod, "no metatype __newindex for cdata", .{ .type = @tagName(cd.ctype.inner) });
    }

    const BinaryOp = enum { __add, __sub, __mul, __div, __mod, __pow, __concat, __eq, __lt, __le, __band, __bor, __bxor, __shl, __shr };

    // Call metatype binary op (__add, __eq, ...). Missing __eq falls back to identity;
    // other missing operators raise.
    fn cdataBinaryOp(self: @This(), vm: *zlua.Lua, op: BinaryOp) i32 {
        _ = self;
        const A = 1;
        const B = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiCdataBinOpMissingArgs, "cdata binary operator expects two arguments", .{ .op = op });
        if (!CData.is(vm, A)) log.lua.err(vm, error.FfiCdataBinOpExpectedCData, "cdata binary operator first argument expects a CData userdata", .{ .op = op, .lua_type = vm.typeOf(A) });

        const cd = vm.toUserdata(CData, A) catch |err| log.fatal(err, "Occured when getting CData userdata for binary op", .{});

        if (getMetatypeField(vm, cd, @tagName(op))) {
            if (vm.typeOf(-1) == .function) {
                vm.pushValue(A);
                vm.pushValue(B);
                vm.call(.{ .args = 2, .results = 1 });
                return 1;
            }
            vm.pop(1);
        }

        // Default __eq: userdata identity (Lua default without __eq metamethod).
        if (op == .__eq) {
            vm.pushBoolean(vm.equalRaw(A, B));
            return 1;
        }

        log.lua.err(vm, error.FfiCdataBinOpNoMetamethod, "no metatype metamethod for cdata binary operator", .{ .op = op, .type = @tagName(cd.ctype.inner) });
    }

    // Call metatype unary op (__unm, __len, __bnot).
    const UnaryOp = enum { __len, __unm, __bnot };

    fn cdataUnaryOp(self: @This(), vm: *zlua.Lua, op: UnaryOp) i32 {
        _ = self;
        const A = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiCdataUnaryOpMissingArgs, "cdata unary operator expects one argument", .{ .op = op });
        if (!CData.is(vm, A)) log.lua.err(vm, error.FfiCdataUnaryOpExpectedCData, "cdata unary operator expects a CData userdata", .{ .op = op, .lua_type = vm.typeOf(A) });

        const cd = vm.toUserdata(CData, A) catch |err| log.fatal(err, "Occured when getting CData userdata for unary op", .{});

        if (getMetatypeField(vm, cd, @tagName(op))) {
            if (vm.typeOf(-1) == .function) {
                vm.pushValue(A);
                vm.call(.{ .args = 1, .results = 1 });
                return 1;
            }
            vm.pop(1);
        }
        log.lua.err(vm, error.FfiCdataUnaryOpNoMetamethod, "no metatype metamethod for cdata unary operator", .{ .op = op, .type = @tagName(cd.ctype.inner) });
    }

    // CData.__call: invoke metatype __call with the original arguments.
    fn cdataCall(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiCdataCallMissingArgs, "cdata __call expects a CData", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataCallExpectedCData, "cdata __call first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for __call", .{});

        if (getMetatypeField(vm, cd, "__call")) {
            if (vm.typeOf(-1) == .function) {
                // Stack: [cd, arg1, ..., argN, __call]
                // Want:  [__call, cd, arg1, ..., argN]
                const n = vm.getTop(); // includes __call at top
                const nargs = n - 1; // cd + user args
                vm.insert(1); // move __call to bottom
                vm.call(.{ .args = nargs, .results = 1 });
                return 1;
            }
            vm.pop(1);
        }
        log.lua.err(vm, error.FfiCdataCallNoMetamethod, "no metatype __call for cdata", .{ .type = @tagName(cd.ctype.inner) });
    }

    fn createCallback(self: *@This(), vm: *zlua.Lua, func_ct: *CType, lua_fn_index: i32) !*Callback {
        const func = func_ct.inner.func;

        if (func.is_variadic) log.lua.err(vm, error.FfiCallbackVariadicUnsupported, "callbacks with a variadic C signature are not supported", .{});

        vm.pushValue(lua_fn_index);
        const r = vm.ref(zlua.registry_index);
        if (r == zlua.ref_nil or r == zlua.no_ref) log.fatal(error.FfiCallbackRefFailed, "failed to ref Lua callback", .{});

        const arg_ffi = try self.arena.alloc(?*c.ffi_type, func.params.len);
        for (func.params, 0..) |p, i| arg_ffi[i] = p.type.getFfiType() catch |err| log.fatal(err, "callback param ffi_type", .{});
        const ret_ffi = func.return_type.getFfiType() catch |err| log.fatal(err, "callback return ffi_type", .{});

        var cif: c.ffi_cif = undefined;
        const st = c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(func.params.len), ret_ffi, if (func.params.len > 0) @ptrCast(arg_ffi.ptr) else null);
        if (st != c.FFI_OK) log.fatal(error.FfiCallbackPrepCif, "ffi_prep_cif failed", .{ .status = st });

        var code: ?*anyopaque = null;
        const closure_mem = c.ffi_closure_alloc(@sizeOf(c.ffi_closure), &code);
        if (closure_mem == null or code == null) log.fatal(error.FfiCallbackAlloc, "ffi_closure_alloc failed", .{});

        const cb = try self.arena.create(Callback);
        cb.* = .{
            .cif = cif,
            .arg_ffi_types = arg_ffi,
            .closure = @ptrCast(@alignCast(closure_mem)),
            .code = code.?,
            .func_ct = func_ct.retain(),
            .lua_ref = r,
            .vm = vm,
        };

        const pst = c.ffi_prep_closure_loc(cb.closure, &cb.cif, callLuaCallback, cb, cb.code);
        if (pst != c.FFI_OK) log.fatal(error.FfiCallbackPrepClosure, "ffi_prep_closure_loc failed", .{ .status = pst });

        // Track for Ffi.deinit to free the closure / residual func_ct refs.
        self.callbacks.append(self.gpa, cb) catch |err| log.fatal(err, "callback list append failed", .{});

        return cb;
    }

    // Allocate zeroed storage for ct, fill from stack slot 2 via scalar conversion, push CData.
    fn pushScalarConverted(self: *@This(), vm: *zlua.Lua, ct: *CType) i32 {
        const INIT = 2;
        const alignment = ct.alignOf();
        const size = ct.sizeOf();
        if (size == 0) log.lua.err(vm, error.FfiConvertZeroSize, "cannot convert to type with zero size", .{});

        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for conversion", .{});
        @memset(mem, 0);

        switch (vm.typeOf(INIT)) {
            .number => {
                switch (ct.inner) {
                    .float => |df| {
                        const f = vm.toNumber(INIT) catch |err| log.fatal(err, "Occured when reading number for conversion", .{});
                        switch (df) {
                            .float => @as(*align(1) f32, @ptrCast(mem.ptr)).* = @floatCast(f),
                            .double => @as(*align(1) f64, @ptrCast(mem.ptr)).* = f,
                            .long_double => @as(*align(1) c_longdouble, @ptrCast(mem.ptr)).* = @floatCast(f),
                            else => {},
                        }
                    },
                    // Integer/bool/enum dest: accept integral numbers and floats
                    // (truncate toward zero). Needed for ffi.intfromfloat etc.
                    else => {
                        const n: i64 = if (vm.toInteger(INIT)) |i| i else |_| blk: {
                            const f = vm.toNumber(INIT) catch |err| log.fatal(err, "Occured when reading number for conversion", .{});
                            // Saturate out-of-range / non-finite instead of @intFromFloat panic.
                            if (std.math.isNan(f)) break :blk 0;
                            if (f >= @as(f64, @floatFromInt(std.math.maxInt(i64)))) break :blk std.math.maxInt(i64);
                            if (f <= @as(f64, @floatFromInt(std.math.minInt(i64)))) break :blk std.math.minInt(i64);
                            break :blk @intFromFloat(f);
                        };
                        if (size >= 8) {
                            std.mem.writeInt(i64, mem[0..8], n, .native);
                        } else if (size >= 4) {
                            std.mem.writeInt(i32, mem[0..4], @truncate(n), .native);
                        } else if (size >= 2) {
                            std.mem.writeInt(i16, mem[0..2], @truncate(n), .native);
                        } else mem[0] = @as(u8, @truncate(@as(u64, @bitCast(n))));
                    },
                }
            },
            // Lua boolean -> 1/0 (int/bool/enum) or 1.0/0.0 (float). intcast/floatfromint accept bool.
            .boolean => {
                const as_one = vm.toBoolean(INIT);
                switch (ct.inner) {
                    .float => |df| {
                        const f: f64 = if (as_one) 1.0 else 0.0;
                        switch (df) {
                            .float => @as(*align(1) f32, @ptrCast(mem.ptr)).* = @floatCast(f),
                            .double => @as(*align(1) f64, @ptrCast(mem.ptr)).* = f,
                            .long_double => @as(*align(1) c_longdouble, @ptrCast(mem.ptr)).* = @floatCast(f),
                            else => {},
                        }
                    },
                    .int, .bool, .@"enum" => {
                        const n: i64 = if (as_one) 1 else 0;
                        if (size >= 8) {
                            std.mem.writeInt(i64, mem[0..8], n, .native);
                        } else if (size >= 4) {
                            std.mem.writeInt(i32, mem[0..4], @truncate(n), .native);
                        } else if (size >= 2) {
                            std.mem.writeInt(i16, mem[0..2], @truncate(n), .native);
                        } else mem[0] = @as(u8, @truncate(@as(u64, @bitCast(n))));
                    },
                    else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "boolean conversion only supports integer, bool, enum, or float destinations", .{ .type = @tagName(ct.inner) }),
                }
            },
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
                if (tryCastScalarCData(ct, src_cd, mem)) {
                    // Numeric/bool/enum conversion applied.
                } else {
                    const src_size = src_cd.ctype.sizeOf();
                    const copy_len = @min(size, src_size);
                    const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
                    @memcpy(mem[0..copy_len], src_bytes[0..copy_len]);
                }
            } else if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
            else => if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
        }

        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Integer/bool value conversion (no enum; use enumfromint/intfromenum).
    // ffi.intcast(dst_ctype, value) — Lua number, bool, or scalar cdata.
    pub fn intcast(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiIntcastMissingArgs, "intcast expects a CType and a value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiIntcastCtypeExpectedCType, "intcast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.intcast", .{})).*;
        switch (ct.inner) {
            .int, .bool => {},
            else => log.lua.err(vm, error.FfiIntcastNotIntegerType, "intcast destination must be an integer or bool type", .{ .type = @tagName(ct.inner) }),
        }
        return self.pushScalarConverted(vm, ct);
    }

    // Construct enum cdata from integer: ffi.enumfromint(enum_ctype, int_value).
    pub fn enumfromint(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiEnumfromintMissingArgs, "enumfromint expects an enum CType and an integer value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiEnumfromintCtypeExpectedCType, "enumfromint first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.enumfromint", .{})).*;
        if (ct.inner != .@"enum") log.lua.err(vm, error.FfiEnumfromintNotEnumType, "enumfromint destination must be an enum type", .{ .type = @tagName(ct.inner) });
        return self.pushScalarConverted(vm, ct);
    }


    // Extract integer tag from enum cdata: ffi.intfromenum(enum_cdata).
    pub fn intfromenum(self: *@This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiIntfromenumMissingArgs, "intfromenum expects an enum cdata", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiIntfromenumExpectedCData, "intfromenum expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const src_cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.intfromenum", .{});
        const tag_ct: *CType = switch (src_cd.ctype.inner) {
            .@"enum" => |e| e.tag,
            else => log.lua.err(vm, error.FfiIntfromenumNotEnum, "intfromenum expects an enum cdata", .{ .type = @tagName(src_cd.ctype.inner) }),
        };

        const alignment = tag_ct.alignOf();
        const size = tag_ct.sizeOf();
        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.intfromenum", .{});
        const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
        @memcpy(mem[0..size], src_bytes[0..size]);

        var cd: CData = undefined;
        cd.init(tag_ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Floating-point conversion: ffi.floatcast(dst_ctype, value) — number or scalar cdata.
    pub fn floatcast(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiFloatcastMissingArgs, "floatcast expects a CType and a value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiFloatcastCtypeExpectedCType, "floatcast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.floatcast", .{})).*;
        if (ct.inner != .float) log.lua.err(vm, error.FfiFloatcastNotFloatType, "floatcast destination must be a float type", .{ .type = @tagName(ct.inner) });
        return self.pushScalarConverted(vm, ct);
    }

    // Float -> integer: ffi.intfromfloat(int_ctype, value) — number or float cdata.
    pub fn intfromfloat(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiIntfromfloatMissingArgs, "intfromfloat expects an integer CType and a float value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiIntfromfloatCtypeExpectedCType, "intfromfloat first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.intfromfloat", .{})).*;
        switch (ct.inner) {
            .int, .bool => {},
            else => log.lua.err(vm, error.FfiIntfromfloatNotIntegerType, "intfromfloat destination must be an integer or bool type", .{ .type = @tagName(ct.inner) }),
        }

        // Source must be float (Lua number accepted as float input).
        switch (vm.typeOf(INIT)) {
            .number => {},
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
                if (src_cd.ctype.inner != .float) log.lua.err(vm, error.FfiIntfromfloatExpectedFloat, "intfromfloat expects a float cdata or Lua number", .{ .type = @tagName(src_cd.ctype.inner) });
            } else log.lua.err(vm, error.FfiIntfromfloatExpectedFloat, "intfromfloat expects a float cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
            else => log.lua.err(vm, error.FfiIntfromfloatExpectedFloat, "intfromfloat expects a float cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
        }
        return self.pushScalarConverted(vm, ct);
    }

    // Integer -> float: ffi.floatfromint(float_ctype, value) — number, bool, or int/enum/bool cdata.
    pub fn floatfromint(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiFloatfromintMissingArgs, "floatfromint expects a float CType and an integer value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiFloatfromintCtypeExpectedCType, "floatfromint first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.floatfromint", .{})).*;
        if (ct.inner != .float) log.lua.err(vm, error.FfiFloatfromintNotFloatType, "floatfromint destination must be a float type", .{ .type = @tagName(ct.inner) });

        switch (vm.typeOf(INIT)) {
            .number, .boolean => {},
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
                switch (src_cd.ctype.inner) {
                    .int, .@"enum", .bool => {},
                    else => log.lua.err(vm, error.FfiFloatfromintExpectedInteger, "floatfromint expects an integer/enum/bool cdata or Lua number", .{ .type = @tagName(src_cd.ctype.inner) }),
                }
            } else log.lua.err(vm, error.FfiFloatfromintExpectedInteger, "floatfromint expects an integer/enum/bool cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
            else => log.lua.err(vm, error.FfiFloatfromintExpectedInteger, "floatfromint expects an integer/enum/bool cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
        }
        return self.pushScalarConverted(vm, ct);
    }

    // Integer address -> pointer: ffi.ptrfromint(ptr_ctype, int_value).
    pub fn ptrfromint(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiPtrfromintMissingArgs, "ptrfromint expects a pointer CType and an integer value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiPtrfromintCtypeExpectedCType, "ptrfromint first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.ptrfromint", .{})).*;
        if (ct.inner != .pointer and ct.inner != .null) {
            log.lua.err(vm, error.FfiPtrfromintNotPointerType, "ptrfromint destination must be a pointer type", .{ .type = @tagName(ct.inner) });
        }

        const size = ct.sizeOf();
        const alignment = ct.alignOf();
        if (size == 0) log.lua.err(vm, error.FfiPtrfromintZeroSize, "cannot ptrfromint to type with zero size", .{});

        const addr: usize = switch (vm.typeOf(INIT)) {
            .number => blk: {
                const n = vm.toInteger(INIT) catch |err| log.fatal(err, "Occured when reading number for ffi.ptrfromint", .{});
                break :blk @as(usize, @intCast(n));
            },
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| blk: {
                switch (src_cd.ctype.inner) {
                    .int => |si| {
                        const n = readCDataInteger(src_cd, si) catch |err| log.fatal(err, "Occured when reading integer cdata for ffi.ptrfromint", .{});
                        break :blk @as(usize, @intCast(n));
                    },
                    .@"enum" => |e| {
                        const n = readCDataInteger(src_cd, e.tag.inner.int) catch |err| log.fatal(err, "Occured when reading enum cdata for ffi.ptrfromint", .{});
                        break :blk @as(usize, @intCast(n));
                    },
                    else => log.lua.err(vm, error.FfiPtrfromintExpectedInteger, "ptrfromint expects an integer cdata or Lua number", .{ .type = @tagName(src_cd.ctype.inner) }),
                }
            } else log.lua.err(vm, error.FfiPtrfromintExpectedInteger, "ptrfromint expects an integer cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
            else => log.lua.err(vm, error.FfiPtrfromintExpectedInteger, "ptrfromint expects an integer cdata or Lua number", .{ .lua_type = vm.typeOf(INIT) }),
        };

        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.ptrfromint", .{});
        @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = @ptrFromInt(addr);

        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Pointer -> integer address: ffi.intfromptr(int_ctype, ptr_value).
    // ptr_value: nil, lightuserdata, or pointer/null/func cdata.
    pub fn intfromptr(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiIntfromptrMissingArgs, "intfromptr expects an integer CType and a pointer value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiIntfromptrCtypeExpectedCType, "intfromptr first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.intfromptr", .{})).*;
        if (ct.inner != .int) log.lua.err(vm, error.FfiIntfromptrNotIntegerType, "intfromptr destination must be an integer type", .{ .type = @tagName(ct.inner) });

        const size = ct.sizeOf();
        const alignment = ct.alignOf();
        if (size == 0) log.lua.err(vm, error.FfiIntfromptrZeroSize, "cannot intfromptr to type with zero size", .{});

        const addr: usize = switch (vm.typeOf(INIT)) {
            .nil => 0,
            .light_userdata => @intFromPtr(vm.toPointer(INIT)),
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| blk: {
                const p: ?*anyopaque = switch (src_cd.ctype.inner) {
                    .pointer, .null => @as(*const ?*anyopaque, @ptrCast(@alignCast(src_cd.value))).*,
                    .func => @ptrCast(@constCast(src_cd.value)),
                    else => log.lua.err(vm, error.FfiIntfromptrExpectedPointer, "intfromptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .type = @tagName(src_cd.ctype.inner) }),
                };
                break :blk if (p) |ptr| @intFromPtr(ptr) else 0;
            } else log.lua.err(vm, error.FfiIntfromptrExpectedPointer, "intfromptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .lua_type = vm.typeOf(INIT) }),
            else => log.lua.err(vm, error.FfiIntfromptrExpectedPointer, "intfromptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .lua_type = vm.typeOf(INIT) }),
        };

        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.intfromptr", .{});
        @memset(mem, 0);
        const n: i64 = @intCast(addr);
        if (size >= 8) {
            std.mem.writeInt(i64, mem[0..8], n, .native);
        } else if (size >= 4) {
            std.mem.writeInt(i32, mem[0..4], @truncate(n), .native);
        } else if (size >= 2) {
            std.mem.writeInt(i16, mem[0..2], @truncate(n), .native);
        } else mem[0] = @as(u8, @truncate(@as(u64, @bitCast(n))));

        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Same-size bit-level reinterpretation: ffi.bitcast(dst_ctype, src_cdata).
    pub fn bitcast(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiBitcastMissingArgs, "bitcast expects a CType and a cdata", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiBitcastCtypeExpectedCType, "bitcast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
        if (!CData.is(vm, INIT)) log.lua.err(vm, error.FfiBitcastExpectedCData, "bitcast second argument should be a CData userdata", .{ .lua_type = vm.typeOf(INIT) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.bitcast", .{})).*;
        const src_cd = vm.toUserdata(CData, INIT) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.bitcast", .{});

        const size = ct.sizeOf();
        const src_size = src_cd.ctype.sizeOf();
        if (size == 0) log.lua.err(vm, error.FfiBitcastZeroSize, "cannot bitcast to type with zero size", .{});
        if (size != src_size) log.lua.err(vm, error.FfiBitcastSizeMismatch, "bitcast requires equal sizes", .{ .dst_size = size, .src_size = src_size });

        const mem = allocAligned(self.arena, ct.alignOf(), size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.bitcast", .{});
        const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
        @memcpy(mem[0..size], src_bytes[0..size]);

        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Pointer reinterpretation: ffi.ptrcast(ptr_ctype, value).
    // value: nil, lightuserdata, pointer/array/struct/scalar/func cdata.
    pub fn ptrcast(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiPtrcastMissingArgs, "ptrcast expects a pointer CType and a value", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiPtrcastCtypeExpectedCType, "ptrcast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.ptrcast", .{})).*;
        if (ct.inner != .pointer and ct.inner != .null) {
            log.lua.err(vm, error.FfiPtrcastNotPointerType, "ptrcast destination must be a pointer type", .{ .type = @tagName(ct.inner) });
        }

        const alignment = ct.alignOf();
        const size = ct.sizeOf();
        if (size == 0) log.lua.err(vm, error.FfiPtrcastZeroSize, "cannot ptrcast to type with zero size", .{});

        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.ptrcast", .{});
        @memset(mem, 0);

        switch (vm.typeOf(INIT)) {
            .nil => {
                @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = null;
            },
            .light_userdata => {
                @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = @ptrCast(@constCast(vm.toPointer(INIT)));
            },
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
                const p = switch (src_cd.ctype.inner) {
                    .pointer, .null, .func => @as(*const ?*anyopaque, @ptrCast(@alignCast(src_cd.value))).*,
                    .array, .vector, .@"struct", .@"union" => @as(*anyopaque, @ptrCast(@constCast(src_cd.value))),
                    .int, .float, .bool, .@"enum" => @as(*anyopaque, @ptrCast(@constCast(src_cd.value))),
                    else => null,
                };
                @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = p;
            } else if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
            .number => {
                // Allow integer address -> pointer (common after pointer arithmetic).
                const n = vm.toInteger(INIT) catch |err| log.fatal(err, "Occured when reading number for ffi.ptrcast", .{});
                @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = @ptrFromInt(@as(usize, @intCast(n)));

            },
            else => if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
        }

        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    // Create a C callback (libffi closure) from a Lua function.
    // Replaces the LuaJIT pattern of ffi.cast(fn_type, lua_fn).
    //
    // The function type must be fixed-arity; variadic C signatures are
    // rejected.  The returned cdata is a function pointer that, when called
    // from C, enters callLuaCallback to marshal args into Lua and write
    // the return value back.
    // ffi.callback(fn_or_fnptr_ctype, lua_function)
    pub fn callback(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiCallbackMissingArgs, "callback expects a function CType and a Lua function", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiCallbackCtypeExpectedCType, "callback first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
        if (vm.typeOf(INIT) != .function) log.lua.err(vm, error.FfiCallbackExpectedFunction, "callback second argument should be a Lua function", .{ .lua_type = vm.typeOf(INIT) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.callback", .{})).*;

        const func_ct = switch (ct.inner) {
            .func => ct,
            .pointer => |p| if (p.item.inner == .func) p.item else null,
            else => null,
        } orelse log.lua.err(vm, error.FfiCallbackNotFunctionType, "callback requires a function or function-pointer type", .{});

        const cb = self.createCallback(vm, func_ct, INIT) catch |err| log.fatal(err, "failed to create FFI callback", .{});

        var cd: CData = undefined;
        if (ct.inner == .pointer) {
            const ptr_storage = self.arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating memory for ffi.callback", .{});
            ptr_storage.* = cb.code;
            cd.init(ct, @ptrCast(ptr_storage));
        } else cd.init(ct, cb.code);
        cd.push(vm);
        return 1;
    }


    pub fn sizeof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiSizeofMissingArg, "sizeof expects a CType or CData argument", .{});

        const size: usize = switch (vm.typeOf(ARG)) {
            .userdata => blk: {
                if (CData.is(vm, ARG)) {
                    const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.sizeof", .{});
                    break :blk cd.ctype.sizeOf();
                } else if (CType.is(vm, ARG)) {
                    const ct = (vm.toUserdata(*CType, ARG) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.sizeof", .{})).*;
                    break :blk ct.sizeOf();
                }
                log.lua.err(vm, error.FfiSizeofBadArg, "sizeof expects a CType or CData userdata", .{ .lua_type = vm.typeOf(ARG) });
            },
            else => log.lua.err(vm, error.FfiSizeofBadArg, "sizeof expects a CType or CData userdata", .{ .lua_type = vm.typeOf(ARG) }),
        };

        vm.pushInteger(@intCast(size));
        return 1;
    }

    pub fn alignof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiAlignofMissingArg, "alignof expects a CType argument", .{});
        if (!CType.is(vm, ARG)) log.lua.err(vm, error.FfiAlignofBadArg, "alignof expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

        const ct = (vm.toUserdata(*CType, ARG) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.alignof", .{})).*;

        const alignment = ct.alignOf().toByteUnits();

        vm.pushInteger(@intCast(alignment));
        return 1;
    }

    pub fn offsetof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CT = 1;
        const FIELD = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiOffsetofMissingArgs, "offsetof expects a CType and a field name", .{});
        if (vm.typeOf(FIELD) != .string) log.lua.err(vm, error.FfiOffsetofFieldExpectedString, "offsetof field name must be a string", .{ .lua_type = vm.typeOf(FIELD) });
        if (!CType.is(vm, CT)) log.lua.err(vm, error.FfiOffsetofBadArg, "offsetof expects a CType userdata", .{ .lua_type = vm.typeOf(CT) });

        const ct = (vm.toUserdata(*CType, CT) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.offsetof", .{})).*;
        const name = vm.toString(FIELD) catch |err| log.fatal(err, "Occured when reading field name for ffi.offsetof", .{});

        const record: CType.Record = switch (ct.inner) {
            .@"struct", .@"union" => |r| r,
            else => log.lua.err(vm, error.FfiOffsetofNotRecord, "offsetof only allowed for struct or union types", .{ .type = @tagName(ct.inner) }),
        };

        if (findFieldInRecord(record, name, 0)) |found| {
            vm.pushInteger(@intCast(found.offset));
            return 1;
        }
        log.lua.err(vm, error.FfiOffsetofFieldNotFound, "unknown field for offsetof", .{ .name = name });
    }

    pub fn typeof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiTypeofMissingArg, "typeof expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiTypeofBadArg, "typeof expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.typeof", .{});
        cd.ctype.push(vm);
        return 1;
    }

    // Return a Lua table describing a CType (kind/size/align + kind-specific fields).
    // Accepts CType only; use ffi.typeof(cdata) first if you have CData.
    pub fn typeinfo(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiTypeinfoMissingArg, "typeinfo expects a CType argument", .{});
        if (!CType.is(vm, ARG)) log.lua.err(vm, error.FfiTypeinfoBadArg, "typeinfo expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

        const ct = (vm.toUserdata(*CType, ARG) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.typeinfo", .{})).*;

        vm.newTable();

        const kind_str: []const u8 = switch (ct.inner) {
            .void => "void",
            .bool => "bool",
            .null => "null",
            .int => "int",
            .float => "float",
            .func => "function",
            .pointer => "pointer",
            .array => "array",
            .vector => "vector",
            .@"struct" => "struct",
            .@"union" => "union",
            .@"enum" => "enum",
        };
        _ = vm.pushString(kind_str);
        vm.setField(-2, "kind");

        vm.pushInteger(@intCast(ct.sizeOf()));
        vm.setField(-2, "size");

        vm.pushInteger(@intCast(ct.alignOf().toByteUnits()));
        vm.setField(-2, "align");

        switch (ct.inner) {
            .int => |i| {
                const name: []const u8 = switch (i) {
                    .char => "char",
                    .schar => "signed char",
                    .uchar => "unsigned char",
                    .short => "short",
                    .ushort => "unsigned short",
                    .int => "int",
                    .uint => "unsigned int",
                    .long => "long",
                    .ulong => "unsigned long",
                    .long_long => "long long",
                    .ulong_long => "unsigned long long",
                    .int24 => "int24",
                    .uint24 => "uint24",
                    .int128 => "__int128",
                    .uint128 => "unsigned __int128",
                };
                _ = vm.pushString(name);
                vm.setField(-2, "int_kind");
            },
            .float => |f| {
                const name: []const u8 = switch (f) {
                    .float => "float",
                    .double => "double",
                    .long_double => "long double",
                    else => "float",
                };
                _ = vm.pushString(name);
                vm.setField(-2, "float_kind");
            },
            .pointer => |p| {
                p.item.push(vm);
                vm.setField(-2, "element");
                vm.pushBoolean(p.attr.is_const);
                vm.setField(-2, "is_const");
                vm.pushBoolean(p.attr.is_volatile);
                vm.setField(-2, "is_volatile");
            },
            .array => |a| {
                a.item.push(vm);
                vm.setField(-2, "element");
                vm.pushInteger(@intCast(a.len));
                vm.setField(-2, "length");
            },
            .vector => |v| {
                v.item.push(vm);
                vm.setField(-2, "element");
                vm.pushInteger(@intCast(v.len));
                vm.setField(-2, "length");
            },
            .@"struct", .@"union" => |rec| {
                vm.createTable(@intCast(rec.fields.len), 0);
                for (rec.fields, 0..) |field, i| {
                    vm.newTable();
                    _ = vm.pushString(field.name);
                    vm.setField(-2, "name");
                    field.type.push(vm);
                    vm.setField(-2, "type");
                    vm.pushInteger(@intCast(field.offset));
                    vm.setField(-2, "offset");
                    if (field.bit_width) |bw| {
                        vm.pushInteger(@intCast(bw));
                        vm.setField(-2, "bit_width");
                    }
                    // Expose offset_bits when non-zero (bitfields).
                    if (field.offset_bits != 0) {
                        vm.pushInteger(@intCast(field.offset_bits));
                        vm.setField(-2, "offset_bits");
                    }
                    vm.setIndexRaw(-2, @intCast(i + 1));
                }
                vm.setField(-2, "fields");

                if (rec.has_flexible_array) {
                    vm.pushBoolean(true);
                    vm.setField(-2, "has_flexible_array");
                }
            },
            .@"enum" => |e| {
                e.tag.push(vm);
                vm.setField(-2, "tag");

                vm.createTable(@intCast(e.fields.len), 0);
                for (e.fields, 0..) |f, i| {
                    vm.newTable();
                    _ = vm.pushString(f.name);
                    vm.setField(-2, "name");
                    vm.pushInteger(f.value);
                    vm.setField(-2, "value");
                    vm.setIndexRaw(-2, @intCast(i + 1));
                }
                vm.setField(-2, "enumerators");
            },
            .func => |f| {
                f.return_type.push(vm);
                vm.setField(-2, "return_type");

                vm.createTable(@intCast(f.params.len), 0);
                for (f.params, 0..) |param, i| {
                    param.type.push(vm);
                    vm.setIndexRaw(-2, @intCast(i + 1));
                }
                vm.setField(-2, "params");

                vm.pushBoolean(f.is_variadic);
                vm.setField(-2, "is_variadic");
            },
            .void, .bool, .null => {},
        }

        return 1;
    }

    pub fn metatype(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CT = 1;
        const MT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiMetatypeMissingArgs, "metatype expects a CType and a metatable", .{});
        if (!CType.is(vm, CT)) log.lua.err(vm, error.FfiMetatypeCtExpectedCType, "metatype first argument must be a CType", .{ .lua_type = vm.typeOf(CT) });
        if (vm.typeOf(MT) != .table) log.lua.err(vm, error.FfiMetatypeMtExpectedTable, "metatype second argument must be a table", .{ .lua_type = vm.typeOf(MT) });

        const ct = (vm.toUserdata(*CType, CT) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.metatype", .{})).*;

        switch (ct.inner) {
            .@"struct", .@"union", .vector, .array, .int, .float, .bool, .@"enum" => {},
            else => log.lua.err(vm, error.FfiMetatypeInvalidType, "metatype only allowed for struct, union, vector, array, integer, float, bool or enum types", .{ .type = @tagName(ct.inner) }),
        }

        if (ct.metatable_ref != 0 and ct.metatable_ref != zlua.no_ref) {
            log.lua.err(vm, error.FfiMetatypeAlreadySet, "metatype association is permanent and cannot be changed", .{});
        }

        vm.pushValue(MT);
        const r = vm.ref(zlua.registry_index);
        if (r == zlua.ref_nil or r == zlua.no_ref) log.fatal(error.FfiMetatypeRefFailed, "failed to ref metatable for ffi.metatype", .{});
        ct.metatable_ref = r;

        ct.push(vm);
        return 1;
    }

    pub fn get(self: @This(), vm: *zlua.Lua) i32 {
        const CDATA = 1;
        const KEY = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiGetMissingArgs, "ffi.get expects a CData and a key (integer or string)", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiGetCdataExpectedCData, "ffi.get first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.get", .{});

        switch (vm.typeOf(KEY)) {
            .number => {
                // Integer indexing only for arrays/vectors; pointers use ffi.deref.
                switch (cd.ctype.inner) {
                    .array, .vector => {},
                    .pointer => log.lua.err(vm, error.FfiGetPointerUseDeref, "ffi.get does not index pointers; use ffi.deref (and pointer arithmetic) instead", .{ .type = @tagName(cd.ctype.inner) }),
                    else => log.lua.err(vm, error.FfiCdataItemNotIndexable, "cdata is not an array or vector", .{ .type = @tagName(cd.ctype.inner) }),
                }
                const index = vm.toInteger(KEY) catch |err| log.fatal(err, "Occured when reading index for ffi.get", .{});
                const child = self.cdataItem(vm, cd, index);
                child.push(vm);
                return 1;
            },
            .string => {
                const name = vm.toString(KEY) catch |err| log.fatal(err, "Occured when reading field name for ffi.get", .{});
                if (self.tryCdataField(cd, name)) |child| {
                    child.push(vm);
                    return 1;
                }
                switch (fieldAccessKind(cd)) {
                    .record => log.lua.err(vm, error.FfiGetFieldNotFound, "unknown field on cdata", .{ .name = name }),
                    .not_record => log.lua.err(vm, error.FfiGetFieldNotRecord, "ffi.get field access only on struct/union", .{ .type = @tagName(cd.ctype.inner) }),
                }
            },
            else => log.lua.err(vm, error.FfiGetKeyExpectedNumberOrString, "ffi.get key must be integer or string", .{ .lua_type = vm.typeOf(KEY) }),
        }
    }

    pub fn deref(self: @This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiDerefMissingArg, "ffi.deref expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiDerefBadArg, "ffi.deref expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.deref", .{});
        // Only pointers may be dereferenced; arrays/vectors use integer ffi.get.
        if (cd.ctype.inner != .pointer) {
            log.lua.err(vm, error.FfiDerefNotPointer, "ffi.deref expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) });
        }
        const child = self.cdataItem(vm, cd, 0);
        child.push(vm);
        return 1;
    }

    pub fn unwrap(self: @This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiUnwrapMissingArg, "ffi.unwrap expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiUnwrapBadArg, "ffi.unwrap expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.unwrap", .{});
        cd.unwrap(self.arena, vm);
        return 1;
    }

    pub fn set(self: @This(), vm: *zlua.Lua) i32 {
        const CDATA = 1;
        const VALUE = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiSetMissingArgs, "ffi.set expects a CData and a value", .{});
        if (vm.getTop() > 2) log.lua.err(vm, error.FfiSetMissingArgs, "ffi.set accepts at most one value (use a table for aggregates)", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiSetBadArg, "ffi.set first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.set", .{});

        if (vm.typeOf(VALUE) == .table) {
            switch (cd.ctype.inner) {
                .array => |arr| self.initArrayFromTable(vm, cd, VALUE, arr.len),
                .vector => |vec| self.initArrayFromTable(vm, cd, VALUE, vec.len),
                .@"struct", .@"union" => |rec| self.initRecordFromTable(vm, cd, VALUE, rec),
                else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "table initializer only supported for array, vector, struct or union cdata", .{ .type = @tagName(cd.ctype.inner) }),
            }
        } else cd.set(vm, VALUE);
        return 0;
    }

    // Fill aggregate (array/vector/struct/union) cdata with a scalar byte value.
    pub fn splat(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const VALUE = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiSplatMissingArgs, "ffi.splat expects a CData and a scalar value", .{});
        if (vm.getTop() > 2) log.lua.err(vm, error.FfiSplatMissingArgs, "ffi.splat accepts at most one scalar value", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiSplatBadArg, "ffi.splat first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.splat", .{});

        switch (cd.ctype.inner) {
            .@"struct", .@"union", .array, .vector => {},
            else => log.lua.err(vm, error.FfiSplatUnsupportedFfiType, "ffi.splat only supports array, vector, struct or union cdata", .{ .type = @tagName(cd.ctype.inner) }),
        }

        if (vm.typeOf(VALUE) != .number) {
            log.lua.err(vm, error.FfiSplatBadArg, "ffi.splat second argument expects a number (byte value)", .{ .lua_type = vm.typeOf(VALUE) });
        }
        const n = vm.toNumber(VALUE) catch |err| log.fatal(err, "Expected number value for ffi.splat", .{});
        const byte: u8 = @truncate(@as(u64, @bitCast(@as(i64, @intFromFloat(n)))));
        const ptr: [*]u8 = @ptrCast(@constCast(cd.value));
        const sz = cd.ctype.sizeOf();
        @memset(ptr[0..sz], byte);
        return 0;
    }

    // True if param (Lua string) applies for the target ABI (LuaJIT-compatible set).
    pub fn abi(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiAbiMissingArg, "ffi.abi expects a string parameter", .{});
        // Require an actual string; do not coerce numbers/bools via toString.
        if (vm.typeOf(1) != .string) log.lua.err(vm, error.FfiAbiBadArg, "ffi.abi expects a string parameter", .{ .lua_type = vm.typeOf(1) });
        const param = vm.toString(1) catch |err| log.lua.err(vm, error.FfiAbiBadArg, "ffi.abi expects a string parameter", .{ .err = @errorName(err) });

        // softfp/hardfp/fpu: approximate via target float ABI. Desktop arches default hardfp+fpu.
        const abi_name = @tagName(builtin.abi);
        const is_soft_float = std.mem.indexOf(u8, abi_name, "soft") != null or std.mem.eql(u8, abi_name, "gnueabi") or std.mem.eql(u8, abi_name, "musleabi") or std.mem.eql(u8, abi_name, "eabi");

        const result: bool = if (std.mem.eql(u8, param, "32bit"))
            @sizeOf(usize) == 4
        else if (std.mem.eql(u8, param, "64bit"))
            @sizeOf(usize) == 8
        else if (std.mem.eql(u8, param, "le"))
            builtin.cpu.arch.endian() == .little
        else if (std.mem.eql(u8, param, "be"))
            builtin.cpu.arch.endian() == .big
        else if (std.mem.eql(u8, param, "fpu"))
            !is_soft_float
        else if (std.mem.eql(u8, param, "softfp"))
            is_soft_float
        else if (std.mem.eql(u8, param, "hardfp"))
            !is_soft_float
        else if (std.mem.eql(u8, param, "eabi"))
            // EABI is the default on modern ARM Linux targets.
            (builtin.cpu.arch.isArm() or builtin.cpu.arch.isThumb()) and builtin.os.tag == .linux
        else if (std.mem.eql(u8, param, "win"))
            builtin.os.tag == .windows
        else
            false;

        vm.pushBoolean(result);
        return 1;
    }

    pub fn addressof(self: *@This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiAddressofMissingArg, "addressof expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiAddressofBadArg, "addressof expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.addressof", .{});

        const pointee_src: *CType = switch (cd.ctype.inner) {
            .array => |a| a.item,
            else => cd.ctype,
        };
        // Share the pointee (not owned). Pointees live in defs/arena and are
        // freed after orphan_ctypes in Ffi.deinit; pointer node must not release them.
        const ptr_ct = self.gpa.create(CType) catch |err| log.fatal(err, "Occured when creating pointer CType for ffi.addressof", .{});
        ptr_ct.* = .{
            .gpa = self.gpa,
            .ref_count = 1,
            .inner = .{
                .pointer = .{
                    .item = pointee_src,
                    .attr = .{ .is_const = false, .is_volatile = false },
                    .owned = false,
                },
            },
            .ffi_type = null,
        };

        const ptr_storage = self.arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating pointer storage for ffi.addressof", .{});
        ptr_storage.* = @ptrCast(@constCast(cd.value));

        // Lifetime owned by Ffi.orphan_ctypes until Ffi.deinit (after lua_close).
        self.orphan_ctypes.append(self.gpa, ptr_ct) catch |err| log.fatal(err, "orphan_ctypes append failed", .{});

        var result: CData = undefined;
        result.init(ptr_ct, @ptrCast(ptr_storage));
        result.push(vm);
        return 1;
    }

    // Returns true if obj is a CType userdata.
    pub fn isctype(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 1) {
            vm.pushBoolean(false);
            return 1;
        }
        vm.pushBoolean(CType.is(vm, 1));
        return 1;
    }

    // Returns true if obj is a CData userdata.
    pub fn iscdata(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 1) {
            vm.pushBoolean(false);
            return 1;
        }
        vm.pushBoolean(CData.is(vm, 1));
        return 1;
    }

    // CType.__eq: equal when both refer to the same internal type node (pointer identity).
    // Shared refcounted nodes make typeof results and derived views compare equal.
    fn ctypeEq(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const A = 1;
        const B = 2;
        if (vm.getTop() < 2 or !CType.is(vm, A) or !CType.is(vm, B)) {
            vm.pushBoolean(false);
            return 1;
        }
        const a = (vm.toUserdata(*CType, A) catch |err| log.fatal(err, "Occured when getting CType userdata for CType.__eq", .{})).*;
        const b = (vm.toUserdata(*CType, B) catch |err| log.fatal(err, "Occured when getting CType userdata for CType.__eq", .{})).*;
        vm.pushBoolean(a == b);
        return 1;
    }
};
