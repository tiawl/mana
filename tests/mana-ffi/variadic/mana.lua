dofile("../common.lua")

function build:testSuite()
  local out = char_arr(128)

  -- Variadic symbols must resolve
  local snprintf_cd = mana.ffi.C.libc.snprintf
  assert_true(snprintf_cd ~= nil, "snprintf symbol resolved")
  local printf_cd = mana.ffi.C.libc.printf
  assert_true(printf_cd ~= nil, "printf symbol resolved")

  -- Variadic call path: snprintf with mixed fixed + variadic args
  local n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("mana-%d-%s"), i(42), cstr("ok"))
  assert_true(cval(n) > 0, "snprintf return > 0")
  assert_eq(n, 10, "snprintf return length")
  assert_eq(mana.ffi.string_from_arr(out), "mana-42-ok", "snprintf content")

  -- Truncation: size smaller than needed result
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(8), cstr("mana-%d-%s"), i(42), cstr("ok"))
  assert_eq(n, 10, "snprintf truncated still reports full length")
  assert_eq(mana.ffi.string_from_arr(out), "mana-42", "snprintf truncated content")

  -- Zero size: nothing written, full length still reported
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(0), cstr("hello"))
  assert_eq(n, 5, "snprintf size=0 reports length")

  -- Only fixed args (format with no conversion specs)
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("plain"))
  assert_eq(n, 5, "snprintf no-variadic-args return")
  assert_eq(mana.ffi.string_from_arr(out), "plain", "snprintf no-variadic-args content")

  -- Multiple variadic integer args
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%d+%d=%d"), i(2), i(3), i(5))
  assert_eq(n, 5, "snprintf multi-int return")
  assert_eq(mana.ffi.string_from_arr(out), "2+3=5", "snprintf multi-int content")

  -- Explicit double cdata for %f (no float -> double promotion)
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%.2f"), d(3.14159))
  assert_true(cval(n) > 0, "snprintf double return")
  assert_eq(mana.ffi.string_from_arr(out), "3.14", "snprintf double content")

  -- More format mix: long, string, percent
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%s %% %ld"), cstr("hi"), l(99))
  assert_true(cval(n) > 0, "snprintf mixed long")
  assert_eq(mana.ffi.string_from_arr(out), "hi % 99", "snprintf mixed content")

  -- Width / padding
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%05d"), i(42))
  assert_eq(mana.ffi.string_from_arr(out), "00042", "snprintf zero-pad")

  -- sprintf (no size limit; careful with buffer)
  n = mana.ffi.call(mana.ffi.C.libc.sprintf, mana.ffi.address_of(out), cstr("x=%d"), i(7))
  assert_eq(n, 3, "sprintf return")
  assert_eq(mana.ffi.string_from_arr(out), "x=7", "sprintf content")

  -- Explicit int cdata forced into a %d slot
  local forced_i = mana.ffi.cdata(int_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(forced_i), i32(42))
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("forced-%d"), forced_i)
  assert_eq(n, 9, "snprintf forced int return")
  assert_eq(mana.ffi.string_from_arr(out), "forced-42", "snprintf forced int content")

  -- float cdata is NOT promoted; cast to double explicitly for %f
  local _f32 = mana.ffi.cdata(float_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(_f32), f32(2.5))
  local f32_as_double = mana.ffi.float_cast(double_t, _f32)
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%.1f"), f32_as_double)
  assert_true(cval(n) > 0, "snprintf float-cdata-as-double return")
  assert_eq(mana.ffi.string_from_arr(out), "2.5", "snprintf float-cdata explicitly cast to double")

  -- Narrow integer cdata is NOT promoted; cast to int explicitly for %d
  local s16 = mana.ffi.cdata(int16_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(s16), i32(-7))
  local s16_as_int = i(s16)
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%d"), s16_as_int)
  assert_eq(mana.ffi.string_from_arr(out), "-7", "snprintf short-cdata explicitly cast to int")

  -- boolean is NOT promoted; pass int cdata for %d
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%d/%d"), i(1), i(0))
  assert_eq(mana.ffi.string_from_arr(out), "1/0", "snprintf int cdata for boolean-like values")

  -- NULL pointer via null cdata (glibc %s on NULL; just ensure no crash)
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("nil=%s"), mana.ffi.NULL)
  assert_true(cval(n) >= 0, "snprintf null pointer did not fail")

  -- Mixed explicit typed cdata
  local nine = mana.ffi.cdata(int_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(nine), i32(9))
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%d %.1f %s"), nine, d(1.5), cstr("z"))
  assert_eq(mana.ffi.string_from_arr(out), "9 1.5 z", "snprintf mixed explicit types")

  -- Many integer varargs stress
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%d%d%d%d%d%d%d%d"), i(1), i(2), i(3), i(4), i(5), i(6), i(7), i(8))
  assert_eq(mana.ffi.string_from_arr(out), "12345678", "snprintf many integer varargs")

  -- Explicit double for non-integral
  n = mana.ffi.call(mana.ffi.C.libc.snprintf, mana.ffi.address_of(out), sz(128), cstr("%.3f"), d(1.2345))
  assert_eq(mana.ffi.string_from_arr(out), "1.234", "snprintf explicit double")

  io.stderr:write("[ok] variadic symbols present and call path\n")

  -- Variadic argument inference failures (still require CData for fixed + varargs)
  do
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, "%s", function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, "%d", {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, "%p", coroutine.create(function() end))
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, "buf", 16, "%s", function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, "buf", 16, "%d", {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.sprintf, "buf", "%s", function() end)

    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, 123)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.printf, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, 1, 16, "%d", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, {}, 16, "%d", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, "buf", {}, "%d", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, "buf", function() end, "%d", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.snprintf, "buf", true, "%d", 1)

    io.stderr:write("[ok] variadic argument type errors\n")
  end
end
