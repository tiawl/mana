dofile("../common.lua")

function build:testSuite()
  ffi.namespace("stdarg")
  -- va_list / __builtin_va_list / __va_list_tag are injected by the C frontend.
  -- size_t must still be declared by the user.
  ffi.cdef("stdarg", [[
    typedef unsigned long size_t;

    /* non-variadic functions that take a va_list ABI object */
    int vsnprintf(char *str, size_t size, const char *format, va_list ap);
    int vprintf(const char *format, va_list ap);

    typedef int (*vsnprintf_t)(char *str, size_t size, const char *format, va_list ap);
    typedef void (*va_sink_t)(va_list ap);
    /* Note: functions cannot return va_list on SysV (it is an array type). */
  ]])

  -- ctype by every documented alias name
  local va_t = ffi.ctype("stdarg", "va_list")
  local va_builtin = ffi.ctype("stdarg", "__builtin_va_list")
  local va_tag = ffi.ctype("stdarg", "__va_list_tag")
  assert_true(ffi.isctype(va_t), "ctype(va_list) is CType")
  assert_true(ffi.isctype(va_builtin), "ctype(__builtin_va_list) is CType")
  assert_true(ffi.isctype(va_tag), "ctype(__va_list_tag) is CType")

  -- typeinfo: kind and platform ABI size
  local ti = ffi.statictypeinfo(va_t)
  assert_eq(ti.kind, "va_list", "typeinfo(va_list).kind")
  assert_true(type(ti.size) == "number" and ti.size > 0, "typeinfo(va_list).size > 0")
  assert_true(type(ti.align) == "number" and ti.align > 0, "typeinfo(va_list).align > 0")
  assert_true(type(ti.abi_size) == "number" and ti.abi_size > 0, "typeinfo(va_list).abi_size > 0")
  assert_eq(ti.abi_size, ti.size, "abi_size matches size")

  -- aliases share the same kind / size
  local ti_b = ffi.statictypeinfo(va_builtin)
  local ti_tag = ffi.statictypeinfo(va_tag)
  assert_eq(ti_b.kind, "va_list", "typeinfo(__builtin_va_list).kind")
  assert_eq(ti_tag.kind, "va_list", "typeinfo(__va_list_tag).kind")
  assert_eq(ti_b.size, ti.size, "__builtin_va_list size matches va_list")
  assert_eq(ti_tag.size, ti.size, "__va_list_tag size matches va_list")

  -- sizeof / alignof agree with typeinfo
  assert_eq(ffi.staticsizeof(va_t), ti.size, "sizeof(va_list) == typeinfo.size")
  assert_eq(ffi.alignof(va_t), ti.align, "alignof(va_list) == typeinfo.align")
  assert_eq(ffi.staticsizeof(va_builtin), ti.size, "sizeof(__builtin_va_list)")
  assert_eq(ffi.alignof(va_builtin), ti.align, "alignof(__builtin_va_list)")

  -- typical SysV x86-64 size is 24; accept any size at least a pointer
  assert_true(ti.size >= ptr_size, "va_list size at least a pointer")

  -- cdata allocation (zeroed opaque ABI object)
  local ap = ffi.cdata(va_t)
  assert_true(ffi.iscdata(ap), "cdata(va_list) is CData")
  assert_eq(ffi.runtimesizeof(ap), ti.size, "sizeof(va_list cdata)")
  local ti_cd = ffi.runtimetypeinfo(ap)
  assert_eq(ti_cd.kind, "va_list", "typeinfo(va_list cdata).kind")
  assert_eq(ti_cd.size, ti.size, "typeinfo(va_list cdata).size")

  -- typeof round-trip
  local ap_ct = ffi.typeof(ap)
  assert_true(ffi.isctype(ap_ct), "typeof(va_list cdata) is CType")
  assert_eq(ffi.statictypeinfo(ap_ct).kind, "va_list", "typeof preserves kind")
  assert_eq(ffi.staticsizeof(ap_ct), ti.size, "typeof preserves size")

  -- second independent cdata
  local ap2 = ffi.cdata(va_t)
  assert_true(ap ~= ap2, "distinct va_list cdata objects")
  assert_eq(ffi.runtimetypeinfo(ap2).kind, "va_list", "second cdata still va_list")

  -- function-pointer typedefs that take / return va_list
  -- (typedef T (*name)(...) yields a pointer-to-function CType)
  local function fn_typeinfo(ct)
    local info = ffi.statictypeinfo(ct)
    if info.kind == "pointer" and info.element then
      local pointed = ffi.statictypeinfo(info.element)
      if pointed.kind == "function" then
        return pointed
      end
    end
    return info
  end

  local vsn_t = ffi.ctype("stdarg", "vsnprintf_t")
  local sink_t = ffi.ctype("stdarg", "va_sink_t")

  local vsn_info = fn_typeinfo(vsn_t)
  assert_eq(vsn_info.kind, "function", "vsnprintf_t points to function")
  assert_eq(vsn_info.is_variadic, false, "vsnprintf_t is not variadic (fixed va_list param)")
  assert_true(type(vsn_info.params) == "table", "vsnprintf_t has params")
  assert_eq(#vsn_info.params, 4, "vsnprintf_t has 4 params")
  assert_eq(ffi.statictypeinfo(vsn_info.params[4]).kind, "va_list", "vsnprintf_t last param is va_list")

  local sink_info = fn_typeinfo(sink_t)
  assert_eq(sink_info.kind, "function", "va_sink_t points to function")
  assert_eq(sink_info.is_variadic, false, "va_sink_t not variadic")
  assert_eq(#sink_info.params, 1, "va_sink_t one param")
  assert_eq(ffi.statictypeinfo(sink_info.params[1]).kind, "va_list", "va_sink_t param is va_list")

  -- Contrast: true variadic (...) functions report is_variadic
  local printf_ct = ffi.typeof(ffi.C.libc.printf)
  local printf_info = ffi.statictypeinfo(printf_ct)
  assert_eq(printf_info.is_variadic, true, "printf is_variadic")
  local snprintf_info = ffi.statictypeinfo(ffi.typeof(ffi.C.libc.snprintf))
  assert_eq(snprintf_info.is_variadic, true, "snprintf is_variadic")

  -- Fixed-arity callback that receives a va_list (opaque pass-through)
  local saw = false
  local seen_kind = nil
  local seen_size = nil
  local sink = ffi.callback(sink_t, function(received)
    assert_true(ffi.iscdata(received), "callback arg is CData")
    local rti = ffi.statictypeinfo(ffi.typeof(received))
    seen_kind = rti.kind
    seen_size = rti.size
    saw = true
  end)
  assert_true(sink ~= nil, "callback(va_sink_t) created")
  ffi.call(sink, ap)
  assert_true(saw, "va_list sink callback invoked")
  assert_eq(seen_kind, "va_list", "callback received kind va_list")
  assert_eq(seen_size, ti.size, "callback received matching size")

  -- Second invocation with a different object still works
  saw = false
  ffi.call(sink, ap2)
  assert_true(saw, "va_list sink callback invoked again")

  -- addressof(va_list) yields a pointer to the ABI object
  local ap_ptr = ffi.addressof(ap)
  assert_true(ffi.iscdata(ap_ptr), "addressof(va_list) is CData")
  local pti = ffi.statictypeinfo(ffi.typeof(ap_ptr))
  assert_eq(pti.kind, "pointer", "addressof(va_list) kind pointer")
  assert_eq(ffi.statictypeinfo(pti.element).kind, "va_list", "addressof pointee is va_list")

  print("[ok] first-class va_list")
end
