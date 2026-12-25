//! Scalar casts, pointer casts, and int64/uint64 arithmetic for mana FFI.

const std = @import("std");
const builtin = @import("builtin");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const report = @import("report");
const build = @import("build");

const errno_mod = @import("errno.zig");
const aro_util = @import("aro_util.zig");
const types = @import("types.zig");
const namespace_mod = @import("namespace.zig");

const errnoSave = errno_mod.errnoSave;
const errnoRestore = errno_mod.errnoRestore;
const errnoSnapshotFromLibc = errno_mod.errnoSnapshotFromLibc;
const errnoPublishSnapshot = errno_mod.errnoPublishSnapshot;
const allocAligned = errno_mod.allocAligned;
const getLastErrno = errno_mod.getLastErrno;
const setLastErrno = errno_mod.setLastErrno;
const errnoLocation = errno_mod.errnoLocation;

const VaListStorage = aro_util.VaListStorage;
const isVaListTypeName = aro_util.isVaListTypeName;
const normalizeCTypeString = aro_util.normalizeCTypeString;
const isSimpleTypeIdentifier = aro_util.isSimpleTypeIdentifier;
const aroRecordTagName = aro_util.aroRecordTagName;
const configureAroCompilation = aro_util.configureAroCompilation;
const mapAroBitInt = aro_util.mapAroBitInt;
const aroPointerBitWidth = aro_util.aroPointerBitWidth;
const isSystemVaListTagRecord = aro_util.isSystemVaListTagRecord;

const Storage = types.Storage;
const CType = types.CType;
const CData = types.CData;
const cFromLua = types.cFromLua;
const luaFromC = types.luaFromC;
const writeReturnToC = types.writeReturnToC;
const pushFfiTable = types.pushFfiTable;
const userdataMetatableIs = types.userdataMetatableIs;
const tryCastScalarCData = types.tryCastScalarCData;
const storeInt = types.storeInt;
const inferVarargTypeAndValue = types.inferVarargTypeAndValue;
const readCDataInteger = types.readCDataInteger;

const CNamespace = namespace_mod.CNamespace;
const suggestSimilarNames = namespace_mod.suggestSimilarNames;
const extractTypeNeedle = namespace_mod.extractTypeNeedle;
const incompleteArrayDeclarator = namespace_mod.incompleteArrayDeclarator;

pub fn intCast(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiIntcastMissingArgs, "int_cast expects a CType and a value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiIntcastCtypeExpectedCType, "int_cast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.int_cast", .{})).*;
    switch (ct.inner) {
        .int, .bool => {},
        else => report.lua.err(vm, error.FfiIntcastNotIntegerType, "int_cast destination must be an integer or bool type", .{ .type = @tagName(ct.inner) }),
    }

    // value: Lua number, Lua boolean, or scalar int/bool CData (no enum CData).
    switch (vm.typeOf(INIT)) {
        .number, .boolean => {},
        .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
            switch (src_cd.ctype.inner) {
                .int, .bool => {},
                else => report.lua.err(vm, error.FfiIntcastExpectedIntOrBool, "int_cast expects a Lua number, boolean, or int/bool CData (not enum)", .{ .type = @tagName(src_cd.ctype.inner) }),
            }
        } else report.lua.err(vm, error.FfiIntcastExpectedIntOrBool, "int_cast expects a Lua number, boolean, or int/bool CData", .{ .lua_type = vm.typeOf(INIT) }),
        else => report.lua.err(vm, error.FfiIntcastExpectedIntOrBool, "int_cast expects a Lua number, boolean, or int/bool CData", .{ .lua_type = vm.typeOf(INIT) }),
    }
    return self.pushScalarConverted(vm, ct);
}

// Construct enum cdata from integer: ffi.enum_from_int(enum_ctype, int_value).
// value must be scalar int/bool CData (not Lua number/boolean, not enum CData).
pub fn enumFromInt(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiEnumfromintMissingArgs, "enum_from_int expects an enum CType and an integer value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiEnumfromintCtypeExpectedCType, "enum_from_int first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.enum_from_int", .{})).*;
    if (ct.inner != .@"enum") report.lua.err(vm, error.FfiEnumfromintNotEnumType, "enum_from_int destination must be an enum type", .{ .type = @tagName(ct.inner) });

    // value: scalar int/bool CData only.
    if (!CData.is(vm, INIT)) report.lua.err(vm, error.FfiEnumfromintExpectedIntOrBoolCData, "enum_from_int expects int/bool CData (not a Lua number or boolean)", .{ .lua_type = vm.typeOf(INIT) });
    const src_cd = vm.toUserdata(CData, INIT) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.enum_from_int", .{});
    switch (src_cd.ctype.inner) {
        .int, .bool => {},
        else => report.lua.err(vm, error.FfiEnumfromintExpectedIntOrBoolCData, "enum_from_int expects int/bool CData (not enum CData)", .{ .type = @tagName(src_cd.ctype.inner) }),
    }
    return self.pushScalarConverted(vm, ct);
}

// Extract integer tag from enum cdata: ffi.int_from_enum(enum_cdata).
pub fn intFromEnum(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiIntfromenumMissingArgs, "int_from_enum expects an enum cdata", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiIntfromenumExpectedCData, "int_from_enum expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const src_cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.int_from_enum", .{});
    const tag_ct: *CType = switch (src_cd.ctype.inner) {
        .@"enum" => |e| e.tag,
        else => report.lua.err(vm, error.FfiIntfromenumNotEnum, "int_from_enum expects an enum cdata", .{ .type = @tagName(src_cd.ctype.inner) }),
    };

    const alignment = tag_ct.alignOf();
    const size = tag_ct.sizeOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for ffi.int_from_enum", .{});
    const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
    @memcpy(mem[0..size], src_bytes[0..size]);

    var cd: CData = undefined;
    cd.init(tag_ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// Floating-point conversion: ffi.float_cast(dst_ctype, value) - Lua number or scalar float CData.
pub fn floatCast(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiFloatcastMissingArgs, "float_cast expects a CType and a value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiFloatcastCtypeExpectedCType, "float_cast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.float_cast", .{})).*;
    if (ct.inner != .float) report.lua.err(vm, error.FfiFloatcastNotFloatType, "float_cast destination must be a float type", .{ .type = @tagName(ct.inner) });

    // value: Lua number or scalar float CData only (no int/bool/enum CData).
    switch (vm.typeOf(INIT)) {
        .number => {},
        .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
            if (src_cd.ctype.inner != .float) report.lua.err(vm, error.FfiFloatcastExpectedFloat, "float_cast expects a Lua number or float CData", .{ .type = @tagName(src_cd.ctype.inner) });
        } else report.lua.err(vm, error.FfiFloatcastExpectedFloat, "float_cast expects a Lua number or float CData", .{ .lua_type = vm.typeOf(INIT) }),
        else => report.lua.err(vm, error.FfiFloatcastExpectedFloat, "float_cast expects a Lua number or float CData", .{ .lua_type = vm.typeOf(INIT) }),
    }
    return self.pushScalarConverted(vm, ct);
}

// Float -> integer: ffi.int_from_float(int_ctype, value) - scalar float CData only.
pub fn intFromFloat(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiIntfromfloatMissingArgs, "int_from_float expects an integer CType and a float value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiIntfromfloatCtypeExpectedCType, "int_from_float first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.int_from_float", .{})).*;
    switch (ct.inner) {
        .int, .bool => {},
        else => report.lua.err(vm, error.FfiIntfromfloatNotIntegerType, "int_from_float destination must be an integer or bool type", .{ .type = @tagName(ct.inner) }),
    }

    // Source must be float CData (Lua numbers are rejected).
    if (!CData.is(vm, INIT)) report.lua.err(vm, error.FfiIntfromfloatExpectedFloat, "int_from_float expects a float CData (not a Lua number)", .{ .lua_type = vm.typeOf(INIT) });
    const src_cd = vm.toUserdata(CData, INIT) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.int_from_float", .{});
    if (src_cd.ctype.inner != .float) report.lua.err(vm, error.FfiIntfromfloatExpectedFloat, "int_from_float expects a float CData", .{ .type = @tagName(src_cd.ctype.inner) });
    return self.pushScalarConverted(vm, ct);
}

// Integer -> float: ffi.float_from_int(float_ctype, value) - scalar int/bool CData only.
pub fn floatFromInt(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiFloatfromintMissingArgs, "float_from_int expects a float CType and an integer value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiFloatfromintCtypeExpectedCType, "float_from_int first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.float_from_int", .{})).*;
    if (ct.inner != .float) report.lua.err(vm, error.FfiFloatfromintNotFloatType, "float_from_int destination must be a float type", .{ .type = @tagName(ct.inner) });

    // value: scalar int/bool CData only (not Lua number/boolean, not enum CData).
    if (!CData.is(vm, INIT)) report.lua.err(vm, error.FfiFloatfromintExpectedInteger, "float_from_int expects int/bool CData (not a Lua number or boolean)", .{ .lua_type = vm.typeOf(INIT) });
    const src_cd = vm.toUserdata(CData, INIT) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.float_from_int", .{});
    switch (src_cd.ctype.inner) {
        .int, .bool => {},
        else => report.lua.err(vm, error.FfiFloatfromintExpectedInteger, "float_from_int expects int/bool CData (not enum CData)", .{ .type = @tagName(src_cd.ctype.inner) }),
    }
    return self.pushScalarConverted(vm, ct);
}

// Integer address -> pointer: ffi.ptr_from_int(ptr_ctype, int_value).
// value must be integer CData (not Lua number, not enum CData).
pub fn ptrFromInt(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrfromintMissingArgs, "ptr_from_int expects a pointer CType and an integer value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiPtrfromintCtypeExpectedCType, "ptr_from_int first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.ptr_from_int", .{})).*;
    if (ct.inner != .pointer and ct.inner != .null) report.lua.err(vm, error.FfiPtrfromintNotPointerType, "ptr_from_int destination must be a pointer type", .{ .type = @tagName(ct.inner) });

    const size = ct.sizeOf();
    const alignment = ct.alignOf();
    if (size == 0) report.fatal(error.FfiPtrfromintZeroSize, "cannot ptr_from_int to type with zero size", .{});

    // value: integer CData only.
    if (!CData.is(vm, INIT)) report.lua.err(vm, error.FfiPtrfromintExpectedInteger, "ptr_from_int expects an integer CData (not a Lua number)", .{ .lua_type = vm.typeOf(INIT) });
    const src_cd = vm.toUserdata(CData, INIT) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.ptr_from_int", .{});
    const addr: usize = switch (src_cd.ctype.inner) {
        .int => |si| blk: {
            const n = readCDataInteger(src_cd, si) catch |err| report.fatal(err, "Occured when reading integer cdata for ffi.ptr_from_int", .{});
            break :blk @as(usize, @intCast(n));
        },
        else => report.lua.err(vm, error.FfiPtrfromintExpectedInteger, "ptr_from_int expects an integer CData (not enum CData)", .{ .type = @tagName(src_cd.ctype.inner) }),
    };

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for ffi.ptr_from_int", .{});
    @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = @ptrFromInt(addr);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// Pointer -> integer address: ffi.int_from_ptr(int_ctype, ptr_value).
// ptr_value: nil, lightuserdata, or pointer/null/func cdata.
pub fn intFromPtr(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiIntfromptrMissingArgs, "int_from_ptr expects an integer CType and a pointer value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiIntfromptrCtypeExpectedCType, "int_from_ptr first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.int_from_ptr", .{})).*;
    if (ct.inner != .int) report.lua.err(vm, error.FfiIntfromptrNotIntegerType, "int_from_ptr destination must be an integer type", .{ .type = @tagName(ct.inner) });

    const size = ct.sizeOf();
    const alignment = ct.alignOf();
    if (size == 0) report.fatal(error.FfiIntfromptrZeroSize, "cannot int_from_ptr to type with zero size", .{});

    const addr: usize = switch (vm.typeOf(INIT)) {
        .nil => 0,
        .light_userdata => @intFromPtr(vm.toPointer(INIT)),
        .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| blk: {
            const p: ?*anyopaque = switch (src_cd.ctype.inner) {
                .pointer, .null => @as(*align(1) const ?*anyopaque, @ptrCast(src_cd.value)).*,
                .func => @ptrCast(@constCast(src_cd.value)),
                else => report.lua.err(vm, error.FfiIntfromptrExpectedPointer, "int_from_ptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .type = @tagName(src_cd.ctype.inner) }),
            };
            break :blk if (p) |ptr| @intFromPtr(ptr) else 0;
        } else report.lua.err(vm, error.FfiIntfromptrExpectedPointer, "int_from_ptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .lua_type = vm.typeOf(INIT) }),
        else => report.lua.err(vm, error.FfiIntfromptrExpectedPointer, "int_from_ptr expects a pointer, null, or function cdata (or nil/lightuserdata)", .{ .lua_type = vm.typeOf(INIT) }),
    };

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for ffi.int_from_ptr", .{});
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

// Same-size bit-level reinterpretation: ffi.bit_cast(dst_ctype, src_cdata).
pub fn bitCast(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiBitcastMissingArgs, "bit_cast expects a CType and a cdata", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiBitcastCtypeExpectedCType, "bit_cast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (!CData.is(vm, INIT)) report.lua.err(vm, error.FfiBitcastExpectedCData, "bit_cast second argument should be a CData userdata", .{ .lua_type = vm.typeOf(INIT) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.bit_cast", .{})).*;
    const src_cd = vm.toUserdata(CData, INIT) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.bit_cast", .{});

    const size = ct.sizeOf();
    const src_size = src_cd.ctype.sizeOf();
    if (size == 0) report.lua.err(vm, error.FfiBitcastZeroSize, "cannot bit_cast to type with zero size", .{});
    if (size != src_size) report.lua.err(vm, error.FfiBitcastSizeMismatch, "bit_cast requires equal sizes", .{ .dst_size = size, .src_size = src_size });

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, ct.alignOf(), size) catch |err| report.fatal(err, "Occured when allocating memory for ffi.bit_cast", .{});
    const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
    @memcpy(mem[0..size], src_bytes[0..size]);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// Pointer reinterpretation: ffi.ptr_cast(ptr_ctype, value).
//
// Pure pointer-to-pointer (and null/func) reinterprets only.  Aggregates,
// scalars and integer addresses are rejected so each conversion stays a
// single named operation:
//   - ffi.address_of(cd)     for "pointer to this object"
//   - ffi.ptr_from_int(ct, n) for integer address -> pointer
//   - ffi.NULL              for a null void* (then ptr_cast if needed)
pub fn ptrCast(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrcastMissingArgs, "ptr_cast expects a pointer CType and a value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiPtrcastCtypeExpectedCType, "ptr_cast first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.ptr_cast", .{})).*;
    if (ct.inner != .pointer and ct.inner != .null) report.lua.err(vm, error.FfiPtrcastNotPointerType, "ptr_cast destination must be a pointer type", .{ .type = @tagName(ct.inner) });

    const alignment = ct.alignOf();
    const size = ct.sizeOf();
    if (size == 0) report.fatal(error.FfiPtrcastZeroSize, "cannot ptr_cast to type with zero size", .{});

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for ffi.ptr_cast", .{});
    @memset(mem, 0);

    switch (vm.typeOf(INIT)) {
        // nil is rejected: use the explicit ffi.NULL cdata instead.
        .light_userdata => @as(*align(1) ?*anyopaque, @ptrCast(mem.ptr)).* = @ptrCast(@constCast(vm.toPointer(INIT))),
        .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
            // Use align(1): source may be a view into a struct/array slot
            // that is not naturally pointer-aligned (e.g. flexible array of
            // pointers after an `int` field, or a 1-aligned char buffer
            // reinterpreted as a struct).  Matches CData.set pointer path.
            const p = switch (src_cd.ctype.inner) {
                .pointer, .null, .func => @as(*align(1) const ?*anyopaque, @ptrCast(src_cd.value)).*,
                // Aggregates and scalars must go through ffi.address_of /
                // ffi.ptr_from_int; ptr_cast is pointer-to-pointer only.
                else => report.lua.err(vm, error.FfiPtrcastUnsupportedSource, "ptr_cast source must be a pointer, null, or function cdata; use ffi.address_of for aggregates/scalars and ffi.ptr_from_int for integer addresses", .{ .type = @tagName(src_cd.ctype.inner) }),
            };
            @as(*align(1) ?*anyopaque, @ptrCast(mem.ptr)).* = p;
        } else report.lua.err(vm, error.FfiPtrcastUnsupportedSource, "ptr_cast source must be a pointer/null/func cdata or lightuserdata", .{ .lua_type = vm.typeOf(INIT) }),
        // Integer addresses go through ffi.ptr_from_int, not ptr_cast.
        else => report.lua.err(vm, error.FfiPtrcastUnsupportedSource, "ptr_cast source must be a pointer/null/func cdata or lightuserdata; use ffi.NULL for null, ffi.ptr_from_int for integer addresses, ffi.address_of for aggregates", .{ .lua_type = vm.typeOf(INIT) }),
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

pub fn ensureInt64CType(self: anytype) *CType {
    if (self.ct_int64) |ct| return ct;
    const ct = self.gpa.create(CType) catch |err| report.fatal(err, "alloc int64_t CType", .{});
    ct.* = .{
        .gpa = self.gpa,
        .inner = .{ .int = .long_long },
        .ffi_type = null,
        .metatable_ref = 0,
        .ref_count = 1,
    };
    self.orphan_ctypes.append(self.gpa, ct) catch |err| report.fatal(err, "orphan_ctypes append int64", .{});
    self.ct_int64 = ct;
    return ct;
}

pub fn ensureUint64CType(self: anytype) *CType {
    if (self.ct_uint64) |ct| return ct;
    const ct = self.gpa.create(CType) catch |err| report.fatal(err, "alloc uint64_t CType", .{});
    ct.* = .{
        .gpa = self.gpa,
        .inner = .{ .int = .ulong_long },
        .ffi_type = null,
        .metatable_ref = 0,
        .ref_count = 1,
    };
    self.orphan_ctypes.append(self.gpa, ct) catch |err| report.fatal(err, "orphan_ctypes append uint64", .{});
    self.ct_uint64 = ct;
    return ct;
}

// void CType used as the pointee of ffi.NULL (void *).

pub fn isSigned64Kind(i: aro.TypeStore.Type.Int) bool {
    return switch (i) {
        .long_long => true,
        .long => @sizeOf(c_long) == 8,
        else => false,
    };
}

// True when the integer kind is a 64-bit unsigned type.
pub fn isUnsigned64Kind(i: aro.TypeStore.Type.Int) bool {
    return switch (i) {
        .ulong_long => true,
        .ulong => @sizeOf(c_ulong) == 8,
        else => false,
    };
}

// Read operand as i64: only matching int64_t / long long cdata (no Lua numbers).
pub fn readI64Operand(vm: *zlua.Lua, index: i32) i64 {
    if (!CData.is(vm, index)) report.lua.err(vm, error.FfiInt64ExpectedInt64, "int64* expects int64_t / long long cdata", .{ .lua_type = vm.typeOf(index) });
    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "readI64Operand CData", .{});
    switch (cd.ctype.inner) {
        .int => |si| {
            if (!isSigned64Kind(si)) report.lua.err(vm, error.FfiInt64ExpectedInt64, "int64* expects int64_t / long long cdata", .{ .type = @tagName(si) });
            return readCDataInteger(cd, si) catch |err| report.fatal(err, "readI64Operand integer", .{});
        },
        else => report.lua.err(vm, error.FfiInt64ExpectedInt64, "int64* expects int64_t / long long cdata", .{ .type = @tagName(cd.ctype.inner) }),
    }
}

// Read operand as u64: only matching uint64_t / unsigned long long cdata
// (no Lua numbers).
pub fn readU64Operand(vm: *zlua.Lua, index: i32) u64 {
    if (!CData.is(vm, index)) report.lua.err(vm, error.FfiUint64ExpectedUint64, "uint64* expects uint64_t / unsigned long long cdata", .{ .lua_type = vm.typeOf(index) });
    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "readU64Operand CData", .{});
    switch (cd.ctype.inner) {
        .int => |si| {
            if (!isUnsigned64Kind(si)) report.lua.err(vm, error.FfiUint64ExpectedUint64, "uint64* expects uint64_t / unsigned long long cdata", .{ .type = @tagName(si) });
            const bits: i64 = readCDataInteger(cd, si) catch |err| report.fatal(err, "readU64Operand integer", .{});
            return @bitCast(bits);
        },
        else => report.lua.err(vm, error.FfiUint64ExpectedUint64, "uint64* expects uint64_t / unsigned long long cdata", .{ .type = @tagName(cd.ctype.inner) }),
    }
}

pub fn pushI64Result(self: anytype, vm: *zlua.Lua, value: i64) i32 {
    const ct = self.ensureInt64CType();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, .@"8", 8) catch |err| report.fatal(err, "alloc int64 result", .{});
    std.mem.writeInt(i64, mem[0..8], value, .native);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

pub fn pushU64Result(self: anytype, vm: *zlua.Lua, value: u64) i32 {
    const ct = self.ensureUint64CType();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, .@"8", 8) catch |err| report.fatal(err, "alloc uint64 result", .{});
    std.mem.writeInt(u64, mem[0..8], value, .native);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// ---- signed family ----

pub fn int64Add(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_add expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a +% b);
}

pub fn int64Sub(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_sub expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a -% b);
}

pub fn int64Mul(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_mul expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a *% b);
}

pub fn int64Div(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_div expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    if (b == 0) report.lua.err(vm, error.FfiInt64DivByZero, "int64_div: division by zero", .{});
    // Match C99 / LuaJIT: toward-zero division.  INT64_MIN / -1 is
    // undefined in C; we wrap to INT64_MIN (two's-complement overflow).
    if (a == std.math.minInt(i64) and b == -1) return self.pushI64Result(vm, std.math.minInt(i64));
    return self.pushI64Result(vm, @divTrunc(a, b));
}

pub fn int64Mod(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_mod expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    if (b == 0) report.lua.err(vm, error.FfiInt64DivByZero, "int64_mod: division by zero", .{});
    if (a == std.math.minInt(i64) and b == -1) return self.pushI64Result(vm, 0);
    return self.pushI64Result(vm, @rem(a, b));
}

pub fn int64Unm(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_unm expects one operand", .{});
    const a = readI64Operand(vm, 1);
    // -INT64_MIN wraps to itself under two's-complement.
    return self.pushI64Result(vm, -%a);
}

pub fn int64Pow(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_pow expects two operands", .{});
    const base = readI64Operand(vm, 1);
    const exp = readI64Operand(vm, 2);
    if (exp < 0) report.lua.err(vm, error.FfiInt64NegativeExponent, "int64_pow: negative exponent is not defined for integers", .{});
    // Binary exponentiation with wrapping mul.
    var result: i64 = 1;
    var b = base;
    var e: u64 = @intCast(exp);
    while (e > 0) {
        if (e & 1 != 0) result *%= b;
        b *%= b;
        e >>= 1;
    }
    return self.pushI64Result(vm, result);
}

pub fn int64Eq(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_eq expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    vm.pushBoolean(a == b);
    return 1;
}

pub fn int64Lt(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_lt expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    vm.pushBoolean(a < b);
    return 1;
}

pub fn int64Le(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_le expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    vm.pushBoolean(a <= b);
    return 1;
}

// ---- unsigned family ----

pub fn uint64Add(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_add expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a +% b);
}

pub fn uint64Sub(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_sub expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a -% b);
}

pub fn uint64Mul(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_mul expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a *% b);
}

pub fn uint64Div(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_div expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    if (b == 0) report.lua.err(vm, error.FfiUint64DivByZero, "uint64_div: division by zero", .{});
    return self.pushU64Result(vm, a / b);
}

pub fn uint64Mod(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_mod expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    if (b == 0) report.lua.err(vm, error.FfiUint64DivByZero, "uint64_mod: division by zero", .{});
    return self.pushU64Result(vm, a % b);
}

pub fn uint64Unm(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_unm expects one operand", .{});
    const a = readU64Operand(vm, 1);
    // Two's-complement negation on the bit pattern (wrap modulo 2^64).
    return self.pushU64Result(vm, -%a);
}

pub fn uint64Pow(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_pow expects two operands", .{});
    const base = readU64Operand(vm, 1);
    const exp = readU64Operand(vm, 2);
    var result: u64 = 1;
    var b = base;
    var e = exp;
    while (e > 0) {
        if (e & 1 != 0) result *%= b;
        b *%= b;
        e >>= 1;
    }
    return self.pushU64Result(vm, result);
}

pub fn uint64Eq(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_eq expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    vm.pushBoolean(a == b);
    return 1;
}

pub fn uint64Lt(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_lt expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    vm.pushBoolean(a < b);
    return 1;
}

pub fn uint64Le(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_le expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    vm.pushBoolean(a <= b);
    return 1;
}

// ---- signed bitwise / shifts ----
// band / bor / bxor / bnot operate on the raw two's-complement bit pattern.
// shl is logical left; shr is arithmetic (sign-extending) right.
// Shift counts are taken modulo 64 from the second operand's bit pattern.

pub fn shiftCountFromI64(b: i64) u6 {
    return @truncate(@as(u64, @bitCast(b)) % 64);
}

pub fn shiftCountFromU64(b: u64) u6 {
    return @truncate(b % 64);
}

pub fn int64Band(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_band expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a & b);
}

pub fn int64Bor(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bor expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a | b);
}

pub fn int64Bxor(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bxor expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    return self.pushI64Result(vm, a ^ b);
}

pub fn int64Bnot(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bnot expects one operand", .{});
    const a = readI64Operand(vm, 1);
    return self.pushI64Result(vm, ~a);
}

pub fn int64Shl(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_shl expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    const k = shiftCountFromI64(b);
    // Logical left on the bit pattern (equivalent to wrapping shift).
    const bits: u64 = @bitCast(a);
    return self.pushI64Result(vm, @bitCast(bits << k));
}

pub fn int64Shr(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_shr expects two operands", .{});
    const a = readI64Operand(vm, 1);
    const b = readI64Operand(vm, 2);
    const k = shiftCountFromI64(b);
    // Arithmetic right shift (sign-extending).
    return self.pushI64Result(vm, a >> k);
}

// ---- unsigned bitwise / shifts ----
// All ops are pure bit-pattern.  shr is logical (zero-filling) right.

pub fn uint64Band(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_band expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a & b);
}

pub fn uint64Bor(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bor expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a | b);
}

pub fn uint64Bxor(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bxor expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    return self.pushU64Result(vm, a ^ b);
}

pub fn uint64Bnot(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bnot expects one operand", .{});
    const a = readU64Operand(vm, 1);
    return self.pushU64Result(vm, ~a);
}

pub fn uint64Shl(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_shl expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    const k = shiftCountFromU64(b);
    return self.pushU64Result(vm, a << k);
}

pub fn uint64Shr(self: anytype, vm: *zlua.Lua) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_shr expects two operands", .{});
    const a = readU64Operand(vm, 1);
    const b = readU64Operand(vm, 2);
    const k = shiftCountFromU64(b);
    // Logical right shift (zero-fill).
    return self.pushU64Result(vm, a >> k);
}

// Integer/bool value conversion (no enum; use enum_from_int/int_from_enum).
// ffi.int_cast(dst_ctype, value) - Lua number, bool, or scalar int/bool CData (not enum).
pub fn pushScalarConverted(self: anytype, vm: *zlua.Lua, ct: *CType) i32 {
    const INIT = 2;
    const alignment = ct.alignOf();
    const size = ct.sizeOf();
    if (size == 0) report.fatal(error.PushScalarConvertedZeroSize, "cannot convert to type with zero size", .{});

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for conversion", .{});
    @memset(mem, 0);

    switch (vm.typeOf(INIT)) {
        .number => {
            switch (ct.inner) {
                .float => |df| {
                    const f = vm.toNumber(INIT) catch |err| report.fatal(err, "Occured when reading number for conversion", .{});
                    switch (df) {
                        .float => @as(*align(1) f32, @ptrCast(mem.ptr)).* = @floatCast(f),
                        .double => @as(*align(1) f64, @ptrCast(mem.ptr)).* = f,
                        .long_double => @as(*align(1) c_longdouble, @ptrCast(mem.ptr)).* = @floatCast(f),
                        else => {},
                    }
                },
                // Integer/bool/enum dest: accept integral numbers and floats
                // (truncate toward zero). Needed for ffi.int_from_float etc.
                else => {
                    const n: i64 = if (vm.toInteger(INIT)) |i| i else |_| blk: {
                        const f = vm.toNumber(INIT) catch |err| report.fatal(err, "Occured when reading number for conversion", .{});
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
        // Lua boolean -> 1/0 (int/bool/enum) or 1.0/0.0 (float). int_cast/float_from_int accept bool.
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
                else => report.lua.err(vm, error.CFromLuaUnsupportedFfiType, "boolean conversion only supports integer, bool, enum, or float destinations", .{ .type = @tagName(ct.inner) }),
            }
        },
        .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
            // Scalar cross-kind conversion only via the named helpers that
            // call this path (int_cast / float_cast / ...).  No silent
            // same-size byte-copy fall-back: if the value conversion is
            // unsupported, surface an error so the caller uses the right
            // explicit converter (or ffi.bit_cast for pure reinterprets).
            if (!tryCastScalarCData(ct, src_cd, mem)) {
                report.lua.err(vm, error.CFromLuaUnsupportedFfiType, "unsupported scalar conversion between cdata kinds; use ffi.int_cast / ffi.float_cast / ffi.bit_cast / etc.", .{ .src = @tagName(src_cd.ctype.inner), .dst = @tagName(ct.inner) });
            }
        } else report.lua.err(vm, error.CFromLuaUnsupportedFfiType, "scalar conversion expects a CData userdata, number, or boolean", .{ .lua_type = vm.typeOf(INIT) }),
        else => report.lua.err(vm, error.CFromLuaUnsupportedFfiType, "scalar conversion expects a CData userdata, number, or boolean", .{ .lua_type = vm.typeOf(INIT) }),
    }

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}
