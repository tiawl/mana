dofile("../common.lua")

function build:testSuite()
  assert_true(ffi.arch ~= nil, "ffi.arch found")
  io.stderr:write(string.format("  [ok] ffi.arch = %s\n", tostring(ffi.arch)))
  io.stderr:write("[ok] ffi.arch\n")
end
