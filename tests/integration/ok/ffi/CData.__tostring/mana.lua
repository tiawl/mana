dofile("../common.lua")

function build:testSuite()
  -- 64-bit signed / unsigned use LL / ULL suffixes (LuaJIT-compatible)
  local a = i64(42)
  local sa = tostring(a)
  assert_true(type(sa) == "string", "tostring(i64) is string")
  assert_eq(sa, "42LL", "tostring(42LL)")

  local b = i64(-1)
  assert_eq(tostring(b), "-1LL", "tostring(-1LL)")

  local c = i64(0)
  assert_eq(tostring(c), "0LL", "tostring(0LL)")

  local _d = u64(42)
  assert_eq(tostring(_d), "42ULL", "tostring(42ULL)")

  local e = u64(0)
  assert_eq(tostring(e), "0ULL", "tostring(0ULL)")

  -- Max u64 cannot be a precise Lua integer (signed i64 / double).
  -- Build it via libc strtoull so the value is exact in cdata.
  local endptr_u = ffi.cdata(ffi.ctype("libc", "char *[1]"))
  local _f = ffi.call(ffi.C.libc.strtoull, cstr("18446744073709551615"), ffi.addressof(endptr_u), i(10))
  local sf = tostring(_f)
  assert_true(type(sf) == "string" and #sf > 3, "tostring(max u64) non-empty")
  assert_true(sf:sub(-3) == "ULL", "tostring(max u64) ends with ULL")
  assert_true(sf:find("18446744073709551615", 1, true) ~= nil, "tostring(max u64) contains digits")

  -- Non-64-bit scalars: "cdata<type>: 0xADDR"
  local g = i(7)
  local sg = tostring(g)
  assert_true(type(sg) == "string", "tostring(int32) is string")
  assert_true(sg:find("cdata<", 1, true) == 1, "tostring(int32) starts with cdata<")
  assert_true(sg:find(">", 1, true) ~= nil, "tostring(int32) has closing >")
  assert_true(sg:find("0x", 1, true) ~= nil, "tostring(int32) has 0x address")

  local h = f(1.5)
  local sh = tostring(h)
  assert_true(sh:find("cdata<", 1, true) == 1, "tostring(float) starts with cdata<")

  -- Array / pointer tostring also uses cdata<...> form
  local arr = i32_arr(4)
  local sarr = tostring(arr)
  assert_true(sarr:find("cdata<", 1, true) == 1, "tostring(array) starts with cdata<")

  local ptr = ffi.call(ffi.C.libc.malloc, sz(16))
  local sptr = tostring(ptr)
  assert_true(sptr:find("cdata<", 1, true) == 1, "tostring(malloc ptr) starts with cdata<")
  ffi.call(ffi.C.libc.free, ptr)

  print("[ok] __tostring")
end
