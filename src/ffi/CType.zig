//! Canonical representation of a C type node for the mana FFI.
//!
//! Type nodes form a shared graph: recursive structs/unions point at the same
//! instance everywhere they appear.  Lua CType userdata are handles to these
//! live nodes (pointer identity for equality).

const std = @import("std");
const builtin = @import("builtin");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const report = @import("report");

const aro_util = @import("aro_util.zig");
const meta = @import("meta.zig");

const VaListStorage = aro_util.VaListStorage;
const isSystemVaListTagRecord = aro_util.isSystemVaListTagRecord;
const aroPointerBitWidth = aro_util.aroPointerBitWidth;
const aroRecordTagName = aro_util.aroRecordTagName;
const mapAroBitInt = aro_util.mapAroBitInt;
const pushFfiTable = meta.pushFfiTable;
const userdataMetatableIs = meta.userdataMetatableIs;

const CType = @This();

const Attr = struct {
    is_const: bool,
    is_volatile: bool,
};

pub const Func = struct {
    return_type: *CType,
    params: []const Param,
    is_variadic: bool,
    cc: aro.TypeStore.Type.Func.CallingConvention = .default,

    pub const Param = struct {
        type: *CType,
        attr: Attr,
    };
};

pub const Pointer = struct {
    item: *CType,
    attr: Attr,
    // false = shared with another CType; do not deinit/destroy here.
    owned: bool = true,
    // Explicit pointer width in bits when modelled (MSVC __ptr32 / __ptr64
    // and similar). null means "host native pointer size". Layout of
    // aggregates still prefers Aro's computed sizes; this field is used
    // for sizeof/align_of of the pointer type itself and for typeinfo.
    bit_width: ?u8 = null,

    pub fn byteSize(self: @This()) usize {
        if (self.bit_width) |bits| return @as(usize, bits) / 8;
        return @sizeOf(*anyopaque);
    }

    fn alignment(self: @This()) std.mem.Alignment {
        if (self.bit_width) |bits| {
            return switch (bits) {
                8 => .@"1",
                16 => .@"2",
                32 => .@"4",
                64 => .@"8",
                else => .of(*anyopaque),
            };
        }
        return .of(*anyopaque);
    }
};

pub const Array = struct {
    item: *CType,
    len: u64,
    // false = shared with another CType; do not deinit/destroy here.
    owned: bool = true,
};

pub const Vector = struct {
    item: *CType,
    len: u64,
    // false = shared with another CType; do not deinit/destroy here.
    owned: bool = true,
};

pub const Record = struct {
    fields: []const Field,
    is_union: bool,
    size: usize,
    alignment: std.mem.Alignment = .@"1",
    has_flexible_array: bool = false,

    pub const Field = struct {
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

pub const Enum = struct {
    tag: *CType,
    fields: []const Field,

    pub const Field = struct {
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

    // First-class `va_list` / `__builtin_va_list` (platform ABI object).
    va_list,
};

gpa: std.mem.Allocator,
inner: Inner,
ffi_type: ?*c.ffi_type,
metatable_ref: c_int = 0,
// External refcount. Structural edges use per-edge `owned`; external holders
// (CData, namespace, derived types, callbacks) use retain/release.
ref_count: usize = 1,
// Optional user-facing type name (typedef / struct tag / enum tag as
// registered in a namespace's defs map).  Not owned by this CType when it
// aliases the defs key; owned (gpa) only when display_name_owned is true.
// Preferred by formatCTypeName over the canonical spelling.
display_name: ?[]const u8 = null,
display_name_owned: bool = false,

pub fn init(self: *@This(), gpa: std.mem.Allocator, qt: aro.QualType, comp: *const aro.Compilation, tree: ?*const aro.Tree) !void {
    var seen: std.AutoHashMapUnmanaged(u32, *@This()) = .empty;
    defer seen.deinit(gpa);
    try self.initInner(gpa, qt, comp, &seen, tree);
}

pub fn initInner(self: *@This(), gpa: std.mem.Allocator, qt: aro.QualType, comp: *const aro.Compilation, seen: *std.AutoHashMapUnmanaged(u32, *@This()), tree: ?*const aro.Tree) !void {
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
    self.display_name = null;
    self.display_name_owned = false;
    self.inner = switch (ty) {
        .void => .void,
        .bool => .bool,
        .nullptr_t => .null,
        .int => |i| .{ .int = i },
        .float => |f| .{ .float = f },
        .pointer => |p| blk: {
            const child_base = p.child.base(comp);
            // SysV: a `va_list` function parameter decays from
            // `__va_list_tag[1]` to `__va_list_tag *`.  Map that decayed
            // form (and any explicit pointer to the tag record) to the
            // first-class va_list ABI object so calls/callbacks see
            // kind == "va_list" rather than a plain pointer.
            if (child_base.type == .@"struct" and isSystemVaListTagRecord(child_base.type.@"struct", comp)) break :blk .va_list;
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
                    .bit_width = aroPointerBitWidth(p),
                },
            };
        },
        .array => |a| blk: {
            const len: u64 = switch (a.len) {
                .fixed, .static => |n| n,
                .incomplete, .variable, .unspecified_variable => 0,
            };
            // SysV: __builtin_va_list is typedef __va_list_tag __builtin_va_list[1]
            if (len == 1) {
                const elem_base = a.elem.base(comp);
                if (elem_base.type == .@"struct" and isSystemVaListTagRecord(elem_base.type.@"struct", comp)) break :blk .va_list;
            }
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
            // Platform va_list record (e.g. AArch64 __builtin_va_list, or
            // the SysV __va_list_tag element type used alone).
            if (isSystemVaListTagRecord(rec, comp)) break :rec_blk .va_list;
            // Capture the C tag name (struct Foo / union Bar) for tostring.
            // Prefer this over a later typedef alias when both exist.
            if (self.display_name == null) {
                if (aroRecordTagName(rec, comp)) |tag| {
                    if (tag.len > 0 and tag[0] != '(') {
                        self.display_name = try self.gpa.dupe(u8, tag);
                        self.display_name_owned = true;
                    }
                }
            }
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
            // Capture enum tag name for tostring when available.
            if (self.display_name == null) {
                if (aroRecordTagName(e, comp)) |tag| {
                    if (tag.len > 0 and tag[0] != '(') {
                        self.display_name = try self.gpa.dupe(u8, tag);
                        self.display_name_owned = true;
                    }
                }
            }
            // Prefer signed int tag: unsigned compiler tags break negative
            // round-trips (enum_from_int(-1) -> 0xFFFFFFFF). C enum consts are int.
            const tag_qt = aro.QualType.int;
            _ = e.tag;
            const tag_ct = try self.gpa.create(@This());
            try tag_ct.initInner(self.gpa, tag_qt, comp, seen, tree);
            const fields = try self.gpa.alloc(@This().Enum.Field, e.fields.len);
            // Values come from tree.value_map on enum_field nodes. Skip
            // incomplete/forward enums - Node.get on them can panic.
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
        // Unresolved typedefs after qt.base() are typically compiler
        // builtins. The important case for FFI is va_list / __builtin_va_list.
        // Map them to the first-class va_list node so callbacks and calls
        // can receive/pass the ABI object. Other exotic typedefs that fail
        // to expand will also land here (documented limitation).
        .typedef => .va_list,
        // GCC `mode` that Aro lowers to a standard int/vector is already
        // handled by the .int / .vector arms.  Raw `_BitInt` / unresolved
        // mode forms are mapped when the Aro node exposes a usable width;
        // otherwise rejected.  The helper is tolerant of Aro API drift.
        .bit_int => |bi| .{ .int = try mapAroBitInt(bi) },
        .typeof, .storage_float, .complex, .atomic, .block => return error.CTypeInitTypeUnsupportedAroType,
    };
}

// Free local resources and release owned children. Does not destroy `self`.
// Prefer `release` so the node is destroyed when the last external ref drops.
pub fn deinit(self: *@This()) void {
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
    if (self.display_name_owned) {
        if (self.display_name) |n| self.gpa.free(n);
        self.display_name = null;
        self.display_name_owned = false;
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
pub fn retain(self: *@This()) *@This() {
    self.ref_count += 1;
    return self;
}

// Drop external ref; when zero, deinit children and destroy the node.
pub fn release(self: *@This()) void {
    std.debug.assert(self.ref_count > 0);
    self.ref_count -= 1;
    if (self.ref_count > 0) return;
    const gpa = self.gpa;
    self.deinit();
    gpa.destroy(self);
}

// Force-free node + owned subgraph, ignoring residual refcounts from Lua userdata
pub fn forceFree(self: *@This()) void {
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
    if (self.display_name_owned) {
        if (self.display_name) |n| self.gpa.free(n);
        self.display_name = null;
        self.display_name_owned = false;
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

pub fn getFfiType(self: *@This()) !*c.ffi_type {
    if (self.ffi_type) |ft| return ft;

    const ft: *c.ffi_type = switch (self.inner) {
        .void => &c.ffi_type_void,
        .bool => &c.ffi_type_uint8,
        .null => &c.ffi_type_pointer,
        // Opaque va_list handle: always passed as a pointer to libffi.
        .va_list => &c.ffi_type_pointer,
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
pub fn push(self: *const @This(), vm: *zlua.Lua) void {
    const TOP_OF_STACK = -1;
    const FFITABLE_NPOS = -2;
    const CTYPE_NPOS = -2;
    // Every Lua CType userdata bumps an external ref.
    // residual refs are force-freed in Ffi/CNamespace.deinit after lua_close.
    const retained = @constCast(self).retain();
    const userdata = vm.newUserdata(*@This(), 0);
    userdata.* = retained;
    pushFfiTable(vm);
    _ = vm.getField(TOP_OF_STACK, "CType");
    vm.remove(FFITABLE_NPOS);
    vm.setMetatable(CTYPE_NPOS);
}

fn alignForward(offset: usize, alignment: std.mem.Alignment) usize {
    const a = alignment.toByteUnits();
    return std.mem.alignForward(usize, offset, a);
}

pub fn alignOf(self: *const @This()) std.mem.Alignment {
    return switch (self.inner) {
        .void => .@"1",
        .bool => .@"1",
        .null, .func => .of(*anyopaque),
        .pointer => |p| p.alignment(),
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
        .va_list => .of(VaListStorage),
    };
}

pub fn sizeOf(self: *const @This()) usize {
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
        .pointer => |p| p.byteSize(),
        .func => @sizeOf(*anyopaque),
        .array => |a| a.item.sizeOf() * @as(usize, @intCast(a.len)),
        .vector => |v| v.item.sizeOf() * @as(usize, @intCast(v.len)),
        .@"struct", .@"union" => |r| r.size,
        .@"enum" => |e| e.tag.sizeOf(),
        .va_list => @sizeOf(VaListStorage),
    };
}

pub fn is(vm: *zlua.Lua, index: i32) bool {
    return userdataMetatableIs(vm, index, "CType");
}
