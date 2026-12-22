dofile("../common.lua")

function build:testSuite()
  assert_true(mana.ffi.os ~= nil, "mana.ffi.os found")
  io.stderr:write(string.format("  [ok] mana.ffi.os = %s\n", tostring(mana.ffi.os)))
  io.stderr:write("[ok] mana.ffi.os\n")
end
