dofile("../common.lua")

-- Parse a decimal string into int64_t cdata via libc strtoll (exact for the
-- full signed 64-bit range, including values outside double precision).
local function i64_from_str(s)
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local v = ffi.call(ffi.C.libc.strtoll, cstr(s), ffi.address_of(endptr), i(10))
  assert_true(v ~= nil, "strtoll(" .. s .. ") non-nil")
  -- Ensure we always hand an int64_t cdata to the helpers under test.
  if type(v) == "userdata" then
    return i64(v)
  end
  return i64(v)
end

function build:testSuite()
  -- arithmetic with small exact Lua numbers
  assert_eq(ffi.number_from_int(ffi.int64_add(i64(1), i64(2))), 3, "int64_add(1,2)")
  assert_eq(ffi.number_from_int(ffi.int64_add(i64(-5), i64(3))), -2, "int64_add(-5,3)")
  assert_eq(ffi.number_from_int(ffi.int64_add(i64(0), i64(0))), 0, "int64_add(0,0)")
  assert_eq(ffi.number_from_int(ffi.int64_sub(i64(10), i64(3))), 7, "int64_sub(10,3)")
  assert_eq(ffi.number_from_int(ffi.int64_sub(i64(3), i64(10))), -7, "int64_sub(3,10)")
  assert_eq(ffi.number_from_int(ffi.int64_mul(i64(6), i64(7))), 42, "int64_mul(6,7)")
  assert_eq(ffi.number_from_int(ffi.int64_mul(i64(-6), i64(7))), -42, "int64_mul(-6,7)")
  assert_eq(ffi.number_from_int(ffi.int64_mul(i64(-6), i64(-7))), 42, "int64_mul(-6,-7)")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(20), i64(4))), 5, "int64_div(20,4)")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(-20), i64(4))), -5, "int64_div(-20,4) toward zero")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(20), i64(-4))), -5, "int64_div(20,-4) toward zero")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(-20), i64(-4))), 5, "int64_div(-20,-4)")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(7), i64(2))), 3, "int64_div(7,2) trunc toward zero")
  assert_eq(ffi.number_from_int(ffi.int64_div(i64(-7), i64(2))), -3, "int64_div(-7,2) trunc toward zero")
  assert_eq(ffi.number_from_int(ffi.int64_mod(i64(7), i64(3))), 1, "int64_mod(7,3)")
  assert_eq(ffi.number_from_int(ffi.int64_mod(i64(-7), i64(3))), -1, "int64_mod(-7,3) C99 remainder sign")
  assert_eq(ffi.number_from_int(ffi.int64_unm(i64(42))), -42, "int64_unm(42)")
  assert_eq(ffi.number_from_int(ffi.int64_unm(i64(-42))), 42, "int64_unm(-42)")
  assert_eq(ffi.number_from_int(ffi.int64_unm(i64(0))), 0, "int64_unm(0)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(2), i64(10))), 1024, "int64_pow(2,10)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(3), i64(0))), 1, "int64_pow(3,0)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(-2), i64(3))), -8, "int64_pow(-2,3)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(-2), i64(4))), 16, "int64_pow(-2,4)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(0), i64(5))), 0, "int64_pow(0,5)")
  assert_eq(ffi.number_from_int(ffi.int64_pow(i64(1), i64(100))), 1, "int64_pow(1,100)")

  -- comparisons
  assert_true(ffi.int64_eq(i64(1), i64(1)) == true, "int64_eq(1,1)")
  assert_true(ffi.int64_eq(i64(1), i64(2)) == false, "int64_eq(1,2)")
  assert_true(ffi.int64_eq(i64(-1), i64(-1)) == true, "int64_eq(cdata, number)")
  assert_true(ffi.int64_lt(i64(1), i64(2)) == true, "int64_lt(1,2)")
  assert_true(ffi.int64_lt(i64(2), i64(1)) == false, "int64_lt(2,1)")
  assert_true(ffi.int64_lt(i64(-1), i64(0)) == true, "int64_lt(-1,0)")
  assert_true(ffi.int64_lt(i64(0), i64(-1)) == false, "int64_lt(0,-1)")
  assert_true(ffi.int64_le(i64(1), i64(1)) == true, "int64_le(1,1)")
  assert_true(ffi.int64_le(i64(1), i64(2)) == true, "int64_le(1,2)")
  assert_true(ffi.int64_le(i64(2), i64(1)) == false, "int64_le(2,1)")
  assert_true(ffi.int64_le(i64(-5), i64(-5)) == true, "int64_le(-5,-5)")
  assert_true(ffi.int64_le(i64(-5), i64(-4)) == true, "int64_le(-5,-4)")

  -- edge values around 2^53 and full int64 range
  -- Exact double integers near the boundary
  local two53 = 9007199254740992  -- 2^53
  assert_eq(ffi.number_from_int(ffi.int64_add(i64(two53), i64(0))), two53, "int64_add(2^53, 0)")
  assert_eq(ffi.number_from_int(ffi.int64_sub(i64(two53), i64(1))), two53 - 1, "int64_sub(2^53, 1)")

  -- Full-range extremes via strtoll (not representable exactly as double)
  local i64_max = i64_from_str("9223372036854775807")
  local i64_min = i64_from_str("-9223372036854775808")
  local one = i64(1)
  local zero = i64(0)
  local neg1 = i64(-1)

  assert_true(ffi.int64_eq(i64_max, i64_from_str("9223372036854775807")), "int64_eq max identity")
  assert_true(ffi.int64_eq(i64_min, i64_from_str("-9223372036854775808")), "int64_eq min identity")
  assert_true(ffi.int64_lt(i64_min, zero) == true, "int64_lt(MIN, 0)")
  assert_true(ffi.int64_lt(zero, i64_max) == true, "int64_lt(0, MAX)")
  assert_true(ffi.int64_lt(i64_min, i64_max) == true, "int64_lt(MIN, MAX)")
  assert_true(ffi.int64_le(i64_max, i64_max) == true, "int64_le(MAX, MAX)")

  -- Wrapping add at the top of the range: MAX + 1 == MIN
  assert_i64_eq(ffi.int64_add(i64_max, one), i64_min, "int64_add(MAX,1) wraps to MIN")
  -- Wrapping sub at the bottom: MIN - 1 == MAX
  assert_i64_eq(ffi.int64_sub(i64_min, one), i64_max, "int64_sub(MIN,1) wraps to MAX")
  -- Unary minus of MIN wraps to MIN
  assert_i64_eq(ffi.int64_unm(i64_min), i64_min, "int64_unm(MIN) wraps to MIN")
  -- MAX * 2 wraps
  local max_times_2 = ffi.int64_mul(i64_max, i64(2))
  assert_true(type(max_times_2) == "userdata", "int64_mul(MAX,2) returns cdata")
  -- INT64_MIN / -1 is undefined in C; our implementation wraps to MIN
  assert_i64_eq(ffi.int64_div(i64_min, neg1), i64_min, "int64_div(MIN,-1) wraps to MIN")
  assert_i64_eq(ffi.int64_mod(i64_min, neg1), zero, "int64_mod(MIN,-1) is 0")

  -- large positive * large positive that still fits
  local big = i64_from_str("1000000000000")  -- 10^12 (exact in double too, but via str)
  assert_i64_eq(ffi.int64_mul(big, i64(3)), i64_from_str("3000000000000"), "int64_mul(10^12, 3)")

  -- result type is int64_t cdata
  local r = ffi.int64_add(i64(1), i64(2))
  assert_true(ffi.is_cdata(r), "int64_add result is cdata")
  local info = ffi.static_type_info(ffi.type_of(r))
  assert_true(info ~= nil and info.kind == "int", "int64_add result kind int")
  assert_true(info.size == 8, "int64_add result size 8")

  io.stderr:write("[ok] ffi.int64* positive cases\n")

  -- Missing arguments
  assert_fails("FfiInt64MissingArgs", ffi.int64_add, i64(1))
  assert_fails("FfiInt64MissingArgs", ffi.int64_sub)
  assert_fails("FfiInt64MissingArgs", ffi.int64_unm)
  assert_fails("FfiInt64MissingArgs", ffi.int64_eq, i64(1))

  -- Division / mod by zero
  assert_fails("FfiInt64DivByZero", ffi.int64_div, i64(1), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64_div, i64(1), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64_mod, i64(10), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64_mod, i64(10), i64(0))

  -- Negative exponent for pow
  assert_fails("FfiInt64NegativeExponent", ffi.int64_pow, i64(2), i64(-1))
  assert_fails("FfiInt64NegativeExponent", ffi.int64_pow, i64(2), i64(-3))

  -- Non-integer / non-cdata operands
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_add, "nope", i64(1))
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_add, i64(1), {})
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_lt, true, i64(1))

  -- Non-exact float (not an integer)
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_add, f64(1.5), i64(2))
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_mul, i64(2), f64(3.14))

  -- Wrong integer width / signedness cdata (uint64_t, int32_t)
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_add, u64(1), i64(2))
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_add, i(1), i64(2))
  assert_fails("FfiInt64ExpectedInt64", ffi.int64_eq, u64(0), i(0))

  io.stderr:write("[ok] ffi.int64* error cases\n")
end
