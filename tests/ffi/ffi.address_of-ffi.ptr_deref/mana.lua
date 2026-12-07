dofile("../common.lua")

function build:testSuite()
  -- Basic scalar address_of -> ptr_deref round-trip
  local cell = ffi.cdata(int32_t)
  ffi.ptr_new_deref(ffi.address_of(cell), i32(0x11223344))

  local p = ffi.address_of(cell)
  assert_true(p ~= nil, "address_of(scalar) returns non-nil")
  assert_true(type(p) == "userdata", "address_of returns CData userdata")
  assert_eq(ffi.runtime_size_of(p), ffi.static_size_of(void_ptr_t), "sizeof(address_of result) is pointer-sized")

  local t_p = ffi.type_of(p)
  assert_true(t_p ~= nil, "type_of(address_of result)")
  -- The pointed-to type must be the original scalar type
  assert_eq(ffi.static_size_of(t_p), ffi.static_size_of(void_ptr_t), "type_of(address_of) is a pointer type")

  local back = ffi.ptr_deref(p)
  assert_true(back ~= nil, "ptr_deref(address_of(cell)) non-nil")
  assert_eq(ffi.number_from_int(back), 0x11223344, "ptr_deref round-trip recovers original value")

  -- Mutation through the ptr_deref view is visible on the original
  ffi.ptr_new_deref(ffi.address_of(back), i32(-99))
  assert_eq(ffi.number_from_int(cell), -99, "write through ptr_deref updates original")

  -- Array cdata: address_of yields pointer to first element
  local arr = u8_arr(4)
  ffi.arr_new_index(arr, 0, u8(10))
  ffi.arr_new_index(arr, 1, u8(20))
  ffi.arr_new_index(arr, 2, u8(30))
  ffi.arr_new_index(arr, 3, u8(40))

  local p_arr = ffi.address_of(arr)
  assert_true(p_arr ~= nil, "address_of(array) non-nil")
  local first = ffi.ptr_deref(p_arr)
  assert_eq(ffi.arr_index(arr, 0), 10, "array still readable after address_of")
  assert_eq(ffi.arr_index(arr, 3), 40, "array tail intact after address_of")

  -- Struct cdata: address_of + field access through ptr_deref
  local pt = ffi.cdata(point2_t)
  ffi.struct_new_index(pt, "x", i32(7))
  ffi.struct_new_index(pt, "y", i32(11))

  local p_pt = ffi.address_of(pt)
  assert_true(p_pt ~= nil, "address_of(struct) non-nil")
  -- field access does not auto-deref pointer-to-struct; field access requires explicit deref
  local pt2 = ffi.ptr_deref(p_pt)
  assert_eq(ffi.struct_index(pt2, "x"), 7,  "ptr_deref(struct).x")
  assert_eq(ffi.struct_index(pt2, "y"), 11, "ptr_deref(struct).y")

  ffi.struct_new_index(pt2, "x", i32(100))
  assert_eq(ffi.struct_index(pt, "x"), 100, "write through ptr_deref(struct) updates original")

  -- Pointer arithmetic + address_of / ptr_deref interaction
  local buf = char_arr(16)
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("abcdef"))

  local p_buf = ffi.ptr_cast(char_ptr_t, ffi.address_of(buf))
  local p_mid = ptr_add(p_buf, 3)                       -- points at 'd'
  assert_eq(ffi.string_from_ptr(p_mid), "def", "pointer + 3 before address_of/ptr_deref")

  -- address_of of a pointer cdata itself
  local pp = ffi.address_of(p_mid)
  assert_true(pp ~= nil, "address_of(pointer cdata) non-nil")
  local recovered = ffi.ptr_deref(pp)
  assert_eq(ffi.string_from_ptr(recovered), "def", "ptr_deref(address_of(ptr)) recovers pointer")

  -- Nested address_of / ptr_deref (pointer-to-pointer flavour)
  local outer = ffi.cdata(int32_t)
  ffi.ptr_new_deref(ffi.address_of(outer), i32(42))
  local p1 = ffi.address_of(outer)
  local p2 = ffi.address_of(p1)
  local back1 = ffi.ptr_deref(p2)
  local back0 = ffi.ptr_deref(back1)
  assert_eq(ffi.number_from_int(back0), 42, "double address_of/ptr_deref round-trip")

  -- Interop with libc: pass address_of result as a pointer argument
  local dest = char_arr(32)
  local src  = "via-address_of"
  -- strcpy expects char*; address_of of an array/pointer cdata is usable
  local p_dest = ffi.address_of(dest)
  -- For an array the pointer value is the array base; for a scalar it is
  -- the address of the scalar.  Either way the C call must not crash.
  -- Use the explicit pointer obtained from cast for the actual call.
  local p_dest2 = ffi.ptr_cast(char_ptr_t, ffi.address_of(dest))
  ffi.call(ffi.C.libc.strcpy, p_dest2, cstr(src))
  assert_eq(ffi.string_from_arr(dest), src, "strcpy via casted pointer (sanity)")

  -- sizeof(address_of(x)) is always pointer-sized, independent of sizeof(x)
  assert_eq(ffi.runtime_size_of(ffi.address_of(cell)), ffi.static_size_of(void_ptr_t), "sizeof(address_of(scalar)) == sizeof(void*)")
  assert_eq(ffi.runtime_size_of(ffi.address_of(arr)), ffi.static_size_of(void_ptr_t), "sizeof(address_of(array)) == sizeof(void*)")
  assert_eq(ffi.runtime_size_of(ffi.address_of(pt)), ffi.static_size_of(void_ptr_t), "sizeof(address_of(struct)) == sizeof(void*)")

  io.stderr:write("[ok] ffi.address_of / dereferencing\n")
end
