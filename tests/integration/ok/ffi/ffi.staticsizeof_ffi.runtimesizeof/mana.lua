dofile("../common.lua")

function build:testSuite()
  -- ffi.staticsizeof / ffi.runtimesizeof edge cases
  assert_eq(ffi.staticsizeof(char_t), 1, "sizeof(char)")
  assert_eq(ffi.staticsizeof(int8_t), 1, "sizeof(int8_t)")
  assert_eq(ffi.staticsizeof(uint16_t), 2, "sizeof(uint16_t)")
  assert_eq(ffi.staticsizeof(int32_t), 4, "sizeof(int32_t)")
  assert_eq(ffi.staticsizeof(float32_t), 4, "sizeof(float32_t)")
  assert_eq(ffi.staticsizeof(int64_t), 8, "sizeof(int64_t)")
  assert_eq(ffi.staticsizeof(uint64_t), 8, "sizeof(uint64_t)")
  assert_true(ffi.staticsizeof(void_ptr_t) == 4 or ffi.staticsizeof(void_ptr_t) == 8, "sizeof(void*)")
  assert_true(ffi.staticsizeof(char_ptr_t) == ffi.staticsizeof(void_ptr_t), "sizeof(char*) == sizeof(void*)")
  assert_eq(ffi.staticsizeof(point2_t), 8, "sizeof(point2)")
  assert_true(ffi.staticsizeof(i32f32_t) == 4, "sizeof(union i32f32)")

  -- sizeof on live cdata
  local live = i32_arr(3)
  assert_eq(ffi.runtimesizeof(live), 12, "sizeof(array cdata of int32)")
  local live_s = ffi.cdata(point2_t)
  assert_eq(ffi.runtimesizeof(live_s), 8, "sizeof(struct cdata)")

  print("[ok] ffi.staticsizeof / ffi.runtimesizeof")
end
