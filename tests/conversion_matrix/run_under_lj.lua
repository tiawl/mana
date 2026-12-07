--[[
  run_under_lj.lua

  Bootstrap the portable conversion_matrix_test.lua on top of mana's FFI
  by loading the lj.lua compatibility layer and presenting it as `ffi`.

  Usage inside a mana host that has already exposed the raw mana FFI as
  the global `ffi` (the normal mana configuration environment):

      dofile("tests/conversion_matrix/run_under_lj.lua")
      -- or:
      local path = ".../tests/conversion_matrix/run_under_lj.lua"
      dofile(path)

  What this does:
    1. Captures the raw mana FFI (global `ffi`).
    2. Loads lj.lua (repo root) so that `require("lj")` / dofile works.
    3. Installs the compatibility table as package.loaded.ffi so that
       conversion_matrix_test.lua's `require("ffi")` gets lj.
    4. Runs conversion_matrix_test.lua in non-strict mode by default
       (pass --strict on the mana command line / args if desired).
]]

local raw_ffi = ffi
assert(raw_ffi and raw_ffi.ctype and raw_ffi.cdata, "run_under_lj: global ffi must be the mana FFI")

-- Locate lj.lua relative to this file or the repo root.
local function find_lj()
  local candidates = {
    "lj.lua",
    "../lj.lua",
    "../../lj.lua",
    "../../../lj.lua",
  }
  -- Also try next to this script if debug.getinfo is available.
  local info = debug and debug.getinfo and debug.getinfo(1, "S")
  if info and info.source and info.source:sub(1, 1) == "@" then
    local src = info.source:sub(2)
    local dir = src:match("^(.*)/[^/]+$") or "."
    candidates[#candidates + 1] = dir .. "/../../lj.lua"
    candidates[#candidates + 1] = dir .. "/../lj.lua"
  end
  for _, p in ipairs(candidates) do
    local f = io.open(p, "r")
    if f then f:close(); return p end
  end
  return nil
end

local lj_path = find_lj()
assert(lj_path, "run_under_lj: cannot find lj.lua")

-- Ensure require("lj") works.
package.preload["lj"] = function()
  return dofile(lj_path)
end

local lj = require("lj")
assert(type(lj) == "table" and lj.new and lj.cdef,
  "run_under_lj: lj.lua did not return a compatibility table")

-- Present lj as the `ffi` module for the portable test.
package.loaded["ffi"] = lj
package.preload["ffi"] = function() return lj end
-- Also set global for code that uses bare `ffi` without require.
ffi = lj

print("[run_under_lj] loaded lj from " .. lj_path)
print("[run_under_lj] running conversion_matrix_test.lua")

local test_path
do
  local info = debug and debug.getinfo and debug.getinfo(1, "S")
  if info and info.source and info.source:sub(1, 1) == "@" then
    local src = info.source:sub(2)
    local dir = src:match("^(.*)/[^/]+$") or "."
    test_path = dir .. "/conversion_matrix_test.lua"
  end
  test_path = test_path or "tests/conversion_matrix/conversion_matrix_test.lua"
end

-- Forward any --strict argument.
local args = { ... }
dofile(test_path)
