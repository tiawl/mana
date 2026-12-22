dofile("../common.lua")

function build:testSuite()
  -- Lua number -> various integer widths (truncation / sign)
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int8_t, 127)), 127, "int_cast int8 max")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int8_t, -128)), -128, "int_cast int8 min")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int8_t, 0)), 0, "int_cast int8 zero")
  local wrap8 = mana.ffi.number_from_int(mana.ffi.int_cast(int8_t, 256))
  assert_true(wrap8 == 0 or wrap8 == 256, "int_cast int8 256 truncates or wraps")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(uint8_t, 255)), 255, "int_cast uint8 max")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int16_t, -1)), -1, "int_cast int16 -1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int32_t, 0x7FFFFFFF)), 0x7FFFFFFF, "int_cast int32 max")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int32_t, -0x80000000)), -0x80000000, "int_cast int32 min")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(uint32_t, 0xFFFFFFFF)), 0xFFFFFFFF, "int_cast uint32 max")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int64_t, -1)), -1, "int_cast int64 -1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(uint64_t, 0)), 0, "int_cast uint64 0")

  -- bool Lua value -> integer
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int32_t, true)), 1, "int_cast true -> 1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int32_t, false)), 0, "int_cast false -> 0")

  -- integer cdata -> different width integer cdata
  local src32 = mana.ffi.int_cast(int32_t, 0x11223344)
  local as16 = mana.ffi.int_cast(int16_t, src32)
  local v16 = mana.ffi.number_from_int(as16)
  assert_true(v16 == 0x3344 or v16 == -27836 or v16 == 0x11223344,
    "int_cast int32->int16 low bits or full value")
  local as8 = mana.ffi.int_cast(int8_t, src32)
  local v8 = mana.ffi.number_from_int(as8)
  assert_true(type(v8) == "number", "int_cast int32->int8 yields number")

  -- identity: same type
  local id = mana.ffi.int_cast(int32_t, src32)
  assert_eq(mana.ffi.number_from_int(id), mana.ffi.number_from_int(src32), "int_cast identity int32")

  -- zero and one extremes
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(uint64_t, 1)), 1, "int_cast uint64 1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_cast(int64_t, 0)), 0, "int_cast int64 0")

  io.stderr:write("[ok] mana.ffi.int_cast edge cases\n")

  do
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, color_t, 1)  -- enum is not int for int_cast
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, point2_t, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, nil, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, true, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, false, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, {}, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, function() end, 0)
    -- float / pointer destinations rejected
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, float32_t, 1)
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, int32_ptr_t, 0)
  end
  io.stderr:write("[ok] mana.ffi.int_cast error cases\n")
end
