dofile("../../common.lua")

function build:testSuite()
  local val = ffi.call(ffi.C.libc.getenv, cstr("PATH"))
  assert_true(val ~= nil, "getenv(PATH) non-nil")
  assert_true(#ffi.string_from_ptr(val) > 0, "getenv(PATH) non-empty")
  io.stderr:write("  [ok] getenv(PATH)\n")

  local test_key = "MANA_FFI_TEST_ENV"
  local rc_set = ffi.call(ffi.C.libc.setenv, cstr(test_key), cstr("hello-ffi"), i(1))
  assert_eq(rc_set, 0, "setenv")
  local got = ffi.call(ffi.C.libc.getenv, cstr(test_key))
  assert_true(got ~= nil, "getenv after setenv")
  assert_eq(ffi.string_from_ptr(got), "hello-ffi", "getenv value")
  local rc_unset = ffi.call(ffi.C.libc.unsetenv, cstr(test_key))
  assert_eq(rc_unset, 0, "unsetenv")
  assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(test_key))) == nil, "getenv after unsetenv")
  io.stderr:write("[ok] getenv / setenv / unsetenv\n")
end
