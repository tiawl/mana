//! cdata construction, sizing, type info, tables/splats, and metatype/gc for mana FFI.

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
const ffi_index = @import("ffi_index.zig");
const isAnonymousFieldName = ffi_index.isAnonymousFieldName;
const findFieldInRecord = ffi_index.findFieldInRecord;

pub fn cdata(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const INIT = 2;
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiCdataCtypeExpectedCType, "cdata first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    const item_ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.cdata", .{})).*;

    const top = vm.getTop();
    if (top > INIT) report.lua.err(vm, error.FfiCdataExcessInitializers, "cdata accepts at most one initializer (use a table for aggregates)", .{});
    const has_init = top >= INIT;

    // Incomplete array (T[]): second argument is the element count (nelem).
    // Syntax T[?] is not accepted; use T[] and pass nelem to ffi.cdata.
    const is_vla = item_ct.inner == .array and item_ct.inner.array.len == 0;
    // VLS: struct with trailing flexible array; nelem sizes the tail.
    const is_vls = CData.ctypeIsVls(item_ct);
    const arena_allocator = self.arena.allocator();
    if (is_vla or is_vls) {
        if (!has_init) {
            if (is_vla)
                report.lua.err(vm, error.FfiCdataVlaNeedsLen, "incomplete array type (T[]) requires an element count: ffi.cdata(ctype, nelem)", .{})
            else
                report.lua.err(vm, error.FfiCdataVlaNeedsLen, "variable-length struct (flexible array) requires an element count: ffi.cdata(ctype, nelem)", .{});
        }
        if (vm.typeOf(INIT) != .number) report.lua.err(vm, error.FfiCdataVlaLenExpectedNumber, "VLA/VLS element count must be a non-negative integer", .{ .lua_type = vm.typeOf(INIT) });
        const nelem_i = vm.toInteger(INIT) catch |err| report.fatal(err, "Occured when reading VLA/VLS element count for ffi.cdata", .{});
        if (nelem_i < 0) report.lua.err(vm, error.FfiCdataVlaNegativeLen, "VLA/VLS element count must be non-negative", .{ .len = nelem_i });
        const nelem: u64 = @intCast(nelem_i);

        const total: usize = if (is_vla) blk: {
            const elem_ct = item_ct.inner.array.item;
            const elem_sz = elem_ct.sizeOf();
            if (elem_sz == 0) report.lua.err(vm, error.FfiCdataVlaIncompleteElement, "cannot allocate incomplete array of incomplete element type", .{});
            break :blk elem_sz *% @as(usize, @intCast(nelem));
        } else blk: {
            const flex = CData.flexibleField(item_ct) orelse report.lua.err(vm, error.FfiCdataVlsNoFlexibleField, "VLS type has no trailing flexible array field", .{});
            const elem_sz = flex.type.inner.array.item.sizeOf();
            if (elem_sz == 0) report.lua.err(vm, error.FfiCdataVlaIncompleteElement, "cannot allocate VLS with incomplete flexible element type", .{});
            // Prefix is the incomplete struct size (offset of flexible array,
            // already aligned per C layout). Tail is nelem elements.
            break :blk flex.offset +% (elem_sz *% @as(usize, @intCast(nelem)));
        };

        // Allocate at least 1 byte so zero-length VLA/VLS still get a stable pointer.
        const alloc_size: usize = if (total == 0) 1 else total;
        const alignment = item_ct.alignOf();
        const mem = allocAligned(arena_allocator, alignment, alloc_size) catch |err| report.fatal(err, "Occured when allocating memory for VLA/VLS ffi.cdata", .{});
        @memset(mem, 0);

        var cd: CData = undefined;
        cd.init(item_ct, mem.ptr);
        cd.vla_len = nelem;
        cd.push(vm);
        return 1;
    }

    // Pure allocation only. Initialisation from a Lua value/table is done
    // via the dedicated helpers (struct_from_table, arr_from_table, ...).
    if (has_init) report.lua.err(vm, error.FfiCdataExcessInitializers, "ffi.cdata allocates only; use struct_from_table/union_from_table/arr_from_table/vec_from_table (or a VLA/VLS length) to initialise", .{});

    const alignment = item_ct.alignOf();
    const item_size = item_ct.sizeOf();
    const total: usize = if (item_size == 0) 1 else item_size;

    const mem = allocAligned(arena_allocator, alignment, total) catch |err| report.fatal(err, "Occured when allocating memory for ffi.cdata", .{});
    @memset(mem, 0);

    var cd: CData = undefined;
    cd.init(item_ct, mem.ptr);

    cd.push(vm);
    return 1;
}

// Read a Lua string from a char / unsigned char / signed char array CData.
// Optional second argument is an explicit byte length (otherwise NUL-terminated
// or the full array length when fixed/VLA length is known).
pub fn stringFromArr(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARR = 1;
    const LEN = 2;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiStringFromArrMissingArg, "string_from_arr expects a char/u8 array CData argument", .{});
    if (!CData.is(vm, ARR)) report.lua.err(vm, error.FfiStringFromArrExpectedCData, "string_from_arr expects a CData userdata", .{ .lua_type = vm.typeOf(ARR) });

    const cd = vm.toUserdata(CData, ARR) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.string_from_arr", .{});
    const arr = switch (cd.ctype.inner) {
        .array => |a| a,
        else => report.lua.err(vm, error.FfiStringFromArrNotArray, "string_from_arr expects an array CData", .{ .type = @tagName(cd.ctype.inner) }),
    };
    // Element must be a 1-byte integer (char family).
    const elem_ok = switch (arr.item.inner) {
        .int => |i| switch (i) {
            .char, .schar, .uchar => true,
            else => false,
        },
        else => false,
    };
    if (!elem_ok) report.lua.err(vm, error.FfiStringFromArrBadElement, "string_from_arr expects a char / signed char / unsigned char array", .{ .type = @tagName(arr.item.inner) });

    const has_len = vm.getTop() >= LEN and vm.typeOf(LEN) != .nil;
    var explicit_len: ?usize = null;
    if (has_len) {
        if (vm.typeOf(LEN) != .number) report.lua.err(vm, error.FfiStringFromArrLenExpectedNumber, "string_from_arr length argument should be a number", .{ .lua_type = vm.typeOf(LEN) });
        const n = vm.toInteger(LEN) catch |err| report.fatal(err, "Occured when reading length for ffi.string_from_arr", .{});
        if (n < 0) report.lua.err(vm, error.FfiStringFromArrNegativeLen, "string_from_arr length must be non-negative", .{ .len = n });
        explicit_len = @intCast(n);
    }

    const bytes: [*]const u8 = @ptrCast(cd.value);
    if (explicit_len) |len| {
        _ = vm.pushString(bytes[0..len]);
    } else {
        // Prefer runtime VLA length, else static array length, else NUL-terminated.
        const known_len: ?usize = if (cd.vla_len) |n| @intCast(n) else if (arr.len != 0) @intCast(arr.len) else null;
        if (known_len) |n| {
            // Stop at first NUL within the known bounds if present.
            const slice = bytes[0..n];
            const nul = std.mem.indexOfScalar(u8, slice, 0) orelse n;
            _ = vm.pushString(slice[0..nul]);
        } else {
            const cstr: [*:0]const u8 = @ptrCast(cd.value);
            _ = vm.pushString(std.mem.span(cstr));
        }
    }
    return 1;
}

// Read a Lua string from a pointer CData (or ffi.NULL). Optional length.
pub fn stringFromPtr(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const PTR = 1;
    const LEN = 2;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiStringFromPtrMissingArg, "string_from_ptr expects a pointer CData or NULL argument", .{});
    if (!CData.is(vm, PTR)) report.lua.err(vm, error.FfiStringFromPtrExpectedCData, "string_from_ptr expects a CData userdata", .{ .lua_type = vm.typeOf(PTR) });

    const cd = vm.toUserdata(CData, PTR) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.string_from_ptr", .{});
    const raw_ptr: ?*const anyopaque = switch (cd.ctype.inner) {
        .pointer, .null => @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*,
        else => report.lua.err(vm, error.FfiStringFromPtrNotPointer, "string_from_ptr expects a pointer or null CData", .{ .type = @tagName(cd.ctype.inner) }),
    };

    const has_len = vm.getTop() >= LEN and vm.typeOf(LEN) != .nil;
    var explicit_len: ?usize = null;
    if (has_len) {
        if (vm.typeOf(LEN) != .number) report.lua.err(vm, error.FfiStringFromPtrLenExpectedNumber, "string_from_ptr length argument should be a number", .{ .lua_type = vm.typeOf(LEN) });
        const n = vm.toInteger(LEN) catch |err| report.fatal(err, "Occured when reading length for ffi.string_from_ptr", .{});
        if (n < 0) report.lua.err(vm, error.FfiStringFromPtrNegativeLen, "string_from_ptr length must be non-negative", .{ .len = n });
        explicit_len = @intCast(n);
    }

    if (raw_ptr) |p| {
        const bytes: [*]const u8 = @ptrCast(p);
        if (explicit_len) |len| {
            _ = vm.pushString(bytes[0..len]);
        } else {
            const cstr: [*:0]const u8 = @ptrCast(p);
            _ = vm.pushString(std.mem.span(cstr));
        }
    } else _ = vm.pushString("");
    return 1;
}

pub fn staticSizeOf(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiStaticSizeofMissingArg, "static_size_of expects a CType argument", .{});
    if (!CType.is(vm, ARG)) report.lua.err(vm, error.FfiStaticSizeofBadArg, "static_size_of expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

    const ct = (vm.toUserdata(*CType, ARG) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.static_size_of", .{})).*;
    vm.pushInteger(@intCast(ct.sizeOf()));
    return 1;
}

// Runtime size of a concrete CData object (VLA/VLS length is taken into account).
pub fn runtimeSizeOf(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiRuntimeSizeofMissingArg, "runtime_size_of expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiRuntimeSizeofBadArg, "runtime_size_of expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.runtime_size_of", .{});
    vm.pushInteger(@intCast(cd.byteSize()));
    return 1;
}

pub fn alignOf(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiAlignofMissingArg, "align_of expects a CType argument", .{});
    if (!CType.is(vm, ARG)) report.lua.err(vm, error.FfiAlignofBadArg, "align_of expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

    const ct = (vm.toUserdata(*CType, ARG) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.align_of", .{})).*;

    const alignment = ct.alignOf().toByteUnits();

    vm.pushInteger(@intCast(alignment));
    return 1;
}

pub fn offsetOf(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const CT = 1;
    const FIELD = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiOffsetofMissingArgs, "offset_of expects a CType and a field name", .{});
    if (vm.typeOf(FIELD) != .string) report.lua.err(vm, error.FfiOffsetofFieldExpectedString, "offset_of field name must be a string", .{ .lua_type = vm.typeOf(FIELD) });
    if (!CType.is(vm, CT)) report.lua.err(vm, error.FfiOffsetofBadArg, "offset_of expects a CType userdata", .{ .lua_type = vm.typeOf(CT) });

    const ct = (vm.toUserdata(*CType, CT) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.offset_of", .{})).*;
    const name = vm.toString(FIELD) catch |err| report.fatal(err, "Occured when reading field name for ffi.offset_of", .{});

    const record: CType.Record = switch (ct.inner) {
        .@"struct", .@"union" => |r| r,
        else => report.lua.err(vm, error.FfiOffsetofNotRecord, "offset_of only allowed for struct or union types", .{ .type = @tagName(ct.inner) }),
    };

    if (findFieldInRecord(record, name, 0)) |found| {
        vm.pushInteger(@intCast(found.offset));
        return 1;
    }
    report.lua.err(vm, error.FfiOffsetofFieldNotFound, "unknown field for offset_of", .{ .name = name });
}

pub fn typeOf(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiTypeofMissingArg, "type_of expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTypeofBadArg, "type_of expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.type_of", .{});
    cd.ctype.push(vm);
    return 1;
}

// Shared builder for static_type_info / runtime_type_info.
// `vla_len` is non-null only when describing a concrete VLA/VLS cdata instance.
pub fn pushTypeinfoTable(vm: *zlua.Lua, ct: *CType, vla_len: ?u64) void {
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
        .va_list => "va_list",
    };
    _ = vm.pushString(kind_str);
    vm.setField(-2, "kind");

    // For VLA/VLS cdata, report the runtime byte size rather than the static type size.
    const reported_size: usize = if (vla_len) |n| blk: {
        if (ct.inner == .array) break :blk ct.inner.array.item.sizeOf() *% @as(usize, @intCast(n));
        if (ct.inner == .@"struct") {
            if (CData.flexibleField(ct)) |flex| {
                const elem_sz = flex.type.inner.array.item.sizeOf();
                break :blk flex.offset +% (elem_sz *% @as(usize, @intCast(n)));
            }
        }
        break :blk ct.sizeOf();
    } else ct.sizeOf();
    vm.pushInteger(@intCast(reported_size));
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

            // Element stride for pointer arithmetic.
            // void has size 0; LuaJIT (and common C practice) treats void*
            // arithmetic as byte-oriented, so report element_size == 1.
            // Incomplete pointees (forward-declared structs, etc.) keep
            // element_size == 0 and are flagged with is_incomplete so
            // callers can refuse arithmetic or fall back deliberately.
            const elem_sz = p.item.sizeOf();
            const is_void_elem = p.item.inner == .void;
            const reported_sz: usize = if (is_void_elem) 1 else elem_sz;
            vm.pushInteger(@intCast(reported_sz));
            vm.setField(-2, "element_size");
            if (is_void_elem) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_void_element");
            }
            if (!is_void_elem and elem_sz == 0) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_incomplete");
            }

            // Explicit pointer width (bits) when modelled (__ptr32 / __ptr64).
            // Absent or null means host-native pointer size.
            if (p.bit_width) |bw| {
                vm.pushInteger(@intCast(bw));
                vm.setField(-2, "pointer_width");
            } else {
                vm.pushInteger(@intCast(@sizeOf(*anyopaque) * 8));
                vm.setField(-2, "pointer_width");
            }

            vm.pushBoolean(p.attr.is_const);
            vm.setField(-2, "is_const");
            vm.pushBoolean(p.attr.is_volatile);
            vm.setField(-2, "is_volatile");
        },
        .array => |a| {
            a.item.push(vm);
            vm.setField(-2, "element");
            // Static length, or runtime VLA length when typeinfo was given CData.
            const reported_len: u64 = if (a.len != 0) a.len else (vla_len orelse 0);
            vm.pushInteger(@intCast(reported_len));
            vm.setField(-2, "length");
            // Byte size of one element (including nested array/struct stride).
            // length == 0 means incomplete / VLA-style; element_size is still
            // defined from the element type.  If the element itself is
            // incomplete (size 0 and not void), flag is_incomplete.
            const elem_sz = a.item.sizeOf();
            const is_void_elem = a.item.inner == .void;
            const reported_sz: usize = if (is_void_elem) 1 else elem_sz;
            vm.pushInteger(@intCast(reported_sz));
            vm.setField(-2, "element_size");
            // Incomplete only when the type has no static length and we have
            // no runtime length either (pure CType query on T[]).
            if (a.len == 0 and vla_len == null) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_incomplete");
            } else if (!is_void_elem and elem_sz == 0) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_incomplete");
            }
        },
        .vector => |v| {
            v.item.push(vm);
            vm.setField(-2, "element");
            vm.pushInteger(@intCast(v.len));
            vm.setField(-2, "length");
            const elem_sz = v.item.sizeOf();
            const is_void_elem = v.item.inner == .void;
            const reported_sz: usize = if (is_void_elem) 1 else elem_sz;
            vm.pushInteger(@intCast(reported_sz));
            vm.setField(-2, "element_size");
            if (!is_void_elem and elem_sz == 0) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_incomplete");
            }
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
                // Runtime trailing length when typeinfo was given VLS cdata.
                if (vla_len) |n| {
                    vm.pushInteger(@intCast(n));
                    vm.setField(-2, "flex_length");
                }
            }
            // Incomplete / forward-declared record: size is 0 and no fields.
            if (rec.size == 0 and rec.fields.len == 0) {
                vm.pushBoolean(true);
                vm.setField(-2, "is_incomplete");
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

            // Calling convention tag as recorded by Aro (cdecl / stdcall /
            // fastcall / thiscall / default / ...).  Enables the LuaJIT
            // compatibility layer (and user code) to inspect ABI attributes
            // that were previously stored but never exposed.
            const cc_name: []const u8 = blk: {
                const cc = f.cc;
                // Prefer @tagName when CallingConvention is an enum; fall
                // back to a stable string for the default case.
                if (@typeInfo(@TypeOf(cc)) == .@"enum") break :blk @tagName(cc);
                break :blk "default";
            };
            _ = vm.pushString(cc_name);
            vm.setField(-2, "calling_convention");
        },
        .void, .bool, .null => {},
        .va_list => {
            // Opaque handle; size/alignment match a pointer (via sizeof/align_of).
            vm.pushInteger(@intCast(@sizeOf(VaListStorage)));
            vm.setField(-2, "abi_size");
        },
    }
}

// Static description of a CType (kind, size, fields, ...). Incomplete arrays
// report length 0 / is_incomplete; no runtime length is filled in.
pub fn staticTypeInfo(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiStaticTypeinfoMissingArg, "static_type_info expects a CType argument", .{});
    if (!CType.is(vm, ARG)) report.lua.err(vm, error.FfiStaticTypeinfoBadArg, "static_type_info expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

    const ct = (vm.toUserdata(*CType, ARG) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.static_type_info", .{})).*;
    pushTypeinfoTable(vm, ct, null);
    return 1;
}

// Description of a concrete CData object. Same table as static_type_info, but
// runtime length / flex_length are filled for VLA/VLS instances.
pub fn runtimeTypeInfo(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiRuntimeTypeinfoMissingArg, "runtime_type_info expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiRuntimeTypeinfoBadArg, "runtime_type_info expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.runtime_type_info", .{});
    pushTypeinfoTable(vm, cd.ctype, cd.vla_len);
    return 1;
}

// Associate a Lua metatable with an exact CType.
// Returns the CType. The metatable argument must be a table (use clear_metatype to clear).
// Predicate-based registration is ffi.metakind; clearing is ffi.clear_metatype.
pub fn metatype(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG1 = 1;
    const MT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiMetatypeMissingArgs, "metatype expects a CType and a metatable table", .{});
    if (!CType.is(vm, ARG1)) report.lua.err(vm, error.FfiMetatypeCtExpectedCType, "metatype first argument must be a CType", .{ .lua_type = vm.typeOf(ARG1) });
    if (vm.typeOf(MT) != .table) report.lua.err(vm, error.FfiMetatypeMtExpectedTable, "metatype second argument must be a table", .{ .lua_type = vm.typeOf(MT) });

    const ct = (vm.toUserdata(*CType, ARG1) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.metatype", .{})).*;

    switch (ct.inner) {
        .@"struct", .@"union", .vector, .array, .int, .float, .bool, .@"enum" => {},
        else => report.lua.err(vm, error.FfiMetatypeInvalidType, "metatype only allowed for struct, union, vector, array, integer, float, bool or enum types", .{ .type = @tagName(ct.inner) }),
    }

    // Drop any previous association (replace).
    if (ct.metatable_ref != 0 and ct.metatable_ref != zlua.no_ref) {
        vm.unref(zlua.registry_index, ct.metatable_ref);
        ct.metatable_ref = 0;
    }

    vm.pushValue(MT);
    const r = vm.ref(zlua.registry_index);
    if (r == zlua.ref_nil or r == zlua.no_ref) report.fatal(error.FfiMetatypeRefFailed, "failed to ref metatable for ffi.metatype", .{});
    ct.metatable_ref = r;

    ct.push(vm);
    return 1;
}

// Register a predicate-based metatype. Predicates are tried in registration
// order after the exact CType metatable. The first predicate that returns
// true for a given CType supplies the metatable.
pub fn metakind(self: anytype, vm: *zlua.Lua) i32 {
    const ARG1 = 1;
    const MT = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiMetakindMissingArgs, "metakind expects a predicate function and a metatable table", .{});
    if (vm.typeOf(ARG1) != .function) report.lua.err(vm, error.FfiMetakindExpectedFunction, "metakind first argument must be a predicate function", .{ .lua_type = vm.typeOf(ARG1) });
    if (vm.typeOf(MT) != .table) report.lua.err(vm, error.FfiMetakindMtExpectedTable, "metakind second argument must be a table", .{ .lua_type = vm.typeOf(MT) });

    vm.pushValue(ARG1);
    const pred_ref = vm.ref(zlua.registry_index);
    if (pred_ref == zlua.ref_nil or pred_ref == zlua.no_ref) report.fatal(error.FfiMetakindRefFailed, "failed to ref predicate for ffi.metakind", .{});

    vm.pushValue(MT);
    const mt_ref = vm.ref(zlua.registry_index);
    if (mt_ref == zlua.ref_nil or mt_ref == zlua.no_ref) {
        vm.unref(zlua.registry_index, pred_ref);
        report.fatal(error.FfiMetakindRefFailed, "failed to ref metatable for ffi.metakind", .{});
    }

    self.predicate_metatypes.append(self.gpa, .{
        .predicate_ref = pred_ref,
        .mt_ref = mt_ref,
    }) catch |err| report.fatal(err, "failed to append predicate metatype", .{});

    // Return the predicate function (mirrors returning the CType in metatype).
    vm.pushValue(ARG1);
    return 1;
}

// Clear the exact CType metatable association.
pub fn clearMetatype(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG1 = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiClearMetatypeMissingArg, "clear_metatype expects a CType argument", .{});
    if (!CType.is(vm, ARG1)) report.lua.err(vm, error.FfiClearMetatypeExpectedCType, "clear_metatype expects a CType userdata", .{ .lua_type = vm.typeOf(ARG1) });

    const ct = (vm.toUserdata(*CType, ARG1) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.clear_metatype", .{})).*;

    if (ct.metatable_ref != 0 and ct.metatable_ref != zlua.no_ref) {
        vm.unref(zlua.registry_index, ct.metatable_ref);
        ct.metatable_ref = 0;
    }

    ct.push(vm);
    return 1;
}

// Associate (or clear) a finalizer with a cdata object.
//
//   cdata = ffi.gc(cdata, finalizer)
//   cdata = ffi.gc(cdata, nil)   -- remove finalizer
//
// finalizer may be a Lua function or a function / function-pointer cdata.
// When the last reference to the cdata userdata is gone, the finalizer is
// called with the cdata as its single argument (LuaJIT semantics).
// The cdata is returned unchanged so the call can be chained at creation.
// Associate a C function / function-pointer CData finalizer with a cdata object.
// Lua functions are not accepted; convert them with ffi.callback first.
// Returns the original cdata unchanged (chaining style).
pub fn gc(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const CDATA = 1;
    const FINALIZER = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiGcMissingArgs, "ffi.gc expects a CData and a function / function-pointer CData finalizer", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiGcExpectedCData, "ffi.gc first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (!CData.is(vm, FINALIZER)) report.lua.err(vm, error.FfiGcBadFinalizer, "ffi.gc finalizer must be a function or function-pointer CData (use ffi.callback for Lua functions; use ffi.clear_gc to clear)", .{ .lua_type = vm.typeOf(FINALIZER) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.gc", .{});
    const fin = vm.toUserdata(CData, FINALIZER) catch |err| report.fatal(err, "Occured when getting finalizer CData for ffi.gc", .{});

    // Accept function types and pointers-to-function.
    const is_fn = switch (fin.ctype.inner) {
        .func => true,
        .pointer => |p| p.item.inner == .func,
        else => false,
    };
    if (!is_fn) report.lua.err(vm, error.FfiGcBadFinalizerType, "ffi.gc cdata finalizer must be a function or function-pointer", .{ .type = @tagName(fin.ctype.inner) });

    // Drop any previous finalizer.
    if (cd.gc_ref != 0 and cd.gc_ref != zlua.no_ref) {
        vm.unref(zlua.registry_index, cd.gc_ref);
        cd.gc_ref = 0;
    }

    vm.pushValue(FINALIZER);
    const r = vm.ref(zlua.registry_index);
    if (r == zlua.ref_nil or r == zlua.no_ref) report.fatal(error.FfiGcRefFailed, "failed to ref cdata finalizer for ffi.gc", .{});
    cd.gc_ref = r;

    // Return the original cdata unchanged (LuaJIT chaining style).
    vm.pushValue(CDATA);
    return 1;
}

// Clear any per-object finalizer associated with a cdata object.
// Returns the original cdata unchanged.
pub fn clearGc(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const CDATA = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiClearGcMissingArg, "ffi.clear_gc expects a CData argument", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiClearGcExpectedCData, "ffi.clear_gc expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.clear_gc", .{});

    if (cd.gc_ref != 0 and cd.gc_ref != zlua.no_ref) {
        vm.unref(zlua.registry_index, cd.gc_ref);
        cd.gc_ref = 0;
    }

    vm.pushValue(CDATA);
    return 1;
}

// CData.__gc: invoke finalizers, then drop refs.
//
// Precedence (LuaJIT-inspired):
//   1. Per-object finalizer from ffi.gc (cd.gc_ref), if any - exclusive.
//   2. Otherwise, metatype __gc from the exact CType or a matching predicate.
//
// The finalizer receives the cdata as its single argument.
pub fn cdataGc(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (!CData.is(vm, ARG)) return 0;

    const cd = vm.toUserdata(CData, ARG) catch return 0;

    // --- 1. Per-object ffi.gc finalizer ---
    const ref = cd.gc_ref;
    if (ref != 0 and ref != zlua.no_ref) {
        // Clear first so a finalizer that re-attaches does not recurse on this object.
        cd.gc_ref = 0;

        _ = vm.getIndexRaw(zlua.registry_index, ref);
        const fin_type = vm.typeOf(-1);

        if (fin_type == .function) {
            vm.pushValue(ARG);
            vm.protectedCall(.{ .args = 1, .results = 0 }) catch {
                vm.unref(zlua.registry_index, ref);
                vm.raiseError();
            };
        } else if (fin_type == .userdata and CData.is(vm, -1)) {
            // Stack: [cd_being_collected, fin]. Rebuild as [fin, cd] for call().
            vm.pushValue(ARG); // [cd, fin, cd]
            vm.remove(1); // [fin, cd]
            const nret = self.call(vm);
            if (nret > 0) vm.pop(nret);
        } else vm.pop(1);

        vm.unref(zlua.registry_index, ref);
        return 0;
    }

    // --- 2. Metatype __gc (exact CType or predicate) ---
    // No per-object finalizer: honour type-level __gc if present.
    if (self.getMetatypeField(vm, cd, "__gc")) {
        const fin_type = vm.typeOf(-1);
        if (fin_type == .function) {
            vm.pushValue(ARG);
            // Leave the error for the GC to report.
            vm.protectedCall(.{ .args = 1, .results = 0 }) catch vm.raiseError();
        } else if (fin_type == .userdata and CData.is(vm, -1)) {
            // [cd, fin] -> [fin, cd]
            vm.pushValue(ARG);
            vm.remove(1);
            const nret = self.call(vm);
            if (nret > 0) vm.pop(nret);
        } else vm.pop(1); // non-callable __gc field
    }

    return 0;
}

// Integer indexing for array and vector cdata. Pointers use ffi.ptr_deref.
pub fn numberFromInt(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiNumberFromIntMissingArg, "ffi.number_from_int expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiNumberFromIntBadArg, "ffi.number_from_int expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.number_from_int", .{});
    const ptr: [*]u8 = @ptrCast(@constCast(cd.value));
    const arena_allocator = self.arena.allocator();
    switch (cd.ctype.inner) {
        .int => |*i| {
            var storage: Storage = undefined;
            CData.unwrapIntegerCase(vm, i, &storage, ptr);
            luaFromC(arena_allocator, vm, cd.ctype, &storage);
        },
        .bool => vm.pushInteger(if (@as(*const u8, @ptrCast(ptr)).* != 0) @as(i64, 1) else 0),
        else => report.lua.err(vm, error.FfiNumberFromIntBadType, "ffi.number_from_int expects a scalar int/bool CData", .{ .type = @tagName(cd.ctype.inner) }),
    }
    return 1;
}

// ffi.number_from_float(cd) -> Lua number from scalar float CData
pub fn numberFromFloat(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiNumberFromFloatMissingArg, "ffi.number_from_float expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiNumberFromFloatBadArg, "ffi.number_from_float expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.number_from_float", .{});
    const arena_allocator = self.arena.allocator();
    switch (cd.ctype.inner) {
        .float => cd.unwrap(arena_allocator, vm),
        else => report.lua.err(vm, error.FfiNumberFromFloatBadType, "ffi.number_from_float expects a scalar float CData", .{ .type = @tagName(cd.ctype.inner) }),
    }
    return 1;
}

// ffi.bool_from_int(cd) -> Lua boolean from scalar int(0/1) or bool CData
pub fn boolFromInt(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiBoolFromIntMissingArg, "ffi.bool_from_int expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiBoolFromIntBadArg, "ffi.bool_from_int expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.bool_from_int", .{});
    const ptr: [*]const u8 = @ptrCast(cd.value);
    switch (cd.ctype.inner) {
        .bool => vm.pushBoolean(ptr[0] != 0),
        .int => |i| {
            const n = readCDataInteger(cd, i) catch |err| report.fatal(err, "Occured when reading integer for ffi.bool_from_int", .{});
            if (n != 0 and n != 1) report.lua.err(vm, error.FfiBoolFromIntNotZeroOne, "ffi.bool_from_int expects integer CData holding 0 or 1", .{ .value = n });
            vm.pushBoolean(n != 0);
        },
        else => report.lua.err(vm, error.FfiBoolFromIntBadType, "ffi.bool_from_int expects a scalar int/bool CData", .{ .type = @tagName(cd.ctype.inner) }),
    }
    return 1;
}

// ffi.bool_from_float(cd) -> Lua boolean from scalar float CData that is exactly 0.0 or 1.0
pub fn boolFromFloat(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiBoolFromFloatMissingArg, "ffi.bool_from_float expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiBoolFromFloatBadArg, "ffi.bool_from_float expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.bool_from_float", .{});
    const ptr: [*]const u8 = @ptrCast(cd.value);
    const fval: f64 = switch (cd.ctype.inner) {
        .float => |f| switch (f) {
            .float => @as(f64, @as(*align(1) const f32, @ptrCast(ptr)).*),
            .double => @as(*align(1) const f64, @ptrCast(ptr)).*,
            .long_double => @floatCast(@as(*align(1) const c_longdouble, @ptrCast(ptr)).*),
            else => report.lua.err(vm, error.FfiBoolFromFloatUnsupported, "Unsupported float element type for ffi.bool_from_float", .{}),
        },
        else => report.lua.err(vm, error.FfiBoolFromFloatBadType, "ffi.bool_from_float expects a scalar float CData", .{ .type = @tagName(cd.ctype.inner) }),
    };
    if (fval != 0.0 and fval != 1.0) report.lua.err(vm, error.FfiBoolFromFloatNotZeroOne, "ffi.bool_from_float expects float CData holding exactly 0.0 or 1.0", .{ .value = fval });
    vm.pushBoolean(fval != 0.0);
    return 1;
}

// ffi.nil_from_nullptr(cd) -> Lua nil from a null pointer CData
pub fn nilFromNullptr(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiNilFromNullptrMissingArg, "ffi.nil_from_nullptr expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiNilFromNullptrBadArg, "ffi.nil_from_nullptr expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.nil_from_nullptr", .{});
    const arena_allocator = self.arena.allocator();
    switch (cd.ctype.inner) {
        // CData.unwrap already rejects non-null pointers and pushes nil for null.
        .pointer, .null => cd.unwrap(arena_allocator, vm),
        else => report.lua.err(vm, error.FfiNilFromNullptrBadType, "ffi.nil_from_nullptr expects a pointer or null CData", .{ .type = @tagName(cd.ctype.inner) }),
    }
    return 1;
}

// Recursively push a Lua value (scalar via unwrap, or table for aggregates)
// that mirrors the contents of `cd`. Used by the tablefrom* family.
pub fn pushLuaFromCData(self: anytype, vm: *zlua.Lua, cd: *const CData) void {
    const arena_allocator = self.arena.allocator();
    switch (cd.ctype.inner) {
        .int, .float, .bool, .@"enum", .pointer, .null => cd.unwrap(arena_allocator, vm),
        .@"struct", .@"union" => |rec| {
            vm.newTable();
            for (rec.fields) |field| {
                if (isAnonymousFieldName(field.name)) continue;
                var child: CData = .{
                    .ctype = field.type,
                    .value = @ptrCast(@as([*]u8, @ptrCast(@constCast(cd.value))) + field.offset),
                };
                self.pushLuaFromCData(vm, &child);
                _ = vm.pushString(field.name);
                vm.insert(-2); // [table, key, value]
                vm.setTable(-3);
                if (cd.ctype.inner == .@"union") break; // only first (active) member for unions
            }
        },
        .array, .vector => {
            const len: u64 = switch (cd.ctype.inner) {
                .array => |arr| if (arr.len != 0) arr.len else (cd.vla_len orelse 0),
                .vector => |vec| vec.len,
                else => unreachable,
            };
            vm.newTable();
            var i: u64 = 0;
            while (i < len) : (i += 1) {
                const elem = self.cdataItem(vm, cd, @intCast(i));
                self.pushLuaFromCData(vm, &elem);
                vm.pushInteger(@intCast(i)); // 0-based keys to match common C indexing
                vm.insert(-2);
                vm.setTable(-3);
            }
        },
        // Unsupported kinds (func, va_list, ...): push nil as a safe fallback.
        else => vm.pushNil(),
    }
}

// Allocate a struct CData and initialise it from a Lua table.
pub fn structFromTable(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const TBL = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiStructFromTableMissingArgs, "struct_from_table expects a CType and a table", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiStructFromTableBadCtype, "struct_from_table first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (vm.typeOf(TBL) != .table) report.lua.err(vm, error.FfiStructFromTableBadTable, "struct_from_table second argument expects a table", .{ .lua_type = vm.typeOf(TBL) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType for struct_from_table", .{})).*;
    if (ct.inner != .@"struct") report.lua.err(vm, error.FfiStructFromTableNotStruct, "struct_from_table requires a struct CType", .{ .type = @tagName(ct.inner) });

    // Allocate zeroed storage.
    const alignment = ct.alignOf();
    const total: usize = if (ct.sizeOf() == 0) 1 else ct.sizeOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, total) catch |err| report.fatal(err, "Occured when allocating memory for struct_from_table", .{});
    @memset(mem, 0);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    self.initRecordFromTable(vm, &cd, TBL, ct.inner.@"struct");
    cd.push(vm);
    return 1;
}

// Allocate a union CData and initialise it from a Lua table.
pub fn unionFromTable(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const TBL = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUnionFromTableMissingArgs, "union_from_table expects a CType and a table", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiUnionFromTableBadCtype, "union_from_table first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (vm.typeOf(TBL) != .table) report.lua.err(vm, error.FfiUnionFromTableBadTable, "union_from_table second argument expects a table", .{ .lua_type = vm.typeOf(TBL) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType for union_from_table", .{})).*;
    if (ct.inner != .@"union") report.lua.err(vm, error.FfiUnionFromTableNotUnion, "union_from_table requires a union CType", .{ .type = @tagName(ct.inner) });

    const alignment = ct.alignOf();
    const total: usize = if (ct.sizeOf() == 0) 1 else ct.sizeOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, total) catch |err| report.fatal(err, "Occured when allocating memory for union_from_table", .{});
    @memset(mem, 0);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    self.initRecordFromTable(vm, &cd, TBL, ct.inner.@"union");
    cd.push(vm);
    return 1;
}

// Allocate an array CData and initialise it from a Lua table.
// For incomplete array types (T[]) the table length determines nelem.
pub fn arrFromTable(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const TBL = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiArrayFromTableMissingArgs, "arr_from_table expects a CType and a table", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiArrayFromTableBadCtype, "arr_from_table first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (vm.typeOf(TBL) != .table) report.lua.err(vm, error.FfiArrayFromTableBadTable, "arr_from_table second argument expects a table", .{ .lua_type = vm.typeOf(TBL) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType for arr_from_table", .{})).*;
    if (ct.inner != .array) report.lua.err(vm, error.FfiArrayFromTableNotArray, "arr_from_table requires an array CType", .{ .type = @tagName(ct.inner) });

    const is_vla = ct.inner.array.len == 0;
    var nelem: u64 = ct.inner.array.len;
    if (is_vla) {
        // Count table elements (0- or 1-based).
        var count: u64 = 0;
        vm.pushValue(TBL);
        vm.pushNil();
        while (vm.next(-2)) {
            if (vm.typeOf(-2) == .number) count += 1;
            vm.pop(1); // value, keep key for next
        }
        vm.pop(1); // table
        nelem = count;
    }

    const elem_ct = ct.inner.array.item;
    const elem_sz = elem_ct.sizeOf();
    if (elem_sz == 0) report.lua.err(vm, error.FfiCdataVlaIncompleteElement, "cannot allocate incomplete array of incomplete element type", .{});
    const total: usize = elem_sz *% @as(usize, @intCast(nelem));
    const alloc_size: usize = if (total == 0) 1 else total;
    const alignment = ct.alignOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, alloc_size) catch |err| report.fatal(err, "Occured when allocating memory for arr_from_table", .{});
    @memset(mem, 0);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    if (is_vla) cd.vla_len = nelem;
    self.initArrayFromTable(vm, &cd, TBL, nelem);
    cd.push(vm);
    return 1;
}

// Allocate a vector CData and initialise it from a Lua table.
pub fn vecFromTable(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const TBL = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiVecFromTableMissingArgs, "vec_from_table expects a CType and a table", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiVecFromTableBadCtype, "vec_from_table first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (vm.typeOf(TBL) != .table) report.lua.err(vm, error.FfiVecFromTableBadTable, "vec_from_table second argument expects a table", .{ .lua_type = vm.typeOf(TBL) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType for vec_from_table", .{})).*;
    if (ct.inner != .vector) report.lua.err(vm, error.FfiVecFromTableNotVector, "vec_from_table requires a vector CType", .{ .type = @tagName(ct.inner) });

    const nelem = ct.inner.vector.len;
    const alignment = ct.alignOf();
    const total: usize = if (ct.sizeOf() == 0) 1 else ct.sizeOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, total) catch |err| report.fatal(err, "Occured when allocating memory for vec_from_table", .{});
    @memset(mem, 0);

    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    self.initArrayFromTable(vm, &cd, TBL, nelem);
    cd.push(vm);
    return 1;
}

// Convert a struct CData into a Lua table of field name -> value.
pub fn tableFromStruct(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromStructMissingArg, "table_from_struct expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromStructBadArg, "table_from_struct expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_struct", .{});
    if (cd.ctype.inner != .@"struct") report.lua.err(vm, error.FfiTableFromStructNotStruct, "table_from_struct requires a struct CData", .{ .type = @tagName(cd.ctype.inner) });

    self.pushLuaFromCData(vm, cd);
    return 1;
}

// Convert a union CData into a Lua table (only the first / active member is exported).
pub fn tableFromUnion(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromUnionMissingArg, "table_from_union expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromUnionBadArg, "table_from_union expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_union", .{});
    if (cd.ctype.inner != .@"union") report.lua.err(vm, error.FfiTableFromUnionNotUnion, "table_from_union requires a union CData", .{ .type = @tagName(cd.ctype.inner) });

    self.pushLuaFromCData(vm, cd);
    return 1;
}

// Convert an array CData into a Lua table (0-based integer keys).
pub fn tableFromArr(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromArrayMissingArg, "table_from_arr expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromArrayBadArg, "table_from_arr expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_arr", .{});
    if (cd.ctype.inner != .array) report.lua.err(vm, error.FfiTableFromArrayNotArray, "table_from_arr requires an array CData", .{ .type = @tagName(cd.ctype.inner) });

    self.pushLuaFromCData(vm, cd);
    return 1;
}

// Convert a vector CData into a Lua table (0-based integer keys).
pub fn tableFromVec(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromVecMissingArg, "table_from_vec expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromVecBadArg, "table_from_vec expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_vec", .{});
    if (cd.ctype.inner != .vector) report.lua.err(vm, error.FfiTableFromVecNotVector, "table_from_vec requires a vector CData", .{ .type = @tagName(cd.ctype.inner) });

    self.pushLuaFromCData(vm, cd);
    return 1;
}

// Allocate a fixed array CData and set every element from a scalar CData
// of the array's element type.  Returns the new CData.
pub fn arrSplat(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const VALUE = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiArrsplatMissingArgs, "ffi.arr_splat expects a CType and a scalar CData", .{});
    if (vm.getTop() > 2) report.lua.err(vm, error.FfiArrsplatMissingArgs, "ffi.arr_splat accepts at most one scalar value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiArrsplatBadArg, "ffi.arr_splat first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiArrsplatBadArg, "ffi.arr_splat second argument expects a scalar CData of the array element type", .{ .lua_type = vm.typeOf(VALUE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.arr_splat", .{})).*;
    if (ct.inner != .array) report.lua.err(vm, error.FfiArrsplatUnsupportedFfiType, "ffi.arr_splat expects an array CType", .{ .type = @tagName(ct.inner) });
    const len = ct.inner.array.len;
    if (len == 0) report.lua.err(vm, error.FfiArrsplatUnsupportedFfiType, "ffi.arr_splat requires a fixed non-zero array length", .{});
    const sz = ct.sizeOf();
    if (sz == 0) report.lua.err(vm, error.FfiArrsplatUnsupportedFfiType, "ffi.arr_splat requires a complete array type with non-zero size", .{});

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, ct.alignOf(), sz) catch |err| report.fatal(err, "Occured when allocating memory for ffi.arr_splat", .{});
    @memset(mem, 0);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);

    var i: u64 = 0;
    while (i < len) : (i += 1) {
        const child = self.cdataItem(vm, &cd, @intCast(i));
        child.set(vm, VALUE);
    }
    cd.push(vm);
    return 1;
}

// Allocate a vector CData and set every lane from a scalar CData of the
// vector's element type.  Returns the new CData.
pub fn vecSplat(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const VALUE = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiVecsplatMissingArgs, "ffi.vec_splat expects a CType and a scalar CData", .{});
    if (vm.getTop() > 2) report.lua.err(vm, error.FfiVecsplatMissingArgs, "ffi.vec_splat accepts at most one scalar value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiVecsplatBadArg, "ffi.vec_splat first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiVecsplatBadArg, "ffi.vec_splat second argument expects a scalar CData of the vector element type", .{ .lua_type = vm.typeOf(VALUE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.vec_splat", .{})).*;
    if (ct.inner != .vector) report.lua.err(vm, error.FfiVecsplatUnsupportedFfiType, "ffi.vec_splat expects a vector CType", .{ .type = @tagName(ct.inner) });
    const len = ct.inner.vector.len;
    if (len == 0) report.lua.err(vm, error.FfiVecsplatUnsupportedFfiType, "ffi.vec_splat requires a non-zero vector length", .{});
    const sz = ct.sizeOf();
    if (sz == 0) report.lua.err(vm, error.FfiVecsplatUnsupportedFfiType, "ffi.vec_splat requires a complete vector type with non-zero size", .{});

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, ct.alignOf(), sz) catch |err| report.fatal(err, "Occured when allocating memory for ffi.vec_splat", .{});
    @memset(mem, 0);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);

    var i: u64 = 0;
    while (i < len) : (i += 1) {
        const child = self.cdataItem(vm, &cd, @intCast(i));
        child.set(vm, VALUE);
    }
    cd.push(vm);
    return 1;
}

// Allocate a struct CData and byte-fill its storage from a Lua number.
// Returns the new CData.
pub fn structSplat(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const VALUE = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiStructsplatMissingArgs, "ffi.struct_splat expects a CType and a byte value", .{});
    if (vm.getTop() > 2) report.lua.err(vm, error.FfiStructsplatMissingArgs, "ffi.struct_splat accepts at most one byte value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiStructsplatBadArg, "ffi.struct_splat first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.struct_splat", .{})).*;
    if (ct.inner != .@"struct") report.lua.err(vm, error.FfiStructsplatUnsupportedFfiType, "ffi.struct_splat expects a struct CType", .{ .type = @tagName(ct.inner) });
    const sz = ct.sizeOf();
    if (sz == 0) report.lua.err(vm, error.FfiStructsplatUnsupportedFfiType, "ffi.struct_splat requires a complete struct type with non-zero size", .{});

    if (vm.typeOf(VALUE) != .number) report.lua.err(vm, error.FfiStructsplatBadArg, "ffi.struct_splat second argument expects a number (byte value)", .{ .lua_type = vm.typeOf(VALUE) });
    const n = vm.toNumber(VALUE) catch |err| report.fatal(err, "Expected number value for ffi.struct_splat", .{});
    const byte: u8 = @truncate(@as(u64, @bitCast(@as(i64, @intFromFloat(n)))));

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, ct.alignOf(), sz) catch |err| report.fatal(err, "Occured when allocating memory for ffi.struct_splat", .{});
    @memset(mem, byte);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// Allocate a union CData and byte-fill its storage from a Lua number.
// Returns the new CData.
pub fn unionSplat(self: anytype, vm: *zlua.Lua) i32 {
    const CTYPE = 1;
    const VALUE = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUnionsplatMissingArgs, "ffi.union_splat expects a CType and a byte value", .{});
    if (vm.getTop() > 2) report.lua.err(vm, error.FfiUnionsplatMissingArgs, "ffi.union_splat accepts at most one byte value", .{});
    if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiUnionsplatBadArg, "ffi.union_splat first argument expects a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });

    const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.union_splat", .{})).*;
    if (ct.inner != .@"union") report.lua.err(vm, error.FfiUnionsplatUnsupportedFfiType, "ffi.union_splat expects a union CType", .{ .type = @tagName(ct.inner) });
    const sz = ct.sizeOf();
    if (sz == 0) report.lua.err(vm, error.FfiUnionsplatUnsupportedFfiType, "ffi.union_splat requires a complete union type with non-zero size", .{});

    if (vm.typeOf(VALUE) != .number) report.lua.err(vm, error.FfiUnionsplatBadArg, "ffi.union_splat second argument expects a number (byte value)", .{ .lua_type = vm.typeOf(VALUE) });
    const n = vm.toNumber(VALUE) catch |err| report.fatal(err, "Expected number value for ffi.union_splat", .{});
    const byte: u8 = @truncate(@as(u64, @bitCast(@as(i64, @intFromFloat(n)))));

    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, ct.alignOf(), sz) catch |err| report.fatal(err, "Occured when allocating memory for ffi.union_splat", .{});
    @memset(mem, byte);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    cd.push(vm);
    return 1;
}

// True if param (Lua string) applies for the target ABI (LuaJIT-compatible set).
pub fn abi(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiAbiMissingArg, "ffi.abi expects a string parameter", .{});
    // Require an actual string; do not coerce numbers/bools via toString.
    if (vm.typeOf(1) != .string) report.lua.err(vm, error.FfiAbiBadArg, "ffi.abi expects a string parameter", .{ .lua_type = vm.typeOf(1) });
    const param = vm.toString(1) catch |err| report.lua.err(vm, error.FfiAbiBadArg, "ffi.abi expects a string parameter", .{ .err = @errorName(err) });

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

// Take the address of a cdata object.  The result is always a pointer to
// the exact type of the cdata (T(*)[N] for arrays, never T*).  Array-to-
// element decay is not performed; use an explicit element-pointer helper
// or ffi.ptr_cast(elem_ptr_t, ffi.address_of(arr)) when a T* is required.
pub fn addressOf(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiAddressofMissingArg, "address_of expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiAddressofBadArg, "address_of expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.address_of", .{});

    // Always pointer-to-exact-type: no array -> element decay.
    const pointee_src: *CType = cd.ctype;
    // Share the pointee (not owned). Pointees live in defs/arena and are
    // freed after orphan_ctypes in Ffi.deinit; pointer node must not release them.
    const ptr_ct = self.gpa.create(CType) catch |err| report.fatal(err, "Occured when creating pointer CType for ffi.address_of", .{});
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

    const arena_allocator = self.arena.allocator();
    const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "Occured when allocating pointer storage for ffi.address_of", .{});
    ptr_storage.* = @ptrCast(@constCast(cd.value));

    // Lifetime owned by Ffi.orphan_ctypes until Ffi.deinit (after lua_close).
    self.orphan_ctypes.append(self.gpa, ptr_ct) catch |err| report.fatal(err, "orphan_ctypes append failed", .{});

    var result: CData = undefined;
    result.init(ptr_ct, @ptrCast(ptr_storage));
    result.push(vm);
    return 1;
}

// Returns true if obj is a CType userdata.
pub fn isCtype(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 1) {
        vm.pushBoolean(false);
        return 1;
    }
    vm.pushBoolean(CType.is(vm, 1));
    return 1;
}

// Returns true if obj is a CData userdata.
pub fn isCdata(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    if (vm.getTop() < 1) {
        vm.pushBoolean(false);
        return 1;
    }
    vm.pushBoolean(CData.is(vm, 1));
    return 1;
}

// CType.__eq: equal when both refer to the same internal type node (pointer identity).
// Shared refcounted nodes make type_of results and derived views compare equal.
pub fn ctypeEq(self: anytype, vm: *zlua.Lua) i32 {
    _ = self;
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2 or !CType.is(vm, A) or !CType.is(vm, B)) {
        vm.pushBoolean(false);
        return 1;
    }
    const a = (vm.toUserdata(*CType, A) catch |err| report.fatal(err, "Occured when getting CType userdata for CType.__eq", .{})).*;
    const b = (vm.toUserdata(*CType, B) catch |err| report.fatal(err, "Occured when getting CType userdata for CType.__eq", .{})).*;
    vm.pushBoolean(a == b);
    return 1;
}

pub fn ensureVoidCType(self: anytype) *CType {
    if (self.ct_void) |ct| return ct;
    const ct = self.gpa.create(CType) catch |err| report.fatal(err, "alloc void CType", .{});
    ct.* = .{
        .gpa = self.gpa,
        .inner = .void,
        .ffi_type = null,
        .metatable_ref = 0,
        .ref_count = 1,
    };
    self.orphan_ctypes.append(self.gpa, ct) catch |err| report.fatal(err, "orphan_ctypes append void", .{});
    self.ct_void = ct;
    return ct;
}

// void * CType for the explicit ffi.NULL sentinel.
pub fn ensureVoidPtrCType(self: anytype) *CType {
    if (self.ct_void_ptr) |ct| return ct;
    const void_ct = self.ensureVoidCType();
    const ct = self.gpa.create(CType) catch |err| report.fatal(err, "alloc void* CType", .{});
    ct.* = .{
        .gpa = self.gpa,
        .inner = .{
            .pointer = .{
                .item = void_ct,
                .attr = .{ .is_const = false, .is_volatile = false },
                .owned = false,
            },
        },
        .ffi_type = null,
        .metatable_ref = 0,
        .ref_count = 1,
    };
    self.orphan_ctypes.append(self.gpa, ct) catch |err| report.fatal(err, "orphan_ctypes append void*", .{});
    self.ct_void_ptr = ct;
    return ct;
}

// Push a null void* cdata (the explicit ffi.NULL value) onto the Lua stack.
pub fn pushNullVoidPtr(self: anytype, vm: *zlua.Lua) void {
    const ct = self.ensureVoidPtrCType();
    const arena_allocator = self.arena.allocator();
    const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "alloc ffi.NULL storage", .{});
    ptr_storage.* = null;
    var cd: CData = undefined;
    cd.init(ct, @ptrCast(ptr_storage));
    cd.push(vm);
}

// True when the integer kind is a 64-bit signed type (long long, or
// long when it is 64-bit on the host).
pub fn indexIndex(self: anytype, vm: *zlua.Lua) i32 {
    const INDEX = 1;
    const NAME = 2;
    if (vm.typeOf(INDEX) != .table) report.lua.err(vm, error.FfiIndexIndexIndexExpectedTable, "Index argument should be a table from main Lua VM stack", .{ .lua_type = vm.typeOf(INDEX) });
    if (!userdataMetatableIs(vm, INDEX, "Index")) report.lua.err(vm, error.FfiIndexIndexIndexExpectedIndexMetatable, "Index argument should be a table with the ffi.Index metatable", .{ .src = .{} });
    if (vm.typeOf(NAME) != .string) report.lua.err(vm, error.FfiIndexIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAME) });
    const name = vm.toString(NAME) catch |err| report.fatal(err, "Occured when reading name argument from main Lua VM stack", .{});

    if (!self.index.contains(name)) report.lua.err(vm, error.FfiIndexIndexUnknownNamespace, "This namespace does not exist", .{ .key = name });

    const TOP_OF_STACK = -1;
    const FFI_CNAMESPACETABLE_INSTANCE_NPOS = -2;
    const FFITABLE_NPOS = -2;
    vm.newTable();
    _ = vm.pushString(name);
    vm.setField(FFI_CNAMESPACETABLE_INSTANCE_NPOS, "__name");

    pushFfiTable(vm);
    _ = vm.getField(TOP_OF_STACK, "CNamespace");
    vm.remove(FFITABLE_NPOS);
    vm.setMetatable(FFI_CNAMESPACETABLE_INSTANCE_NPOS);

    return 1;
}
