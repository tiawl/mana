dofile("../common.lua")

function build:testSuite()
  -- ffi.typeof edge cases
  local s = ffi.cdata(int32_t)
  local ts = ffi.typeof(s)
  assert_true(ts ~= nil, "typeof(scalar)")
  assert_eq(ffi.staticsizeof(ts), ffi.staticsizeof(int32_t), "typeof(scalar) size matches ctype")

  local a = u8_arr(16)
  local ta = ffi.typeof(a)
  assert_true(ta ~= nil, "typeof(array cdata)")
  -- sizeof of the array cdata itself is the element size in this FFI (see existing tests);
  -- typeof still returns a usable CType object.
  assert_true(ffi.staticsizeof(ta) >= 1, "typeof(array) sizeof >= 1")

  local st = ffi.cdata(point2_t)
  local tst = ffi.typeof(st)
  assert_eq(ffi.staticsizeof(tst), ffi.staticsizeof(point2_t), "typeof(struct) size")

  local _u = ffi.cdata(i32f32_t)
  local tu = ffi.typeof(_u)
  assert_eq(ffi.staticsizeof(tu), ffi.staticsizeof(i32f32_t), "typeof(union) size")

  -- typeof on value returned from a C call
  local abs_cd = ffi.call(ffi.C.libc.abs, i(-3))
  local t_abs = ffi.typeof(abs_cd)
  assert_true(t_abs ~= nil, "typeof(C call return)")
  assert_eq(ffi.staticsizeof(t_abs), ffi.staticsizeof(int32_t), "typeof(C int return) size")

  print("[ok] ffi.typeof edge cases")
end
