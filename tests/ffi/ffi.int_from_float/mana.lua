dofile("../common.lua")

function build:testSuite()
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, f32(0.0))), 0, "int_from_float 0.0")
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, f32(3.9))), 3, "int_from_float truncates toward zero positive")
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, f32(-3.9))), -3, "int_from_float truncates toward zero negative")
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, f32(42.0))), 42, "int_from_float exact")
  assert_eq(ffi.number_from_int(ffi.int_from_float(int8_t, f32(127.7))), 127, "int_from_float to int8")
  assert_eq(ffi.number_from_int(ffi.int_from_float(int8_t, f32(-128.1))), -128, "int_from_float to int8 min")

  -- from float cdata
  local fsrc = f32(9.75)
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, fsrc)), 9, "int_from_float from float cdata")
  local dsrc = f64(-7.25)
  assert_eq(ffi.number_from_int(ffi.int_from_float(int32_t, dsrc)), -7, "int_from_float from double cdata")

  -- very large magnitude (implementation-defined truncation)
  local bigf = ffi.int_from_float(int32_t, d(1e20))
  assert_true(type(ffi.number_from_int(bigf)) == "number", "int_from_float huge yields number")

  io.stderr:write("[ok] ffi.int_from_float edge cases\n")

  do
    assert_fails("FfiIntfromfloatMissingArgs", ffi.int_from_float)
    assert_fails("FfiIntfromfloatMissingArgs", ffi.int_from_float, int2_t)
    assert_fails("FfiIntfromfloatCtypeExpectedCType", ffi.int_from_float, 42, 1.0)
    assert_fails("FfiIntfromfloatCtypeExpectedCType", ffi.int_from_float, "int", 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", ffi.int_from_float, float32_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", ffi.int_from_float, float64_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", ffi.int_from_float, int32_ptr_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", ffi.int_from_float, point2_t, 1.0)
    -- source must be float / Lua number
    assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, "nope")
    assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, {})
    assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, true)
    assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, function() end)
    do
      local ic = (function()
        return i32(5)
      end)()
      assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, ic)
    end
    do
      local pc = ffi.cdata(point2_t)
      assert_fails("FfiIntfromfloatExpectedFloat", ffi.int_from_float, int32_t, pc)
    end
  end
  io.stderr:write("[ok] ffi.int_from_float error cases\n")
end
