dofile("../common.lua")

function build:testSuite()
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float32_t, 0.0)), 0.0, 1e-7, "float_cast 0")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float32_t, -0.0)), 0.0, 1e-7, "float_cast -0")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float32_t, 1.5)), 1.5, 1e-6, "float_cast 1.5")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float32_t, -2.25)), -2.25, 1e-6, "float_cast -2.25")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float64_t, 3.141592653589793)), 3.141592653589793, 1e-12, "float_cast double pi")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float64_t, 1e-300)), 1e-300, 1e-310, "float_cast double tiny")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_cast(float64_t, 1e300)), 1e300, 1e290, "float_cast double huge")

  -- float cdata -> double cdata
  local _f32 = mana.ffi.float_cast(float32_t, 2.5)
  local _f64 = mana.ffi.float_cast(float64_t, _f32)
  assert_near(mana.ffi.number_from_float(_f64), 2.5, 1e-6, "float_cast float->double")

  -- double -> float (precision loss acceptable)
  local d_pi = mana.ffi.float_cast(float64_t, 3.141592653589793)
  local f_pi = mana.ffi.float_cast(float32_t, d_pi)
  assert_near(mana.ffi.number_from_float(f_pi), 3.1415927, 1e-5, "float_cast double->float")

  -- +inf / -inf / NaN if representable
  local pos_inf = mana.ffi.float_cast(float64_t, 1.0 / 0.0)
  local neg_inf = mana.ffi.float_cast(float64_t, -1.0 / 0.0)
  local nan_v = mana.ffi.float_cast(float64_t, 0.0 / 0.0)
  assert_true(mana.ffi.number_from_float(pos_inf) == 1.0 / 0.0, "float_cast +inf")
  assert_true(mana.ffi.number_from_float(neg_inf) == -1.0 / 0.0, "float_cast -inf")
  assert_true(mana.ffi.number_from_float(nan_v) ~= mana.ffi.number_from_float(nan_v), "float_cast nan is nan")

  io.stderr:write("[ok] mana.ffi.float_cast edge cases\n")

  do
    assert_fails("FfiFloatcastMissingArgs", mana.ffi.float_cast)
    assert_fails("FfiFloatcastMissingArgs", mana.ffi.float_cast, float32_t)
    assert_fails("FfiFloatcastCtypeExpectedCType", mana.ffi.float_cast, 42, 0)
    assert_fails("FfiFloatcastCtypeExpectedCType", mana.ffi.float_cast, "float", 0)
    assert_fails("FfiFloatcastCtypeExpectedCType", mana.ffi.float_cast, {}, 1.0)
    assert_fails("FfiFloatcastNotFloatType", mana.ffi.float_cast, int32_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", mana.ffi.float_cast, int32_ptr_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", mana.ffi.float_cast, color_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", mana.ffi.float_cast, point2_t, 1.0)
  end

  io.stderr:write("[ok] mana.ffi.float_cast error cases\n")

  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float32_t, i32(0))), 0.0, 1e-7, "float_from_int 0")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float32_t, i32(42))), 42.0, 1e-5, "float_from_int 42")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float32_t, i32(-7))), -7.0, 1e-5, "float_from_int -7")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float64_t, i32(1))), 1.0, 1e-15, "float_from_int 1 -> double")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float64_t, i32(-1))), -1.0, 1e-15, "float_from_int -1 -> double")

  -- from bool
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float32_t, bool(true))), 1.0, 1e-7, "float_from_int true")
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float32_t, bool(false))), 0.0, 1e-7, "float_from_int false")

  -- from enum cdata
  local er = mana.ffi.enum_from_int(color_t, i32(4))
  assert_near(mana.ffi.number_from_float(mana.ffi.float_from_int(float64_t, mana.ffi.int_from_enum(er))), 4.0, 1e-12, "float_from_int from enum")

  -- large integer that loses precision in float32
  local bigi = mana.ffi.float_from_int(float32_t, i32(16777217))  -- 2^24+1
  assert_true(type(mana.ffi.number_from_float(bigi)) == "number", "float_from_int large int yields number")

  io.stderr:write("[ok] mana.ffi.float_from_int edge cases\n")

  do
    assert_fails("FfiFloatfromintMissingArgs", mana.ffi.float_from_int)
    assert_fails("FfiFloatfromintMissingArgs", mana.ffi.float_from_int, float32_t)
    assert_fails("FfiFloatfromintCtypeExpectedCType", mana.ffi.float_from_int, 42, 1)
    assert_fails("FfiFloatfromintCtypeExpectedCType", mana.ffi.float_from_int, "float", 1)
    assert_fails("FfiFloatfromintNotFloatType", mana.ffi.float_from_int, int32_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", mana.ffi.float_from_int, int32_ptr_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", mana.ffi.float_from_int, color_t, 1)
    assert_fails("FfiFloatfromintNotFloatType", mana.ffi.float_from_int, point2_t, 1)
    -- source must be integer/enum/bool cdata or Lua number/boolean
    assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, "nope")
    assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, {})
    assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, function() end)
    do
      local fc = (function()
        return f32(1.5)
      end)()
      assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, fc)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, pc)
    end
    do
      local pp = mana.ffi.cdata(int32_ptr_t)
      assert_fails("FfiFloatfromintExpectedInteger", mana.ffi.float_from_int, float32_t, pp)
    end
  end
  io.stderr:write("[ok] mana.ffi.float_from_int error cases\n")

  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, f32(0.0))), 0, "int_from_float 0.0")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, f32(3.9))), 3, "int_from_float truncates toward zero positive")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, f32(-3.9))), -3, "int_from_float truncates toward zero negative")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, f32(42.0))), 42, "int_from_float exact")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int8_t, f32(127.7))), 127, "int_from_float to int8")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int8_t, f32(-128.1))), -128, "int_from_float to int8 min")

  -- from float cdata
  local fsrc = f32(9.75)
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, fsrc)), 9, "int_from_float from float cdata")
  local dsrc = f64(-7.25)
  assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_float(int32_t, dsrc)), -7, "int_from_float from double cdata")

  -- very large magnitude (implementation-defined truncation)
  local bigf = mana.ffi.int_from_float(int32_t, d(1e20))
  assert_true(type(mana.ffi.number_from_int(bigf)) == "number", "int_from_float huge yields number")

  io.stderr:write("[ok] mana.ffi.int_from_float edge cases\n")

  do
    assert_fails("FfiIntfromfloatMissingArgs", mana.ffi.int_from_float)
    assert_fails("FfiIntfromfloatMissingArgs", mana.ffi.int_from_float, int2_t)
    assert_fails("FfiIntfromfloatCtypeExpectedCType", mana.ffi.int_from_float, 42, 1.0)
    assert_fails("FfiIntfromfloatCtypeExpectedCType", mana.ffi.int_from_float, "int", 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", mana.ffi.int_from_float, float32_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", mana.ffi.int_from_float, float64_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", mana.ffi.int_from_float, int32_ptr_t, 1.0)
    assert_fails("FfiIntfromfloatNotIntegerType", mana.ffi.int_from_float, point2_t, 1.0)
    -- source must be float / Lua number
    assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, "nope")
    assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, {})
    assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, true)
    assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, function() end)
    do
      local ic = (function()
        return i32(5)
      end)()
      assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, ic)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiIntfromfloatExpectedFloat", mana.ffi.int_from_float, int32_t, pc)
    end
  end
  io.stderr:write("[ok] mana.ffi.int_from_float error cases\n")

  io.stderr:write("[ok] mana.ffi.float_cast / mana.ffi.float_from_int / mana.ffi.int_from_float\n")
end
