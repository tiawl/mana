dofile("../common.lua")

function build:testSuite()
  -- Array cdata does NOT auto-decay to a pointer. Callers must pass
  -- ffi.address_of(array) (or an explicit pointer cdata from ffi.ptr_cast).
  local buf = char_arr(32)          -- array cdata, not a pointer cdata

  -- 1. Write through strcpy via address_of
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("array-decay"))
  assert_eq(ffi.string_from_arr(buf), "array-decay", "array via address_of for strcpy dest")

  -- 2. Read back with strlen (const char*)
  assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.address_of(buf))), 11, "array via address_of for strlen")

  -- 3. Write with memcpy (void*)
  local src = char_arr(8)
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(src), cstr("memcpy!"))
  ffi.call(ffi.C.libc.memcpy, ffi.address_of(buf), ffi.address_of(src), sz(8))
  assert_eq(ffi.string_from_arr(buf), "memcpy!", "array via address_of for memcpy dest")

  -- 4. Explicit pointer cdata still works (regression)
  local p = ffi.ptr_cast(char_ptr_t, ffi.address_of(buf))
  ffi.call(ffi.C.libc.strcpy, p, cstr("via-ptr"))
  assert_eq(ffi.string_from_arr(buf), "via-ptr", "pointer cdata still works without decay")

  -- 5. NULL is still accepted
  ffi.call(ffi.C.libc.free, ffi.NULL)
  assert_true(true, "NULL still accepted as pointer")

  do
    assert_fails("FfiAddressofMissingArg", ffi.address_of)
    assert_fails("FfiAddressofBadArg", ffi.address_of, 123)
    assert_fails("FfiAddressofBadArg", ffi.address_of, int32_t)
    assert_fails("FfiAddressofBadArg", ffi.address_of, "x")
    assert_fails("FfiAddressofBadArg", ffi.address_of, true)
  end

  io.stderr:write("[ok] array requires address_of (no auto-decay)\n")
end
