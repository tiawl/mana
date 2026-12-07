dofile("../../common.lua")

function build:testSuite()
  ffi.call(ffi.C.libc.srand, u(12345))
  local r1 = ffi.call(ffi.C.libc.rand)
  ffi.call(ffi.C.libc.srand, u(12345))
  local r2 = ffi.call(ffi.C.libc.rand)
  assert_eq(r1, r2, "srand/rand deterministic")
  -- consecutive calls should (almost always) differ
  local r3 = ffi.call(ffi.C.libc.rand)
  assert_true(r3 ~= r1, "rand consecutive differ")
  io.stderr:write("[ok] conversion & misc\n")
end
