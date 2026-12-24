dofile("../common.lua")


function build:testSuite()
  -- arithmetic with small non-negative Lua numbers
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_add(u64(1), u64(2))), 3, "uint64_add(1,2)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_add(u64(0), u64(0))), 0, "uint64_add(0,0)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_sub(u64(10), u64(3))), 7, "uint64_sub(10,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_mul(u64(6), u64(7))), 42, "uint64_mul(6,7)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_div(u64(20), u64(4))), 5, "uint64_div(20,4)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_div(u64(7), u64(2))), 3, "uint64_div(7,2) trunc")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_mod(u64(7), u64(3))), 1, "uint64_mod(7,3)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_mod(u64(10), u64(10))), 0, "uint64_mod(10,10)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_pow(u64(2), u64(10))), 1024, "uint64_pow(2,10)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_pow(u64(3), u64(0))), 1, "uint64_pow(3,0)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_pow(u64(0), u64(5))), 0, "uint64_pow(0,5)")
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_pow(u64(1), u64(100))), 1, "uint64_pow(1,100)")

  -- Unary minus on unsigned is two's-complement wrap of the bit pattern.
  -- -0 == 0; -1 wraps to UINT64_MAX.
  assert_eq(mana.ffi.number_from_int(mana.ffi.uint64_unm(u64(0))), 0, "uint64_unm(0)")
  local u_neg1 = mana.ffi.uint64_unm(u64(1))
  assert_true(mana.ffi.uint64_eq(u_neg1, u64_from_str("18446744073709551615")), "uint64_unm(1) == UINT64_MAX")

  -- comparisons (unsigned order)
  assert_true(mana.ffi.uint64_eq(u64(1), u64(1)) == true, "uint64_eq(1,1)")
  assert_true(mana.ffi.uint64_eq(u64(1), u64(2)) == false, "uint64_eq(1,2)")
  assert_true(mana.ffi.uint64_eq(u64(0), u64(0)) == true, "uint64_eq(cdata, number)")
  assert_true(mana.ffi.uint64_lt(u64(1), u64(2)) == true, "uint64_lt(1,2)")
  assert_true(mana.ffi.uint64_lt(u64(2), u64(1)) == false, "uint64_lt(2,1)")
  assert_true(mana.ffi.uint64_le(u64(1), u64(1)) == true, "uint64_le(1,1)")
  assert_true(mana.ffi.uint64_le(u64(1), u64(2)) == true, "uint64_le(1,2)")
  assert_true(mana.ffi.uint64_le(u64(2), u64(1)) == false, "uint64_le(2,1)")

  -- full unsigned range + wrap
  local u64_max = u64_from_str("18446744073709551615")  -- 2^64 - 1
  local u64_zero = u64(0)
  local u64_one = u64(1)
  local two63 = u64_from_str("9223372036854775808")     -- 2^63 (high bit set)

  assert_true(mana.ffi.uint64_eq(u64_max, u64_from_str("18446744073709551615")), "uint64_eq MAX identity")
  assert_true(mana.ffi.uint64_lt(u64_zero, u64_max) == true, "uint64_lt(0, MAX)")
  assert_true(mana.ffi.uint64_lt(u64_max, u64_zero) == false, "uint64_lt(MAX, 0)")
  assert_true(mana.ffi.uint64_le(u64_max, u64_max) == true, "uint64_le(MAX, MAX)")
  -- Unsigned: values with high bit set are large positives, not negatives
  assert_true(mana.ffi.uint64_lt(u64(1), two63) == true, "uint64_lt(1, 2^63)")
  assert_true(mana.ffi.uint64_lt(two63, u64_max) == true, "uint64_lt(2^63, MAX)")

  -- Wrapping: MAX + 1 == 0
  assert_u64_eq(mana.ffi.uint64_add(u64_max, u64_one), u64_zero, "uint64_add(MAX,1) wraps to 0")
  -- Wrapping: 0 - 1 == MAX
  assert_u64_eq(mana.ffi.uint64_sub(u64_zero, u64_one), u64_max, "uint64_sub(0,1) wraps to MAX")
  -- MAX * 2 wraps
  local max_times_2 = mana.ffi.uint64_mul(u64_max, u64(2))
  assert_true(type(max_times_2) == "userdata", "uint64_mul(MAX,2) returns cdata")
  -- MAX / 2
  assert_u64_eq(mana.ffi.uint64_div(u64_max, u64(2)), u64_from_str("9223372036854775807"), "uint64_div(MAX,2)")
  assert_u64_eq(mana.ffi.uint64_mod(u64_max, u64(2)), u64_one, "uint64_mod(MAX,2)")

  -- 2^63 + 2^63 == 0 (overflow)
  assert_u64_eq(mana.ffi.uint64_add(two63, two63), u64_zero, "uint64_add(2^63,2^63) wraps to 0")

  -- large exact product within range
  local big = u64_from_str("1000000000000")
  assert_u64_eq(mana.ffi.uint64_mul(big, u64(3)), u64_from_str("3000000000000"), "uint64_mul(10^12, 3)")

  -- result type is uint64_t cdata
  local r = mana.ffi.uint64_add(u64(1), u64(2))
  assert_true(mana.ffi.is_cdata(r), "uint64_add result is cdata")
  local info = mana.ffi.static_type_info(mana.ffi.type_of(r))
  assert_true(info ~= nil and info.kind == "int", "uint64_add result kind int")
  assert_true(info.size == 8, "uint64_add result size 8")

  io.stderr:write("[ok] mana.ffi.uint64* positive cases\n")

  -- Missing arguments
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_add, 1)
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_sub)
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_unm)
  assert_fails("FfiUint64MissingArgs", mana.ffi.uint64_eq, 1)

  -- Division / mod by zero
  assert_fails("FfiUint64DivByZero", mana.ffi.uint64_div, u64(1), u64(0))
  assert_fails("FfiUint64DivByZero", mana.ffi.uint64_div, u64(1), u64(0))
  assert_fails("FfiUint64DivByZero", mana.ffi.uint64_mod, u64(10), u64(0))
  assert_fails("FfiUint64DivByZero", mana.ffi.uint64_mod, u64(10), u64(0))

  -- Lua numbers are rejected
  assert_fails("FfiUint64ExpectedUint64" ,mana.ffi.uint64_add, 1, u64(1))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_sub, u64(5), 2)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_mul, 3, 4)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_lt, 1, u64(0))

  -- Non-integer / non-cdata operands
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_add, "nope", u64(1))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_add, u64(1), {})
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_lt, true, u64(1))

  -- Non-exact float
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_add, f64(1.5), u64(2))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_mul, u64(2), f64(3.14))

  -- Wrong integer width / signedness cdata (int64_t, int32_t)
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_add, i64(1), u64(2))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_add, i(1), u64(2))
  assert_fails("FfiUint64ExpectedUint64", mana.ffi.uint64_eq, i64(0), u64(0))

  io.stderr:write("[ok] mana.ffi.uint64* error cases\n")
end
