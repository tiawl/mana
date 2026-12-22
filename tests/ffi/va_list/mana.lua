dofile("../common.lua")

function build:testSuite()
  mana.ffi.namespace("stdarg")
  -- va_list / __builtin_va_list / __va_list_tag are injected by the C frontend.
  -- size_t must still be declared by the user.
  mana.ffi.cdef("stdarg", [[
    typedef unsigned long size_t;

    /* non-variadic functions that take a va_list ABI object */
    int vsnprintf(char *str, size_t size, const char *format, va_list ap);
    int vprintf(const char *format, va_list ap);

    typedef int (*vsnprintf_t)(char *str, size_t size, const char *format, va_list ap);
    typedef void (*va_sink_t)(va_list ap);
    /* Note: functions cannot return va_list on SysV (it is an array type). */
  ]])

  -- ctype by every documented alias name
  local va_t = mana.ffi.ctype("stdarg", "va_list")
  local va_builtin = mana.ffi.ctype("stdarg", "__builtin_va_list")
  local va_tag = mana.ffi.ctype("stdarg", "__va_list_tag")
  assert_true(mana.ffi.is_ctype(va_t), "ctype(va_list) is CType")
  assert_true(mana.ffi.is_ctype(va_builtin), "ctype(__builtin_va_list) is CType")
  assert_true(mana.ffi.is_ctype(va_tag), "ctype(__va_list_tag) is CType")

  -- typeinfo: kind and platform ABI size
  local ti = mana.ffi.static_type_info(va_t)
  assert_eq(ti.kind, "va_list", "typeinfo(va_list).kind")
  assert_true(type(ti.size) == "number" and ti.size > 0, "typeinfo(va_list).size > 0")
  assert_true(type(ti.align) == "number" and ti.align > 0, "typeinfo(va_list).align > 0")
  assert_true(type(ti.abi_size) == "number" and ti.abi_size > 0, "typeinfo(va_list).abi_size > 0")
  assert_eq(ti.abi_size, ti.size, "abi_size matches size")

  -- aliases share the same kind / size
  local ti_b = mana.ffi.static_type_info(va_builtin)
  local ti_tag = mana.ffi.static_type_info(va_tag)
  assert_eq(ti_b.kind, "va_list", "typeinfo(__builtin_va_list).kind")
  assert_eq(ti_tag.kind, "va_list", "typeinfo(__va_list_tag).kind")
  assert_eq(ti_b.size, ti.size, "__builtin_va_list size matches va_list")
  assert_eq(ti_tag.size, ti.size, "__va_list_tag size matches va_list")

  -- sizeof / align_of agree with typeinfo
  assert_eq(mana.ffi.static_size_of(va_t), ti.size, "sizeof(va_list) == typeinfo.size")
  assert_eq(mana.ffi.align_of(va_t), ti.align, "align_of(va_list) == typeinfo.align")
  assert_eq(mana.ffi.static_size_of(va_builtin), ti.size, "sizeof(__builtin_va_list)")
  assert_eq(mana.ffi.align_of(va_builtin), ti.align, "align_of(__builtin_va_list)")

  -- typical SysV x86-64 size is 24; accept any size at least a pointer
  assert_true(ti.size >= ptr_size, "va_list size at least a pointer")

  -- cdata allocation (zeroed opaque ABI object)
  local ap = mana.ffi.cdata(va_t)
  assert_true(mana.ffi.is_cdata(ap), "cdata(va_list) is CData")
  assert_eq(mana.ffi.runtime_size_of(ap), ti.size, "sizeof(va_list cdata)")
  local ti_cd = mana.ffi.runtime_type_info(ap)
  assert_eq(ti_cd.kind, "va_list", "typeinfo(va_list cdata).kind")
  assert_eq(ti_cd.size, ti.size, "typeinfo(va_list cdata).size")

  -- type_of round-trip
  local ap_ct = mana.ffi.type_of(ap)
  assert_true(mana.ffi.is_ctype(ap_ct), "type_of(va_list cdata) is CType")
  assert_eq(mana.ffi.static_type_info(ap_ct).kind, "va_list", "type_of preserves kind")
  assert_eq(mana.ffi.static_size_of(ap_ct), ti.size, "type_of preserves size")

  -- second independent cdata
  local ap2 = mana.ffi.cdata(va_t)
  assert_true(ap ~= ap2, "distinct va_list cdata objects")
  assert_eq(mana.ffi.runtime_type_info(ap2).kind, "va_list", "second cdata still va_list")

  -- function-pointer typedefs that take / return va_list
  -- (typedef T (*name)(...) yields a pointer-to-function CType)
  local function fn_typeinfo(ct)
    local info = mana.ffi.static_type_info(ct)
    if info.kind == "pointer" and info.element then
      local pointed = mana.ffi.static_type_info(info.element)
      if pointed.kind == "function" then
        return pointed
      end
    end
    return info
  end

  local vsn_t = mana.ffi.ctype("stdarg", "vsnprintf_t")
  local sink_t = mana.ffi.ctype("stdarg", "va_sink_t")

  local vsn_info = fn_typeinfo(vsn_t)
  assert_eq(vsn_info.kind, "function", "vsnprintf_t points to function")
  assert_eq(vsn_info.is_variadic, false, "vsnprintf_t is not variadic (fixed va_list param)")
  assert_true(type(vsn_info.params) == "table", "vsnprintf_t has params")
  assert_eq(#vsn_info.params, 4, "vsnprintf_t has 4 params")
  assert_eq(mana.ffi.static_type_info(vsn_info.params[4]).kind, "va_list", "vsnprintf_t last param is va_list")

  local sink_info = fn_typeinfo(sink_t)
  assert_eq(sink_info.kind, "function", "va_sink_t points to function")
  assert_eq(sink_info.is_variadic, false, "va_sink_t not variadic")
  assert_eq(#sink_info.params, 1, "va_sink_t one param")
  assert_eq(mana.ffi.static_type_info(sink_info.params[1]).kind, "va_list", "va_sink_t param is va_list")

  -- Contrast: true variadic (...) functions report is_variadic
  local printf_ct = mana.ffi.type_of(mana.ffi.C.libc.printf)
  local printf_info = mana.ffi.static_type_info(printf_ct)
  assert_eq(printf_info.is_variadic, true, "printf is_variadic")
  local snprintf_info = mana.ffi.static_type_info(mana.ffi.type_of(mana.ffi.C.libc.snprintf))
  assert_eq(snprintf_info.is_variadic, true, "snprintf is_variadic")

  -- Fixed-arity callback that receives a va_list (opaque pass-through)
  local saw = false
  local seen_kind = nil
  local seen_size = nil
  local sink = mana.ffi.callback(sink_t, function(received)
    assert_true(mana.ffi.is_cdata(received), "callback arg is CData")
    local rti = mana.ffi.static_type_info(mana.ffi.type_of(received))
    seen_kind = rti.kind
    seen_size = rti.size
    saw = true
  end)
  assert_true(sink ~= nil, "callback(va_sink_t) created")
  mana.ffi.call(sink, ap)
  assert_true(saw, "va_list sink callback invoked")
  assert_eq(seen_kind, "va_list", "callback received kind va_list")
  assert_eq(seen_size, ti.size, "callback received matching size")

  -- Second invocation with a different object still works
  saw = false
  mana.ffi.call(sink, ap2)
  assert_true(saw, "va_list sink callback invoked again")

  -- address_of(va_list) yields a pointer to the ABI object
  local ap_ptr = mana.ffi.address_of(ap)
  assert_true(mana.ffi.is_cdata(ap_ptr), "address_of(va_list) is CData")
  local pti = mana.ffi.static_type_info(mana.ffi.type_of(ap_ptr))
  assert_eq(pti.kind, "pointer", "address_of(va_list) kind pointer")
  assert_eq(mana.ffi.static_type_info(pti.element).kind, "va_list", "address_of pointee is va_list")

  io.stderr:write("[ok] first-class va_list\n")

  -- First-class va_list: error / rejection edge cases
  do
    mana.ffi.namespace("stdarg_err")
    -- va_list aliases are injected by the C frontend; only size_t is user-supplied.
    mana.ffi.cdef("stdarg_err", [[
      typedef unsigned long size_t;
      typedef void (*va_sink_t)(va_list ap);
      typedef int (*vsnprintf_t)(char *str, size_t size, const char *format, va_list ap);
      typedef int (*variadic_func_t)(const char *fmt, ...);
    ]])

    local va_t = mana.ffi.ctype("stdarg_err", "va_list")
    local sink_t = mana.ffi.ctype("stdarg_err", "va_sink_t")
    local vsn_t = mana.ffi.ctype("stdarg_err", "vsnprintf_t")
    local var_fptr_t = mana.ffi.ctype("stdarg_err", "variadic_func_t")

    -- *splat helpers do not accept va_list
    do
      assert_fails("FfiArrsplatUnsupportedFfiType", mana.ffi.arr_splat, va_t, i32(0))
      assert_fails("FfiVecsplatUnsupportedFfiType", mana.ffi.vec_splat, va_t, i32(0))
      assert_fails("FfiStructsplatUnsupportedFfiType", mana.ffi.struct_splat, va_t, 0)
      assert_fails("FfiUnionsplatUnsupportedFfiType", mana.ffi.union_splat, va_t, 0xFF)
    end

    -- specialised casts reject va_list as destination
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, va_t, 0)
    assert_fails("FfiFloatcastNotFloatType", mana.ffi.float_cast, va_t, 0.0)
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, va_t, nil)
    assert_fails("FfiIntfromfloatNotIntegerType", mana.ffi.int_from_float, va_t, 1.0)

    -- bit_cast size mismatch: va_list size is not equal to int32
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, va_t, ic)
    end
    do
      local ap = mana.ffi.cdata(va_t)
      assert_fails("FfiBitcastSizeMismatch", mana.ffi.bit_cast, int32_t, ap)
    end

    -- calling a va_list sink with wrong argument types
    -- (userdata callback is routed through mana.ffi.call by assert_fails)
    local sink = mana.ffi.callback(sink_t, function(ap) end)
    assert_fails("FfiCdataCallWrongNumberOfArguments", sink)
    -- non-va_list cdata as the va_list parameter
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("CFromLuaUnsupportedFfiType", sink, ic)
    end
    do
      local fc = (function()
        return f32(0.0)
      end)()
      assert_fails("CFromLuaUnsupportedFfiType", sink, fc)
    end
    do
      local pp = mana.ffi.cdata(int32_ptr_t)
      assert_fails("CFromLuaUnsupportedFfiType", sink, pp)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("CFromLuaUnsupportedFfiType", sink, pc)
    end
    -- plain Lua values rejected before conversion
    assert_fails("FfiCallArgExpectedCData", sink, 0)
    assert_fails("FfiCallArgExpectedCData", sink, nil)
    assert_fails("FfiCallArgExpectedCData", sink, "va_list")
    assert_fails("FfiCallArgExpectedCData", sink, {})
    assert_fails("FfiCallArgExpectedCData", sink, true)

    -- variadic callbacks remain unsupported (contrast with fixed va_list param)
    assert_fails("FfiCallbackVariadicUnsupported", mana.ffi.callback, var_fptr_t, function(fmt, ...) end)

    -- fixed-arity callback with va_list still requires a Lua function
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, sink_t, 42)
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, sink_t, nil)
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, sink_t, "fn")
    assert_fails("FfiCallbackMissingArgs", mana.ffi.callback, sink_t)

    -- vsnprintf_t call arity / type edges (4 fixed params including va_list)
    do
      local vsn_cb = mana.ffi.callback(vsn_t, function(str, size, fmt, ap)
        return 0
      end)
      assert_fails("FfiCdataCallWrongNumberOfArguments", vsn_cb)
      assert_fails("FfiCdataCallWrongNumberOfArguments", vsn_cb, mana.ffi.cdata(int32_ptr_t))
      -- wrong type for the va_list slot (4th arg)
      local buf = mana.ffi.cdata(mana.ffi.ctype("types", "char[8]"))
      local n = (function()
        return mana.ffi.int_cast(size_t, 8)
      end)()
      local fmt = (function()
        local _ct = mana.ffi.ctype("types", "char[4]")
        local _a = mana.ffi.cdata(_ct)
        for _i=1,2 do
          mana.ffi.arr_new_index(_a, _i - 1, ch(string.byte("%d", _i)))
        end
        mana.ffi.arr_new_index(_a, 2, i32(0))
        return _a
      end)()
      local bad = (function()
        return i32(0)
      end)()
      assert_fails("CFromLuaUnsupportedFfiType", vsn_cb,
        mana.ffi.address_of(buf), n, mana.ffi.address_of(fmt), bad)
      -- non-CData in a fixed slot
      assert_fails("FfiCallArgExpectedCData", vsn_cb,
        mana.ffi.address_of(buf), n, mana.ffi.address_of(fmt), 0)
    end

    io.stderr:write("[ok] va_list error cases\n")
  end
end
