-- Ensure require("lj") works.
package.preload["lj"] = function()
  return dofile(arg[1])
end

local lj = require("lj")

-- Present lj as the `ffi` module for the portable test.
package.loaded["ffi"] = lj
package.preload["ffi"] = function() return lj end
-- Also set global for code that uses bare `ffi` without require.
ffi = lj

function build:testSuite()
  dofile("test.lua")
end
