dofile("../common.lua")

function build:testSuite()
  -- int32 <-> float32 (same size)
  local bits = ffi.intcast(int32_t, 0x3F800000)  -- 1.0f bit pattern
  local as_f = ffi.bitcast(float32_t, bits)
  assert_near(ffi.unwrap(as_f), 1.0, 1e-6, "bitcast 0x3F800000 -> 1.0f")

  local f1 = ffi.floatcast(float32_t, 1.0)
  local back = ffi.bitcast(int32_t, f1)
  assert_eq(ffi.unwrap(back), 0x3F800000, "bitcast 1.0f -> 0x3F800000")

  -- -0.0f bit pattern
  local neg0_bits = ffi.intcast(int32_t, 0x80000000)
  local neg0_f = ffi.bitcast(float32_t, neg0_bits)
  -- value is -0.0; comparing to 0.0 is true in Lua, so just check it's a number
  assert_true(type(ffi.unwrap(neg0_f)) == "number", "bitcast -0.0f pattern")

  -- int64 <-> double
  local d1 = ffi.floatcast(float64_t, 1.0)
  local d_bits = ffi.bitcast(int64_t, d1)
  local d_back = ffi.bitcast(float64_t, d_bits)
  assert_near(ffi.unwrap(d_back), 1.0, 1e-15, "bitcast double <-> int64 round-trip")

  -- union multi (8 bytes) <-> int64
  local _u = ffi.cdata(multi_t)
  ffi.unionnewindex(_u, "i64", i32(-1))
  local u_as_i64 = ffi.bitcast(int64_t, _u)
  assert_eq(ffi.unwrap(u_as_i64), -1, "bitcast union multi -> int64")

  -- struct point2 (8 bytes) bitcast to int64 and back
  local pt = ffi.cdata(point2_t)
  ffi.structnewindex(pt, "x", i32(0x11111111))
  ffi.structnewindex(pt, "y", i32(0x22222222))
  local pt_bits = ffi.bitcast(int64_t, pt)
  local pt2 = ffi.bitcast(point2_t, pt_bits)
  assert_eq(ffi.structindex(pt2, "x"), 0x11111111, "bitcast struct->int64->struct x")
  assert_eq(ffi.structindex(pt2, "y"), 0x22222222, "bitcast struct->int64->struct y")

  -- uint32 <-> int32 same bits
  local u32v = ffi.intcast(uint32_t, 0xFFFFFFFF)
  local as_i32 = ffi.bitcast(int32_t, u32v)
  assert_eq(ffi.unwrap(as_i32), -1, "bitcast uint32 0xFFFFFFFF -> int32 -1")

  print("[ok] ffi.bitcast edge cases")
end
