//! CNamespace: loaded shared libraries and cdef/ctype definition maps.

const std = @import("std");
const zlua = @import("zlua");
const aro = @import("aro");
const report = @import("report");

const types = @import("types.zig");
const CType = types.CType;

pub fn editDistance(a: []const u8, b: []const u8, max_dist: usize) usize {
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
pub fn suggestSimilarNames(gpa: std.mem.Allocator, defs: *const std.StringHashMap(*CType), needle: []const u8, max_suggestions: usize) []const []const u8 {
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
pub fn extractTypeNeedle(type_str: []const u8) []const u8 {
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
pub const IncompleteArrayParts = struct {
    base: []const u8,
    dims: []const u8,
};

pub fn incompleteArrayDeclarator(type_str: []const u8) ?IncompleteArrayParts {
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
pub const CNamespace = struct {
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
