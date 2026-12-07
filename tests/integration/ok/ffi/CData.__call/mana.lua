dofile("../common.lua")

function build:testSuite()
  -- cdataCall: returns are always CData (fromStorage + push); CData args pass by storage pointer
  local ret = ffi.call(ffi.C.libc.abs, i(-7))
  assert_true(type(ret) == "userdata", "cdataCall integer return is CData userdata")
  assert_eq(ffi.unwrap(ret), 7, "cdataCall integer return value via ffi.unwrap")
  assert_eq(ret, 7, "cdataCall integer return compares via assert_eq/cval")

  local fret = ffi.call(ffi.C.libm.fabs, d(-2.5))
  assert_true(type(fret) == "userdata", "cdataCall float return is CData userdata")
  assert_near(ffi.unwrap(fret), 2.5, 1e-6, "cdataCall float return value via ffi.unwrap")

  -- Pass scalar CData as argument (not only Lua numbers)
  local arg = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(arg), i32(-99))
  local abs_ret = ffi.call(ffi.C.libc.abs, arg)
  assert_eq(ffi.unwrap(abs_ret), 99, "cdataCall accepts scalar CData argument")

  -- Pass pointer CData (buffer) as argument
  local buf = char_arr(32)
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("call-arg"))
  assert_eq(ffi.stringfromarr(buf), "call-arg", "cdataCall pointer CData argument (strcpy dest)")
  local n = cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf)))
  assert_eq(n, 8, "cdataCall pointer CData argument (strlen)")

  -- Null pointer return is CData; ffi.unwrap yields nil
  local missing = ffi.call(ffi.C.libc.strstr, cstr("abc"), cstr("z"))
  assert_true(type(missing) == "userdata", "null pointer return is still CData")
  assert_true(ffi.unwrap(missing) == nil, "ffi.unwrap on null pointer CData is nil")

  print("[ok] cdataCall return CData + CData arguments")
end
