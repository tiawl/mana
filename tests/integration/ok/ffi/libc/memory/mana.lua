dofile("../../common.lua")

function build:testSuite()
  local src = u8_arr(8)
  for i = 0, 7 do
    ffi.arrnewindex(src, i, u8(i + 1))
  end
  local dst = u8_arr(8)

  ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
  assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8)), 0, "memcpy + memcmp")

  assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(0)), 0, "memcmp n=0")
  ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(0))
  assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8)), 0, "memcpy n=0 leaves data")

  -- memcmp difference detection
  ffi.arrnewindex(dst, 3, i32(99))
  assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8))) ~= 0, "memcmp differ")
  assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(3))) == 0, "memcmp prefix equal")

  ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0xAA), sz(8))
  for i = 0, 7 do
    assert_eq(ffi.arrindex(dst, i), 0xAA, "ffi.arrindex(memset, " .. tostring(i) .. ")")
  end
  ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0x00), sz(0))
  assert_eq(ffi.arrindex(dst, 0), 0xAA, "memset n=0 no change")

  -- memset with zero fill
  ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0), sz(8))
  for i = 0, 7 do
    assert_eq(ffi.arrindex(dst, i), 0, "memset ffi.structindex(zero, " .. i .. ")")
  end

  ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
  ffi.call(ffi.C.libc.memmove, ptr_add(dst, 2), ffi.addressof(dst), sz(4))
  assert_eq(ffi.arrindex(dst, 2), 1, "memmove overlap right")
  assert_eq(ffi.arrindex(dst, 5), 4, "memmove overlap right end")

  ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
  ffi.call(ffi.C.libc.memmove, ffi.addressof(dst), ptr_add(dst, 2), sz(4))
  assert_eq(ffi.arrindex(dst, 0), 3, "memmove overlap left")
  assert_eq(ffi.arrindex(dst, 3), 6, "memmove overlap left end")

  -- non-overlapping memmove is equivalent to memcpy
  ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
  local dst2 = u8_arr(8)
  ffi.call(ffi.C.libc.memmove, ffi.addressof(dst2), ffi.addressof(dst), sz(8))
  assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(dst), ffi.addressof(dst2), sz(8)), 0, "memmove non-overlap")

  local found = ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(5), sz(8))
  assert_true(found ~= nil, "memchr found")

  local found_u8 = ffi.ptrcast(uint8_ptr_t, found)
  assert_eq(pget(found_u8, 0), 5, "memchr value")
  assert_true(cval(ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(99), sz(8))) == nil, "memchr not found")
  assert_true(cval(ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(1), sz(0))) == nil, "memchr n=0")
  -- first byte
  found = ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(1), sz(8))
  assert_true(found ~= nil, "memchr first byte")
  assert_eq(pget(ffi.ptrcast(uint8_ptr_t, found), 0), 1, "memchr first value")
  print("[ok] memory")
end
