//! Errno snapshot helpers and errno-preserving allocation for the mana FFI.
//!
//! mana is Linux-only.  The practical LuaJIT-like guarantee is that errno after
//! a foreign call remains observable, even if mana then allocates / converts
//! return values.  We do **not** wrap the Lua VM allocator (that path is too
//! hot); instead:
//!
//!   1. After every managed `ffi_call`, snapshot libc errno into the
//!      thread-local `last_errno` and re-publish it to libc after post-call
//!      cleanup (arena deinit, return cdata push, ...).
//!   2. Host ops that can clobber errno (`allocAligned`, callback body) still
//!      save/restore the live libc value so direct readers of
//!      `__errno_location()` (and `ffi.errno`) keep seeing the post-call
//!      value across mana-driven allocations.
//!   3. `mana.ffi.errno([n])` reads/writes `last_errno` and mirrors the value
//!      into libc so the two stay in sync.
//!
//! Pure Lua activity that never re-enters mana can still overwrite libc errno
//! via the stock frealloc path; that is the inherent limit of not being a
//! Lua fork.  Scripts that observe errno through `mana.ffi.errno` or that
//! re-enter mana before reading stay correct.

const std = @import("std");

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
pub fn errnoSnapshotFromLibc() void {
    last_errno = errnoSave();
}

// Write the mana snapshot back to libc (call after host cleanup that may
// have clobbered errno).
pub fn errnoPublishSnapshot() void {
    errnoRestore(last_errno);
}

pub fn allocAligned(allocator: std.mem.Allocator, alignment: std.mem.Alignment, size: usize) std.mem.Allocator.Error![]u8 {
    // Preserve the live libc errno across the allocation so a preceding C
    // call's status (or an explicit set via __errno_location / ffi.errno)
    // remains visible after mana creates cdata.
    const saved = errnoSave();
    defer errnoRestore(saved);

    if (size == 0) return try allocator.alloc(u8, 0);
    const ptr = allocator.rawAlloc(size, alignment, @returnAddress()) orelse return error.OutOfMemory;
    return ptr[0..size];
}

pub fn getLastErrno() c_int {
    return last_errno;
}

pub fn setLastErrno(v: c_int) void {
    last_errno = v;
    errnoRestore(v);
}

pub fn errnoLocation() *c_int {
    return errnoPtr();
}
