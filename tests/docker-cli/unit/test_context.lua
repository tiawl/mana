-- Unit tests for docker.context (scan / use with in-process rebind).
-- Stubs mana + os.getenv so no Docker daemon or real home dir is required.

local harness = require("harness")

local set_host_calls = {}
local captured_fns = {}

-- Stub mana before requiring the module.
package.loaded["docker.context"] = nil
_G.mana = {
   build = {
      -- Signature is add_custom_task(fn, opts?); accept either arg position.
      add_custom_task = function(a, b)
         local fn = type(a) == "function" and a or b
         if type(fn) == "function" then
            captured_fns[#captured_fns + 1] = fn
         end
         return {
            output = nil,
            depends_on = function() end,
         }
      end,
   },
   run = {
      docker_set_host = function(uri)
         set_host_calls[#set_host_calls + 1] = uri
      end,
      docker_rebind_from_env = function()
         set_host_calls[#set_host_calls + 1] = "__from_env__"
      end,
   },
}

local function make_tmpdir()
   local base = (os.getenv("TMPDIR") or "/tmp") .. "/mana-context-test-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
   -- Best-effort mkdir via shell (portable enough for unit tests).
   os.execute('mkdir -p "' .. base .. '/contexts/meta/deadbeef"')
   return base
end

local function write_file(path, data)
   local f, err = io.open(path, "wb")
   if not f then error("write_file failed: " .. tostring(path) .. " " .. tostring(err)) end
   f:write(data)
   f:close()
end

local function read_file(path)
   local f = io.open(path, "rb")
   if not f then return nil end
   local data = f:read("*a")
   f:close()
   return data
end

local function with_docker_config(tmp, body)
   local real_getenv = os.getenv
   os.getenv = function(key)
      if key == "DOCKER_CONFIG" then
         return tmp
      end
      if key == "DOCKER_HOST" then
         return "unix:///var/run/docker.sock"
      end
      return real_getenv(key)
   end
   local ok, err = pcall(body)
   os.getenv = real_getenv
   if not ok then error(err) end
end

local function cleanup(tmp)
   os.execute('rm -rf "' .. tmp .. '"')
end

-- Reload context with current stubs.
local function load_context()
   package.loaded["docker.context"] = nil
   return require("docker.context")
end

local function test_scan_default_only()
   local tmp = make_tmpdir()
   write_file(tmp .. "/config.json", "{}")
   with_docker_config(tmp, function()
      local Context = load_context()
      local list, current = Context._scan()
      harness.eq(current, "default", "empty config currentContext defaults to default")
      harness.is_true(#list >= 1, "scan returns at least the default context")
      harness.eq(list[1].Name, "default", "first entry is default")
      harness.is_true(list[1].Current == true, "default is current when unset")
      harness.contains(list[1].DockerEndpoint, "unix://", "default endpoint is a unix socket URI")
   end)
   cleanup(tmp)
end

local function test_scan_named_context()
   local tmp = make_tmpdir()
   write_file(tmp .. "/config.json", '{"currentContext":"remote"}')
   write_file(tmp .. "/contexts/meta/mana-name-map.json", '{"remote":"deadbeef"}')
   write_file(tmp .. "/contexts/meta/deadbeef/meta.json",
      '{"Name":"remote","Description":"remote engine","Endpoints":{"docker":{"Host":"tcp://127.0.0.1:2375"}}}')
   with_docker_config(tmp, function()
      local Context = load_context()
      local list, current = Context._scan()
      harness.eq(current, "remote", "currentContext read from config.json")
      local found = nil
      for _, c in ipairs(list) do
         if c.Name == "remote" then found = c break end
      end
      harness.is_true(found ~= nil, "named context appears in scan")
      harness.eq(found.DockerEndpoint, "tcp://127.0.0.1:2375", "endpoint parsed from meta Endpoints.Host")
      harness.is_true(found.Current == true, "named context marked current")
      harness.eq(found.Description, "remote engine", "description parsed")
   end)
   cleanup(tmp)
end

local function test_use_rebinds_and_writes_sidecar()
   local tmp = make_tmpdir()
   write_file(tmp .. "/config.json", '{"currentContext":"default"}')
   write_file(tmp .. "/contexts/meta/mana-name-map.json", '{"remote":"deadbeef"}')
   write_file(tmp .. "/contexts/meta/deadbeef/meta.json",
      '{"Name":"remote","Description":"remote","Endpoints":{"docker":{"Host":"unix:///tmp/other.sock"}}}')

   set_host_calls = {}
   captured_fns = {}

   with_docker_config(tmp, function()
      local Context = load_context()
      local task = Context.use_task("remote")
      harness.is_true(task ~= nil, "use_task returns a task handle")
      harness.eq(#captured_fns, 1, "use_task registered one custom task body")

      -- Execute the run-phase body.
      local result = captured_fns[1]()
      harness.is_true(type(result) == "table", "use_task body returns the context table")
      harness.eq(result.Name, "remote", "returned context is remote")

      harness.eq(#set_host_calls, 1, "docker_set_host called once")
      harness.eq(set_host_calls[1], "unix:///tmp/other.sock", "docker_set_host received the context endpoint")

      local cfg = read_file(tmp .. "/config.json") or ""
      harness.contains(cfg, '"currentContext": "remote"', "config.json currentContext updated")

      local env = read_file(tmp .. "/mana-active-context.env") or ""
      harness.contains(env, "DOCKER_HOST=unix:///tmp/other.sock", "sidecar writes DOCKER_HOST")
      harness.contains(env, "DOCKER_CONTEXT=remote", "sidecar writes DOCKER_CONTEXT")
   end)
   cleanup(tmp)
end

local function test_use_unknown_context_errors()
   local tmp = make_tmpdir()
   write_file(tmp .. "/config.json", "{}")
   captured_fns = {}
   with_docker_config(tmp, function()
      local Context = load_context()
      Context.use_task("does-not-exist")
      local ok, err = pcall(captured_fns[1])
      harness.is_false(ok, "use of unknown context raises")
      harness.contains(tostring(err), "context not found", "error mentions context not found")
   end)
   cleanup(tmp)
end

local function test_show_and_inspect()
   local tmp = make_tmpdir()
   write_file(tmp .. "/config.json", '{"currentContext":"remote"}')
   write_file(tmp .. "/contexts/meta/mana-name-map.json", '{"remote":"deadbeef"}')
   write_file(tmp .. "/contexts/meta/deadbeef/meta.json",
      '{"Name":"remote","Description":"d","Endpoints":{"docker":{"Host":"tcp://10.0.0.1:2375"}}}')
   captured_fns = {}
   with_docker_config(tmp, function()
      local Context = load_context()

      Context.show_task()
      harness.eq(captured_fns[#captured_fns](), "remote", "show_task returns current name")

      Context.inspect_task("remote")
      local inspected = captured_fns[#captured_fns]()
      harness.eq(inspected.Name, "remote", "inspect_task returns named context")
      harness.eq(inspected.DockerEndpoint, "tcp://10.0.0.1:2375", "inspect endpoint matches")

      Context.ls_task()
      local list = captured_fns[#captured_fns]()
      harness.is_true(#list >= 2, "ls_task returns default + named")
   end)
   cleanup(tmp)
end

math.randomseed(os.time())
test_scan_default_only()
test_scan_named_context()
test_use_rebinds_and_writes_sidecar()
test_use_unknown_context_errors()
test_show_and_inspect()

return harness
