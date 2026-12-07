dofile("../common.lua")

local function assert_fails(err_id, fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then
    error("expected failure " .. tostring(err_id) .. " but call succeeded")
  end
  local got = tostring(err)
  if got ~= err_id and not got:find(err_id, 1, true) then
    error("expected failure with " .. err_id .. " but got " .. got)
  end
  print(string.format("  [ok] fails with %s", err_id))
end

local function i64_from_str(s)
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local v = ffi.call(ffi.C.libc.strtoll, cstr(s), ffi.addressof(endptr), i(10))
  assert_true(v ~= nil, "strtoll(" .. s .. ") non-nil")
  return ffi.intcast(int64_t, v)
end

local function assert_i64_eq(actual, expected, msg)
  assert_true(ffi.int64eq(actual, expected) == true, msg)
end

function build:testSuite()
  -- band / bor / bxor / bnot with small values
  assert_eq(ffi.unwrap(ffi.int64band(i64(0xFF), i64(0x0F))), 0x0F, "int64band(0xFF, 0x0F)")
  assert_eq(ffi.unwrap(ffi.int64band(i64(0), i64(0xFFFF))), 0, "int64band(0, x)")
  assert_eq(ffi.unwrap(ffi.int64bor(i64(0xF0), i64(0x0F))), 0xFF, "int64bor(0xF0, 0x0F)")
  assert_eq(ffi.unwrap(ffi.int64bor(i64(0), i64(0))), 0, "int64bor(0,0)")
  assert_eq(ffi.unwrap(ffi.int64bxor(i64(0xFF), i64(0x0F))), 0xF0, "int64bxor(0xFF, 0x0F)")
  assert_eq(ffi.unwrap(ffi.int64bxor(i64(0xAA), i64(0xAA))), 0, "int64bxor same")
  assert_eq(ffi.unwrap(ffi.int64bnot(i64(0))), -1, "int64bnot(0) == -1")
  assert_eq(ffi.unwrap(ffi.int64bnot(i64(-1))), 0, "int64bnot(-1) == 0")
  assert_eq(ffi.unwrap(ffi.int64bnot(i64(0x0F))), ffi.unwrap(ffi.int64bxor(i64(0x0F), i64(-1))), "int64bnot(x) == x xor -1")

  -- shifts (count mod 64); shr is arithmetic
  assert_eq(ffi.unwrap(ffi.int64shl(i64(1), i64(0))), 1, "int64shl(1,0)")
  assert_eq(ffi.unwrap(ffi.int64shl(i64(1), i64(3))), 8, "int64shl(1,3)")
  assert_eq(ffi.unwrap(ffi.int64shl(i64(1), i64(10))), 1024, "int64shl(1,10)")
  assert_eq(ffi.unwrap(ffi.int64shl(i64(3), i64(2))), 12, "int64shl(3,2)")
  -- shift count mod 64: 64 == 0
  assert_eq(ffi.unwrap(ffi.int64shl(i64(5), i64(64))), 5, "int64shl(5,64) count mod 64")
  assert_eq(ffi.unwrap(ffi.int64shl(i64(1), i64(65))), 2, "int64shl(1,65) == shl 1")

  assert_eq(ffi.unwrap(ffi.int64shr(i64(8), i64(1))), 4, "int64shr(8,1)")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(8), i64(3))), 1, "int64shr(8,3)")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(-8), i64(1))), -4, "int64shr(-8,1) arithmetic")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(-1), i64(1))), -1, "int64shr(-1,1) sign-extends")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(-1), i64(63))), -1, "int64shr(-1,63) still -1")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(16), i64(64))), 16, "int64shr(16,64) count mod 64")

  -- cdata shift count
  assert_eq(ffi.unwrap(ffi.int64shl(i64(1), i64(4))), 16, "int64shl(cdata, cdata)")
  assert_eq(ffi.unwrap(ffi.int64shr(i64(-16), i64(2))), -4, "int64shr(cdata, cdata) arithmetic")

  -- full-range bit patterns
  local i64_min = i64_from_str("-9223372036854775808")  -- 1 << 63
  local i64_max = i64_from_str("9223372036854775807")   -- ~MIN
  local neg1 = i64(-1)
  local zero = i64(0)
  local one = i64(1)

  assert_i64_eq(ffi.int64band(i64_min, neg1), i64_min, "int64band(MIN, -1) == MIN")
  assert_i64_eq(ffi.int64bor(i64_min, i64_max), neg1, "int64bor(MIN, MAX) == -1")
  assert_i64_eq(ffi.int64bxor(i64_min, i64_min), zero, "int64bxor(MIN, MIN) == 0")
  assert_i64_eq(ffi.int64bnot(i64_min), i64_max, "int64bnot(MIN) == MAX")
  assert_i64_eq(ffi.int64bnot(i64_max), i64_min, "int64bnot(MAX) == MIN")

  -- shl into sign bit
  assert_i64_eq(ffi.int64shl(one, i64(63)), i64_min, "int64shl(1,63) == MIN")
  -- arithmetic shr of MIN
  assert_i64_eq(ffi.int64shr(i64_min, one), i64_from_str("-4611686018427387904"), "int64shr(MIN,1) arithmetic")
  assert_i64_eq(ffi.int64shr(i64_min, i64(63)), neg1, "int64shr(MIN,63) == -1")

  -- result type
  local r = ffi.int64band(i64(1), i64(1))
  assert_true(ffi.iscdata(r), "int64band result is cdata")
  local info = ffi.statictypeinfo(ffi.typeof(r))
  assert_true(info ~= nil and info.kind == "int" and info.size == 8, "int64band result is 8-byte int")

  print("[ok] ffi.int64* bitwise positive cases")

  -- Error cases
  assert_fails("FfiInt64MissingArgs", ffi.int64band, i64(1))
  assert_fails("FfiInt64MissingArgs", ffi.int64bor)
  assert_fails("FfiInt64MissingArgs", ffi.int64bnot)
  assert_fails("FfiInt64MissingArgs", ffi.int64shl, i64(1))
  assert_fails("FfiInt64MissingArgs", ffi.int64shr)

  assert_fails("FfiInt64", ffi.int64band, "x", i64(1))
  assert_fails("FfiInt64", ffi.int64bor, i64(1), {})
  assert_fails("FfiInt64", ffi.int64bxor, 1.5, i64(2))
  assert_fails("FfiInt64", ffi.int64bnot, true)
  assert_fails("FfiInt64", ffi.int64shl, i64(1), "nope")
  assert_fails("FfiInt64", ffi.int64shr, {}, i64(1))

  -- wrong cdata types
  assert_fails("FfiInt64", ffi.int64band, u64(1), i64(1))
  assert_fails("FfiInt64", ffi.int64shl, i(1), i64(1))
  assert_fails("FfiInt64", ffi.int64bnot, u64(0))

  print("[ok] ffi.int64* bitwise error cases")
end
