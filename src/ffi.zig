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
//! This file is the package root.  Implementation is split under `src/ffi/`:
//! `errno`, `aro_util`, `types` (re-exports `CType` / `CData` and convert),
//! `CType`, `CData`, `namespace`, `core` (Ffi), `meta`, `storage`,
//! `ffi_cast`, `ffi_define`, `ffi_index`, and `ffi_value`.

const std = @import("std");
const zlua = @import("zlua");

const errno_mod = @import("ffi/errno.zig");
const core = @import("ffi/core.zig");
const types = @import("ffi/types.zig");

pub const errnoSave = errno_mod.errnoSave;
pub const errnoRestore = errno_mod.errnoRestore;
pub const errnoSnapshotFromLibc = errno_mod.errnoSnapshotFromLibc;
pub const errnoPublishSnapshot = errno_mod.errnoPublishSnapshot;
pub const allocAligned = errno_mod.allocAligned;

pub const CType = types.CType;
pub const CData = types.CData;
pub const Ffi = core.Ffi;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ) void {
    core.singleton.init(gpa, io, environ);
}

pub fn deinit() void {
    core.singleton.deinit();
}

pub fn setBuildGlobals(vm: *zlua.Lua) void {
    core.singleton.setBuildGlobals(vm);
}

pub fn setRunGlobals(vm: *zlua.Lua, run_wrong_context_fn: zlua.CFn) void {
    core.singleton.setRunGlobals(vm, run_wrong_context_fn);
}
