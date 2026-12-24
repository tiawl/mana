dofile("../../common.lua")

function build:testSuite()
  mana.ffi.call(mana.ffi.C.libc.srand, u(12345))
  local r1 = mana.ffi.call(mana.ffi.C.libc.rand)
  mana.ffi.call(mana.ffi.C.libc.srand, u(12345))
  local r2 = mana.ffi.call(mana.ffi.C.libc.rand)
  assert_eq(r1, r2, "srand/rand deterministic")
  -- consecutive calls should (almost always) differ
  local r3 = mana.ffi.call(mana.ffi.C.libc.rand)
  assert_true(r3 ~= r1, "rand consecutive differ")
  io.stderr:write("[ok] conversion & misc\n")
end
