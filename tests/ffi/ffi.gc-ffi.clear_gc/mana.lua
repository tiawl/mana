dofile("../common.lua")

function build:testSuite()
  -- Per-object finalizers only accept C function / function-pointer CData.
  -- Lua functions must be wrapped with ffi.callback first.

  -- C function finalizer path (free).
  local raw = ffi.C.libc.malloc
  assert_true(raw ~= nil, "libc.malloc available")
  local n = ffi.cdata(size_t)
  ffi.ptr_new_deref(ffi.address_of(n), i32(8))
  local mem = ffi.call(raw, n)
  local owned = ffi.gc(mem, ffi.C.libc.free)
  assert_true(owned ~= nil, "ffi.gc with C free finalizer")
  -- Explicitly clear and free so the test does not leak if GC is delayed.
  local cleared = ffi.clear_gc(owned)
  assert_true(cleared ~= nil, "ffi.clear_gc(cd) returns cdata")
  ffi.call(ffi.C.libc.free, owned)

  -- Re-associate and let GC own the lifetime (association success is the check).
  local mem2 = ffi.call(raw, n)
  local owned2 = ffi.gc(mem2, ffi.C.libc.free)
  assert_true(owned2 ~= nil, "ffi.gc re-associate")
  owned2 = nil
  collectgarbage("collect")
  collectgarbage("collect")

  -- Lua finalizer via ffi.callback: convert Lua function to C function cdata.
  local marked = false
  local void_fn_t = ffi.ctype("libc", "void (*)(void *)")
  local cb = ffi.callback(void_fn_t, function(cd)
    marked = true
  end)
  local p2 = ffi.gc(ffi.cdata(void_ptr_t), cb)
  assert_true(p2 ~= nil, "ffi.gc with callback finalizer")
  -- Clear so we do not depend on GC invoking the callback during the suite.
  ffi.clear_gc(p2)
  p2 = nil
  collectgarbage("collect")
  collectgarbage("collect")
  assert_true(not marked, "cleared callback finalizer is not called")

  -- Metatype __gc is covered in the ffi.metatype section (type-level
  -- finalizers and precedence vs ffi.gc).  The cases above remain the
  -- canonical checks for per-object ffi.gc association and clearing.


  -- clear_gc returns the same cdata; re-gc after clear
  do
    local n = ffi.cdata(size_t)
    ffi.ptr_new_deref(ffi.address_of(n), i32(16))
    local mem = ffi.call(ffi.C.libc.malloc, n)
    local owned = ffi.gc(mem, ffi.C.libc.free)
    local cleared = ffi.clear_gc(owned)
    assert_true(cleared ~= nil, "clear_gc returns cdata")
    -- re-associate after clear
    local owned2 = ffi.gc(cleared, ffi.C.libc.free)
    assert_true(owned2 ~= nil, "re-gc after clear_gc")
    ffi.clear_gc(owned2)
    ffi.call(ffi.C.libc.free, owned2)
    io.stderr:write("[ok] clear_gc then re-gc\n")
  end

  -- Error cases for ffi.gc
  assert_fails("FfiGcMissingArgs", ffi.gc)
  assert_fails("FfiGcMissingArgs", ffi.gc, ffi.cdata(void_ptr_t))
  assert_fails("FfiGcExpectedCData", ffi.gc, 123, ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", ffi.gc, {}, ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", ffi.gc, "x", ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", ffi.gc, true, ffi.C.libc.free)
  -- finalizer must be C function / function-pointer cdata, not a bare Lua function
  assert_fails("FfiGcBadFinalizer", ffi.gc, ffi.cdata(void_ptr_t), function() end)
  assert_fails("FfiGcBadFinalizer", ffi.gc, ffi.cdata(void_ptr_t), 42)
  assert_fails("FfiGcBadFinalizer", ffi.gc, ffi.cdata(void_ptr_t), {})
  assert_fails("FfiGcBadFinalizer", ffi.gc, ffi.cdata(void_ptr_t), "free")
  assert_fails("FfiGcBadFinalizer", ffi.gc, ffi.cdata(void_ptr_t), true)
  assert_fails("FfiGcBadFinalizerType", ffi.gc, ffi.cdata(void_ptr_t), i32(5))
  assert_fails("FfiGcBadFinalizerType", ffi.gc, ffi.cdata(void_ptr_t), ffi.struct_from_table(point2_t, { x = 25, y = 52 }))

  -- Error cases for ffi.clear_gc
  assert_fails("FfiClearGcMissingArg", ffi.clear_gc)
  assert_fails("FfiClearGcExpectedCData", ffi.clear_gc, 123)
  assert_fails("FfiClearGcExpectedCData", ffi.clear_gc, {})
  assert_fails("FfiClearGcExpectedCData", ffi.clear_gc, "x")
  assert_fails("FfiClearGcExpectedCData", ffi.clear_gc, true)
  assert_fails("FfiClearGcExpectedCData", ffi.clear_gc, function() end)

  io.stderr:write("[ok] ffi.gc / ffi.clear_gc error cases\n")
  io.stderr:write("[ok] ffi.gc / ffi.clear_gc\n")
end
