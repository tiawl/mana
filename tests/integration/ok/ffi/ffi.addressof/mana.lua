dofile("../common.lua")

function build:testSuite()
  -- Array cdata does NOT auto-decay to a pointer. Callers must pass
  -- ffi.addressof(array) (or an explicit pointer cdata from ffi.ptrcast).
  local buf = char_arr(32)          -- array cdata, not a pointer cdata

  -- 1. Write through strcpy via addressof
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("array-decay"))
  assert_eq(ffi.stringfromarr(buf), "array-decay", "array via addressof for strcpy dest")

  -- 2. Read back with strlen (const char*)
  assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf))), 11, "array via addressof for strlen")

  -- 3. Write with memcpy (void*)
  local src = char_arr(8)
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(src), cstr("memcpy!"))
  ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(src), sz(8))
  assert_eq(ffi.stringfromarr(buf), "memcpy!", "array via addressof for memcpy dest")

  -- 4. Explicit pointer cdata still works (regression)
  local p = ffi.ptrcast(char_ptr_t, ffi.addressof(buf))
  ffi.call(ffi.C.libc.strcpy, p, cstr("via-ptr"))
  assert_eq(ffi.stringfromarr(buf), "via-ptr", "pointer cdata still works without decay")

  -- 5. NULL is still accepted
  ffi.call(ffi.C.libc.free, ffi.NULL)
  assert_true(true, "NULL still accepted as pointer")

  print("[ok] array requires addressof (no auto-decay)")
end
