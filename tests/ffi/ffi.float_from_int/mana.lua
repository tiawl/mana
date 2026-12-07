dofile("../common.lua")

function build:testSuite()
  assert_near(ffi.number_from_float(ffi.float_from_int(float32_t, i32(0))), 0.0, 1e-7, "float_from_int 0")
  assert_near(ffi.number_from_float(ffi.float_from_int(float32_t, i32(42))), 42.0, 1e-5, "float_from_int 42")
  assert_near(ffi.number_from_float(ffi.float_from_int(float32_t, i32(-7))), -7.0, 1e-5, "float_from_int -7")
  assert_near(ffi.number_from_float(ffi.float_from_int(float64_t, i32(1))), 1.0, 1e-15, "float_from_int 1 -> double")
  assert_near(ffi.number_from_float(ffi.float_from_int(float64_t, i32(-1))), -1.0, 1e-15, "float_from_int -1 -> double")

  -- from bool
  assert_near(ffi.number_from_float(ffi.float_from_int(float32_t, bool(true))), 1.0, 1e-7, "float_from_int true")
  assert_near(ffi.number_from_float(ffi.float_from_int(float32_t, bool(false))), 0.0, 1e-7, "float_from_int false")

  -- from enum cdata
  local er = ffi.enum_from_int(color_t, i32(4))
  assert_near(ffi.number_from_float(ffi.float_from_int(float64_t, ffi.int_from_enum(er))), 4.0, 1e-12, "float_from_int from enum")

  -- large integer that loses precision in float32
  local bigi = ffi.float_from_int(float32_t, i32(16777217))  -- 2^24+1
  assert_true(type(ffi.number_from_float(bigi)) == "number", "float_from_int large int yields number")

  io.stderr:write("[ok] ffi.float_from_int edge cases\n")

  do
    assert_fails("FfiFloatfromintMissingArgs", ffi.float_from_int)
    assert_fails("FfiFloatfromintMissingArgs", ffi.float_from_int, float32_t)
    assert_fails("FfiFloatfromintCtypeExpectedCType", ffi.float_from_int, 42, 1)
    assert_fails("FfiFloatfromintCtypeExpectedCType", ffi.float_from_int, "float", 1)
    assert_fails("FfiFloatfromintNotFloatType", ffi.float_from_int, int32_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", ffi.float_from_int, int32_ptr_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", ffi.float_from_int, color_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", ffi.float_from_int, point2_t, 1)
    -- source must be integer/enum/bool cdata or Lua number/boolean
    assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, "nope")
    assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, {})
    assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, function() end)
    do
      local fc = (function()
        return f32(1.5)
      end)()
      assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, fc)
    end
    do
      local pc = ffi.cdata(point2_t)
      assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, pc)
    end
    do
      local pp = ffi.cdata(int32_ptr_t)
      assert_fails("FfiFloatfromintExpectedInteger", ffi.float_from_int, float32_t, pp)
    end
  end
  io.stderr:write("[ok] ffi.float_from_int error cases\n")
end
