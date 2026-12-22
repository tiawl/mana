dofile("../common.lua")

function build:testSuite()
  -- Per-object finalizers only accept C function / function-pointer CData.
  -- Lua functions must be wrapped with mana.ffi.callback first.

  -- C function finalizer path (free).
  local raw = mana.ffi.C.libc.malloc
  assert_true(raw ~= nil, "libc.malloc available")
  local n = mana.ffi.cdata(size_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(n), i32(8))
  local mem = mana.ffi.call(raw, n)
  local owned = mana.ffi.gc(mem, mana.ffi.C.libc.free)
  assert_true(owned ~= nil, "mana.ffi.gc with C free finalizer")
  -- Explicitly clear and free so the test does not leak if GC is delayed.
  local cleared = mana.ffi.clear_gc(owned)
  assert_true(cleared ~= nil, "mana.ffi.clear_gc(cd) returns cdata")
  mana.ffi.call(mana.ffi.C.libc.free, owned)

  -- Re-associate and let GC own the lifetime (association success is the check).
  local mem2 = mana.ffi.call(raw, n)
  local owned2 = mana.ffi.gc(mem2, mana.ffi.C.libc.free)
  assert_true(owned2 ~= nil, "mana.ffi.gc re-associate")
  owned2 = nil
  collectgarbage("collect")
  collectgarbage("collect")

  -- Lua finalizer via mana.ffi.callback: convert Lua function to C function cdata.
  local marked = false
  local void_fn_t = mana.ffi.ctype("libc", "void (*)(void *)")
  local cb = mana.ffi.callback(void_fn_t, function(cd)
    marked = true
  end)
  local p2 = mana.ffi.gc(mana.ffi.cdata(void_ptr_t), cb)
  assert_true(p2 ~= nil, "mana.ffi.gc with callback finalizer")
  -- Clear so we do not depend on GC invoking the callback during the suite.
  mana.ffi.clear_gc(p2)
  p2 = nil
  collectgarbage("collect")
  collectgarbage("collect")
  assert_true(not marked, "cleared callback finalizer is not called")

  -- Metatype __gc is covered in the mana.ffi.metatype section (type-level
  -- finalizers and precedence vs mana.ffi.gc).  The cases above remain the
  -- canonical checks for per-object mana.ffi.gc association and clearing.


  -- clear_gc returns the same cdata; re-gc after clear
  do
    local n = mana.ffi.cdata(size_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(n), i32(16))
    local mem = mana.ffi.call(mana.ffi.C.libc.malloc, n)
    local owned = mana.ffi.gc(mem, mana.ffi.C.libc.free)
    local cleared = mana.ffi.clear_gc(owned)
    assert_true(cleared ~= nil, "clear_gc returns cdata")
    -- re-associate after clear
    local owned2 = mana.ffi.gc(cleared, mana.ffi.C.libc.free)
    assert_true(owned2 ~= nil, "re-gc after clear_gc")
    mana.ffi.clear_gc(owned2)
    mana.ffi.call(mana.ffi.C.libc.free, owned2)
    io.stderr:write("[ok] clear_gc then re-gc\n")
  end

  -- Error cases for mana.ffi.gc
  assert_fails("FfiGcMissingArgs", mana.ffi.gc)
  assert_fails("FfiGcMissingArgs", mana.ffi.gc, mana.ffi.cdata(void_ptr_t))
  assert_fails("FfiGcExpectedCData", mana.ffi.gc, 123, mana.ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", mana.ffi.gc, {}, mana.ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", mana.ffi.gc, "x", mana.ffi.C.libc.free)
  assert_fails("FfiGcExpectedCData", mana.ffi.gc, true, mana.ffi.C.libc.free)
  -- finalizer must be C function / function-pointer cdata, not a bare Lua function
  assert_fails("FfiGcBadFinalizer", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), function() end)
  assert_fails("FfiGcBadFinalizer", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), 42)
  assert_fails("FfiGcBadFinalizer", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), {})
  assert_fails("FfiGcBadFinalizer", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), "free")
  assert_fails("FfiGcBadFinalizer", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), true)
  assert_fails("FfiGcBadFinalizerType", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), i32(5))
  assert_fails("FfiGcBadFinalizerType", mana.ffi.gc, mana.ffi.cdata(void_ptr_t), mana.ffi.struct_from_table(point2_t, { x = 25, y = 52 }))

  -- Error cases for mana.ffi.clear_gc
  assert_fails("FfiClearGcMissingArg", mana.ffi.clear_gc)
  assert_fails("FfiClearGcExpectedCData", mana.ffi.clear_gc, 123)
  assert_fails("FfiClearGcExpectedCData", mana.ffi.clear_gc, {})
  assert_fails("FfiClearGcExpectedCData", mana.ffi.clear_gc, "x")
  assert_fails("FfiClearGcExpectedCData", mana.ffi.clear_gc, true)
  assert_fails("FfiClearGcExpectedCData", mana.ffi.clear_gc, function() end)

  io.stderr:write("[ok] mana.ffi.gc / mana.ffi.clear_gc error cases\n")
  io.stderr:write("[ok] mana.ffi.gc / mana.ffi.clear_gc\n")
end
