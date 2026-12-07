dofile("../common.lua")

local function assert_fails(err_id, fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then
    error("expected failure " .. tostring(err_id) .. " but call succeeded")
  end
  local got = tostring(err)
  -- Accept exact id or a message that contains it (mana formats vary).
  if got ~= err_id and not got:find(err_id, 1, true) then
    error("expected failure with " .. err_id .. " but got " .. got)
  end
  print(string.format("  [ok] fails with %s", err_id))
end

-- Parse a decimal string into int64_t cdata via libc strtoll (exact for the
-- full signed 64-bit range, including values outside double precision).
local function i64_from_str(s)
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local v = ffi.call(ffi.C.libc.strtoll, cstr(s), ffi.addressof(endptr), i(10))
  assert_true(v ~= nil, "strtoll(" .. s .. ") non-nil")
  -- Ensure we always hand an int64_t cdata to the helpers under test.
  if type(v) == "userdata" then
    return ffi.intcast(int64_t, v)
  end
  return ffi.intcast(int64_t, v)
end

local function assert_i64_eq(actual, expected, msg)
  assert_true(ffi.int64eq(actual, expected) == true, msg)
end

function build:testSuite()
  -- arithmetic with small exact Lua numbers
  assert_eq(ffi.unwrap(ffi.int64add(i64(1), i64(2))), 3, "int64add(1,2)")
  assert_eq(ffi.unwrap(ffi.int64add(i64(-5), i64(3))), -2, "int64add(-5,3)")
  assert_eq(ffi.unwrap(ffi.int64add(i64(0), i64(0))), 0, "int64add(0,0)")
  assert_eq(ffi.unwrap(ffi.int64sub(i64(10), i64(3))), 7, "int64sub(10,3)")
  assert_eq(ffi.unwrap(ffi.int64sub(i64(3), i64(10))), -7, "int64sub(3,10)")
  assert_eq(ffi.unwrap(ffi.int64mul(i64(6), i64(7))), 42, "int64mul(6,7)")
  assert_eq(ffi.unwrap(ffi.int64mul(i64(-6), i64(7))), -42, "int64mul(-6,7)")
  assert_eq(ffi.unwrap(ffi.int64mul(i64(-6), i64(-7))), 42, "int64mul(-6,-7)")
  assert_eq(ffi.unwrap(ffi.int64div(i64(20), i64(4))), 5, "int64div(20,4)")
  assert_eq(ffi.unwrap(ffi.int64div(i64(-20), i64(4))), -5, "int64div(-20,4) toward zero")
  assert_eq(ffi.unwrap(ffi.int64div(i64(20), i64(-4))), -5, "int64div(20,-4) toward zero")
  assert_eq(ffi.unwrap(ffi.int64div(i64(-20), i64(-4))), 5, "int64div(-20,-4)")
  assert_eq(ffi.unwrap(ffi.int64div(i64(7), i64(2))), 3, "int64div(7,2) trunc toward zero")
  assert_eq(ffi.unwrap(ffi.int64div(i64(-7), i64(2))), -3, "int64div(-7,2) trunc toward zero")
  assert_eq(ffi.unwrap(ffi.int64mod(i64(7), i64(3))), 1, "int64mod(7,3)")
  assert_eq(ffi.unwrap(ffi.int64mod(i64(-7), i64(3))), -1, "int64mod(-7,3) C99 remainder sign")
  assert_eq(ffi.unwrap(ffi.int64unm(i64(42))), -42, "int64unm(42)")
  assert_eq(ffi.unwrap(ffi.int64unm(i64(-42))), 42, "int64unm(-42)")
  assert_eq(ffi.unwrap(ffi.int64unm(i64(0))), 0, "int64unm(0)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(2), i64(10))), 1024, "int64pow(2,10)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(3), i64(0))), 1, "int64pow(3,0)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(-2), i64(3))), -8, "int64pow(-2,3)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(-2), i64(4))), 16, "int64pow(-2,4)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(0), i64(5))), 0, "int64pow(0,5)")
  assert_eq(ffi.unwrap(ffi.int64pow(i64(1), i64(100))), 1, "int64pow(1,100)")

  -- comparisons
  assert_true(ffi.int64eq(i64(1), i64(1)) == true, "int64eq(1,1)")
  assert_true(ffi.int64eq(i64(1), i64(2)) == false, "int64eq(1,2)")
  assert_true(ffi.int64eq(i64(-1), i64(-1)) == true, "int64eq(cdata, number)")
  assert_true(ffi.int64lt(i64(1), i64(2)) == true, "int64lt(1,2)")
  assert_true(ffi.int64lt(i64(2), i64(1)) == false, "int64lt(2,1)")
  assert_true(ffi.int64lt(i64(-1), i64(0)) == true, "int64lt(-1,0)")
  assert_true(ffi.int64lt(i64(0), i64(-1)) == false, "int64lt(0,-1)")
  assert_true(ffi.int64le(i64(1), i64(1)) == true, "int64le(1,1)")
  assert_true(ffi.int64le(i64(1), i64(2)) == true, "int64le(1,2)")
  assert_true(ffi.int64le(i64(2), i64(1)) == false, "int64le(2,1)")
  assert_true(ffi.int64le(i64(-5), i64(-5)) == true, "int64le(-5,-5)")
  assert_true(ffi.int64le(i64(-5), i64(-4)) == true, "int64le(-5,-4)")

  -- edge values around 2^53 and full int64 range
  -- Exact double integers near the boundary
  local two53 = 9007199254740992  -- 2^53
  assert_eq(ffi.unwrap(ffi.int64add(i64(two53), i64(0))), two53, "int64add(2^53, 0)")
  assert_eq(ffi.unwrap(ffi.int64sub(i64(two53), i64(1))), two53 - 1, "int64sub(2^53, 1)")

  -- Full-range extremes via strtoll (not representable exactly as double)
  local i64_max = i64_from_str("9223372036854775807")
  local i64_min = i64_from_str("-9223372036854775808")
  local one = i64(1)
  local zero = i64(0)
  local neg1 = i64(-1)

  assert_true(ffi.int64eq(i64_max, i64_from_str("9223372036854775807")), "int64eq max identity")
  assert_true(ffi.int64eq(i64_min, i64_from_str("-9223372036854775808")), "int64eq min identity")
  assert_true(ffi.int64lt(i64_min, zero) == true, "int64lt(MIN, 0)")
  assert_true(ffi.int64lt(zero, i64_max) == true, "int64lt(0, MAX)")
  assert_true(ffi.int64lt(i64_min, i64_max) == true, "int64lt(MIN, MAX)")
  assert_true(ffi.int64le(i64_max, i64_max) == true, "int64le(MAX, MAX)")

  -- Wrapping add at the top of the range: MAX + 1 == MIN
  assert_i64_eq(ffi.int64add(i64_max, one), i64_min, "int64add(MAX,1) wraps to MIN")
  -- Wrapping sub at the bottom: MIN - 1 == MAX
  assert_i64_eq(ffi.int64sub(i64_min, one), i64_max, "int64sub(MIN,1) wraps to MAX")
  -- Unary minus of MIN wraps to MIN
  assert_i64_eq(ffi.int64unm(i64_min), i64_min, "int64unm(MIN) wraps to MIN")
  -- MAX * 2 wraps
  local max_times_2 = ffi.int64mul(i64_max, i64(2))
  assert_true(type(max_times_2) == "userdata", "int64mul(MAX,2) returns cdata")
  -- INT64_MIN / -1 is undefined in C; our implementation wraps to MIN
  assert_i64_eq(ffi.int64div(i64_min, neg1), i64_min, "int64div(MIN,-1) wraps to MIN")
  assert_i64_eq(ffi.int64mod(i64_min, neg1), zero, "int64mod(MIN,-1) is 0")

  -- large positive * large positive that still fits
  local big = i64_from_str("1000000000000")  -- 10^12 (exact in double too, but via str)
  assert_i64_eq(ffi.int64mul(big, i64(3)), i64_from_str("3000000000000"), "int64mul(10^12, 3)")

  -- result type is int64_t cdata
  local r = ffi.int64add(i64(1), i64(2))
  assert_true(ffi.iscdata(r), "int64add result is cdata")
  local info = ffi.statictypeinfo(ffi.typeof(r))
  assert_true(info ~= nil and info.kind == "int", "int64add result kind int")
  assert_true(info.size == 8, "int64add result size 8")

  print("[ok] ffi.int64* positive cases")

  -- Missing arguments
  assert_fails("FfiInt64MissingArgs", ffi.int64add, i64(1))
  assert_fails("FfiInt64MissingArgs", ffi.int64sub)
  assert_fails("FfiInt64MissingArgs", ffi.int64unm)
  assert_fails("FfiInt64MissingArgs", ffi.int64eq, i64(1))

  -- Division / mod by zero
  assert_fails("FfiInt64DivByZero", ffi.int64div, i64(1), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64div, i64(1), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64mod, i64(10), i64(0))
  assert_fails("FfiInt64DivByZero", ffi.int64mod, i64(10), i64(0))

  -- Negative exponent for pow
  assert_fails("FfiInt64NegativeExponent", ffi.int64pow, i64(2), i64(-1))
  assert_fails("FfiInt64NegativeExponent", ffi.int64pow, i64(2), i64(-3))

  -- Non-integer / non-cdata operands
  assert_fails("FfiInt64", ffi.int64add, "nope", i64(1))
  assert_fails("FfiInt64", ffi.int64add, i64(1), {})
  assert_fails("FfiInt64", ffi.int64lt, true, i64(1))

  -- Non-exact float (not an integer)
  assert_fails("FfiInt64", ffi.int64add, f64(1.5), i64(2))
  assert_fails("FfiInt64", ffi.int64mul, i64(2), f64(3.14))

  -- Wrong integer width / signedness cdata (uint64_t, int32_t)
  assert_fails("FfiInt64", ffi.int64add, u64(1), i64(2))
  assert_fails("FfiInt64", ffi.int64add, i(1), i64(2))
  assert_fails("FfiInt64", ffi.int64eq, u64(0), i(0))

  print("[ok] ffi.int64* error cases")
end
