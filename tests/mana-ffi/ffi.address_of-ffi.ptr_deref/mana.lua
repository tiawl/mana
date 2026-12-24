dofile("../common.lua")

function build:testSuite()
  -- Basic scalar address_of -> ptr_deref round-trip
  local cell = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(cell), i32(0x11223344))

  local p = mana.ffi.address_of(cell)
  assert_true(p ~= nil, "address_of(scalar) returns non-nil")
  assert_true(type(p) == "userdata", "address_of returns CData userdata")
  assert_eq(mana.ffi.runtime_size_of(p), mana.ffi.static_size_of(void_ptr_t), "sizeof(address_of result) is pointer-sized")

  local t_p = mana.ffi.type_of(p)
  assert_true(t_p ~= nil, "type_of(address_of result)")
  -- The pointed-to type must be the original scalar type
  assert_eq(mana.ffi.static_size_of(t_p), mana.ffi.static_size_of(void_ptr_t), "type_of(address_of) is a pointer type")

  local back = mana.ffi.ptr_deref(p)
  assert_true(back ~= nil, "ptr_deref(address_of(cell)) non-nil")
  assert_eq(mana.ffi.number_from_int(back), 0x11223344, "ptr_deref round-trip recovers original value")

  -- Mutation through the ptr_deref view is visible on the original
  mana.ffi.ptr_new_deref(mana.ffi.address_of(back), i32(-99))
  assert_eq(mana.ffi.number_from_int(cell), -99, "write through ptr_deref updates original")

  -- Array cdata: address_of yields pointer to first element
  local arr = u8_arr(4)
  mana.ffi.arr_new_index(arr, 0, u8(10))
  mana.ffi.arr_new_index(arr, 1, u8(20))
  mana.ffi.arr_new_index(arr, 2, u8(30))
  mana.ffi.arr_new_index(arr, 3, u8(40))

  local p_arr = mana.ffi.address_of(arr)
  assert_true(p_arr ~= nil, "address_of(array) non-nil")
  local first = mana.ffi.ptr_deref(p_arr)
  assert_eq(mana.ffi.arr_index(arr, 0), 10, "array still readable after address_of")
  assert_eq(mana.ffi.arr_index(arr, 3), 40, "array tail intact after address_of")

  -- Struct cdata: address_of + field access through ptr_deref
  local pt = mana.ffi.cdata(point2_t)
  mana.ffi.struct_new_index(pt, "x", i32(7))
  mana.ffi.struct_new_index(pt, "y", i32(11))

  local p_pt = mana.ffi.address_of(pt)
  assert_true(p_pt ~= nil, "address_of(struct) non-nil")
  -- field access does not auto-deref pointer-to-struct; field access requires explicit deref
  local pt2 = mana.ffi.ptr_deref(p_pt)
  assert_eq(mana.ffi.struct_index(pt2, "x"), 7,  "ptr_deref(struct).x")
  assert_eq(mana.ffi.struct_index(pt2, "y"), 11, "ptr_deref(struct).y")

  mana.ffi.struct_new_index(pt2, "x", i32(100))
  assert_eq(mana.ffi.struct_index(pt, "x"), 100, "write through ptr_deref(struct) updates original")

  -- Pointer arithmetic + address_of / ptr_deref interaction
  local buf = char_arr(16)
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("abcdef"))

  local p_buf = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(buf))
  local p_mid = ptr_add(p_buf, 3)                       -- points at 'd'
  assert_eq(mana.ffi.string_from_ptr(p_mid), "def", "pointer + 3 before address_of/ptr_deref")

  -- address_of of a pointer cdata itself
  local pp = mana.ffi.address_of(p_mid)
  assert_true(pp ~= nil, "address_of(pointer cdata) non-nil")
  local recovered = mana.ffi.ptr_deref(pp)
  assert_eq(mana.ffi.string_from_ptr(recovered), "def", "ptr_deref(address_of(ptr)) recovers pointer")

  -- Nested address_of / ptr_deref (pointer-to-pointer flavour)
  local outer = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(outer), i32(42))
  local p1 = mana.ffi.address_of(outer)
  local p2 = mana.ffi.address_of(p1)
  local back1 = mana.ffi.ptr_deref(p2)
  local back0 = mana.ffi.ptr_deref(back1)
  assert_eq(mana.ffi.number_from_int(back0), 42, "double address_of/ptr_deref round-trip")

  -- Interop with libc: pass address_of result as a pointer argument
  local dest = char_arr(32)
  local src  = "via-address_of"
  -- strcpy expects char*; address_of of an array/pointer cdata is usable
  local p_dest = mana.ffi.address_of(dest)
  -- For an array the pointer value is the array base; for a scalar it is
  -- the address of the scalar.  Either way the C call must not crash.
  -- Use the explicit pointer obtained from cast for the actual call.
  local p_dest2 = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(dest))
  mana.ffi.call(mana.ffi.C.libc.strcpy, p_dest2, cstr(src))
  assert_eq(mana.ffi.string_from_arr(dest), src, "strcpy via casted pointer (sanity)")

  -- sizeof(address_of(x)) is always pointer-sized, independent of sizeof(x)
  assert_eq(mana.ffi.runtime_size_of(mana.ffi.address_of(cell)), mana.ffi.static_size_of(void_ptr_t), "sizeof(address_of(scalar)) == sizeof(void*)")
  assert_eq(mana.ffi.runtime_size_of(mana.ffi.address_of(arr)), mana.ffi.static_size_of(void_ptr_t), "sizeof(address_of(array)) == sizeof(void*)")
  assert_eq(mana.ffi.runtime_size_of(mana.ffi.address_of(pt)), mana.ffi.static_size_of(void_ptr_t), "sizeof(address_of(struct)) == sizeof(void*)")

  -- Array cdata does NOT auto-decay to a pointer. Callers must pass
  -- mana.ffi.address_of(array) (or an explicit pointer cdata from mana.ffi.ptr_cast).
  local decay_buf = char_arr(32)          -- array cdata, not a pointer cdata

  -- 1. Write through strcpy via address_of
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(decay_buf), cstr("array-decay"))
  assert_eq(mana.ffi.string_from_arr(decay_buf), "array-decay", "array via address_of for strcpy dest")

  -- 2. Read back with strlen (const char*)
  assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.strlen, mana.ffi.address_of(decay_buf))), 11, "array via address_of for strlen")

  -- 3. Write with memcpy (void*)
  local src_arr = char_arr(8)
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(src_arr), cstr("memcpy!"))
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(decay_buf), mana.ffi.address_of(src_arr), sz(8))
  assert_eq(mana.ffi.string_from_arr(decay_buf), "memcpy!", "array via address_of for memcpy dest")

  -- 4. Explicit pointer cdata still works (regression)
  local p_cast = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(decay_buf))
  mana.ffi.call(mana.ffi.C.libc.strcpy, p_cast, cstr("via-ptr"))
  assert_eq(mana.ffi.string_from_arr(decay_buf), "via-ptr", "pointer cdata still works without decay")

  -- 5. NULL is still accepted
  mana.ffi.call(mana.ffi.C.libc.free, mana.ffi.NULL)
  assert_true(true, "NULL still accepted as pointer")

  do
    assert_fails("FfiAddressofMissingArg", mana.ffi.address_of)
    assert_fails("FfiAddressofBadArg", mana.ffi.address_of, 123)
    assert_fails("FfiAddressofBadArg", mana.ffi.address_of, int32_t)
    assert_fails("FfiAddressofBadArg", mana.ffi.address_of, "x")
    assert_fails("FfiAddressofBadArg", mana.ffi.address_of, true)
  end

  io.stderr:write("[ok] mana.ffi.address_of / mana.ffi.ptr_deref\n")
end
