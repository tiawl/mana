dofile("../common.lua")

function build:testSuite()
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, 0.0)), 0, "intfromfloat 0.0")
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, 3.9)), 3, "intfromfloat truncates toward zero positive")
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, -3.9)), -3, "intfromfloat truncates toward zero negative")
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, 42.0)), 42, "intfromfloat exact")
  assert_eq(ffi.unwrap(ffi.intfromfloat(int8_t, 127.7)), 127, "intfromfloat to int8")
  assert_eq(ffi.unwrap(ffi.intfromfloat(int8_t, -128.1)), -128, "intfromfloat to int8 min")

  -- from float cdata
  local fsrc = ffi.floatcast(float32_t, 9.75)
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, fsrc)), 9, "intfromfloat from float cdata")
  local dsrc = ffi.floatcast(float64_t, -7.25)
  assert_eq(ffi.unwrap(ffi.intfromfloat(int32_t, dsrc)), -7, "intfromfloat from double cdata")

  -- very large magnitude (implementation-defined truncation)
  local bigf = ffi.intfromfloat(int32_t, 1e20)
  assert_true(type(ffi.unwrap(bigf)) == "number", "intfromfloat huge yields number")

  print("[ok] ffi.intfromfloat edge cases")
end
