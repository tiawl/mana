dofile("../common.lua")


function build:testSuite()
  -- band / bor / bxor / bnot with small values
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_band(i64(0xFF), i64(0x0F))), 0x0F, "int64_band(0xFF, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_band(i64(0), i64(0xFFFF))), 0, "int64_band(0, x)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bor(i64(0xF0), i64(0x0F))), 0xFF, "int64_bor(0xF0, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bor(i64(0), i64(0))), 0, "int64_bor(0,0)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bxor(i64(0xFF), i64(0x0F))), 0xF0, "int64_bxor(0xFF, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bxor(i64(0xAA), i64(0xAA))), 0, "int64_bxor same")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bnot(i64(0))), -1, "int64_bnot(0) == -1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bnot(i64(-1))), 0, "int64_bnot(-1) == 0")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_bnot(i64(0x0F))), mana.ffi.number_from_int(mana.ffi.int64_bxor(i64(0x0F), i64(-1))), "int64_bnot(x) == x xor -1")

  -- shifts (count mod 64); shr is arithmetic
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(1), i64(0))), 1, "int64_shl(1,0)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(1), i64(3))), 8, "int64_shl(1,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(1), i64(10))), 1024, "int64_shl(1,10)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(3), i64(2))), 12, "int64_shl(3,2)")
  -- shift count mod 64: 64 == 0
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(5), i64(64))), 5, "int64_shl(5,64) count mod 64")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(1), i64(65))), 2, "int64_shl(1,65) == shl 1")

  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(8), i64(1))), 4, "int64_shr(8,1)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(8), i64(3))), 1, "int64_shr(8,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(-8), i64(1))), -4, "int64_shr(-8,1) arithmetic")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(-1), i64(1))), -1, "int64_shr(-1,1) sign-extends")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(-1), i64(63))), -1, "int64_shr(-1,63) still -1")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(16), i64(64))), 16, "int64_shr(16,64) count mod 64")

  -- cdata shift count
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shl(i64(1), i64(4))), 16, "int64_shl(cdata, cdata)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.int64_shr(i64(-16), i64(2))), -4, "int64_shr(cdata, cdata) arithmetic")

  -- full-range bit patterns
  local i64_min = i64_from_str("-9223372036854775808")  -- 1 << 63
  local i64_max = i64_from_str("9223372036854775807")   -- ~MIN
  local neg1 = i64(-1)
  local zero = i64(0)
  local one = i64(1)

  assert_i64_eq(mana.ffi.int64_band(i64_min, neg1), i64_min, "int64_band(MIN, -1) == MIN")
  assert_i64_eq(mana.ffi.int64_bor(i64_min, i64_max), neg1, "int64_bor(MIN, MAX) == -1")
  assert_i64_eq(mana.ffi.int64_bxor(i64_min, i64_min), zero, "int64_bxor(MIN, MIN) == 0")
  assert_i64_eq(mana.ffi.int64_bnot(i64_min), i64_max, "int64_bnot(MIN) == MAX")
  assert_i64_eq(mana.ffi.int64_bnot(i64_max), i64_min, "int64_bnot(MAX) == MIN")

  -- shl into sign bit
  assert_i64_eq(mana.ffi.int64_shl(one, i64(63)), i64_min, "int64_shl(1,63) == MIN")
  -- arithmetic shr of MIN
  assert_i64_eq(mana.ffi.int64_shr(i64_min, one), i64_from_str("-4611686018427387904"), "int64_shr(MIN,1) arithmetic")
  assert_i64_eq(mana.ffi.int64_shr(i64_min, i64(63)), neg1, "int64_shr(MIN,63) == -1")

  -- result type
  local r = mana.ffi.int64_band(i64(1), i64(1))
  assert_true(mana.ffi.is_cdata(r), "int64_band result is cdata")
  local info = mana.ffi.static_type_info(mana.ffi.type_of(r))
  assert_true(info ~= nil and info.kind == "int" and info.size == 8, "int64_band result is 8-byte int")

  io.stderr:write("[ok] mana.ffi.int64* bitwise positive cases\n")

  -- Error cases
  assert_fails("FfiInt64MissingArgs", mana.ffi.int64_band, i64(1))
  assert_fails("FfiInt64MissingArgs", mana.ffi.int64_bor)
  assert_fails("FfiInt64MissingArgs", mana.ffi.int64_bnot)
  assert_fails("FfiInt64MissingArgs", mana.ffi.int64_shl, i64(1))
  assert_fails("FfiInt64MissingArgs", mana.ffi.int64_shr)

  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_band, "x", i64(1))
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_bor, i64(1), {})
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_bxor, 1.5, i64(2))
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_bnot, true)
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_shl, i64(1), "nope")
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_shr, {}, i64(1))

  -- wrong cdata types
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_band, u64(1), i64(1))
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_shl, i(1), i64(1))
  assert_fails("FfiInt64ExpectedInt64", mana.ffi.int64_bnot, u64(0))

  io.stderr:write("[ok] mana.ffi.int64* bitwise error cases\n")
end
