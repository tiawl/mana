//! cdef / ctype / load / bind / namespace resolution for mana FFI.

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
const va_list_c_preamble = aro_util.va_list_c_preamble;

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

pub fn ctype(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE = 1;
    const TYPE_STR = 2;
    if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiCtypeNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
    if (vm.typeOf(TYPE_STR) != .string) report.lua.err(vm, error.FfiCtypeExpectedString, "ctype argument should be a string", .{ .lua_type = vm.typeOf(TYPE_STR) });
    const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});
    // Canonicalise so "int *", "int*", and " int  * " share one cache entry.
    // Result is a temporary slice (stack buffer or gpa scratch); the defs
    // intern path dupes it into a long-lived key when caching.
    const type_str_raw = vm.toString(TYPE_STR) catch |err| report.fatal(err, "Occured when reading ctype type string from main Lua VM stack", .{});
    var norm_buf: [512]u8 = undefined;
    var norm_heap: ?[]u8 = null;
    defer if (norm_heap) |h| self.gpa.free(h);
    const type_str: []const u8 = blk: {
        if (type_str_raw.len <= norm_buf.len) {
            break :blk normalizeCTypeString(type_str_raw, &norm_buf);
        }
        const heap_buf = self.gpa.alloc(u8, type_str_raw.len) catch |err| report.fatal(err, "Occured when allocating ctype normalise buffer", .{});
        norm_heap = heap_buf;
        break :blk normalizeCTypeString(type_str_raw, heap_buf);
    };
    if (type_str.len == 0) report.lua.err(vm, error.FfiCtypeExpectedString, "ctype argument should be a non-empty type string", .{});

    if (!self.index.contains(ns)) report.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

    // Fast path: type already resolved in this namespace (from cdef or a prior ctype).
    // Avoids re-running the Aro frontend for repeated lookups of the same string.
    if (self.index.getPtr(ns).?.defs.get(type_str)) |existing| {
        existing.push(vm);
        return 1;
    }

    // First-class va_list: allow ffi.ctype(ns, "va_list") / "__builtin_va_list"
    // without requiring a prior #include <stdarg.h> in the namespace.
    if (isVaListTypeName(type_str)) {
        const ct = self.gpa.create(CType) catch |err| report.fatal(err, "Occured when allocating va_list CType", .{});
        // Cache under the requested name so subsequent lookups hit defs.
        const name = self.gpa.dupe(u8, type_str) catch |err| report.fatal(err, "Occured when duping va_list type name", .{});
        ct.* = .{
            .gpa = self.gpa,
            .inner = .va_list,
            .ffi_type = null,
            .metatable_ref = 0,
            .ref_count = 1,
            .display_name = name,
            .display_name_owned = false,
        };
        self.index.getPtr(ns).?.defs.put(name, ct) catch |err| report.fatal(err, "Occured when caching va_list CType", .{});
        ct.push(vm);
        ct.release();
        return 1;
    }

    // Resolve T into a typedef for the C frontend.
    // - void: plain typedef.
    // - Incomplete arrays including multi-dim outer-VLA forms
    //   ("int[]", "int[][10]", "int[][4][4]"): `typedef BASE name DIMS`
    //   so the outer rank stays incomplete.  Compound literal (T[]){0}
    //   would complete the outer rank to 1 and is wrong for VLAs.
    // - Fixed array types ("int[10]", "int[10][20]") or function declarators
    //   ("int (*)(int)"): compound literal (T){0}. Plain `typedef T name`
    //   is invalid for these declarator forms, and *(((T*)0)) is invalid
    //   for arrays (must be T(*)[N]).
    // - Everything else (structs including empty / nested-empty, data pointers,
    //   scalars): plain `typedef T name`, which avoids (T){0} - empty aggregates
    //   reject that initializer ("requires explicit braces").
    // Always inject va_list scaffolding so types that mention va_list
    // (e.g. "void (*)(va_list)") parse without a prior user typedef.
    const prior = self.index.getPtr(ns).?.cdef_sources.items;
    const source = if (std.mem.eql(u8, type_str, "void"))
        std.fmt.allocPrint(self.gpa, "{s}{s}\ntypedef void __" ++ build.name ++ "_ffi_ctype;\n", .{ va_list_c_preamble, prior }) catch |err| report.fatal(err, "Occured when formatting ctype source", .{})
    else if (incompleteArrayDeclarator(type_str)) |parts|
        std.fmt.allocPrint(self.gpa, "{s}{s}\ntypedef {s} __" ++ build.name ++ "_ffi_ctype{s};\n", .{ va_list_c_preamble, prior, parts.base, parts.dims }) catch |err| report.fatal(err, "Occured when formatting incomplete-array ctype source", .{})
    else if (std.mem.indexOfScalar(u8, type_str, '[') != null or std.mem.indexOfScalar(u8, type_str, '(') != null)
        std.fmt.allocPrint(self.gpa, "{s}{s}\ntypedef __typeof__( ({s}){{0}} ) __" ++ build.name ++ "_ffi_ctype;\n", .{ va_list_c_preamble, prior, type_str }) catch |err| report.fatal(err, "Occured when formatting ctype source", .{})
    else
        std.fmt.allocPrint(self.gpa, "{s}{s}\ntypedef {s} __" ++ build.name ++ "_ffi_ctype;\n", .{ va_list_c_preamble, prior, type_str }) catch |err| report.fatal(err, "Occured when formatting ctype source", .{});
    defer self.gpa.free(source);

    const owned = self.gpa.dupeSentinel(u8, source, 0) catch |err| report.fatal(err, "Occured when duping the ctype source", .{});
    const arena_allocator = self.arena.allocator();
    var diag: aro.Diagnostics = .{
        .output = .{
            .to_list = .{
                .messages = .empty,
                .arena = self.arena,
            },
        },
    };

    var environ_map = self.environ.createMap(self.gpa) catch |err| report.fatal(err, "Occured when creating Environ Map", .{});
    defer environ_map.deinit();

    var comp = aro.Compilation.init(.{
        .gpa = self.gpa,
        .arena = arena_allocator,
        .io = self.io,
        .diagnostics = &diag,
        .environ_map = &environ_map,
    }) catch |err| report.fatal(err, "Occured when initializing a compilation unit for ctype", .{});
    defer comp.deinit();
    configureAroCompilation(&comp);
    comp.type_store.initNamedTypes(&comp) catch |err| report.fatal(err, "Occured when initializing aro named types", .{});

    const src = comp.addSourceFromOwnedBuffer("<ffi.ctype>", owned, .user) catch |err| report.fatal(err, "Occured when adding C source for ctype", .{});

    var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| report.fatal(err, "Occured when initializing preprocessor for ctype", .{});
    defer pp.deinit();

    const eof = pp.preprocess(src) catch |err| report.fatal(err, "Occured when preprocessing C source for ctype", .{});
    pp.addToken(eof) catch |err| report.fatal(err, "Occured when adding EOF token for ctype", .{});

    var c_tree = pp.parse() catch |err| {
        pp.deinit();
        comp.deinit();
        environ_map.deinit();
        self.gpa.free(source);
        report.lua.err(vm, err, "Occured when parsing C into an AST for ctype", .{});
    };
    defer c_tree.deinit();

    if (comp.diagnostics.errors != 0) {
        const messages = comp.diagnostics.output.to_list.messages.items;
        for (messages) |*msg| {
            if (msg.location) |*loc| {
                loc.path = arena_allocator.dupe(u8, loc.path) catch |err| report.fatal(err, "Occured when duplicating diagnostic path", .{});
                loc.line = arena_allocator.dupe(u8, loc.line) catch |err| report.fatal(err, "Occured when duplicating diagnostic line", .{});
            }
        }
        // Prefer actionable Lua error over opaque compiler dump; aro diagnostics secondary.
        // Allocate suggestions on the Ffi arena: report.lua.err does not return, so a GPA
        // allocation here would leak under SafeAllocator (tests).
        const ns_ptr = self.index.getPtr(ns).?;
        const needle = extractTypeNeedle(type_str);
        const suggestions = suggestSimilarNames(arena_allocator, &ns_ptr.defs, needle, 5);
        c_tree.deinit();
        pp.deinit();
        comp.deinit();
        environ_map.deinit();
        self.gpa.free(source);
        report.lua.err(vm, error.FfiCtypeCompilationFailed, "unknown type in namespace; did you mean one of the suggestions?", .{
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
                    // Allocate on gpa (same as cdef) and intern into the namespace
                    // defs map so subsequent ctype(ns, type_str) hits the fast path
                    // instead of re-running Aro.  Nested child nodes created by
                    // initInner are also gpa-backed and force-freed with this root
                    // via CNamespace.deinit -> forceFree.
                    var ct = self.gpa.create(CType) catch |err| report.fatal(err, "Occured when allocating to translate ctype qualtype", .{ .type = type_str });
                    ct.init(self.gpa, td.qt, &comp, &c_tree) catch |err| report.fatal(err, "Occured when translating ctype qualtype", .{ .type = type_str });
                    // Intern under the exact (trimmed) request string so the
                    // next ctype(ns, type_str) is a HashMap lookup.  Key is
                    // owned by the defs map; display_name aliases it when
                    // the request is a simple identifier (or when no better
                    // name was already set during initInner).
                    const cache_key = self.gpa.dupe(u8, type_str) catch |err| report.fatal(err, "Occured when duping ctype cache key", .{ .type = type_str });
                    if (ct.display_name == null or isSimpleTypeIdentifier(type_str)) {
                        // Prefer the user-facing request string for simple ids.
                        // Do not free a previous display_name here: initInner
                        // only sets non-owned names (tag aliases).
                        ct.display_name = cache_key;
                        ct.display_name_owned = false;
                    }
                    self.index.getPtr(ns).?.defs.put(cache_key, ct) catch |err| report.fatal(err, "Occured when caching ctype result in namespace defs", .{ .type = type_str });
                    ct.push(vm); // retains for Lua userdata
                    ct.release(); // drop construction ownership; residual refs force-freed at Ffi.deinit via defs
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
        // Arena-backed: report.lua.err does not return (would leak GPA allocs).
        const suggestions = suggestSimilarNames(arena_allocator, &ns_ptr.defs, needle, 5);
        report.lua.err(vm, error.FfiCtypeTypeNotFound, "unknown type in namespace; did you mean one of the suggestions?", .{
            .namespace = ns,
            .type = type_str,
            .did_you_mean = suggestions,
        });
    }
}

// Initialize cd from Lua stack values first_arg..last_arg (LuaJIT-style).
pub fn initCDataFromArgs(self: anytype, vm: *zlua.Lua, cd: *const CData, first_arg: i32, last_arg: i32) void {
    if (last_arg < first_arg) return;
    const nargs = last_arg - first_arg + 1;

    switch (cd.ctype.inner) {
        .int, .float, .bool, .@"enum", .pointer, .null => {
            if (nargs > 1) report.lua.err(vm, error.FfiCdataExcessInitializers, "scalar cdata accepts at most one initializer", .{ .type = @tagName(cd.ctype.inner) });
            cd.set(vm, first_arg);
        },
        .array, .vector => {
            // Prefer static length; for incomplete arrays fall back to per-object VLA length.
            const len: u64 = switch (cd.ctype.inner) {
                .array => |arr| if (arr.len != 0) arr.len else (cd.vla_len orelse 0),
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
                    const s = vm.toString(first_arg) catch |err| report.fatal(err, "Occured when reading string initializer for ffi.cdata", .{});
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
            if (len != 0 and @as(u64, @intCast(nargs)) > len) report.lua.err(vm, error.FfiCdataExcessInitializers, "excess initializers for array cdata", .{ .len = len, .got = nargs });
            const nfill: i32 = if (len == 0) nargs else @intCast(@min(@as(u64, @intCast(nargs)), len));
            var i: i32 = 0;
            while (i < nfill) : (i += 1) self.initElement(vm, cd, i, first_arg + i);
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
        else => report.lua.err(vm, error.FfiCdataInitUnsupportedType, "cannot initialize cdata of this type with initializer arguments", .{ .type = @tagName(cd.ctype.inner) }),
    }
}

pub fn initElement(self: anytype, vm: *zlua.Lua, parent: *const CData, index: i64, arg: i32) void {
    const elem = self.cdataItem(vm, parent, index);
    if (vm.typeOf(arg) == .table and (elem.ctype.inner == .@"struct" or elem.ctype.inner == .@"union" or elem.ctype.inner == .array or elem.ctype.inner == .vector)) {
        self.initCDataFromArgs(vm, &elem, arg, arg);
    } else elem.set(vm, arg);
}

pub fn initArrayFromTable(self: anytype, vm: *zlua.Lua, cd: *const CData, table_index: i32, len: u64) void {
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
            if (excess) report.lua.err(vm, error.FfiCdataExcessInitializers, "excess initializers for array cdata", .{ .len = len });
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
        } else elem.set(vm, vm.getTop());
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

pub fn initRecordFromTable(self: anytype, vm: *zlua.Lua, cd: *const CData, table_index: i32, rec: CType.Record) void {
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

pub fn cdef(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE = 1;
    const SOURCE = 2;
    if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiCdefNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
    if (vm.typeOf(SOURCE) != .string) report.lua.err(vm, error.FfiCdefSourceExpectedString, "Source argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(SOURCE) });
    const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});
    const source = vm.toString(SOURCE) catch |err| report.fatal(err, "Occured when reading source argument from main Lua VM stack", .{});

    if (!self.index.contains(ns)) report.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

    // Prepend va_list scaffolding so the C frontend accepts va_list /
    // __builtin_va_list / __va_list_tag in user declarations.  Only the
    // user `source` is recorded in cdef_sources; the preamble is parse-time
    // only and is re-injected on every compile (including ctype).
    //
    // Single allocation transferred to the compilation unit - avoid an
    // intermediate buffer that would leak when report.lua.err longjmps past
    // Zig `defer` on diagnostic / redefinition error paths.
    const owned = blk: {
        const total = va_list_c_preamble.len + source.len;
        const buf = self.gpa.allocSentinel(u8, total, 0) catch |err| report.fatal(err, "Occured when allocating cdef source with va_list preamble", .{});
        @memcpy(buf[0..va_list_c_preamble.len], va_list_c_preamble);
        @memcpy(buf[va_list_c_preamble.len..][0..source.len], source);
        break :blk buf;
    };
    const arena_allocator = self.arena.allocator();
    var diag: aro.Diagnostics = .{
        .output = .{
            .to_list = .{
                .messages = .empty,
                .arena = self.arena,
            },
        },
    };

    var environ_map = self.environ.createMap(self.gpa) catch |err| report.fatal(err, "Occured when creating Environ Map", .{});
    defer environ_map.deinit();

    var comp = aro.Compilation.init(.{
        .gpa = self.gpa,
        .arena = arena_allocator,
        .io = self.io,
        .diagnostics = &diag,
        .environ_map = &environ_map,
    }) catch |err| report.fatal(err, "Occured when initializing a compilation unit", .{});
    defer comp.deinit();
    configureAroCompilation(&comp);
    comp.type_store.initNamedTypes(&comp) catch |err| report.fatal(err, "Occured when initializing aro named types", .{});

    const src = comp.addSourceFromOwnedBuffer("<ffi.cdef>", owned, .user) catch |err| report.fatal(err, "Occured when adding C source", .{});

    var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| report.fatal(err, "Occured when initializing preprocessor", .{});
    defer pp.deinit();

    const eof = pp.preprocess(src) catch |err| report.fatal(err, "Occured when preprocessing C source", .{});
    pp.addToken(eof) catch |err| report.fatal(err, "Occured when adding EOF token", .{});

    var c_tree = pp.parse() catch |err| {
        pp.deinit();
        comp.deinit();
        environ_map.deinit();
        report.lua.err(vm, err, "Occured when parsing C into an AST", .{});
    };
    defer c_tree.deinit();

    if (comp.diagnostics.errors != 0) {
        const messages = comp.diagnostics.output.to_list.messages.items;
        for (messages) |*msg| {
            if (msg.location) |*loc| {
                loc.path = arena_allocator.dupe(u8, loc.path) catch |err| report.fatal(err, "Occured when duplicating diagnostic path", .{});
                loc.line = arena_allocator.dupe(u8, loc.line) catch |err| report.fatal(err, "Occured when duplicating diagnostic line", .{});
            }
        }
        c_tree.deinit();
        pp.deinit();
        comp.deinit();
        environ_map.deinit();
        // Actionable summary first; full aro diagnostics as secondary detail.
        report.lua.err(vm, error.CdefCompilationFailed, "cdef failed to parse C declarations in namespace; see aro_diagnostics for details", .{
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
            // va_list scaffolding is re-injected on every cdef compile; skip
            // the preamble names rather than treating them as user redefinitions.
            if (isVaListTypeName(name_slice)) continue;
            c_tree.deinit();
            pp.deinit();
            comp.deinit();
            environ_map.deinit();
            report.lua.err(vm, error.FfiCdefDefinitionsAlreadyExists, "You can't redefined a definition", .{ .namespace = ns, .key = name_slice });
        }

        ct = self.gpa.create(CType) catch |err| report.fatal(err, "Occured when creating pointer CType for cdef", .{});
        ct.init(self.gpa, qt, &comp, &c_tree) catch |err| report.fatal(err, "Occured when translating qualtype", .{ .name = name_slice });
        name = self.gpa.dupe(u8, name_slice) catch |err| report.fatal(err, "Occured when allocating CType name", .{});
        // Prefer a tag name already captured during initInner (struct Foo /
        // union Bar / enum E).  Only fall back to the declaration name
        // (typedef alias, etc.) when no tag was available.
        if (ct.display_name == null) {
            ct.display_name = name;
            ct.display_name_owned = false;
        }

        self.index.getPtr(ns).?.defs.put(name, ct) catch |err| report.fatal(err, "Occured when adding CType definition", .{ .namespace = ns, .key = name });
    }
    // Record only the user source (not the va_list preamble) so subsequent
    // ctype recompiles prepend the preamble once rather than stacking copies.
    self.index.getPtr(ns).?.cdef_sources.appendSlice(self.gpa, source) catch |err| report.fatal(err, "Occured when concatenating definitions", .{ .namespace = ns, .key = name });

    return 0;
}

// Load a dynamic library by explicit filesystem path into a namespace.
// Path is required and must be a non-empty string (use ffi.bind for default search).
pub fn load(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE = 1;
    const PATH = 2;
    if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiLoadNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
    if (vm.getTop() < PATH) report.lua.err(vm, error.FfiLoadMissingPath, "load expects a non-empty path string (use ffi.bind for default search)", .{});
    if (vm.typeOf(PATH) != .string) report.lua.err(vm, error.FfiLoadPathExpectedString, "Path argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(PATH) });
    const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});
    const path = vm.toString(PATH) catch |err| report.fatal(err, "Occured when reading path argument from main Lua VM stack", .{});
    if (path.len == 0) report.lua.err(vm, error.FfiLoadEmptyPath, "load path must be non-empty (use ffi.bind for default search)", .{});

    if (!self.index.contains(ns)) report.lua.err(vm, error.FfiLoadUnknownNamespace, "This namespace does not exist", .{ .key = ns });

    self.index.getPtr(ns).?.dynlib = .{
        .named = std.DynLib.open(path) catch |err| switch (err) {
            error.FileNotFound, error.AccessDenied, error.NotElfFile, error.NotDynamicLibrary => report.lua.err(vm, error.FfiLoadDynLibOpenFailed, "Failed to open dynamic library", .{ .path = path }),
            else => report.fatal(err, "Occured when opening dynamic library", .{ .path = path }),
        },
    };

    return 0;
}

// Bind a namespace to the process default symbol search (dlopen(null)).
pub fn bind(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE = 1;
    if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiBindNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
    const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

    if (!self.index.contains(ns)) report.lua.err(vm, error.FfiBindUnknownNamespace, "This namespace does not exist", .{ .key = ns });

    self.index.getPtr(ns).?.dynlib = .{
        .default = std.c.dlopen(null, .{ .LAZY = true }) orelse report.fatal(error.FfiBindDlOpenNullFailed, "dlopen(null) failed", .{}),
    };

    return 0;
}

pub fn namespace(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE = 1;
    if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiNamespaceNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
    const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

    if (self.index.contains(ns)) report.lua.err(vm, error.FfiNamespaceNamespaceAlreadyExist, "This namespace is already used", .{ .key = ns });

    const duped = self.gpa.dupe(u8, ns) catch |err| report.fatal(err, "Occured when duping namespace key", .{});

    self.index.put(duped, undefined) catch |err| report.fatal(err, "Occured when adding namespace", .{});
    self.index.getPtr(ns).?.init(self.gpa);

    return 0;
}

pub fn cnamespaceIndex(self: anytype, vm: *zlua.Lua) i32 {
    const NAMESPACE_TABLE = 1;
    const NAME = 2;
    if (vm.typeOf(NAMESPACE_TABLE) != .table) report.lua.err(vm, error.FfiCNamespaceIndexNamespaceTableExpectedTable, "Namespace table argument should be a table from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE_TABLE) });
    if (vm.typeOf(NAME) != .string) report.lua.err(vm, error.FfiCNamespaceIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAME) });
    const name = vm.toString(NAME) catch |err| report.fatal(err, "Occured when reading name argument from main Lua VM stack", .{});

    const TOP_OF_STACK = -1;
    _ = vm.getField(NAMESPACE_TABLE, "__name");
    if (vm.typeOf(TOP_OF_STACK) != .string) report.lua.err(vm, error.FfiCNamespaceIndexMissingName, "cnamespace table is missing its __name field", .{});
    const ns = vm.toString(TOP_OF_STACK) catch |err| report.fatal(err, "Occured when reading __name from cnamespace table", .{});
    vm.pop(1);

    if (!self.index.contains(ns)) report.lua.err(vm, error.FfiCnamespaceIndexUnknownNamespace, "This namespace does not exist", .{ .key = ns });

    const ns_ptr = self.index.getPtr(ns).?;
    const arena_allocator = self.arena.allocator();
    const ct = ns_ptr.defs.get(name) orelse {
        // Arena-backed: report.lua.err does not return (would leak GPA allocs).
        const suggestions = suggestSimilarNames(arena_allocator, &ns_ptr.defs, name, 5);
        report.lua.err(vm, error.FfiCNamespaceIndexMissingDefinition, "unknown type or symbol in namespace; did you mean one of the suggestions?", .{
            .namespace = ns,
            .symbol = name,
            .did_you_mean = suggestions,
        });
    };

    if (ct.inner != .func) {
        ct.push(vm);
        return 1;
    }

    if (ns_ptr.dynlib == null) report.lua.err(vm, error.FfiCnamespaceIndexUnloadedLibrary, "You must load a dynamic library before using it", .{ .key = ns });

    // dlsym requires a NUL-terminated C string.  Lua/zlua toString
    // yields a length-bounded slice; the byte after the slice is not
    // guaranteed to be 0.  Always pass a temporary NUL-terminated copy.
    const name_z = arena_allocator.dupeSentinel(u8, name, 0) catch |err| report.fatal(err, "Occured when NUL-terminating symbol name for dlsym", .{ .symbol = name });
    const ptr = switch (ns_ptr.dynlib.?) {
        .named => |*n| n.lookup(*const anyopaque, name_z),
        .default => |d| std.c.dlsym(d, name_z.ptr),
    };

    var cd: CData = undefined;
    cd.init(ct, ptr orelse report.lua.err(vm, error.FfiCNamespaceIndexSymbolNotFound, "symbol not found in loaded library (definition exists but dlsym failed)", .{
        .namespace = ns,
        .symbol = name,
    }));
    cd.name = name;
    cd.push(vm);
    return 1;
}
