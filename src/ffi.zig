const std = @import("std");
const builtin = @import("builtin");
const zlua = @import("zlua");
const aro = @import("aro");
const c = @import("libffi");
const log = @import("log");

// Allocate `size` bytes with runtime alignment from an allocator.
// `alignment` must be a power of two (as returned by `CType.alignOf()`).
fn allocAligned(allocator: std.mem.Allocator, alignment: std.mem.Alignment, size: usize) std.mem.Allocator.Error![]u8 {
    if (size == 0) return try allocator.alloc(u8, 0);
    const ptr = allocator.rawAlloc(size, alignment, @returnAddress()) orelse return error.OutOfMemory;
    return ptr[0..size];
}

var singleton: Ffi = undefined;

pub fn init(arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
    singleton.init(arena_instance, gpa, io, environ);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn setBuildGlobals(vm: *zlua.Lua) void {
    singleton.setBuildGlobals(vm);
}

pub fn setRunGlobals(vm: *zlua.Lua) void {
    singleton.setRunGlobals(vm);
}

const ffi = struct {
    fn addressof(vm: *zlua.Lua) i32 {
        return singleton.addressof(vm);
    }

    fn cast(vm: *zlua.Lua) i32 {
        return singleton.cast(vm);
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

    fn namespace(vm: *zlua.Lua) i32 {
        return singleton.namespace(vm);
    }

    fn set(vm: *zlua.Lua) i32 {
        return singleton.set(vm);
    }

    fn sizeof(vm: *zlua.Lua) i32 {
        return singleton.sizeof(vm);
    }

    fn string(vm: *zlua.Lua) i32 {
        return singleton.string(vm);
    }

    fn typeof(vm: *zlua.Lua) i32 {
        return singleton.typeof(vm);
    }

    fn unwrap(vm: *zlua.Lua) i32 {
        return singleton.unwrap(vm);
    }

    const CData = struct {
        fn __call(vm: *zlua.Lua) i32 {
            return singleton.cdataCall(vm);
        }

        fn __index(vm: *zlua.Lua) i32 {
            return singleton.cdataIndex(vm);
        }

        fn __newindex(vm: *zlua.Lua) i32 {
            return singleton.cdataNewIndex(vm);
        }

        fn __add(vm: *zlua.Lua) i32 {
            return singleton.cdataAdd(vm, 1);
        }

        fn __sub(vm: *zlua.Lua) i32 {
            return singleton.cdataAdd(vm, -1);
        }

        fn __lt(vm: *zlua.Lua) i32 {
            return singleton.cdataCompare(vm, .lt);
        }

        fn __le(vm: *zlua.Lua) i32 {
            return singleton.cdataCompare(vm, .le);
        }

        fn __eq(vm: *zlua.Lua) i32 {
            return singleton.cdataCompare(vm, .eq);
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

// Narrow `n` to signed C integer kind `i` and sign-extend into `storage`.
fn storeSignedInt(vm: *zlua.Lua, storage: *Storage, i: aro.TypeStore.Type.Int, n: i64) *anyopaque {
    switch (i) {
        .char, .schar => {
            storage.sint = @as(i8, @truncate(n));
            return &storage.sint;
        },
        .short => {
            storage.sint = @as(i16, @truncate(n));
            return &storage.sint;
        },
        .int => {
            storage.sint = @as(i32, @truncate(n));
            return &storage.sint;
        },
        .long => {
            storage.sint = if (@sizeOf(c_long) == 8) n else @as(i32, @truncate(n));
            return &storage.sint;
        },
        .long_long => {
            storage.i64 = n;
            return &storage.i64;
        },
        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "type not supported as FFI argument", .{ .type = @tagName(i) }),
    }
}

// Narrow `n` to unsigned C integer kind `i` and zero-extend into `storage`.
fn storeUnsignedInt(vm: *zlua.Lua, storage: *Storage, i: aro.TypeStore.Type.Int, n: i64) *anyopaque {
    const bits: u64 = @bitCast(n);
    switch (i) {
        .uchar => {
            storage.uint = @as(u8, @truncate(bits));
            return &storage.uint;
        },
        .ushort => {
            storage.uint = @as(u16, @truncate(bits));
            return &storage.uint;
        },
        .uint => {
            storage.uint = @as(u32, @truncate(bits));
            return &storage.uint;
        },
        .ulong => {
            storage.uint = if (@sizeOf(c_ulong) == 8) bits else @as(u32, @truncate(bits));
            return &storage.uint;
        },
        .ulong_long => {
            storage.u64 = bits;
            return &storage.u64;
        },
        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "type not supported as FFI argument", .{ .type = @tagName(i) }),
    }
}

fn cFromLuaCDataIntegerCase(vm: *zlua.Lua, storage: *Storage, cd: *const CData, int: aro.TypeStore.Type.Int) ?*anyopaque {
    const p: [*]const u8 = @ptrCast(cd.value);
    const n: i64 = switch (int) {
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
        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "type CData not supported as FFI argument", .{ .type = @tagName(int) }),
    };
    return switch (int) {
        .char, .schar, .short, .int, .long, .long_long => storeSignedInt(vm, storage, int, n),
        .uchar, .ushort, .uint, .ulong, .ulong_long => storeUnsignedInt(vm, storage, int, n),
        else => unreachable,
    };
}

const Callback = struct {
    cif: c.ffi_cif,
    arg_ffi_types: []?*c.ffi_type,
    closure: *c.ffi_closure,
    code: *anyopaque,
    func_ct: *CType,
    lua_ref: c_int,
    vm: *zlua.Lua,
};

fn cFromLua(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *const CType) std.mem.Allocator.Error!?*anyopaque {
    if (CData.is(vm, index)) {
        const cd = vm.toUserdata(CData, index) catch |err| log.fatal(err, "Expected CData userdata", .{});
        const same_tag = std.meta.activeTag(cd.ctype.inner) == std.meta.activeTag(ct.inner);

        if (same_tag) {
            switch (ct.inner) {
                .int => |i| {
                    const cd_i = cd.ctype.inner.int;
                    if (cd_i != i) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData integer subtype mismatch", .{});
                    const storage = try arena.create(Storage);
                    return cFromLuaCDataIntegerCase(vm, storage, cd, i);
                },
                .float => |f| {
                    const cd_f = cd.ctype.inner.float;
                    if (cd_f != f) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData float subtype mismatch", .{});
                    var storage = try arena.create(Storage);
                    const size = ct.sizeOf();
                    @memcpy(std.mem.asBytes(storage)[0..size], @as([*]const u8, @ptrCast(cd.value))[0..size]);
                    return switch (f) {
                        .float => &storage.f32,
                        .double => &storage.f64,
                        .long_double => &storage.ld,
                        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported float type for argument conversion", .{}),
                    };
                },
                .bool => {
                    var storage = try arena.create(Storage);
                    storage.uint = if (@as(*const u8, @ptrCast(cd.value)).* != 0) 1 else 0;
                    return &storage.uint;
                },
                .pointer, .null => {
                    var storage = try arena.create(Storage);
                    storage.ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                    return @ptrCast(&storage.ptr);
                },
                .@"struct", .@"union", .array, .vector => {
                    const size = ct.sizeOf();
                    if (size == 0) return @ptrCast(@constCast(cd.value));
                    const buf = try allocAligned(arena, ct.alignOf(), size);
                    @memcpy(buf[0..size], @as([*]const u8, @ptrCast(cd.value))[0..size]);
                    return @ptrCast(buf.ptr);
                },
                .@"enum" => |e| {
                    const tag_ct = cd.ctype.inner.@"enum".tag;
                    if (tag_ct.inner.int != e.tag.inner.int) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData enum tag integer subtype mismatch", .{});
                    const storage = try arena.create(Storage);
                    return cFromLuaCDataIntegerCase(vm, storage, cd, e.tag.inner.int);
                },
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported CData type for argument conversion", .{ .type = @tagName(ct.inner) }),
            }
        }

        if ((ct.inner == .@"struct" or ct.inner == .@"union") and (cd.ctype.inner == .@"struct" or cd.ctype.inner == .@"union" or cd.ctype.inner == .array)) {
            const dst_size = ct.sizeOf();
            const src_size = cd.ctype.sizeOf();
            if (dst_size == src_size and dst_size > 0) {
                const buf = try allocAligned(arena, ct.alignOf(), dst_size);
                @memcpy(buf[0..dst_size], @as([*]const u8, @ptrCast(cd.value))[0..src_size]);
                return @ptrCast(buf.ptr);
            }

            log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData aggregate size/type mismatch for struct/union argument", .{
                .src_tag = @tagName(cd.ctype.inner),
                .dst_tag = @tagName(ct.inner),
                .src_size = src_size,
                .dst_size = dst_size,
            });
        }

        if (ct.inner == .@"struct" or ct.inner == .@"union") {
            log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData argument is not a compatible aggregate for struct/union parameter", .{
                .src_tag = @tagName(cd.ctype.inner),
                .dst_tag = @tagName(ct.inner),
                .src_size = cd.ctype.sizeOf(),
                .dst_size = ct.sizeOf(),
            });
        }
        // Fall through for non-matching CData (e.g. array/struct where a pointer is expected) – handled by the pointer arm below.
    }

    var storage = try arena.create(Storage);
    switch (ct.inner) {
        .int => |i| {
            const n = vm.toInteger(index) catch |err| log.fatal(err, "Expected integer argument", .{});
            switch (i) {
                .char, .schar, .short, .int, .long, .long_long => return storeSignedInt(vm, storage, i, n),
                .uchar, .ushort, .uint, .ulong, .ulong_long => return storeUnsignedInt(vm, storage, i, n),
                else => |t| log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "type not supported as FFI argument", .{ .type = t }),
            }
        },
        .float => |f| {
            const n = vm.toNumber(index) catch |err| log.fatal(err, "Expected number argument", .{});
            switch (f) {
                .float => {
                    storage.f32 = @floatCast(n);
                    return &storage.f32;
                },
                .double => {
                    storage.f64 = n;
                    return &storage.f64;
                },
                .long_double => {
                    storage.ld = @floatCast(n);
                    return &storage.ld;
                },
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported float type for argument conversion", .{}),
            }
        },
        .bool => {
            storage.uint = if (vm.toBoolean(index)) 1 else 0;
            return &storage.uint;
        },
        .func => {
            if (!CData.is(vm, index)) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "function argument expects function cdata", .{});
            const cd = vm.toUserdata(CData, index) catch |err| log.fatal(err, "Expected CData userdata for function parameter", .{});
            storage.ptr = switch (cd.ctype.inner) {
                .func => @ptrCast(@constCast(cd.value)), // value IS the code pointer
                .pointer => @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*,
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "expected function cdata", .{}),
            };
            return @ptrCast(&storage.ptr);
        },
        .pointer, .null => {
            switch (vm.typeOf(index)) {
                .nil => storage.ptr = null,
                .light_userdata => storage.ptr = @ptrCast(@constCast(vm.toPointer(index))),
                .string => {
                    const s = vm.toString(index) catch |err| log.fatal(err, "Expected string argument for pointer parameter", .{});
                    storage.ptr = @ptrCast(@constCast(s.ptr));
                },
                .userdata => {
                    const cd = vm.toUserdata(CData, index) catch |err| log.fatal(err, "Expected CData userdata for pointer parameter", .{});
                    storage.ptr = switch (cd.ctype.inner) {
                        .func => @ptrCast(@constCast(cd.value)),
                        .pointer, .null => @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*,
                        .int, .float, .bool, .@"enum", .array, .vector, .@"struct", .@"union" => @ptrCast(@constCast(cd.value)),
                        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "CData of type {s} cannot be passed as a pointer argument", .{@tagName(cd.ctype.inner)}),
                    };
                },
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Only nil, lightuserdata, string or cdata supported as pointer arguments for now", .{}),
            }
            return @ptrCast(&storage.ptr);
        },
        .@"struct", .@"union" => |rec| {
            if (vm.typeOf(index) != .table) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "struct/union argument expects CData or table", .{ .lua_type = vm.typeOf(index) });

            const size = ct.sizeOf();
            const buf = try allocAligned(arena, ct.alignOf(), if (size == 0) 1 else size);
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
                    const field_ptr = try cFromLua(arena, vm, field_val_index, field.type);
                    if (field_ptr) |src| {
                        const fsize = field.type.sizeOf();
                        if (fsize > 0) @memcpy(buf[field.offset .. field.offset + fsize], @as([*]const u8, @ptrCast(src))[0..fsize]);
                    }
                }
                vm.pop(2);
            }
            return @ptrCast(buf.ptr);
        },
        .@"enum" => |e| {
            const n = vm.toInteger(index) catch |err| log.fatal(err, "Expected integer for enum argument", .{});
            switch (e.tag.inner.int) {
                .char, .schar, .short, .int, .long, .long_long => return storeSignedInt(vm, storage, e.tag.inner.int, n),
                .uchar, .ushort, .uint, .ulong, .ulong_long => return storeUnsignedInt(vm, storage, e.tag.inner.int, n),
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported enum tag width", .{}),
            }
        },
        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported type for argument conversion", .{ .type = @tagName(ct.inner) }),
    }
}

fn luaFromC(arena: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, storage: *const Storage) void {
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
            else => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported integer width for return conversion", .{ .type = @tagName(i) }),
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
            const ptr_storage = arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating memory for luaFromC pointer case", .{});
            ptr_storage.* = p;
            const owned_ct = ct.clone(arena) catch |err| log.fatal(err, "Occured when cloning CType for luaFromC pointer case", .{});
            cd.init(owned_ct, @ptrCast(ptr_storage));
            cd.push(vm);
        } else vm.pushNil(),
        .@"struct", .@"union", .array => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "aggregate must be pushed via CData, not luaFromC(Storage)", .{ .type = @tagName(ct.inner) }),
        else => log.lua.err(vm, error.LuaFromCUnsupportedCtype, "Unsupported C type for Lua conversion", .{ .type = @tagName(ct.inner) }),
    }
}

fn inferVarargTypeAndValue(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32) (std.mem.Allocator.Error || error{CFromLuaUnsupportedFfiType})!struct { *c.ffi_type, ?*anyopaque } {
    var storage = try arena.create(Storage);

    switch (vm.typeOf(index)) {
        .number => {
            const n = vm.toNumber(index) catch |err| log.fatal(err, "Expected number for vararg", .{});

            if (n == @trunc(n) and n >= @as(f64, @floatFromInt(std.math.minInt(i32))) and n <= @as(f64, @floatFromInt(std.math.maxInt(i32)))) {
                storage.sint = @intFromFloat(n);
                return .{ &c.ffi_type_sint32, &storage.sint };
            }

            storage.f64 = n;
            return .{ &c.ffi_type_double, &storage.f64 };
        },
        .boolean => { // boolean -> int
            storage.sint = if (vm.toBoolean(index)) 1 else 0;
            return .{ &c.ffi_type_sint32, &storage.sint };
        },
        .nil => { // nil -> NULL pointer
            storage.ptr = null;
            return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
        },
        .string => { // string -> const char *
            const s = vm.toString(index) catch |err| log.fatal(err, "Expected string for vararg pointer", .{});
            storage.ptr = @ptrCast(@constCast(s.ptr));
            return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
        },
        .light_userdata => { // lightuserdata -> void *
            storage.ptr = @ptrCast(@constCast(vm.toPointer(index)));
            return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
        },
        .userdata => { // userdata – only CData is accepted
            if (!CData.is(vm, index)) log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Only CData userdata is supported as a vararg argument", .{});

            const cd = vm.toUserdata(CData, index) catch |err| log.fatal(err, "Expected CData userdata for vararg", .{});

            switch (cd.ctype.inner) {
                .pointer, .null, .func => { // Pointer / function pointer / nullptr – pass the pointer value
                    storage.ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                    return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
                },
                .int, .float, .bool => { // Scalar types – pass by value using the cdata’s own type
                    const ft = cd.ctype.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for vararg cdata", .{});
                    return .{ ft, @ptrCast(@constCast(cd.value)) };
                },
                .@"struct", .@"union", .array => { // Aggregates (struct / union / array) cannot be passed by value through a variadic call portably.  Take their address
                    storage.ptr = @ptrCast(@constCast(cd.value));
                    return .{ &c.ffi_type_pointer, @ptrCast(&storage.ptr) };
                },
                else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported cdata type for vararg argument", .{ .type = @tagName(cd.ctype.inner) }),
            }
        },
        else => log.lua.err(vm, error.CFromLuaUnsupportedFfiType, "Unsupported Lua type for variadic argument", .{ .lua_type = vm.typeOf(index) }),
    }
}

fn pushArgFromC(arena: std.mem.Allocator, vm: *zlua.Lua, ct: *CType, arg_storage: *anyopaque) void {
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
            else => log.lua.err(vm, error.CallbackUnsupportedType, "unsupported callback arg int", .{}),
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
            const ptr_storage = arena.create(?*anyopaque) catch |err| log.fatal(err, "callback pointer arg storage allocation failed", .{});
            ptr_storage.* = p;
            const owned_ct = ct.clone(arena) catch |err| log.fatal(err, "callback pointer arg CType clone failed", .{});
            cd.init(owned_ct, @ptrCast(ptr_storage));
            cd.push(vm);
            return;
        },
        .@"struct", .@"union", .array => {
            const size = ct.sizeOf();
            const alignment = ct.alignOf();

            const src: [*]const u8 = @ptrCast(arg_storage);

            const buf = allocAligned(arena, alignment, if (size == 0) 1 else size) catch |err| log.fatal(err, "callback aggregate arg allocation failed", .{});
            if (size > 0) @memcpy(buf[0..size], src[0..size]);

            const owned_ct = ct.clone(arena) catch |err| log.fatal(err, "callback aggregate arg CType clone failed", .{});

            var cd: CData = undefined;
            cd.init(owned_ct, buf.ptr);
            cd.push(vm);
            return;
        },
        else => log.lua.err(vm, error.CallbackUnsupportedType, "unsupported callback arg type", .{ .type = @tagName(ct.inner) }),
    }
    luaFromC(arena, vm, ct, &storage);
}

fn writeReturnToC(arena: std.mem.Allocator, vm: *zlua.Lua, index: i32, ct: *CType, ret: *anyopaque) void {
    const p = cFromLua(arena, vm, index, ct) catch |err| log.fatal(err, "callback return conversion failed", .{});
    if (p) |src| {
        const size = ct.sizeOf();
        if (size > 0) @memcpy(@as([*]u8, @ptrCast(ret))[0..size], @as([*]const u8, @ptrCast(src))[0..size]);
    }
}

fn callLuaCallback(cif: [*c]c.ffi_cif, ret: ?*anyopaque, args: [*c]?*anyopaque, user_data: ?*anyopaque) callconv(.c) void {
    _ = cif;
    const cb: *Callback = @ptrCast(@alignCast(user_data.?));
    const vm = cb.vm;
    const func = cb.func_ct.inner.func;

    _ = vm.getIndexRaw(zlua.registry_index, cb.lua_ref);

    var tmp_arena_instance = std.heap.ArenaAllocator.init(singleton.gpa);
    defer tmp_arena_instance.deinit();
    const tmp = tmp_arena_instance.allocator();

    for (func.params, 0..) |param, i| {
        const slot = args[i] orelse log.lua.err(vm, error.CallbackNullArgSlot, "libffi passed a null argument slot", .{ .index = i });
        pushArgFromC(tmp, vm, param.type, slot);
    }

    const nret: i32 = if (func.return_type.inner == .void) 0 else 1;

    vm.protectedCall(.{ .args = @intCast(func.params.len), .results = nret }) catch {
        const msg = vm.toString(-1) catch "unknown error in FFI callback";
        vm.pop(1);
        log.lua.err(vm, error.FfiCallbackLuaError, "Lua error inside FFI callback", .{ .message = msg });
    };

    if (func.return_type.inner == .void) return;

    writeReturnToC(tmp, vm, -1, func.return_type, ret.?);
    vm.pop(1);
}

fn userdataMetatableIs(vm: *zlua.Lua, index: i32, metatable_name: [:0]const u8) bool {
    vm.getMetatable(index) catch return false;
    _ = vm.getGlobal("ffi");
    _ = vm.getField(-1, metatable_name);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -3);
    vm.pop(3);
    return ok;
}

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
    };

    const Array = struct {
        item: *CType,
        len: u64,
    };

    const Vector = struct {
        item: *CType,
        len: u64,
    };

    const Record = struct {
        fields: []const Field,
        is_union: bool,
        size: usize,

        const Field = struct {
            name: []const u8,
            type: *CType,
            attr: Attr,
            offset: usize,
        };
    };

    const Enum = struct {
        tag: *CType,
        fields: []const Field,

        const Field = struct {
            name: []const u8,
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
    };

    gpa: std.mem.Allocator,
    inner: Inner,
    ffi_type: ?*c.ffi_type,

    fn init(self: *@This(), gpa: std.mem.Allocator, qt: aro.QualType, comp: *const aro.Compilation) !void {
        if (qt.isInvalid()) return error.InvalidAroType;

        const base = qt.base(comp);
        const ty = base.type;
        const quals = base.qt;

        self.gpa = gpa;
        self.ffi_type = null;
        self.inner = switch (ty) {
            .void => .void,
            .bool => .bool,
            .nullptr_t => .null,
            .int => |i| .{ .int = i },
            .float => |f| .{ .float = f },
            .pointer => |p| blk: {
                const inner: Inner = .{
                    .pointer = .{
                        .item = try self.gpa.create(@This()),
                        .attr = .{
                            .is_const = quals.@"const",
                            .is_volatile = quals.@"volatile",
                        },
                    },
                };
                try inner.pointer.item.init(self.gpa, p.child, comp);
                break :blk inner;
            },
            .array => |a| blk: {
                const len: u64 = switch (a.len) {
                    .fixed, .static => |n| n,
                    .incomplete, .variable, .unspecified_variable => 0,
                };
                const inner: Inner = .{
                    .array = .{
                        .item = try self.gpa.create(@This()),
                        .len = len,
                    },
                };
                try inner.array.item.init(self.gpa, a.elem, comp);
                break :blk inner;
            },
            .vector => |v| blk: {
                const inner: Inner = .{
                    .vector = .{
                        .item = try self.gpa.create(@This()),
                        .len = v.len,
                    },
                };
                try inner.vector.item.init(self.gpa, v.elem, comp);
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
                    try params[i].type.init(self.gpa, param_qt, comp);
                }
                const inner: Inner = .{
                    .func = .{
                        .return_type = try self.gpa.create(@This()),
                        .params = params,
                        .is_variadic = f.kind == .variadic,
                        .cc = f.cc,
                    },
                };
                try inner.func.return_type.init(self.gpa, f.return_type, comp);
                break :blk inner;
            },
            .@"struct", .@"union" => |rec| rec_blk: {
                const fields = try self.gpa.alloc(@This().Record.Field, rec.fields.len);
                for (0..rec.fields.len) |i| {
                    fields[i] = .{
                        .name = try self.gpa.dupe(u8, rec.fields[i].name.lookup(comp)),
                        .type = try self.gpa.create(@This()),
                        .attr = .{ .is_const = false, .is_volatile = false },
                        .offset = 0,
                    };
                    try fields[i].type.init(self.gpa, rec.fields[i].qt, comp);
                }
                var offset: usize = 0;
                var max_field_size: usize = 0;
                for (fields) |*field| {
                    const field_size = field.type.sizeOf();
                    if (ty == .@"struct") {
                        const field_align = field.type.alignOf();
                        offset = alignForward(offset, field_align);
                        field.offset = offset;
                        offset += field_size;
                    } else {
                        field.offset = 0;
                        max_field_size = @max(max_field_size, field_size);
                    }
                }
                const record_align = rec_align_blk: {
                    var a: std.mem.Alignment = .@"1";
                    for (fields) |field| a = std.mem.Alignment.max(a, field.type.alignOf());
                    break :rec_align_blk a;
                };
                const total_size = if (ty == .@"struct") alignForward(offset, record_align) else alignForward(max_field_size, record_align);
                break :rec_blk if (ty == .@"struct")
                    .{ .@"struct" = .{ .fields = fields, .is_union = false, .size = total_size } }
                else
                    .{ .@"union" = .{ .fields = fields, .is_union = true, .size = total_size } };
            },
            .@"enum" => |e| blk: {
                const tag_qt = e.tag orelse aro.QualType.int; // fallback
                const tag_ct = try self.gpa.create(@This());
                try tag_ct.init(self.gpa, tag_qt, comp);
                const fields = try self.gpa.alloc(@This().Enum.Field, e.fields.len);
                for (0..e.fields.len) |i| {
                    fields[i] = .{
                        .name = try self.gpa.dupe(u8, e.fields[i].name.lookup(comp)),
                    };
                }
                break :blk .{ .@"enum" = .{ .tag = tag_ct, .fields = fields } };
            },
            .typedef, .typeof, .bit_int, .storage_float, .complex, .atomic, .block => return error.CTypeInitTypeUnsupportedAroType,
        };
    }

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

        switch (self.inner) {
            .pointer => |p| {
                p.item.deinit();
                self.gpa.destroy(p.item);
            },
            .array => |a| {
                a.item.deinit();
                self.gpa.destroy(a.item);
            },
            .vector => |v| {
                v.item.deinit();
                self.gpa.destroy(v.item);
            },
            .func => |f| {
                for (0..f.params.len) |i| {
                    f.params[i].type.deinit();
                    self.gpa.destroy(f.params[i].type);
                }
                self.gpa.free(f.params);
                f.return_type.deinit();
                self.gpa.destroy(f.return_type);
            },
            .@"struct", .@"union" => |rec| {
                for (0..rec.fields.len) |i| {
                    self.gpa.free(rec.fields[i].name);
                    rec.fields[i].type.deinit();
                    self.gpa.destroy(rec.fields[i].type);
                }
                self.gpa.free(rec.fields);
            },
            .@"enum" => |e| {
                for (0..e.fields.len) |i| self.gpa.free(e.fields[i].name);
                self.gpa.free(e.fields);
                e.tag.deinit();
                self.gpa.destroy(e.tag);
            },
            else => {},
        }
    }

    fn getFfiType(self: *@This()) !*c.ffi_type {
        if (self.ffi_type) |ft| return ft;

        const ft: *c.ffi_type = switch (self.inner) {
            .void => &c.ffi_type_void,
            .bool => &c.ffi_type_uint8,
            .null => &c.ffi_type_pointer,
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
                const n = if (rec.is_union) @as(usize, 1) else rec.fields.len;

                const elements = try self.gpa.alloc(?*c.ffi_type, n + 1);
                errdefer self.gpa.free(elements);

                if (rec.is_union) {
                    var best: ?*CType = null;
                    var best_size: usize = 0;
                    var best_align: std.mem.Alignment = .@"1";
                    for (rec.fields) |field| {
                        const sz = field.type.sizeOf();
                        const al = field.type.alignOf();
                        if (best == null or sz > best_size or (sz == best_size and al.toByteUnits() > best_align.toByteUnits())) {
                            best = field.type;
                            best_size = sz;
                            best_align = al;
                        }
                    }
                    elements[0] = if (best) |b| try b.getFfiType() else &c.ffi_type_void;
                    elements[1] = null;
                } else {
                    for (rec.fields, 0..) |field, i| elements[i] = try field.type.getFfiType();
                    elements[n] = null;
                }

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
            // Arrays-by-value and bit-fields are still unsupported (pointers-to-array already go through the pointer path)
            else => return error.CTypeGetFfiTypeUnsupportedFfiType,
        };

        self.ffi_type = ft;
        return ft;
    }

    fn push(self: @This(), vm: *zlua.Lua) void {
        const TOP_OF_STACK = -1;
        const FFITABLE_NPOS = -2;
        const CTYPE_NPOS = -2;
        const userdata = vm.newUserdata(@This(), 0);
        userdata.* = self;
        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CType");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(CTYPE_NPOS);
    }

    // Round `offset` up to a multiple of `alignment` (power of two).
    fn alignForward(offset: usize, alignment: std.mem.Alignment) usize {
        const a = alignment.toByteUnits();
        return std.mem.alignForward(usize, offset, a);
    }

    fn alignOf(self: *const @This()) std.mem.Alignment {
        return switch (self.inner) {
            .void => .@"1",
            .bool => .@"1",
            .null, .pointer, .func => .of(*anyopaque),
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
            .@"struct", .@"union" => |r| blk: {
                var a: std.mem.Alignment = .@"1";
                for (r.fields) |field| a = std.mem.Alignment.max(a, field.type.alignOf());
                break :blk a;
            },
            .@"enum" => .@"4",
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
            .pointer, .func => @sizeOf(*anyopaque),
            .array => |a| a.item.sizeOf() * @as(usize, @intCast(a.len)),
            .vector => |v| v.item.sizeOf() * @as(usize, @intCast(v.len)),
            .@"struct" => |r| blk: {
                var offset: usize = 0;
                for (r.fields) |field| offset = alignForward(offset, field.type.alignOf()) + field.type.sizeOf();
                break :blk alignForward(offset, self.alignOf());
            },
            .@"union" => |r| blk: {
                var max: usize = 0;
                for (r.fields) |field| max = @max(max, field.type.sizeOf());
                break :blk alignForward(max, self.alignOf());
            },
            .@"enum" => 4, // fallback; enums are lowered to their tag type in translateQualType
        };
    }

    fn is(vm: *zlua.Lua, index: i32) bool {
        return userdataMetatableIs(vm, index, "CType");
    }

    fn clone(self: *const CType, gpa: std.mem.Allocator) std.mem.Allocator.Error!*CType {
        const out = try gpa.create(CType);
        errdefer gpa.destroy(out);

        out.gpa = gpa;
        out.ffi_type = null;
        out.inner = switch (self.inner) {
            .void => .void,
            .bool => .bool,
            .null => .null,
            .int => |i| .{ .int = i },
            .float => |f| .{ .float = f },
            .pointer => |p| blk: {
                const item = try p.item.clone(gpa);
                break :blk .{ .pointer = .{ .item = item, .attr = p.attr } };
            },
            .array => |a| blk: {
                const item = try a.item.clone(gpa);
                break :blk .{ .array = .{ .item = item, .len = a.len } };
            },
            .vector => |v| blk: {
                const item = try v.item.clone(gpa);
                break :blk .{ .vector = .{ .item = item, .len = v.len } };
            },
            .func => |f| blk: {
                const ret = try f.return_type.clone(gpa);
                const params = try gpa.alloc(CType.Func.Param, f.params.len);
                errdefer {
                    for (params) |*param| {
                        param.type.deinit();
                        gpa.destroy(param.type);
                    }
                    gpa.free(params);
                    ret.deinit();
                    gpa.destroy(ret);
                }
                for (f.params, 0..) |param, i| params[i] = .{
                    .type = try param.type.clone(gpa),
                    .attr = param.attr,
                };
                break :blk .{ .func = .{
                    .return_type = ret,
                    .params = params,
                    .is_variadic = f.is_variadic,
                    .cc = f.cc,
                } };
            },
            .@"struct", .@"union" => |r| blk: {
                const fields = try gpa.alloc(CType.Record.Field, r.fields.len);
                errdefer {
                    for (fields) |*field| {
                        gpa.free(field.name);
                        field.type.deinit();
                        gpa.destroy(field.type);
                    }
                    gpa.free(fields);
                }
                for (r.fields, 0..) |field, i| fields[i] = .{
                    .name = try gpa.dupe(u8, field.name),
                    .type = try field.type.clone(gpa),
                    .attr = field.attr,
                    .offset = field.offset,
                };
                const rec: CType.Record = .{
                    .fields = fields,
                    .is_union = r.is_union,
                    .size = r.size,
                };
                break :blk if (r.is_union) .{ .@"union" = rec } else .{ .@"struct" = rec };
            },
            .@"enum" => |e| blk: {
                const tag = try e.tag.clone(gpa);
                const fields = try gpa.alloc(CType.Enum.Field, e.fields.len);
                errdefer {
                    for (fields) |*field| gpa.free(field.name);
                    gpa.free(fields);
                    tag.deinit();
                    gpa.destroy(tag);
                }
                for (e.fields, 0..) |field, i| fields[i] = .{ .name = try gpa.dupe(u8, field.name) };
                break :blk .{ .@"enum" = .{ .tag = tag, .fields = fields } };
            },
        };
        return out;
    }
};

const CData = struct {
    ctype: *CType,
    value: *const anyopaque,

    fn init(self: *@This(), ct: *CType, ptr: *const anyopaque) void {
        self.ctype = ct;
        self.value = ptr;
    }

    fn push(self: @This(), vm: *zlua.Lua) void {
        const TOP_OF_STACK = -1;
        const FFITABLE_NPOS = -2;
        const CDATA_NPOS = -2;
        const userdata = vm.newUserdata(@This(), 0);
        userdata.* = self;
        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CData");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(CDATA_NPOS);
    }

    fn is(vm: *zlua.Lua, index: i32) bool {
        return userdataMetatableIs(vm, index, "CData");
    }

    fn unwrapIntegerCase(vm: *zlua.Lua, int: *const aro.TypeStore.Type.Int, storage: *Storage, ptr: [*]u8) void {
        switch (int.*) {
            .char, .schar => storage.sint = @as(*const i8, @ptrCast(@alignCast(ptr))).*,
            .uchar => storage.uint = @as(*const u8, @ptrCast(ptr)).*,
            .short => storage.sint = @as(*const i16, @ptrCast(@alignCast(ptr))).*,
            .ushort => storage.uint = @as(*const u16, @ptrCast(@alignCast(ptr))).*,
            .int => storage.sint = @as(*const i32, @ptrCast(@alignCast(ptr))).*,
            .uint => storage.uint = @as(*const u32, @ptrCast(@alignCast(ptr))).*,
            .long => storage.sint = @as(*const c_long, @ptrCast(@alignCast(ptr))).*,
            .ulong => storage.uint = @as(*const c_ulong, @ptrCast(@alignCast(ptr))).*,
            .long_long => storage.sint = @as(*const i64, @ptrCast(@alignCast(ptr))).*,
            .ulong_long => storage.uint = @as(*const u64, @ptrCast(@alignCast(ptr))).*,
            else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported integer element type", .{}),
        }
    }

    fn unwrap(self: @This(), arena: std.mem.Allocator, vm: *zlua.Lua) void {
        const ptr: [*]u8 = @ptrCast(@constCast(self.value));
        var storage: Storage = undefined;
        var ct = self.ctype;
        switch (self.ctype.inner) {
            .int => |*i| unwrapIntegerCase(vm, i, &storage, ptr),
            .bool => storage.uint = if (@as(*const u8, @ptrCast(ptr)).* != 0) 1 else 0,
            .float => |f| switch (f) {
                .float => storage.f32 = @as(*const f32, @ptrCast(@alignCast(ptr))).*,
                .double => storage.f64 = @as(*const f64, @ptrCast(@alignCast(ptr))).*,
                .long_double => storage.ld = @as(*const c_longdouble, @ptrCast(@alignCast(ptr))).*,
                else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported float element type", .{}),
            },
            .pointer, .null => storage.ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(ptr))).*,
            .@"struct", .@"union", .array, .vector => {
                var view: @This() = undefined;
                view.init(@constCast(self.ctype), ptr);
                view.push(vm);
                return;
            },
            .@"enum" => |e| {
                unwrapIntegerCase(vm, &e.tag.inner.int, &storage, ptr);
                ct = e.tag;
            },
            else => log.lua.err(vm, error.FfiUnwrapUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
        }
        luaFromC(arena, vm, ct, &storage);
    }

    fn setIntegerCase(vm: *zlua.Lua, value_index: i32, int: *const aro.TypeStore.Type.Int, ptr: [*]u8) void {
        const n = vm.toInteger(value_index) catch |err| log.fatal(err, "Expected integer value", .{});
        const bits: u64 = @bitCast(n);
        switch (int.*) {
            .char, .schar => @as(*i8, @ptrCast(@alignCast(ptr))).* = @truncate(n),
            .uchar => @as(*u8, @ptrCast(ptr)).* = @truncate(bits),
            .short => @as(*i16, @ptrCast(@alignCast(ptr))).* = @truncate(n),
            .ushort => @as(*u16, @ptrCast(@alignCast(ptr))).* = @truncate(bits),
            .int => @as(*i32, @ptrCast(@alignCast(ptr))).* = @truncate(n),
            .uint => @as(*u32, @ptrCast(@alignCast(ptr))).* = @truncate(bits),
            .long => @as(*c_long, @ptrCast(@alignCast(ptr))).* = @truncate(n),
            .ulong => @as(*c_ulong, @ptrCast(@alignCast(ptr))).* = @truncate(bits),
            .long_long => @as(*i64, @ptrCast(@alignCast(ptr))).* = n,
            .ulong_long => @as(*u64, @ptrCast(@alignCast(ptr))).* = bits,
            else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported integer element type", .{}),
        }
    }

    fn set(self: @This(), vm: *zlua.Lua, value_index: i32) void {
        const ptr: [*]u8 = @ptrCast(@constCast(self.value));
        switch (self.ctype.inner) {
            .int => |*i| setIntegerCase(vm, value_index, i, ptr),
            .bool => @as(*u8, @ptrCast(ptr)).* = if (vm.toBoolean(value_index)) 1 else 0,
            .float => |f| {
                const n = vm.toNumber(value_index) catch |err| log.fatal(err, "Expected number value", .{});
                switch (f) {
                    .float => @as(*f32, @ptrCast(@alignCast(ptr))).* = @floatCast(n),
                    .double => @as(*f64, @ptrCast(@alignCast(ptr))).* = n,
                    .long_double => @as(*c_longdouble, @ptrCast(@alignCast(ptr))).* = @floatCast(n),
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported float element type", .{}),
                }
            },
            .pointer, .null => {
                switch (vm.typeOf(value_index)) {
                    .nil => @as(*?*anyopaque, @ptrCast(@alignCast(ptr))).* = null,
                    .light_userdata => @as(*?*anyopaque, @ptrCast(@alignCast(ptr))).* = @ptrCast(@constCast(vm.toPointer(value_index))),
                    .string => {
                        const s = vm.toString(value_index) catch |err| log.fatal(err, "Expected string value for pointer write", .{});
                        @as(*?*anyopaque, @ptrCast(@alignCast(ptr))).* = @ptrCast(@constCast(s.ptr));
                    },
                    .userdata => if (@This().is(vm, value_index)) {
                        const src = vm.toUserdata(@This(), value_index) catch |err| log.fatal(err, "Expected CData for pointer write", .{});
                        const p: ?*anyopaque = switch (src.ctype.inner) {
                            .pointer, .null, .func => @as(*const ?*anyopaque, @ptrCast(@alignCast(src.value))).*,
                            .array, .vector, .@"struct", .@"union" => @ptrCast(@constCast(src.value)), // array/struct decay
                            else => @ptrCast(@constCast(src.value)), // scalar: address of the object
                        };
                        @as(*?*anyopaque, @ptrCast(@alignCast(ptr))).* = p;
                    } else log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Only nil, lightuserdata or cdata supported as pointer value", .{}),
                    else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Only nil, lightuserdata or cdata supported as pointer value", .{}),
                }
            },
            .@"struct", .@"union", .array, .vector => {
                if (!@This().is(vm, value_index)) {
                    if (vm.typeOf(value_index) == .number) {
                        const n = vm.toNumber(value_index) catch 0;
                        if (n == 0) {
                            const sz = self.ctype.sizeOf();
                            @memset(ptr[0..sz], 0);
                            return;
                        }
                    }
                    log.lua.err(vm, error.FfiSetUnsupportedFfiType, "aggregate / vector write expects cdata (or 0 to clear)", .{});
                }
                const src = vm.toUserdata(@This(), value_index) catch |err| log.fatal(err, "Expected CData for aggregate/vector write", .{});
                const sz = self.ctype.sizeOf();
                if (src.ctype.sizeOf() != sz) log.lua.err(vm, error.FfiSetUnexpectedSize, "aggregate / vector unexpected size", .{ .expected = sz, .got = src.ctype.sizeOf() });
                const src_bytes: [*]const u8 = @ptrCast(src.value);
                @memcpy(ptr[0..sz], src_bytes[0..sz]);
            },
            .@"enum" => |e| setIntegerCase(vm, value_index, &e.tag.inner.int, ptr),
            else => log.lua.err(vm, error.FfiSetUnsupportedFfiType, "Unsupported element type", .{ .type = @tagName(self.ctype.inner) }),
        }
    }
};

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
            entry.value_ptr.*.deinit();
            self.gpa.destroy(entry.value_ptr.*);
        }
        self.defs.deinit();
        self.cdef_sources.deinit(self.gpa);
    }
};

const Ffi = struct {
    arena_instance: *std.heap.ArenaAllocator,
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    environ: *const std.process.Environ,
    index: std.StringHashMap(CNamespace),
    end_implicit_defs: usize,

    pub fn init(self: *@This(), arena_instance: *std.heap.ArenaAllocator, gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
        self.arena_instance = arena_instance;
        self.arena = self.arena_instance.allocator();
        self.gpa = gpa;
        self.io = io;
        self.environ = environ;
        self.index = .init(self.gpa);

        self.end_implicit_defs = blk: {
            var diag: aro.Diagnostics = .{ .output = .ignore };
            var comp = aro.Compilation.init(.{
                .gpa = self.gpa,
                .arena = self.arena,
                .io = self.io,
                .diagnostics = &diag,
                .environ_map = null,
            }) catch |err| log.fatal(err, "Occured when initializing a compilation unit to compute end of implicit definitions", .{});
            defer comp.deinit();
            comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});
            const dummy_source = self.gpa.dupeSentinel(u8, "", 0) catch |err| log.fatal(err, "Occured when duping an empty string to compute end of implicit definitions", .{});
            const src = comp.addSourceFromOwnedBuffer("<dummy>", dummy_source, .user) catch |err| log.fatal(err, "Occured when adding C source to compute end of implicit definitions", .{});
            var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor to compute end of implicit definitions", .{});
            defer pp.deinit();
            const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source to compute end of implicit definitions", .{});
            pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token to compute end of implicit definitions", .{});
            var c_tree = pp.parse() catch |err| log.fatal(err, "Occured when parsing C into an AST to compute end of implicit definitions", .{});
            defer c_tree.deinit();
            break :blk c_tree.root_decls.items.len;
        };
    }

    pub fn deinit(self: *@This()) void {
        var it = self.index.iterator();
        while (it.next()) |entry| {
            self.gpa.free(entry.key_ptr.*);
            entry.value_ptr.deinit();
        }
        self.index.deinit();
    }

    pub fn setBuildGlobals(self: @This(), vm: *zlua.Lua) void {
        _ = self;
        const FFITABLE_NPOS = -2;
        const FFICDATATABLE_NPOS = -2;
        const FFICNAMESPACETABLE_NPOS = -2;
        const FFIINDEXTABLE_NPOS = -2;
        const FFIINDEX_INSTANCE_NPOS = -2;
        vm.newTable();
        vm.newTable();
        vm.pushFunction(zlua.wrap(ffi.CData.__call));
        vm.setField(FFICDATATABLE_NPOS, "__call");
        vm.pushFunction(zlua.wrap(ffi.CData.__index));
        vm.setField(FFICDATATABLE_NPOS, "__index");
        vm.pushFunction(zlua.wrap(ffi.CData.__newindex));
        vm.setField(FFICDATATABLE_NPOS, "__newindex");
        vm.pushFunction(zlua.wrap(ffi.CData.__add));
        vm.setField(FFICDATATABLE_NPOS, "__add");
        vm.pushFunction(zlua.wrap(ffi.CData.__sub));
        vm.setField(FFICDATATABLE_NPOS, "__sub");
        vm.pushFunction(zlua.wrap(ffi.CData.__lt));
        vm.setField(FFICDATATABLE_NPOS, "__lt");
        vm.pushFunction(zlua.wrap(ffi.CData.__le));
        vm.setField(FFICDATATABLE_NPOS, "__le");
        vm.pushFunction(zlua.wrap(ffi.CData.__eq));
        vm.setField(FFICDATATABLE_NPOS, "__eq");
        vm.setField(FFITABLE_NPOS, "CData");
        vm.newTable();
        vm.setField(FFITABLE_NPOS, "CType");
        vm.newTable();
        vm.pushFunction(zlua.wrap(ffi.Index.__index));
        vm.setField(FFIINDEXTABLE_NPOS, "__index");
        vm.setField(FFITABLE_NPOS, "Index");
        vm.newTable();
        vm.pushFunction(zlua.wrap(ffi.CNamespace.__index));
        vm.setField(FFICNAMESPACETABLE_NPOS, "__index");
        vm.setField(FFITABLE_NPOS, "CNamespace");
        _ = vm.pushString(@tagName(builtin.cpu.arch));
        vm.setField(FFITABLE_NPOS, "arch");
        vm.pushFunction(zlua.wrap(ffi.addressof));
        vm.setField(FFITABLE_NPOS, "addressof");
        vm.pushFunction(zlua.wrap(ffi.cast));
        vm.setField(FFITABLE_NPOS, "cast");
        vm.pushFunction(zlua.wrap(ffi.cdata));
        vm.setField(FFITABLE_NPOS, "cdata");
        vm.pushFunction(zlua.wrap(ffi.cdef));
        vm.setField(FFITABLE_NPOS, "cdef");
        vm.pushFunction(zlua.wrap(ffi.ctype));
        vm.setField(FFITABLE_NPOS, "ctype");
        vm.pushFunction(zlua.wrap(ffi.load));
        vm.setField(FFITABLE_NPOS, "load");
        vm.pushFunction(zlua.wrap(ffi.namespace));
        vm.setField(FFITABLE_NPOS, "namespace");
        _ = vm.pushString(@tagName(builtin.os.tag));
        vm.setField(FFITABLE_NPOS, "os");
        vm.pushFunction(zlua.wrap(ffi.set));
        vm.setField(FFITABLE_NPOS, "set");
        vm.pushFunction(zlua.wrap(ffi.sizeof));
        vm.setField(FFITABLE_NPOS, "sizeof");
        vm.pushFunction(zlua.wrap(ffi.string));
        vm.setField(FFITABLE_NPOS, "string");
        vm.pushFunction(zlua.wrap(ffi.typeof));
        vm.setField(FFITABLE_NPOS, "typeof");
        vm.pushFunction(zlua.wrap(ffi.unwrap));
        vm.setField(FFITABLE_NPOS, "unwrap");
        vm.newTable();

        _ = vm.getField(FFITABLE_NPOS, "Index");
        vm.setMetatable(FFIINDEX_INSTANCE_NPOS);
        vm.setField(FFITABLE_NPOS, "C");
        vm.setGlobal("ffi");
    }

    pub fn setRunGlobals(self: @This(), vm: *zlua.Lua) void {
        // TODO: no shared object loading into run context
        _ = .{ self, vm };
    }

    pub fn ctype(self: @This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const TYPE_STR = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiCtypeNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAMESPACE) });
        if (vm.typeOf(TYPE_STR) != .string) log.lua.err(vm, error.FfiCtypeExpectedString, "ctype argument should be a string", .{ .src = @src(), .lua_type = vm.typeOf(TYPE_STR) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", @src());
        const type_str = vm.toString(TYPE_STR) catch |err| log.fatal(err, "Occured when reading ctype type string from main Lua VM stack", @src());

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        if (self.index.getPtr(ns).?.defs.get(type_str)) |existing| {
            existing.*.push(vm);
            return 1;
        }

        // Parse a single C type by wrapping it in a typedef so aro can give us a QualType.
        const source = std.fmt.allocPrint(self.gpa, "{s}\ntypedef {s} __mana_ffi_ctype;\n", .{ self.index.getPtr(ns).?.cdef_sources.items, type_str }) catch |err| log.fatal(err, "Occured when formatting ctype source", .{});
        defer self.gpa.free(source);

        const owned = self.gpa.dupeSentinel(u8, source, 0) catch |err| log.fatal(err, "Occured when duping the ctype source", .{});
        var diag: aro.Diagnostics = .{
            .output = .{
                .to_list = .{
                    .messages = .empty,
                    .arena = self.arena_instance.*,
                },
            },
        };

        var environ_map = self.environ.createMap(self.gpa) catch |err| log.fatal(err, "Occured when creating Environ Map", .{});
        defer environ_map.deinit();

        var comp = aro.Compilation.init(.{
            .gpa = self.gpa,
            .arena = self.arena,
            .io = self.io,
            .diagnostics = &diag,
            .environ_map = &environ_map,
        }) catch |err| log.fatal(err, "Occured when initializing a compilation unit for ctype", .{});
        defer comp.deinit();
        comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});

        const src = comp.addSourceFromOwnedBuffer("<ffi.ctype>", owned, .user) catch |err| log.fatal(err, "Occured when adding C source for ctype", .{});

        var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor for ctype", .{});
        defer pp.deinit();

        const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source for ctype", .{});
        pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token for ctype", .{});

        var c_tree = pp.parse() catch |err| log.lua.err(vm, err, "Occured when parsing C into an AST for ctype", .{});
        defer c_tree.deinit();

        if (comp.diagnostics.errors != 0) log.lua.err(vm, error.FfiCtypeCompilationFailed, "aro can't parse ctype source", .{ .messages = comp.diagnostics.output.to_list.messages.items, .type = type_str });

        for (self.end_implicit_defs..c_tree.root_decls.items.len) |i| {
            switch (c_tree.root_decls.items[i].get(&c_tree)) {
                .typedef => |td| {
                    const name = c_tree.tokSlice(td.name_tok);
                    if (std.mem.eql(u8, name, "__mana_ffi_ctype")) {
                        // This is owned by the user so this is garbage collected
                        var ct = self.arena.create(CType) catch |err| log.fatal(err, "Occured when allocating to translate ctype qualtype", .{ .type = type_str });
                        ct.init(self.arena, td.qt, &comp) catch |err| log.fatal(err, "Occured when translating ctype qualtype", .{ .type = type_str });
                        ct.push(vm);
                        return 1;
                    }
                },
                else => continue,
            }
        }
        log.lua.err(vm, error.FfiCtypeTypeNotFound, "Type not found", .{ .type = type_str });
    }

    pub fn cdata(self: @This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const COUNT = 2;
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiCdataCtypeExpectedCType, "cdata first argument should be a CType userdata", .{ .src = @src(), .lua_type = vm.typeOf(CTYPE) });
        const item_ct = vm.toUserdata(CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.cdata", .{});

        var count: u64 = 1;
        const has_count = vm.getTop() >= COUNT;
        if (has_count) {
            if (vm.typeOf(COUNT) != .number) log.lua.err(vm, error.FfiCdataCountExpectedNumber, "cdata second argument should be a number (element count)", .{ .src = @src(), .lua_type = vm.typeOf(COUNT) });
            const n = vm.toInteger(COUNT) catch |err| log.fatal(err, "Occured when reading count argument for ffi.cdata", .{});
            if (n < 0) log.lua.err(vm, error.FfiCdataNegativeCount, "cdata element count must be non-negative", .{ .count = n });
            count = @intCast(n);
        }

        const alignment = item_ct.alignOf();
        const item_size = item_ct.sizeOf();
        const alloc_item_size: usize = if (item_size == 0) 1 else item_size;

        const total: usize = if (has_count)
            std.math.mul(usize, alloc_item_size, @as(usize, @intCast(count))) catch |err| log.fatal(err, "Occured when computing allocation size for ffi.cdata", .{})
        else
            alloc_item_size;

        const mem = allocAligned(self.arena, alignment, total) catch |err| log.fatal(err, "Occured when allocating memory for ffi.cdata", .{});
        @memset(mem, 0);

        const owned_item = item_ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning CType for ffi.cdata", .{});

        const result_ct: *CType = if (has_count) blk: {
            const arr_ct = self.arena.create(CType) catch |err| log.fatal(err, "Occured when creating array CType for ffi.cdata", .{});
            arr_ct.* = .{
                .gpa = self.arena,
                .inner = .{
                    .array = .{
                        .item = owned_item,
                        .len = count,
                    },
                },
                .ffi_type = null,
            };
            break :blk arr_ct;
        } else owned_item;

        var cd: CData = undefined;
        cd.init(result_ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    pub fn string(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const PTR = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiStringMissingArg, "string expects a pointer or cdata argument", .{});

        const raw_ptr: ?*const anyopaque = switch (vm.typeOf(PTR)) {
            .nil => null,
            .light_userdata => @ptrCast(vm.toPointer(PTR)),
            .userdata => blk: {
                const cd = vm.toUserdata(CData, PTR) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.string", .{});
                break :blk switch (cd.ctype.inner) {
                    .pointer, .null => @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*,
                    else => cd.value,
                };
            },
            .string => {
                // Already a Lua string — return a copy / the same value.
                vm.pushValue(PTR);
                return 1;
            },
            else => log.lua.err(vm, error.FfiStringBadArg, "string expects nil, lightuserdata, cdata or string", .{ .src = @src(), .lua_type = vm.typeOf(PTR) }),
        };

        if (raw_ptr) |p| {
            const cstr: [*:0]const u8 = @ptrCast(p);
            const slice = std.mem.span(cstr);
            _ = vm.pushString(slice);
        } else _ = vm.pushString("");
        return 1;
    }

    pub fn cdef(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const SOURCE = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiCdefNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAMESPACE) });
        if (vm.typeOf(SOURCE) != .string) log.lua.err(vm, error.FfiCdefSourceExpectedString, "Source argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(SOURCE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", @src());
        const source = vm.toString(SOURCE) catch |err| log.fatal(err, "Occured when reading source argument from main Lua VM stack", @src());

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCdefUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        // Here we don't free memory because aro.Compilation frees it for us
        const owned = self.gpa.dupeSentinel(u8, source, 0) catch |err| log.fatal(err, "Occured when duping the cdef source", .{});
        var diag: aro.Diagnostics = .{
            .output = .{
                .to_list = .{
                    .messages = .empty,
                    .arena = self.arena_instance.*,
                },
            },
        };

        var environ_map = self.environ.createMap(self.gpa) catch |err| log.fatal(err, "Occured when creating Environ Map", .{});
        defer environ_map.deinit();

        var comp = aro.Compilation.init(.{
            .gpa = self.gpa,
            .arena = self.arena,
            .io = self.io,
            .diagnostics = &diag,
            .environ_map = &environ_map,
        }) catch |err| log.fatal(err, "Occured when initializing a compilation unit", .{});
        defer comp.deinit();
        comp.type_store.initNamedTypes(&comp) catch |err| log.fatal(err, "Occured when initializing aro named types", .{});

        const src = comp.addSourceFromOwnedBuffer("<ffi.cdef>", owned, .user) catch |err| log.fatal(err, "Occured when adding C source", .{});

        var pp = aro.Preprocessor.init(&comp, .{ .base_file = src.id }) catch |err| log.fatal(err, "Occured when initializing preprocessor", .{});
        defer pp.deinit();

        const eof = pp.preprocess(src) catch |err| log.fatal(err, "Occured when preprocessing C source", .{});
        pp.addToken(eof) catch |err| log.fatal(err, "Occured when adding EOF token", .{});

        var c_tree = pp.parse() catch |err| log.lua.err(vm, err, "Occured when parsing C into an AST", .{});
        defer c_tree.deinit();

        if (comp.diagnostics.errors != 0) log.lua.err(vm, error.CdefCompilationFailed, "aro can't parse cdef sources", .{ .messages = comp.diagnostics.output.to_list.messages.items });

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
                else => continue, // TODO: list here: empty_decl, static_assert, forward decls, etc. or return an error
            }

            ct = self.gpa.create(CType) catch |err| log.fatal(err, "Occured when creating pointer CType for cdef", .{});
            ct.init(self.gpa, qt, &comp) catch |err| log.fatal(err, "Occured when translating qualtype", .{ .name = c_tree.tokSlice(name_tok) });
            name = self.gpa.dupe(u8, c_tree.tokSlice(name_tok)) catch |err| log.fatal(err, "Occured when allocating CType name", .{});

            if (self.index.getPtr(ns).?.defs.contains(name)) log.lua.err(vm, error.FfiCdefDefinitionsAlreadyExists, "You can't redefined a definition", .{ .namespace = ns, .key = name });

            self.index.getPtr(ns).?.defs.put(name, ct) catch |err| log.fatal(err, "Occured when adding CType definition", .{ .namespace = ns, .key = name });
        }
        self.index.getPtr(ns).?.cdef_sources.appendSlice(self.gpa, owned) catch |err| log.fatal(err, "Occured when concatenating definitions", .{ .namespace = ns, .key = name });

        return 0;
    }

    pub fn load(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        const PATH = 2;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiLoadNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", @src());

        var path: ?[:0]const u8 = null;
        const has_path = vm.getTop() >= PATH;
        if (has_path and (vm.typeOf(PATH) != .nil)) {
            if (vm.typeOf(PATH) != .string) log.lua.err(vm, error.FfiLoadPathExpectedStringOrNil, "Path argument should be a string or nil from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(PATH) });
            path = vm.toString(PATH) catch |err| log.fatal(err, "Occured when reading path argument from main Lua VM stack", @src());
        }

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiLoadUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        self.index.getPtr(ns).?.dynlib = if ((path != null) and (path.?.len > 0)) .{
            .named = std.DynLib.open(path.?) catch |err| switch (err) {
                // TODO: use log.err here for some error cases
                else => log.fatal(err, "Occured when opening dynamic library", .{ .path = path }),
            },
        } else .{
            .default = std.c.dlopen(null, .{ .LAZY = true }) orelse log.lua.err(vm, error.FfiLoadDlOpenNullFailed, "dlopen(null) failed", .{}),
        };

        return 0;
    }

    pub fn namespace(self: *@This(), vm: *zlua.Lua) i32 {
        const NAMESPACE = 1;
        if (vm.typeOf(NAMESPACE) != .string) log.lua.err(vm, error.FfiNamespaceNamespaceExpectedString, "Namespace argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAMESPACE) });
        const ns = vm.toString(NAMESPACE) catch |err| log.fatal(err, "Occured when reading namespace argument from main Lua VM stack", @src());

        const duped = self.gpa.dupe(u8, ns) catch |err| log.fatal(err, "Occured when duping namespace key", .{});

        if (self.index.contains(ns)) log.lua.err(vm, error.FfiNamespaceNamespaceAlreadyExist, "This namespace is already used", .{ .key = ns });

        self.index.put(duped, undefined) catch |err| log.fatal(err, "Occured when adding namespace", .{});
        self.index.getPtr(ns).?.init(self.gpa);

        return 0;
    }

    pub fn cnamespaceIndex(self: @This(), vm: *zlua.Lua) i32 {
        const NAMESPACE_TABLE = 1;
        const NAME = 2;
        if (vm.typeOf(NAMESPACE_TABLE) != .table) log.lua.err(vm, error.FfiCNamespaceIndexNamespaceTableExpectedTable, "Namespace table argument should be a table from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAMESPACE_TABLE) });
        if (vm.typeOf(NAME) != .string) log.lua.err(vm, error.FfiCNamespaceIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAME) });
        const name = vm.toString(NAME) catch |err| log.fatal(err, "Occured when reading name argument from main Lua VM stack", @src());

        const TOP_OF_STACK = -1;
        _ = vm.getField(NAMESPACE_TABLE, "__name");
        if (vm.typeOf(TOP_OF_STACK) != .string) log.lua.err(vm, error.FfiCNamespaceIndexMissingName, "cnamespace table is missing its __name field", .{});
        const ns = vm.toString(TOP_OF_STACK) catch |err| log.fatal(err, "Occured when reading __name from cnamespace table", .{});
        vm.pop(1);

        if (!self.index.contains(ns)) log.lua.err(vm, error.FfiCnamespaceIndexUnknownNamespace, "This namespace does not exist", .{ .key = ns });

        const ns_ptr = self.index.getPtr(ns).?;
        const ct = ns_ptr.defs.get(name) orelse log.lua.err(vm, error.FfiCNamespaceIndexMissingDefinition, "Missing definition for symbol", .{ .namespace = ns, .symbol = name });

        if (ct.inner != .func) {
            ct.push(vm);
            return 1;
        }

        if (ns_ptr.dynlib == null) log.lua.err(vm, error.FfiCnamespaceIndexUnloadedLibrary, "You must load a dynamic library before using it", .{ .key = ns });

        const ptr = switch (ns_ptr.dynlib.?) {
            .named => |*n| n.lookup(*const anyopaque, name),
            .default => |d| std.c.dlsym(d, name.ptr),
        };

        var cd: CData = undefined;
        cd.init(ct, ptr orelse log.lua.err(vm, error.FfiCNamespaceIndexSymbolNotFound, "Symbol not found", .{ .namespace = ns, .symbol = name }));
        cd.push(vm);
        return 1;
    }

    pub fn indexIndex(self: @This(), vm: *zlua.Lua) i32 {
        const INDEX = 1;
        const NAME = 2;
        // TODO: check this is an Index object here
        if (vm.typeOf(INDEX) != .table) log.lua.err(vm, error.FfiIndexIndexIndexExpectedTable, "Index argument should be a table from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(INDEX) });
        if (vm.typeOf(NAME) != .string) log.lua.err(vm, error.FfiIndexIndexNameExpectedString, "Name argument should be a string from main Lua VM stack", .{ .src = @src(), .lua_type = vm.typeOf(NAME) });
        const name = vm.toString(NAME) catch |err| log.fatal(err, "Occured when reading name argument from main Lua VM stack", @src());

        if (!self.index.contains(name)) log.lua.err(vm, error.FfiIndexIndexUnknownNamespace, "This namespace does not exist", .{ .key = name });

        const TOP_OF_STACK = -1;
        const FFI_CNAMESPACETABLE_INSTANCE_NPOS = -2;
        const FFITABLE_NPOS = -2;
        vm.newTable();
        _ = vm.pushString(name);
        vm.setField(FFI_CNAMESPACETABLE_INSTANCE_NPOS, "__name");

        _ = vm.getGlobal("ffi");
        _ = vm.getField(TOP_OF_STACK, "CNamespace");
        vm.remove(FFITABLE_NPOS);
        vm.setMetatable(FFI_CNAMESPACETABLE_INSTANCE_NPOS);

        return 1;
    }

    pub fn cdataCall(self: @This(), vm: *zlua.Lua) i32 {
        const CDATA = 1;

        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataCallCdataExpectedCData, "cdata __call expected userdata", .{ .src = @src(), .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata", .{});

        const func: CType.Func, const fn_ptr: *const fn () callconv(.c) void = switch (cd.ctype.inner) {
            .func => .{ cd.ctype.inner.func, @ptrCast(cd.value) },
            .pointer => |p| blk: {
                if (p.item.inner != .func) log.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{});
                const stored = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                if (stored == null) log.lua.err(vm, error.FfiCdataCallNullFunction, "null function pointer", .{});
                break :blk .{ p.item.inner.func, @ptrCast(stored.?) };
            },
            else => log.lua.err(vm, error.FfiCdataCallNotAFunction, "Attempt to call a non-function cdata", .{}),
        };

        const fixed = func.params.len;
        const got: usize = @intCast(vm.getTop() - 1);

        if (func.is_variadic) {
            if (got < fixed) log.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got });
        } else {
            if (got != fixed) log.lua.err(vm, error.FfiCdataCallWrongNumberOfArguments, "Wrong number of arguments", .{ .expected = fixed, .got = got });
        }

        var tmp_arena_instance = std.heap.ArenaAllocator.init(self.gpa);
        defer tmp_arena_instance.deinit();
        const tmp_arena = tmp_arena_instance.allocator();

        var arg_types: std.ArrayList(?*c.ffi_type) = .empty;
        defer arg_types.deinit(self.gpa);
        var arg_values: std.ArrayList(?*anyopaque) = .empty;
        defer arg_values.deinit(self.gpa);
        for (0..func.params.len) |i| {
            arg_types.append(self.gpa, func.params[i].type.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for parameter", .{})) catch |err| log.fatal(err, "Occured when adding ffi_type for parameter", .{});
            const lua_index: i32 = @intCast(i + 2);
            arg_values.append(self.gpa, cFromLua(tmp_arena, vm, lua_index, func.params[i].type) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) catch |err| log.fatal(err, "Occured when adding value for parameter", .{});
        }

        if (func.is_variadic) {
            for (fixed..got) |i| {
                const lua_index: i32 = @intCast(i + 2);
                const vararg_type, const vararg_value = inferVarargTypeAndValue(tmp_arena, vm, lua_index) catch |err| log.lua.err(vm, err, "Occured when inferring variadic argyment type and value", .{});
                arg_types.append(self.gpa, vararg_type) catch |err| log.fatal(err, "Occured when adding ffi_type for variadic argument", .{});
                arg_values.append(self.gpa, vararg_value) catch |err| log.fatal(err, "Occured when adding value for variadic argument", .{});
            }
        }

        const ret_type = func.return_type.getFfiType() catch |err| log.fatal(err, "Occured when getting ffi_type for return type", .{});

        var cif: c.ffi_cif = undefined;
        const status = if (func.is_variadic)
            c.ffi_prep_cif_var(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), @intCast(got), ret_type, if (got > 0) @ptrCast(arg_types.items) else null)
        else
            c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(fixed), ret_type, if (fixed > 0) @ptrCast(arg_types.items) else null);
        if (status != c.FFI_OK) log.lua.err(vm, error.CdataCallFfiPrepCifFailed, "ffi_prep_cif failed", .{ .status = status });

        const ret_size = func.return_type.sizeOf();
        const ret_align = func.return_type.alignOf();
        // This is owned by the user so this is garbage collected
        const ret_ptr: ?*anyopaque = if (func.return_type.inner == .void)
            null
        else blk: {
            const alloc_size = if (ret_size == 0) 1 else ret_size;
            const bytes = allocAligned(self.arena, ret_align, alloc_size) catch |err| log.fatal(err, "Occured when allocating return storage", .{});
            @memset(bytes, 0);
            break :blk @ptrCast(bytes.ptr);
        };

        c.ffi_call(&cif, fn_ptr, ret_ptr, if (got > 0) @ptrCast(arg_values.items) else null);

        if (func.return_type.inner == .void) return 0;

        var ret_cd: CData = undefined;
        ret_cd.init(func.return_type, ret_ptr.?);
        ret_cd.push(vm);
        return 1;
    }

    fn cdataItem(self: @This(), vm: *zlua.Lua, cd: *const CData, index: i64) CData {
        _ = self;
        const item_ct: *CType = switch (cd.ctype.inner) {
            .array => |a| a.item,
            .vector => |v| v.item,
            .pointer => |p| p.item,
            else => log.lua.err(vm, error.FfiCdataItemNotIndexable, "cdata is not an array, vector or pointer", .{ .type = @tagName(cd.ctype.inner) }),
        };

        if (index < 0) log.lua.err(vm, error.FfiCdataItemIndexNegative, "negative cdata index", .{ .index = index });

        switch (cd.ctype.inner) {
            .array => |a| if (a.len != 0 and @as(u64, @intCast(index)) >= a.len) log.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = a.len }),
            .vector => |v| if (@as(u64, @intCast(index)) >= v.len) log.lua.err(vm, error.FfiCdataItemOutOfBounds, "cdata index out of bounds", .{ .index = index, .len = v.len }),
            else => {},
        }

        const item_size = item_ct.sizeOf();
        if (item_size == 0) log.lua.err(vm, error.FfiCdataItemZeroSize, "cannot index zero-sized element type", .{});

        const base: [*]u8 = switch (cd.ctype.inner) {
            .array, .vector => @ptrCast(@constCast(cd.value)),
            .pointer => blk: {
                const ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                if (ptr == null) log.lua.err(vm, error.FfiCdataItemNullPointer, "cannot index a null pointer", .{});
                break :blk @ptrCast(@constCast(ptr.?));
            },
            else => unreachable,
        };
        const offset = @as(usize, @intCast(index)) * item_size;
        return .{ .value = @ptrCast(base + offset), .ctype = item_ct };
    }

    fn cdataField(self: @This(), vm: *zlua.Lua, cd: *const CData, name: []const u8) CData {
        _ = self;

        var record: CType.Record = undefined;
        var base: [*]u8 = undefined;

        switch (cd.ctype.inner) {
            .@"struct", .@"union" => |r| {
                record = r;
                base = @ptrCast(@constCast(cd.value));
            },
            .pointer => |p| switch (p.item.inner) {
                .@"struct", .@"union" => |r| {
                    record = r;
                    const ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                    if (ptr == null) log.lua.err(vm, error.FfiCdataFieldNullPointer, "cannot access field through a null pointer", .{});
                    base = @ptrCast(@constCast(ptr.?));
                },
                else => log.lua.err(vm, error.FfiCdataFieldNotRecord, "cdata field access only on struct/union", .{ .type = @tagName(cd.ctype.inner) }),
            },
            else => log.lua.err(vm, error.FfiCdataFieldNotRecord, "cdata field access only on struct/union", .{ .type = @tagName(cd.ctype.inner) }),
        }

        const field = for (record.fields) |f| {
            if (std.mem.eql(u8, f.name, name)) break f;
        } else log.lua.err(vm, error.FfiCdataFieldNotFound, "unknown field on cdata", .{ .name = name });

        return .{ .value = @ptrCast(base + field.offset), .ctype = field.type };
    }

    pub fn cdataIndex(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const KEY = 2;
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataIndexCdataExpectedCData, "cdata __index expected userdata", .{ .src = @src(), .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for __index", .{});

        const child = switch (vm.typeOf(KEY)) {
            .number => blk: {
                const index = vm.toInteger(KEY) catch |err| log.fatal(err, "Occured when reading cdata index", .{});
                break :blk singleton.cdataItem(vm, cd, index);
            },
            .string => blk: {
                const name = vm.toString(KEY) catch |err| log.fatal(err, "Occured when reading field name", .{});
                break :blk singleton.cdataField(vm, cd, name);
            },
            else => log.lua.err(vm, error.FfiCdataIndexKeyExpectedNumberOrString, "cdata __index key must be integer or string", .{ .src = @src(), .lua_type = vm.typeOf(KEY) }),
        };

        child.push(vm);
        return 1;
    }

    pub fn cdataNewIndex(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const KEY = 2;
        const VALUE = 3;

        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiCdataNewIndexCdataExpectedCData, "cdata __newindex expected userdata", .{ .src = @src(), .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for __newindex", .{});

        const child = switch (vm.typeOf(KEY)) {
            .number => blk: {
                const index = vm.toInteger(KEY) catch |err| log.fatal(err, "Occured when reading cdata index for __newindex", .{});
                break :blk singleton.cdataItem(vm, cd, index);
            },
            .string => blk: {
                const name = vm.toString(KEY) catch |err| log.fatal(err, "Occured when reading field name for __newindex", .{});
                break :blk singleton.cdataField(vm, cd, name);
            },
            else => log.lua.err(vm, error.FfiCdataNewIndexKeyExpectedNumberOrString, "cdata __newindex key must be integer or string", .{ .src = @src(), .lua_type = vm.typeOf(KEY) }),
        };

        child.set(vm, VALUE);
        return 0;
    }

    fn readCDataAsI64(vm: *zlua.Lua, cd: *CData) i64 {
        const ptr: [*]const u8 = @ptrCast(cd.value);
        const int_ty: aro.TypeStore.Type.Int = switch (cd.ctype.inner) {
            .int => |i| i,
            .@"enum" => |e| e.tag.inner.int,
            .bool => return if (ptr[0] != 0) 1 else 0,
            else => log.lua.err(vm, error.FfiCdataAddNotPointer, "scalar arithmetic expected integer/enum cdata", .{}),
        };
        return switch (int_ty) {
            .char, .schar => @as(i64, @as(*const i8, @ptrCast(@alignCast(ptr))).*),
            .uchar => @as(i64, @as(*const u8, @ptrCast(ptr)).*),
            .short => @as(i64, @as(*const i16, @ptrCast(@alignCast(ptr))).*),
            .ushort => @as(i64, @as(*const u16, @ptrCast(@alignCast(ptr))).*),
            .int => @as(i64, @as(*const i32, @ptrCast(@alignCast(ptr))).*),
            .uint => @as(i64, @as(*const u32, @ptrCast(@alignCast(ptr))).*),
            .long => @as(i64, @as(*const c_long, @ptrCast(@alignCast(ptr))).*),
            .ulong => @as(i64, @intCast(@as(*const c_ulong, @ptrCast(@alignCast(ptr))).*)),
            .long_long => @as(*const i64, @ptrCast(@alignCast(ptr))).*,
            .ulong_long => @as(i64, @bitCast(@as(*const u64, @ptrCast(@alignCast(ptr))).*)),
            else => log.lua.err(vm, error.FfiCdataAddNotPointer, "unsupported integer type for scalar arithmetic", .{}),
        };
    }

    fn readOperandAsI64(vm: *zlua.Lua, index: i32, cd: ?*CData) i64 {
        if (cd) |cd_c| return readCDataAsI64(vm, cd_c);
        if (vm.typeOf(index) == .number) return vm.toInteger(index) catch |err| log.fatal(err, "Occured when reading number for __add / __sub", .{});
        log.lua.err(vm, error.FfiCdataAddNoNumberInvolved, "Occured when reading number for __add / __sub", .{});
    }

    fn readOperandAsF64(vm: *zlua.Lua, index: i32, cd: ?*CData) f64 {
        if (cd) |cd_c| {
            const ptr: [*]const u8 = @ptrCast(cd_c.value);
            return switch (cd_c.ctype.inner) {
                .float => |f| switch (f) {
                    .float => @floatCast(@as(*const f32, @ptrCast(@alignCast(ptr))).*),
                    .double => @as(*const f64, @ptrCast(@alignCast(ptr))).*,
                    .long_double => @floatCast(@as(*const c_longdouble, @ptrCast(@alignCast(ptr))).*),
                    else => log.lua.err(vm, error.FfiCdataAddNotPointer, "unsupported float type for scalar arithmetic", .{}),
                },
                .int, .@"enum", .bool => @floatFromInt(readCDataAsI64(vm, cd_c)),
                else => log.lua.err(vm, error.FfiCdataAddNotPointer, "scalar float arithmetic expected numeric cdata", .{}),
            };
        }
        if (vm.typeOf(index) == .number) return vm.toNumber(index) catch |err| log.fatal(err, "Occured when reading number for __add / __sub", .{});
        log.lua.err(vm, error.FfiCdataAddNoNumberInvolved, "Occured when reading number for __add / __sub", .{});
    }

    // TODO: why ?
    fn isLikelyFloat(vm: *zlua.Lua, index: i32) bool {
        // Optional heuristic; integer path is fine if this is always false.
        _ = vm;
        _ = index;
        return false;
    }

    fn pushScalarIntResult(self: @This(), vm: *zlua.Lua, result_ct: *CType, value: i64) i32 {
        const ct_owned = result_ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning CType for scalar __add / __sub", .{});
        const size = ct_owned.sizeOf();
        if (size == 0) log.lua.err(vm, error.FfiCdataAddZeroSize, "zero-sized scalar result", .{});

        const storage = self.arena.alloc(u8, size) catch |err| log.fatal(err, "Occured when allocating scalar result storage", .{});
        @memset(storage, 0);

        const int_ty: aro.TypeStore.Type.Int = switch (ct_owned.inner) {
            .int => |i| i,
            .@"enum" => |e| e.tag.inner.int,
            .bool => {
                storage[0] = if (value != 0) 1 else 0;
                var result: CData = undefined;
                result.init(ct_owned, storage.ptr);
                result.push(vm);
                return 1;
            },
            else => log.lua.err(vm, error.FfiCdataAddNotPointer, "scalar int result type must be int/enum/bool", .{}),
        };
        const bits: u64 = @bitCast(value);
        switch (int_ty) {
            .char, .schar => @as(*i8, @ptrCast(@alignCast(storage.ptr))).* = @truncate(value),
            .uchar => @as(*u8, @ptrCast(storage.ptr)).* = @truncate(bits),
            .short => @as(*i16, @ptrCast(@alignCast(storage.ptr))).* = @truncate(value),
            .ushort => @as(*u16, @ptrCast(@alignCast(storage.ptr))).* = @truncate(bits),
            .int => @as(*i32, @ptrCast(@alignCast(storage.ptr))).* = @truncate(value),
            .uint => @as(*u32, @ptrCast(@alignCast(storage.ptr))).* = @truncate(bits),
            .long => @as(*c_long, @ptrCast(@alignCast(storage.ptr))).* = @truncate(value),
            .ulong => @as(*c_ulong, @ptrCast(@alignCast(storage.ptr))).* = @truncate(bits),
            .long_long => @as(*i64, @ptrCast(@alignCast(storage.ptr))).* = value,
            .ulong_long => @as(*u64, @ptrCast(@alignCast(storage.ptr))).* = bits,
            else => log.lua.err(vm, error.FfiCdataAddNotPointer, "unsupported integer result type", .{}),
        }

        var result: CData = undefined;
        result.init(ct_owned, storage.ptr);
        result.push(vm);
        return 1;
    }

    fn pushScalarFloatResult(self: @This(), vm: *zlua.Lua, result_ct: *CType, value: f64) i32 {
        const ct_owned = result_ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning CType for scalar float __add / __sub", .{});
        const size = ct_owned.sizeOf();
        const storage = self.arena.alloc(u8, size) catch |err| log.fatal(err, "Occured when allocating float result storage", .{});

        switch (ct_owned.inner) {
            .float => |f| switch (f) {
                .float => @as(*f32, @ptrCast(@alignCast(storage.ptr))).* = @floatCast(value),
                .double => @as(*f64, @ptrCast(@alignCast(storage.ptr))).* = value,
                .long_double => @as(*c_longdouble, @ptrCast(@alignCast(storage.ptr))).* = @floatCast(value),
                else => log.lua.err(vm, error.FfiCdataAddNotPointer, "unsupported float result type", .{}),
            },
            else => if (size == 8) {
                @as(*f64, @ptrCast(@alignCast(storage.ptr))).* = value;
            } else log.lua.err(vm, error.FfiCdataAddNotPointer, "float arithmetic result type mismatch", .{}),
        }

        var result: CData = undefined;
        result.init(ct_owned, storage.ptr);
        result.push(vm);
        return 1;
    }

    fn cdataAdd(self: @This(), vm: *zlua.Lua, offset_sign: isize) i32 {
        const l = 1;
        const r = 2;

        const l_is_cd = CData.is(vm, l);
        const r_is_cd = CData.is(vm, r);
        if (!l_is_cd and !r_is_cd) log.fatal(error.FfiCdataAddNoCdataInvolved, "Occured when getting CData userdata for __add / __sub", .{});

        const l_cd = if (l_is_cd) vm.toUserdata(CData, l) catch |err| log.fatal(err, "Occured when getting CData userdata for __add / __sub", .{}) else null;
        const r_cd = if (r_is_cd) vm.toUserdata(CData, r) catch |err| log.fatal(err, "Occured when getting CData userdata for __add / __sub", .{}) else null;

        const l_is_ptr = if (l_cd) |cd| switch (cd.ctype.inner) {
            .array, .pointer => true,
            else => false,
        } else false;
        const r_is_ptr = if (r_cd) |cd| switch (cd.ctype.inner) {
            .array, .pointer => true,
            else => false,
        } else false;

        // Pointer / array arithmetic
        if (l_is_ptr or r_is_ptr) {
            if (l_is_ptr and r_is_ptr) log.lua.err(vm, error.FfiCdataAddNotPointer, "pointer arithmetic cannot add two pointers", .{});
            const cd = if (l_is_ptr) l_cd.? else r_cd.?;
            const n: i64 = blk: {
                if (l_is_ptr) {
                    if (vm.typeOf(r) == .number) break :blk vm.toInteger(r) catch |err| log.fatal(err, "Occured when reading number for __add / __sub", .{});
                    if (r_cd) |other| break :blk readCDataAsI64(vm, other);
                } else {
                    if (vm.typeOf(l) == .number) break :blk vm.toInteger(l) catch |err| log.fatal(err, "Occured when reading number for __add / __sub", .{});
                    if (l_cd) |other| break :blk readCDataAsI64(vm, other);
                }
                log.lua.err(vm, error.FfiCdataAddNoNumberInvolved, "Occured when reading number for __add / __sub", .{});
            };

            const item_ct: *CType = switch (cd.ctype.inner) {
                .array => |arr| arr.item,
                .pointer => |p| p.item,
                else => unreachable,
            };

            const item_size = item_ct.sizeOf();
            if (item_size == 0) log.lua.err(vm, error.FfiCdataAddZeroSize, "no pointer arithmetic on array/pointer with zero size element", .{});

            const byte_off: isize = offset_sign * @as(isize, @intCast(n)) * @as(isize, @intCast(item_size));
            const base: [*]u8 = switch (cd.ctype.inner) {
                .array => @ptrCast(@constCast(cd.value)),
                .pointer => blk: {
                    const ptr = @as(*const ?*anyopaque, @ptrCast(@alignCast(cd.value))).*;
                    if (ptr == null) log.lua.err(vm, error.FfiCdataAddNullPointer, "pointer arithmetic on null pointer", .{});
                    break :blk @ptrCast(@constCast(ptr.?));
                },
                else => unreachable,
            };
            const new_ptr: [*]u8 = if (byte_off >= 0) base + @as(usize, @intCast(byte_off)) else base - @as(usize, @intCast(-byte_off));

            const item_ct_owned = item_ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning element CType for __add / __sub", .{});
            const ptr_ct = self.arena.create(CType) catch |err| log.fatal(err, "Occured when creating pointer CType for __add / __sub", .{});
            ptr_ct.* = .{
                .gpa = self.arena,
                .inner = .{
                    .pointer = .{
                        .item = item_ct_owned,
                        .attr = .{ .is_const = false, .is_volatile = false },
                    },
                },
                .ffi_type = null,
            };

            const ptr_storage = self.arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating pointer storage for __add / __sub", .{});
            ptr_storage.* = new_ptr;

            var result: CData = undefined;
            result.init(ptr_ct, @ptrCast(ptr_storage));
            result.push(vm);
            return 1;
        }

        const result_ct: *CType = if (l_cd) |cd| cd.ctype else r_cd.?.ctype;

        const l_is_float = if (l_cd) |cd| cd.ctype.inner == .float else false;
        const r_is_float = if (r_cd) |cd| cd.ctype.inner == .float else false;
        const result_is_float = result_ct.inner == .float or l_is_float or r_is_float or
            (vm.typeOf(l) == .number and !l_is_cd and isLikelyFloat(vm, l)) or
            (vm.typeOf(r) == .number and !r_is_cd and isLikelyFloat(vm, r));

        if (result_is_float or result_ct.inner == .float) {
            const lv: f64 = readOperandAsF64(vm, l, l_cd);
            const rv: f64 = readOperandAsF64(vm, r, r_cd);
            const out: f64 = if (offset_sign >= 0) lv + rv else lv - rv;
            return self.pushScalarFloatResult(vm, result_ct, out);
        }

        const lv: i64 = readOperandAsI64(vm, l, l_cd);
        const rv: i64 = readOperandAsI64(vm, r, r_cd);
        const out: i64 = if (offset_sign >= 0) lv +% rv else lv -% rv;
        return self.pushScalarIntResult(vm, result_ct, out);
    }

    fn cdataCompare(self: @This(), vm: *zlua.Lua, op: enum { lt, le, eq }) i32 {
        _ = self;
        const l = 1;
        const r = 2;
        const l_is_cd = CData.is(vm, l);
        const r_is_cd = CData.is(vm, r);
        if (!l_is_cd and !r_is_cd) log.fatal(error.FfiCdataCompareNoCdataInvolved, "Occured when getting CData userdata for __eq / __lt / __le", .{});

        const l_cd = if (l_is_cd) vm.toUserdata(CData, l) catch |err| log.fatal(err, "Occured when getting CData userdata for __eq / __lt / __le", .{}) else null;
        const r_cd = if (r_is_cd) vm.toUserdata(CData, r) catch |err| log.fatal(err, "Occured when getting CData userdata for __eq / __lt / __le", .{}) else null;
        const result_ct: *CType = if (l_cd) |cd| cd.ctype else r_cd.?.ctype;

        const l_is_float = if (l_cd) |cd| cd.ctype.inner == .float else false;
        const r_is_float = if (r_cd) |cd| cd.ctype.inner == .float else false;
        const result_is_float = result_ct.inner == .float or l_is_float or r_is_float or
            (vm.typeOf(l) == .number and !l_is_cd and isLikelyFloat(vm, l)) or
            (vm.typeOf(r) == .number and !r_is_cd and isLikelyFloat(vm, r));

        if (result_is_float or result_ct.inner == .float) {
            const lv: f64 = readOperandAsF64(vm, l, l_cd);
            const rv: f64 = readOperandAsF64(vm, r, r_cd);
            const result: bool = switch (op) {
                .lt => lv < rv,
                .le => lv <= rv,
                .eq => lv == rv,
            };
            vm.pushBoolean(result);
            return 1;
        }

        const lv: i64 = readOperandAsI64(vm, l, l_cd);
        const rv: i64 = readOperandAsI64(vm, r, r_cd);
        const result: bool = switch (op) {
            .lt => lv < rv,
            .le => lv <= rv,
            .eq => lv == rv,
        };
        vm.pushBoolean(result);
        return 1;
    }

    fn createCallback(self: @This(), vm: *zlua.Lua, func_ct: *CType, lua_fn_index: i32) !*Callback {
        const func = func_ct.inner.func;

        if (func.is_variadic) log.lua.err(vm, error.FfiCallbackVariadicUnsupported, "callbacks with a variadic C signature are not supported", .{});

        vm.pushValue(lua_fn_index);
        const r = vm.ref(zlua.registry_index); // luaL_ref
        if (r == zlua.ref_nil or r == zlua.no_ref) log.lua.err(vm, error.FfiCallbackRefFailed, "failed to ref Lua callback", .{});

        const arg_ffi = try self.arena.alloc(?*c.ffi_type, func.params.len);
        for (func.params, 0..) |p, i| arg_ffi[i] = p.type.getFfiType() catch |err| log.fatal(err, "callback param ffi_type", .{});
        const ret_ffi = func.return_type.getFfiType() catch |err| log.fatal(err, "callback return ffi_type", .{});

        var cif: c.ffi_cif = undefined;
        const st = c.ffi_prep_cif(&cif, c.FFI_DEFAULT_ABI, @intCast(func.params.len), ret_ffi, if (func.params.len > 0) @ptrCast(arg_ffi.ptr) else null);
        if (st != c.FFI_OK) log.lua.err(vm, error.FfiCallbackPrepCif, "ffi_prep_cif failed", .{ .status = st });

        var code: ?*anyopaque = null;
        const closure_mem = c.ffi_closure_alloc(@sizeOf(c.ffi_closure), &code);
        if (closure_mem == null or code == null) log.lua.err(vm, error.FfiCallbackAlloc, "ffi_closure_alloc failed", .{});

        const cb = try self.arena.create(Callback);
        cb.* = .{
            .cif = cif,
            .arg_ffi_types = arg_ffi,
            .closure = @ptrCast(@alignCast(closure_mem)),
            .code = code.?,
            .func_ct = try func_ct.clone(self.arena),
            .lua_ref = r,
            .vm = vm,
        };

        const pst = c.ffi_prep_closure_loc(cb.closure, &cb.cif, callLuaCallback, cb, cb.code);
        if (pst != c.FFI_OK) log.lua.err(vm, error.FfiCallbackPrepClosure, "ffi_prep_closure_loc failed", .{ .status = pst });

        return cb;
    }

    pub fn cast(self: @This(), vm: *zlua.Lua) i32 {
        const CTYPE = 1;
        const INIT = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiCastMissingArgs, "cast expects a CType and an initializer", .{});
        if (!CType.is(vm, CTYPE)) log.lua.err(vm, error.FfiCastCtypeExpectedCType, "cast first argument should be a CType userdata", .{ .src = @src(), .lua_type = vm.typeOf(CTYPE) });

        const ct = vm.toUserdata(CType, CTYPE) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.cast", .{});

        if (vm.typeOf(INIT) == .function) {
            const func_ct = switch (ct.inner) {
                .func => ct,
                .pointer => |p| if (p.item.inner == .func) p.item else null,
                else => null,
            } orelse log.lua.err(vm, error.FfiCastNotFunctionType, "cast of Lua function requires a function or function-pointer type", .{});

            const cb = self.createCallback(vm, func_ct, INIT) catch |err| log.fatal(err, "failed to create FFI callback", .{});

            const owned_ct = ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning CType for ffi.cast", .{});
            var cd: CData = undefined;
            if (ct.inner == .pointer) {
                const ptr_storage = self.arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating memory for function case into ffi.cast", .{});
                ptr_storage.* = cb.code;
                cd.init(owned_ct, @ptrCast(ptr_storage));
            } else {
                cd.init(owned_ct, cb.code);
            }
            cd.push(vm);
            return 1;
        }

        const alignment = ct.alignOf();
        const size = ct.sizeOf();
        if (size == 0) log.lua.err(vm, error.FfiCastZeroSize, "cannot cast to type with zero size", .{});

        const mem = allocAligned(self.arena, alignment, size) catch |err| log.fatal(err, "Occured when allocating memory for ffi.cast", .{});
        @memset(mem, 0);

        // Special-case common cast sources for pointer / integer reinterpretation.
        switch (vm.typeOf(INIT)) {
            .number => {
                const n = vm.toInteger(INIT) catch |err| log.fatal(err, "Occured when reading number for ffi.cast", .{});
                if (size >= 8) {
                    std.mem.writeInt(i64, mem[0..8], n, .native);
                } else if (size >= 4) {
                    std.mem.writeInt(i32, mem[0..4], @truncate(n), .native);
                } else if (size >= 2) {
                    std.mem.writeInt(i16, mem[0..2], @truncate(n), .native);
                } else mem[0] = @as(u8, @truncate(@as(u64, @bitCast(n))));
            },
            .userdata => if (vm.toUserdata(CData, INIT) catch null) |src_cd| {
                if (ct.inner == .pointer or ct.inner == .null) {
                    const p = switch (src_cd.ctype.inner) {
                        .pointer, .null, .func => @as(*const ?*anyopaque, @ptrCast(@alignCast(src_cd.value))).*,
                        .array, .vector, .@"struct", .@"union" => @as(*anyopaque, @ptrCast(@constCast(src_cd.value))),
                        .int, .float, .bool, .@"enum" => @as(*anyopaque, @ptrCast(@constCast(src_cd.value))),
                        else => null,
                    };
                    @as(*?*anyopaque, @ptrCast(@alignCast(mem.ptr))).* = p;
                } else {
                    const src_size = src_cd.ctype.sizeOf();
                    const copy_len = @min(size, src_size);
                    const src_bytes: [*]const u8 = @ptrCast(src_cd.value);
                    @memcpy(mem[0..copy_len], src_bytes[0..copy_len]);
                }
                // This is owned by the user so this is garbage collected
            } else if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
            // This is owned by the user so this is garbage collected
            else => if (cFromLua(self.arena, vm, INIT, ct) catch |err| log.fatal(err, "Occured when converting Lua value into C", .{})) |p| {
                const src_bytes: [*]const u8 = @ptrCast(p);
                @memcpy(mem[0..size], src_bytes[0..size]);
            },
        }

        const owned_ct = ct.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning CType for ffi.cast", .{});
        var cd: CData = undefined;
        cd.init(owned_ct, mem.ptr);
        cd.push(vm);
        return 1;
    }

    pub fn sizeof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiSizeofMissingArg, "sizeof expects a CType or CData argument", .{});

        const size: usize = switch (vm.typeOf(ARG)) {
            .userdata => blk: {
                if (CData.is(vm, ARG)) {
                    const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.sizeof", .{});
                    break :blk cd.ctype.sizeOf();
                } else if (CType.is(vm, ARG)) {
                    const ct = vm.toUserdata(CType, ARG) catch |err| log.fatal(err, "Occured when getting CType userdata for ffi.sizeof", .{});
                    break :blk ct.sizeOf();
                }
                log.lua.err(vm, error.FfiSizeofBadArg, "sizeof expects a CType or CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(ARG) });
            },
            else => log.lua.err(vm, error.FfiSizeofBadArg, "sizeof expects a CType or CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(ARG) }),
        };

        vm.pushInteger(@intCast(size));
        return 1;
    }

    pub fn typeof(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiTypeofMissingArg, "typeof expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiTypeofBadArg, "typeof expects a CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.typeof", .{});
        cd.ctype.push(vm);
        return 1;
    }

    pub fn unwrap(self: @This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiGetMissingArg, "get expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiGetBadArg, "get expects a CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.get", .{});
        cd.unwrap(self.arena, vm);
        return 1;
    }

    pub fn set(self: @This(), vm: *zlua.Lua) i32 {
        _ = self;
        const CDATA = 1;
        const VALUE = 2;
        if (vm.getTop() < 2) log.lua.err(vm, error.FfiSetMissingArgs, "set expects a CData and a value", .{});
        if (!CData.is(vm, CDATA)) log.lua.err(vm, error.FfiSetBadArg, "set first argument expects a CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(CDATA) });

        const cd = vm.toUserdata(CData, CDATA) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.set", .{});
        cd.set(vm, VALUE);
        return 0;
    }

    pub fn addressof(self: @This(), vm: *zlua.Lua) i32 {
        const ARG = 1;
        if (vm.getTop() < 1) log.lua.err(vm, error.FfiAddressofMissingArg, "addressof expects a CData argument", .{});
        if (!CData.is(vm, ARG)) log.lua.err(vm, error.FfiAddressofBadArg, "addressof expects a CData userdata", .{ .src = @src(), .lua_type = vm.typeOf(ARG) });

        const cd = vm.toUserdata(CData, ARG) catch |err| log.fatal(err, "Occured when getting CData userdata for ffi.addressof", .{});

        const pointee_src: *CType = switch (cd.ctype.inner) {
            .array => |a| a.item,
            else => cd.ctype,
        };
        const pointee = pointee_src.clone(self.arena) catch |err| log.fatal(err, "Occured when cloning pointee CType for ffi.addressof", .{});

        const ptr_ct = self.arena.create(CType) catch |err| log.fatal(err, "Occured when creating pointer CType for ffi.addressof", .{});
        ptr_ct.* = .{
            .gpa = self.arena,
            .inner = .{
                .pointer = .{
                    .item = pointee,
                    .attr = .{ .is_const = false, .is_volatile = false },
                },
            },
            .ffi_type = null,
        };

        const ptr_storage = self.arena.create(?*anyopaque) catch |err| log.fatal(err, "Occured when allocating pointer storage for ffi.addressof", .{});
        ptr_storage.* = @ptrCast(@constCast(cd.value));

        var result: CData = undefined;
        result.init(ptr_ct, @ptrCast(ptr_storage));
        result.push(vm);
        return 1;
    }
};
