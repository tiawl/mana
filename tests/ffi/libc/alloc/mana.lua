dofile("../../common.lua")

function build:testSuite()
  -- malloc(0) is implementation-defined (NULL or unique pointer); just ensure no crash
  local p0 = ffi.call(ffi.C.libc.malloc, sz(0))
  if p0 ~= nil then
  ffi.call(ffi.C.libc.free, p0)
  end
  io.stderr:write("  [ok] malloc(0) handled\n")

  local cptr = ffi.call(ffi.C.libc.calloc, sz(4), sz(8))
  assert_true(cptr ~= nil, "calloc")
  local u8 = ffi.ptr_cast(uint8_ptr_t, cptr)
  for i = 0, 31 do
    assert_eq(pget(u8, i), 0, "calloc zeroed byte " .. i)
  end
  local rptr = ffi.call(ffi.C.libc.realloc, cptr, sz(64))
  assert_true(rptr ~= nil, "realloc")
  ffi.call(ffi.C.libc.free, rptr)

  local rnull = ffi.call(ffi.C.libc.realloc, ffi.NULL, sz(16))
  assert_true(rnull ~= nil, "realloc(NULL)")
  ffi.call(ffi.C.libc.free, rnull)

  -- realloc to zero is implementation-defined; free result if non-NULL
  local rz = ffi.call(ffi.C.libc.realloc, ffi.call(ffi.C.libc.malloc, sz(8)), sz(0))
  if rz ~= nil then
    ffi.call(ffi.C.libc.free, rz)
  end
  io.stderr:write("  [ok] realloc size=0 handled\n")
end
