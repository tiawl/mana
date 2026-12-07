dofile("../common.lua")

function build:testSuite()
  -- ffi.type_of edge cases
  local s = ffi.cdata(int32_t)
  local ts = ffi.type_of(s)
  assert_true(ts ~= nil, "type_of(scalar)")
  assert_eq(ffi.static_size_of(ts), ffi.static_size_of(int32_t), "type_of(scalar) size matches ctype")

  local a = u8_arr(16)
  local ta = ffi.type_of(a)
  assert_true(ta ~= nil, "type_of(array cdata)")
  -- sizeof of the array cdata itself is the element size in this FFI (see existing tests);
  -- type_of still returns a usable CType object.
  assert_true(ffi.static_size_of(ta) >= 1, "type_of(array) sizeof >= 1")

  local st = ffi.cdata(point2_t)
  local tst = ffi.type_of(st)
  assert_eq(ffi.static_size_of(tst), ffi.static_size_of(point2_t), "type_of(struct) size")

  local _u = ffi.cdata(i32f32_t)
  local tu = ffi.type_of(_u)
  assert_eq(ffi.static_size_of(tu), ffi.static_size_of(i32f32_t), "type_of(union) size")

  -- type_of on value returned from a C call
  local abs_cd = ffi.call(ffi.C.libc.abs, i(-3))
  local t_abs = ffi.type_of(abs_cd)
  assert_true(t_abs ~= nil, "type_of(C call return)")
  assert_eq(ffi.static_size_of(t_abs), ffi.static_size_of(int32_t), "type_of(C int return) size")

  do
    assert_fails("FfiTypeofMissingArg", ffi.type_of)
    assert_fails("FfiTypeofBadArg", ffi.type_of, 123)
    assert_fails("FfiTypeofBadArg", ffi.type_of, int32_t) -- CType, not CData
    assert_fails("FfiTypeofBadArg", ffi.type_of, "x")
    assert_fails("FfiTypeofBadArg", ffi.type_of, true)

  end

  io.stderr:write("[ok] ffi.type_of edge cases\n")
end
