#!/usr/bin/env lua
-- Run all docker-cli POC unit tests (no Docker daemon / mana binary required).
--
--   lua tests/docker-cli/unit/run_all.lua
--   # or from repo root with LUA_PATH set

local function find_repo_root()
   local src = debug.getinfo(1, "S").source
   if src:sub(1, 1) == "@" then src = src:sub(2) end
   local f = io.open("poc/docker-cli/docker/cli_args.lua", "r")
   if f then
      f:close()
      return "./"
   end
   f = io.open("docker/docker/cli_args.lua", "r")
   if f then
      f:close()
      return "./"
   end
   f = io.open("docker/docker-cli.lua", "r")
   if f then
      f:close()
      return "./"
   end
   local dir = src:match("(.*/)") or "./"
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
   repo_root .. "poc/docker-cli/?.lua",
   package.path,
}, ";")

local harness = require("harness")
harness.setup_package_path(repo_root)

io.stdout:write("docker-cli POC unit tests\n")
io.stdout:write("repo root: " .. repo_root .. "\n\n")

io.stdout:write("== cli_args (parser parity with docker CLI conventions) ==\n")
require("test_cli_args")

io.stdout:write("\n== request (query builder & JSON encode) ==\n")
require("test_request")

io.stdout:write("\n== format (official-like table headers) ==\n")
require("test_format")

io.stdout:write("\n== auth (registry credential helpers) ==\n")
require("test_auth")

io.stdout:write("\n== context (scan / use / in-process rebind) ==\n")
require("test_context")

io.stdout:write("\n== registry parse ==\n")
require("test_registry_parse")

io.stdout:write("\n== registry auth ==\n")
require("test_registry_auth")

io.stdout:write("\n== create body helpers (_types) ==\n")
require("test_create_body")

io.stdout:write("\n== container resource module ==\n")
require("test_container")

io.stdout:write("\n== image resource module ==\n")
require("test_image")

io.stdout:write("\n== network resource module ==\n")
require("test_network")

io.stdout:write("\n== volume resource module ==\n")
require("test_volume")

io.stdout:write("\n== system resource module ==\n")
require("test_system")

io.stdout:write("\n== builder + build_progress ==\n")
require("test_builder")

io.stdout:write("\n== manifest ==\n")
require("test_manifest")

io.stdout:write("\n== dispatch source (registered commands & help) ==\n")
require("test_dispatch_source").run(repo_root)

local ok = harness.summary()
os.exit(ok and 0 or 1)
