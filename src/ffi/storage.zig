//! Scratch storage for libffi scalar marshalling.

const c = @import("libffi");

pub const Storage = extern union {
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
