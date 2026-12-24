dofile("../../common.lua")

function build:testSuite()
  local val = mana.ffi.call(mana.ffi.C.libc.getenv, cstr("PATH"))
  assert_true(val ~= nil, "getenv(PATH) non-nil")
  assert_true(#mana.ffi.string_from_ptr(val) > 0, "getenv(PATH) non-empty")
  io.stderr:write("  [ok] getenv(PATH)\n")

  local test_key = "MANA_FFI_TEST_ENV"
  local rc_set = mana.ffi.call(mana.ffi.C.libc.setenv, cstr(test_key), cstr("hello-ffi"), i(1))
  assert_eq(rc_set, 0, "setenv")
  local got = mana.ffi.call(mana.ffi.C.libc.getenv, cstr(test_key))
  assert_true(got ~= nil, "getenv after setenv")
  assert_eq(mana.ffi.string_from_ptr(got), "hello-ffi", "getenv value")
  local rc_unset = mana.ffi.call(mana.ffi.C.libc.unsetenv, cstr(test_key))
  assert_eq(rc_unset, 0, "unsetenv")
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.getenv, cstr(test_key))) == nil, "getenv after unsetenv")
  io.stderr:write("[ok] getenv / setenv / unsetenv\n")
end
