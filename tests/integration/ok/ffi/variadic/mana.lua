dofile("../common.lua")

function build:testSuite()
  local out = char_arr(128)

  -- Variadic symbols must resolve
  local snprintf_cd = ffi.C.libc.snprintf
  assert_true(snprintf_cd ~= nil, "snprintf symbol resolved")
  local printf_cd = ffi.C.libc.printf
  assert_true(printf_cd ~= nil, "printf symbol resolved")

  -- Variadic call path: snprintf with mixed fixed + variadic args
  local n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("mana-%d-%s"), i(42), cstr("ok"))
  assert_true(cval(n) > 0, "snprintf return > 0")
  assert_eq(n, 10, "snprintf return length")
  assert_eq(ffi.stringfromarr(out), "mana-42-ok", "snprintf content")

  -- Truncation: size smaller than needed result
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(8), cstr("mana-%d-%s"), i(42), cstr("ok"))
  assert_eq(n, 10, "snprintf truncated still reports full length")
  assert_eq(ffi.stringfromarr(out), "mana-42", "snprintf truncated content")

  -- Zero size: nothing written, full length still reported
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(0), cstr("hello"))
  assert_eq(n, 5, "snprintf size=0 reports length")

  -- Only fixed args (format with no conversion specs)
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("plain"))
  assert_eq(n, 5, "snprintf no-variadic-args return")
  assert_eq(ffi.stringfromarr(out), "plain", "snprintf no-variadic-args content")

  -- Multiple variadic integer args
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d+%d=%d"), i(2), i(3), i(5))
  assert_eq(n, 5, "snprintf multi-int return")
  assert_eq(ffi.stringfromarr(out), "2+3=5", "snprintf multi-int content")

  -- Explicit double cdata for %f (no float -> double promotion)
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.2f"), d(3.14159))
  assert_true(cval(n) > 0, "snprintf double return")
  assert_eq(ffi.stringfromarr(out), "3.14", "snprintf double content")

  -- More format mix: long, string, percent
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%s %% %ld"), cstr("hi"), l(99))
  assert_true(cval(n) > 0, "snprintf mixed long")
  assert_eq(ffi.stringfromarr(out), "hi % 99", "snprintf mixed content")

  -- Width / padding
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%05d"), i(42))
  assert_eq(ffi.stringfromarr(out), "00042", "snprintf zero-pad")

  -- sprintf (no size limit; careful with buffer)
  n = ffi.call(ffi.C.libc.sprintf, ffi.addressof(out), cstr("x=%d"), i(7))
  assert_eq(n, 3, "sprintf return")
  assert_eq(ffi.stringfromarr(out), "x=7", "sprintf content")

  -- Explicit int cdata forced into a %d slot
  local forced_i = ffi.cdata(int_t)
  ffi.ptrnewderef(ffi.addressof(forced_i), i32(42))
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("forced-%d"), forced_i)
  assert_eq(n, 9, "snprintf forced int return")
  assert_eq(ffi.stringfromarr(out), "forced-42", "snprintf forced int content")

  -- float cdata is NOT promoted; cast to double explicitly for %f
  local _f32 = ffi.cdata(float_t)
  ffi.ptrnewderef(ffi.addressof(_f32), f32(2.5))
  local f32_as_double = ffi.floatcast(double_t, _f32)
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.1f"), f32_as_double)
  assert_true(cval(n) > 0, "snprintf float-cdata-as-double return")
  assert_eq(ffi.stringfromarr(out), "2.5", "snprintf float-cdata explicitly cast to double")

  -- Narrow integer cdata is NOT promoted; cast to int explicitly for %d
  local s16 = ffi.cdata(int16_t)
  ffi.ptrnewderef(ffi.addressof(s16), i32(-7))
  local s16_as_int = ffi.intcast(int_t, s16)
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d"), s16_as_int)
  assert_eq(ffi.stringfromarr(out), "-7", "snprintf short-cdata explicitly cast to int")

  -- boolean is NOT promoted; pass int cdata for %d
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d/%d"), i(1), i(0))
  assert_eq(ffi.stringfromarr(out), "1/0", "snprintf int cdata for boolean-like values")

  -- NULL pointer via null cdata (glibc %s on NULL; just ensure no crash)
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("nil=%s"), ffi.NULL)
  assert_true(cval(n) >= 0, "snprintf null pointer did not fail")

  -- Mixed explicit typed cdata
  local nine = ffi.cdata(int_t)
  ffi.ptrnewderef(ffi.addressof(nine), i32(9))
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d %.1f %s"), nine, d(1.5), cstr("z"))
  assert_eq(ffi.stringfromarr(out), "9 1.5 z", "snprintf mixed explicit types")

  -- Many integer varargs stress
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d%d%d%d%d%d%d%d"), i(1), i(2), i(3), i(4), i(5), i(6), i(7), i(8))
  assert_eq(ffi.stringfromarr(out), "12345678", "snprintf many integer varargs")

  -- Explicit double for non-integral
  n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.3f"), d(1.2345))
  assert_eq(ffi.stringfromarr(out), "1.234", "snprintf explicit double")

  print("[ok] variadic symbols present and call path")
end
