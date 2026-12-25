//! Process-wide FFI state (`Ffi`) and method implementations.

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
const IncompleteArrayParts = namespace_mod.IncompleteArrayParts;

const ffi_define = @import("ffi_define.zig");
const ffi_cast = @import("ffi_cast.zig");
const ffi_value = @import("ffi_value.zig");
const ffi_index = @import("ffi_index.zig");
const FieldAccessKind = ffi_index.FieldAccessKind;
const VecOp = ffi_index.VecOp;
const BinaryOp = ffi_index.BinaryOp;
const UnaryOp = ffi_index.UnaryOp;

pub const Callback = struct {
    cif: c.ffi_cif,
    arg_ffi_types: []?*c.ffi_type,
    closure: *c.ffi_closure,
    code: *anyopaque,
    func_ct: *CType,
    lua_ref: c_int,
    vm: *zlua.Lua,
    ffi: *Ffi,
};

pub fn callLuaCallback(cif: [*c]c.ffi_cif, ret: ?*anyopaque, args: [*c]?*anyopaque, user_data: ?*anyopaque) callconv(.c) void {
    _ = cif;
    // Preserve the errno observed on entry from C so that mana/Lua activity
    // inside the callback does not clobber it for the C caller on return.
    const saved_errno = errnoSave();
    defer errnoRestore(saved_errno);

    const cb: *Callback = @ptrCast(@alignCast(user_data.?));
    const vm = cb.vm;
    const func = cb.func_ct.inner.func;

    _ = vm.getIndexRaw(zlua.registry_index, cb.lua_ref);

    var tmp_arena_instance = std.heap.ArenaAllocator.init(cb.ffi.gpa);
    const tmp_arena_allocator = tmp_arena_instance.allocator();

    cb.ffi.pushPendingCallArena(&tmp_arena_instance);

    for (func.params, 0..) |param, i| {
        const slot = args[i] orelse {
            cb.ffi.freeAllPendingCallArenas();
            report.fatal(error.FfiCallbackNullArgSlot, "libffi passed a null argument slot", .{ .index = i });
        };
        cb.ffi.pushArgFromC(tmp_arena_allocator, vm, param.type, slot);
    }

    const nret: i32 = if (func.return_type.inner == .void) 0 else 1;

    vm.protectedCall(.{ .args = @intCast(func.params.len), .results = nret }) catch {
        cb.ffi.freeAllPendingCallArenas();
        vm.raiseError();
    };

    if (func.return_type.inner == .void) {
        cb.ffi.popPendingCallArena();
        tmp_arena_instance.deinit();
        return;
    }

    writeReturnToC(tmp_arena_allocator, vm, -1, func.return_type, ret.?) catch |err| {
        cb.ffi.freeAllPendingCallArenas();
        report.lua.err(vm, err, "Unexpected type for callback return data", .{});
    };
    vm.pop(1);
    cb.ffi.popPendingCallArena();
    tmp_arena_instance.deinit();
}

// Lua CFunction wrappers that forward into the Ffi singleton.  The same
// set of names is installed in both build and run contexts; setRunGlobals
// can replace individual entries with a wrong-context stub when needed.
const ffi = struct {
    fn address_of(vm: *zlua.Lua) i32 {
        return singleton.addressOf(vm);
    }

    fn int_cast(vm: *zlua.Lua) i32 {
        return singleton.intCast(vm);
    }

    fn enum_from_int(vm: *zlua.Lua) i32 {
        return singleton.enumFromInt(vm);
    }

    fn int_from_enum(vm: *zlua.Lua) i32 {
        return singleton.intFromEnum(vm);
    }

    fn float_cast(vm: *zlua.Lua) i32 {
        return singleton.floatCast(vm);
    }

    fn int_from_float(vm: *zlua.Lua) i32 {
        return singleton.intFromFloat(vm);
    }

    fn float_from_int(vm: *zlua.Lua) i32 {
        return singleton.floatFromInt(vm);
    }

    fn bit_cast(vm: *zlua.Lua) i32 {
        return singleton.bitCast(vm);
    }

    fn ptr_cast(vm: *zlua.Lua) i32 {
        return singleton.ptrCast(vm);
    }

    fn ptr_from_int(vm: *zlua.Lua) i32 {
        return singleton.ptrFromInt(vm);
    }

    fn int_from_ptr(vm: *zlua.Lua) i32 {
        return singleton.intFromPtr(vm);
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

    fn bind(vm: *zlua.Lua) i32 {
        return singleton.bind(vm);
    }

    fn namespace(vm: *zlua.Lua) i32 {
        return singleton.namespace(vm);
    }

    fn struct_from_table(vm: *zlua.Lua) i32 {
        return singleton.structFromTable(vm);
    }

    fn union_from_table(vm: *zlua.Lua) i32 {
        return singleton.unionFromTable(vm);
    }

    fn arr_from_table(vm: *zlua.Lua) i32 {
        return singleton.arrFromTable(vm);
    }

    fn vec_from_table(vm: *zlua.Lua) i32 {
        return singleton.vecFromTable(vm);
    }

    fn table_from_struct(vm: *zlua.Lua) i32 {
        return singleton.tableFromStruct(vm);
    }

    fn table_from_union(vm: *zlua.Lua) i32 {
        return singleton.tableFromUnion(vm);
    }

    fn table_from_arr(vm: *zlua.Lua) i32 {
        return singleton.tableFromArr(vm);
    }

    fn table_from_vec(vm: *zlua.Lua) i32 {
        return singleton.tableFromVec(vm);
    }

    fn arr_splat(vm: *zlua.Lua) i32 {
        return singleton.arrSplat(vm);
    }

    fn vec_splat(vm: *zlua.Lua) i32 {
        return singleton.vecSplat(vm);
    }

    fn struct_splat(vm: *zlua.Lua) i32 {
        return singleton.structSplat(vm);
    }

    fn union_splat(vm: *zlua.Lua) i32 {
        return singleton.unionSplat(vm);
    }

    fn abi(vm: *zlua.Lua) i32 {
        return singleton.abi(vm);
    }

    fn static_size_of(vm: *zlua.Lua) i32 {
        return singleton.staticSizeOf(vm);
    }

    fn runtime_size_of(vm: *zlua.Lua) i32 {
        return singleton.runtimeSizeOf(vm);
    }

    fn align_of(vm: *zlua.Lua) i32 {
        return singleton.alignOf(vm);
    }

    fn offset_of(vm: *zlua.Lua) i32 {
        return singleton.offsetOf(vm);
    }

    fn string_from_arr(vm: *zlua.Lua) i32 {
        return singleton.stringFromArr(vm);
    }

    fn string_from_ptr(vm: *zlua.Lua) i32 {
        return singleton.stringFromPtr(vm);
    }

    fn type_of(vm: *zlua.Lua) i32 {
        return singleton.typeOf(vm);
    }

    fn static_type_info(vm: *zlua.Lua) i32 {
        return singleton.staticTypeInfo(vm);
    }

    fn runtime_type_info(vm: *zlua.Lua) i32 {
        return singleton.runtimeTypeInfo(vm);
    }

    fn number_from_int(vm: *zlua.Lua) i32 {
        return singleton.numberFromInt(vm);
    }

    fn number_from_float(vm: *zlua.Lua) i32 {
        return singleton.numberFromFloat(vm);
    }

    fn bool_from_int(vm: *zlua.Lua) i32 {
        return singleton.boolFromInt(vm);
    }

    fn bool_from_float(vm: *zlua.Lua) i32 {
        return singleton.boolFromFloat(vm);
    }

    fn nil_from_nullptr(vm: *zlua.Lua) i32 {
        return singleton.nilFromNullptr(vm);
    }

    fn metatype(vm: *zlua.Lua) i32 {
        return singleton.metatype(vm);
    }

    fn metakind(vm: *zlua.Lua) i32 {
        return singleton.metakind(vm);
    }

    fn clear_metatype(vm: *zlua.Lua) i32 {
        return singleton.clearMetatype(vm);
    }

    fn gc(vm: *zlua.Lua) i32 {
        return singleton.gc(vm);
    }

    fn clear_gc(vm: *zlua.Lua) i32 {
        return singleton.clearGc(vm);
    }

    fn call(vm: *zlua.Lua) i32 {
        return singleton.call(vm);
    }

    fn errno(vm: *zlua.Lua) i32 {
        return singleton.errno(vm);
    }

    fn arr_index(vm: *zlua.Lua) i32 {
        return singleton.arrIndex(vm);
    }

    fn struct_index(vm: *zlua.Lua) i32 {
        return singleton.structIndex(vm);
    }

    fn union_index(vm: *zlua.Lua) i32 {
        return singleton.unionIndex(vm);
    }

    fn vec_index(vm: *zlua.Lua) i32 {
        return singleton.vecIndex(vm);
    }

    fn arr_new_index(vm: *zlua.Lua) i32 {
        return singleton.arrNewIndex(vm);
    }

    fn struct_new_index(vm: *zlua.Lua) i32 {
        return singleton.structNewIndex(vm);
    }

    fn union_new_index(vm: *zlua.Lua) i32 {
        return singleton.unionNewIndex(vm);
    }

    fn vec_new_index(vm: *zlua.Lua) i32 {
        return singleton.vecNewIndex(vm);
    }

    fn ptr_new_deref(vm: *zlua.Lua) i32 {
        return singleton.ptrNewDeref(vm);
    }

    fn vec_add(vm: *zlua.Lua) i32 {
        return singleton.vecAdd(vm);
    }

    fn vec_sub(vm: *zlua.Lua) i32 {
        return singleton.vecSub(vm);
    }

    fn vec_mul(vm: *zlua.Lua) i32 {
        return singleton.vecMul(vm);
    }

    fn vec_div(vm: *zlua.Lua) i32 {
        return singleton.vecDiv(vm);
    }

    fn vec_mod(vm: *zlua.Lua) i32 {
        return singleton.vecMod(vm);
    }

    fn vec_unm(vm: *zlua.Lua) i32 {
        return singleton.vecUnm(vm);
    }

    fn vec_pow(vm: *zlua.Lua) i32 {
        return singleton.vecPow(vm);
    }

    fn vec_band(vm: *zlua.Lua) i32 {
        return singleton.vecBand(vm);
    }

    fn vec_bor(vm: *zlua.Lua) i32 {
        return singleton.vecBor(vm);
    }

    fn vec_bxor(vm: *zlua.Lua) i32 {
        return singleton.vecBxor(vm);
    }

    fn vec_bnot(vm: *zlua.Lua) i32 {
        return singleton.vecBnot(vm);
    }

    fn vec_shl(vm: *zlua.Lua) i32 {
        return singleton.vecShl(vm);
    }

    fn vec_shr(vm: *zlua.Lua) i32 {
        return singleton.vecShr(vm);
    }

    fn ptr_deref(vm: *zlua.Lua) i32 {
        return singleton.ptrDeref(vm);
    }

    fn ptr_add(vm: *zlua.Lua) i32 {
        return singleton.ptrAdd(vm);
    }

    fn ptr_sub(vm: *zlua.Lua) i32 {
        return singleton.ptrSub(vm);
    }

    fn ptr_diff(vm: *zlua.Lua) i32 {
        return singleton.ptrDiff(vm);
    }

    fn ptr_eq(vm: *zlua.Lua) i32 {
        return singleton.ptrEq(vm);
    }

    fn ptr_lt(vm: *zlua.Lua) i32 {
        return singleton.ptrLt(vm);
    }

    fn ptr_le(vm: *zlua.Lua) i32 {
        return singleton.ptrLe(vm);
    }

    fn int64_add(vm: *zlua.Lua) i32 {
        return singleton.int64Add(vm);
    }

    fn int64_sub(vm: *zlua.Lua) i32 {
        return singleton.int64Sub(vm);
    }

    fn int64_mul(vm: *zlua.Lua) i32 {
        return singleton.int64Mul(vm);
    }

    fn int64_div(vm: *zlua.Lua) i32 {
        return singleton.int64Div(vm);
    }

    fn int64_mod(vm: *zlua.Lua) i32 {
        return singleton.int64Mod(vm);
    }

    fn int64_unm(vm: *zlua.Lua) i32 {
        return singleton.int64Unm(vm);
    }

    fn int64_pow(vm: *zlua.Lua) i32 {
        return singleton.int64Pow(vm);
    }

    fn int64_eq(vm: *zlua.Lua) i32 {
        return singleton.int64Eq(vm);
    }

    fn int64_lt(vm: *zlua.Lua) i32 {
        return singleton.int64Lt(vm);
    }

    fn int64_le(vm: *zlua.Lua) i32 {
        return singleton.int64Le(vm);
    }

    fn int64_band(vm: *zlua.Lua) i32 {
        return singleton.int64Band(vm);
    }

    fn int64_bor(vm: *zlua.Lua) i32 {
        return singleton.int64Bor(vm);
    }

    fn int64_bxor(vm: *zlua.Lua) i32 {
        return singleton.int64Bxor(vm);
    }

    fn int64_bnot(vm: *zlua.Lua) i32 {
        return singleton.int64Bnot(vm);
    }

    fn int64_shl(vm: *zlua.Lua) i32 {
        return singleton.int64Shl(vm);
    }

    fn int64_shr(vm: *zlua.Lua) i32 {
        return singleton.int64Shr(vm);
    }

    fn uint64_add(vm: *zlua.Lua) i32 {
        return singleton.uint64Add(vm);
    }

    fn uint64_sub(vm: *zlua.Lua) i32 {
        return singleton.uint64Sub(vm);
    }

    fn uint64_mul(vm: *zlua.Lua) i32 {
        return singleton.uint64Mul(vm);
    }

    fn uint64_div(vm: *zlua.Lua) i32 {
        return singleton.uint64Div(vm);
    }

    fn uint64_mod(vm: *zlua.Lua) i32 {
        return singleton.uint64Mod(vm);
    }

    fn uint64_unm(vm: *zlua.Lua) i32 {
        return singleton.uint64Unm(vm);
    }

    fn uint64_pow(vm: *zlua.Lua) i32 {
        return singleton.uint64Pow(vm);
    }

    fn uint64_eq(vm: *zlua.Lua) i32 {
        return singleton.uint64Eq(vm);
    }

    fn uint64_lt(vm: *zlua.Lua) i32 {
        return singleton.uint64Lt(vm);
    }

    fn uint64_le(vm: *zlua.Lua) i32 {
        return singleton.uint64Le(vm);
    }

    fn uint64_band(vm: *zlua.Lua) i32 {
        return singleton.uint64Band(vm);
    }

    fn uint64_bor(vm: *zlua.Lua) i32 {
        return singleton.uint64Bor(vm);
    }

    fn uint64_bxor(vm: *zlua.Lua) i32 {
        return singleton.uint64Bxor(vm);
    }

    fn uint64_bnot(vm: *zlua.Lua) i32 {
        return singleton.uint64Bnot(vm);
    }

    fn uint64_shl(vm: *zlua.Lua) i32 {
        return singleton.uint64Shl(vm);
    }

    fn uint64_shr(vm: *zlua.Lua) i32 {
        return singleton.uint64Shr(vm);
    }

    fn is_ctype(vm: *zlua.Lua) i32 {
        return singleton.isCtype(vm);
    }

    fn is_cdata(vm: *zlua.Lua) i32 {
        return singleton.isCdata(vm);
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

        fn __gc(vm: *zlua.Lua) i32 {
            return singleton.cdataGc(vm);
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

pub const Ffi = struct {
    arena: std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    environ: *const std.process.Environ,
    index: std.StringHashMap(CNamespace),
    end_implicit_defs: usize,
    pending_call_arenas: std.ArrayList(*std.heap.ArenaAllocator) = .empty,
    callbacks: std.ArrayList(*Callback),
    // gpa-allocated CType nodes not in a namespace (e.g. address_of). Freed after lua_close.
    orphan_ctypes: std.ArrayList(*CType),
    // Cached scalar 64-bit integer ctypes for mana.int64* / mana.uint64* helpers.
    // Lazily created; force-freed via orphan_ctypes on deinit.
    ct_int64: ?*CType = null,
    ct_uint64: ?*CType = null,
    // Cached void and void* ctypes for the explicit ffi.NULL sentinel.
    ct_void: ?*CType = null,
    ct_void_ptr: ?*CType = null,
    // Predicate-based metatypes (registration order; first matching predicate wins).
    // Used as fallback after the exact CType.metatable_ref.
    // Each entry holds registry refs to a Lua predicate function and a metatable.
    predicate_metatypes: std.ArrayList(PredicateMetatype) = .empty,

    const PredicateMetatype = struct {
        predicate_ref: c_int,
        mt_ref: c_int,
    };

    fn pushPendingCallArena(self: *@This(), arena: *std.heap.ArenaAllocator) void {
        self.pending_call_arenas.append(self.gpa, arena) catch |err| report.fatal(err, "pending_call_arenas append failed", .{});
    }

    fn popPendingCallArena(self: *@This()) void {
        if (self.pending_call_arenas.items.len > 0) _ = self.pending_call_arenas.pop();
    }

    fn freeAllPendingCallArenas(self: *@This()) void {
        while (self.pending_call_arenas.items.len > 0) self.pending_call_arenas.pop().?.deinit();
    }

    pub fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
        self.arena = .init(std.heap.page_allocator);
        self.gpa = gpa;
        self.io = io;
        self.environ = environ;
        self.index = .init(self.gpa);
        self.pending_call_arenas = .empty;
        self.callbacks = .empty;
        self.orphan_ctypes = .empty;
        self.predicate_metatypes = .empty;
        // Field defaults are ignored when the singleton is `undefined`; clear
        // the cached 64-bit ctypes explicitly so ensureInt64CType / ensureUint64CType
        // do not treat garbage pointers as live caches.
        self.ct_int64 = null;
        self.ct_uint64 = null;
        self.ct_void = null;
        self.ct_void_ptr = null;

        self.end_implicit_defs = blk: {
            var diag: aro.Diagnostics = .{ .output = .ignore };
            const arena_allocator = self.arena.allocator();
            var comp = aro.Compilation.init(.{
                .gpa = self.gpa,
                .arena = arena_allocator,
                .io = self.io,
                .diagnostics = &diag,
                .environ_map = null,
            }) catch |err| report.fatal(err, "Occured when initializing a compilation unit to compute end of implicit definitions", .{});
            defer comp.deinit();
            configureAroCompilation(&comp);
            comp.type_store.initNamedTypes(&comp) catch |err| report.fatal(err, "Occured when initializing aro named types", .{});
            const dummy_source = self.gpa.dupeSentinel(u8, "", 0) catch |err| report.fatal(err, "Occured when duping an empty string to compute end of implicit definitions", .{});
            const src = comp.addSourceFromOwnedBuffer("<dummy>", dummy_source, .user) catch |err| report.fatal(err, "Occured when adding C source to compute end of implicit definitions", .{});
            var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| report.fatal(err, "Occured when initializing preprocessor to compute end of implicit definitions", .{});
            defer pp.deinit();
            const eof = pp.preprocess(src) catch |err| report.fatal(err, "Occured when preprocessing C source to compute end of implicit definitions", .{});
            pp.addToken(eof) catch |err| report.fatal(err, "Occured when adding EOF token to compute end of implicit definitions", .{});
            var c_tree = pp.parse() catch |err| report.fatal(err, "Occured when parsing C into an AST to compute end of implicit definitions", .{});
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

        // Predicate metatype refs are process-lifetime (like callbacks);
        // skip unref if the VM is already gone. Just free the list.
        self.predicate_metatypes.deinit(self.gpa);

        var it = self.index.iterator();
        while (it.next()) |entry| {
            self.gpa.free(entry.key_ptr.*);
            entry.value_ptr.deinit();
        }
        self.index.deinit();
        self.arena.deinit();
        self.pending_call_arenas.deinit(self.gpa);
    }

    pub fn setBuildGlobals(self: *@This(), vm: *zlua.Lua) void {
        const TABLE = -2;

        const Fn = struct {
            fn push(l: *zlua.Lua, name: [:0]const u8, f: zlua.CFn) void {
                l.pushFunction(f);
                l.setField(TABLE, name);
            }
        };

        // ffi root table
        vm.newTable();

        // CData metatable
        vm.newTable();
        Fn.push(vm, "__tostring", zlua.wrap(ffi.CData.__tostring));
        Fn.push(vm, "__gc", zlua.wrap(ffi.CData.__gc));
        Fn.push(vm, "__index", zlua.wrap(ffi.CData.__index));
        Fn.push(vm, "__newindex", zlua.wrap(ffi.CData.__newindex));
        Fn.push(vm, "__call", zlua.wrap(ffi.CData.__call));
        Fn.push(vm, "__len", zlua.wrap(ffi.CData.__len));
        Fn.push(vm, "__unm", zlua.wrap(ffi.CData.__unm));
        Fn.push(vm, "__bnot", zlua.wrap(ffi.CData.__bnot));
        Fn.push(vm, "__add", zlua.wrap(ffi.CData.__add));
        Fn.push(vm, "__sub", zlua.wrap(ffi.CData.__sub));
        Fn.push(vm, "__mul", zlua.wrap(ffi.CData.__mul));
        Fn.push(vm, "__div", zlua.wrap(ffi.CData.__div));
        Fn.push(vm, "__mod", zlua.wrap(ffi.CData.__mod));
        Fn.push(vm, "__pow", zlua.wrap(ffi.CData.__pow));
        Fn.push(vm, "__concat", zlua.wrap(ffi.CData.__concat));
        Fn.push(vm, "__eq", zlua.wrap(ffi.CData.__eq));
        Fn.push(vm, "__lt", zlua.wrap(ffi.CData.__lt));
        Fn.push(vm, "__le", zlua.wrap(ffi.CData.__le));
        Fn.push(vm, "__band", zlua.wrap(ffi.CData.__band));
        Fn.push(vm, "__bor", zlua.wrap(ffi.CData.__bor));
        Fn.push(vm, "__bxor", zlua.wrap(ffi.CData.__bxor));
        Fn.push(vm, "__shl", zlua.wrap(ffi.CData.__shl));
        Fn.push(vm, "__shr", zlua.wrap(ffi.CData.__shr));
        vm.setField(TABLE, "CData");

        // CType metatable
        vm.newTable();
        Fn.push(vm, "__eq", zlua.wrap(ffi.CType.__eq));
        vm.setField(TABLE, "CType");

        // Index metatable
        vm.newTable();
        Fn.push(vm, "__index", zlua.wrap(ffi.Index.__index));
        vm.setField(TABLE, "Index");

        // CNamespace metatable
        vm.newTable();
        Fn.push(vm, "__index", zlua.wrap(ffi.CNamespace.__index));
        vm.setField(TABLE, "CNamespace");

        // API functions
        Fn.push(vm, "abi", zlua.wrap(ffi.abi));
        Fn.push(vm, "address_of", zlua.wrap(ffi.address_of));
        Fn.push(vm, "call", zlua.wrap(ffi.call));
        Fn.push(vm, "errno", zlua.wrap(ffi.errno));
        Fn.push(vm, "int_cast", zlua.wrap(ffi.int_cast));
        Fn.push(vm, "enum_from_int", zlua.wrap(ffi.enum_from_int));
        Fn.push(vm, "int_from_enum", zlua.wrap(ffi.int_from_enum));
        Fn.push(vm, "float_cast", zlua.wrap(ffi.float_cast));
        Fn.push(vm, "int_from_float", zlua.wrap(ffi.int_from_float));
        Fn.push(vm, "float_from_int", zlua.wrap(ffi.float_from_int));
        Fn.push(vm, "bit_cast", zlua.wrap(ffi.bit_cast));
        Fn.push(vm, "ptr_cast", zlua.wrap(ffi.ptr_cast));
        Fn.push(vm, "ptr_from_int", zlua.wrap(ffi.ptr_from_int));
        Fn.push(vm, "int_from_ptr", zlua.wrap(ffi.int_from_ptr));
        Fn.push(vm, "callback", zlua.wrap(ffi.callback));
        Fn.push(vm, "cdata", zlua.wrap(ffi.cdata));
        Fn.push(vm, "cdef", zlua.wrap(ffi.cdef));
        Fn.push(vm, "ctype", zlua.wrap(ffi.ctype));
        Fn.push(vm, "arr_index", zlua.wrap(ffi.arr_index));
        Fn.push(vm, "struct_index", zlua.wrap(ffi.struct_index));
        Fn.push(vm, "union_index", zlua.wrap(ffi.union_index));
        Fn.push(vm, "vec_index", zlua.wrap(ffi.vec_index));
        Fn.push(vm, "arr_new_index", zlua.wrap(ffi.arr_new_index));
        Fn.push(vm, "struct_new_index", zlua.wrap(ffi.struct_new_index));
        Fn.push(vm, "union_new_index", zlua.wrap(ffi.union_new_index));
        Fn.push(vm, "vec_new_index", zlua.wrap(ffi.vec_new_index));
        Fn.push(vm, "ptr_new_deref", zlua.wrap(ffi.ptr_new_deref));
        Fn.push(vm, "vec_add", zlua.wrap(ffi.vec_add));
        Fn.push(vm, "vec_sub", zlua.wrap(ffi.vec_sub));
        Fn.push(vm, "vec_mul", zlua.wrap(ffi.vec_mul));
        Fn.push(vm, "vec_div", zlua.wrap(ffi.vec_div));
        Fn.push(vm, "vec_mod", zlua.wrap(ffi.vec_mod));
        Fn.push(vm, "vec_unm", zlua.wrap(ffi.vec_unm));
        Fn.push(vm, "vec_pow", zlua.wrap(ffi.vec_pow));
        Fn.push(vm, "vec_band", zlua.wrap(ffi.vec_band));
        Fn.push(vm, "vec_bor", zlua.wrap(ffi.vec_bor));
        Fn.push(vm, "vec_bxor", zlua.wrap(ffi.vec_bxor));
        Fn.push(vm, "vec_bnot", zlua.wrap(ffi.vec_bnot));
        Fn.push(vm, "vec_shl", zlua.wrap(ffi.vec_shl));
        Fn.push(vm, "vec_shr", zlua.wrap(ffi.vec_shr));
        Fn.push(vm, "is_ctype", zlua.wrap(ffi.is_ctype));
        Fn.push(vm, "is_cdata", zlua.wrap(ffi.is_cdata));
        Fn.push(vm, "load", zlua.wrap(ffi.load));
        Fn.push(vm, "bind", zlua.wrap(ffi.bind));
        Fn.push(vm, "namespace", zlua.wrap(ffi.namespace));
        Fn.push(vm, "struct_from_table", zlua.wrap(ffi.struct_from_table));
        Fn.push(vm, "union_from_table", zlua.wrap(ffi.union_from_table));
        Fn.push(vm, "arr_from_table", zlua.wrap(ffi.arr_from_table));
        Fn.push(vm, "vec_from_table", zlua.wrap(ffi.vec_from_table));
        Fn.push(vm, "table_from_struct", zlua.wrap(ffi.table_from_struct));
        Fn.push(vm, "table_from_union", zlua.wrap(ffi.table_from_union));
        Fn.push(vm, "table_from_arr", zlua.wrap(ffi.table_from_arr));
        Fn.push(vm, "table_from_vec", zlua.wrap(ffi.table_from_vec));
        Fn.push(vm, "arr_splat", zlua.wrap(ffi.arr_splat));
        Fn.push(vm, "vec_splat", zlua.wrap(ffi.vec_splat));
        Fn.push(vm, "struct_splat", zlua.wrap(ffi.struct_splat));
        Fn.push(vm, "union_splat", zlua.wrap(ffi.union_splat));
        Fn.push(vm, "static_size_of", zlua.wrap(ffi.static_size_of));
        Fn.push(vm, "runtime_size_of", zlua.wrap(ffi.runtime_size_of));
        Fn.push(vm, "align_of", zlua.wrap(ffi.align_of));
        Fn.push(vm, "offset_of", zlua.wrap(ffi.offset_of));
        Fn.push(vm, "string_from_arr", zlua.wrap(ffi.string_from_arr));
        Fn.push(vm, "string_from_ptr", zlua.wrap(ffi.string_from_ptr));
        Fn.push(vm, "type_of", zlua.wrap(ffi.type_of));
        Fn.push(vm, "static_type_info", zlua.wrap(ffi.static_type_info));
        Fn.push(vm, "runtime_type_info", zlua.wrap(ffi.runtime_type_info));
        Fn.push(vm, "number_from_int", zlua.wrap(ffi.number_from_int));
        Fn.push(vm, "number_from_float", zlua.wrap(ffi.number_from_float));
        Fn.push(vm, "bool_from_int", zlua.wrap(ffi.bool_from_int));
        Fn.push(vm, "bool_from_float", zlua.wrap(ffi.bool_from_float));
        Fn.push(vm, "nil_from_nullptr", zlua.wrap(ffi.nil_from_nullptr));
        Fn.push(vm, "metatype", zlua.wrap(ffi.metatype));
        Fn.push(vm, "metakind", zlua.wrap(ffi.metakind));
        Fn.push(vm, "clear_metatype", zlua.wrap(ffi.clear_metatype));
        Fn.push(vm, "gc", zlua.wrap(ffi.gc));
        Fn.push(vm, "clear_gc", zlua.wrap(ffi.clear_gc));
        Fn.push(vm, "ptr_deref", zlua.wrap(ffi.ptr_deref));
        Fn.push(vm, "ptr_add", zlua.wrap(ffi.ptr_add));
        Fn.push(vm, "ptr_sub", zlua.wrap(ffi.ptr_sub));
        Fn.push(vm, "ptr_diff", zlua.wrap(ffi.ptr_diff));
        Fn.push(vm, "ptr_eq", zlua.wrap(ffi.ptr_eq));
        Fn.push(vm, "ptr_lt", zlua.wrap(ffi.ptr_lt));
        Fn.push(vm, "ptr_le", zlua.wrap(ffi.ptr_le));
        Fn.push(vm, "int64_add", zlua.wrap(ffi.int64_add));
        Fn.push(vm, "int64_sub", zlua.wrap(ffi.int64_sub));
        Fn.push(vm, "int64_mul", zlua.wrap(ffi.int64_mul));
        Fn.push(vm, "int64_div", zlua.wrap(ffi.int64_div));
        Fn.push(vm, "int64_mod", zlua.wrap(ffi.int64_mod));
        Fn.push(vm, "int64_unm", zlua.wrap(ffi.int64_unm));
        Fn.push(vm, "int64_pow", zlua.wrap(ffi.int64_pow));
        Fn.push(vm, "int64_eq", zlua.wrap(ffi.int64_eq));
        Fn.push(vm, "int64_lt", zlua.wrap(ffi.int64_lt));
        Fn.push(vm, "int64_le", zlua.wrap(ffi.int64_le));
        Fn.push(vm, "int64_band", zlua.wrap(ffi.int64_band));
        Fn.push(vm, "int64_bor", zlua.wrap(ffi.int64_bor));
        Fn.push(vm, "int64_bxor", zlua.wrap(ffi.int64_bxor));
        Fn.push(vm, "int64_bnot", zlua.wrap(ffi.int64_bnot));
        Fn.push(vm, "int64_shl", zlua.wrap(ffi.int64_shl));
        Fn.push(vm, "int64_shr", zlua.wrap(ffi.int64_shr));
        Fn.push(vm, "uint64_add", zlua.wrap(ffi.uint64_add));
        Fn.push(vm, "uint64_sub", zlua.wrap(ffi.uint64_sub));
        Fn.push(vm, "uint64_mul", zlua.wrap(ffi.uint64_mul));
        Fn.push(vm, "uint64_div", zlua.wrap(ffi.uint64_div));
        Fn.push(vm, "uint64_mod", zlua.wrap(ffi.uint64_mod));
        Fn.push(vm, "uint64_unm", zlua.wrap(ffi.uint64_unm));
        Fn.push(vm, "uint64_pow", zlua.wrap(ffi.uint64_pow));
        Fn.push(vm, "uint64_eq", zlua.wrap(ffi.uint64_eq));
        Fn.push(vm, "uint64_lt", zlua.wrap(ffi.uint64_lt));
        Fn.push(vm, "uint64_le", zlua.wrap(ffi.uint64_le));
        Fn.push(vm, "uint64_band", zlua.wrap(ffi.uint64_band));
        Fn.push(vm, "uint64_bor", zlua.wrap(ffi.uint64_bor));
        Fn.push(vm, "uint64_bxor", zlua.wrap(ffi.uint64_bxor));
        Fn.push(vm, "uint64_bnot", zlua.wrap(ffi.uint64_bnot));
        Fn.push(vm, "uint64_shl", zlua.wrap(ffi.uint64_shl));
        Fn.push(vm, "uint64_shr", zlua.wrap(ffi.uint64_shr));

        // Platform constants
        _ = vm.pushString(@tagName(builtin.cpu.arch));
        vm.setField(TABLE, "arch");
        _ = vm.pushString(@tagName(builtin.os.tag));
        vm.setField(TABLE, "os");

        // Explicit null pointer sentinel (void *).
        // Built while the ffi table is still on the stack: CData.push uses
        // getGlobal("ffi"), which is not published yet, so set the CData
        // metatable from the in-construction table instead.
        const arena_allocator = self.arena.allocator();
        {
            const ct = self.ensureVoidPtrCType();
            const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "alloc ffi.NULL storage", .{});
            ptr_storage.* = null;
            _ = ct.retain();
            const userdata = vm.newUserdata(CData, 0);
            userdata.* = .{
                .ctype = ct,
                .value = @ptrCast(ptr_storage),
                .name = null,
                .gc_ref = 0,
                .vla_len = null,
            };
            _ = vm.getField(-2, "CData");
            vm.setMetatable(-2);
            vm.setField(-2, "NULL");
        }

        // ffi.C = {} with Index metatable
        vm.newTable();
        _ = vm.getField(TABLE, "Index");
        vm.setMetatable(TABLE);
        vm.setField(TABLE, "C");

        // Publish under mana.ffi (create mana table if needed).
        // The ffi root table is still on the stack (same as the old setGlobal("ffi")).
        {
            _ = vm.getGlobal("mana");
            if (vm.typeOf(-1) != .table) {
                vm.pop(1);
                vm.newTable();
            }
            // stack: ... ffi_root, mana
            vm.pushValue(-2);
            vm.setField(-2, "ffi");
            vm.setGlobal("mana");
            // pop the original ffi root (mirrors previous setGlobal behaviour)
            vm.pop(1);
        }
    }

    pub fn setRunGlobals(self: @This(), vm: *zlua.Lua, run_wrong_context_fn: zlua.CFn) void {
        _ = .{ self, vm, run_wrong_context_fn };
    }

    pub const ctype = ffi_define.ctype;
    pub const initCDataFromArgs = ffi_define.initCDataFromArgs;
    pub const initElement = ffi_define.initElement;
    pub const initArrayFromTable = ffi_define.initArrayFromTable;
    pub const initRecordFromTable = ffi_define.initRecordFromTable;
    pub const cdata = ffi_value.cdata;
    pub const stringFromArr = ffi_value.stringFromArr;
    pub const stringFromPtr = ffi_value.stringFromPtr;
    pub const cdef = ffi_define.cdef;
    pub const load = ffi_define.load;
    pub const bind = ffi_define.bind;
    pub const namespace = ffi_define.namespace;
    pub const cnamespaceIndex = ffi_define.cnamespaceIndex;
    pub const indexIndex = ffi_value.indexIndex;

    pub fn errno(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        const p = errnoLocation();
        // Get: refresh the snapshot from libc so an explicit store through
        // __errno_location() (or a restore that only wrote the libc cell) is
        // observed without requiring a foreign call that sets errno.
        if (vm.getTop() < 1 or vm.typeOf(1) == .nil) {
            setLastErrno(p.*);
            vm.pushInteger(getLastErrno());
            return 1;
        }
        if (vm.typeOf(1) != .number) report.lua.err(vm, error.FfiErrnoExpectedNumber, "ffi.errno setter expects an integer", .{ .lua_type = vm.typeOf(1) });
        // Set: previous value comes from *live* libc, not last_errno.  A
        // managed call to __errno_location() (e.g. test helpers that save /
        // restore errno around stderr writes) snapshots whatever libc held at
        // call time - including a transient 0 left by write(2) - and can leave
        // last_errno stale while a later restore has already put the real
        // value back into the libc cell.  Returning p.* matches LuaJIT and
        // stays correct across that pattern.
        const prev: c_int = p.*;
        const new_val: c_int = @intCast(vm.toInteger(1) catch |err| report.fatal(err, "Occured when reading ffi.errno value", .{}));
        setLastErrno(new_val);
        vm.pushInteger(prev);
        return 1;
    }

    // Invoke a C function (or function-pointer) cdata via libffi.
    //
    // Arguments must all be CData - plain Lua numbers/booleans/strings are
    // rejected.  Fixed parameters must match the declared types exactly
    // (use ffi.int_cast / ffi.float_cast / etc. for conversions).  Variadic
    // tail arguments go through inferVarargTypeAndValue, which likewise
    // requires exact-typed CData and performs no C default promotions.
    pub fn call(self: *@This(), vm: *zlua.Lua) i32 {
        const CDATA = 1;

        if (!CData.is(vm, CDATA)) report.fatal(error.FfiCallCdataExpectedCData, "ffi.call expected a CData userdata", .{ .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.call", .{});
        // Cast/callback cdata may lack a symbol name; never force-unwrap.
        const fn_name: []const u8 = cd.name orelse "<anonymous>";

        const func: CType.Func, const fn_ptr: *const fn () callconv(.c) void = switch (cd.ctype.inner) {
            .func => .{ cd.ctype.inner.func, @ptrCast(cd.value) },
            .pointer => |p| blk: {
                if (p.item.inner != .func) report.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{ .name = fn_name });
                const stored = @as(*align(1) const ?*anyopaque, @ptrCast(cd.value)).*;
                if (stored == null) report.lua.err(vm, error.FfiCdataCallNullFunction, "null function pointer", .{ .name = fn_name });
                break :blk .{ p.item.inner.func, @ptrCast(stored.?) };
            },
            else => report.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{ .name = fn_name }),
        };

        const fixed = func.params.len;
        const got: usize = @intCast(vm.getTop() - 1);

        if (func.is_variadic) {
            if (got < fixed) report.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got, .function = fn_name });
        } else {
            if (got != fixed) report.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got, .function = fn_name });
        }

        var tmp_arena_instance = std.heap.ArenaAllocator.init(self.gpa);
        var arena_owned = true;
        defer {
            if (arena_owned) tmp_arena_instance.deinit();
        }
        const tmp_arena_allocator = tmp_arena_instance.allocator();

        var arg_types: std.ArrayList(?*c.ffi_type) = .empty;
        var arg_values: std.ArrayList(?*anyopaque) = .empty;

        for (0..func.params.len) |i| {
            arg_types.append(tmp_arena_allocator, func.params[i].type.getFfiType() catch |err| report.fatal(err, "Occured when getting ffi_type for parameter", .{ .function = fn_name })) catch |err| report.fatal(err, "Occured when adding ffi_type for parameter", .{ .function = fn_name });
            const lua_index: i32 = @intCast(i + 2);
            // ffi.call accepts only CData arguments (no plain Lua values).
            if (!CData.is(vm, lua_index)) {
                tmp_arena_instance.deinit();
                arena_owned = false;
                report.lua.err(vm, error.FfiCallArgExpectedCData, "ffi.call argument must be a CData userdata", .{ .function = fn_name, .arg = i + 1, .lua_type = vm.typeOf(lua_index) });
            }
            arg_values.append(tmp_arena_allocator, cFromLua(tmp_arena_allocator, vm, lua_index, func.params[i].type) catch |err| switch (err) {
                error.CFromLuaUnsupportedFfiType, error.ExpectedInteger, error.ExpectedNumber, error.ExpectedUserdata => {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    report.lua.err(vm, err, "Unexpected type for argument", .{ .function = fn_name });
                },
                error.OutOfMemory => report.fatal(err, "callback return conversion failed", .{ .function = fn_name }),
            }) catch |err| report.fatal(err, "Occured when adding value for parameter", .{ .function = fn_name });
        }

        if (func.is_variadic) {
            for (fixed..got) |i| {
                const lua_index: i32 = @intCast(i + 2);
                // ffi.call accepts only CData args, including variadic ones.
                if (!CData.is(vm, lua_index)) {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    report.lua.err(vm, error.FfiCallArgExpectedCData, "ffi.call argument must be a CData userdata", .{ .function = fn_name, .arg = i + 1, .lua_type = vm.typeOf(lua_index) });
                }
                const vararg_type, const vararg_value = inferVarargTypeAndValue(tmp_arena_allocator, vm, lua_index) catch |err| {
                    tmp_arena_instance.deinit();
                    arena_owned = false;
                    report.lua.err(vm, err, "Occured when inferring variadic argument type and value", .{ .function = fn_name });
                };
                arg_types.append(tmp_arena_allocator, vararg_type) catch |err| report.fatal(err, "Occured when adding ffi_type for variadic argument", .{ .function = fn_name });
                arg_values.append(tmp_arena_allocator, vararg_value) catch |err| report.fatal(err, "Occured when adding value for variadic argument", .{ .function = fn_name });
            }
        }

        const ret_type = func.return_type.getFfiType() catch |err| report.fatal(err, "Occured when getting ffi_type for return type", .{ .function = fn_name });

        var cif: c.ffi_cif = undefined;
        const status = if (func.is_variadic)
            c.ffi_prep_cif_var(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), @intCast(got), ret_type, if (got > 0) @ptrCast(arg_types.items) else null)
        else
            c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), ret_type, if (fixed > 0) @ptrCast(arg_types.items) else null);
        if (status != c.FFI_OK) {
            tmp_arena_instance.deinit();
            arena_owned = false;
            report.fatal(error.CdataCallFfiPrepCifFailed, "ffi_prep_cif failed", .{ .status = status, .function = fn_name });
        }

        const ret_size = func.return_type.sizeOf();
        const ret_align = func.return_type.alignOf();
        const arena_allocator = self.arena.allocator();
        const ret_ptr: ?*anyopaque = if (func.return_type.inner == .void)
            null
        else blk: {
            const min_abi_size = @sizeOf(c.ffi_arg);
            const alloc_size = @max(if (ret_size == 0) 1 else ret_size, min_abi_size);
            const abi_align: std.mem.Alignment = .fromByteUnits(@alignOf(c.ffi_arg));
            const alloc_align = std.mem.Alignment.max(ret_align, abi_align);
            const bytes = allocAligned(arena_allocator, alloc_align, alloc_size) catch |err| report.fatal(err, "Occured when allocating return storage", .{ .function = fn_name });
            @memset(bytes, 0);
            break :blk @ptrCast(bytes.ptr);
        };

        self.pushPendingCallArena(&tmp_arena_instance);

        // The foreign call is allowed (and expected) to set errno.
        // Everything after it must preserve that value.
        c.ffi_call(&cif, fn_ptr, ret_ptr, if (got > 0) @ptrCast(arg_values.items) else null);

        // Snapshot the errno left by the C function, then keep libc and the
        // mana snapshot in sync across post-call cleanup.  Deinit the
        // temporary argument arena *before* the final publish so allocator
        // activity cannot stick; the deferred deinit is then a no-op.
        errnoSnapshotFromLibc();
        self.popPendingCallArena();
        tmp_arena_instance.deinit();
        arena_owned = false;
        errnoPublishSnapshot();

        if (func.return_type.inner == .void) return 0;

        // ret_cd allocation / push go through allocAligned (errno-safe) and
        // the Lua stack; re-publish the snapshot in case anything else
        // touched libc errno.
        var ret_cd: CData = undefined;
        ret_cd.init(func.return_type, ret_ptr.?);
        ret_cd.push(vm);
        errnoPublishSnapshot();
        return 1;
    }

    pub const cdataItem = ffi_index.cdataItem;
    pub const isAnonymousFieldName = ffi_index.isAnonymousFieldName;
    pub const findFieldInRecord = ffi_index.findFieldInRecord;
    pub const tryCdataField = ffi_index.tryCdataField;
    const fieldAccessKind = ffi_index.fieldAccessKind;
    const formatCTypeName = ffi_index.formatCTypeName;
    const formatCTypeNameCanonical = ffi_index.formatCTypeNameCanonical;
    const formatCDataValue = ffi_index.formatCDataValue;
    const formatCDataNested = ffi_index.formatCDataNested;
    const formatCDataSequence = ffi_index.formatCDataSequence;
    const formatCDataRecord = ffi_index.formatCDataRecord;
    const formatCDataString = ffi_index.formatCDataString;
    pub const getMetatypeField = ffi_index.getMetatypeField;
    const cdataToString = ffi_index.cdataToString;
    const cdataIndex = ffi_index.cdataIndex;
    const cdataNewIndex = ffi_index.cdataNewIndex;
    const cdataBinaryOp = ffi_index.cdataBinaryOp;
    const cdataUnaryOp = ffi_index.cdataUnaryOp;
    const cdataCall = ffi_index.cdataCall;

    fn pushArgFromC(self: *@This(), arena_allocator: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, arg_storage: *anyopaque) void {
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
                    self.freeAllPendingCallArenas();
                    report.lua.err(vm, error.FfiCallbackUnsupportedType, "unsupported callback arg int", .{});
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
                const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "callback pointer arg storage allocation failed", .{});
                ptr_storage.* = p;
                cd.init(ct, @ptrCast(ptr_storage));
                cd.push(vm);
                return;
            },
            .@"struct", .@"union", .array => {
                const size = ct.sizeOf();
                const alignment = ct.alignOf();

                const src: [*]const u8 = @ptrCast(arg_storage);

                const buf = allocAligned(arena_allocator, alignment, if (size == 0) 1 else size) catch |err| report.fatal(err, "callback aggregate arg allocation failed", .{});
                if (size > 0) @memcpy(buf[0..size], src[0..size]);

                var cd: CData = undefined;
                cd.init(ct, buf.ptr);
                cd.push(vm);
                return;
            },
            // Opaque va_list handle: libffi delivers a pointer value (see getFfiType).
            // Store the handle itself in arena-backed cdata for the Lua side.
            .va_list => {
                const p = @as(*const ?*anyopaque, @ptrCast(@alignCast(arg_storage))).*;
                const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "callback va_list arg storage allocation failed", .{});
                ptr_storage.* = p;
                var cd: CData = undefined;
                cd.init(ct, @ptrCast(ptr_storage));
                cd.push(vm);
                return;
            },
            else => {
                self.freeAllPendingCallArenas();
                report.lua.err(vm, error.FfiCallbackUnsupportedType, "unsupported callback arg type", .{ .type = @tagName(ct.inner) });
            },
        }
        luaFromC(arena_allocator, vm, ct, &storage);
    }

    fn createCallback(self: *@This(), vm: *zlua.Lua, func_ct: *CType, lua_fn_index: i32) !*Callback {
        const func = func_ct.inner.func;

        if (func.is_variadic) report.lua.err(vm, error.FfiCallbackVariadicUnsupported, "callbacks with a variadic C signature are not supported", .{});

        vm.pushValue(lua_fn_index);
        const r = vm.ref(zlua.registry_index);
        if (r == zlua.ref_nil or r == zlua.no_ref) report.fatal(error.FfiCallbackRefFailed, "failed to ref Lua callback", .{});

        const arena_allocator = self.arena.allocator();
        const arg_ffi = try arena_allocator.alloc(?*c.ffi_type, func.params.len);
        for (func.params, 0..) |p, i| arg_ffi[i] = p.type.getFfiType() catch |err| report.fatal(err, "callback param ffi_type", .{});
        const ret_ffi = func.return_type.getFfiType() catch |err| report.fatal(err, "callback return ffi_type", .{});

        var cif: c.ffi_cif = undefined;
        const st = c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(func.params.len), ret_ffi, if (func.params.len > 0) @ptrCast(arg_ffi.ptr) else null);
        if (st != c.FFI_OK) report.fatal(error.FfiCallbackPrepCif, "ffi_prep_cif failed", .{ .status = st });

        var code: ?*anyopaque = null;
        const closure_mem = c.ffi_closure_alloc(@sizeOf(c.ffi_closure), &code);
        if (closure_mem == null or code == null) report.fatal(error.FfiCallbackAlloc, "ffi_closure_alloc failed", .{});

        const cb = try arena_allocator.create(Callback);
        cb.* = .{
            .cif = cif,
            .arg_ffi_types = arg_ffi,
            .closure = @ptrCast(@alignCast(closure_mem)),
            .code = code.?,
            .func_ct = func_ct.retain(),
            .lua_ref = r,
            .vm = vm,
            .ffi = self,
        };

        const pst = c.ffi_prep_closure_loc(cb.closure, &cb.cif, callLuaCallback, cb, cb.code);
        if (pst != c.FFI_OK) report.fatal(error.FfiCallbackPrepClosure, "ffi_prep_closure_loc failed", .{ .status = pst });

        // Track for Ffi.deinit to free the closure / residual func_ct refs.
        self.callbacks.append(self.gpa, cb) catch |err| report.fatal(err, "callback list append failed", .{});

        return cb;
    }

    // Allocate zeroed storage for ct, fill from stack slot 2 via scalar conversion, push CData.
    pub const pushScalarConverted = ffi_cast.pushScalarConverted;
    pub const ensureInt64CType = ffi_cast.ensureInt64CType;
    pub const ensureUint64CType = ffi_cast.ensureUint64CType;
    pub const ensureVoidCType = ffi_value.ensureVoidCType;
    const ensureVoidPtrCType = ffi_value.ensureVoidPtrCType;
    const pushNullVoidPtr = ffi_value.pushNullVoidPtr;
    const isSigned64Kind = ffi_cast.isSigned64Kind;
    const isUnsigned64Kind = ffi_cast.isUnsigned64Kind;
    const readI64Operand = ffi_cast.readI64Operand;
    const readU64Operand = ffi_cast.readU64Operand;
    pub const pushI64Result = ffi_cast.pushI64Result;
    pub const pushU64Result = ffi_cast.pushU64Result;
    pub const int64Add = ffi_cast.int64Add;
    pub const int64Sub = ffi_cast.int64Sub;
    pub const int64Mul = ffi_cast.int64Mul;
    pub const int64Div = ffi_cast.int64Div;
    pub const int64Mod = ffi_cast.int64Mod;
    pub const int64Unm = ffi_cast.int64Unm;
    pub const int64Pow = ffi_cast.int64Pow;
    pub const int64Eq = ffi_cast.int64Eq;
    pub const int64Lt = ffi_cast.int64Lt;
    pub const int64Le = ffi_cast.int64Le;
    pub const uint64Add = ffi_cast.uint64Add;
    pub const uint64Sub = ffi_cast.uint64Sub;
    pub const uint64Mul = ffi_cast.uint64Mul;
    pub const uint64Div = ffi_cast.uint64Div;
    pub const uint64Mod = ffi_cast.uint64Mod;
    pub const uint64Unm = ffi_cast.uint64Unm;
    pub const uint64Pow = ffi_cast.uint64Pow;
    pub const uint64Eq = ffi_cast.uint64Eq;
    pub const uint64Lt = ffi_cast.uint64Lt;
    pub const uint64Le = ffi_cast.uint64Le;
    const shiftCountFromI64 = ffi_cast.shiftCountFromI64;
    const shiftCountFromU64 = ffi_cast.shiftCountFromU64;
    pub const int64Band = ffi_cast.int64Band;
    pub const int64Bor = ffi_cast.int64Bor;
    pub const int64Bxor = ffi_cast.int64Bxor;
    pub const int64Bnot = ffi_cast.int64Bnot;
    pub const int64Shl = ffi_cast.int64Shl;
    pub const int64Shr = ffi_cast.int64Shr;
    pub const uint64Band = ffi_cast.uint64Band;
    pub const uint64Bor = ffi_cast.uint64Bor;
    pub const uint64Bxor = ffi_cast.uint64Bxor;
    pub const uint64Bnot = ffi_cast.uint64Bnot;
    pub const uint64Shl = ffi_cast.uint64Shl;
    pub const uint64Shr = ffi_cast.uint64Shr;
    pub const intCast = ffi_cast.intCast;
    pub const enumFromInt = ffi_cast.enumFromInt;
    pub const intFromEnum = ffi_cast.intFromEnum;
    pub const floatCast = ffi_cast.floatCast;
    pub const intFromFloat = ffi_cast.intFromFloat;
    pub const floatFromInt = ffi_cast.floatFromInt;
    pub const ptrFromInt = ffi_cast.ptrFromInt;
    pub const intFromPtr = ffi_cast.intFromPtr;
    pub const bitCast = ffi_cast.bitCast;
    pub const ptrCast = ffi_cast.ptrCast;

    pub fn callback(self: *@This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiCallbackMissingArgs, "callback expects a function CType and a Lua function", .{});
        if (!CType.is(vm, CTYPE)) report.lua.err(vm, error.FfiCallbackCtypeExpectedCType, "callback first argument should be a CType userdata", .{ .lua_type = vm.typeOf(CTYPE) });
        if (vm.typeOf(INIT) != .function) report.lua.err(vm, error.FfiCallbackExpectedFunction, "callback second argument should be a Lua function", .{ .lua_type = vm.typeOf(INIT) });

        const ct = (vm.toUserdata(*CType, CTYPE) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.callback", .{})).*;

        const func_ct = switch (ct.inner) {
            .func => ct,
            .pointer => |p| if (p.item.inner == .func) p.item else null,
            else => null,
        } orelse report.lua.err(vm, error.FfiCallbackNotFunctionType, "callback requires a function or function-pointer type", .{});

        const cb = self.createCallback(vm, func_ct, INIT) catch |err| report.fatal(err, "failed to create FFI callback", .{});

        var cd: CData = undefined;
        const arena_allocator = self.arena.allocator();
        if (ct.inner == .pointer) {
            const ptr_storage = arena_allocator.create(?*anyopaque) catch |err| report.fatal(err, "Occured when allocating memory for ffi.callback", .{});
            ptr_storage.* = cb.code;
            cd.init(ct, @ptrCast(ptr_storage));
        } else cd.init(ct, cb.code);
        cd.push(vm);
        return 1;
    }

    // Size of a static CType (0 for incomplete arrays / VLS prefix only).
    pub const staticSizeOf = ffi_value.staticSizeOf;
    pub const runtimeSizeOf = ffi_value.runtimeSizeOf;
    pub const alignOf = ffi_value.alignOf;
    pub const offsetOf = ffi_value.offsetOf;
    pub const typeOf = ffi_value.typeOf;
    const pushTypeinfoTable = ffi_value.pushTypeinfoTable;
    pub const staticTypeInfo = ffi_value.staticTypeInfo;
    pub const runtimeTypeInfo = ffi_value.runtimeTypeInfo;
    pub const metatype = ffi_value.metatype;
    pub const metakind = ffi_value.metakind;
    pub const clearMetatype = ffi_value.clearMetatype;
    pub const gc = ffi_value.gc;
    pub const clearGc = ffi_value.clearGc;
    pub const cdataGc = ffi_value.cdataGc;
    pub const arrIndex = ffi_index.arrIndex;
    pub const structIndex = ffi_index.structIndex;
    pub const unionIndex = ffi_index.unionIndex;
    pub const vecIndex = ffi_index.vecIndex;
    pub const writeChildValue = ffi_index.writeChildValue;
    pub const arrNewIndex = ffi_index.arrNewIndex;
    pub const ptrNewDeref = ffi_index.ptrNewDeref;
    pub const structNewIndex = ffi_index.structNewIndex;
    pub const unionNewIndex = ffi_index.unionNewIndex;
    pub const vecNewIndex = ffi_index.vecNewIndex;
    const vecRequireVector = ffi_index.vecRequireVector;
    pub const vecAllocResult = ffi_index.vecAllocResult;
    const vecLoad = ffi_index.vecLoad;
    const vecStore = ffi_index.vecStore;
    const vecBinarySimd = ffi_index.vecBinarySimd;
    const vecUnarySimd = ffi_index.vecUnarySimd;
    const tryVecBinarySimd = ffi_index.tryVecBinarySimd;
    const tryVecUnarySimd = ffi_index.tryVecUnarySimd;
    const vecReadScalarBits = ffi_index.vecReadScalarBits;
    pub const vecBinary = ffi_index.vecBinary;
    pub const vecUnary = ffi_index.vecUnary;
    pub const vecAdd = ffi_index.vecAdd;
    pub const vecSub = ffi_index.vecSub;
    pub const vecMul = ffi_index.vecMul;
    pub const vecDiv = ffi_index.vecDiv;
    pub const vecMod = ffi_index.vecMod;
    pub const vecUnm = ffi_index.vecUnm;
    pub const vecPow = ffi_index.vecPow;
    pub const vecBand = ffi_index.vecBand;
    pub const vecBor = ffi_index.vecBor;
    pub const vecBxor = ffi_index.vecBxor;
    pub const vecBnot = ffi_index.vecBnot;
    pub const vecShl = ffi_index.vecShl;
    pub const vecShr = ffi_index.vecShr;
    pub const pointerAddressFromCData = ffi_index.pointerAddressFromCData;
    pub const pointerElementSize = ffi_index.pointerElementSize;
    pub const readPointerOffset = ffi_index.readPointerOffset;
    pub const pointerTypesCompatible = ffi_index.pointerTypesCompatible;
    pub const pushPointerFromAddress = ffi_index.pushPointerFromAddress;
    pub const ptrAdd = ffi_index.ptrAdd;
    pub const ptrSub = ffi_index.ptrSub;
    pub const ptrDiff = ffi_index.ptrDiff;
    pub const ptrEq = ffi_index.ptrEq;
    pub const ptrLt = ffi_index.ptrLt;
    pub const ptrLe = ffi_index.ptrLe;
    pub const ptrDeref = ffi_index.ptrDeref;
    pub const numberFromInt = ffi_value.numberFromInt;
    pub const numberFromFloat = ffi_value.numberFromFloat;
    pub const boolFromInt = ffi_value.boolFromInt;
    pub const boolFromFloat = ffi_value.boolFromFloat;
    pub const nilFromNullptr = ffi_value.nilFromNullptr;
    pub const pushLuaFromCData = ffi_value.pushLuaFromCData;
    pub const structFromTable = ffi_value.structFromTable;
    pub const unionFromTable = ffi_value.unionFromTable;
    pub const arrFromTable = ffi_value.arrFromTable;
    pub const vecFromTable = ffi_value.vecFromTable;
    pub const tableFromStruct = ffi_value.tableFromStruct;
    pub const tableFromUnion = ffi_value.tableFromUnion;
    pub const tableFromArr = ffi_value.tableFromArr;
    pub const tableFromVec = ffi_value.tableFromVec;
    pub const arrSplat = ffi_value.arrSplat;
    pub const vecSplat = ffi_value.vecSplat;
    pub const structSplat = ffi_value.structSplat;
    pub const unionSplat = ffi_value.unionSplat;
    pub const abi = ffi_value.abi;
    pub const addressOf = ffi_value.addressOf;
    pub const isCtype = ffi_value.isCtype;
    pub const isCdata = ffi_value.isCdata;
    const ctypeEq = ffi_value.ctypeEq;
};

pub var singleton: Ffi = undefined;
