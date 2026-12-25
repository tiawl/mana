//! Aggregate indexing, pointer arithmetic, vector ops, and cdata metamethods for mana FFI.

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

pub fn cdataItem(self: anytype, vm: *zlua.Lua, cd: *const CData, index: i64) CData {
    _ = self;
    const item_ct: *CType = switch (cd.ctype.inner) {
        .array => |a| a.item,
        .vector => |v| v.item,
        .pointer => |p| p.item,
        else => report.lua.err(vm, error.FfiCdataItemNotIndexable, "cdata is not an array, vector or pointer", .{ .type = @tagName(cd.ctype.inner) }),
    };

    switch (cd.ctype.inner) {
        .array => |a| {
            // Fixed arrays use static len; incomplete arrays (VLA) use per-object vla_len when present.
            const bound: ?u64 = if (a.len != 0) a.len else cd.vla_len;
            if (bound) |len| {
                if (index < 0 or @as(u64, @intCast(index)) >= len) report.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = len });
            }
        },
        .vector => |v| if (index < 0 or @as(u64, @intCast(index)) >= v.len) report.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = v.len }),
        else => {},
    }

    const item_size = item_ct.sizeOf();
    if (item_size == 0) report.fatal(error.FfiCdataItemZeroSize, "cannot index zero-sized element type", .{});

    const base: [*]u8 = switch (cd.ctype.inner) {
        .array, .vector => @ptrCast(@constCast(cd.value)),
        .pointer => blk: {
            // align(1): pointer cdata may be an interior view (e.g. array of pointers).
            const ptr = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
            if (ptr == null) report.lua.err(vm, error.FfiCdataItemNullPointer, "cannot index a null pointer", .{});
            break :blk @ptrCast(@constCast(ptr.?));
        },
        else => unreachable,
    };

    const byte_off: isize = @as(isize, @intCast(index)) *% @as(isize, @intCast(item_size));
    const elem_ptr: [*]u8 = if (byte_off >= 0) base + @as(usize, @intCast(byte_off)) else base - @as(usize, @intCast(-byte_off));
    return .{ .value = @ptrCast(elem_ptr), .ctype = item_ct };
}

pub fn isAnonymousFieldName(name: []const u8) bool {
    return name.len == 0 or name[0] == '(';
}

pub fn findFieldInRecord(record: CType.Record, name: []const u8, base_offset: usize) ?struct { ctype: *CType, offset: usize } {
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

pub fn tryCdataField(self: anytype, cd: *const CData, name: []const u8) ?CData {
    _ = self;
    // Field access only on struct/union values; do not auto-deref pointers.
    const record: CType.Record = switch (cd.ctype.inner) {
        .@"struct", .@"union" => |r| r,
        else => return null,
    };
    const base: [*]u8 = @ptrCast(@constCast(cd.value));

    const found = findFieldInRecord(record, name, 0) orelse return null;
    var child: CData = .{ .value = @ptrCast(base + found.offset), .ctype = found.ctype };
    // Propagate VLS trailing length onto the flexible array field view so
    // #field / bounds checks / typeinfo(field) observe the runtime length.
    if (cd.vla_len != null and CData.ctypeIsVls(cd.ctype)) {
        if (CData.flexibleField(cd.ctype)) |flex| {
            if (found.offset == flex.offset and found.ctype.inner == .array and found.ctype.inner.array.len == 0) child.vla_len = cd.vla_len;
        }
    }
    return child;
}

pub const FieldAccessKind = enum { record, not_record };

pub fn fieldAccessKind(cd: *const CData) FieldAccessKind {
    // Field access only on struct/union values; do not auto-deref pointers.
    return switch (cd.ctype.inner) {
        .@"struct", .@"union" => .record,
        else => .not_record,
    };
}

pub fn formatCTypeName(ct: *const CType, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    // Prefer user-declared names with kind-appropriate prefixes:
    //   struct point2 / union i32f32 / enum color / int __vector[4] v4si
    // Plain typedef aliases (int32_t, ...) print as the alias alone.
    if (ct.display_name) |dn| {
        if (dn.len > 0) {
            switch (ct.inner) {
                .@"struct" => {
                    try writer.print("struct {s}", .{dn});
                    return;
                },
                .@"union" => {
                    try writer.print("union {s}", .{dn});
                    return;
                },
                .@"enum" => {
                    try writer.print("enum {s}", .{dn});
                    return;
                },
                .vector => |v| {
                    try formatCTypeNameCanonical(v.item, writer);
                    try writer.print(" __vector[{d}] {s}", .{ v.len, dn });
                    return;
                },
                else => {
                    try writer.writeAll(dn);
                    return;
                },
            }
        }
    }
    try formatCTypeNameCanonical(ct, writer);
}

// Canonical C spelling (no display_name).
pub fn formatCTypeNameCanonical(ct: *const CType, writer: *std.Io.Writer) std.Io.Writer.Error!void {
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
            // No space before brackets: int[4], int[]
            if (a.len == 0) {
                try writer.writeAll("[]");
            } else try writer.print("[{d}]", .{a.len});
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
        .va_list => try writer.writeAll("va_list"),
    }
}

// Max nesting depth for aggregate table pretty-printing.
const tostring_max_depth: u32 = 4;
// Max array/vector elements printed before truncating with "...".
const tostring_max_elems: usize = 64;

// Write the value part of a cdata tostring (no "cdata<T>: " prefix).
// Aggregates are rendered as Lua-table-like literals with nested support:
//   { x = 1, y = 2 }
//   { 10, 20, 30 }
//   { 1.0, 2.0, 3.0, 4.0 }   -- vectors, element-wise
pub fn formatCDataValue(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
    if (depth > tostring_max_depth) {
        try writer.writeAll("{...}");
        return;
    }
    switch (cd.ctype.inner) {
        .bool => {
            const v = @as(*align(1) const u8, @ptrCast(cd.value)).* != 0;
            try writer.print("{}", .{v});
        },
        .int => |i| {
            if (i == .long_long) {
                const v = @as(*align(1) const i64, @ptrCast(cd.value)).*;
                try writer.print("{d}", .{v});
                return;
            }
            if (i == .ulong_long) {
                const v = @as(*align(1) const u64, @ptrCast(cd.value)).*;
                try writer.print("{d}", .{v});
                return;
            }
            const signed = switch (i) {
                .char, .schar, .short, .int, .long, .long_long, .int24, .int128 => true,
                else => false,
            };
            if (readCDataInteger(cd, i)) |v| {
                if (signed) {
                    try writer.print("{d}", .{v});
                } else try writer.print("{d}", .{@as(u64, @bitCast(v))});
            } else |_| try writer.print("0x{x}", .{@intFromPtr(cd.value)});
        },
        .float => |f| {
            // Always show at least one decimal place (2.0, 45.0) so whole
            // numbers are visually distinct from integers.
            switch (f) {
                .float => {
                    const v = @as(*align(1) const f32, @ptrCast(cd.value)).*;
                    try writer.print("{d}", .{v});
                },
                .double => {
                    const v = @as(*align(1) const f64, @ptrCast(cd.value)).*;
                    try writer.print("{d}", .{v});
                },
                .long_double => {
                    const v: f64 = @floatCast(@as(*align(1) const c_longdouble, @ptrCast(cd.value)).*);
                    try writer.print("{d}", .{v});
                },
                else => try writer.print("0x{x}", .{@intFromPtr(cd.value)}),
            }
        },
        .@"enum" => |e| {
            const tag_int = switch (e.tag.inner) {
                .int => |ti| ti,
                else => .int,
            };
            if (readCDataInteger(cd, tag_int)) |v| {
                for (e.fields) |field| {
                    if (field.value == v) {
                        try writer.writeAll(field.name);
                        return;
                    }
                }
                try writer.print("{d}", .{v});
            } else |_| try writer.print("0x{x}", .{@intFromPtr(cd.value)});
        },
        .pointer, .null => {
            const ptr_val = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
            const addr: usize = @intFromPtr(ptr_val);
            if (addr == 0) {
                try writer.writeAll("NULL");
            } else try writer.print("0x{x}", .{addr});
        },
        .func => try writer.print("0x{x}", .{@intFromPtr(cd.value)}),
        .void, .va_list => try writer.print("0x{x}", .{@intFromPtr(cd.value)}),
        .array, .vector => try formatCDataSequence(cd, writer, depth),
        .@"struct", .@"union" => try formatCDataRecord(cd, writer, depth),
    }
}

// Write a nested value as a full "cdata<TYPE> value" (no colon).
pub fn formatCDataNested(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
    var name_buf: [256]u8 = undefined;
    var name_writer: std.Io.Writer = .fixed(&name_buf);
    formatCTypeName(cd.ctype, &name_writer) catch {};
    const type_name = name_writer.buffer[0..name_writer.end];
    const display_type: []const u8 = switch (cd.ctype.inner) {
        .int => |i| if (i == .long_long) "int64_t" else if (i == .ulong_long) "uint64_t" else type_name,
        else => type_name,
    };
    try writer.print("cdata<{s}> ", .{display_type});
    try formatCDataValue(cd, writer, depth);
}

// Element-wise dump of array / vector contents as
// `{ cdata<T> v0, cdata<T> v1, ... }`.
pub fn formatCDataSequence(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
    const item_ct: *CType, const len: u64 = switch (cd.ctype.inner) {
        .array => |a| .{ a.item, if (a.len != 0) a.len else (cd.vla_len orelse 0) },
        .vector => |v| .{ v.item, v.len },
        else => unreachable,
    };
    try writer.writeAll("{ ");
    if (len == 0) {
        try writer.writeAll("}");
        return;
    }
    const elem_sz = item_ct.sizeOf();
    const base: [*]const u8 = @ptrCast(cd.value);
    const nprint: usize = @min(@as(usize, @intCast(len)), tostring_max_elems);
    var i: usize = 0;
    while (i < nprint) : (i += 1) {
        if (i > 0) try writer.writeAll(", ");
        const child: CData = .{
            .ctype = item_ct,
            .value = @ptrCast(base + i * elem_sz),
        };
        try formatCDataNested(&child, writer, depth + 1);
    }
    if (@as(usize, @intCast(len)) > nprint) try writer.writeAll(", ...");
    try writer.writeAll(" }");
}

// Struct / union dump as `{ field = cdata<T> value, ... }`.
// Unions show only the active member (last written via union_new_index),
// or the first named field when none has been written yet.
pub fn formatCDataRecord(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
    const rec: CType.Record = switch (cd.ctype.inner) {
        .@"struct", .@"union" => |r| r,
        else => unreachable,
    };
    try writer.writeAll("{ ");
    var first = true;
    const base: [*]const u8 = @ptrCast(cd.value);
    const active = if (rec.is_union) cd.active_union_field else null;

    for (rec.fields) |field| {
        // Unions: only the active (or first named) field.
        if (rec.is_union) {
            if (active) |an| {
                if (!std.mem.eql(u8, field.name, an)) continue;
            } else if (isAnonymousFieldName(field.name)) continue;
        }

        // Flexible array trailing member: show length hint, not contents.
        if (field.type.inner == .array and field.type.inner.array.len == 0) {
            if (!first) try writer.writeAll(", ");
            first = false;
            try writer.print("{s} = [{d}]", .{ field.name, cd.vla_len orelse 0 });
            if (rec.is_union) break;
            continue;
        }
        if (isAnonymousFieldName(field.name)) {
            switch (field.type.inner) {
                .@"struct", .@"union" => {
                    const nested: CData = .{
                        .ctype = field.type,
                        .value = @ptrCast(base + field.offset),
                    };
                    if (!first) try writer.writeAll(", ");
                    first = false;
                    try writer.writeAll("[anon] = ");
                    try formatCDataNested(&nested, writer, depth + 1);
                },
                else => {},
            }
            continue;
        }
        if (!first) try writer.writeAll(", ");
        first = false;
        try writer.print("{s} = ", .{field.name});
        const child: CData = .{
            .ctype = field.type,
            .value = @ptrCast(base + field.offset),
        };
        try formatCDataNested(&child, writer, depth + 1);
        if (rec.is_union) break;
    }
    try writer.writeAll(" }");
}

// tostring format (no colon after the type):
//   cdata<int> 5
//   cdata<struct point2> { x = cdata<int> 10, y = cdata<int> -20 }
//   cdata<int __vector[4] v4si> { cdata<int> 10, cdata<int> 20, ... }
//   cdata<int[4]> { cdata<int> 10, ... }
pub fn formatCDataString(cd: *const CData, out_buf: *[1024]u8) []const u8 {
    var name_buf: [256]u8 = undefined;
    var name_writer: std.Io.Writer = .fixed(&name_buf);
    formatCTypeName(cd.ctype, &name_writer) catch {};
    const type_name = name_writer.buffer[0..name_writer.end];

    const display_type: []const u8 = switch (cd.ctype.inner) {
        .int => |i| if (i == .long_long) "int64_t" else if (i == .ulong_long) "uint64_t" else type_name,
        else => type_name,
    };

    var val_buf: [768]u8 = undefined;
    var val_writer: std.Io.Writer = .fixed(&val_buf);
    formatCDataValue(cd, &val_writer, 0) catch {};
    const value_str = val_writer.buffer[0..val_writer.end];

    return std.fmt.bufPrint(out_buf, "cdata<{s}> {s}", .{ display_type, value_str }) catch return "cdata<?>";
}

// Resolve the effective metatable field for a cdata and push it if present.
// Lookup order (first non-nil field wins):
//   1. Exact CType.metatable_ref (mutable; highest priority while set)
//   2. First matching predicate metatype (registration order)
// A missing field in the exact metatable falls through to predicates so that
// a type-specific __tostring does not block a global __add from a predicate.
// True leaves the field on the stack; false leaves the stack unchanged.
pub fn getMetatypeField(self: anytype, vm: *zlua.Lua, cd: *const CData, name: [:0]const u8) bool {
    // 1. Exact per-CType metatable (only if the requested field is present)
    const exact_ref = cd.ctype.metatable_ref;
    if (exact_ref != 0 and exact_ref != zlua.no_ref) {
        _ = vm.getIndexRaw(zlua.registry_index, exact_ref);
        if (vm.typeOf(-1) == .table) {
            _ = vm.getField(-1, name);
            vm.remove(-2); // drop mt, leave field
            if (vm.typeOf(-1) != .nil) return true;
            vm.pop(1); // field absent -> fall through to predicates
        } else vm.pop(1);
    }

    // 2. Predicate metatypes (first match that defines the field wins)
    for (self.predicate_metatypes.items) |entry| {
        if (entry.predicate_ref == 0 or entry.predicate_ref == zlua.no_ref) continue;
        if (entry.mt_ref == 0 or entry.mt_ref == zlua.no_ref) continue;

        // Call predicate(ct) -> boolean. Protect against Lua errors.
        const top_before = vm.getTop();
        _ = vm.getIndexRaw(zlua.registry_index, entry.predicate_ref);
        if (vm.typeOf(-1) != .function) {
            vm.setTop(top_before);
            continue;
        }
        // Push the CType as the single argument.
        cd.ctype.push(vm);
        vm.protectedCall(.{ .args = 1, .results = 1 }) catch {
            // Predicate raised: treat as non-match and continue.
            vm.setTop(top_before);
            continue;
        };
        const matches = (vm.typeOf(-1) == .boolean) and vm.toBoolean(-1);
        vm.setTop(top_before);
        if (!matches) continue;

        // Predicate matched: fetch the field from this metatable.
        _ = vm.getIndexRaw(zlua.registry_index, entry.mt_ref);
        if (vm.typeOf(-1) != .table) {
            vm.pop(1);
            continue;
        }
        _ = vm.getField(-1, name);
        vm.remove(-2); // drop mt, leave field
        if (vm.typeOf(-1) != .nil) return true;
        vm.pop(1); // field absent on this predicate mt -> try next
    }

    return false;
}

pub fn cdataToString(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiCdataToStringMissingArg, "tostring expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiCdataToStringBadArg, "tostring expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for __tostring", .{});

    if (self.getMetatypeField(vm, cd, "__tostring")) {
        if (vm.typeOf(-1) == .function) {
            vm.pushValue(ARG);
            vm.call(.{ .args = 1, .results = 1 });
            return 1;
        }
        vm.pop(1);
    }

    var out_buf: [1024]u8 = undefined;
    const s = formatCDataString(cd, &out_buf);
    _ = vm.pushString(s);
    return 1;
}

// CData.__index: use metatype __index (function call or table index).
pub fn cdataIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiCdataIndexMissingArgs, "cdata __index expects a CData and a key", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiCdataIndexExpectedCData, "cdata __index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for __index", .{});

    if (self.getMetatypeField(vm, cd, "__index")) {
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
    report.lua.err(vm, error.FfiCdataIndexNoMetamethod, "no metatype __index for cdata", .{ .type = @tagName(cd.ctype.inner) });
}

// CData.__newindex: use metatype __newindex (function call or table store).
pub fn cdataNewIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    const VALUE = 3;
    if (vm.getTop() < 3) report.lua.err(vm, error.FfiCdataNewIndexMissingArgs, "cdata __newindex expects a CData, a key and a value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiCdataNewIndexExpectedCData, "cdata __newindex first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for __newindex", .{});

    if (self.getMetatypeField(vm, cd, "__newindex")) {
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
    report.lua.err(vm, error.FfiCdataNewIndexNoMetamethod, "no metatype __newindex for cdata", .{ .type = @tagName(cd.ctype.inner) });
}

pub const BinaryOp = enum { __add, __sub, __mul, __div, __mod, __pow, __concat, __eq, __lt, __le, __band, __bor, __bxor, __shl, __shr };

// Call metatype binary op (__add, __eq, ...). Missing __eq falls back to identity;
// other missing operators raise.
pub fn cdataBinaryOp(self: anytype, vm: *zlua.Lua, op: BinaryOp) i32 {
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiCdataBinOpMissingArgs, "cdata binary operator expects two arguments", .{ .op = op });
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiCdataBinOpExpectedCData, "cdata binary operator first argument expects a CData userdata", .{ .op = op, .lua_type = vm.typeOf(A) });

    const cd = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting CData userdata for binary op", .{});

    if (self.getMetatypeField(vm, cd, @tagName(op))) {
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

    report.lua.err(vm, error.FfiCdataBinOpNoMetamethod, "no metatype metamethod for cdata binary operator", .{ .op = op, .type = @tagName(cd.ctype.inner) });
}

// Call metatype unary op (__unm, __len, __bnot).
pub const UnaryOp = enum { __len, __unm, __bnot };

pub fn cdataUnaryOp(self: anytype, vm: *zlua.Lua, op: UnaryOp) i32 {
    const A = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiCdataUnaryOpMissingArgs, "cdata unary operator expects one argument", .{ .op = op });
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiCdataUnaryOpExpectedCData, "cdata unary operator expects a CData userdata", .{ .op = op, .lua_type = vm.typeOf(A) });

    const cd = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting CData userdata for unary op", .{});

    if (self.getMetatypeField(vm, cd, @tagName(op))) {
        if (vm.typeOf(-1) == .function) {
            vm.pushValue(A);
            vm.call(.{ .args = 1, .results = 1 });
            return 1;
        }
        vm.pop(1);
    }

    // Default __len for arrays / vectors / VLAs: element count.
    // Fixed arrays use the static length; incomplete arrays use the
    // per-object vla_len recorded at ffi.cdata(vla_ctype, nelem) time.
    if (op == .__len) {
        if (cd.elementCount()) |n| {
            vm.pushInteger(@intCast(n));
            return 1;
        }
    }

    report.lua.err(vm, error.FfiCdataUnaryOpNoMetamethod, "no metatype metamethod for cdata unary operator", .{ .op = op, .type = @tagName(cd.ctype.inner) });
}

// CData.__call: invoke metatype __call with the original arguments.
pub fn cdataCall(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiCdataCallMissingArgs, "cdata __call expects a CData", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiCdataCallExpectedCData, "cdata __call first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for __call", .{});

    if (self.getMetatypeField(vm, cd, "__call")) {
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
    report.lua.err(vm, error.FfiCdataCallNoMetamethod, "no metatype __call for cdata", .{ .type = @tagName(cd.ctype.inner) });
}

pub fn arrIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiArrindexMissingArgs, "ffi.arr_index expects a CData and an integer index", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiArrindexCdataExpectedCData, "ffi.arr_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .number) report.lua.err(vm, error.FfiArrindexKeyExpectedNumber, "ffi.arr_index index must be an integer", .{ .lua_type = vm.typeOf(KEY) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.arr_index", .{});

    if (cd.ctype.inner != .array) report.lua.err(vm, error.FfiArrindexNotArray, "ffi.arr_index expects an array cdata", .{ .type = @tagName(cd.ctype.inner) });
    const index = vm.toInteger(KEY) catch |err| report.fatal(err, "Occured when reading index for ffi.arr_index", .{});
    const child = self.cdataItem(vm, cd, index);
    child.push(vm);
    return 1;
}

// Field access for struct cdata by name.
pub fn structIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiStructindexMissingArgs, "ffi.struct_index expects a CData and a field name string", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiStructindexCdataExpectedCData, "ffi.struct_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .string) report.lua.err(vm, error.FfiStructindexKeyExpectedString, "ffi.struct_index field name must be a string", .{ .lua_type = vm.typeOf(KEY) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.struct_index", .{});
    if (cd.ctype.inner != .@"struct") report.lua.err(vm, error.FfiStructindexNotStruct, "ffi.struct_index expects a struct cdata", .{ .type = @tagName(cd.ctype.inner) });

    const name = vm.toString(KEY) catch |err| report.fatal(err, "Occured when reading field name for ffi.struct_index", .{});
    if (self.tryCdataField(cd, name)) |child| {
        child.push(vm);
        return 1;
    }
    report.lua.err(vm, error.FfiStructindexFieldNotFound, "unknown field on struct cdata", .{ .name = name });
}

// Field access for union cdata by name.
pub fn unionIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiUnionindexMissingArgs, "ffi.union_index expects a CData and a field name string", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiUnionindexCdataExpectedCData, "ffi.union_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .string) report.lua.err(vm, error.FfiUnionindexKeyExpectedString, "ffi.union_index field name must be a string", .{ .lua_type = vm.typeOf(KEY) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.union_index", .{});
    if (cd.ctype.inner != .@"union") report.lua.err(vm, error.FfiUnionindexNotUnion, "ffi.union_index expects a union cdata", .{ .type = @tagName(cd.ctype.inner) });

    const name = vm.toString(KEY) catch |err| report.fatal(err, "Occured when reading field name for ffi.union_index", .{});
    if (self.tryCdataField(cd, name)) |child| {
        child.push(vm);
        return 1;
    }
    report.lua.err(vm, error.FfiUnionindexFieldNotFound, "unknown field on union cdata", .{ .name = name });
}

pub fn vecIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiVecindexMissingArgs, "ffi.vec_index expects a CData and an integer index", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiVecindexCdataExpectedCData, "ffi.vec_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .number) report.lua.err(vm, error.FfiVecindexKeyExpectedNumber, "ffi.vec_index index must be an integer", .{ .lua_type = vm.typeOf(KEY) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.vec_index", .{});

    if (cd.ctype.inner != .vector) report.lua.err(vm, error.FfiVecindexNotVector, "ffi.vec_index expects a vector cdata", .{ .type = @tagName(cd.ctype.inner) });
    const index = vm.toInteger(KEY) catch |err| report.fatal(err, "Occured when reading index for ffi.vec_index", .{});
    const child = self.cdataItem(vm, cd, index);
    child.push(vm);
    return 1;
}

// Write a Lua value (or compatible CData / table for aggregates) into a
// child CData view. Tables on aggregates go through initCDataFromArgs;
// everything else uses CData.set.
pub fn writeChildValue(self: anytype, vm: *zlua.Lua, child: *const CData, value_index: i32) void {
    if (vm.typeOf(value_index) == .table) {
        switch (child.ctype.inner) {
            .@"struct", .@"union", .array, .vector => {
                self.initCDataFromArgs(vm, child, value_index, value_index);
                return;
            },
            else => {},
        }
    }
    child.set(vm, value_index);
}

// Write into an array element: ffi.arr_new_index(arr, index, value).
// Value must be CData (no plain Lua numbers/strings/tables).
pub fn arrNewIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    const VALUE = 3;
    if (vm.getTop() < 3) report.lua.err(vm, error.FfiArrnewindexMissingArgs, "ffi.arr_new_index expects a CData, an integer index and a CData value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiArrnewindexCdataExpectedCData, "ffi.arr_new_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .number) report.lua.err(vm, error.FfiArrnewindexKeyExpectedNumber, "ffi.arr_new_index index must be an integer", .{ .lua_type = vm.typeOf(KEY) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiArrnewindexValueExpectedCData, "ffi.arr_new_index value argument expects a CData userdata", .{ .lua_type = vm.typeOf(VALUE) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.arr_new_index", .{});
    if (cd.ctype.inner != .array) report.lua.err(vm, error.FfiArrnewindexNotArray, "ffi.arr_new_index expects an array cdata", .{ .type = @tagName(cd.ctype.inner) });

    const index = vm.toInteger(KEY) catch |err| report.fatal(err, "Occured when reading index for ffi.arr_new_index", .{});
    const child = self.cdataItem(vm, cd, index);
    self.writeChildValue(vm, &child, VALUE);
    return 0;
}

// Write into the pointer element: ffi.ptr_new_deref(ptr, value).
// Value must be CData (no plain Lua numbers/strings/tables).
pub fn ptrNewDeref(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const VALUE = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrnewderefMissingArgs, "ffi.ptr_new_deref expects a CData and a CData value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiPtrnewderefCdataExpectedCData, "ffi.ptr_new_deref first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiPtrnewderefValueExpectedCData, "ffi.ptr_new_deref value argument expects a CData userdata", .{ .lua_type = vm.typeOf(VALUE) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.ptr_new_deref", .{});
    if (cd.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrnewindexNotPointer, "ffi.ptr_new_deref expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) });

    const child = self.cdataItem(vm, cd, 0);
    self.writeChildValue(vm, &child, VALUE);
    return 0;
}

// Write into a struct field: ffi.struct_new_index(st, "field", value).
// Value must be CData (no plain Lua numbers/strings/tables).

pub fn structNewIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    const VALUE = 3;
    if (vm.getTop() < 3) report.lua.err(vm, error.FfiStructnewindexMissingArgs, "ffi.struct_new_index expects a CData, a field name string and a CData value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiStructNewindexCdataExpectedCData, "ffi.struct_new_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .string) report.lua.err(vm, error.FfiStructnewindexKeyExpectedString, "ffi.struct_new_index field name must be a string", .{ .lua_type = vm.typeOf(KEY) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiStructnewindexValueExpectedCData, "ffi.struct_new_index value argument expects a CData userdata", .{ .lua_type = vm.typeOf(VALUE) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.struct_new_index", .{});
    if (cd.ctype.inner != .@"struct") report.lua.err(vm, error.FfiStructnewindexNotStruct, "ffi.struct_new_index expects a struct cdata", .{ .type = @tagName(cd.ctype.inner) });

    const name = vm.toString(KEY) catch |err| report.fatal(err, "Occured when reading field name for ffi.struct_new_index", .{});
    if (self.tryCdataField(cd, name)) |child| {
        self.writeChildValue(vm, &child, VALUE);
        return 0;
    }
    report.lua.err(vm, error.FfiStructnewindexFieldNotFound, "unknown field on struct cdata", .{ .name = name });
}

// Write into a union field: ffi.union_new_index(u, "field", value).
// Value must be CData (no plain Lua numbers/strings/tables).
pub fn unionNewIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    const VALUE = 3;
    if (vm.getTop() < 3) report.lua.err(vm, error.FfiUnionnewindexMissingArgs, "ffi.union_new_index expects a CData, a field name string and a CData value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiUnionnewindexCdataExpectedCData, "ffi.union_new_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .string) report.lua.err(vm, error.FfiUnionnewindexKeyExpectedString, "ffi.union_new_index field name must be a string", .{ .lua_type = vm.typeOf(KEY) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiUnionnewindexValueExpectedCData, "ffi.union_new_index value argument expects a CData userdata", .{ .lua_type = vm.typeOf(VALUE) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.union_new_index", .{});
    if (cd.ctype.inner != .@"union") report.lua.err(vm, error.FfiUnionnewindexNotUnion, "ffi.union_new_index expects a union cdata", .{ .type = @tagName(cd.ctype.inner) });

    const name = vm.toString(KEY) catch |err| report.fatal(err, "Occured when reading field name for ffi.union_new_index", .{});
    if (self.tryCdataField(cd, name)) |child| {
        self.writeChildValue(vm, &child, VALUE);
        // Remember the active member for tostring (alias the stable field
        // name stored on the CType when possible).
        cd.active_union_field = blk: {
            if (cd.ctype.inner == .@"union") {
                for (cd.ctype.inner.@"union".fields) |f| {
                    if (std.mem.eql(u8, f.name, name)) break :blk f.name;
                }
            }
            break :blk name;
        };
        return 0;
    }
    report.lua.err(vm, error.FfiUnionnewindexFieldNotFound, "unknown field on union cdata", .{ .name = name });
}

// Write into a vector lane: ffi.vec_new_index(vec, index, value).
// Value must be CData (no plain Lua numbers/strings/tables).
pub fn vecNewIndex(self: anytype, vm: *zlua.Lua) i32 {
    const CDATA = 1;
    const KEY = 2;
    const VALUE = 3;
    if (vm.getTop() < 3) report.lua.err(vm, error.FfiVecnewindexMissingArgs, "ffi.vec_new_index expects a CData, an integer index and a CData value", .{});
    if (!CData.is(vm, CDATA)) report.lua.err(vm, error.FfiVecnewindexCdataExpectedCData, "ffi.vec_new_index first argument expects a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });
    if (vm.typeOf(KEY) != .number) report.lua.err(vm, error.FfiVecnewindexKeyExpectedNumber, "ffi.vec_new_index index must be an integer", .{ .lua_type = vm.typeOf(KEY) });
    if (!CData.is(vm, VALUE)) report.lua.err(vm, error.FfiVecnewindexValueExpectedCData, "ffi.vec_new_index value argument expects a CData userdata", .{ .lua_type = vm.typeOf(VALUE) });

    const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.vec_new_index", .{});
    if (cd.ctype.inner != .vector) report.lua.err(vm, error.FfiVecnewindexNotVector, "ffi.vec_new_index expects a vector cdata", .{ .type = @tagName(cd.ctype.inner) });

    const index = vm.toInteger(KEY) catch |err| report.fatal(err, "Occured when reading index for ffi.vec_new_index", .{});
    const child = self.cdataItem(vm, cd, index);
    self.writeChildValue(vm, &child, VALUE);
    return 0;
}

// ---- Native vector arithmetic (element-wise) ----
//
// Operates on GCC vector_size / ext_vector cdata.  Both operands of binary
// ops must be vectors of the same length (and compatible element size).
// Scalar operands (Lua numbers or scalar cdata) are not accepted and are
// not splatted.  Results are newly allocated vector cdata of the same
// type as the left operand.
//
// Integer lanes use two's-complement wraparound; float lanes use IEEE
// arithmetic.  Division/modulo by zero raises.  Bitwise ops and shifts
// are integer-only.
//
// Performance: for common power-of-two lengths (2/4/8/16) and element
// types (i8..i64, u8..u64, f32, f64) the add/sub/mul/bitwise/unary paths
// go through Zig `@Vector` so the backend can emit SIMD instructions.
// Less common lengths, div/mod (per-lane zero checks), pow and shifts
// still use the portable scalar loop below.

pub const VecOp = enum { add, sub, mul, div, mod, unm, pow, band, bor, bxor, bnot, shl, shr };

pub fn vecRequireVector(vm: *zlua.Lua, index: i32, what: []const u8) *CData {
    if (!CData.is(vm, index)) report.lua.err(vm, error.FfiVecExpectedVector, "vector arithmetic expects vector cdata", .{ .op = what, .lua_type = vm.typeOf(index) });
    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "vector arithmetic CData", .{});
    if (cd.ctype.inner != .vector) report.lua.err(vm, error.FfiVecExpectedVector, "vector arithmetic expects vector cdata", .{ .op = what, .type = @tagName(cd.ctype.inner) });
    return cd;
}

pub fn vecAllocResult(self: anytype, vm: *zlua.Lua, ct: *CType) CData {
    _ = vm;
    const sz = ct.sizeOf();
    const al = ct.alignOf();
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, al, if (sz == 0) 1 else sz) catch |err| report.fatal(err, "alloc vector result", .{});
    @memset(mem, 0);
    var cd: CData = undefined;
    cd.init(ct, mem.ptr);
    // CType retain is performed by CData.push.
    return cd;
}

// Load N elements of T from possibly-unaligned storage into a Zig vector.
// Only the active N*@sizeOf(T) bytes are copied: @Vector types may be
// padded to a larger SIMD-register size, so @sizeOf(@Vector(N,T)) can
// exceed the logical payload.
pub fn vecLoad(comptime N: usize, comptime T: type, src: [*]const u8) @Vector(N, T) {
    var tmp: @Vector(N, T) = undefined;
    const nbytes = comptime N * @sizeOf(T);
    @memcpy(std.mem.asBytes(&tmp)[0..nbytes], src[0..nbytes]);
    return tmp;
}

// Store a Zig vector into possibly-unaligned storage (active bytes only).
pub fn vecStore(comptime N: usize, comptime T: type, dst: [*]u8, v: @Vector(N, T)) void {
    const nbytes = comptime N * @sizeOf(T);
    @memcpy(dst[0..nbytes], std.mem.asBytes(&v)[0..nbytes]);
}

// SIMD binary op for a fixed length/element type.  Returns true when the
// operation was handled (caller must still push the result).
pub fn vecBinarySimd(comptime N: usize, comptime T: type, op: VecOp, a_base: [*]const u8, b_base: ?[*]const u8, scalar_bits: i64, scalar_f64: f64, out: [*]u8) bool {
    // Only the ops that map cleanly onto hardware vector ALUs with the
    // same semantics as the scalar loop.  Integer *and* float div/mod need
    // per-lane zero checks (scalar path raises); pow has no vector form;
    // shifts need masking of the shift amount - keep those on the scalar path.
    const is_int = @typeInfo(T) == .int;
    const av = vecLoad(N, T, a_base);
    const bv: @Vector(N, T) = if (b_base) |bb|
        vecLoad(N, T, bb)
    else blk: {
        if (T == f32) {
            break :blk @as(@Vector(N, T), @splat(@as(T, @floatCast(scalar_f64))));
        } else if (T == f64) {
            break :blk @as(@Vector(N, T), @splat(@as(T, scalar_f64)));
        } else if (is_int) {
            const ti = @typeInfo(T).int;
            break :blk @as(@Vector(N, T), @splat(@as(T, @truncate(if (ti.signedness == .signed) scalar_bits else @as(u64, @bitCast(scalar_bits))))));
        } else unreachable;
    };

    // Integer lanes must wrap (two's-complement), matching the scalar path
    // and C/LuaJIT semantics.  Plain +/-/ * trap on overflow in Zig safety
    // modes, so use the wrapping forms for integers; floats keep IEEE ops.
    const rv: @Vector(N, T) = switch (op) {
        .add => if (is_int) av +% bv else av + bv,
        .sub => if (is_int) av -% bv else av - bv,
        .mul => if (is_int) av *% bv else av * bv,
        .band => if (is_int) av & bv else return false,
        .bor => if (is_int) av | bv else return false,
        .bxor => if (is_int) av ^ bv else return false,
        else => return false,
    };
    vecStore(N, T, out, rv);
    return true;
}

// SIMD unary op for a fixed length/element type.
pub fn vecUnarySimd(comptime N: usize, comptime T: type, op: VecOp, a_base: [*]const u8, out: [*]u8) bool {
    const is_int = @typeInfo(T) == .int;
    const av = vecLoad(N, T, a_base);
    const rv: @Vector(N, T) = switch (op) {
        // Integer negation must wrap.  Zig rejects unary `-` on unsigned
        // types, so use two's-complement (~x + 1) there; signed uses -%.
        .unm => if (is_int)
            (if (@typeInfo(T).int.signedness == .unsigned)
                ~av +% @as(@Vector(N, T), @splat(1))
            else
                -%av)
        else
            -av,
        .bnot => if (is_int) ~av else return false,
        else => return false,
    };
    vecStore(N, T, out, rv);
    return true;
}

// Dispatch SIMD for the common (len x element) pairs.  Returns true when
// the result has been written to `out` and the caller can push & return.
pub fn tryVecBinarySimd(len: u64, elem: *const CType, op: VecOp, a_base: [*]const u8, b_base: ?[*]const u8, scalar_bits: i64, scalar_f64: f64, out: [*]u8) bool {
    // Restrict to power-of-two lengths that map well to hardware vectors.
    if (len != 2 and len != 4 and len != 8 and len != 16) return false;

    switch (elem.inner) {
        .float => |f| switch (f) {
            .float => return switch (len) {
                2 => vecBinarySimd(2, f32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                4 => vecBinarySimd(4, f32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                8 => vecBinarySimd(8, f32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                16 => vecBinarySimd(16, f32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                else => false,
            },
            .double => return switch (len) {
                2 => vecBinarySimd(2, f64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                4 => vecBinarySimd(4, f64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                8 => vecBinarySimd(8, f64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                else => false, // 16xf64 is uncommon / wide
            },
            else => return false,
        },
        .int => |si| {
            // Map C integer kinds onto fixed-width Zig types of the same size.
            // long/ulong follow the host width (we only SIMD the 32/64-bit cases).
            return switch (si) {
                .char, .schar => switch (len) {
                    2 => vecBinarySimd(2, i8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, i8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .uchar => switch (len) {
                    2 => vecBinarySimd(2, u8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, u8, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .short => switch (len) {
                    2 => vecBinarySimd(2, i16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, i16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .ushort => switch (len) {
                    2 => vecBinarySimd(2, u16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, u16, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .int => switch (len) {
                    2 => vecBinarySimd(2, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .uint => switch (len) {
                    2 => vecBinarySimd(2, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .long => if (@sizeOf(c_long) == 8) switch (len) {
                    2 => vecBinarySimd(2, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                } else if (@sizeOf(c_long) == 4) switch (len) {
                    2 => vecBinarySimd(2, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, i32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                } else false,
                .ulong => if (@sizeOf(c_ulong) == 8) switch (len) {
                    2 => vecBinarySimd(2, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                } else if (@sizeOf(c_ulong) == 4) switch (len) {
                    2 => vecBinarySimd(2, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    16 => vecBinarySimd(16, u32, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                } else false,
                .long_long => switch (len) {
                    2 => vecBinarySimd(2, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, i64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                .ulong_long => switch (len) {
                    2 => vecBinarySimd(2, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    4 => vecBinarySimd(4, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    8 => vecBinarySimd(8, u64, op, a_base, b_base, scalar_bits, scalar_f64, out),
                    else => false,
                },
                else => false,
            };
        },
        else => return false,
    }
}

pub fn tryVecUnarySimd(len: u64, elem: *const CType, op: VecOp, a_base: [*]const u8, out: [*]u8) bool {
    if (len != 2 and len != 4 and len != 8 and len != 16) return false;

    switch (elem.inner) {
        .float => |f| switch (f) {
            .float => return switch (len) {
                2 => vecUnarySimd(2, f32, op, a_base, out),
                4 => vecUnarySimd(4, f32, op, a_base, out),
                8 => vecUnarySimd(8, f32, op, a_base, out),
                16 => vecUnarySimd(16, f32, op, a_base, out),
                else => false,
            },
            .double => return switch (len) {
                2 => vecUnarySimd(2, f64, op, a_base, out),
                4 => vecUnarySimd(4, f64, op, a_base, out),
                8 => vecUnarySimd(8, f64, op, a_base, out),
                else => false,
            },
            else => return false,
        },
        .int => |si| {
            return switch (si) {
                .char, .schar => switch (len) {
                    2 => vecUnarySimd(2, i8, op, a_base, out),
                    4 => vecUnarySimd(4, i8, op, a_base, out),
                    8 => vecUnarySimd(8, i8, op, a_base, out),
                    16 => vecUnarySimd(16, i8, op, a_base, out),
                    else => false,
                },
                .uchar => switch (len) {
                    2 => vecUnarySimd(2, u8, op, a_base, out),
                    4 => vecUnarySimd(4, u8, op, a_base, out),
                    8 => vecUnarySimd(8, u8, op, a_base, out),
                    16 => vecUnarySimd(16, u8, op, a_base, out),
                    else => false,
                },
                .short => switch (len) {
                    2 => vecUnarySimd(2, i16, op, a_base, out),
                    4 => vecUnarySimd(4, i16, op, a_base, out),
                    8 => vecUnarySimd(8, i16, op, a_base, out),
                    16 => vecUnarySimd(16, i16, op, a_base, out),
                    else => false,
                },
                .ushort => switch (len) {
                    2 => vecUnarySimd(2, u16, op, a_base, out),
                    4 => vecUnarySimd(4, u16, op, a_base, out),
                    8 => vecUnarySimd(8, u16, op, a_base, out),
                    16 => vecUnarySimd(16, u16, op, a_base, out),
                    else => false,
                },
                .int => switch (len) {
                    2 => vecUnarySimd(2, i32, op, a_base, out),
                    4 => vecUnarySimd(4, i32, op, a_base, out),
                    8 => vecUnarySimd(8, i32, op, a_base, out),
                    16 => vecUnarySimd(16, i32, op, a_base, out),
                    else => false,
                },
                .uint => switch (len) {
                    2 => vecUnarySimd(2, u32, op, a_base, out),
                    4 => vecUnarySimd(4, u32, op, a_base, out),
                    8 => vecUnarySimd(8, u32, op, a_base, out),
                    16 => vecUnarySimd(16, u32, op, a_base, out),
                    else => false,
                },
                .long => if (@sizeOf(c_long) == 8) switch (len) {
                    2 => vecUnarySimd(2, i64, op, a_base, out),
                    4 => vecUnarySimd(4, i64, op, a_base, out),
                    8 => vecUnarySimd(8, i64, op, a_base, out),
                    else => false,
                } else if (@sizeOf(c_long) == 4) switch (len) {
                    2 => vecUnarySimd(2, i32, op, a_base, out),
                    4 => vecUnarySimd(4, i32, op, a_base, out),
                    8 => vecUnarySimd(8, i32, op, a_base, out),
                    16 => vecUnarySimd(16, i32, op, a_base, out),
                    else => false,
                } else false,
                .ulong => if (@sizeOf(c_ulong) == 8) switch (len) {
                    2 => vecUnarySimd(2, u64, op, a_base, out),
                    4 => vecUnarySimd(4, u64, op, a_base, out),
                    8 => vecUnarySimd(8, u64, op, a_base, out),
                    else => false,
                } else if (@sizeOf(c_ulong) == 4) switch (len) {
                    2 => vecUnarySimd(2, u32, op, a_base, out),
                    4 => vecUnarySimd(4, u32, op, a_base, out),
                    8 => vecUnarySimd(8, u32, op, a_base, out),
                    16 => vecUnarySimd(16, u32, op, a_base, out),
                    else => false,
                } else false,
                .long_long => switch (len) {
                    2 => vecUnarySimd(2, i64, op, a_base, out),
                    4 => vecUnarySimd(4, i64, op, a_base, out),
                    8 => vecUnarySimd(8, i64, op, a_base, out),
                    else => false,
                },
                .ulong_long => switch (len) {
                    2 => vecUnarySimd(2, u64, op, a_base, out),
                    4 => vecUnarySimd(4, u64, op, a_base, out),
                    8 => vecUnarySimd(8, u64, op, a_base, out),
                    else => false,
                },
                else => false,
            };
        },
        else => return false,
    }
}

// Read a scalar operand that will be splatted.  Returns the lane value as
// an i64 bit-pattern for integers / bool, or as f64 for floats (caller
// narrows).  `elem` is the vector's element CType.
pub fn vecReadScalarBits(vm: *zlua.Lua, index: i32, elem: *const CType) struct { i64_bits: i64, f64_val: f64, is_float: bool } {
    switch (elem.inner) {
        .float => |f| {
            const v: f64 = switch (vm.typeOf(index)) {
                .number => vm.toNumber(index) catch |err| report.fatal(err, "vec scalar float", .{}),
                .userdata => blk: {
                    if (!CData.is(vm, index)) report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{});
                    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "vec scalar cdata", .{});
                    const ptr: [*]const u8 = @ptrCast(cd.value);
                    break :blk switch (cd.ctype.inner) {
                        .float => |sf| switch (sf) {
                            .float => @as(f64, @as(*align(1) const f32, @ptrCast(ptr)).*),
                            .double => @as(*align(1) const f64, @ptrCast(ptr)).*,
                            else => report.lua.err(vm, error.FfiVecBadScalar, "unsupported float scalar for vector op", .{}),
                        },
                        .int => |si| @as(f64, @floatFromInt(readCDataInteger(cd, si) catch |err| report.fatal(err, "vec scalar int->float", .{}))),
                        else => report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{ .type = @tagName(cd.ctype.inner) }),
                    };
                },
                else => report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{ .lua_type = vm.typeOf(index) }),
            };
            _ = f;
            return .{ .i64_bits = 0, .f64_val = v, .is_float = true };
        },
        .int, .bool => {
            const n: i64 = switch (vm.typeOf(index)) {
                .number => vm.toInteger(index) catch report.lua.err(vm, error.FfiVecBadScalar, "vector integer scalar expects an exact integer", .{}),
                .userdata => blk: {
                    if (!CData.is(vm, index)) report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{});
                    const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "vec scalar cdata", .{});
                    break :blk switch (cd.ctype.inner) {
                        .int => |si| readCDataInteger(cd, si) catch |err| report.fatal(err, "vec scalar int", .{}),
                        .bool => if (@as(*const u8, @ptrCast(cd.value)).* != 0) @as(i64, 1) else 0,
                        .float => |sf| blk2: {
                            const ptr: [*]const u8 = @ptrCast(cd.value);
                            const fv: f64 = switch (sf) {
                                .float => @as(f64, @as(*align(1) const f32, @ptrCast(ptr)).*),
                                .double => @as(*align(1) const f64, @ptrCast(ptr)).*,
                                else => report.lua.err(vm, error.FfiVecBadScalar, "unsupported float scalar for vector op", .{}),
                            };
                            break :blk2 @intFromFloat(fv);
                        },
                        else => report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{ .type = @tagName(cd.ctype.inner) }),
                    };
                },
                else => report.lua.err(vm, error.FfiVecBadScalar, "vector scalar operand expects a number or scalar cdata", .{ .lua_type = vm.typeOf(index) }),
            };
            return .{ .i64_bits = n, .f64_val = 0, .is_float = false };
        },
        else => report.lua.err(vm, error.FfiVecUnsupportedElem, "vector arithmetic only supports integer and float element types", .{ .type = @tagName(elem.inner) }),
    }
}

pub fn vecBinary(self: anytype, vm: *zlua.Lua, op: VecOp) i32 {
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiVecMissingArgs, "vector binary op expects two operands", .{ .op = @tagName(op) });
    const a = vecRequireVector(vm, 1, @tagName(op));
    const a_vec = a.ctype.inner.vector;
    const len = a_vec.len;
    const elem = a_vec.item;
    const elem_sz = elem.sizeOf();
    if (len == 0 or elem_sz == 0) report.lua.err(vm, error.FfiVecUnsupportedElem, "vector has zero length or incomplete element type", .{});

    // Second operand must be a same-length vector cdata (no scalar splat).
    const b = vecRequireVector(vm, 2, @tagName(op));
    const b_vec = b.ctype.inner.vector;
    if (b_vec.len != len) report.lua.err(vm, error.FfiVecLengthMismatch, "vector operands must have the same length", .{ .a = len, .b = b_vec.len });
    if (b_vec.item.sizeOf() != elem_sz) report.lua.err(vm, error.FfiVecTypeMismatch, "vector operands must have the same element size", .{});
    const b_base: [*]const u8 = @ptrCast(b.value);

    var result = self.vecAllocResult(vm, a.ctype);
    const out: [*]u8 = @ptrCast(@constCast(result.value));
    const a_base: [*]const u8 = @ptrCast(a.value);

    // Fast path: Zig @Vector -> backend SIMD for common lengths/ops.
    // Scalar splat args are unused now that both operands are vectors.
    if (tryVecBinarySimd(len, elem, op, a_base, b_base, 0, 0, out)) {
        result.push(vm);
        return 1;
    }

    var i: u64 = 0;
    while (i < len) : (i += 1) {
        const off: usize = @intCast(i *% elem_sz);
        const ap = a_base + off;
        const bp = b_base + off;
        switch (elem.inner) {
            .float => |f| switch (f) {
                .float => {
                    const av = @as(*align(1) const f32, @ptrCast(ap)).*;
                    const bv = @as(*align(1) const f32, @ptrCast(bp)).*;
                    const r: f32 = switch (op) {
                        .add => av + bv,
                        .sub => av - bv,
                        .mul => av * bv,
                        .div => if (bv == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector division by zero", .{}) else av / bv,
                        .mod => if (bv == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector modulo by zero", .{}) else @rem(av, bv),
                        .pow => std.math.pow(f32, av, bv),
                        else => report.lua.err(vm, error.FfiVecUnsupportedOp, "bitwise/shift ops are not defined for float vectors", .{ .op = @tagName(op) }),
                    };
                    @as(*align(1) f32, @ptrCast(out + off)).* = r;
                },
                .double => {
                    const av = @as(*align(1) const f64, @ptrCast(ap)).*;
                    const bv = @as(*align(1) const f64, @ptrCast(bp)).*;
                    const r: f64 = switch (op) {
                        .add => av + bv,
                        .sub => av - bv,
                        .mul => av * bv,
                        .div => if (bv == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector division by zero", .{}) else av / bv,
                        .mod => if (bv == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector modulo by zero", .{}) else @rem(av, bv),
                        .pow => std.math.pow(f64, av, bv),
                        else => report.lua.err(vm, error.FfiVecUnsupportedOp, "bitwise/shift ops are not defined for float vectors", .{ .op = @tagName(op) }),
                    };
                    @as(*align(1) f64, @ptrCast(out + off)).* = r;
                },
                else => report.lua.err(vm, error.FfiVecUnsupportedElem, "unsupported float element type for vector arithmetic", .{}),
            },
            .int => |si| {
                // Work in i64 / u64 bit patterns with wraparound, then truncate.
                const av_bits: i64 = switch (si) {
                    .char, .schar => @as(i64, @as(*align(1) const i8, @ptrCast(ap)).*),
                    .uchar => @as(i64, @as(*const u8, @ptrCast(ap)).*),
                    .short => @as(i64, @as(*align(1) const i16, @ptrCast(ap)).*),
                    .ushort => @as(i64, @as(*align(1) const u16, @ptrCast(ap)).*),
                    .int => @as(i64, @as(*align(1) const i32, @ptrCast(ap)).*),
                    .uint => @as(i64, @as(*align(1) const u32, @ptrCast(ap)).*),
                    .long => @as(i64, @as(*align(1) const c_long, @ptrCast(ap)).*),
                    .ulong => @as(i64, @bitCast(@as(u64, @as(*align(1) const c_ulong, @ptrCast(ap)).*))),
                    .long_long => @as(*align(1) const i64, @ptrCast(ap)).*,
                    .ulong_long => @as(i64, @bitCast(@as(*align(1) const u64, @ptrCast(ap)).*)),
                    else => report.lua.err(vm, error.FfiVecUnsupportedElem, "unsupported integer element type for vector arithmetic", .{}),
                };
                const bv_bits: i64 = switch (si) {
                    .char, .schar => @as(i64, @as(*align(1) const i8, @ptrCast(bp)).*),
                    .uchar => @as(i64, @as(*const u8, @ptrCast(bp)).*),
                    .short => @as(i64, @as(*align(1) const i16, @ptrCast(bp)).*),
                    .ushort => @as(i64, @as(*align(1) const u16, @ptrCast(bp)).*),
                    .int => @as(i64, @as(*align(1) const i32, @ptrCast(bp)).*),
                    .uint => @as(i64, @as(*align(1) const u32, @ptrCast(bp)).*),
                    .long => @as(i64, @as(*align(1) const c_long, @ptrCast(bp)).*),
                    .ulong => @as(i64, @bitCast(@as(u64, @as(*align(1) const c_ulong, @ptrCast(bp)).*))),
                    .long_long => @as(*align(1) const i64, @ptrCast(bp)).*,
                    .ulong_long => @as(i64, @bitCast(@as(*align(1) const u64, @ptrCast(bp)).*)),
                    else => unreachable,
                };

                const unsigned = switch (si) {
                    .uchar, .ushort, .uint, .ulong, .ulong_long => true,
                    else => false,
                };
                const r_bits: i64 = blk: {
                    if (unsigned) {
                        const au: u64 = @bitCast(av_bits);
                        const bu: u64 = @bitCast(bv_bits);
                        const ru: u64 = switch (op) {
                            .add => au +% bu,
                            .sub => au -% bu,
                            .mul => au *% bu,
                            .div => if (bu == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector division by zero", .{}) else au / bu,
                            .mod => if (bu == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector modulo by zero", .{}) else au % bu,
                            .pow => blk2: {
                                var res: u64 = 1;
                                var base = au;
                                var exp = bu;
                                while (exp > 0) {
                                    if (exp & 1 != 0) res *%= base;
                                    base *%= base;
                                    exp >>= 1;
                                }
                                break :blk2 res;
                            },
                            .band => au & bu,
                            .bor => au | bu,
                            .bxor => au ^ bu,
                            .shl => au << @as(u6, @truncate(bu % 64)),
                            .shr => au >> @as(u6, @truncate(bu % 64)),
                            else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported vector op for unsigned integer", .{ .op = @tagName(op) }),
                        };
                        break :blk @bitCast(ru);
                    } else {
                        break :blk switch (op) {
                            .add => av_bits +% bv_bits,
                            .sub => av_bits -% bv_bits,
                            .mul => av_bits *% bv_bits,
                            .div => blk2: {
                                if (bv_bits == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector division by zero", .{});
                                if (av_bits == std.math.minInt(i64) and bv_bits == -1) break :blk2 std.math.minInt(i64);
                                break :blk2 @divTrunc(av_bits, bv_bits);
                            },
                            .mod => blk2: {
                                if (bv_bits == 0) report.lua.err(vm, error.FfiVecDivByZero, "vector modulo by zero", .{});
                                if (av_bits == std.math.minInt(i64) and bv_bits == -1) break :blk2 0;
                                break :blk2 @rem(av_bits, bv_bits);
                            },
                            .pow => blk2: {
                                if (bv_bits < 0) report.lua.err(vm, error.FfiVecNegativeExponent, "vector integer pow: negative exponent", .{});
                                var res: i64 = 1;
                                var b0 = av_bits;
                                var e: u64 = @intCast(bv_bits);
                                while (e > 0) {
                                    if (e & 1 != 0) res *%= b0;
                                    b0 *%= b0;
                                    e >>= 1;
                                }
                                break :blk2 res;
                            },
                            .band => av_bits & bv_bits,
                            .bor => av_bits | bv_bits,
                            .bxor => av_bits ^ bv_bits,
                            .shl => av_bits << @as(u6, @truncate(@as(u64, @bitCast(bv_bits)) % 64)),
                            .shr => av_bits >> @as(u6, @truncate(@as(u64, @bitCast(bv_bits)) % 64)), // arithmetic
                            else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported vector op for signed integer", .{ .op = @tagName(op) }),
                        };
                    }
                };
                const bits: u64 = @bitCast(r_bits);
                switch (si) {
                    .char, .schar => @as(*align(1) i8, @ptrCast(out + off)).* = @truncate(r_bits),
                    .uchar => @as(*u8, @ptrCast(out + off)).* = @truncate(bits),
                    .short => @as(*align(1) i16, @ptrCast(out + off)).* = @truncate(r_bits),
                    .ushort => @as(*align(1) u16, @ptrCast(out + off)).* = @truncate(bits),
                    .int => @as(*align(1) i32, @ptrCast(out + off)).* = @truncate(r_bits),
                    .uint => @as(*align(1) u32, @ptrCast(out + off)).* = @truncate(bits),
                    .long => @as(*align(1) c_long, @ptrCast(out + off)).* = @truncate(r_bits),
                    .ulong => @as(*align(1) c_ulong, @ptrCast(out + off)).* = @truncate(bits),
                    .long_long => @as(*align(1) i64, @ptrCast(out + off)).* = r_bits,
                    .ulong_long => @as(*align(1) u64, @ptrCast(out + off)).* = bits,
                    else => unreachable,
                }
            },
            .bool => {
                const av: u8 = if (ap[0] != 0) 1 else 0;
                const bv: u8 = if (bp[0] != 0) 1 else 0;
                const r: u8 = switch (op) {
                    .add, .bor => if (av != 0 or bv != 0) 1 else 0,
                    .mul, .band => if (av != 0 and bv != 0) 1 else 0,
                    .bxor, .sub => if ((av != 0) != (bv != 0)) 1 else 0,
                    else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported vector op for bool", .{ .op = @tagName(op) }),
                };
                out[off] = r;
            },
            else => report.lua.err(vm, error.FfiVecUnsupportedElem, "vector arithmetic only supports integer and float element types", .{ .type = @tagName(elem.inner) }),
        }
    }

    result.push(vm);
    return 1;
}

pub fn vecUnary(self: anytype, vm: *zlua.Lua, op: VecOp) i32 {
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiVecMissingArgs, "vector unary op expects one operand", .{ .op = @tagName(op) });
    const a = vecRequireVector(vm, 1, @tagName(op));
    const a_vec = a.ctype.inner.vector;
    const len = a_vec.len;
    const elem = a_vec.item;
    const elem_sz = elem.sizeOf();
    if (len == 0 or elem_sz == 0) report.lua.err(vm, error.FfiVecUnsupportedElem, "vector has zero length or incomplete element type", .{});

    var result = self.vecAllocResult(vm, a.ctype);
    const out: [*]u8 = @ptrCast(@constCast(result.value));
    const a_base: [*]const u8 = @ptrCast(a.value);

    // Fast path: Zig @Vector -> backend SIMD for common lengths/ops.
    if (tryVecUnarySimd(len, elem, op, a_base, out)) {
        result.push(vm);
        return 1;
    }

    var i: u64 = 0;
    while (i < len) : (i += 1) {
        const off: usize = @intCast(i *% elem_sz);
        const ap = a_base + off;
        switch (elem.inner) {
            .float => |f| switch (f) {
                .float => {
                    const av = @as(*align(1) const f32, @ptrCast(ap)).*;
                    const r: f32 = switch (op) {
                        .unm => -av,
                        else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported unary vector op for float", .{ .op = @tagName(op) }),
                    };
                    @as(*align(1) f32, @ptrCast(out + off)).* = r;
                },
                .double => {
                    const av = @as(*align(1) const f64, @ptrCast(ap)).*;
                    const r: f64 = switch (op) {
                        .unm => -av,
                        else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported unary vector op for float", .{ .op = @tagName(op) }),
                    };
                    @as(*align(1) f64, @ptrCast(out + off)).* = r;
                },
                else => report.lua.err(vm, error.FfiVecUnsupportedElem, "unsupported float element type", .{}),
            },
            .int => |si| {
                const av_bits: i64 = switch (si) {
                    .char, .schar => @as(i64, @as(*align(1) const i8, @ptrCast(ap)).*),
                    .uchar => @as(i64, @as(*const u8, @ptrCast(ap)).*),
                    .short => @as(i64, @as(*align(1) const i16, @ptrCast(ap)).*),
                    .ushort => @as(i64, @as(*align(1) const u16, @ptrCast(ap)).*),
                    .int => @as(i64, @as(*align(1) const i32, @ptrCast(ap)).*),
                    .uint => @as(i64, @as(*align(1) const u32, @ptrCast(ap)).*),
                    .long => @as(i64, @as(*align(1) const c_long, @ptrCast(ap)).*),
                    .ulong => @as(i64, @bitCast(@as(u64, @as(*align(1) const c_ulong, @ptrCast(ap)).*))),
                    .long_long => @as(*align(1) const i64, @ptrCast(ap)).*,
                    .ulong_long => @as(i64, @bitCast(@as(*align(1) const u64, @ptrCast(ap)).*)),
                    else => report.lua.err(vm, error.FfiVecUnsupportedElem, "unsupported integer element type", .{}),
                };
                const r_bits: i64 = switch (op) {
                    .unm => -%av_bits,
                    .bnot => ~av_bits,
                    else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported unary vector op for integer", .{ .op = @tagName(op) }),
                };
                const bits: u64 = @bitCast(r_bits);
                switch (si) {
                    .char, .schar => @as(*align(1) i8, @ptrCast(out + off)).* = @truncate(r_bits),
                    .uchar => @as(*u8, @ptrCast(out + off)).* = @truncate(bits),
                    .short => @as(*align(1) i16, @ptrCast(out + off)).* = @truncate(r_bits),
                    .ushort => @as(*align(1) u16, @ptrCast(out + off)).* = @truncate(bits),
                    .int => @as(*align(1) i32, @ptrCast(out + off)).* = @truncate(r_bits),
                    .uint => @as(*align(1) u32, @ptrCast(out + off)).* = @truncate(bits),
                    .long => @as(*align(1) c_long, @ptrCast(out + off)).* = @truncate(r_bits),
                    .ulong => @as(*align(1) c_ulong, @ptrCast(out + off)).* = @truncate(bits),
                    .long_long => @as(*align(1) i64, @ptrCast(out + off)).* = r_bits,
                    .ulong_long => @as(*align(1) u64, @ptrCast(out + off)).* = bits,
                    else => unreachable,
                }
            },
            .bool => {
                const av: u8 = if (ap[0] != 0) 1 else 0;
                const r: u8 = switch (op) {
                    .unm, .bnot => if (av != 0) 0 else 1,
                    else => report.lua.err(vm, error.FfiVecUnsupportedOp, "unsupported unary vector op for bool", .{ .op = @tagName(op) }),
                };
                out[off] = r;
            },
            else => report.lua.err(vm, error.FfiVecUnsupportedElem, "vector arithmetic only supports integer and float element types", .{ .type = @tagName(elem.inner) }),
        }
    }

    result.push(vm);
    return 1;
}

pub fn vecAdd(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .add);
}

pub fn vecSub(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .sub);
}

pub fn vecMul(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .mul);
}

pub fn vecDiv(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .div);
}

pub fn vecMod(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .mod);
}

pub fn vecUnm(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecUnary(vm, .unm);
}

pub fn vecPow(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .pow);
}

pub fn vecBand(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .band);
}

pub fn vecBor(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .bor);
}

pub fn vecBxor(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .bxor);
}

pub fn vecBnot(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecUnary(vm, .bnot);
}

pub fn vecShl(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .shl);
}

pub fn vecShr(self: anytype, vm: *zlua.Lua) i32 {
    return self.vecBinary(vm, .shr);
}

// Extract the address stored in a pointer/null/func cdata (0 for NULL).
pub fn pointerAddressFromCData(self: anytype, vm: *zlua.Lua, cd: *const CData) usize {
    _ = self;
    const p: ?*anyopaque = switch (cd.ctype.inner) {
        .pointer, .null => @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*,
        .func => @ptrCast(@constCast(cd.value)),
        else => report.lua.err(vm, error.FfiPtrOpExpectedPointer, "pointer operator expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) }),
    };
    return if (p) |ptr| @intFromPtr(ptr) else 0;
}

// Element stride for pointer arithmetic. void* is treated as byte-oriented (size 1).
// Incomplete non-void pointees are rejected.
pub fn pointerElementSize(self: anytype, vm: *zlua.Lua, ct: *const CType) usize {
    _ = self;
    const p = switch (ct.inner) {
        .pointer => |pp| pp,
        else => report.lua.err(vm, error.FfiPtrOpExpectedPointer, "pointer operator expects a pointer type", .{ .type = @tagName(ct.inner) }),
    };
    if (p.item.inner == .void) return 1;
    const sz = p.item.sizeOf();
    if (sz == 0) report.lua.err(vm, error.FfiPtrOpIncompletePointee, "cannot perform pointer arithmetic on pointer to incomplete type", .{ .type = @tagName(p.item.inner) });
    return sz;
}

// Read a signed offset (Lua number or integer/enum cdata).
pub fn readPointerOffset(self: anytype, vm: *zlua.Lua, index: i32) i64 {
    _ = self;
    return switch (vm.typeOf(index)) {
        .number => vm.toInteger(index) catch |err| report.fatal(err, "Occured when reading number offset for pointer operator", .{}),
        .userdata => if (vm.toUserdata(CData, index) catch null) |src_cd| blk: {
            switch (src_cd.ctype.inner) {
                .int => |si| break :blk readCDataInteger(src_cd, si) catch |err| report.fatal(err, "Occured when reading integer cdata offset for pointer operator", .{}),
                .@"enum" => |e| break :blk readCDataInteger(src_cd, e.tag.inner.int) catch |err| report.fatal(err, "Occured when reading enum cdata offset for pointer operator", .{}),
                else => report.lua.err(vm, error.FfiPtrOpExpectedInteger, "pointer operator offset expects an integer cdata or Lua number", .{ .type = @tagName(src_cd.ctype.inner) }),
            }
        } else report.lua.err(vm, error.FfiPtrOpExpectedInteger, "pointer operator offset expects an integer cdata or Lua number", .{ .lua_type = vm.typeOf(index) }),
        else => report.lua.err(vm, error.FfiPtrOpExpectedInteger, "pointer operator offset expects an integer cdata or Lua number", .{ .lua_type = vm.typeOf(index) }),
    };
}

// True when two pointer types may be subtracted / ordered against each other:
// same pointee node, or either pointee is void (byte-oriented).
pub fn pointerTypesCompatible(self: anytype, a: *const CType, b: *const CType) bool {
    _ = self;
    const pa = switch (a.inner) {
        .pointer => |p| p,
        else => return false,
    };
    const pb = switch (b.inner) {
        .pointer => |p| p,
        else => return false,
    };
    if (pa.item.inner == .void or pb.item.inner == .void) return true;
    return pa.item == pb.item;
}

// Build a new pointer cdata of the same type as `src_ct` holding `addr`.
pub fn pushPointerFromAddress(self: anytype, vm: *zlua.Lua, src_ct: *CType, addr: usize) void {
    const size = src_ct.sizeOf();
    const alignment = src_ct.alignOf();
    if (size == 0) report.fatal(error.FfiPtrOpZeroSize, "cannot construct pointer of zero size", .{});
    const arena_allocator = self.arena.allocator();
    const mem = allocAligned(arena_allocator, alignment, size) catch |err| report.fatal(err, "Occured when allocating memory for pointer operator result", .{});
    @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = @ptrFromInt(addr);
    var cd: CData = undefined;
    cd.init(src_ct, mem.ptr);
    cd.push(vm);
}

// ffi.ptr_add(ptr_cd, n) -> ptr_cd + n  (scaled by element size)
pub fn ptrAdd(self: anytype, vm: *zlua.Lua) i32 {
    const PTR = 1;
    const OFF = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtraddMissingArgs, "ptr_add expects a pointer cdata and an integer offset", .{});
    if (!CData.is(vm, PTR)) report.lua.err(vm, error.FfiPtraddExpectedCData, "ptr_add first argument expects a CData userdata", .{ .lua_type = vm.typeOf(PTR) });

    const cd = vm.toUserdata(CData, PTR) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.ptr_add", .{});
    if (cd.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtraddNotPointer, "ptr_add expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) });

    const esize = self.pointerElementSize(vm, cd.ctype);
    const addr = self.pointerAddressFromCData(vm, cd);
    const n = self.readPointerOffset(vm, OFF);
    // Use i128 intermediate to avoid overflow surprises on large offsets.
    const delta: i128 = @as(i128, n) *% @as(i128, @intCast(esize));
    const new_addr: usize = @intCast(@as(i128, @intCast(addr)) +% delta);

    self.pushPointerFromAddress(vm, cd.ctype, new_addr);
    return 1;
}

// ffi.ptr_sub(ptr_cd, n) -> ptr_cd - n  (scaled by element size)
// Note: pointer - pointer is ffi.ptr_diff, not this function.
pub fn ptrSub(self: anytype, vm: *zlua.Lua) i32 {
    const PTR = 1;
    const OFF = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrsubMissingArgs, "ptr_sub expects a pointer cdata and an integer offset", .{});
    if (!CData.is(vm, PTR)) report.lua.err(vm, error.FfiPtrsubExpectedCData, "ptr_sub first argument expects a CData userdata", .{ .lua_type = vm.typeOf(PTR) });

    const cd = vm.toUserdata(CData, PTR) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.ptr_sub", .{});
    if (cd.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrsubNotPointer, "ptr_sub expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) });

    const esize = self.pointerElementSize(vm, cd.ctype);
    const addr = self.pointerAddressFromCData(vm, cd);
    const n = self.readPointerOffset(vm, OFF);
    const delta: i128 = @as(i128, n) *% @as(i128, @intCast(esize));
    const new_addr: usize = @intCast(@as(i128, @intCast(addr)) -% delta);

    self.pushPointerFromAddress(vm, cd.ctype, new_addr);
    return 1;
}

// ffi.ptr_diff(ptr_a, ptr_b) -> (a - b) / element_size  as a Lua integer
pub fn ptrDiff(self: anytype, vm: *zlua.Lua) i32 {
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrdiffMissingArgs, "ptr_diff expects two pointer cdata arguments", .{});
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiPtrdiffExpectedCData, "ptr_diff first argument expects a CData userdata", .{ .lua_type = vm.typeOf(A) });
    if (!CData.is(vm, B)) report.lua.err(vm, error.FfiPtrdiffExpectedCData, "ptr_diff second argument expects a CData userdata", .{ .lua_type = vm.typeOf(B) });

    const cda = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting first CData for ffi.ptr_diff", .{});
    const cdb = vm.toUserdata(CData, B) catch |err| report.fatal(err, "Occured when getting second CData for ffi.ptr_diff", .{});
    if (cda.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrdiffNotPointer, "ptr_diff expects pointer cdata", .{ .type = @tagName(cda.ctype.inner) });
    if (cdb.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrdiffNotPointer, "ptr_diff expects pointer cdata", .{ .type = @tagName(cdb.ctype.inner) });
    if (!self.pointerTypesCompatible(cda.ctype, cdb.ctype)) report.lua.err(vm, error.FfiPtrdiffIncompatibleTypes, "ptr_diff requires compatible pointer types (same pointee or void*)", .{});

    // Use element size of the left operand (void* => 1).
    const esize = self.pointerElementSize(vm, cda.ctype);
    const addra = self.pointerAddressFromCData(vm, cda);
    const addrb = self.pointerAddressFromCData(vm, cdb);
    const byte_diff: i128 = @as(i128, @intCast(addra)) -% @as(i128, @intCast(addrb));
    const elem_diff: i64 = @intCast(@divTrunc(byte_diff, @as(i128, @intCast(esize))));
    vm.pushInteger(elem_diff);
    return 1;
}

// ffi.ptr_eq(ptr_a, ptr_b) -> boolean (address equality; compatible types required)
pub fn ptrEq(self: anytype, vm: *zlua.Lua) i32 {
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtreqMissingArgs, "ptr_eq expects two pointer cdata arguments", .{});
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiPtreqExpectedCData, "ptr_eq first argument expects a CData userdata", .{ .lua_type = vm.typeOf(A) });
    if (!CData.is(vm, B)) report.lua.err(vm, error.FfiPtreqExpectedCData, "ptr_eq second argument expects a CData userdata", .{ .lua_type = vm.typeOf(B) });

    const cda = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting first CData for ffi.ptr_eq", .{});
    const cdb = vm.toUserdata(CData, B) catch |err| report.fatal(err, "Occured when getting second CData for ffi.ptr_eq", .{});
    if (cda.ctype.inner != .pointer and cda.ctype.inner != .null) report.lua.err(vm, error.FfiPtreqNotPointer, "ptr_eq expects pointer cdata", .{ .type = @tagName(cda.ctype.inner) });
    if (cdb.ctype.inner != .pointer and cdb.ctype.inner != .null) report.lua.err(vm, error.FfiPtreqNotPointer, "ptr_eq expects pointer cdata", .{ .type = @tagName(cdb.ctype.inner) });
    // Equality is defined for any two pointer values (including null); only
    // refuse clearly non-pointer kinds. Compatibility is not required for ==.
    const addra = self.pointerAddressFromCData(vm, cda);
    const addrb = self.pointerAddressFromCData(vm, cdb);
    vm.pushBoolean(addra == addrb);
    return 1;
}

// ffi.ptr_lt(ptr_a, ptr_b) -> boolean (address order; compatible types required)
pub fn ptrLt(self: anytype, vm: *zlua.Lua) i32 {
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrltMissingArgs, "ptr_lt expects two pointer cdata arguments", .{});
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiPtrltExpectedCData, "ptr_lt first argument expects a CData userdata", .{ .lua_type = vm.typeOf(A) });
    if (!CData.is(vm, B)) report.lua.err(vm, error.FfiPtrltExpectedCData, "ptr_lt second argument expects a CData userdata", .{ .lua_type = vm.typeOf(B) });

    const cda = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting first CData for ffi.ptr_lt", .{});
    const cdb = vm.toUserdata(CData, B) catch |err| report.fatal(err, "Occured when getting second CData for ffi.ptr_lt", .{});
    if (cda.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrltNotPointer, "ptr_lt expects pointer cdata", .{ .type = @tagName(cda.ctype.inner) });
    if (cdb.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrltNotPointer, "ptr_lt expects pointer cdata", .{ .type = @tagName(cdb.ctype.inner) });
    if (!self.pointerTypesCompatible(cda.ctype, cdb.ctype)) report.lua.err(vm, error.FfiPtrltIncompatibleTypes, "ptr_lt requires compatible pointer types (same pointee or void*)", .{});
    const addra = self.pointerAddressFromCData(vm, cda);
    const addrb = self.pointerAddressFromCData(vm, cdb);
    vm.pushBoolean(addra < addrb);
    return 1;
}

// ffi.ptr_le(ptr_a, ptr_b) -> boolean
pub fn ptrLe(self: anytype, vm: *zlua.Lua) i32 {
    const A = 1;
    const B = 2;
    if (vm.getTop() < 2) report.lua.err(vm, error.FfiPtrleMissingArgs, "ptr_le expects two pointer cdata arguments", .{});
    if (!CData.is(vm, A)) report.lua.err(vm, error.FfiPtrleExpectedCData, "ptr_le first argument expects a CData userdata", .{ .lua_type = vm.typeOf(A) });
    if (!CData.is(vm, B)) report.lua.err(vm, error.FfiPtrleExpectedCData, "ptr_le second argument expects a CData userdata", .{ .lua_type = vm.typeOf(B) });

    const cda = vm.toUserdata(CData, A) catch |err| report.fatal(err, "Occured when getting first CData for ffi.ptr_le", .{});
    const cdb = vm.toUserdata(CData, B) catch |err| report.fatal(err, "Occured when getting second CData for ffi.ptr_le", .{});
    if (cda.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrleNotPointer, "ptr_le expects pointer cdata", .{ .type = @tagName(cda.ctype.inner) });
    if (cdb.ctype.inner != .pointer) report.lua.err(vm, error.FfiPtrleNotPointer, "ptr_le expects pointer cdata", .{ .type = @tagName(cdb.ctype.inner) });
    if (!self.pointerTypesCompatible(cda.ctype, cdb.ctype)) report.lua.err(vm, error.FfiPtrleIncompatibleTypes, "ptr_le requires compatible pointer types (same pointee or void*)", .{});
    const addra = self.pointerAddressFromCData(vm, cda);
    const addrb = self.pointerAddressFromCData(vm, cdb);
    vm.pushBoolean(addra <= addrb);
    return 1;
}

pub fn ptrDeref(self: anytype, vm: *zlua.Lua) i32 {
    const ARG = 1;
    if (vm.getTop() < 1) report.lua.err(vm, error.FfiDerefMissingArg, "ffi.ptr_deref expects a CData argument", .{});
    if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiDerefBadArg, "ffi.ptr_deref expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

    const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.ptr_deref", .{});
    // Only pointers may be dereferenced; arrays/vectors use ffi.arr_index.
    if (cd.ctype.inner != .pointer) report.lua.err(vm, error.FfiDerefNotPointer, "ffi.ptr_deref expects a pointer cdata", .{ .type = @tagName(cd.ctype.inner) });
    const child = self.cdataItem(vm, cd, 0);
    child.push(vm);
    return 1;
}
