dofile("../common.lua")

function build:testSuite()
  assert_near(ffi.unwrap(ffi.floatcast(float32_t, 0.0)), 0.0, 1e-7, "floatcast 0")
  assert_near(ffi.unwrap(ffi.floatcast(float32_t, -0.0)), 0.0, 1e-7, "floatcast -0")
  assert_near(ffi.unwrap(ffi.floatcast(float32_t, 1.5)), 1.5, 1e-6, "floatcast 1.5")
  assert_near(ffi.unwrap(ffi.floatcast(float32_t, -2.25)), -2.25, 1e-6, "floatcast -2.25")
  assert_near(ffi.unwrap(ffi.floatcast(float64_t, 3.141592653589793)), 3.141592653589793, 1e-12, "floatcast double pi")
  assert_near(ffi.unwrap(ffi.floatcast(float64_t, 1e-300)), 1e-300, 1e-310, "floatcast double tiny")
  assert_near(ffi.unwrap(ffi.floatcast(float64_t, 1e300)), 1e300, 1e290, "floatcast double huge")

  -- float cdata -> double cdata
  local f32 = ffi.floatcast(float32_t, 2.5)
  local f64 = ffi.floatcast(float64_t, f32)
  assert_near(ffi.unwrap(f64), 2.5, 1e-6, "floatcast float->double")

  -- double -> float (precision loss acceptable)
  local d_pi = ffi.floatcast(float64_t, 3.141592653589793)
  local f_pi = ffi.floatcast(float32_t, d_pi)
  assert_near(ffi.unwrap(f_pi), 3.1415927, 1e-5, "floatcast double->float")

  -- +inf / -inf / NaN if representable
  local pos_inf = ffi.floatcast(float64_t, 1.0 / 0.0)
  local neg_inf = ffi.floatcast(float64_t, -1.0 / 0.0)
  local nan_v = ffi.floatcast(float64_t, 0.0 / 0.0)
  assert_true(ffi.unwrap(pos_inf) == 1.0 / 0.0, "floatcast +inf")
  assert_true(ffi.unwrap(neg_inf) == -1.0 / 0.0, "floatcast -inf")
  assert_true(ffi.unwrap(nan_v) ~= ffi.unwrap(nan_v), "floatcast nan is nan")

  print("[ok] ffi.floatcast edge cases")
end
