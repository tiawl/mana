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

-- Parse a decimal string into uint64_t cdata via libc strtoull.
local function u64_from_str(s)
  local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local v = ffi.call(ffi.C.libc.strtoull, cstr(s), ffi.addressof(endptr), i(10))
  assert_true(v ~= nil, "strtoull(" .. s .. ") non-nil")
  if type(v) == "userdata" then
    return ffi.intcast(uint64_t, v)
  end
  return ffi.intcast(uint64_t, v)
end

local function assert_u64_eq(actual, expected, msg)
  assert_true(ffi.uint64eq(actual, expected) == true, msg)
end

function build:testSuite()
  -- arithmetic with small non-negative Lua numbers
  assert_eq(ffi.unwrap(ffi.uint64add(u64(1), u64(2))), 3, "uint64add(1,2)")
  assert_eq(ffi.unwrap(ffi.uint64add(u64(0), u64(0))), 0, "uint64add(0,0)")
  assert_eq(ffi.unwrap(ffi.uint64sub(u64(10), u64(3))), 7, "uint64sub(10,3)")
  assert_eq(ffi.unwrap(ffi.uint64mul(u64(6), u64(7))), 42, "uint64mul(6,7)")
  assert_eq(ffi.unwrap(ffi.uint64div(u64(20), u64(4))), 5, "uint64div(20,4)")
  assert_eq(ffi.unwrap(ffi.uint64div(u64(7), u64(2))), 3, "uint64div(7,2) trunc")
  assert_eq(ffi.unwrap(ffi.uint64mod(u64(7), u64(3))), 1, "uint64mod(7,3)")
  assert_eq(ffi.unwrap(ffi.uint64mod(u64(10), u64(10))), 0, "uint64mod(10,10)")
  assert_eq(ffi.unwrap(ffi.uint64pow(u64(2), u64(10))), 1024, "uint64pow(2,10)")
  assert_eq(ffi.unwrap(ffi.uint64pow(u64(3), u64(0))), 1, "uint64pow(3,0)")
  assert_eq(ffi.unwrap(ffi.uint64pow(u64(0), u64(5))), 0, "uint64pow(0,5)")
  assert_eq(ffi.unwrap(ffi.uint64pow(u64(1), u64(100))), 1, "uint64pow(1,100)")

  -- Unary minus on unsigned is two's-complement wrap of the bit pattern.
  -- -0 == 0; -1 wraps to UINT64_MAX.
  assert_eq(ffi.unwrap(ffi.uint64unm(u64(0))), 0, "uint64unm(0)")
  local u_neg1 = ffi.uint64unm(u64(1))
  assert_true(ffi.uint64eq(u_neg1, u64_from_str("18446744073709551615")), "uint64unm(1) == UINT64_MAX")

  -- comparisons (unsigned order)
  assert_true(ffi.uint64eq(u64(1), u64(1)) == true, "uint64eq(1,1)")
  assert_true(ffi.uint64eq(u64(1), u64(2)) == false, "uint64eq(1,2)")
  assert_true(ffi.uint64eq(u64(0), u64(0)) == true, "uint64eq(cdata, number)")
  assert_true(ffi.uint64lt(u64(1), u64(2)) == true, "uint64lt(1,2)")
  assert_true(ffi.uint64lt(u64(2), u64(1)) == false, "uint64lt(2,1)")
  assert_true(ffi.uint64le(u64(1), u64(1)) == true, "uint64le(1,1)")
  assert_true(ffi.uint64le(u64(1), u64(2)) == true, "uint64le(1,2)")
  assert_true(ffi.uint64le(u64(2), u64(1)) == false, "uint64le(2,1)")

  -- full unsigned range + wrap
  local u64_max = u64_from_str("18446744073709551615")  -- 2^64 - 1
  local u64_zero = u64(0)
  local u64_one = u64(1)
  local two63 = u64_from_str("9223372036854775808")     -- 2^63 (high bit set)

  assert_true(ffi.uint64eq(u64_max, u64_from_str("18446744073709551615")), "uint64eq MAX identity")
  assert_true(ffi.uint64lt(u64_zero, u64_max) == true, "uint64lt(0, MAX)")
  assert_true(ffi.uint64lt(u64_max, u64_zero) == false, "uint64lt(MAX, 0)")
  assert_true(ffi.uint64le(u64_max, u64_max) == true, "uint64le(MAX, MAX)")
  -- Unsigned: values with high bit set are large positives, not negatives
  assert_true(ffi.uint64lt(u64(1), two63) == true, "uint64lt(1, 2^63)")
  assert_true(ffi.uint64lt(two63, u64_max) == true, "uint64lt(2^63, MAX)")

  -- Wrapping: MAX + 1 == 0
  assert_u64_eq(ffi.uint64add(u64_max, u64_one), u64_zero, "uint64add(MAX,1) wraps to 0")
  -- Wrapping: 0 - 1 == MAX
  assert_u64_eq(ffi.uint64sub(u64_zero, u64_one), u64_max, "uint64sub(0,1) wraps to MAX")
  -- MAX * 2 wraps
  local max_times_2 = ffi.uint64mul(u64_max, u64(2))
  assert_true(type(max_times_2) == "userdata", "uint64mul(MAX,2) returns cdata")
  -- MAX / 2
  assert_u64_eq(ffi.uint64div(u64_max, u64(2)), u64_from_str("9223372036854775807"), "uint64div(MAX,2)")
  assert_u64_eq(ffi.uint64mod(u64_max, u64(2)), u64_one, "uint64mod(MAX,2)")

  -- 2^63 + 2^63 == 0 (overflow)
  assert_u64_eq(ffi.uint64add(two63, two63), u64_zero, "uint64add(2^63,2^63) wraps to 0")

  -- large exact product within range
  local big = u64_from_str("1000000000000")
  assert_u64_eq(ffi.uint64mul(big, u64(3)), u64_from_str("3000000000000"), "uint64mul(10^12, 3)")

  -- result type is uint64_t cdata
  local r = ffi.uint64add(u64(1), u64(2))
  assert_true(ffi.iscdata(r), "uint64add result is cdata")
  local info = ffi.statictypeinfo(ffi.typeof(r))
  assert_true(info ~= nil and info.kind == "int", "uint64add result kind int")
  assert_true(info.size == 8, "uint64add result size 8")

  print("[ok] ffi.uint64* positive cases")

  -- Missing arguments
  assert_fails("FfiUint64MissingArgs", ffi.uint64add, 1)
  assert_fails("FfiUint64MissingArgs", ffi.uint64sub)
  assert_fails("FfiUint64MissingArgs", ffi.uint64unm)
  assert_fails("FfiUint64MissingArgs", ffi.uint64eq, 1)

  -- Division / mod by zero
  assert_fails("FfiUint64DivByZero", ffi.uint64div, u64(1), u64(0))
  assert_fails("FfiUint64DivByZero", ffi.uint64div, u64(1), u64(0))
  assert_fails("FfiUint64DivByZero", ffi.uint64mod, u64(10), u64(0))
  assert_fails("FfiUint64DivByZero", ffi.uint64mod, u64(10), u64(0))

  -- Lua numbers are rejected
  assert_fails("FfiUint64ExpectedUint64" ,ffi.uint64add, 1, u64(1))
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64sub, u64(5), 2)
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64mul, 3, 4)
  assert_fails("FfiUint64ExpectedUint64", ffi.uint64lt, 1, u64(0))

  -- Non-integer / non-cdata operands
  assert_fails("FfiUint64", ffi.uint64add, "nope", u64(1))
  assert_fails("FfiUint64", ffi.uint64add, u64(1), {})
  assert_fails("FfiUint64", ffi.uint64lt, true, u64(1))

  -- Non-exact float
  assert_fails("FfiUint64", ffi.uint64add, f64(1.5), u64(2))
  assert_fails("FfiUint64", ffi.uint64mul, u64(2), f64(3.14))

  -- Wrong integer width / signedness cdata (int64_t, int32_t)
  assert_fails("FfiUint64", ffi.uint64add, i64(1), u64(2))
  assert_fails("FfiUint64", ffi.uint64add, i(1), u64(2))
  assert_fails("FfiUint64", ffi.uint64eq, i64(0), u64(0))

  print("[ok] ffi.uint64* error cases")
end
