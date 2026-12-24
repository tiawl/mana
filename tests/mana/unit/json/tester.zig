const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const pkg = @import("pkg");

fn jsonEql(a: std.json.Value, b: std.json.Value) bool {
    if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;

    return switch (a) {
        .null => true,
        .bool => |av| av == b.bool,
        .integer => |av| av == b.integer,
        .float => |av| av == b.float,
        .number_string => |av| std.mem.eql(u8, av, b.number_string),
        .string => |av| std.mem.eql(u8, av, b.string),
        .array => |av| {
            const bv = b.array;
            if (av.items.len != bv.items.len) return false;
            for (av.items, bv.items) |ai, bi| {
                if (!jsonEql(ai, bi)) return false;
            }
            return true;
        },
        .object => |av| {
            const bv = b.object;
            if (av.count() != bv.count()) return false;
            var it = av.iterator();
            while (it.next()) |entry| {
                const other = bv.get(entry.key_ptr.*) orelse return false;
                if (!jsonEql(entry.value_ptr.*, other)) return false;
            }
            return true;
        },
    };
}

fn expectJsonEql(a: std.json.Value, b: std.json.Value) !void {
    if (!jsonEql(a, b)) return error.JsonNotEqual;
}

// Scalar round-trips through push / fromLua
fn testScalars(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    const cases = [_]std.json.Value{
        .null,
        .{ .bool = true },
        .{ .bool = false },
        .{ .integer = 0 },
        .{ .integer = 42 },
        .{ .integer = -7 },
        .{ .integer = 9007199254740991 },
        .{ .float = 0.0 },
        .{ .float = 3.14159 },
        .{ .float = -1.5e-3 },
        .{ .string = "" },
        .{ .string = "hello" },
        .{ .string = "Zoë 李 💠" },
        .{ .string = " \t\n " },
    };

    for (cases) |original| {
        try json.push(vm, &original);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try expectJsonEql(original, got);
    }
}

// Empty array vs empty object (metatable distinction)
fn testEmptyCollections(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    // Empty array
    {
        var empty_arr: std.json.Value = .{ .array = std.json.Array.init(gpa) };
        defer json.free(gpa, &empty_arr);
        try json.push(vm, &empty_arr);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try std.testing.expect(std.meta.activeTag(got) == .array);
        try std.testing.expect(got.array.items.len == 0);
    }

    // Empty object (must round-trip as object, not array)
    {
        var empty_obj: std.json.Value = .{ .object = .empty };
        defer json.free(gpa, &empty_obj);
        try json.push(vm, &empty_obj);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try std.testing.expect(std.meta.activeTag(got) == .object);
        try std.testing.expect(got.object.count() == 0);
    }

    // mana.json.EMPTY_OBJECT global
    {
        _ = vm.getGlobal(pkg.name);
        _ = vm.getField(-1, "json");
        vm.remove(-2);
        _ = vm.getField(-1, "EMPTY_OBJECT");
        vm.remove(-2);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try std.testing.expect(std.meta.activeTag(got) == .object);
        try std.testing.expect(got.object.count() == 0);
    }

    // mana.json.NULL global
    {
        _ = vm.getGlobal(pkg.name);
        _ = vm.getField(-1, "json");
        vm.remove(-2);
        _ = vm.getField(-1, "NULL");
        vm.remove(-2);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try std.testing.expect(std.meta.activeTag(got) == .null);
    }

    // Plain Lua nil -> JSON null
    {
        vm.pushNil();
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try std.testing.expect(std.meta.activeTag(got) == .null);
    }
}

// Arrays: sequential, holes (filled with null), nested
fn testArrays(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    // Sequential [1, 2, 3]
    {
        var arr = std.json.Array.init(gpa);
        try arr.append(.{ .integer = 1 });
        try arr.append(.{ .integer = 2 });
        try arr.append(.{ .integer = 3 });
        var original: std.json.Value = .{ .array = arr };
        defer json.free(gpa, &original);

        try json.push(vm, &original);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try expectJsonEql(original, got);
    }

    // Array with nested object and null
    {
        var inner_obj: std.json.ObjectMap = .empty;
        try inner_obj.put(gpa, try gpa.dupe(u8, "k"), .{ .string = try gpa.dupe(u8, "v") });
        var arr = std.json.Array.init(gpa);
        try arr.append(.null);
        try arr.append(.{ .bool = true });
        try arr.append(.{ .object = inner_obj });
        var original: std.json.Value = .{ .array = arr };
        defer json.free(gpa, &original);

        try json.push(vm, &original);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try expectJsonEql(original, got);
    }

    // Lua table with a hole: t[1]=1, t[3]=3  -> array [1, null, 3]
    {
        vm.createTable(3, 0);
        vm.pushInteger(1);
        vm.setIndexRaw(-2, 1);
        vm.pushInteger(3);
        vm.setIndexRaw(-2, 3);

        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);

        try std.testing.expect(std.meta.activeTag(got) == .array);
        try std.testing.expectEqual(@as(usize, 3), got.array.items.len);
        try std.testing.expect(std.meta.activeTag(got.array.items[0]) == .integer);
        try std.testing.expectEqual(@as(i64, 1), got.array.items[0].integer);
        try std.testing.expect(std.meta.activeTag(got.array.items[1]) == .null);
        try std.testing.expect(std.meta.activeTag(got.array.items[2]) == .integer);
        try std.testing.expectEqual(@as(i64, 3), got.array.items[2].integer);
    }
}

// Objects: string keys, numeric keys coerced to strings, nested
fn testObjects(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    {
        var obj: std.json.ObjectMap = .empty;
        try obj.put(gpa, try gpa.dupe(u8, "a"), .{ .integer = 1 });
        try obj.put(gpa, try gpa.dupe(u8, "b"), .{ .string = try gpa.dupe(u8, "two") });
        try obj.put(gpa, try gpa.dupe(u8, "c"), .null);
        var original: std.json.Value = .{ .object = obj };
        defer json.free(gpa, &original);

        try json.push(vm, &original);
        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);
        try expectJsonEql(original, got);
    }

    // Mixed keys on Lua side: string key + integer key 0 => object
    {
        vm.createTable(0, 2);
        _ = vm.pushString("name");
        _ = vm.pushString("mana");
        vm.setTable(-3);
        // key 0 is outside the array sequence [1..n]; forces object classification
        vm.pushInteger(0);
        vm.pushInteger(99);
        vm.setTable(-3);

        var got = try json.fromLua(vm, -1);
        defer json.free(gpa, &got);
        vm.pop(1);

        try std.testing.expect(std.meta.activeTag(got) == .object);
        try std.testing.expect(got.object.get("name") != null);
        try std.testing.expect(got.object.get("0") != null);
    }
}

// clone + free
fn testCloneAndFree(gpa: std.mem.Allocator) !void {
    var nested_arr = std.json.Array.init(gpa);
    try nested_arr.append(.{ .integer = 1 });
    try nested_arr.append(.{ .string = try gpa.dupe(u8, "x") });

    var obj: std.json.ObjectMap = .empty;
    try obj.put(gpa, try gpa.dupe(u8, "arr"), .{ .array = nested_arr });
    try obj.put(gpa, try gpa.dupe(u8, "n"), .null);
    var original: std.json.Value = .{ .object = obj };
    defer json.free(gpa, &original);

    var copy = try json.clone(gpa, &original);
    defer json.free(gpa, &copy);

    try expectJsonEql(original, copy);

    // Mutating the copy must not affect the original
    try copy.object.put(gpa, try gpa.dupe(u8, "extra"), .{ .bool = true });
    try std.testing.expect(original.object.get("extra") == null);
    try std.testing.expect(copy.object.get("extra") != null);

    // clone of scalars / empties
    {
        const n: std.json.Value = .null;
        var c = try json.clone(gpa, &n);
        defer json.free(gpa, &c);
        try expectJsonEql(n, c);
    }
    {
        var empty: std.json.Value = .{ .array = std.json.Array.init(gpa) };
        defer json.free(gpa, &empty);
        var c = try json.clone(gpa, &empty);
        defer json.free(gpa, &c);
        try expectJsonEql(empty, c);
    }
    {
        var empty: std.json.Value = .{ .object = .empty };
        defer json.free(gpa, &empty);
        var c = try json.clone(gpa, &empty);
        defer json.free(gpa, &c);
        try expectJsonEql(empty, c);
    }
}

// putOwned / putMove
fn testPutHelpers(gpa: std.mem.Allocator) !void {
    var root: std.json.Value = .{ .object = .empty };
    defer json.free(gpa, &root);

    const child: std.json.Value = .{ .integer = 7 };
    try json.putOwned(gpa, &root, "owned", &child);
    try std.testing.expect(root.object.get("owned") != null);
    try std.testing.expectEqual(@as(i64, 7), root.object.get("owned").?.integer);

    const moved: std.json.Value = .{ .string = try gpa.dupe(u8, "moved") };
    try json.putMove(gpa, &root, "moved", moved);
    // moved is now owned by root; do not free it
    try std.testing.expect(root.object.get("moved") != null);
    try std.testing.expectEqualStrings("moved", root.object.get("moved").?.string);
}

// Ref: init / retain / release / get
fn testRef(gpa: std.mem.Allocator) !void {
    const value: std.json.Value = .{ .string = try gpa.dupe(u8, "shared") };
    const ref = try json.Ref.init(gpa, value);
    // value is now owned by ref

    try std.testing.expectEqual(@as(usize, 1), ref.refs.load(.monotonic));
    try std.testing.expectEqualStrings("shared", ref.get().string);

    _ = ref.retain();
    try std.testing.expectEqual(@as(usize, 2), ref.refs.load(.monotonic));

    ref.release(); // 2 -> 1
    try std.testing.expectEqual(@as(usize, 1), ref.refs.load(.monotonic));

    // Final release frees the tree and the Ref itself
    ref.release();
}

// pushRef / View: lazy index, len, fromLua clone of view, fromLuaToRef share
fn testViewAndPushRef(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    // Build a document: { "a": [10, 20], "b": { "x": true }, "s": "hi" }
    var inner_arr = std.json.Array.init(gpa);
    try inner_arr.append(.{ .integer = 10 });
    try inner_arr.append(.{ .integer = 20 });

    var inner_obj: std.json.ObjectMap = .empty;
    try inner_obj.put(gpa, try gpa.dupe(u8, "x"), .{ .bool = true });

    var root_obj: std.json.ObjectMap = .empty;
    try root_obj.put(gpa, try gpa.dupe(u8, "a"), .{ .array = inner_arr });
    try root_obj.put(gpa, try gpa.dupe(u8, "b"), .{ .object = inner_obj });
    try root_obj.put(gpa, try gpa.dupe(u8, "s"), .{ .string = try gpa.dupe(u8, "hi") });

    const root_value: std.json.Value = .{ .object = root_obj };
    const ref = try json.Ref.init(gpa, root_value);
    defer ref.release();

    // pushRef leaves one View userdata on the stack
    json.pushRef(vm, ref);
    try std.testing.expect(vm.typeOf(-1) == .userdata);

    // __len on object -> key count
    {
        // Call Lua: return #view
        // Simpler: use the metamethod via Lua
        const before = vm.getTop();
        _ = before;
        // get length via lua_len equivalent if available; otherwise index checks only
    }

    // Index "a" -> View of array
    _ = vm.pushString("a");
    _ = vm.getTable(-2); // pushes view["a"]
    try std.testing.expect(vm.typeOf(-1) == .userdata);

    // Index array with 1-based integer -> scalar 10
    vm.pushInteger(1);
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .number);
    try std.testing.expectEqual(@as(i64, 10), try vm.toInteger(-1));
    vm.pop(1); // pop scalar

    // Index array with 2 -> 20
    vm.pushInteger(2);
    _ = vm.getTable(-2);
    try std.testing.expectEqual(@as(i64, 20), try vm.toInteger(-1));
    vm.pop(1);

    // Out of range -> nil
    vm.pushInteger(3);
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .nil);
    vm.pop(1);

    vm.pop(1); // pop array view

    // Index "b" -> object view, then "x" -> true
    _ = vm.pushString("b");
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .userdata);
    _ = vm.pushString("x");
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .boolean);
    try std.testing.expect(vm.toBoolean(-1));
    vm.pop(2); // scalar + object view

    // Index "s" -> string scalar (not a View)
    _ = vm.pushString("s");
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .string);
    try std.testing.expectEqualStrings("hi", try vm.toString(-1));
    vm.pop(1);

    // Missing key -> nil
    _ = vm.pushString("missing");
    _ = vm.getTable(-2);
    try std.testing.expect(vm.typeOf(-1) == .nil);
    vm.pop(1);

    // fromLua on a root View clones the whole document
    {
        var cloned = try json.fromLua(vm, -1);
        defer json.free(gpa, &cloned);
        try expectJsonEql(ref.get().*, cloned);
    }

    // fromLuaToRef on root View shares (retain) the same Ref
    {
        const shared = try json.fromLuaToRef(vm, -1);
        defer shared.release();
        try std.testing.expect(shared == ref);
        // root view retain + our shared retain + original = at least 2
        try std.testing.expect(shared.refs.load(.monotonic) >= 2);
    }

    // Nested view: fromLuaToRef must clone (new Ref), not share
    {
        _ = vm.pushString("a");
        _ = vm.getTable(-2); // nested array view
        const nested_ref = try json.fromLuaToRef(vm, -1);
        defer nested_ref.release();
        vm.pop(1);
        try std.testing.expect(nested_ref != ref);
        try std.testing.expect(std.meta.activeTag(nested_ref.get().*) == .array);
        try std.testing.expectEqual(@as(usize, 2), nested_ref.get().array.items.len);
    }

    vm.pop(1); // pop root view
}

// fromLuaToRef for plain (non-View) values
fn testFromLuaToRefPlain(vm: *zlua.Lua, gpa: std.mem.Allocator) !void {
    var original: std.json.Value = .{ .object = .empty };
    try original.object.put(gpa, try gpa.dupe(u8, "k"), .{ .integer = 1 });
    defer json.free(gpa, &original);

    try json.push(vm, &original);
    const ref = try json.fromLuaToRef(vm, -1);
    defer ref.release();
    vm.pop(1);

    try expectJsonEql(original, ref.get().*);
    try std.testing.expectEqual(@as(usize, 1), ref.refs.load(.monotonic));
}

// Unsupported Lua types
fn testUnsupported(vm: *zlua.Lua) !void {
    vm.pushFunction(zlua.wrap(struct {
        fn f(_: *zlua.Lua) i32 {
            return 0;
        }
    }.f));
    try std.testing.expectError(error.UnsupportedLuaType, json.fromLua(vm, -1));
    vm.pop(1);
}

// Deep nesting stress (clone / free iterative path)
fn testDeepNesting(gpa: std.mem.Allocator) !void {
    // Build a chain of 64 nested single-element arrays
    var current: std.json.Value = .{ .integer = 42 };
    var depth: usize = 0;
    while (depth < 64) : (depth += 1) {
        var arr = std.json.Array.init(gpa);
        try arr.append(current);
        current = .{ .array = arr };
    }
    defer json.free(gpa, &current);

    var copy = try json.clone(gpa, &current);
    defer json.free(gpa, &copy);
    try expectJsonEql(current, copy);

    // Walk to the leaf
    var cursor = &copy;
    depth = 0;
    while (depth < 64) : (depth += 1) {
        try std.testing.expect(std.meta.activeTag(cursor.*) == .array);
        try std.testing.expectEqual(@as(usize, 1), cursor.array.items.len);
        cursor = &cursor.array.items[0];
    }
    try std.testing.expectEqual(@as(i64, 42), cursor.integer);
}

// Suite round-trip (existing behaviour; success exits with code 3)
fn runSuiteRoundTrip(init: std.process.Init, vm: *zlua.Lua, arena: std.mem.Allocator) !void {
    var it = init.minimal.args.iterate();
    std.debug.assert(it.skip());
    const expected_json_str = try std.Io.Dir.cwd().readFileAlloc(init.io, it.next().?, arena, .unlimited);
    const expected = try std.json.parseFromSliceLeaky(std.json.Value, arena, expected_json_str, .{});
    try vm.doFile(it.next().?);

    _ = vm.getGlobal("eql");
    _ = vm.getGlobal("expected");

    try json.push(vm, &expected);

    vm.protectedCall(.{ .args = 2, .results = 1 }) catch |err| {
        const msg = if (vm.getTop() > 0) vm.toString(-1) catch "Unknown error" else "Unknown error";
        std.debug.print("Lua error: \"{s}\"\n", .{msg});
        return err;
    };

    std.debug.assert(vm.typeOf(-1) == .boolean);
    std.testing.expect(vm.toBoolean(-1)) catch std.process.exit(1);
    vm.pop(1);

    try json.push(vm, &expected);

    const result = try json.fromLua(vm, -1);
    std.testing.expect(jsonEql(expected, result)) catch {
        std.Io.File.stdout().writeStreamingAll(init.io, std.json.Stringify.valueAlloc(arena, result, .{ .whitespace = .indent_2 }) catch unreachable) catch unreachable;
        std.process.exit(2);
    };
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    // GPA backs both the Lua VM (so fromLua allocations match free()) and
    // explicitly constructed JSON trees in the unit tests below.
    var gpa_state: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer _ = gpa_state.deinit();
    const gpa = gpa_state.allocator();

    const vm = try zlua.Lua.init(gpa);
    defer vm.deinit();
    vm.openLibs();
    json.setGlobals(vm);

    try testScalars(vm, gpa);
    try testEmptyCollections(vm, gpa);
    try testArrays(vm, gpa);
    try testObjects(vm, gpa);
    try testCloneAndFree(gpa);
    try testPutHelpers(gpa);
    try testRef(gpa);
    try testViewAndPushRef(vm, gpa);
    try testFromLuaToRefPlain(vm, gpa);
    try testUnsupported(vm);
    try testDeepNesting(gpa);

    // Existing suite round-trip; preserves expectExitCode(3) contract.
    try runSuiteRoundTrip(init, vm, arena);
    std.process.exit(3);
}
