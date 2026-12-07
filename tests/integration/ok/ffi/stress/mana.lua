dofile("../common.lua")

function build:testSuite()
  ffi.namespace("stress")
  local decls = {}
  for i = 1, 32 do
    decls[#decls + 1] = string.format("int stress_func_%02d(int x);", i)
  end
  ffi.cdef("stress", table.concat(decls, "\n"))
  print("[ok] many declarations in one cdef")
end
