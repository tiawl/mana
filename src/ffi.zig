//! Custom Foreign Function Interface for Lua, built on libffi and the Aro
//! C parser.
//!
//! Provides an explicit, lower-level alternative to the LuaJIT FFI.  There
//! are no silent integer promotions, array decays, or C-syntax sugar; every
//! conversion and call must be expressed with the dedicated helpers
//! (`mana.ffi.int_cast`, `mana.ffi.call`, etc.).  Call-argument marshalling also
//! rejects plain Lua numbers and strings: box them first with
//! `mana.ffi.cdata`, `mana.ffi.struct_from_table`/`mana.ffi.arr_from_table`/..., `mana.ffi.int_cast`,
//! `mana.ffi.float_cast`, or `mana.ffi.string_from_arr` / `mana.ffi.string_from_ptr`.  Field and element writes use the
//! dedicated `mana.ffi.struct_new_index` / `mana.ffi.arr_new_index` / `mana.ffi.union_new_index` /
//! `mana.ffi.vec_new_index` / `mana.ffi.ptr_new_deref` helpers and require the value to
//! already be CData (no plain Lua numbers, strings, or tables).
//! Types are first-class userdata (CType / CData) with predictable lifetime
//! and metatype sharing for recursive structures.  The module is initialised
//! once and published under `mana.ffi` for both the build and run contexts.
//!
//! Performance notes:
//! - `ctype` results are interned in the namespace `defs` map after the first
//!   successful Aro resolve, so repeated `ffi.ctype(ns, "T")` is a HashMap
//!   lookup instead of a full C frontend compile.  Type strings are normalised
//!   (`int *` / `int*` / collapsed keyword spacing) so equivalent spellings
//!   share one cache entry.
//! - `cdef` already populates the same map; va_list is a special-cased path.
//! - Nested child CType nodes created during translation are gpa-backed and
//!   force-freed with their root via `CNamespace.deinit`.

const std = @import("std");
const builtin = @import("builtin");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const report = @import("report");
const build = @import("build");

// errno model (snapshot at the FFI boundary)
//
// mana is Linux-only.  The practical LuaJIT-like guarantee is that errno after
// a foreign call remains observable, even if mana then allocates / converts
// return values.  We do **not** wrap the Lua VM allocator (that path is too
// hot); instead:
//
//   1. After every managed `ffi_call`, snapshot libc errno into the
//      thread-local `last_errno` and re-publish it to libc after post-call
//      cleanup (arena deinit, return cdata push, ...).
//   2. Host ops that can clobber errno (`allocAligned`, callback body) still
//      save/restore the live libc value so direct readers of
//      `__errno_location()` (and `ffi.errno`) keep seeing the post-call
//      value across mana-driven allocations.
//   3. `mana.ffi.errno([n])` reads/writes `last_errno` and mirrors the value
//      into libc so the two stay in sync.
//
// Pure Lua activity that never re-enters mana can still overwrite libc errno
// via the stock frealloc path; that is the inherent limit of not being a
// Lua fork.  Scripts that observe errno through `mana.ffi.errno` or that
// re-enter mana before reading stay correct.

// Use the same libc entry point the rest of the process uses.  std.c._errno()
// is usually identical, but under some link configurations (static Zig bits
// + dynamic libc, or multiple libc copies) the two can point at different
// TLS slots.  Always going through __errno_location keeps the value that a
// real C call wrote visible to later FFI reads.
extern "c" fn __errno_location() *c_int;

// Cached per-thread address of errno; __errno_location is stable for a thread.
threadlocal var errno_slot: ?*c_int = null;
// Last errno observed at a managed FFI boundary (post-ffi_call, or set via
// mana.ffi.errno).  Published back to libc after host cleanup so observers
// of either last_errno or *__errno_location agree.
threadlocal var last_errno: c_int = 0;

fn errnoPtr() *c_int {
    if (errno_slot) |p| return p;
    const p: *c_int = __errno_location();
    errno_slot = p;
    return p;
}

// Save the current libc errno; pair with `errnoRestore`.
pub fn errnoSave() c_int {
    // Volatile view prevents the compiler from sinking the load across a
    // preceding foreign call.
    const p: *volatile c_int = @ptrCast(errnoPtr());
    return p.*;
}

// Restore a previously saved libc errno value.
pub fn errnoRestore(saved: c_int) void {
    const p: *volatile c_int = @ptrCast(errnoPtr());
    p.* = saved;
}

// Record libc errno into the mana snapshot (call after ffi_call returns).
fn errnoSnapshotFromLibc() void {
    last_errno = errnoSave();
}

// Write the mana snapshot back to libc (call after host cleanup that may
// have clobbered errno).
fn errnoPublishSnapshot() void {
    errnoRestore(last_errno);
}

fn allocAligned(allocator: std.mem.Allocator, alignment: std.mem.Alignment, size: usize) std.mem.Allocator.Error![]u8 {
    // Preserve the live libc errno across the allocation so a preceding C
    // call's status (or an explicit set via __errno_location / ffi.errno)
    // remains visible after mana creates cdata.
    const saved = errnoSave();
    defer errnoRestore(saved);

    if (size == 0) return try allocator.alloc(u8, 0);
    const ptr = allocator.rawAlloc(size, alignment, @returnAddress()) orelse return error.OutOfMemory;
    return ptr[0..size];
}

// Fully opaque handle for C `va_list` / `__builtin_va_list`.
// Layout is intentionally not modeled per OS/arch: the object is always a
// pointer-sized handle.  libffi always receives it by reference
// (`ffi_type_pointer`); callbacks and ordinary calls pass the handle through
// without interpreting platform-specific fields.
const VaListStorage = *opaque {};

fn isVaListTypeName(name: []const u8) bool {
    return std.mem.eql(u8, name, "va_list") or
        std.mem.eql(u8, name, "__builtin_va_list") or
        std.mem.eql(u8, name, "__va_list_tag") or
        std.mem.eql(u8, name, "std::va_list");
}

// Canonicalise a ctype request string for the defs intern table.
//
// Goals:
//   - "int *" and "int*" share one cache entry
//   - "unsigned  long" collapses to "unsigned long"
//   - leading/trailing whitespace is stripped
// Spaces that separate type keywords are preserved; spaces adjacent to
// declarator punctuation (* [ ] ( ) ,) are removed.
//
// Writes into `buf` (must be at least `raw.len` bytes).  Returns the
// normalised slice (a sub-slice of `buf`).
fn normalizeCTypeString(raw: []const u8, buf: []u8) []const u8 {
    const trimmed = std.mem.trim(u8, raw, &std.ascii.whitespace);
    if (trimmed.len == 0) return buf[0..0];
    std.debug.assert(buf.len >= trimmed.len);

    var out_len: usize = 0;
    var i: usize = 0;
    while (i < trimmed.len) {
        const ch = trimmed[i];
        if (std.ascii.isWhitespace(ch)) {
            // Skip the whole whitespace run, then decide whether a single
            // separating space is needed between two identifier-like chars.
            var j = i + 1;
            while (j < trimmed.len and std.ascii.isWhitespace(trimmed[j])) : (j += 1) {}
            const prev = if (out_len > 0) buf[out_len - 1] else 0;
            const next = if (j < trimmed.len) trimmed[j] else 0;
            const prev_id = std.ascii.isAlphanumeric(prev) or prev == '_';
            const next_id = std.ascii.isAlphanumeric(next) or next == '_';
            // Keep one space only between keywords / identifiers
            // ("unsigned long", "struct Foo").  Drop spaces next to *[](), etc.
            if (prev_id and next_id) {
                buf[out_len] = ' ';
                out_len += 1;
            }
            i = j;
            continue;
        }
        buf[out_len] = ch;
        out_len += 1;
        i += 1;
    }
    return buf[0..out_len];
}

// True when `s` is a single C identifier (no spaces, pointers, arrays, ...).
// Used to decide whether a ctype() request string is a user typedef/tag name
// worth recording as CType.display_name.
fn isSimpleTypeIdentifier(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s, 0..) |ch, i| {
        const ok = (ch >= 'a' and ch <= 'z') or
            (ch >= 'A' and ch <= 'Z') or
            ch == '_' or
            (i > 0 and ch >= '0' and ch <= '9');
        if (!ok) return false;
    }
    return true;
}

// Best-effort extraction of a struct/union/enum tag name from an Aro record
// (or similar) value.  Different Aro versions expose the name under slightly
// different field shapes; we probe the common ones and return null when none
// match so mana still builds against older snapshots.
fn aroRecordTagName(rec: anytype, comp: *const aro.Compilation) ?[]const u8 {
    const T = @TypeOf(rec);
    // Probe common field names that may hold a StringId-like tag.
    inline for (.{ "name", "decl_name", "tag_name", "identifier" }) |fname| {
        if (@hasField(T, fname)) {
            const n = @field(rec, fname);
            const NT = @TypeOf(n);
            // Optional StringId
            if (@typeInfo(NT) == .optional) {
                if (n) |nn| {
                    if (@hasDecl(@TypeOf(nn), "lookup")) {
                        const s: []const u8 = nn.lookup(comp);
                        if (s.len > 0) return s;
                    }
                }
                continue;
            }
            // StringId with .lookup(comp)
            if (@hasDecl(NT, "lookup")) {
                const s: []const u8 = n.lookup(comp);
                if (s.len > 0) return s;
                continue;
            }
            // Raw []const u8 / [:0]const u8
            if (@typeInfo(NT) == .pointer) {
                const s: []const u8 = n;
                if (s.len > 0) return s;
            }
        }
    }
    return null;
}

// Injected into every cdef/ctype C frontend compile.  aro already provides
// `__builtin_va_list` (and typically `__va_list_tag`); we only alias the
// portable `va_list` name.  CType.initInner maps the system representation
// (SysV: `__va_list_tag[1]`, AArch64: a record, etc.) to first-class `.va_list`.
//
// MSVC fixed-width integers (__int8/16/32/64), calling-convention keywords
// (__cdecl/__stdcall/...), and __declspec are provided by Aro when MS
// extensions are enabled in configureAroCompilation.  Do NOT typedef
// __intN here: with ms_extensions on they are keywords, and a typedef
// yields "cannot combine with previous 'signed char' specifier".
const va_list_c_preamble =
    \\typedef __builtin_va_list va_list;
    \\
;

// Configure an Aro Compilation so that the subset of GCC/MSVC extensions
// LuaJIT accepts for layout and calling conventions is available:
//   * GNU + MS attribute/keyword forms
//   * default pragma handlers (including #pragma pack)
// Fields that do not exist on the linked Aro version are simply skipped;
// the helper is intentionally tolerant so mana still builds against older
// Aro snapshots.
fn configureAroCompilation(comp: *aro.Compilation) void {
    // Aro's Compilation.init already registers the default pragma handlers
    // (GCC, clang, pack, ...).  Calling addDefaultPragmaHandlers a second
    // time hits putNoClobber -> assert(!found_existing) and panics.  Only
    // install them when the map is still empty (older Aro / custom init).
    if (@hasDecl(aro.Compilation, "addDefaultPragmaHandlers") and
        @hasField(aro.Compilation, "pragma_handlers"))
    {
        if (comp.pragma_handlers.count() == 0) comp.addDefaultPragmaHandlers() catch {};
    }

    if (@hasField(aro.Compilation, "langopts")) {
        const lo = &comp.langopts;
        // Enable the MS / GNU attribute surface so headers that use
        // __declspec, __ptr32/__ptr64, mode, packed, aligned, etc. parse.
        // Fields absent on older Aro snapshots are skipped.
        if (@hasField(@TypeOf(lo.*), "ms_extensions")) lo.ms_extensions = true;
        if (@hasField(@TypeOf(lo.*), "declspec_attrs")) lo.declspec_attrs = true;
        if (@hasField(@TypeOf(lo.*), "ms_types")) lo.ms_types = true;
        if (@hasField(@TypeOf(lo.*), "gnuc_version")) {
            // Non-zero so __attribute__((...)) forms are recognised.
            if (lo.gnuc_version == 0) lo.gnuc_version = 4_02_00;
        }
        if (@hasField(@TypeOf(lo.*), "emulate_msvc")) lo.emulate_msvc = false;
        if (@hasField(@TypeOf(lo.*), "has_attribute_support")) lo.has_attribute_support = true;
    }
}

// Best-effort extraction of an explicit pointer width (bits) from an Aro
// pointer type node.  Returns null when the linked Aro version does not
// expose a size / ptr32 / ptr64 field, or when the pointer is host-sized.

// Map an Aro `_BitInt` / mode-derived integer node to a mana int kind.
// Returns error when the width is exotic or the Aro node shape is unknown.
fn mapAroBitInt(bi: anytype) error{CTypeInitTypeUnsupportedAroType}!aro.TypeStore.Type.Int {
    const bits: u16 = blk: {
        if (@hasField(@TypeOf(bi), "bits")) break :blk @intCast(@field(bi, "bits"));
        if (@hasField(@TypeOf(bi), "bitsize")) break :blk @intCast(@field(bi, "bitsize"));
        return error.CTypeInitTypeUnsupportedAroType;
    };
    const signed: bool = blk: {
        if (@hasField(@TypeOf(bi), "signedness")) {
            const s = @field(bi, "signedness");
            if (@typeInfo(@TypeOf(s)) == .@"enum") break :blk s == .signed;
            if (@TypeOf(s) == bool) break :blk s;
        }
        if (@hasField(@TypeOf(bi), "signed")) break :blk @field(bi, "signed");
        break :blk true;
    };
    return switch (bits) {
        8 => if (signed) .schar else .uchar,
        16 => if (signed) .short else .ushort,
        24 => if (signed) .int24 else .uint24,
        32 => if (signed) .int else .uint,
        64 => if (signed) .long_long else .ulong_long,
        128 => if (signed) .int128 else .uint128,
        else => error.CTypeInitTypeUnsupportedAroType,
    };
}

fn aroPointerBitWidth(ptr_ty: anytype) ?u8 {
    const T = @TypeOf(ptr_ty);
    // Common field names across Aro snapshots.
    if (@hasField(T, "size")) {
        const s = ptr_ty.size;
        // size may be an enum (.near / .far / .default) or an integer byte count.
        if (@typeInfo(@TypeOf(s)) == .@"enum") {
            const name = @tagName(s);
            if (std.mem.eql(u8, name, "ptr32") or std.mem.eql(u8, name, "near") or std.mem.eql(u8, name, "32")) return 32;
            if (std.mem.eql(u8, name, "ptr64") or std.mem.eql(u8, name, "far") or std.mem.eql(u8, name, "64")) return 64;
            return null;
        }
        if (@typeInfo(@TypeOf(s)) == .int or @typeInfo(@TypeOf(s)) == .comptime_int) {
            const bytes: usize = @intCast(s);
            if (bytes == 4) return 32;
            if (bytes == 8) return 64;
            if (bytes == 2) return 16;
            return null;
        }
    }
    if (@hasField(T, "bit_width")) {
        const bw = ptr_ty.bit_width;
        if (@typeInfo(@TypeOf(bw)) == .optional) {
            if (bw) |v| return @intCast(v);
            return null;
        }
        return @intCast(bw);
    }
    if (@hasField(T, "ptr_size")) {
        const ps = ptr_ty.ptr_size;
        if (@typeInfo(@TypeOf(ps)) == .@"enum") {
            const name = @tagName(ps);
            if (std.mem.eql(u8, name, "ptr32") or std.mem.indexOf(u8, name, "32") != null) return 32;
            if (std.mem.eql(u8, name, "ptr64") or std.mem.indexOf(u8, name, "64") != null) return 64;
        }
    }
    return null;
}

fn isSystemVaListTagRecord(rec: anytype, comp: *const aro.Compilation) bool {
    // Identify the platform va_list record by field names.
    // x86_64 SysV: gp_offset, fp_offset, overflow_arg_area, reg_save_area
    // aarch64 Linux: __stack, __gr_top, __vr_top, __gr_offs, __vr_offs
    if (rec.fields.len == 4) {
        const n0 = rec.fields[0].name.lookup(comp);
        const n1 = rec.fields[1].name.lookup(comp);
        const n2 = rec.fields[2].name.lookup(comp);
        const n3 = rec.fields[3].name.lookup(comp);
        if (std.mem.eql(u8, n0, "gp_offset") and std.mem.eql(u8, n1, "fp_offset") and
            std.mem.eql(u8, n2, "overflow_arg_area") and std.mem.eql(u8, n3, "reg_save_area"))
            return true;
    }
    if (rec.fields.len == 5) {
        const n0 = rec.fields[0].name.lookup(comp);
        const n1 = rec.fields[1].name.lookup(comp);
        const n2 = rec.fields[2].name.lookup(comp);
        const n3 = rec.fields[3].name.lookup(comp);
        const n4 = rec.fields[4].name.lookup(comp);
        if (std.mem.eql(u8, n0, "__stack") and std.mem.eql(u8, n1, "__gr_top") and
            std.mem.eql(u8, n2, "__vr_top") and std.mem.eql(u8, n3, "__gr_offs") and
            std.mem.eql(u8, n4, "__vr_offs"))
            return true;
    }
    return false;
}

var singleton: Ffi = undefined;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
    singleton.init(gpa, io, environ);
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

// Push the `mana.ffi` table onto the stack (or fatal if missing).
fn pushFfiTable(vm: *zlua.Lua) void {
    _ = vm.getGlobal("mana");
    if (vm.typeOf(-1) != .table) {
        vm.pop(1);
        report.fatal(error.FfiMissingManaTable, "mana global table is missing; FFI is not initialised", .{});
    }
    _ = vm.getField(-1, "ffi");
    if (vm.typeOf(-1) != .table) {
        vm.pop(2);
        report.fatal(error.FfiMissingManaFfiTable, "mana.ffi table is missing; FFI is not initialised", .{});
    }
    vm.remove(-2);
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

// Convert scalar cdata (int/float/bool/enum) into dst_mem.
// Used only by the named conversion helpers (int_cast / float_cast / ...).
// Returns false for aggregates or unsupported pairs; callers must not fall
// back to a silent same-size byte copy.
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

const Callback = struct {
    cif: c.ffi_cif,
    arg_ffi_types: []?*c.ffi_type,
    closure: *c.ffi_closure,
    code: *anyopaque,
    func_ct: *CType,
    lua_ref: c_int,
    vm: *zlua.Lua,
    ffi: *Ffi,
};

fn cFromLua(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *const CType) (std.mem.Allocator.Error || error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedUserdata })!?*anyopaque {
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

fn luaFromC(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, storage: *const Storage) void {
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
fn inferVarargTypeAndValue(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32) (std.mem.Allocator.Error || error{CFromLuaUnsupportedFfiType})!struct { *c.ffi_type, ?*anyopaque } {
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
fn callLuaCallback(cif: [*c]c.ffi_cif, ret: ?*anyopaque, args: [*c]?*anyopaque, user_data: ?*anyopaque) callconv(.c) void {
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

fn writeReturnToC(arena_allocator: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *CType, ret: *anyopaque) error{ CFromLuaUnsupportedFfiType, ExpectedInteger, ExpectedNumber, ExpectedString, ExpectedUserdata }!void {
    const p = cFromLua(arena_allocator, vm, index, ct) catch |err| switch (err) {
        error.CFromLuaUnsupportedFfiType, error.ExpectedInteger, error.ExpectedNumber, error.ExpectedUserdata => |e| return e,
        error.OutOfMemory => report.fatal(err, "callback return conversion failed", .{}),
    };
    if (p) |src| {
        const size = ct.sizeOf();
        if (size > 0) @memcpy(@as([*]u8, @ptrCast(ret))[0..size], @as([*]const u8, @ptrCast(src))[0..size]);
    }
}

fn userdataMetatableIs(vm: *zlua.Lua, index: i32, metatable_name: [:0]const u8) bool {
    vm.getMetatable(index) catch return false;
    pushFfiTable(vm);
    _ = vm.getField(-1, metatable_name);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -3);
    vm.pop(3);
    return ok;
}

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
        // Explicit pointer width in bits when modelled (MSVC __ptr32 / __ptr64
        // and similar). null means "host native pointer size". Layout of
        // aggregates still prefers Aro's computed sizes; this field is used
        // for sizeof/align_of of the pointer type itself and for typeinfo.
        bit_width: ?u8 = null,

        fn byteSize(self: @This()) usize {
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

    fn getFfiType(self: *@This()) !*c.ffi_type {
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
    fn push(self: *const @This(), vm: *zlua.Lua) void {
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

    fn alignOf(self: *const @This()) std.mem.Alignment {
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
            .pointer => |p| p.byteSize(),
            .func => @sizeOf(*anyopaque),
            .array => |a| a.item.sizeOf() * @as(usize, @intCast(a.len)),
            .vector => |v| v.item.sizeOf() * @as(usize, @intCast(v.len)),
            .@"struct", .@"union" => |r| r.size,
            .@"enum" => |e| e.tag.sizeOf(),
            .va_list => @sizeOf(VaListStorage),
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

    fn init(self: *@This(), ct: *CType, ptr: *const anyopaque) void {
        self.ctype = ct;
        self.value = ptr;
        // Leave name deterministic: callers often leave CData undefined before init.
        self.name = null;
        self.gc_ref = 0;
        self.vla_len = null;
        self.active_union_field = null;
    }

    // Element count for array/vector cdata: static length, or runtime VLA length.
    fn elementCount(self: *const @This()) ?u64 {
        return switch (self.ctype.inner) {
            .array => |a| if (a.len != 0) a.len else self.vla_len,
            .vector => |v| v.len,
            else => null,
        };
    }

    // True when ctype is a struct with a trailing flexible array member.
    fn ctypeIsVls(ct: *const CType) bool {
        return switch (ct.inner) {
            .@"struct" => |r| r.has_flexible_array,
            else => false,
        };
    }

    // Trailing flexible array field of a VLS struct, if any.
    fn flexibleField(ct: *const CType) ?CType.Record.Field {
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
    fn byteSize(self: *const @This()) usize {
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

    fn push(self: @This(), vm: *zlua.Lua) void {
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
            else => report.lua.err(vm, error.LuaFromCDataUnsupportedFfiType, "Unsupported integer element type", .{}),
        }
    }

    fn unwrap(self: @This(), arena_allocator: std.mem.Allocator, vm: *zlua.Lua) void {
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

    fn set(self: @This(), vm: *zlua.Lua, value_index: i32) void {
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

// Split an incomplete array declarator into element base + dimension suffix.
//
// Recognises outer-incomplete forms used for VLAs (and multi-dim VLAs):
//   "int[]"          -> base="int",        dims="[]"
//   "int[][10]"      -> base="int",        dims="[][10]"
//   "int [] [ 10 ]"  -> base="int",        dims="[][ 10 ]" (trimmed dims start)
//   "struct foo[][4]"-> base="struct foo", dims="[][4]"
//
// Returns null for fixed arrays ("int[10]", "int[10][20]") so those keep the
// compound-literal ctype path.  Used to emit `typedef BASE name DIMS;` instead
// of `__typeof__((T[]){0})`, which would complete the outer rank to 1.
const IncompleteArrayParts = struct {
    base: []const u8,
    dims: []const u8,
};

fn incompleteArrayDeclarator(type_str: []const u8) ?IncompleteArrayParts {
    const s = std.mem.trim(u8, type_str, " \t\n\r");
    if (s.len < 3) return null;

    // Consume trailing array dimensions from the end: [N], [], [ N ], ...
    var i: usize = s.len;
    var dim_start: usize = s.len;
    var saw_dim = false;
    while (i > 0) {
        // trailing whitespace
        while (i > 0 and (s[i - 1] == ' ' or s[i - 1] == '\t')) : (i -= 1) {}
        if (i == 0 or s[i - 1] != ']') break;
        // find matching '['
        var j: usize = i - 1; // points at ']'
        var depth: i32 = 1;
        if (j == 0) break;
        j -= 1;
        while (true) {
            if (s[j] == ']') depth += 1;
            if (s[j] == '[') {
                depth -= 1;
                if (depth == 0) break;
            }
            if (j == 0) break;
            j -= 1;
        }
        if (depth != 0) break;
        dim_start = j;
        saw_dim = true;
        i = j;
    }
    if (!saw_dim or dim_start >= s.len) return null;

    const dims = std.mem.trim(u8, s[dim_start..], " \t\n\r");
    const base = std.mem.trim(u8, s[0..dim_start], " \t\n\r");
    if (base.len == 0 or dims.len == 0) return null;

    // Outer dimension must be incomplete: dims start with `[]` (optional space inside).
    // Fixed outer rank (`[10]...`) is not a VLA declarator for this path.
    if (dims[0] != '[') return null;
    var k: usize = 1;
    while (k < dims.len and (dims[k] == ' ' or dims[k] == '\t')) : (k += 1) {}
    if (k >= dims.len or dims[k] != ']') return null;

    return .{ .base = base, .dims = dims };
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
// not reachable from any namespace (e.g. pointer types created by address_of).
const Ffi = struct {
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

    pub fn ctype(self: *@This(), vm: *zlua.Lua) i32 {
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
    fn initCDataFromArgs(self: @This(), vm: *zlua.Lua, cd: *const CData, first_arg: i32, last_arg: i32) void {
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

    pub fn cdata(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn stringFromArr(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn stringFromPtr(self: @This(), vm: *zlua.Lua) i32 {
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

    pub fn cdef(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn load(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn bind(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiBindNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

        if (!self.index.contains(ns)) report.lua.err(vm, error.FfiBindUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        self.index.getPtr(ns).?.dynlib = .{
            .default = std.c.dlopen(null, .{ .LAZY = true }) orelse report.fatal(error.FfiBindDlOpenNullFailed, "dlopen(null) failed", .{}),
        };

        return 0;
    }

    pub fn namespace(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        if (vm.typeOf(NAMESPACE) != .string) report.lua.err(vm, error.FfiNamespaceNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| report.fatal(err, "Occured when reading namespace argument from main Lua VM stack", .{});

        if (self.index.contains(ns)) report.lua.err(vm, error.FfiNamespaceNamespaceAlreadyExist, "This namespace is already used", .{ .key = ns });

        const duped = self.gpa.dupe(u8, ns) catch |err| report.fatal(err, "Occured when duping namespace key", .{});

        self.index.put(duped, undefined) catch |err| report.fatal(err, "Occured when adding namespace", .{});
        self.index.getPtr(ns).?.init(self.gpa);

        return 0;
    }

    pub fn cnamespaceIndex(self: *@This(), vm: *zlua.Lua) i32 {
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

    pub fn indexIndex(self: @This(), vm: *zlua.Lua) i32 {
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

    // LuaJIT-style errno accessor.
    //
    //   mana.ffi.errno()      -> last snapshot (also refreshes from libc so a
    //                           direct write via __errno_location is visible)
    //   mana.ffi.errno(n)     -> sets snapshot + libc, returns previous value
    //
    // The snapshot is updated after every managed foreign call; host ops
    // re-publish it so observers of *__errno_location() agree.
    pub fn errno(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        const p = errnoPtr();
        // Get: refresh the snapshot from libc so an explicit store through
        // __errno_location() (or a restore that only wrote the libc cell) is
        // observed without requiring a foreign call that sets errno.
        if (vm.getTop() < 1 or vm.typeOf(1) == .nil) {
            last_errno = p.*;
            vm.pushInteger(last_errno);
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
        last_errno = new_val;
        p.* = new_val;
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

    fn cdataItem(self: @This(), vm: *zlua.Lua, cd: *const CData, index: i64) CData {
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

    const FieldAccessKind = enum { record, not_record };

    fn fieldAccessKind(cd: *const CData) FieldAccessKind {
        // Field access only on struct/union values; do not auto-deref pointers.
        return switch (cd.ctype.inner) {
            .@"struct", .@"union" => .record,
            else => .not_record,
        };
    }

    fn formatCTypeName(ct: *const CType, writer: *std.Io.Writer) std.Io.Writer.Error!void {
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
    fn formatCTypeNameCanonical(ct: *const CType, writer: *std.Io.Writer) std.Io.Writer.Error!void {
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
    fn formatCDataValue(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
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
    fn formatCDataNested(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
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
    fn formatCDataSequence(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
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
    fn formatCDataRecord(cd: *const CData, writer: *std.Io.Writer, depth: u32) std.Io.Writer.Error!void {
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
    fn formatCDataString(cd: *const CData, out_buf: *[1024]u8) []const u8 {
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
    fn getMetatypeField(self: @This(), vm: *zlua.Lua, cd: *const CData, name: [:0]const u8) bool {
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

    fn cdataToString(self: @This(), vm: *zlua.Lua) i32 {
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
    fn cdataIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    fn cdataNewIndex(self: @This(), vm: *zlua.Lua) i32 {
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

    const BinaryOp = enum { __add, __sub, __mul, __div, __mod, __pow, __concat, __eq, __lt, __le, __band, __bor, __bxor, __shl, __shr };

    // Call metatype binary op (__add, __eq, ...). Missing __eq falls back to identity;
    // other missing operators raise.
    fn cdataBinaryOp(self: @This(), vm: *zlua.Lua, op: BinaryOp) i32 {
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
    const UnaryOp = enum { __len, __unm, __bnot };

    fn cdataUnaryOp(self: @This(), vm: *zlua.Lua, op: UnaryOp) i32 {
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
    fn cdataCall(self: @This(), vm: *zlua.Lua) i32 {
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
    fn pushScalarConverted(self: *@This(), vm: *zlua.Lua, ct: *CType) i32 {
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

    // Native full-range 64-bit integer helpers (mana.int64* / mana.uint64*)
    //
    // Each family is fixed-signedness: int64* always uses signed two's-
    // complement int64_t arithmetic; uint64* always uses unsigned wrap-
    // modulo-2^64 arithmetic.  There is no LuaJIT-style mixed promotion.
    //
    // Operands may be:
    //   * the matching cdata (int64_t / long long, or uint64_t / unsigned
    //     long long respectively), or
    //   * a Lua number that is an exact integer inside the precise integer
    //     range of IEEE-754 double (|n| <= 2^53).
    // Results of arithmetic operators are fresh cdata of the corresponding
    // type; comparison operators return a Lua boolean.

    fn ensureInt64CType(self: *@This()) *CType {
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

    fn ensureUint64CType(self: *@This()) *CType {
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
    fn ensureVoidCType(self: *@This()) *CType {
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
    fn ensureVoidPtrCType(self: *@This()) *CType {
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
    fn pushNullVoidPtr(self: *@This(), vm: *zlua.Lua) void {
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
    fn isSigned64Kind(i: aro.TypeStore.Type.Int) bool {
        return switch (i) {
            .long_long => true,
            .long => @sizeOf(c_long) == 8,
            else => false,
        };
    }

    // True when the integer kind is a 64-bit unsigned type.
    fn isUnsigned64Kind(i: aro.TypeStore.Type.Int) bool {
        return switch (i) {
            .ulong_long => true,
            .ulong => @sizeOf(c_ulong) == 8,
            else => false,
        };
    }

    // Read operand as i64: only matching int64_t / long long cdata (no Lua numbers).
    fn readI64Operand(vm: *zlua.Lua, index: i32) i64 {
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
    fn readU64Operand(vm: *zlua.Lua, index: i32) u64 {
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

    fn pushI64Result(self: *@This(), vm: *zlua.Lua, value: i64) i32 {
        const ct = self.ensureInt64CType();
        const arena_allocator = self.arena.allocator();
        const mem = allocAligned(arena_allocator, .@"8", 8) catch |err| report.fatal(err, "alloc int64 result", .{});
        std.mem.writeInt(i64, mem[0..8], value, .native);
        var cd: CData = undefined;
        cd.init(ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    fn pushU64Result(self: *@This(), vm: *zlua.Lua, value: u64) i32 {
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

    pub fn int64Add(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_add expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a +% b);
    }

    pub fn int64Sub(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_sub expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a -% b);
    }

    pub fn int64Mul(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_mul expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a *% b);
    }

    pub fn int64Div(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_div expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        if (b == 0) report.lua.err(vm, error.FfiInt64DivByZero, "int64_div: division by zero", .{});
        // Match C99 / LuaJIT: toward-zero division.  INT64_MIN / -1 is
        // undefined in C; we wrap to INT64_MIN (two's-complement overflow).
        if (a == std.math.minInt(i64) and b == -1) return self.pushI64Result(vm, std.math.minInt(i64));
        return self.pushI64Result(vm, @divTrunc(a, b));
    }

    pub fn int64Mod(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_mod expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        if (b == 0) report.lua.err(vm, error.FfiInt64DivByZero, "int64_mod: division by zero", .{});
        if (a == std.math.minInt(i64) and b == -1) return self.pushI64Result(vm, 0);
        return self.pushI64Result(vm, @rem(a, b));
    }

    pub fn int64Unm(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_unm expects one operand", .{});
        const a = readI64Operand(vm, 1);
        // -INT64_MIN wraps to itself under two's-complement.
        return self.pushI64Result(vm, -%a);
    }

    pub fn int64Pow(self: *@This(), vm: *zlua.Lua) i32 {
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

    pub fn int64Eq(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_eq expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        vm.pushBoolean(a == b);
        return 1;
    }

    pub fn int64Lt(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_lt expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        vm.pushBoolean(a < b);
        return 1;
    }

    pub fn int64Le(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_le expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        vm.pushBoolean(a <= b);
        return 1;
    }

    // ---- unsigned family ----

    pub fn uint64Add(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_add expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a +% b);
    }

    pub fn uint64Sub(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_sub expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a -% b);
    }

    pub fn uint64Mul(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_mul expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a *% b);
    }

    pub fn uint64Div(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_div expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        if (b == 0) report.lua.err(vm, error.FfiUint64DivByZero, "uint64_div: division by zero", .{});
        return self.pushU64Result(vm, a / b);
    }

    pub fn uint64Mod(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_mod expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        if (b == 0) report.lua.err(vm, error.FfiUint64DivByZero, "uint64_mod: division by zero", .{});
        return self.pushU64Result(vm, a % b);
    }

    pub fn uint64Unm(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_unm expects one operand", .{});
        const a = readU64Operand(vm, 1);
        // Two's-complement negation on the bit pattern (wrap modulo 2^64).
        return self.pushU64Result(vm, -%a);
    }

    pub fn uint64Pow(self: *@This(), vm: *zlua.Lua) i32 {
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

    pub fn uint64Eq(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_eq expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        vm.pushBoolean(a == b);
        return 1;
    }

    pub fn uint64Lt(self: *@This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_lt expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        vm.pushBoolean(a < b);
        return 1;
    }

    pub fn uint64Le(self: *@This(), vm: *zlua.Lua) i32 {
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

    fn shiftCountFromI64(b: i64) u6 {
        return @truncate(@as(u64, @bitCast(b)) % 64);
    }

    fn shiftCountFromU64(b: u64) u6 {
        return @truncate(b % 64);
    }

    pub fn int64Band(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_band expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a & b);
    }

    pub fn int64Bor(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bor expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a | b);
    }

    pub fn int64Bxor(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bxor expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        return self.pushI64Result(vm, a ^ b);
    }

    pub fn int64Bnot(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_bnot expects one operand", .{});
        const a = readI64Operand(vm, 1);
        return self.pushI64Result(vm, ~a);
    }

    pub fn int64Shl(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_shl expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        const k = shiftCountFromI64(b);
        // Logical left on the bit pattern (equivalent to wrapping shift).
        const bits: u64 = @bitCast(a);
        return self.pushI64Result(vm, @bitCast(bits << k));
    }

    pub fn int64Shr(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiInt64MissingArgs, "int64_shr expects two operands", .{});
        const a = readI64Operand(vm, 1);
        const b = readI64Operand(vm, 2);
        const k = shiftCountFromI64(b);
        // Arithmetic right shift (sign-extending).
        return self.pushI64Result(vm, a >> k);
    }

    // ---- unsigned bitwise / shifts ----
    // All ops are pure bit-pattern.  shr is logical (zero-filling) right.

    pub fn uint64Band(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_band expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a & b);
    }

    pub fn uint64Bor(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bor expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a | b);
    }

    pub fn uint64Bxor(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bxor expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        return self.pushU64Result(vm, a ^ b);
    }

    pub fn uint64Bnot(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_bnot expects one operand", .{});
        const a = readU64Operand(vm, 1);
        return self.pushU64Result(vm, ~a);
    }

    pub fn uint64Shl(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_shl expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        const k = shiftCountFromU64(b);
        return self.pushU64Result(vm, a << k);
    }

    pub fn uint64Shr(self: *@This(), vm: *zlua.Lua) i32 {
        if (vm.getTop() < 2) report.lua.err(vm, error.FfiUint64MissingArgs, "uint64_shr expects two operands", .{});
        const a = readU64Operand(vm, 1);
        const b = readU64Operand(vm, 2);
        const k = shiftCountFromU64(b);
        // Logical right shift (zero-fill).
        return self.pushU64Result(vm, a >> k);
    }

    // Integer/bool value conversion (no enum; use enum_from_int/int_from_enum).
    // ffi.int_cast(dst_ctype, value) - Lua number, bool, or scalar int/bool CData (not enum).
    pub fn intCast(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn enumFromInt(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn intFromEnum(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn floatCast(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn intFromFloat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn floatFromInt(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrFromInt(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn intFromPtr(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn bitCast(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrCast(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn staticSizeOf(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiStaticSizeofMissingArg, "static_size_of expects a CType argument", .{});
        if (!CType.is(vm, ARG)) report.lua.err(vm, error.FfiStaticSizeofBadArg, "static_size_of expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

        const ct = (vm.toUserdata(*CType, ARG) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.static_size_of", .{})).*;
        vm.pushInteger(@intCast(ct.sizeOf()));
        return 1;
    }

    // Runtime size of a concrete CData object (VLA/VLS length is taken into account).
    pub fn runtimeSizeOf(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiRuntimeSizeofMissingArg, "runtime_size_of expects a CData argument", .{});
        if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiRuntimeSizeofBadArg, "runtime_size_of expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData userdata for ffi.runtime_size_of", .{});
        vm.pushInteger(@intCast(cd.byteSize()));
        return 1;
    }

    pub fn alignOf(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiAlignofMissingArg, "align_of expects a CType argument", .{});
        if (!CType.is(vm, ARG)) report.lua.err(vm, error.FfiAlignofBadArg, "align_of expects a CType userdata", .{ .lua_type = vm.typeOf(ARG) });

        const ct = (vm.toUserdata(*CType, ARG) catch |err| report.fatal(err, "Occured when getting CType userdata for ffi.align_of", .{})).*;

        const alignment = ct.alignOf().toByteUnits();

        vm.pushInteger(@intCast(alignment));
        return 1;
    }

    pub fn offsetOf(self: @This(), vm: *zlua.Lua) i32 {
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

    pub fn typeOf(self: @This(), vm: *zlua.Lua) i32 {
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
    fn pushTypeinfoTable(vm: *zlua.Lua, ct: *CType, vla_len: ?u64) void {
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
    pub fn staticTypeInfo(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn runtimeTypeInfo(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn metatype(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn metakind(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn clearMetatype(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn gc(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn clearGc(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn cdataGc(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn arrIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn structIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn unionIndex(self: @This(), vm: *zlua.Lua) i32 {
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

    pub fn vecIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    fn writeChildValue(self: @This(), vm: *zlua.Lua, child: *const CData, value_index: i32) void {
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
    pub fn arrNewIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrNewDeref(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn structNewIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn unionNewIndex(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn vecNewIndex(self: @This(), vm: *zlua.Lua) i32 {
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

    const VecOp = enum { add, sub, mul, div, mod, unm, pow, band, bor, bxor, bnot, shl, shr };

    fn vecRequireVector(vm: *zlua.Lua, index: i32, what: []const u8) *CData {
        if (!CData.is(vm, index)) report.lua.err(vm, error.FfiVecExpectedVector, "vector arithmetic expects vector cdata", .{ .op = what, .lua_type = vm.typeOf(index) });
        const cd = vm.toUserdata(CData, index) catch |err| report.fatal(err, "vector arithmetic CData", .{});
        if (cd.ctype.inner != .vector) report.lua.err(vm, error.FfiVecExpectedVector, "vector arithmetic expects vector cdata", .{ .op = what, .type = @tagName(cd.ctype.inner) });
        return cd;
    }

    fn vecAllocResult(self: *@This(), vm: *zlua.Lua, ct: *CType) CData {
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
    fn vecLoad(comptime N: usize, comptime T: type, src: [*]const u8) @Vector(N, T) {
        var tmp: @Vector(N, T) = undefined;
        const nbytes = comptime N * @sizeOf(T);
        @memcpy(std.mem.asBytes(&tmp)[0..nbytes], src[0..nbytes]);
        return tmp;
    }

    // Store a Zig vector into possibly-unaligned storage (active bytes only).
    fn vecStore(comptime N: usize, comptime T: type, dst: [*]u8, v: @Vector(N, T)) void {
        const nbytes = comptime N * @sizeOf(T);
        @memcpy(dst[0..nbytes], std.mem.asBytes(&v)[0..nbytes]);
    }

    // SIMD binary op for a fixed length/element type.  Returns true when the
    // operation was handled (caller must still push the result).
    fn vecBinarySimd(comptime N: usize, comptime T: type, op: VecOp, a_base: [*]const u8, b_base: ?[*]const u8, scalar_bits: i64, scalar_f64: f64, out: [*]u8) bool {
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
    fn vecUnarySimd(comptime N: usize, comptime T: type, op: VecOp, a_base: [*]const u8, out: [*]u8) bool {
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
    fn tryVecBinarySimd(len: u64, elem: *const CType, op: VecOp, a_base: [*]const u8, b_base: ?[*]const u8, scalar_bits: i64, scalar_f64: f64, out: [*]u8) bool {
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

    fn tryVecUnarySimd(len: u64, elem: *const CType, op: VecOp, a_base: [*]const u8, out: [*]u8) bool {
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
    fn vecReadScalarBits(vm: *zlua.Lua, index: i32, elem: *const CType) struct { i64_bits: i64, f64_val: f64, is_float: bool } {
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

    fn vecBinary(self: *@This(), vm: *zlua.Lua, op: VecOp) i32 {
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

    fn vecUnary(self: *@This(), vm: *zlua.Lua, op: VecOp) i32 {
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

    pub fn vecAdd(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .add);
    }

    pub fn vecSub(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .sub);
    }

    pub fn vecMul(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .mul);
    }

    pub fn vecDiv(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .div);
    }

    pub fn vecMod(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .mod);
    }

    pub fn vecUnm(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecUnary(vm, .unm);
    }

    pub fn vecPow(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .pow);
    }

    pub fn vecBand(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .band);
    }

    pub fn vecBor(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .bor);
    }

    pub fn vecBxor(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .bxor);
    }

    pub fn vecBnot(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecUnary(vm, .bnot);
    }

    pub fn vecShl(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .shl);
    }

    pub fn vecShr(self: *@This(), vm: *zlua.Lua) i32 {
        return self.vecBinary(vm, .shr);
    }

    // Extract the address stored in a pointer/null/func cdata (0 for NULL).
    fn pointerAddressFromCData(self: @This(), vm: *zlua.Lua, cd: *const CData) usize {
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
    fn pointerElementSize(self: @This(), vm: *zlua.Lua, ct: *const CType) usize {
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
    fn readPointerOffset(self: @This(), vm: *zlua.Lua, index: i32) i64 {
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
    fn pointerTypesCompatible(self: @This(), a: *const CType, b: *const CType) bool {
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
    fn pushPointerFromAddress(self: *@This(), vm: *zlua.Lua, src_ct: *CType, addr: usize) void {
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
    pub fn ptrAdd(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrSub(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrDiff(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrEq(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrLt(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn ptrLe(self: *@This(), vm: *zlua.Lua) i32 {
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

    pub fn ptrDeref(self: @This(), vm: *zlua.Lua) i32 {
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

    // ffi.number_from_int(cd) -> Lua number/integer from scalar int/bool CData
    pub fn numberFromInt(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn numberFromFloat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn boolFromInt(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn boolFromFloat(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn nilFromNullptr(self: *@This(), vm: *zlua.Lua) i32 {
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
    fn pushLuaFromCData(self: *@This(), vm: *zlua.Lua, cd: *const CData) void {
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
    pub fn structFromTable(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn unionFromTable(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn arrFromTable(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn vecFromTable(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn tableFromStruct(self: *@This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromStructMissingArg, "table_from_struct expects a CData argument", .{});
        if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromStructBadArg, "table_from_struct expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_struct", .{});
        if (cd.ctype.inner != .@"struct") report.lua.err(vm, error.FfiTableFromStructNotStruct, "table_from_struct requires a struct CData", .{ .type = @tagName(cd.ctype.inner) });

        self.pushLuaFromCData(vm, cd);
        return 1;
    }

    // Convert a union CData into a Lua table (only the first / active member is exported).
    pub fn tableFromUnion(self: *@This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromUnionMissingArg, "table_from_union expects a CData argument", .{});
        if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromUnionBadArg, "table_from_union expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_union", .{});
        if (cd.ctype.inner != .@"union") report.lua.err(vm, error.FfiTableFromUnionNotUnion, "table_from_union requires a union CData", .{ .type = @tagName(cd.ctype.inner) });

        self.pushLuaFromCData(vm, cd);
        return 1;
    }

    // Convert an array CData into a Lua table (0-based integer keys).
    pub fn tableFromArr(self: *@This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) report.lua.err(vm, error.FfiTableFromArrayMissingArg, "table_from_arr expects a CData argument", .{});
        if (!CData.is(vm, ARG)) report.lua.err(vm, error.FfiTableFromArrayBadArg, "table_from_arr expects a CData userdata", .{ .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| report.fatal(err, "Occured when getting CData for table_from_arr", .{});
        if (cd.ctype.inner != .array) report.lua.err(vm, error.FfiTableFromArrayNotArray, "table_from_arr requires an array CData", .{ .type = @tagName(cd.ctype.inner) });

        self.pushLuaFromCData(vm, cd);
        return 1;
    }

    // Convert a vector CData into a Lua table (0-based integer keys).
    pub fn tableFromVec(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn arrSplat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn vecSplat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn structSplat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn unionSplat(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn abi(self: @This(), vm: *zlua.Lua) i32 {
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
    pub fn addressOf(self: *@This(), vm: *zlua.Lua) i32 {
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
    pub fn isCtype(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        if (vm.getTop() < 1) {
            vm.pushBoolean(false);
            return 1;
        }
        vm.pushBoolean(CType.is(vm, 1));
        return 1;
    }

    // Returns true if obj is a CData userdata.
    pub fn isCdata(self: @This(), vm: *zlua.Lua) i32 {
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
    fn ctypeEq(self: @This(), vm: *zlua.Lua) i32 {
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
};
