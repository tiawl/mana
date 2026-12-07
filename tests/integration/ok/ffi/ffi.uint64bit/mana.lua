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

local function u64_from_str(s)
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local v = ffi.call(ffi.C.libc.strtoull, cstr(s), ffi.addressof(endptr), i(10))
  assert_true(v ~= nil, "strtoull(" .. s .. ") non-nil")
  return ffi.intcast(uint64_t, v)
end

local function assert_u64_eq(actual, expected, msg)
  assert_true(ffi.uint64eq(actual, expected) == true, msg)
end

function build:testSuite()
  -- band / bor / bxor / bnot
  assert_eq(ffi.unwrap(ffi.uint64band(u64(0xFF), u64(0x0F))), 0x0F, "uint64band(0xFF, 0x0F)")
  assert_eq(ffi.unwrap(ffi.uint64band(u64(0), u64(0xFFFF))), 0, "uint64band(0, x)")
  assert_eq(ffi.unwrap(ffi.uint64bor(u64(0xF0), u64(0x0F))), 0xFF, "uint64bor(0xF0, 0x0F)")
  assert_eq(ffi.unwrap(ffi.uint64bxor(u64(0xFF), u64(0x0F))), 0xF0, "uint64bxor(0xFF, 0x0F)")
  assert_eq(ffi.unwrap(ffi.uint64bxor(u64(0xAA), u64(0xAA))), 0, "uint64bxor same")

  -- bnot(0) == UINT64_MAX
  local u64_max = u64_from_str("18446744073709551615")
  assert_u64_eq(ffi.uint64bnot(u64(0)), u64_max, "uint64bnot(0) == MAX")
  assert_u64_eq(ffi.uint64bnot(u64_max), u64(0), "uint64bnot(MAX) == 0")

  -- shifts; shr is logical (zero-fill)
  assert_eq(ffi.unwrap(ffi.uint64shl(u64(1), u64(0))), 1, "uint64shl(1,0)")
  assert_eq(ffi.unwrap(ffi.uint64shl(u64(1), u64(3))), 8, "uint64shl(1,3)")
  assert_eq(ffi.unwrap(ffi.uint64shl(u64(1), u64(10))), 1024, "uint64shl(1,10)")
  assert_eq(ffi.unwrap(ffi.uint64shl(u64(5), u64(64))), 5, "uint64shl(5,64) count mod 64")
  assert_eq(ffi.unwrap(ffi.uint64shl(u64(1), u64(65))), 2, "uint64shl(1,65)")

  assert_eq(ffi.unwrap(ffi.uint64shr(u64(8), u64(1))), 4, "uint64shr(8,1)")
  assert_eq(ffi.unwrap(ffi.uint64shr(u64(8), u64(3))), 1, "uint64shr(8,3)")
  assert_eq(ffi.unwrap(ffi.uint64shr(u64(16), u64(64))), 16, "uint64shr(16,64) count mod 64")

  -- logical shr of high bit: 2^63 >> 1 == 2^62 (not sign-extended)
  local two63 = u64_from_str("9223372036854775808")
  local two62 = u64_from_str("4611686018427387904")
  assert_u64_eq(ffi.uint64shr(two63, u64(1)), two62, "uint64shr(2^63,1) logical")
  assert_u64_eq(ffi.uint64shr(two63, u64(63)), u64(1), "uint64shr(2^63,63) == 1")
  assert_u64_eq(ffi.uint64shr(u64_max, u64(1)), u64_from_str("9223372036854775807"), "uint64shr(MAX,1)")
  assert_u64_eq(ffi.uint64shr(u64_max, u64(63)), u64(1), "uint64shr(MAX,63) == 1")

  -- shl into high bit
  assert_u64_eq(ffi.uint64shl(u64(1), u64(63)), two63, "uint64shl(1,63) == 2^63")
  -- shl out of range wraps off the top
  assert_u64_eq(ffi.uint64shl(u64(1), u64(64)), u64(1), "uint64shl(1,64) mod 64 == 0")

  assert_eq(ffi.unwrap(ffi.uint64shl(u64(1), u64(4))), 16, "uint64shl(cdata, cdata)")
  assert_eq(ffi.unwrap(ffi.uint64shr(u64(16), u64(2))), 4, "uint64shr(cdata, cdata)")

  -- result type
  local r = ffi.uint64band(u64(1), u64(1))
  assert_true(ffi.iscdata(r), "uint64band result is cdata")
  local info = ffi.statictypeinfo(ffi.typeof(r))
  assert_true(info ~= nil and info.kind == "int" and info.size == 8, "uint64band result is 8-byte int")

  print("[ok] ffi.uint64* bitwise positive cases")

  -- Error cases
  assert_fails("FfiUint64MissingArgs", ffi.uint64band, u64(1))
  assert_fails("FfiUint64MissingArgs", ffi.uint64bor)
  assert_fails("FfiUint64MissingArgs", ffi.uint64bnot)
  assert_fails("FfiUint64MissingArgs", ffi.uint64shl, u64(1))
  assert_fails("FfiUint64MissingArgs", ffi.uint64shr)

  -- Lua numbers rejected
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64band, 1, 1)
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64bor, 1, u64(2))
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64shl, u64(1), 1)
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64shr, 8, u64(1))

  assert_fails("FfiUint64", ffi.uint64band, "x", u64(1))
  assert_fails("FfiUint64", ffi.uint64bor, u64(1), {})
  assert_fails("FfiUint64", ffi.uint64bxor, 1.5, u64(2))
  assert_fails("FfiUint64", ffi.uint64bnot, true)
  assert_fails("FfiUint64", ffi.uint64shl, u64(1), "nope")

  -- wrong cdata types
  assert_fails("FfiUint64", ffi.uint64band, i64(1), u64(1))
  assert_fails("FfiUint64", ffi.uint64shl, i(1), u64(1))
  assert_fails("FfiUint64", ffi.uint64bnot, i64(0))

  print("[ok] ffi.uint64* bitwise error cases")
end
