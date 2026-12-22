dofile("../common.lua")

function build:testSuite()
  local red = mana.ffi.enum_from_int(color_t, i32(1))
  assert_true(mana.ffi.is_cdata(red), "enum_from_int yields cdata")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(red)), 1, "int_from_enum(COLOR_RED) == 1")

  local green = mana.ffi.enum_from_int(color_t, i32(2))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(green)), 2, "int_from_enum(COLOR_GREEN) == 2")

  local blue = mana.ffi.enum_from_int(color_t, i32(4))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(blue)), 4, "int_from_enum(COLOR_BLUE) == 4")

  local alpha = mana.ffi.enum_from_int(color_t, i32(8))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(alpha)), 8, "int_from_enum(COLOR_ALPHA) == 8")

  -- out-of-range / arbitrary integer still constructs an enum cdata
  local weird = mana.ffi.enum_from_int(color_t, i32(0))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(weird)), 0, "enum_from_int(0) round-trip")
  local big = mana.ffi.enum_from_int(color_t, i32(99))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(big)), 99, "enum_from_int(99) round-trip")
  local neg = mana.ffi.enum_from_int(color_t, i32(-1))
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(neg)), -1, "enum_from_int(-1) round-trip")

  -- int_from_enum result is integer-typed cdata usable with int_cast
  local tag = mana.ffi.int_from_enum(red)
  assert_true(mana.ffi.is_cdata(tag), "int_from_enum yields cdata")
  local tag_as_i8 = i8(tag)
  assert_eq(mana.ffi.number_from_int(tag_as_i8), 1, "int_from_enum then int_cast")

  io.stderr:write("[ok] mana.ffi.enum_from_int / mana.ffi.int_from_enum edge cases\n")

  do
    assert_fails("FfiEnumfromintMissingArgs", mana.ffi.enum_from_int)
    assert_fails("FfiEnumfromintMissingArgs", mana.ffi.enum_from_int, color_t)
    assert_fails("FfiEnumfromintCtypeExpectedCType", mana.ffi.enum_from_int, 42, 1)
    assert_fails("FfiEnumfromintCtypeExpectedCType", mana.ffi.enum_from_int, "color", 1)
    assert_fails("FfiEnumfromintCtypeExpectedCType", mana.ffi.enum_from_int, {}, 1)
    assert_fails("FfiEnumfromintNotEnumType", mana.ffi.enum_from_int, int32_t, 1)
    assert_fails("FfiEnumfromintNotEnumType", mana.ffi.enum_from_int, float32_t, 1)
    assert_fails("FfiEnumfromintNotEnumType", mana.ffi.enum_from_int, int32_ptr_t, 1)
    assert_fails("FfiEnumfromintNotEnumType", mana.ffi.enum_from_int, point2_t, 1)

    -- ---- int_from_enum ----
    assert_fails("FfiIntfromenumMissingArgs", mana.ffi.int_from_enum)
    assert_fails("FfiIntfromenumExpectedCData", mana.ffi.int_from_enum, 1)
    assert_fails("FfiIntfromenumExpectedCData", mana.ffi.int_from_enum, "x")
    assert_fails("FfiIntfromenumExpectedCData", mana.ffi.int_from_enum, nil)
    assert_fails("FfiIntfromenumExpectedCData", mana.ffi.int_from_enum, {})
    assert_fails("FfiIntfromenumExpectedCData", mana.ffi.int_from_enum, color_t)  -- CType, not CData
    do
      local ic = (function()
        return i32(1)
      end)()
      assert_fails("FfiIntfromenumNotEnum", mana.ffi.int_from_enum, ic)
    end
    do
      local fc = (function()
        return f32(1.0)
      end)()
      assert_fails("FfiIntfromenumNotEnum", mana.ffi.int_from_enum, fc)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiIntfromenumNotEnum", mana.ffi.int_from_enum, pc)
    end
    do
      local pp = mana.ffi.cdata(int32_ptr_t)
      assert_fails("FfiIntfromenumNotEnum", mana.ffi.int_from_enum, pp)
    end
  end
  io.stderr:write("[ok] mana.ffi.enum_from_int / mana.ffi.int_from_enum error cases\n")
end
