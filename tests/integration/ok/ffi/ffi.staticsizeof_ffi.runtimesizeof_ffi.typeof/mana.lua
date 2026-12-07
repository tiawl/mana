dofile("../common.lua")

function build:testSuite()
  assert_eq(ffi.staticsizeof(int8_t), 1, "sizeof(int8_t)")
  assert_eq(ffi.staticsizeof(int32_t), 4, "sizeof(int32_t)")
  assert_eq(ffi.staticsizeof(uint64_t), 8, "sizeof(uint64_t)")
  assert_eq(ffi.staticsizeof(char_t), 1, "sizeof(char)")
  assert_eq(ffi.staticsizeof(uint8_t), 1, "sizeof(uint8_t)")
  assert_eq(ffi.staticsizeof(float32_t), 4, "sizeof(float32_t)")

  local arr8 = u8_arr(8)
  assert_eq(ffi.runtimesizeof(arr8), 8, "sizeof(cdata of element type) is element size")

  local t_arr = ffi.typeof(arr8)
  assert_true(t_arr ~= nil, "typeof(arr8) returns CType")
  assert_eq(ffi.staticsizeof(t_arr), ffi.runtimesizeof(arr8), "sizeof(typeof(cdata)) matches")

  assert_true(ffi.staticsizeof(size_t) == 4 or ffi.staticsizeof(size_t) == 8, "sizeof(size_t) is 4 or 8")

  assert_true(ffi.staticsizeof(void_ptr_t) == 4 or ffi.staticsizeof(void_ptr_t) == 8, "sizeof(void*)")

  -- typeof on a scalar cdata
  local one = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(one), i32(7))
  local t_one = ffi.typeof(one)
  assert_true(t_one ~= nil, "typeof(scalar cdata)")
  assert_eq(ffi.staticsizeof(t_one), 4, "sizeof(typeof scalar)")
  assert_eq(ffi.unwrap(one), 7, "ffi.unwrap scalar int")

  print("[ok] staticsizeof / runtimesizeof / typeof (scalars)")
end
