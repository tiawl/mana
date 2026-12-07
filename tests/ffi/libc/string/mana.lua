dofile("../../common.lua")

function build:testSuite()
  assert_eq(ffi.call(ffi.C.libc.atoi, cstr("42")), 42, "atoi")
  assert_eq(ffi.call(ffi.C.libc.atoi, cstr("  -17")), -17, "atoi leading space + sign")
  assert_eq(ffi.call(ffi.C.libc.atoi, cstr("0")), 0, "atoi zero")
  assert_eq(ffi.call(ffi.C.libc.atoi, cstr("not-a-number")), 0, "atoi garbage")
  assert_eq(ffi.call(ffi.C.libc.atoi, cstr("+99")), 99, "atoi plus sign")
  assert_eq(ffi.call(ffi.C.libc.atol, cstr("-123456")), -123456, "atol")
  assert_eq(ffi.call(ffi.C.libc.atoll, cstr("9223372036854775807")), 9223372036854775807, "atoll max")
  assert_near(ffi.call(ffi.C.libc.atof, cstr("3.14")), 3.14, 1e-9, "atof")
  assert_near(ffi.call(ffi.C.libc.atof, cstr("-1.5e2")), -150.0, 1e-9, "atof scientific")
  assert_eq(ffi.call(ffi.C.libc.atof, cstr("not-a-number")), 0.0, "atof garbage")
  assert_near(ffi.call(ffi.C.libc.atof, cstr("1e-3")), 0.001, 1e-12, "atof 1e-3")

  -- strtol / strtoul / strtoll / strtoull / strtod with endptr
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))

  local v = ffi.call(ffi.C.libc.strtol, cstr("  -42xyz"), ffi.address_of(endptr), i(10))
  assert_eq(v, -42, "strtol value")
  assert_eq(ffi.string_from_ptr(ffi.arr_index(endptr, 0)), "xyz", "strtol endptr")

  v = ffi.call(ffi.C.libc.strtol, cstr("ff"), ffi.address_of(endptr), i(16))
  assert_eq(v, 255, "strtol base 16")

  v = ffi.call(ffi.C.libc.strtoul, cstr("4294967295"), ffi.address_of(endptr), i(10))
  assert_eq(v, 4294967295, "strtoul max u32")

  v = ffi.call(ffi.C.libc.strtoll, cstr("-9223372036854775807"), ffi.address_of(endptr), i(10))
  assert_eq(v, -9223372036854775807, "strtoll min-ish")

  v = ffi.call(ffi.C.libc.strtoull, cstr("18446744073709551615"), ffi.address_of(endptr), i(10))
  -- may be returned as number or cdata depending on width; just ensure non-nil
  assert_true(v ~= nil, "strtoull max u64 non-nil")
  assert_eq(v, 18446744073709551615, "strtoull max u64")

  local dv = ffi.call(ffi.C.libc.strtod, cstr("  3.14159e0xyz"), ffi.address_of(endptr))
  assert_near(dv, 3.14159, 1e-9, "strtod value")
  assert_eq(ffi.string_from_ptr(ffi.arr_index(endptr, 0)), "xyz", "strtod endptr")

  local ptr = ffi.call(ffi.C.libc.malloc, sz(32))
  assert_true(ptr ~= nil, "malloc")
  ffi.call(ffi.C.libc.free, ptr)
end
