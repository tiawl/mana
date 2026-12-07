dofile("../common.lua")

function build:testSuite()
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, 0)), 0.0, 1e-7, "floatfromint 0")
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, 42)), 42.0, 1e-5, "floatfromint 42")
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, -7)), -7.0, 1e-5, "floatfromint -7")
  assert_near(ffi.unwrap(ffi.floatfromint(float64_t, 1)), 1.0, 1e-15, "floatfromint 1 -> double")
  assert_near(ffi.unwrap(ffi.floatfromint(float64_t, -1)), -1.0, 1e-15, "floatfromint -1 -> double")

  -- from integer cdata
  local ic = ffi.intcast(int32_t, 100)
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, ic)), 100.0, 1e-4, "floatfromint from int cdata")

  -- from bool
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, true)), 1.0, 1e-7, "floatfromint true")
  assert_near(ffi.unwrap(ffi.floatfromint(float32_t, false)), 0.0, 1e-7, "floatfromint false")

  -- from enum cdata
  local er = ffi.enumfromint(color_t, 4)
  assert_near(ffi.unwrap(ffi.floatfromint(float64_t, er)), 4.0, 1e-12, "floatfromint from enum")

  -- large integer that loses precision in float32
  local bigi = ffi.floatfromint(float32_t, 16777217)  -- 2^24+1
  assert_true(type(ffi.unwrap(bigi)) == "number", "floatfromint large int yields number")

  print("[ok] ffi.floatfromint edge cases")
end
