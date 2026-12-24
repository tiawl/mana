dofile("../common.lua")

function build:testSuite()
  -- mana.ffi.static_size_of / mana.ffi.runtime_size_of
  assert_eq(mana.ffi.static_size_of(char_t), 1, "sizeof(char)")
  assert_eq(mana.ffi.static_size_of(int8_t), 1, "sizeof(int8_t)")
  assert_eq(mana.ffi.static_size_of(uint8_t), 1, "sizeof(uint8_t)")
  assert_eq(mana.ffi.static_size_of(uint16_t), 2, "sizeof(uint16_t)")
  assert_eq(mana.ffi.static_size_of(int32_t), 4, "sizeof(int32_t)")
  assert_eq(mana.ffi.static_size_of(float32_t), 4, "sizeof(float32_t)")
  assert_eq(mana.ffi.static_size_of(int64_t), 8, "sizeof(int64_t)")
  assert_eq(mana.ffi.static_size_of(uint64_t), 8, "sizeof(uint64_t)")
  assert_true(mana.ffi.static_size_of(void_ptr_t) == 4 or mana.ffi.static_size_of(void_ptr_t) == 8, "sizeof(void*)")
  assert_true(mana.ffi.static_size_of(char_ptr_t) == mana.ffi.static_size_of(void_ptr_t), "sizeof(char*) == sizeof(void*)")
  assert_true(mana.ffi.static_size_of(size_t) == 4 or mana.ffi.static_size_of(size_t) == 8, "sizeof(size_t) is 4 or 8")
  assert_eq(mana.ffi.static_size_of(point2_t), 8, "sizeof(point2)")
  assert_true(mana.ffi.static_size_of(i32f32_t) == 4, "sizeof(union i32f32)")

  -- sizeof on live cdata
  local live = i32_arr(3)
  assert_eq(mana.ffi.runtime_size_of(live), 12, "sizeof(array cdata of int32)")
  local live_s = mana.ffi.cdata(point2_t)
  assert_eq(mana.ffi.runtime_size_of(live_s), 8, "sizeof(struct cdata)")
  local arr8 = u8_arr(8)
  assert_eq(mana.ffi.runtime_size_of(arr8), 8, "sizeof(u8 array cdata)")

  assert_fails("FfiStaticSizeofMissingArg", mana.ffi.static_size_of)
  assert_fails("FfiStaticSizeofBadArg", mana.ffi.static_size_of, 123)
  assert_fails("FfiStaticSizeofBadArg", mana.ffi.static_size_of, "int")
  assert_fails("FfiStaticSizeofBadArg", mana.ffi.static_size_of, true)
  assert_fails("FfiStaticSizeofBadArg", mana.ffi.static_size_of, {})
  assert_fails("FfiStaticSizeofBadArg", mana.ffi.static_size_of, mana.ffi.cdata(int32_t))

  assert_fails("FfiRuntimeSizeofMissingArg", mana.ffi.runtime_size_of)
  assert_fails("FfiRuntimeSizeofBadArg", mana.ffi.runtime_size_of, 123)
  assert_fails("FfiRuntimeSizeofBadArg", mana.ffi.runtime_size_of, "int")
  assert_fails("FfiRuntimeSizeofBadArg", mana.ffi.runtime_size_of, true)
  assert_fails("FfiRuntimeSizeofBadArg", mana.ffi.runtime_size_of, {})
  assert_fails("FfiRuntimeSizeofBadArg", mana.ffi.runtime_size_of, int32_t)

  io.stderr:write("[ok] mana.ffi.static_size_of / mana.ffi.runtime_size_of\n")
end
