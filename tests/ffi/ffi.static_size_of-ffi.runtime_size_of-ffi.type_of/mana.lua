dofile("../common.lua")

function build:testSuite()
  assert_eq(ffi.static_size_of(int8_t), 1, "sizeof(int8_t)")
  assert_eq(ffi.static_size_of(int32_t), 4, "sizeof(int32_t)")
  assert_eq(ffi.static_size_of(uint64_t), 8, "sizeof(uint64_t)")
  assert_eq(ffi.static_size_of(char_t), 1, "sizeof(char)")
  assert_eq(ffi.static_size_of(uint8_t), 1, "sizeof(uint8_t)")
  assert_eq(ffi.static_size_of(float32_t), 4, "sizeof(float32_t)")

  local arr8 = u8_arr(8)
  assert_eq(ffi.runtime_size_of(arr8), 8, "sizeof(cdata of element type) is element size")

  local t_arr = ffi.type_of(arr8)
  assert_true(t_arr ~= nil, "type_of(arr8) returns CType")
  assert_eq(ffi.static_size_of(t_arr), ffi.runtime_size_of(arr8), "sizeof(type_of(cdata)) matches")

  assert_true(ffi.static_size_of(size_t) == 4 or ffi.static_size_of(size_t) == 8, "sizeof(size_t) is 4 or 8")

  assert_true(ffi.static_size_of(void_ptr_t) == 4 or ffi.static_size_of(void_ptr_t) == 8, "sizeof(void*)")

  -- type_of on a scalar cdata
  local one = ffi.cdata(int32_t)
  ffi.ptr_new_deref(ffi.address_of(one), i32(7))
  local t_one = ffi.type_of(one)
  assert_true(t_one ~= nil, "type_of(scalar cdata)")
  assert_eq(ffi.static_size_of(t_one), 4, "sizeof(type_of scalar)")
  assert_eq(ffi.number_from_int(one), 7, "ffi.number_from_int scalar int")

  io.stderr:write("[ok] static_size_of / runtime_size_of / type_of (scalars)\n")
end
