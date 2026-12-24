dofile("../../common.lua")

function build:testSuite()
  -- malloc(0) is implementation-defined (NULL or unique pointer); just ensure no crash
  local p0 = mana.ffi.call(mana.ffi.C.libc.malloc, sz(0))
  if p0 ~= nil then
  mana.ffi.call(mana.ffi.C.libc.free, p0)
  end
  io.stderr:write("  [ok] malloc(0) handled\n")

  local cptr = mana.ffi.call(mana.ffi.C.libc.calloc, sz(4), sz(8))
  assert_true(cptr ~= nil, "calloc")
  local u8 = mana.ffi.ptr_cast(uint8_ptr_t, cptr)
  for i = 0, 31 do
    assert_eq(pget(u8, i), 0, "calloc zeroed byte " .. i)
  end
  local rptr = mana.ffi.call(mana.ffi.C.libc.realloc, cptr, sz(64))
  assert_true(rptr ~= nil, "realloc")
  mana.ffi.call(mana.ffi.C.libc.free, rptr)

  local rnull = mana.ffi.call(mana.ffi.C.libc.realloc, mana.ffi.NULL, sz(16))
  assert_true(rnull ~= nil, "realloc(NULL)")
  mana.ffi.call(mana.ffi.C.libc.free, rnull)

  -- realloc to zero is implementation-defined; free result if non-NULL
  local rz = mana.ffi.call(mana.ffi.C.libc.realloc, mana.ffi.call(mana.ffi.C.libc.malloc, sz(8)), sz(0))
  if rz ~= nil then
    mana.ffi.call(mana.ffi.C.libc.free, rz)
  end
  io.stderr:write("  [ok] realloc size=0 handled\n")
end
