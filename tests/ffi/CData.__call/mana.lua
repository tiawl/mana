dofile("../common.lua")

function build:testSuite()
  -- cdataCall: returns are always CData (fromStorage + push); CData args pass by storage pointer
  local ret = mana.ffi.call(mana.ffi.C.libc.abs, i(-7))
  assert_true(type(ret) == "userdata", "cdataCall integer return is CData userdata")
  assert_eq(mana.ffi.number_from_int(ret), 7, "cdataCall integer return value via mana.ffi.number_from_int")
  assert_eq(ret, 7, "cdataCall integer return compares via assert_eq/cval")

  local fret = mana.ffi.call(mana.ffi.C.libm.fabs, d(-2.5))
  assert_true(type(fret) == "userdata", "cdataCall float return is CData userdata")
  assert_near(mana.ffi.number_from_float(fret), 2.5, 1e-6, "cdataCall float return value via mana.ffi.number_from_float")

  -- Pass scalar CData as argument (not only Lua numbers)
  local arg = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(arg), i32(-99))
  local abs_ret = mana.ffi.call(mana.ffi.C.libc.abs, arg)
  assert_eq(mana.ffi.number_from_int(abs_ret), 99, "cdataCall accepts scalar CData argument")

  -- Pass pointer CData (buffer) as argument
  local buf = char_arr(32)
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("call-arg"))
  assert_eq(mana.ffi.string_from_arr(buf), "call-arg", "cdataCall pointer CData argument (strcpy dest)")
  local n = cval(mana.ffi.call(mana.ffi.C.libc.strlen, mana.ffi.address_of(buf)))
  assert_eq(n, 8, "cdataCall pointer CData argument (strlen)")

  -- Null pointer return is CData; mana.ffi.nil_from_nullptr yields nil
  local missing = mana.ffi.call(mana.ffi.C.libc.strstr, cstr("abc"), cstr("z"))
  assert_true(type(missing) == "userdata", "null pointer return is still CData")
  assert_true(mana.ffi.nil_from_nullptr(missing) == nil, "mana.ffi.nil_from_nullptr on null pointer CData is nil")

  io.stderr:write("[ok] cdataCall return CData + CData arguments\n")

  -- FfiCdataCallWrongNumberOfArguments
  do
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.abs)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.abs, 1, 2)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.strlen)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.strlen, "a", "b")
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.div, 10)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.div, 10, 3, 4)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.memcpy, "dest")
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.memcpy, "dest", "src")
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.memcpy, "d", "s", 4, 5)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.qsort)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.qsort, nil, 0, 4)
    -- variadic: too few fixed args
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.printf)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.snprintf)
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.snprintf, "buf")
    -- zero-arg libc functions still reject extra args
    assert_fails("FfiCdataCallWrongNumberOfArguments", mana.ffi.C.libc.puts, "a", "b")
    io.stderr:write("[ok] wrong number of arguments\n")
  end

  -- FfiCdataCallNotAFunction
  do
    -- scalar cdata (no count argument)
    local _i = mana.ffi.cdata(int32_t)
    assert_fails("FfiCdataCallNotAFunction", _i)
    assert_fails("FfiCdataCallNotAFunction", _i, 1)

    local p = mana.ffi.cdata(point2_t)
    assert_fails("FfiCdataCallNotAFunction", p)
    assert_fails("FfiCdataCallNotAFunction", p, 1, 2)

    local _u = mana.ffi.cdata(i32f32_t)
    assert_fails("FfiCdataCallNotAFunction", _u)

    -- array cdata
    local arr = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[4]"))
    assert_fails("FfiCdataCallNotAFunction", arr)
    assert_fails("FfiCdataCallNotAFunction", arr, 0)

    -- pointer that is not a function pointer
    local ip = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNotAFunction", ip)
    assert_fails("FfiCdataCallNotAFunction", ip, 1)

    local vp = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNotAFunction", vp)

    -- float / bool scalars
    local _f = mana.ffi.cdata(float32_t)
    assert_fails("FfiCdataCallNotAFunction", _f)

    io.stderr:write("[ok] call non-function cdata\n")
  end

  -- FfiCdataCallNullFunction
  do
    local fptr_t = mana.ffi.ctype("types", "int_func_t")
    local null_fn = mana.ffi.ptr_cast(fptr_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNullFunction", null_fn, 5)
    assert_fails("FfiCdataCallNullFunction", null_fn)

    local void_fptr_t = mana.ffi.ctype("types", "void_func_t")
    local null_void = mana.ffi.ptr_cast(void_fptr_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNullFunction", null_void)

    local null_binop = mana.ffi.ptr_cast(binop_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNullFunction", null_binop, 1, 2)

    local null_cmp = mana.ffi.ptr_cast(compar_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNullFunction", null_cmp, nil, nil)

    local dbl_t = mana.ffi.ctype("types", "double_func_t")
    local null_dbl = mana.ffi.ptr_cast(dbl_t, mana.ffi.NULL)
    assert_fails("FfiCdataCallNullFunction", null_dbl, 1.0)

    io.stderr:write("[ok] null function pointer\n")
  end

  -- FfiCallArgExpectedCData - mana.ffi.call accepts only CData arguments
  do
    -- plain Lua values (not cdata) are rejected before conversion
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strlen, 12345)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strlen, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strlen, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strlen, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strlen, false)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.puts, 42)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.puts, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.atoi, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.atof, {})

    -- two pointer args
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, 1, "a")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, "a", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, {}, "a")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, "a", function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, true, "a")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcmp, "a", false)

    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcpy, "dest", {}, 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcpy, "dest", 123, 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcpy, "dest", function() end, 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcpy, {}, "src", 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcpy, 1, "src", 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memset, {}, 0, 4)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memset, true, 0, 4)

    local buf = mana.ffi.cdata(int32_t)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.qsort, mana.ffi.address_of(buf), 2, 4, 123)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.qsort, mana.ffi.address_of(buf), 2, 4, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.qsort, mana.ffi.address_of(buf), 2, 4, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.qsort, mana.ffi.address_of(buf), 2, 4, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.qsort, mana.ffi.address_of(buf), 2, 4, false)

    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.bsearch, nil, mana.ffi.address_of(buf), 2, 4, 0)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.bsearch, nil, mana.ffi.address_of(buf), 2, 4, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.bsearch, nil, mana.ffi.address_of(buf), 2, 4, true)

    io.stderr:write("[ok] non-cdata arguments rejected\n")
  end

  -- CFromLuaUnsupportedFfiType - CData present but conversion fails
  do
    -- mismatched float subtype (fabs expects double, pass float32 cdata)
    local _f32 = f32(1.5)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libm.fabs, _f32)

    -- pass float64 cdata to float-taking fabsf
    local _f64 = f64(2.5)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libm.fabsf, _f64)

    -- Passing raw array cdata to a pointer parameter must fail
    local buf = mana.ffi.cdata(mana.ffi.ctype("types", "char[32]")) -- array cdata, not a pointer cdata
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.strlen, buf)

    -- Integer kind must match exactly (no width / signedness conversion)
    local s16 = i16(-7)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, s16)

    local u32 = u32(42)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, u32)

    local i64 = i64(-1)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, i64)

    -- bool / enum cdata are not silently converted to int
    local b = mana.ffi.int_cast(bool_t, 1)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, b)

    local col = mana.ffi.enum_from_int(color_t, i32(1))
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, col)

    -- aggregate CData where a scalar is expected
    local pt = mana.ffi.cdata(point2_t)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, pt)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.putchar, pt)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.div, pt, (function()
      return i32(3)
    end)())
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.div, (function()
      return i32(10)
    end)(), pt)

    local arr = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[2]"))
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.abs, arr)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.labs, arr)

    io.stderr:write("[ok] unsupported cdata argument types\n")
  end

  -- FfiCallArgExpectedCData - plain Lua values rejected before conversion
  do
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.abs, "not-a-number")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.abs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.abs, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.abs, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.abs, false)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.labs, "x")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.labs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.llabs, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.llabs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.putchar, "A")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libm.fabs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libm.fabs, "not-a-float")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libm.pow, {}, 3)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libm.pow, 2, {})

    io.stderr:write("[ok] non-cdata scalar arguments rejected\n")
  end
end
