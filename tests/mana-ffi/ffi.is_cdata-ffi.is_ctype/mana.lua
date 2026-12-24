dofile("../common.lua")

function build:testSuite()
  local arr_t = mana.ffi.ctype("types", "int32_t[4]")
  local cd = (function() local c=mana.ffi.cdata(int32_t); mana.ffi.ptr_new_deref(mana.ffi.address_of(c), i32(42)); return c end)()
  local ptr_cd = mana.ffi.cdata(int32_ptr_t)

  -- is_ctype: true only for CType userdata
  assert_true(mana.ffi.is_ctype(int32_t) == true, "is_ctype(int32_t)")
  assert_true(mana.ffi.is_ctype(point2_t) == true, "is_ctype(point2_t)")
  assert_true(mana.ffi.is_ctype(int32_ptr_t) == true, "is_ctype(pointer CType)")
  assert_true(mana.ffi.is_ctype(arr_t) == true, "is_ctype(array CType)")
  assert_true(mana.ffi.is_ctype(void_t) == true, "is_ctype(void)")
  assert_true(mana.ffi.is_ctype(cd) == false, "is_ctype(cdata) is false")
  assert_true(mana.ffi.is_ctype(ptr_cd) == false, "is_ctype(pointer cdata) is false")
  assert_true(mana.ffi.is_ctype(nil) == false, "is_ctype(nil)")
  assert_true(mana.ffi.is_ctype(42) == false, "is_ctype(number)")
  assert_true(mana.ffi.is_ctype(true) == false, "is_ctype(bool)")
  assert_true(mana.ffi.is_ctype("int32_t") == false, "is_ctype(string)")
  assert_true(mana.ffi.is_ctype({}) == false, "is_ctype(table)")
  assert_true(mana.ffi.is_ctype(function() end) == false, "is_ctype(function)")
  -- no argument => false (not an error)
  assert_true(mana.ffi.is_ctype() == false, "is_ctype() no-arg is false")
  -- extra args ignored; first arg decides
  assert_true(mana.ffi.is_ctype(int32_t, "extra") == true, "is_ctype ignores extra args")
  assert_true(mana.ffi.is_ctype(42, int32_t) == false, "is_ctype only checks first arg")

  -- is_cdata: true only for CData userdata
  assert_true(mana.ffi.is_cdata(cd) == true, "is_cdata(scalar cdata)")
  assert_true(mana.ffi.is_cdata(ptr_cd) == true, "is_cdata(pointer cdata)")
  assert_true(mana.ffi.is_cdata(mana.ffi.cdata(point2_t)) == true, "is_cdata(struct cdata)")
  assert_true(mana.ffi.is_cdata(mana.ffi.cdata(arr_t)) == true, "is_cdata(array cdata)")
  assert_true(mana.ffi.is_cdata(int32_t) == false, "is_cdata(CType) is false")
  assert_true(mana.ffi.is_cdata(nil) == false, "is_cdata(nil)")
  assert_true(mana.ffi.is_cdata(0) == false, "is_cdata(number)")
  assert_true(mana.ffi.is_cdata(false) == false, "is_cdata(bool)")
  assert_true(mana.ffi.is_cdata("cdata") == false, "is_cdata(string)")
  assert_true(mana.ffi.is_cdata({}) == false, "is_cdata(table)")
  assert_true(mana.ffi.is_cdata(function() end) == false, "is_cdata(function)")
  assert_true(mana.ffi.is_cdata() == false, "is_cdata() no-arg is false")
  assert_true(mana.ffi.is_cdata(cd, int32_t) == true, "is_cdata ignores extra args")
  assert_true(mana.ffi.is_cdata(int32_t, cd) == false, "is_cdata only checks first arg")

  -- Mutual exclusion edge: type_of returns CType, not CData
  local t_from_val = mana.ffi.type_of(cd)
  assert_true(mana.ffi.is_ctype(t_from_val) == true, "is_ctype(type_of(cdata))")
  assert_true(mana.ffi.is_cdata(t_from_val) == false, "is_cdata(type_of(cdata)) is false")

  io.stderr:write("[ok] mana.ffi.is_ctype / mana.ffi.is_cdata\n")

  -- mana.ffi.typeinfo / is_ctype / is_cdata / CType.__eq error and edge cases
  do
    local cd = (function()
      return i32(0)
    end)()

    -- static_type_info: missing / bad args (CData rejected)
    assert_fails("FfiStaticTypeinfoMissingArg", mana.ffi.static_type_info)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, 42)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, "int32_t")
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, true)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, false)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, nil)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, {})
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, function() end)
    assert_fails("FfiStaticTypeinfoBadArg", mana.ffi.static_type_info, cd)

    -- runtime_type_info: missing / bad args (CType rejected)
    assert_fails("FfiRuntimeTypeinfoMissingArg", mana.ffi.runtime_type_info)
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, 42)
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, "int32_t")
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, true)
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, nil)
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, {})
    assert_fails("FfiRuntimeTypeinfoBadArg", mana.ffi.runtime_type_info, int32_t)

    -- positive controls
    do
      local info = mana.ffi.static_type_info(int32_t)
      assert(type(info) == "table")
      assert(info.kind == "int")
      local info2 = mana.ffi.runtime_type_info(cd)
      assert(type(info2) == "table")
      assert(info2.kind == "int")
    end

    -- is_ctype / is_cdata never error: no-arg and garbage args are fine
    assert(mana.ffi.is_ctype() == false)
    assert(mana.ffi.is_cdata() == false)
    assert(mana.ffi.is_ctype(nil) == false)
    assert(mana.ffi.is_cdata(nil) == false)
    assert(mana.ffi.is_ctype(cd) == false)
    assert(mana.ffi.is_cdata(int32_t) == false)
    assert(mana.ffi.is_ctype(int32_t) == true)
    assert(mana.ffi.is_cdata(cd) == true)

    -- CType.__eq never errors on mixed types; returns false
    assert((int32_t == cd) == false)
    assert((int32_t == 1) == false)
    assert((int32_t == nil) == false)
    assert((int32_t == "x") == false)
    assert((int32_t == point2_t) == false)
    assert((int32_t == int32_t) == true)

    -- typeinfo success path still works (sanity, not an error case)
    local info = mana.ffi.static_type_info(int32_t)
    assert(type(info) == "table")
    assert(info.kind == "int")
    assert(type(info.size) == "number")
    assert(type(info["align"]) == "number")

    local sinfo = mana.ffi.static_type_info(point2_t)
    assert(sinfo.kind == "struct")
    assert(type(sinfo.fields) == "table")

    io.stderr:write("[ok] typeinfo/is_ctype/is_cdata/CType.__eq edges\n")
  end
end
