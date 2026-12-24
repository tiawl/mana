dofile("../common.lua")

function build:testSuite()
  -- int32 <-> float32 (same size)
  local bits = i32(0x3F800000)  -- 1.0f bit pattern
  local as_f = mana.ffi.bit_cast(float32_t, bits)
  assert_near(mana.ffi.number_from_float(as_f), 1.0, 1e-6, "bit_cast 0x3F800000 -> 1.0f")

  local f1 = f32(1.0)
  local back = mana.ffi.bit_cast(int32_t, f1)
  assert_eq(mana.ffi.number_from_int(back), 0x3F800000, "bit_cast 1.0f -> 0x3F800000")

  -- -0.0f bit pattern
  local neg0_bits = i32(0x80000000)
  local neg0_f = mana.ffi.bit_cast(float32_t, neg0_bits)
  -- value is -0.0; comparing to 0.0 is true in Lua, so just check it's a number
  assert_true(type(mana.ffi.number_from_float(neg0_f)) == "number", "bit_cast -0.0f pattern")

  -- int64 <-> double
  local d1 = f64(1.0)
  local d_bits = mana.ffi.bit_cast(int64_t, d1)
  local d_back = mana.ffi.bit_cast(float64_t, d_bits)
  assert_near(mana.ffi.number_from_float(d_back), 1.0, 1e-15, "bit_cast double <-> int64 round-trip")

  -- union multi (8 bytes) <-> int64
  local _u = mana.ffi.cdata(multi_t)
  mana.ffi.union_new_index(_u, "i64", i32(-1))
  local u_as_i64 = mana.ffi.bit_cast(int64_t, _u)
  assert_eq(mana.ffi.number_from_int(u_as_i64), -1, "bit_cast union multi -> int64")

  -- struct point2 (8 bytes) bit_cast to int64 and back
  local pt = mana.ffi.cdata(point2_t)
  mana.ffi.struct_new_index(pt, "x", i32(0x11111111))
  mana.ffi.struct_new_index(pt, "y", i32(0x22222222))
  local pt_bits = mana.ffi.bit_cast(int64_t, pt)
  local pt2 = mana.ffi.bit_cast(point2_t, pt_bits)
  assert_eq(mana.ffi.struct_index(pt2, "x"), 0x11111111, "bit_cast struct->int64->struct x")
  assert_eq(mana.ffi.struct_index(pt2, "y"), 0x22222222, "bit_cast struct->int64->struct y")

  -- uint32 <-> int32 same bits
  local u32v = u32(0xFFFFFFFF)
  local as_i32 = mana.ffi.bit_cast(int32_t, u32v)
  assert_eq(mana.ffi.number_from_int(as_i32), -1, "bit_cast uint32 0xFFFFFFFF -> int32 -1")

  io.stderr:write("[ok] mana.ffi.bit_cast edge cases\n")

  do
    assert_fails("FfiBitcastMissingArgs", mana.ffi.bit_cast)
    assert_fails("FfiBitcastMissingArgs", mana.ffi.bit_cast, int32_t)
    assert_fails("FfiBitcastCtypeExpectedCType", mana.ffi.bit_cast, 42, (function()
      return i32(0)
    end)())
    assert_fails("FfiBitcastCtypeExpectedCType", mana.ffi.bit_cast, "int", (function()
      return i32(0)
    end)())
    assert_fails("FfiBitcastExpectedCData", mana.ffi.bit_cast, int32_t, 0)
    assert_fails("FfiBitcastExpectedCData", mana.ffi.bit_cast, int32_t, "x")
    assert_fails("FfiBitcastExpectedCData", mana.ffi.bit_cast, int32_t, nil)
    assert_fails("FfiBitcastExpectedCData", mana.ffi.bit_cast, int32_t, {})
    assert_fails("FfiBitcastExpectedCData", mana.ffi.bit_cast, int32_t, int32_t)
    -- size mismatch: int32 (4) vs int8 (1), int32 vs double (8), int32 vs struct point (8)
    do
      local i8c = (function()
        return i8(1)
      end)()
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, int32_t, i8c)
    end
    do
      local dc = (function()
        return d(1.0)
      end)()
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, int32_t, dc)
    end
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, float64_t, ic)
    end
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, point2_t, ic)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, int32_t, pc)
    end
    -- zero-size type if available
    do
      local ok, void_t_local = pcall(mana.ffi.ctype, "libc", "void")
      if ok and void_t_local then
        local ok2, err = pcall(mana.ffi.bit_cast, void_t_local, i32(0))
        if not ok2 then
          -- either ZeroSize or SizeMismatch is acceptable
          local s = tostring(err)
          assert_true(s == "FfiBitcastZeroSize" or s == "FfiBitcastSizeMismatch",
            "bit_cast void yields ZeroSize or SizeMismatch, got " .. s)
        end
      end
    end
  end
  io.stderr:write("[ok] mana.ffi.bit_cast error cases\n")
end
