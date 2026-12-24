dofile("../common.lua")

function build:testSuite()
  mana.ffi.namespace("stress")
  local decls = {}
  for i = 1, 32 do
    decls[#decls + 1] = string.format("int stress_func_%02d(int x);", i)
  end
  mana.ffi.cdef("stress", table.concat(decls, "\n"))
  io.stderr:write("[ok] many declarations in one cdef\n")
end
