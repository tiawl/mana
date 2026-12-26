#!/usr/bin/env lua
-- Run all docker-cli POC unit tests (no Docker daemon / mana binary required).
--
--   lua tests/docker-cli/unit/run_all.lua
--   # or from repo root with LUA_PATH set

local function find_repo_root()
   local src = debug.getinfo(1, "S").source
   if src:sub(1, 1) == "@" then src = src:sub(2) end
   -- .../tests/docker-cli/unit/run_all.lua -> repo root
   local dir = src:match("(.*/)")
   if not dir then dir = "./" end
   -- unit/ -> docker-cli/ -> tests/ -> root
   local root = dir .. "../../../"
   return root:gsub("/+$", "") .. "/"
end

local repo_root = find_repo_root()
if arg and arg[1] then
   repo_root = arg[1]
   if repo_root:sub(-1) ~= "/" then repo_root = repo_root .. "/" end
end

package.path = table.concat({
   repo_root .. "tests/docker-cli/unit/?.lua",
   repo_root .. "docker/?.lua",
   repo_root .. "docker/?/init.lua",
   package.path,
}, ";")

local harness = require("harness")
harness.setup_package_path(repo_root)

io.stdout:write("docker-cli POC unit tests\n")
io.stdout:write("repo root: " .. repo_root .. "\n\n")

io.stdout:write("== cli_args (parser parity with docker CLI conventions) ==\n")
require("test_cli_args")

io.stdout:write("\n== format (official-like table headers) ==\n")
require("test_format")

io.stdout:write("\n== dispatch source (registered commands & help) ==\n")
require("test_dispatch_source").run(repo_root)

local ok = harness.summary()
os.exit(ok and 0 or 1)
