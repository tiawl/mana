dofile("../common.lua")

function build:testSuite()
  -- Per-object finalizers only accept C function / function-pointer CData.
  -- Lua functions must be wrapped with ffi.callback first.

  -- C function finalizer path (free).
  local raw = ffi.C.libc.malloc
  assert_true(raw ~= nil, "libc.malloc available")
  local n = ffi.cdata(size_t)
  ffi.ptrnewderef(ffi.addressof(n), i32(8))
  local mem = ffi.call(raw, n)
  local owned = ffi.gc(mem, ffi.C.libc.free)
  assert_true(owned ~= nil, "ffi.gc with C free finalizer")
  -- Explicitly clear and free so the test does not leak if GC is delayed.
  local cleared = ffi.cleargc(owned)
  assert_true(cleared ~= nil, "ffi.cleargc(cd) returns cdata")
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
  ffi.cleargc(p2)
  p2 = nil
  collectgarbage("collect")
  collectgarbage("collect")
  assert_true(not marked, "cleared callback finalizer is not called")

  -- Metatype __gc is covered in the ffi.metatype section (type-level
  -- finalizers and precedence vs ffi.gc).  The cases above remain the
  -- canonical checks for per-object ffi.gc association and clearing.

  print("[ok] ffi.gc / ffi.cleargc")
end
