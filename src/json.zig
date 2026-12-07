//! Bidirectional conversion between Zig `std.json.Value` and Lua values.
//!
//! Distinguishes JSON null from Lua nil via a light-userdata sentinel and
//! empty objects from empty arrays via a dedicated metatable marker.  Used
//! by the scheduler to pass task outputs between the Docker client, custom
//! Lua tasks, and the rest of the runtime.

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
// construct the sentinel values explicitly.
pub fn setGlobals(vm: *zlua.Lua) void {
    pushNull(vm);
    vm.setGlobal("JSON_NULL");
    pushJsonEmptyObject(vm);
    vm.setGlobal("JSON_EMPTY_OBJECT");
}

// Recursively free every heap allocation owned by `jv` (strings, keys,
// nested arrays/objects).  Scalar tags need no cleanup.
pub fn free(gpa: std.mem.Allocator, jv: *std.json.Value) void {
    switch (jv.*) {
        .number_string, .string => |s| gpa.free(s),
        .array => |*a| {
            for (a.items) |*item| free(gpa, item);
            a.deinit();
        },
        .object => |*o| {
            var it = o.iterator();
            while (it.next()) |*entry| {
                gpa.free(entry.key_ptr.*);
                free(gpa, entry.value_ptr);
            }
            o.deinit(gpa);
        },
        else => {},
    }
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
// Prefer `Ref` + retain/release when the goal is sharing rather than a
// true independent snapshot.
pub fn clone(gpa: std.mem.Allocator, jv: *const std.json.Value) std.mem.Allocator.Error!std.json.Value {
    return switch (jv.*) {
        .null => .null,
        .bool => |b| .{ .bool = b },
        .integer => |i| .{ .integer = i },
        .float => |f| .{ .float = f },
        .number_string => |s| .{ .number_string = try gpa.dupe(u8, s) },
        .string => |s| .{ .string = try gpa.dupe(u8, s) },
        .array => |arr| blk: {
            var copy: std.json.Value = .{ .array = std.json.Array.init(gpa) };
            errdefer free(gpa, &copy);
            try copy.array.ensureTotalCapacity(arr.items.len);
            for (arr.items) |item| try copy.array.append(try clone(gpa, &item));
            break :blk copy;
        },
        .object => |obj| blk: {
            var copy: std.json.Value = .{ .object = .empty };
            errdefer free(gpa, &copy);
            var it = obj.iterator();
            while (it.next()) |entry| try putOwned(gpa, &copy, entry.key_ptr.*, entry.value_ptr);
            break :blk copy;
        },
    };
}

// Push a JSON value onto the Lua stack.  JSON null becomes the light-userdata
// sentinel; empty objects receive the object metatable so the round-trip
// through fromLua preserves the distinction from empty arrays.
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
            vm.createTable(@intCast(arr.items.len), 0);
            for (arr.items, 0..) |item, i| {
                try push(vm, &item);
                vm.setIndexRaw(ARRAY_TABLE, @intCast(i + 1));
            }
        },
        .object => |obj| {
            if (obj.count() == 0) {
                pushJsonEmptyObject(vm);
            } else {
                const OBJECT_TABLE = -3;
                vm.createTable(0, @intCast(obj.count()));
                var it = obj.iterator();
                while (it.next()) |entry| {
                    try vm.checkStack(3);
                    _ = vm.pushString(entry.key_ptr.*);
                    try push(vm, entry.value_ptr);
                    vm.setTable(OBJECT_TABLE);
                }
            }
        },
    }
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
pub fn fromLua(vm: *zlua.Lua, index: i32) !std.json.Value {
    const idx = vm.absIndex(index);
    const gpa = vm.allocator();

    if (isNullSentinel(vm, idx)) return .null;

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
            var is_object = false;
            var max_index: i64 = 0;
            var count: usize = 0;
            var has_non_integer_key = false;

            if (isObjectMetatable(vm, idx)) is_object = true;

            const KEY = -2;
            vm.pushNil();
            while (vm.next(idx)) {
                defer vm.pop(1);

                if (vm.typeOf(KEY) == .number and vm.isInteger(KEY)) {
                    const k = try vm.toInteger(KEY);
                    if (k >= 1) {
                        if (k > max_index) max_index = k;
                        count += 1;
                    } else has_non_integer_key = true;
                } else has_non_integer_key = true;
            }

            const TOP_OF_STACK = -1;
            _ = vm.getIndexRaw(idx, 1);
            const has_index_1 = vm.typeOf(TOP_OF_STACK) != .nil;
            vm.pop(1);

            // Final array-vs-object decision (see function comment above).
            is_object = if (has_index_1)
                false
            else if (has_non_integer_key or (count == 0 and isObjectMetatable(vm, idx)))
                true
            else if (count > 0 and @as(usize, @intCast(max_index)) == count)
                false
            else
                false;

            if (!is_object) {
                var arr = std.json.Array.init(gpa);
                errdefer arr.deinit();
                try arr.resize(@intCast(max_index));

                var i: i64 = 1;
                while (i <= max_index) : (i += 1) {
                    _ = vm.getIndexRaw(idx, @intCast(i));
                    defer vm.pop(1);
                    arr.items[@intCast(i - 1)] =
                        if (vm.typeOf(TOP_OF_STACK) == .nil) .null else try fromLua(vm, TOP_OF_STACK);
                }
                return .{ .array = arr };
            } else {
                var obj: std.json.ObjectMap = .empty;
                errdefer obj.deinit(gpa);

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
                    const value = try fromLua(vm, TOP_OF_STACK);
                    try obj.put(gpa, owned_key, value);
                }
                return .{ .object = obj };
            }
        },
        else => return error.UnsupportedLuaType,
    }
}
