dofile("../common.lua")

function build:testSuite()
  local arr_t = ffi.ctype("types", "int32_t[4]")
  local cd = (function() local c=ffi.cdata(int32_t); ffi.ptrnewderef(ffi.addressof(c), i32(42)); return c end)()
  local ptr_cd = ffi.cdata(int32_ptr_t)

  -- isctype: true only for CType userdata
  assert_true(ffi.isctype(int32_t) == true, "isctype(int32_t)")
  assert_true(ffi.isctype(point2_t) == true, "isctype(point2_t)")
  assert_true(ffi.isctype(int32_ptr_t) == true, "isctype(pointer CType)")
  assert_true(ffi.isctype(arr_t) == true, "isctype(array CType)")
  assert_true(ffi.isctype(void_t) == true, "isctype(void)")
  assert_true(ffi.isctype(cd) == false, "isctype(cdata) is false")
  assert_true(ffi.isctype(ptr_cd) == false, "isctype(pointer cdata) is false")
  assert_true(ffi.isctype(nil) == false, "isctype(nil)")
  assert_true(ffi.isctype(42) == false, "isctype(number)")
  assert_true(ffi.isctype(true) == false, "isctype(bool)")
  assert_true(ffi.isctype("int32_t") == false, "isctype(string)")
  assert_true(ffi.isctype({}) == false, "isctype(table)")
  assert_true(ffi.isctype(function() end) == false, "isctype(function)")
  -- no argument => false (not an error)
  assert_true(ffi.isctype() == false, "isctype() no-arg is false")
  -- extra args ignored; first arg decides
  assert_true(ffi.isctype(int32_t, "extra") == true, "isctype ignores extra args")
  assert_true(ffi.isctype(42, int32_t) == false, "isctype only checks first arg")

  -- iscdata: true only for CData userdata
  assert_true(ffi.iscdata(cd) == true, "iscdata(scalar cdata)")
  assert_true(ffi.iscdata(ptr_cd) == true, "iscdata(pointer cdata)")
  assert_true(ffi.iscdata(ffi.cdata(point2_t)) == true, "iscdata(struct cdata)")
  assert_true(ffi.iscdata(ffi.cdata(arr_t)) == true, "iscdata(array cdata)")
  assert_true(ffi.iscdata(int32_t) == false, "iscdata(CType) is false")
  assert_true(ffi.iscdata(nil) == false, "iscdata(nil)")
  assert_true(ffi.iscdata(0) == false, "iscdata(number)")
  assert_true(ffi.iscdata(false) == false, "iscdata(bool)")
  assert_true(ffi.iscdata("cdata") == false, "iscdata(string)")
  assert_true(ffi.iscdata({}) == false, "iscdata(table)")
  assert_true(ffi.iscdata(function() end) == false, "iscdata(function)")
  assert_true(ffi.iscdata() == false, "iscdata() no-arg is false")
  assert_true(ffi.iscdata(cd, int32_t) == true, "iscdata ignores extra args")
  assert_true(ffi.iscdata(int32_t, cd) == false, "iscdata only checks first arg")

  -- Mutual exclusion edge: typeof returns CType, not CData
  local t_from_val = ffi.typeof(cd)
  assert_true(ffi.isctype(t_from_val) == true, "isctype(typeof(cdata))")
  assert_true(ffi.iscdata(t_from_val) == false, "iscdata(typeof(cdata)) is false")

  print("[ok] ffi.isctype / ffi.iscdata")
end
