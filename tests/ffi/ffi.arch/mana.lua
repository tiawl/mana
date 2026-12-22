dofile("../common.lua")

function build:testSuite()
  assert_true(mana.ffi.arch ~= nil, "mana.ffi.arch found")
  io.stderr:write(string.format("  [ok] mana.ffi.arch = %s\n", tostring(mana.ffi.arch)))
  io.stderr:write("[ok] mana.ffi.arch\n")
end
