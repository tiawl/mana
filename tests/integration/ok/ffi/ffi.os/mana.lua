dofile("../common.lua")

function build:testSuite()
  assert_true(ffi.os ~= nil, "ffi.os found")
  print(string.format("  [ok] ffi.os = %s", tostring(ffi.os)))
  print("[ok] ffi.os")
end
