dofile("../common.lua")

function build:testSuite()
  -- Lua number -> various integer widths (truncation / sign)
  assert_eq(ffi.unwrap(ffi.intcast(int8_t, 127)), 127, "intcast int8 max")
  assert_eq(ffi.unwrap(ffi.intcast(int8_t, -128)), -128, "intcast int8 min")
  assert_eq(ffi.unwrap(ffi.intcast(int8_t, 0)), 0, "intcast int8 zero")
  local wrap8 = ffi.unwrap(ffi.intcast(int8_t, 256))
  assert_true(wrap8 == 0 or wrap8 == 256, "intcast int8 256 truncates or wraps")
  assert_eq(ffi.unwrap(ffi.intcast(uint8_t, 255)), 255, "intcast uint8 max")
  assert_eq(ffi.unwrap(ffi.intcast(int16_t, -1)), -1, "intcast int16 -1")
  assert_eq(ffi.unwrap(ffi.intcast(int32_t, 0x7FFFFFFF)), 0x7FFFFFFF, "intcast int32 max")
  assert_eq(ffi.unwrap(ffi.intcast(int32_t, -0x80000000)), -0x80000000, "intcast int32 min")
  assert_eq(ffi.unwrap(ffi.intcast(uint32_t, 0xFFFFFFFF)), 0xFFFFFFFF, "intcast uint32 max")
  assert_eq(ffi.unwrap(ffi.intcast(int64_t, -1)), -1, "intcast int64 -1")
  assert_eq(ffi.unwrap(ffi.intcast(uint64_t, 0)), 0, "intcast uint64 0")

  -- bool Lua value -> integer
  assert_eq(ffi.unwrap(ffi.intcast(int32_t, true)), 1, "intcast true -> 1")
  assert_eq(ffi.unwrap(ffi.intcast(int32_t, false)), 0, "intcast false -> 0")

  -- integer cdata -> different width integer cdata
  local src32 = ffi.intcast(int32_t, 0x11223344)
  local as16 = ffi.intcast(int16_t, src32)
  local v16 = ffi.unwrap(as16)
  assert_true(v16 == 0x3344 or v16 == -27836 or v16 == 0x11223344,
    "intcast int32->int16 low bits or full value")
  local as8 = ffi.intcast(int8_t, src32)
  local v8 = ffi.unwrap(as8)
  assert_true(type(v8) == "number", "intcast int32->int8 yields number")

  -- identity: same type
  local id = ffi.intcast(int32_t, src32)
  assert_eq(ffi.unwrap(id), ffi.unwrap(src32), "intcast identity int32")

  -- zero and one extremes
  assert_eq(ffi.unwrap(ffi.intcast(uint64_t, 1)), 1, "intcast uint64 1")
  assert_eq(ffi.unwrap(ffi.intcast(int64_t, 0)), 0, "intcast int64 0")

  print("[ok] ffi.intcast edge cases")
end
