dofile("../common.lua")


function build:testSuite()
  -- band / bor / bxor / bnot
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_band(u64(0xFF), u64(0x0F))), 0x0F, "uint64_band(0xFF, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_band(u64(0), u64(0xFFFF))), 0, "uint64_band(0, x)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_bor(u64(0xF0), u64(0x0F))), 0xFF, "uint64_bor(0xF0, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_bxor(u64(0xFF), u64(0x0F))), 0xF0, "uint64_bxor(0xFF, 0x0F)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_bxor(u64(0xAA), u64(0xAA))), 0, "uint64_bxor same")

  -- bnot(0) == UINT64_MAX
  local u64_max = u64_from_str("18446744073709551615")
  assert_u64_eq(mana.ffi.uint64_bnot(u64(0)), u64_max, "uint64_bnot(0) == MAX")
  assert_u64_eq(mana.ffi.uint64_bnot(u64_max), u64(0), "uint64_bnot(MAX) == 0")

  -- shifts; shr is logical (zero-fill)
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(1), u64(0))), 1, "uint64_shl(1,0)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(1), u64(3))), 8, "uint64_shl(1,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(1), u64(10))), 1024, "uint64_shl(1,10)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(5), u64(64))), 5, "uint64_shl(5,64) count mod 64")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(1), u64(65))), 2, "uint64_shl(1,65)")

  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shr(u64(8), u64(1))), 4, "uint64_shr(8,1)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shr(u64(8), u64(3))), 1, "uint64_shr(8,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shr(u64(16), u64(64))), 16, "uint64_shr(16,64) count mod 64")

  -- logical shr of high bit: 2^63 >> 1 == 2^62 (not sign-extended)
  local two63 = u64_from_str("9223372036854775808")
  local two62 = u64_from_str("4611686018427387904")
  assert_u64_eq(mana.ffi.uint64_shr(two63, u64(1)), two62, "uint64_shr(2^63,1) logical")
  assert_u64_eq(mana.ffi.uint64_shr(two63, u64(63)), u64(1), "uint64_shr(2^63,63) == 1")
  assert_u64_eq(mana.ffi.uint64_shr(u64_max, u64(1)), u64_from_str("9223372036854775807"), "uint64_shr(MAX,1)")
  assert_u64_eq(mana.ffi.uint64_shr(u64_max, u64(63)), u64(1), "uint64_shr(MAX,63) == 1")

  -- shl into high bit
  assert_u64_eq(mana.ffi.uint64_shl(u64(1), u64(63)), two63, "uint64_shl(1,63) == 2^63")
  -- shl out of range wraps off the top
  assert_u64_eq(mana.ffi.uint64_shl(u64(1), u64(64)), u64(1), "uint64_shl(1,64) mod 64 == 0")

  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shl(u64(1), u64(4))), 16, "uint64_shl(cdata, cdata)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_shr(u64(16), u64(2))), 4, "uint64_shr(cdata, cdata)")

  -- result type
  local r = mana.ffi.uint64_band(u64(1), u64(1))
  assert_true(mana.ffi.is_cdata(r), "uint64_band result is cdata")
  local info = mana.ffi.static_type_info(mana.ffi.type_of(r))
  assert_true(info ~= nil and info.kind == "int" and info.size == 8, "uint64_band result is 8-byte int")

  io.stderr:write("[ok] mana.ffi.uint64* bitwise positive cases\n")

  -- Error cases
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_band, u64(1))
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_bor)
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_bnot)
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_shl, u64(1))
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_shr)

  -- Lua numbers rejected
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_band, 1, 1)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_bor, 1, u64(2))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_shl, u64(1), 1)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_shr, 8, u64(1))

  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_band, "x", u64(1))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_bor, u64(1), {})
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_bxor, 1.5, u64(2))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_bnot, true)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_shl, u64(1), "nope")

  -- wrong cdata types
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_band, i64(1), u64(1))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_shl, i(1), u64(1))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_bnot, i64(0))

  io.stderr:write("[ok] mana.ffi.uint64* bitwise error cases\n")
end
