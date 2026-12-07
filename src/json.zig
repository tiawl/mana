//! Bidirectional conversion between Zig `std.json.Value` and Lua values.
//!
//! Distinguishes JSON null from Lua nil via a light-userdata sentinel and
//! empty objects from empty arrays via a dedicated metatable marker.  Used
//! by the scheduler to pass task outputs between the Docker client, custom
//! Lua tasks, and the rest of the runtime.
//!
//! Performance notes:
//! - `fromLua` classifies tables in a single pass and pre-sizes containers
//!   from the observed key count, avoiding a second full iteration and many
//!   small reallocations.
//! - `free` walks the tree iteratively (explicit stack) so deep documents
//!   do not blow the call stack; recursive fallback only on work-stack OOM.
//! - `clone` / `push` pre-size arrays and objects up-front.
//! - Empty tables and pure scalar paths avoid unnecessary work.
//! - Prefer `Ref` + retain/release over `clone` when the goal is sharing.
//! - `fromLuaToRef` retains the underlying document when the Lua value is a
//!   root `View` (no deep copy); nested Views still clone the sub-tree.
//! - `pushRef` / `View` expose a refcounted document to Lua as userdata with
//!   lazy `__index` navigation so dependency outputs are not deep-copied into
//!   Lua tables unless a script materialises them (or `fromLua` clones on return).

const std = @import("std");
const zlua = @import("zlua");

// Unique light-userdata address used to represent JSON null in Lua.
// Plain Lua nil would collapse with "missing key" / empty slots, so a
// dedicated sentinel lets scripts and fromLua distinguish the two.
const null_sentinel: *const anyopaque = &struct {
    var x: u8 = 0;
}.x;

// Key stored in the empty-object metatable.  An empty Lua table is otherwise
// indistinguishable from an empty JSON array; tagging it with this metatable
// forces fromLua to treat it as an object.
const object_metatable_marker: *const anyopaque = &struct {
    var x: u8 = 0;
}.x;

fn isNullSentinel(vm: *zlua.Lua, index: i32) bool {
    if (vm.typeOf(index) != .light_userdata) return false;
    return (vm.toUserdata(anyopaque, index) catch return false) == null_sentinel;
}

fn isObjectMetatable(vm: *zlua.Lua, index: i32) bool {
    const METATABLE = -1;
    const MARKER = -1;
    const METATABLE_MARKER_LEN = 2;
    vm.getMetatable(index) catch return false;
    _ = vm.getPtrRaw(METATABLE, @constCast(object_metatable_marker));
    const has_metatable = (vm.typeOf(MARKER) == .boolean and vm.toBoolean(MARKER));
    vm.pop(METATABLE_MARKER_LEN);
    return has_metatable;
}

// Lazily create (and cache in the registry) the metatable that marks a Lua
// table as an empty JSON object rather than an empty array.
fn getOrCreateObjectMetatable(vm: *zlua.Lua) void {
    const REGISTRY_FIELD = -1;
    const REGISTRY_FIELD_LEN = 1;
    const NEW_TABLE = -2;
    const METATABLE = -1;
    _ = vm.getField(zlua.registry_index, "json.object_metatable");
    if (vm.typeOf(REGISTRY_FIELD) == .table) return;
    vm.pop(REGISTRY_FIELD_LEN);

    vm.createTable(0, 1);
    vm.pushBoolean(true);
    vm.setPtrRaw(NEW_TABLE, @constCast(object_metatable_marker));

    vm.pushValue(METATABLE);
    vm.setField(zlua.registry_index, "json.object_metatable");
}

fn pushJsonEmptyObject(vm: *zlua.Lua) void {
    const EMPTY_OBJECT = -2;
    vm.createTable(0, 0);
    getOrCreateObjectMetatable(vm);
    vm.setMetatable(EMPTY_OBJECT);
}

fn pushNull(vm: *zlua.Lua) void {
    vm.pushLightUserdata(@constCast(null_sentinel));
}

// Install JSON_NULL and JSON_EMPTY_OBJECT globals so user scripts can
// construct the sentinel values explicitly.  Also registers the View
// metatable used by pushRef.
pub fn setGlobals(vm: *zlua.Lua) void {
    pushNull(vm);
    vm.setGlobal("JSON_NULL");
    pushJsonEmptyObject(vm);
    vm.setGlobal("JSON_EMPTY_OBJECT");
    ensureViewMetatable(vm); // stack-neutral; metatable lives in the registry
}

// Free every heap allocation owned by `jv` (strings, keys, nested
// arrays/objects).  Scalar tags need no cleanup.
//
// Walk is iterative (explicit stack) so deeply nested documents cannot
// overflow the call stack.  Falls back to recursive only if the work stack
// cannot be allocated (extreme OOM).
pub fn free(gpa: std.mem.Allocator, jv: *std.json.Value) void {
    const Frame = struct {
        value: *std.json.Value,
        /// When true, children have been pushed; deinit the container and pop.
        finishing: bool,
    };

    var stack: std.ArrayList(Frame) = .empty;
    defer stack.deinit(gpa);

    stack.append(gpa, .{ .value = jv, .finishing = false }) catch {
        freeRecursive(gpa, jv);
        return;
    };

    while (stack.items.len > 0) {
        const top = &stack.items[stack.items.len - 1];

        if (top.finishing) {
            switch (top.value.*) {
                .array => |*a| a.deinit(),
                .object => |*o| o.deinit(gpa),
                else => {},
            }
            top.value.* = .null;
            _ = stack.pop();
            continue;
        }

        switch (top.value.*) {
            .number_string, .string => |s| {
                gpa.free(s);
                top.value.* = .null;
                _ = stack.pop();
            },
            .array => |*a| {
                // Push children first; when we return here finishing is set.
                // Capture index before appends - ArrayList growth would invalidate `top`.
                const frame_i = stack.items.len - 1;
                for (a.items) |*item| stack.append(gpa, .{ .value = item, .finishing = false }) catch freeRecursive(gpa, item);
                stack.items[frame_i].finishing = true;
            },
            .object => |*o| {
                // Free keys now (ObjectMap.deinit does not).  Push values so
                // they are freed before we deinit the map storage.
                const frame_i = stack.items.len - 1;
                var it = o.iterator();
                while (it.next()) |entry| {
                    gpa.free(entry.key_ptr.*);
                    entry.key_ptr.* = "";
                    stack.append(gpa, .{ .value = entry.value_ptr, .finishing = false }) catch {
                        freeRecursive(gpa, entry.value_ptr);
                    };
                }
                stack.items[frame_i].finishing = true;
            },
            else => {
                // null, bool, integer, float
                _ = stack.pop();
            },
        }
    }
}

fn freeRecursive(gpa: std.mem.Allocator, jv: *std.json.Value) void {
    switch (jv.*) {
        .number_string, .string => |s| gpa.free(s),
        .array => |*a| {
            for (a.items) |*item| freeRecursive(gpa, item);
            a.deinit();
        },
        .object => |*o| {
            var it = o.iterator();
            while (it.next()) |*entry| {
                gpa.free(entry.key_ptr.*);
                freeRecursive(gpa, entry.value_ptr);
            }
            o.deinit(gpa);
        },
        else => {},
    }
    jv.* = .null;
}

// Reference-counted JSON document.
//
// The value tree is exclusively owned by this handle; nested nodes are not
// independently refcounted.  Sharing a document across tasks or call sites
// is done with `retain` / `release` instead of deep-copying the tree.
// Counter operations are atomic so concurrent scheduler tasks can safely
// share outputs.
pub const Ref = struct {
    gpa: std.mem.Allocator,
    refs: std.atomic.Value(usize),
    value: std.json.Value,

    // Take ownership of `value`.  Initial refcount is 1.
    pub fn init(gpa: std.mem.Allocator, value: std.json.Value) std.mem.Allocator.Error!*Ref {
        const self = try gpa.create(Ref);
        self.* = .{
            .gpa = gpa,
            .refs = .init(1),
            .value = value,
        };
        return self;
    }

    // Bump the refcount.  Returns `self` for fluent use.
    pub fn retain(self: *Ref) *Ref {
        _ = self.refs.fetchAdd(1, .monotonic);
        return self;
    }

    // Drop a reference.  When the count reaches zero the value tree and the
    // `Ref` allocation itself are freed.
    pub fn release(self: *Ref) void {
        if (self.refs.fetchSub(1, .release) == 1) {
            // Synchronise with the last retain so value accesses happen-before free.
            _ = self.refs.load(.acquire);
            free(self.gpa, &self.value);
            self.gpa.destroy(self);
        }
    }

    pub fn get(self: *const Ref) *const std.json.Value {
        return &self.value;
    }

    pub fn getMut(self: *Ref) *std.json.Value {
        return &self.value;
    }
};

// Shared Ref handles in Lua (View userdata)
//
// Instead of deep-copying a JSON tree into Lua tables (`push`), a `View`
// userdata holds one retain on a `Ref` and a pointer into that document's
// value tree.  Indexing navigates without allocating a Lua table for the
// whole document; only the fields a script actually touches are visited.
// Nested containers become further View userdatas (each with their own
// retain).  Scalars are pushed as ordinary Lua values.
//
// Lifetime: `__gc` releases the retain.  Sub-views outlive the parent Lua
// variable safely because each holds its own retain on the same Ref.
// Concurrent readers are fine - the value tree is immutable after the
// producing task finishes (release-store on `finished`).

const VIEW_METATABLE_NAME = "json.View";

// Lua userdata payload for a shared JSON document (or a sub-tree thereof).
pub const View = struct {
    ref: *Ref,
    // Points into `ref.value` (or equals `&ref.value` for the root).
    value: *const std.json.Value,
};

fn isViewUserdata(vm: *zlua.Lua, index: i32) bool {
    if (vm.typeOf(index) != .userdata) return false;
    vm.getMetatable(index) catch return false;
    _ = vm.getField(zlua.registry_index, VIEW_METATABLE_NAME);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -2);
    vm.pop(2);
    return ok;
}

fn getView(vm: *zlua.Lua, index: i32) ?*View {
    if (!isViewUserdata(vm, index)) return null;
    return vm.toUserdata(View, index) catch null;
}

// Ensure the View metatable exists in the registry.  Stack-neutral: does not
// leave values on the Lua stack (callers that need the metatable should
// `getField` it themselves).
fn ensureViewMetatable(vm: *zlua.Lua) void {
    _ = vm.getField(zlua.registry_index, VIEW_METATABLE_NAME);
    if (vm.typeOf(-1) == .table) {
        vm.pop(1);
        return;
    }
    vm.pop(1);

    vm.newTable(); // metatable
    // __index
    vm.pushFunction(zlua.wrap(viewIndex));
    vm.setField(-2, "__index");
    // __len
    vm.pushFunction(zlua.wrap(viewLen));
    vm.setField(-2, "__len");
    // __tostring
    vm.pushFunction(zlua.wrap(viewToString));
    vm.setField(-2, "__tostring");
    // __gc
    vm.pushFunction(zlua.wrap(viewGc));
    vm.setField(-2, "__gc");
    // Mark as View so isViewUserdata can identify it.
    vm.pushBoolean(true);
    vm.setField(-2, VIEW_METATABLE_NAME);

    vm.pushValue(-1);
    vm.setField(zlua.registry_index, VIEW_METATABLE_NAME);
    vm.pop(1); // keep registry entry only; leave stack clean
}

// Push a View userdata for `value` inside `ref`.  Takes one additional retain.
// Stack effect: pushes exactly one value (the userdata).
fn pushView(vm: *zlua.Lua, ref: *Ref, value: *const std.json.Value) void {
    ensureViewMetatable(vm);
    const ud = vm.newUserdata(View, 0);
    ud.* = .{
        .ref = ref.retain(),
        .value = value,
    };
    _ = vm.getField(zlua.registry_index, VIEW_METATABLE_NAME);
    vm.setMetatable(-2);
}

// Push a shared handle to the whole document.  Preferred over `push` when
// the Lua side only needs to read selected fields (e.g. dependency outputs).
pub fn pushRef(vm: *zlua.Lua, ref: *Ref) void {
    pushView(vm, ref, ref.get());
}

fn viewGc(vm: *zlua.Lua) i32 {
    const view = vm.toUserdata(View, 1) catch return 0;
    view.ref.release();
    view.ref = undefined;
    view.value = undefined;
    return 0;
}

fn viewToString(vm: *zlua.Lua) i32 {
    const view = getView(vm, 1) orelse {
        _ = vm.pushString("json.View");
        return 1;
    };
    const tag = @tagName(view.value.*);
    // Short description; avoid allocating a full JSON dump on every tostring.
    var buf: [64]u8 = undefined;
    const msg = std.fmt.bufPrint(&buf, "json.View({s})", .{tag}) catch "json.View";
    _ = vm.pushString(msg);
    return 1;
}

fn viewLen(vm: *zlua.Lua) i32 {
    const view = getView(vm, 1) orelse {
        vm.pushInteger(0);
        return 1;
    };
    switch (view.value.*) {
        .array => |*a| vm.pushInteger(@intCast(a.items.len)),
        .object => |*o| vm.pushInteger(@intCast(o.count())),
        .string => |s| vm.pushInteger(@intCast(s.len)),
        else => vm.pushInteger(0),
    }
    return 1;
}

// __index: navigate into the JSON tree without materialising siblings.
// Integer keys (1-based, Lua convention) index arrays; string keys index objects.
fn viewIndex(vm: *zlua.Lua) i32 {
    const view = getView(vm, 1) orelse {
        vm.pushNil();
        return 1;
    };
    const key_index: i32 = 2;

    const child: ?*const std.json.Value = switch (view.value.*) {
        .array => |*arr| blk: {
            if (vm.typeOf(key_index) != .number or !vm.isInteger(key_index)) break :blk null;
            const i = vm.toInteger(key_index) catch break :blk null;
            // Lua is 1-based.
            if (i < 1 or i > arr.items.len) break :blk null;
            break :blk &arr.items[@intCast(i - 1)];
        },
        .object => |*obj| blk: {
            // Object keys are strings in JSON; only string Lua keys are looked up.
            // (Numeric keys belong on arrays; scripts use dotted string fields.)
            if (vm.typeOf(key_index) != .string) break :blk null;
            const key = vm.toString(key_index) catch break :blk null;
            break :blk obj.getPtr(key);
        },
        else => null,
    };

    if (child) |c| pushValueOrView(vm, view.ref, c) else vm.pushNil();
    return 1;
}

// Push a scalar as a plain Lua value, or a nested View for containers.
fn pushValueOrView(vm: *zlua.Lua, ref: *Ref, value: *const std.json.Value) void {
    switch (value.*) {
        .null => pushNull(vm),
        .bool => |b| vm.pushBoolean(b),
        .integer => |i| vm.pushInteger(i),
        .float => |f| vm.pushNumber(f),
        .number_string => |s| _ = vm.pushString(s),
        .string => |s| _ = vm.pushString(s),
        .array, .object => pushView(vm, ref, value),
    }
}

// Insert a deep-cloned copy of `value` under a newly owned key.  Both the
// key and the cloned value are owned by `jv` afterwards and will be freed
// by free().  Prefer `putMove` when `value` is already exclusively owned.
pub fn putOwned(gpa: std.mem.Allocator, jv: *std.json.Value, key: []const u8, value: *const std.json.Value) !void {
    std.debug.assert(std.meta.activeTag(jv.*) == .object);
    const owned_key = try gpa.dupe(u8, key);
    errdefer gpa.free(owned_key);
    var owned_val = try clone(gpa, value);
    errdefer free(gpa, &owned_val);
    try jv.object.put(gpa, owned_key, owned_val);
}

// Insert `value` under a newly owned key, *taking ownership* of `value`
// (no deep copy of the value tree).  The key string is still duped.
pub fn putMove(gpa: std.mem.Allocator, jv: *std.json.Value, key: []const u8, value: std.json.Value) !void {
    std.debug.assert(std.meta.activeTag(jv.*) == .object);
    var owned_val = value;
    errdefer free(gpa, &owned_val);
    const owned_key = try gpa.dupe(u8, key);
    errdefer gpa.free(owned_key);
    try jv.object.put(gpa, owned_key, owned_val);
    // put takes ownership of owned_val; disarm errdefer by replacing with null.
    owned_val = .null;
}

// Deep-copy a JSON value, allocating every string/key/container with `gpa`.
// Prefer `Ref` + retain/release (or `fromLuaToRef`) when the goal is sharing
// rather than a true independent snapshot.
//
// Containers are pre-sized from the source so the copy does not reallocate
// while walking the tree.  Scalars and empty containers take a fast path
// with no child walk.
pub fn clone(gpa: std.mem.Allocator, jv: *const std.json.Value) std.mem.Allocator.Error!std.json.Value {
    return switch (jv.*) {
        .null => .null,
        .bool => |b| .{ .bool = b },
        .integer => |i| .{ .integer = i },
        .float => |f| .{ .float = f },
        .number_string => |s| .{ .number_string = try gpa.dupe(u8, s) },
        .string => |s| .{ .string = try gpa.dupe(u8, s) },
        .array => |arr| blk: {
            if (arr.items.len == 0) break :blk .{ .array = std.json.Array.init(gpa) };
            var copy: std.json.Value = .{ .array = std.json.Array.init(gpa) };
            errdefer free(gpa, &copy);
            try copy.array.ensureTotalCapacity(arr.items.len);
            // append assumes capacity; avoid per-element growth checks.
            for (arr.items) |item| copy.array.appendAssumeCapacity(try clone(gpa, &item));
            break :blk copy;
        },
        .object => |obj| blk: {
            const n = obj.count();
            if (n == 0) break :blk .{ .object = .empty };
            var copy: std.json.Value = .{ .object = .empty };
            errdefer free(gpa, &copy);
            // Pre-size so put() does not rehash repeatedly.
            try copy.object.ensureTotalCapacity(gpa, n);
            var it = obj.iterator();
            while (it.next()) |entry| {
                // Clone value then move it in (single key dupe, no second full clone via putOwned).
                const owned_key = try gpa.dupe(u8, entry.key_ptr.*);
                errdefer gpa.free(owned_key);
                var owned_val = try clone(gpa, entry.value_ptr);
                errdefer free(gpa, &owned_val);
                try copy.object.put(gpa, owned_key, owned_val);
                // put took ownership; disarm errdefer.
                owned_val = .null;
            }
            break :blk copy;
        },
    };
}

// Push a JSON value onto the Lua stack.  JSON null becomes the light-userdata
// sentinel; empty objects receive the object metatable so the round-trip
// through fromLua preserves the distinction from empty arrays.
//
// Tables are created with the exact array/hash size so Lua does not rehash
// while we fill them.  Stack checks are batched per level rather than per
// leaf to reduce call overhead on large trees.
pub fn push(vm: *zlua.Lua, json: *const std.json.Value) !void {
    try vm.checkStack(4);
    switch (json.*) {
        .null => vm.pushLightUserdata(@constCast(null_sentinel)),
        .bool => |b| vm.pushBoolean(b),
        .integer => |i| vm.pushInteger(i),
        .float => |f| vm.pushNumber(f),
        .number_string => |s| _ = vm.pushString(s),
        .string => |s| _ = vm.pushString(s),
        .array => |arr| {
            const ARRAY_TABLE = -2;
            // Exact array part size -> no rehash while filling.
            vm.createTable(@intCast(arr.items.len), 0);
            for (arr.items, 0..) |item, i| {
                // Nested containers may need more stack; ensure room before recurse.
                try vm.checkStack(4);
                try push(vm, &item);
                vm.setIndexRaw(ARRAY_TABLE, @intCast(i + 1));
            }
        },
        .object => |obj| {
            if (obj.count() == 0) {
                pushJsonEmptyObject(vm);
            } else {
                const OBJECT_TABLE = -3;
                // Exact hash part size -> no rehash while filling.
                vm.createTable(0, @intCast(obj.count()));
                var it = obj.iterator();
                while (it.next()) |entry| {
                    try vm.checkStack(4);
                    _ = vm.pushString(entry.key_ptr.*);
                    try push(vm, entry.value_ptr);
                    vm.setTable(OBJECT_TABLE);
                }
            }
        },
    }
}

// Result of a single classification pass over a Lua table.
const TableClass = struct {
    is_object: bool,
    // Number of integer keys in [1, max_index] (used for array hole detection).
    int_count: usize,
    // Total number of keys (integer + non-integer). Used to pre-size ObjectMap.
    total_keys: usize,
    // Highest integer key gt 1 seen (0 if none).
    max_index: i64,
};

// Single-pass classification of a Lua table as JSON array vs object.
//
// Heuristic (unchanged semantics):
//   1. Object metatable -> object (including empty {}).
//   2. Sequential integer keys [1..n] with no holes and no non-integer keys -> array.
//   3. Otherwise -> object (empty unmarked table -> empty array).
//
// Returns counts so the subsequent construction pass can pre-size containers
// without iterating the table a second time for sizing.
fn classifyTable(vm: *zlua.Lua, idx: i32) !TableClass {
    const marked_object = isObjectMetatable(vm, idx);

    var max_index: i64 = 0;
    var int_count: usize = 0;
    var total_keys: usize = 0;
    var has_non_integer_key = false;
    var has_index_1 = false;

    const KEY = -2;
    vm.pushNil();
    while (vm.next(idx)) {
        defer vm.pop(1);
        total_keys += 1;

        if (vm.typeOf(KEY) == .number and vm.isInteger(KEY)) {
            const k = try vm.toInteger(KEY);
            if (k >= 1) {
                if (k > max_index) max_index = k;
                int_count += 1;
                if (k == 1) has_index_1 = true;
            } else has_non_integer_key = true;
        } else has_non_integer_key = true;
    }

    // Empty table: respect object metatable, otherwise empty array.
    if (total_keys == 0) return .{
        .is_object = marked_object,
        .int_count = 0,
        .total_keys = 0,
        .max_index = 0,
    };

    // Preserve original decision order (has_index_1 forces array even with
    // stray non-integer keys - intentional compatibility).
    const is_object = if (has_index_1)
        false
    else if (has_non_integer_key or marked_object)
        true
    else if (int_count > 0 and @as(usize, @intCast(max_index)) == int_count)
        false
    else
        // Holes (max_index != int_count) or other residual cases: original
        // code treated these as arrays (filled missing slots with JSON null).
        false;

    return .{
        .is_object = is_object,
        .int_count = int_count,
        .total_keys = total_keys,
        .max_index = max_index,
    };
}

// Convert a Lua value at `index` into an owned std.json.Value.
//
// Table classification heuristic (array vs object):
//   1. Presence of the object metatable forces object (handles empty {}).
//   2. A sequential integer key range [1..n] with no holes and no non-integer
//      keys -> array.
//   3. Any non-integer key, key < 1, or hole in the sequence -> object
//      (or empty array if the table is truly empty and unmarked).
// Strings and object keys are duped with the VM allocator; call free() on
// the result when done.
//
// Implementation notes (memory / CPU):
// - Classification is a single `next` pass; construction reuses the observed
//   `count` / `max_index` to pre-size the Array or ObjectMap.
// - Empty tables return without a second pass.
// - Object keys are duped once; values are converted recursively.
pub fn fromLua(vm: *zlua.Lua, index: i32) !std.json.Value {
    const idx = vm.absIndex(index);
    const gpa = vm.allocator();

    if (isNullSentinel(vm, idx)) return .null;

    // Shared Ref handle: clone the viewed sub-tree (no extra retain needed;
    // the View's own retain keeps the source alive during the clone).
    if (getView(vm, idx)) |view| return try clone(gpa, view.value);

    switch (vm.typeOf(idx)) {
        .nil => return .null,
        .boolean => return .{ .bool = vm.toBoolean(idx) },
        .number => if (vm.isInteger(idx)) {
            return .{ .integer = try vm.toInteger(idx) };
        } else return .{ .float = try vm.toNumber(idx) },
        .string => {
            const s = try vm.toString(idx);
            return .{ .string = try gpa.dupe(u8, s) };
        },
        .table => {
            const class = try classifyTable(vm, idx);

            if (!class.is_object) {
                // Array path.  Pre-size exactly to max_index so we never grow.
                var arr = std.json.Array.init(gpa);
                errdefer {
                    for (arr.items) |*item| free(gpa, item);
                    arr.deinit();
                }
                const len: usize = if (class.max_index > 0) @intCast(class.max_index) else 0;
                try arr.ensureTotalCapacity(len);

                var i: i64 = 1;
                while (i <= class.max_index) : (i += 1) {
                    const TOP_OF_STACK = -1;
                    _ = vm.getIndexRaw(idx, @intCast(i));
                    defer vm.pop(1);
                    const elem: std.json.Value = if (vm.typeOf(TOP_OF_STACK) == .nil) .null else try fromLua(vm, TOP_OF_STACK);
                    arr.appendAssumeCapacity(elem);
                }
                return .{ .array = arr };
            } else {
                // Object path.  Pre-size from the total key count observed
                // during classification so put() does not rehash.
                var obj: std.json.ObjectMap = .empty;
                errdefer {
                    var it = obj.iterator();
                    while (it.next()) |*entry| {
                        gpa.free(entry.key_ptr.*);
                        free(gpa, entry.value_ptr);
                    }
                    obj.deinit(gpa);
                }
                if (class.total_keys > 0) try obj.ensureTotalCapacity(gpa, class.total_keys);

                const KEY = -2;
                const TOP_OF_STACK = -1;
                vm.pushNil();
                while (vm.next(idx)) {
                    defer vm.pop(1);

                    const key_str = if (vm.typeOf(KEY) == .string)
                        try vm.toString(KEY)
                    else if (vm.typeOf(KEY) == .number)
                        try gpa.print("{d}", .{try vm.toNumber(KEY)})
                    else
                        return error.UnsupportedLuaKeyType;

                    const owned_key = try gpa.dupe(u8, key_str);
                    errdefer gpa.free(owned_key);
                    var value = try fromLua(vm, TOP_OF_STACK);
                    errdefer free(gpa, &value);
                    try obj.put(gpa, owned_key, value);
                    // put took ownership of value; disarm errdefer.
                    value = .null;
                }
                return .{ .object = obj };
            }
        },
        else => return error.UnsupportedLuaType,
    }
}

/// Convert a Lua value into a refcounted document.
///
/// When `index` is a root `View` (pointing at the whole `Ref` document),
/// this retains the existing `Ref` and returns it - no deep copy.  Nested
/// Views (sub-trees) still clone the pointed-to sub-tree into a new `Ref`.
/// Non-View values go through `fromLua` then `Ref.init`.
///
/// Prefer this over `fromLua` + `Ref.init` when the result will be stored as
/// a task output or otherwise shared, so scripts that return dependency
/// outputs unchanged avoid an O(tree) clone.
pub fn fromLuaToRef(vm: *zlua.Lua, index: i32) (std.mem.Allocator.Error || error{ UnsupportedLuaType, UnsupportedLuaKeyType, ExpectedString, ExpectedInteger, ExpectedNumber })!*Ref {
    const idx = vm.absIndex(index);
    const gpa = vm.allocator();

    if (getView(vm, idx)) |view| {
        // Root view: same pointer as the document root -> share via retain.
        if (view.value == view.ref.get()) return view.ref.retain();
        // Nested view: independent snapshot of the sub-tree.
        var copied = try clone(gpa, view.value);
        errdefer free(gpa, &copied);
        return try Ref.init(gpa, copied);
    }

    var value = try fromLua(vm, idx);
    errdefer free(gpa, &value);
    return try Ref.init(gpa, value);
}
