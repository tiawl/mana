dofile("../common.lua")

function build:testSuite()
  assert_near(ffi.number_from_float(ffi.float_cast(float32_t, 0.0)), 0.0, 1e-7, "float_cast 0")
  assert_near(ffi.number_from_float(ffi.float_cast(float32_t, -0.0)), 0.0, 1e-7, "float_cast -0")
  assert_near(ffi.number_from_float(ffi.float_cast(float32_t, 1.5)), 1.5, 1e-6, "float_cast 1.5")
  assert_near(ffi.number_from_float(ffi.float_cast(float32_t, -2.25)), -2.25, 1e-6, "float_cast -2.25")
  assert_near(ffi.number_from_float(ffi.float_cast(float64_t, 3.141592653589793)), 3.141592653589793, 1e-12, "float_cast double pi")
  assert_near(ffi.number_from_float(ffi.float_cast(float64_t, 1e-300)), 1e-300, 1e-310, "float_cast double tiny")
  assert_near(ffi.number_from_float(ffi.float_cast(float64_t, 1e300)), 1e300, 1e290, "float_cast double huge")

  -- float cdata -> double cdata
  local f32 = ffi.float_cast(float32_t, 2.5)
  local f64 = ffi.float_cast(float64_t, f32)
  assert_near(ffi.number_from_float(f64), 2.5, 1e-6, "float_cast float->double")

  -- double -> float (precision loss acceptable)
  local d_pi = ffi.float_cast(float64_t, 3.141592653589793)
  local f_pi = ffi.float_cast(float32_t, d_pi)
  assert_near(ffi.number_from_float(f_pi), 3.1415927, 1e-5, "float_cast double->float")

  -- +inf / -inf / NaN if representable
  local pos_inf = ffi.float_cast(float64_t, 1.0 / 0.0)
  local neg_inf = ffi.float_cast(float64_t, -1.0 / 0.0)
  local nan_v = ffi.float_cast(float64_t, 0.0 / 0.0)
  assert_true(ffi.number_from_float(pos_inf) == 1.0 / 0.0, "float_cast +inf")
  assert_true(ffi.number_from_float(neg_inf) == -1.0 / 0.0, "float_cast -inf")
  assert_true(ffi.number_from_float(nan_v) ~= ffi.number_from_float(nan_v), "float_cast nan is nan")

  io.stderr:write("[ok] ffi.float_cast edge cases\n")

  do
    assert_fails("FfiFloatcastMissingArgs", ffi.float_cast)
    assert_fails("FfiFloatcastMissingArgs", ffi.float_cast, float32_t)
    assert_fails("FfiFloatcastCtypeExpectedCType", ffi.float_cast, 42, 0)
    assert_fails("FfiFloatcastCtypeExpectedCType", ffi.float_cast, "float", 0)
    assert_fails("FfiFloatcastCtypeExpectedCType", ffi.float_cast, {}, 1.0)
    assert_fails("FfiFloatcastNotFloatType", ffi.float_cast, int32_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", ffi.float_cast, int32_ptr_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", ffi.float_cast, color_t, 1.0)
    assert_fails("FfiFloatcastNotFloatType", ffi.float_cast, point2_t, 1.0)
  end

  io.stderr:write("[ok] ffi.float_cast error cases\n")
end
