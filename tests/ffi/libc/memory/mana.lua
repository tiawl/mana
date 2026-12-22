dofile("../../common.lua")

function build:testSuite()
  local src = u8_arr(8)
  for i = 0, 7 do
    mana.ffi.arr_new_index(src, i, u8(i + 1))
  end
  local dst = u8_arr(8)

  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(dst), mana.ffi.address_of(src), sz(8))
  assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(src), mana.ffi.address_of(dst), sz(8)), 0, "memcpy + memcmp")

  assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(src), mana.ffi.address_of(dst), sz(0)), 0, "memcmp n=0")
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(dst), mana.ffi.address_of(src), sz(0))
  assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(src), mana.ffi.address_of(dst), sz(8)), 0, "memcpy n=0 leaves data")

  -- memcmp difference detection
  mana.ffi.arr_new_index(dst, 3, i32(99))
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(src), mana.ffi.address_of(dst), sz(8))) ~= 0, "memcmp differ")
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(src), mana.ffi.address_of(dst), sz(3))) == 0, "memcmp prefix equal")

  mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(dst), i(0xAA), sz(8))
  for i = 0, 7 do
    assert_eq(mana.ffi.arr_index(dst, i), 0xAA, "mana.ffi.arr_index(memset, " .. tostring(i) .. ")")
  end
  mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(dst), i(0x00), sz(0))
  assert_eq(mana.ffi.arr_index(dst, 0), 0xAA, "memset n=0 no change")

  -- memset with zero fill
  mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(dst), i(0), sz(8))
  for i = 0, 7 do
    assert_eq(mana.ffi.arr_index(dst, i), 0, "memset mana.ffi.struct_index(zero, " .. i .. ")")
  end

  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(dst), mana.ffi.address_of(src), sz(8))
  mana.ffi.call(mana.ffi.C.libc.memmove, ptr_add(dst, 2), mana.ffi.address_of(dst), sz(4))
  assert_eq(mana.ffi.arr_index(dst, 2), 1, "memmove overlap right")
  assert_eq(mana.ffi.arr_index(dst, 5), 4, "memmove overlap right end")

  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(dst), mana.ffi.address_of(src), sz(8))
  mana.ffi.call(mana.ffi.C.libc.memmove, mana.ffi.address_of(dst), ptr_add(dst, 2), sz(4))
  assert_eq(mana.ffi.arr_index(dst, 0), 3, "memmove overlap left")
  assert_eq(mana.ffi.arr_index(dst, 3), 6, "memmove overlap left end")

  -- non-overlapping memmove is equivalent to memcpy
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(dst), mana.ffi.address_of(src), sz(8))
  local dst2 = u8_arr(8)
  mana.ffi.call(mana.ffi.C.libc.memmove, mana.ffi.address_of(dst2), mana.ffi.address_of(dst), sz(8))
  assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(dst), mana.ffi.address_of(dst2), sz(8)), 0, "memmove non-overlap")

  local found = mana.ffi.call(mana.ffi.C.libc.memchr, mana.ffi.address_of(src), i(5), sz(8))
  assert_true(found ~= nil, "memchr found")

  local found_u8 = mana.ffi.ptr_cast(uint8_ptr_t, found)
  assert_eq(pget(found_u8, 0), 5, "memchr value")
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memchr, mana.ffi.address_of(src), i(99), sz(8))) == nil, "memchr not found")
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memchr, mana.ffi.address_of(src), i(1), sz(0))) == nil, "memchr n=0")
  -- first byte
  found = mana.ffi.call(mana.ffi.C.libc.memchr, mana.ffi.address_of(src), i(1), sz(8))
  assert_true(found ~= nil, "memchr first byte")
  assert_eq(pget(mana.ffi.ptr_cast(uint8_ptr_t, found), 0), 1, "memchr first value")
  io.stderr:write("[ok] memory\n")
end
