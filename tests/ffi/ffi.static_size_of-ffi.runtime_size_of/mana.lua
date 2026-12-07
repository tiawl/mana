dofile("../common.lua")

function build:testSuite()
  -- ffi.static_size_of / ffi.runtime_size_of edge cases
  assert_eq(ffi.static_size_of(char_t), 1, "sizeof(char)")
  assert_eq(ffi.static_size_of(int8_t), 1, "sizeof(int8_t)")
  assert_eq(ffi.static_size_of(uint16_t), 2, "sizeof(uint16_t)")
  assert_eq(ffi.static_size_of(int32_t), 4, "sizeof(int32_t)")
  assert_eq(ffi.static_size_of(float32_t), 4, "sizeof(float32_t)")
  assert_eq(ffi.static_size_of(int64_t), 8, "sizeof(int64_t)")
  assert_eq(ffi.static_size_of(uint64_t), 8, "sizeof(uint64_t)")
  assert_true(ffi.static_size_of(void_ptr_t) == 4 or ffi.static_size_of(void_ptr_t) == 8, "sizeof(void*)")
  assert_true(ffi.static_size_of(char_ptr_t) == ffi.static_size_of(void_ptr_t), "sizeof(char*) == sizeof(void*)")
  assert_eq(ffi.static_size_of(point2_t), 8, "sizeof(point2)")
  assert_true(ffi.static_size_of(i32f32_t) == 4, "sizeof(union i32f32)")

  -- sizeof on live cdata
  local live = i32_arr(3)
  assert_eq(ffi.runtime_size_of(live), 12, "sizeof(array cdata of int32)")
  local live_s = ffi.cdata(point2_t)
  assert_eq(ffi.runtime_size_of(live_s), 8, "sizeof(struct cdata)")

  assert_fails("FfiStaticSizeofMissingArg", ffi.static_size_of)
  assert_fails("FfiStaticSizeofBadArg", ffi.static_size_of, 123)
  assert_fails("FfiStaticSizeofBadArg", ffi.static_size_of, "int")
  assert_fails("FfiStaticSizeofBadArg", ffi.static_size_of, true)
  assert_fails("FfiStaticSizeofBadArg", ffi.static_size_of, {})
  assert_fails("FfiStaticSizeofBadArg", ffi.static_size_of, ffi.cdata(int32_t))

  assert_fails("FfiRuntimeSizeofMissingArg", ffi.runtime_size_of)
  assert_fails("FfiRuntimeSizeofBadArg", ffi.runtime_size_of, 123)
  assert_fails("FfiRuntimeSizeofBadArg", ffi.runtime_size_of, "int")
  assert_fails("FfiRuntimeSizeofBadArg", ffi.runtime_size_of, true)
  assert_fails("FfiRuntimeSizeofBadArg", ffi.runtime_size_of, {})
  assert_fails("FfiRuntimeSizeofBadArg", ffi.runtime_size_of, int32_t)

  io.stderr:write("[ok] ffi.static_size_of / ffi.runtime_size_of\n")
end
