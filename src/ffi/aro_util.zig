//! Aro C frontend helpers shared by cdef/ctype paths in the mana FFI.

const std = @import("std");
const aro = @import("aro");

// Fully opaque handle for C `va_list` / `__builtin_va_list`.
// Layout is intentionally not modeled per OS/arch: the object is always a
// pointer-sized handle.  libffi always receives it by reference
// (`ffi_type_pointer`); callbacks and ordinary calls pass the handle through
// without interpreting platform-specific fields.
pub const VaListStorage = *opaque {};

pub fn isVaListTypeName(name: []const u8) bool {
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
pub fn normalizeCTypeString(raw: []const u8, buf: []u8) []const u8 {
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
pub fn isSimpleTypeIdentifier(s: []const u8) bool {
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
pub fn aroRecordTagName(rec: anytype, comp: *const aro.Compilation) ?[]const u8 {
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
pub const va_list_c_preamble =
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
pub fn configureAroCompilation(comp: *aro.Compilation) void {
    // Aro's Compilation.init already registers the default pragma handlers
    // (GCC, clang, pack, ...).  Calling addDefaultPragmaHandlers a second
    // time hits putNoClobber -> assert(!found_existing) and panics.  Only
    // install them when the map is still empty (older Aro / custom init).
    if (@hasDecl(aro.Compilation, "addDefaultPragmaHandlers") and @hasField(aro.Compilation, "pragma_handlers")) {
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
pub fn mapAroBitInt(bi: anytype) error{CTypeInitTypeUnsupportedAroType}!aro.TypeStore.Type.Int {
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

pub fn aroPointerBitWidth(ptr_ty: anytype) ?u8 {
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

pub fn isSystemVaListTagRecord(rec: anytype, comp: *const aro.Compilation) bool {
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
