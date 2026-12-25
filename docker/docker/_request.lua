-- Low-level helpers that turn option tables into Engine API calls.
-- All resource modules should go through these helpers.

local version = require("docker._version")

local M = {}

-- Build a query string from a table of parameters.
-- - nil values are skipped
-- - tables (filters) are JSON-encoded
-- - booleans become "true"/"false"
-- - numbers and strings are stringified
local function encode_value(v)
   local t = type(v)
   if t == "boolean" then
      return v and "true" or "false"
   elseif t == "table" then
      -- Assume it is a filters object or similar; use a simple JSON encoder.
      -- mana scripts usually have a JSON library available via the runtime,
      -- but for maximum portability we do a minimal encoder here.
      return M.json_encode(v)
   else
      return tostring(v)
   end
end

-- Very small JSON encoder sufficient for filters and simple bodies.
-- For complex bodies prefer passing a real table that mana will serialise.
function M.json_encode(obj)
   local t = type(obj)
   if obj == nil then
      return "null"
   elseif t == "boolean" then
      return obj and "true" or "false"
   elseif t == "number" then
      return tostring(obj)
   elseif t == "string" then
      return '"' .. obj:gsub('[%z\1-\31\\"]', function(c)
         return string.format("\\u%04x", c:byte())
      end) .. '"'
   elseif t == "table" then
      -- Detect array vs object (simple heuristic)
      local is_array = true
      local n = 0
      for k, _ in pairs(obj) do
         n = n + 1
         if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            is_array = false
            break
         end
      end
      if is_array then
         local parts = {}
         for i = 1, #obj do
            parts[i] = M.json_encode(obj[i])
         end
         return "[" .. table.concat(parts, ",") .. "]"
      else
         local parts = {}
         for k, v in pairs(obj) do
            table.insert(parts, M.json_encode(tostring(k)) .. ":" .. M.json_encode(v))
         end
         return "{" .. table.concat(parts, ",") .. "}"
      end
   else
      error("cannot json_encode type " .. t)
   end
end

function M.query(params)
   if not params then
      return ""
   end
   local parts = {}
   for k, v in pairs(params) do
      if v ~= nil then
         table.insert(parts, tostring(k) .. "=" .. encode_value(v))
      end
   end
   if #parts == 0 then
      return ""
   end
   return "?" .. table.concat(parts, "&")
end

-- Create a mana REST task (declarative style - preferred).
function M.rest_task(path, method, body)
   -- mana.build.add_docker_rest_task returns a Task userdata.
   return mana.build.add_docker_rest_task(
      version.API_VERSION,
      path,
      method,
      body or JSON_EMPTY_OBJECT
   )
end

-- Imperative call (runs immediately inside a run: function).
function M.rest_now(path, method, body)
   return mana.run.call_docker_rest(
      version.API_VERSION,
      path,
      method,
      body or JSON_EMPTY_OBJECT
   )
end

-- Convenience for BuildKit builds.
function M.buildkit_task(context, tag, extra)
   return mana.build.add_docker_buildkit_task(
      version.API_VERSION,
      context,
      tag,
      extra or JSON_EMPTY_OBJECT
   )
end

return M
