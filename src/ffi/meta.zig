//! Shared Lua metatable helpers for FFI userdata.

const zlua = @import("zlua");
const report = @import("report");

pub fn pushFfiTable(vm: *zlua.Lua) void {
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

pub fn userdataMetatableIs(vm: *zlua.Lua, index: i32, metatable_name: [:0]const u8) bool {
    vm.getMetatable(index) catch return false;
    pushFfiTable(vm);
    _ = vm.getField(-1, metatable_name);
    const ok = vm.typeOf(-1) == .table and vm.equalRaw(-1, -3);
    vm.pop(3);
    return ok;
}
