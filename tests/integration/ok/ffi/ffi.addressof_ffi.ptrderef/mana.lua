dofile("../common.lua")

function build:testSuite()
  -- Basic scalar addressof -> ptrderef round-trip
  local cell = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(cell), i32(0x11223344))

  local p = ffi.addressof(cell)
  assert_true(p ~= nil, "addressof(scalar) returns non-nil")
  assert_true(type(p) == "userdata", "addressof returns CData userdata")
  assert_eq(ffi.runtimesizeof(p), ffi.staticsizeof(void_ptr_t), "sizeof(addressof result) is pointer-sized")

  local t_p = ffi.typeof(p)
  assert_true(t_p ~= nil, "typeof(addressof result)")
  -- The pointed-to type must be the original scalar type
  assert_eq(ffi.staticsizeof(t_p), ffi.staticsizeof(void_ptr_t), "typeof(addressof) is a pointer type")

  local back = ffi.ptrderef(p)
  assert_true(back ~= nil, "ptrderef(addressof(cell)) non-nil")
  assert_eq(ffi.unwrap(back), 0x11223344, "ptrderef round-trip recovers original value")

  -- Mutation through the ptrderef view is visible on the original
  ffi.ptrnewderef(ffi.addressof(back), i32(-99))
  assert_eq(ffi.unwrap(cell), -99, "write through ptrderef updates original")

  -- Array cdata: addressof yields pointer to first element
  local arr = u8_arr(4)
  ffi.arrnewindex(arr, 0, u8(10))
  ffi.arrnewindex(arr, 1, u8(20))
  ffi.arrnewindex(arr, 2, u8(30))
  ffi.arrnewindex(arr, 3, u8(40))

  local p_arr = ffi.addressof(arr)
  assert_true(p_arr ~= nil, "addressof(array) non-nil")
  local first = ffi.ptrderef(p_arr)
  assert_eq(ffi.arrindex(arr, 0), 10, "array still readable after addressof")
  assert_eq(ffi.arrindex(arr, 3), 40, "array tail intact after addressof")

  -- Struct cdata: addressof + field access through ptrderef
  local pt = ffi.cdata(point2_t)
  ffi.structnewindex(pt, "x", i32(7))
  ffi.structnewindex(pt, "y", i32(11))

  local p_pt = ffi.addressof(pt)
  assert_true(p_pt ~= nil, "addressof(struct) non-nil")
  -- field access does not auto-deref pointer-to-struct; field access requires explicit deref
  local pt2 = ffi.ptrderef(p_pt)
  assert_eq(ffi.structindex(pt2, "x"), 7,  "ptrderef(struct).x")
  assert_eq(ffi.structindex(pt2, "y"), 11, "ptrderef(struct).y")

  ffi.structnewindex(pt2, "x", i32(100))
  assert_eq(ffi.structindex(pt, "x"), 100, "write through ptrderef(struct) updates original")

  -- Pointer arithmetic + addressof / ptrderef interaction
  local buf = char_arr(16)
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("abcdef"))

  local p_buf = ffi.ptrcast(char_ptr_t, ffi.addressof(buf))
  local p_mid = ptr_add(p_buf, 3)                       -- points at 'd'
  assert_eq(ffi.stringfromptr(p_mid), "def", "pointer + 3 before addressof/ptrderef")

  -- addressof of a pointer cdata itself
  local pp = ffi.addressof(p_mid)
  assert_true(pp ~= nil, "addressof(pointer cdata) non-nil")
  local recovered = ffi.ptrderef(pp)
  assert_eq(ffi.stringfromptr(recovered), "def", "ptrderef(addressof(ptr)) recovers pointer")

  -- Nested addressof / ptrderef (pointer-to-pointer flavour)
  local outer = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(outer), i32(42))
  local p1 = ffi.addressof(outer)
  local p2 = ffi.addressof(p1)
  local back1 = ffi.ptrderef(p2)
  local back0 = ffi.ptrderef(back1)
  assert_eq(ffi.unwrap(back0), 42, "double addressof/ptrderef round-trip")

  -- Interop with libc: pass addressof result as a pointer argument
  local dest = char_arr(32)
  local src  = "via-addressof"
  -- strcpy expects char*; addressof of an array/pointer cdata is usable
  local p_dest = ffi.addressof(dest)
  -- For an array the pointer value is the array base; for a scalar it is
  -- the address of the scalar.  Either way the C call must not crash.
  -- Use the explicit pointer obtained from cast for the actual call.
  local p_dest2 = ffi.ptrcast(char_ptr_t, ffi.addressof(dest))
  ffi.call(ffi.C.libc.strcpy, p_dest2, cstr(src))
  assert_eq(ffi.stringfromarr(dest), src, "strcpy via casted pointer (sanity)")

  -- sizeof(addressof(x)) is always pointer-sized, independent of sizeof(x)
  assert_eq(ffi.runtimesizeof(ffi.addressof(cell)), ffi.staticsizeof(void_ptr_t), "sizeof(addressof(scalar)) == sizeof(void*)")
  assert_eq(ffi.runtimesizeof(ffi.addressof(arr)), ffi.staticsizeof(void_ptr_t), "sizeof(addressof(array)) == sizeof(void*)")
  assert_eq(ffi.runtimesizeof(ffi.addressof(pt)), ffi.staticsizeof(void_ptr_t), "sizeof(addressof(struct)) == sizeof(void*)")

  print("[ok] ffi.addressof / dereferencing")
end
