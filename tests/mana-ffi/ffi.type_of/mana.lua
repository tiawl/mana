dofile("../common.lua")

function build:testSuite()
  -- mana.ffi.type_of edge cases
  local s = mana.ffi.cdata(int32_t)
  local ts = mana.ffi.type_of(s)
  assert_true(ts ~= nil, "type_of(scalar)")
  assert_eq(mana.ffi.static_size_of(ts), mana.ffi.static_size_of(int32_t), "type_of(scalar) size matches ctype")

  local a = u8_arr(16)
  local ta = mana.ffi.type_of(a)
  assert_true(ta ~= nil, "type_of(array cdata)")
  -- sizeof(type_of(cdata)) matches runtime_size_of(cdata)
  assert_eq(mana.ffi.static_size_of(ta), mana.ffi.runtime_size_of(a), "sizeof(type_of(array)) matches runtime_size_of")

  local st = mana.ffi.cdata(point2_t)
  local tst = mana.ffi.type_of(st)
  assert_eq(mana.ffi.static_size_of(tst), mana.ffi.static_size_of(point2_t), "type_of(struct) size")

  local _u = mana.ffi.cdata(i32f32_t)
  local tu = mana.ffi.type_of(_u)
  assert_eq(mana.ffi.static_size_of(tu), mana.ffi.static_size_of(i32f32_t), "type_of(union) size")

  -- type_of on value returned from a C call
  local abs_cd = mana.ffi.call(mana.ffi.C.libc.abs, i(-3))
  local t_abs = mana.ffi.type_of(abs_cd)
  assert_true(t_abs ~= nil, "type_of(C call return)")
  assert_eq(mana.ffi.static_size_of(t_abs), mana.ffi.static_size_of(int32_t), "type_of(C int return) size")

  -- type_of on a written scalar (round-trip with address_of / ptr_new_deref)
  local one = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(one), i32(7))
  local t_one = mana.ffi.type_of(one)
  assert_true(t_one ~= nil, "type_of(scalar after write)")
  assert_eq(mana.ffi.static_size_of(t_one), 4, "sizeof(type_of scalar after write)")
  assert_eq(mana.ffi.number_from_int(one), 7, "value intact after type_of")

  do
    assert_fails("FfiTypeofMissingArg", mana.ffi.type_of)
    assert_fails("FfiTypeofBadArg", mana.ffi.type_of, 123)
    assert_fails("FfiTypeofBadArg", mana.ffi.type_of, int32_t) -- CType, not CData
    assert_fails("FfiTypeofBadArg", mana.ffi.type_of, "x")
    assert_fails("FfiTypeofBadArg", mana.ffi.type_of, true)
  end

  io.stderr:write("[ok] mana.ffi.type_of edge cases\n")
end
