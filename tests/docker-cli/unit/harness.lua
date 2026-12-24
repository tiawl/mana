-- Minimal test harness for docker-cli POC unit tests (plain Lua, no mana binary).
-- Usage: lua tests/docker-cli/unit/run_all.lua

local harness = {
   passed = 0,
   failed = 0,
   errors = {},
}

local function deep_equal(a, b)
   if a == b then return true end
   if type(a) ~= type(b) then return false end
   if type(a) ~= "table" then return false end
   for k, v in pairs(a) do
      if not deep_equal(v, b[k]) then return false end
   end
   for k, _ in pairs(b) do
      if a[k] == nil then return false end
   end
   return true
end

function harness.eq(actual, expected, msg)
   local ok
   if type(expected) == "table" or type(actual) == "table" then
      ok = deep_equal(actual, expected)
   else
      ok = actual == expected
   end
   if ok then
      harness.passed = harness.passed + 1
      return true
   end
   harness.failed = harness.failed + 1
   local err = string.format("%s\n  expected: %s\n  actual:   %s",
      msg or "assertion failed",
      harness.repr(expected),
      harness.repr(actual))
   table.insert(harness.errors, err)
   io.stderr:write("FAIL: " .. err .. "\n")
   return false
end

--- Alias for deep table comparison (create bodies, query opts, etc.).
function harness.eq_table(actual, expected, msg)
   return harness.eq(actual, expected, msg)
end

function harness.is_true(cond, msg)
   return harness.eq(not not cond, true, msg)
end

function harness.is_false(cond, msg)
   return harness.eq(not not cond, false, msg)
end

function harness.contains(haystack, needle, msg)
   local ok = type(haystack) == "string" and haystack:find(needle, 1, true) ~= nil
   if ok then
      harness.passed = harness.passed + 1
      return true
   end
   harness.failed = harness.failed + 1
   local err = string.format("%s\n  needle %q not in haystack (len=%s)",
      msg or "contains failed",
      needle,
      type(haystack) == "string" and #haystack or type(haystack))
   table.insert(harness.errors, err)
   io.stderr:write("FAIL: " .. err .. "\n")
   return false
end

--- Assert that a table has all of the given keys (values may be anything non-nil).
function harness.contains_keys(tbl, keys, msg)
   if type(tbl) ~= "table" then
      harness.failed = harness.failed + 1
      local err = (msg or "contains_keys") .. ": not a table"
      table.insert(harness.errors, err)
      io.stderr:write("FAIL: " .. err .. "\n")
      return false
   end
   local missing = {}
   for _, k in ipairs(keys) do
      if tbl[k] == nil then
         missing[#missing + 1] = tostring(k)
      end
   end
   if #missing == 0 then
      harness.passed = harness.passed + 1
      return true
   end
   harness.failed = harness.failed + 1
   local err = string.format("%s\n  missing keys: %s",
      msg or "contains_keys failed",
      table.concat(missing, ", "))
   table.insert(harness.errors, err)
   io.stderr:write("FAIL: " .. err .. "\n")
   return false
end

function harness.repr(v)
   local t = type(v)
   if t == "string" then
      return string.format("%q", v)
   elseif t == "table" then
      local parts = {}
      local n = #v
      if n > 0 then
         for i = 1, n do
            parts[i] = harness.repr(v[i])
         end
         return "{" .. table.concat(parts, ", ") .. "}"
      end
      for k, val in pairs(v) do
         parts[#parts + 1] = "[" .. harness.repr(k) .. "]=" .. harness.repr(val)
      end
      table.sort(parts)
      return "{" .. table.concat(parts, ", ") .. "}"
   else
      return tostring(v)
   end
end

function harness.summary()
   local total = harness.passed + harness.failed
   io.stdout:write(string.format("\n%d passed, %d failed, %d total\n",
      harness.passed, harness.failed, total))
   if harness.failed > 0 then
      io.stdout:write("\nFailures:\n")
      for _, e in ipairs(harness.errors) do
         io.stdout:write(" - " .. e:match("^[^\n]+") .. "\n")
      end
      return false
   end
   return true
end

--- Prepend repo paths so `require("docker...")` works from tests/.
function harness.setup_package_path(repo_root)
   local root = repo_root or "."
   package.path = table.concat({
      root .. "/poc/docker-cli/?.lua",
      root .. "/poc/docker-cli/?/init.lua",
      root .. "/docker/?.lua",
      root .. "/docker/?/init.lua",
      root .. "/?.lua",
      package.path,
   }, ";")
end

----------------------------------------------------------------------
-- Request / mana stubs for resource-module unit tests (no daemon)
----------------------------------------------------------------------

--- Install a recording stub for docker._request (and a minimal mana).
-- Returns { calls = {...}, last = function() -> last call, clear = fn }.
-- Each call is { kind, path, method, body, headers, output_path, opts }.
function harness.stub_mana_req()
   local calls = {}

   local function record(kind, path, method, body, headers, output_path, opts)
      local entry = {
         kind = kind,
         path = path,
         method = method,
         body = body,
         headers = headers,
         output_path = output_path,
         opts = opts,
      }
      calls[#calls + 1] = entry
      return { output = nil, depends_on = function() end, _call = entry }
   end

   -- Load the real _request first so we can reuse json_encode / query / etc.
   package.loaded["docker._request"] = nil
   local real = require("docker._request")

   local stub = {}
   for k, v in pairs(real) do
      stub[k] = v
   end

   function stub.rest_task(path, method, body, headers)
      return record("rest_task", path, method, body, headers, nil, nil)
   end
   function stub.rest_now(path, method, body, headers)
      return record("rest_now", path, method, body, headers, nil, nil)
   end
   function stub.rest_raw_task(path, method, body, output_path, headers, opts)
      return record("rest_raw_task", path, method, body, headers, output_path, opts)
   end
   function stub.rest_raw_now(path, method, body, output_path, headers, opts)
      return record("rest_raw_now", path, method, body, headers, output_path, opts)
   end
   function stub.rest_hijack_task(path, method, body, headers, opts)
      return record("rest_hijack_task", path, method, body, headers, nil, opts)
   end
   function stub.rest_hijack_now(path, method, body, headers, opts)
      return record("rest_hijack_now", path, method, body, headers, nil, opts)
   end
   function stub.buildkit_task(context, tag, extra)
      return record("buildkit_task", context, "BUILDKIT", { tag = tag, extra = extra }, nil, nil, nil)
   end
   -- Keep registry_auth_headers pure if possible; otherwise return empty.
   if type(real.registry_auth_headers) ~= "function" then
      function stub.registry_auth_headers(_)
         return nil
      end
   end

   package.loaded["docker._request"] = stub

   -- Minimal mana stub for modules that reference it at task construction time.
   _G.mana = _G.mana or {
      build = {
         add_custom_task = function(a, b)
            local fn = type(a) == "function" and a or b
            return {
               output = nil,
               depends_on = function() end,
               _fn = fn,
            }
         end,
         add_docker_buildkit_task = function(...)
            return record("add_docker_buildkit_task", ..., "BUILDKIT", nil, nil, nil, nil)
         end,
      },
      run = {
         call_docker_rest = function() return {} end,
         call_docker_rest_raw = function() return {} end,
         call_docker_rest_hijack = function() return {} end,
         docker_set_host = function() end,
         docker_rebind_from_env = function() end,
      },
      json = {
         EMPTY_OBJECT = {},
      },
   }
   -- Ensure nested access works even if mana was partially pre-defined.
   _G.mana.json = _G.mana.json or { EMPTY_OBJECT = {} }
   _G.mana.json.EMPTY_OBJECT = _G.mana.json.EMPTY_OBJECT or {}

   return {
      calls = calls,
      stub = stub,
      last = function()
         return calls[#calls]
      end,
      clear = function()
         for i = #calls, 1, -1 do calls[i] = nil end
      end,
      -- Force-reload a resource module against the stub.
      load = function(modname)
         package.loaded[modname] = nil
         return require(modname)
      end,
   }
end

return harness
