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
      -- Defensive: userdata / functions from task payloads become strings
      return M.json_encode(tostring(obj))
   end
end

function M.query(params)
   if not params then
      return ""
   end
   local parts = {}
   for k, v in pairs(params) do
      if v ~= nil then
         local encoded = encode_value(v)
         -- Engine filter JSON and similar values need percent-encoding in the query.
         if type(v) == "table" or (type(v) == "string" and encoded:find("[^%w%-%._~]")) then
            encoded = M.url_encode(encoded)
         end
         table.insert(parts, tostring(k) .. "=" .. encoded)
      end
   end
   if #parts == 0 then
      return ""
   end
   return "?" .. table.concat(parts, "&")
end

-- Create a mana REST task (declarative style - preferred).
-- JSON in / JSON out only. Optional `headers` is a string->string map
-- (e.g. X-Registry-Auth). For raw / hijack / body sources use
-- rest_raw_task / rest_hijack_task.
function M.rest_task(path, method, body, headers)
   if headers ~= nil then
      return mana.build.add_docker_rest_task(
         version.API_VERSION,
         path,
         method,
         body or mana.json.EMPTY_OBJECT,
         headers
      )
   end
   return mana.build.add_docker_rest_task(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT
   )
end

-- Imperative call (runs immediately inside a run: function).
-- JSON in / JSON out only. For raw / hijack / body sources use
-- rest_raw_now / rest_hijack_now.
function M.rest_now(path, method, body, headers)
   if headers ~= nil then
      return mana.run.call_docker_rest(
         version.API_VERSION,
         path,
         method,
         body or mana.json.EMPTY_OBJECT,
         headers
      )
   end
   return mana.run.call_docker_rest(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT
   )
end

-- Map body_file / body_stdin / body_stream flags into the tagged body table
-- accepted by call_docker_rest_raw / add_docker_rest_raw_task.
-- Precedence: explicit opts.body > body_stream > body_file > body_stdin.
-- body_stream values: "stdin" / "-" -> stream_stdin; any other string -> stream file path.
-- Streaming has no in-process size cap (preferred for large image load tars).
local function tagged_body_from(opts)
   if opts == nil then return nil end
   if opts.body ~= nil then return { body = opts.body } end
   if opts.body_stream ~= nil then
      local spec = opts.body_stream
      if spec == true or spec == "stdin" or spec == "-" then
         return { body = { kind = "stream_stdin" } }
      end
      if type(spec) == "string" and spec ~= "" then
         return { body = { kind = "stream", path = spec } }
      end
   end
   if opts.body_file ~= nil then
      return { body = { kind = "file", path = opts.body_file } }
   end
   if opts.body_stdin then
      return { body = { kind = "stdin" } }
   end
   return nil
end

-- Convenience: REST call that expects a binary response written to output_path.
-- Optional opts may carry body_file / body_stdin / body_stream / body (tagged).
-- body_stream is preferred for large uploads (no in-process size cap).
-- When output_path is nil, use "/dev/null" so the specialised raw API still
-- receives a required path (progress/status JSON is returned on the Lua side).
function M.rest_raw_task(path, method, body, output_path, headers, opts)
   local out = output_path or "/dev/null"
   local body_opts = tagged_body_from(opts)
   if headers ~= nil or body_opts ~= nil then
      return mana.build.add_docker_rest_raw_task(
         version.API_VERSION,
         path,
         method,
         body or mana.json.EMPTY_OBJECT,
         out,
         headers,
         body_opts
      )
   end
   return mana.build.add_docker_rest_raw_task(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT,
      out
   )
end

function M.rest_raw_now(path, method, body, output_path, headers, opts)
   local out = output_path or "/dev/null"
   local body_opts = tagged_body_from(opts)
   if headers ~= nil or body_opts ~= nil then
      return mana.run.call_docker_rest_raw(
         version.API_VERSION,
         path,
         method,
         body or mana.json.EMPTY_OBJECT,
         out,
         headers,
         body_opts
      )
   end
   return mana.run.call_docker_rest_raw(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT,
      out
   )
end

-- Build an X-Registry-Auth header table from a registry host / image reference,
-- using credentials stored by docker.auth (login). Returns nil when unknown.
function M.registry_auth_headers(registry_or_image)
   local ok, auth = pcall(require, "docker.auth")
   if not ok or not auth then return nil end
   local encoded = auth.get_encoded_for(registry_or_image)
   if not encoded or encoded == "" then
      -- Try deriving registry from an image reference.
      if type(registry_or_image) == "string" then
         local host = M.registry_host_from_image(registry_or_image)
         encoded = auth.get_encoded_for(host)
      end
   end
   if not encoded or encoded == "" then return nil end
   return { ["X-Registry-Auth"] = encoded }
end

-- Best-effort registry host extraction from an image reference.
function M.registry_host_from_image(name)
   if not name or name == "" then
      return "https://index.docker.io/v1/"
   end
   -- strip digest / tag for host detection
   local ref = name:match("^([^@]+)") or name
   local slash = ref:find("/")
   if not slash then
      return "https://index.docker.io/v1/"
   end
   local first = ref:sub(1, slash - 1)
   -- registry.example.com/foo or localhost:5000/foo
   if first:find("%.") or first:find(":") or first == "localhost" then
      return first
   end
   return "https://index.docker.io/v1/"
end

-- Convenience for BuildKit builds.
-- BuildKit parameters are sent as *URL query* values (see docker.zig sendInner).
-- Nested tables are not supported there and raise UnsupportedParameterJsonKind.
-- Encode maps such as buildargs/labels as JSON *strings* before calling this.
function M.buildkit_task(context, tag, extra)
   local body = extra
   if body == nil or (type(body) == "table" and next(body) == nil) then
      -- Empty Lua {} is classified as a JSON *array*; mana requires an object.
      body = mana.json.EMPTY_OBJECT
   end
   return mana.build.add_docker_buildkit_task(
      version.API_VERSION,
      context,
      tag,
      body
   )
end

-- Percent-encode a string for use in a query value (filters JSON, etc.).
function M.url_encode(s)
   return (tostring(s):gsub("([^%w%-%._~])", function(c)
      return string.format("%%%02X", c:byte())
   end))
end


-- HTTP hijack (attach / exec start). Uses call_docker_rest_hijack /
-- add_docker_rest_hijack_task.
-- opts: mode ("collect"|"session", default "session"), tty, stdio, stdin,
--       start_after_attach, body (tagged).
-- Legacy key hijack_mode is accepted and mapped to mode.
function M.rest_hijack_now(path, method, body, headers, opts)
   opts = opts or {}
   local hijack_opts = {
      mode = opts.mode or opts.hijack_mode or "session",
      tty = opts.tty,
      stdio = opts.stdio,
      stdin = opts.stdin,
      start_after_attach = opts.start_after_attach,
   }
   if opts.body ~= nil then
      hijack_opts.body = opts.body
   elseif opts.body_file ~= nil then
      hijack_opts.body = { kind = "file", path = opts.body_file }
   elseif opts.body_stdin then
      hijack_opts.body = { kind = "stdin" }
   end
   return mana.run.call_docker_rest_hijack(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT,
      hijack_opts,
      headers
   )
end

function M.rest_hijack_task(path, method, body, headers, opts)
   opts = opts or {}
   local hijack_opts = {
      mode = opts.mode or opts.hijack_mode or "session",
      tty = opts.tty,
      stdio = opts.stdio,
      stdin = opts.stdin,
      start_after_attach = opts.start_after_attach,
   }
   if opts.body ~= nil then
      hijack_opts.body = opts.body
   elseif opts.body_file ~= nil then
      hijack_opts.body = { kind = "file", path = opts.body_file }
   elseif opts.body_stdin then
      hijack_opts.body = { kind = "stdin" }
   end
   return mana.build.add_docker_rest_hijack_task(
      version.API_VERSION,
      path,
      method,
      body or mana.json.EMPTY_OBJECT,
      hijack_opts,
      headers
   )
end

return M
