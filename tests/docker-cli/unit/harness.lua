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
      root .. "/docker/?.lua",
      root .. "/docker/?/init.lua",
      root .. "/?.lua",
      package.path,
   }, ";")
end

return harness
