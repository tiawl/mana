dofile("../common.lua")

function build:testSuite()
  assert_true(ffi.os ~= nil, "ffi.os found")
  io.stderr:write(string.format("  [ok] ffi.os = %s\n", tostring(ffi.os)))
  io.stderr:write("[ok] ffi.os\n")
end
