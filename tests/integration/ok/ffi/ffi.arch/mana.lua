dofile("../common.lua")

function build:testSuite()
  assert_true(ffi.arch ~= nil, "ffi.arch found")
  print(string.format("  [ok] ffi.arch = %s", tostring(ffi.arch)))
  print("[ok] ffi.arch")
end
