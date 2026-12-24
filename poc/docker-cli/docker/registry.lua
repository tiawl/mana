-- Registry helpers for the docker-cli POC.
--
-- Token handling is challenge-driven: a probe request without Authorization
-- either succeeds (public) or returns a structured 401/403 from
-- mana.run.call_registry_rest with `www_authenticate`. The Bearer challenge
-- is parsed (RFC 7235) and a token is requested from the realm. Heuristic
-- Docker Hub / generic realm fallbacks remain only when the challenge is
-- missing or unparseable.
--
-- Multi-arch: when opts.platform is set and the response is a manifest list
-- or OCI index, the matching platform descriptor is selected and its digest
-- is fetched so callers receive a single-platform image manifest.

local M = {}

local DEFAULT_REGISTRY = "https://registry-1.docker.io"

-- Process-local token cache: key = realm\0service\0scope -> { token, expires_at }
local token_cache = {}

----------------------------------------------------------------------
-- Reference parsing
----------------------------------------------------------------------

function M.parse_ref(name)
   if not name or name == "" then error("empty image reference") end
   local registry, remainder
   local digest_at = name:find("@", 1, true)
   local ref, path_part
   if digest_at then
      path_part = name:sub(1, digest_at - 1)
      ref = name:sub(digest_at + 1)
   else
      local colon = name:match(".*():")
      if colon then
         local after = name:sub(colon + 1)
         if after:find("/", 1, true) then
            path_part = name
            ref = "latest"
         else
            path_part = name:sub(1, colon - 1)
            ref = after
         end
      else
         path_part = name
         ref = "latest"
      end
   end
   local first_slash = path_part:find("/", 1, true)
   if first_slash then
      local first = path_part:sub(1, first_slash - 1)
      if first:find("[.:]") or first == "localhost" then
         registry = first
         remainder = path_part:sub(first_slash + 1)
      else
         registry = "docker.io"
         remainder = path_part
      end
   else
      registry = "docker.io"
      remainder = path_part
   end
   local is_hub = (registry == "docker.io" or registry == "registry-1.docker.io" or registry == "index.docker.io")
   if is_hub and not remainder:find("/", 1, true) then
      remainder = "library/" .. remainder
   end
   local base_url
   if is_hub then
      base_url = DEFAULT_REGISTRY
   else
      if registry:match("^https?://") then
         base_url = registry
      else
         base_url = "https://" .. registry
      end
   end
   return {
      registry = registry,
      repository = remainder,
      reference = ref,
      is_hub = is_hub,
      base_url = base_url,
   }
end

function M.base_url_for(parsed, override)
   if override and override ~= "" then
      if override:match("^https?://") then return override end
      return "https://" .. override
   end
   return parsed.base_url
end

----------------------------------------------------------------------
-- WWW-Authenticate parser (RFC 7235 challenge)
----------------------------------------------------------------------

--- Parse a WWW-Authenticate header value.
--- Handles the first Bearer (preferred) or Basic challenge.
--- Returns { scheme = "Bearer"|"Basic", realm?, service?, scope? } where
--- scope may be a string or a list of strings when the header repeats scope=.
function M.parse_www_authenticate(header)
   if type(header) ~= "string" or header == "" then return nil end

   -- Prefer the first Bearer challenge; fall back to Basic.
   local scheme, params
   local bearer_at = header:find("[Bb][Ee][Aa][Rr][Ee][Rr]%s+")
   local basic_at = header:find("[Bb][Aa][Ss][Ii][Cc]%s+")

   if bearer_at then
      scheme = "Bearer"
      local rest = header:sub(bearer_at)
      -- strip scheme name
      rest = rest:match("^[Bb][Ee][Aa][Rr][Ee][Rr]%s+(.*)$") or rest
      -- stop at next challenge if present (another scheme word after comma)
      local next_challenge = rest:find(",%s*[A-Za-z]+%s+[a-zA-Z]+=")
      if next_challenge then
         -- crude: cut before ", Scheme "
         local cut = rest:find(",%s*[Bb][Aa][Ss][Ii][Cc]")
         if not cut then cut = rest:find(",%s*[Dd][Ii][Gg][Ee][Ss][Tt]") end
         if cut then rest = rest:sub(1, cut - 1) end
      end
      params = rest
   elseif basic_at then
      scheme = "Basic"
      params = header:sub(basic_at):match("^[Bb][Aa][Ss][Ii][Cc]%s+(.*)$") or ""
   else
      return nil
   end

   local out = { scheme = scheme, scope = nil }
   local scopes = {}

   -- key="quoted value"
   for key, val in params:gmatch('([%w_-]+)%s*=%s*"([^"]*)"') do
      local lk = key:lower()
      if lk == "realm" then
         out.realm = val
      elseif lk == "service" then
         out.service = val
      elseif lk == "scope" then
         scopes[#scopes + 1] = val
      end
   end
   -- key=token (unquoted). Values run until the next comma (or end) so
   -- URLs (https://...) and scopes (repository:name:pull) keep their colons.
   -- Quoted forms were already collected above; skip values that start with ".
   for key, val in params:gmatch('([%w_-]+)%s*=%s*([^,]*)') do
      val = (val and val:match("^%s*(.-)%s*$")) or val
      if val == nil or val == "" then
         -- empty
      elseif val:sub(1, 1) == '"' then
         -- quoted; already handled
      else
         local lk = key:lower()
         if lk == "realm" and not out.realm then
            out.realm = val
         elseif lk == "service" and not out.service then
            out.service = val
         elseif lk == "scope" then
            local seen = false
            for _, s in ipairs(scopes) do
               if s == val then seen = true; break end
            end
            if not seen then scopes[#scopes + 1] = val end
         end
      end
   end

   if #scopes == 1 then
      out.scope = scopes[1]
   elseif #scopes > 1 then
      out.scope = scopes
   end

   return out
end

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

local function json_string_field(blob, key)
   if type(blob) ~= "string" then return nil end
   return blob:match('"' .. key .. '"%s*:%s*"([^"]*)"')
end

local function is_challenge_response(data)
   if type(data) ~= "table" then return false end
   -- call_registry_rest wraps in a one-element array
   local obj = data
   if data[1] ~= nil and type(data[1]) == "table" then obj = data[1] end
   local status = obj.status
   if status == 401 or status == 403 then return true, obj end
   return false
end

local function unwrap_body(res)
   if type(res) ~= "table" then return res end
   if res[1] ~= nil then return res[1] end
   return res
end

local function token_cache_key(realm, service, scope)
   local scope_s
   if type(scope) == "table" then
      scope_s = table.concat(scope, " ")
   else
      scope_s = scope or ""
   end
   return (realm or "") .. "\0" .. (service or "") .. "\0" .. scope_s
end

local function cache_get(realm, service, scope)
   local k = token_cache_key(realm, service, scope)
   local e = token_cache[k]
   if not e then return nil end
   if e.expires_at and os.time() >= e.expires_at then
      token_cache[k] = nil
      return nil
   end
   return e.token
end

local function cache_put(realm, service, scope, token, expires_in)
   local k = token_cache_key(realm, service, scope)
   local expires_at = nil
   if type(expires_in) == "number" and expires_in > 0 then
      -- refresh a bit early
      expires_at = os.time() + math.max(1, expires_in - 30)
   end
   token_cache[k] = { token = token, expires_at = expires_at }
end

local function b64encode(s)
   -- Prefer mana.ffi if available; otherwise a pure-Lua base64.
   local ok, encoded = pcall(function()
      mana.ffi.namespace("libc")
      -- not assuming a base64 helper; use pure Lua below
      error("no ffi b64")
   end)
   if ok then return encoded end

   local b = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
   local function enc(data)
      return (data:gsub(".", function(x)
         local r, byte = "", x:byte()
         for i = 8, 1, -1 do
            r = r .. (byte % 2 ^ i - byte % 2 ^ (i - 1) > 0 and "1" or "0")
         end
         return r
      end) .. "0000"):gsub("(%d%d%d?%d?%d?%d?)", function(x)
         if #x < 6 then return "" end
         local c = 0
         for i = 1, 6 do
            c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0)
         end
         return b:sub(c + 1, c + 1)
      end) .. ({ "", "==", "=" })[#data % 3 + 1]
   end
   return enc(s)
end

local DEFAULT_ACCEPT = table.concat({
   "application/vnd.docker.distribution.manifest.v2+json",
   "application/vnd.oci.image.index.v1+json",
   "application/vnd.oci.image.manifest.v1+json",
   "application/vnd.docker.distribution.manifest.list.v2+json",
}, ",")

local SINGLE_ACCEPT = table.concat({
   "application/vnd.docker.distribution.manifest.v2+json",
   "application/vnd.oci.image.manifest.v1+json",
   "application/vnd.docker.distribution.manifest.v1+prettyjws",
}, ",")

----------------------------------------------------------------------
-- Host platform (optional C8)
----------------------------------------------------------------------

function M.host_platform()
   local ok, result = pcall(function()
      mana.ffi.namespace("libc")
      mana.ffi.cdef("libc", [[
         int uname(void *buf);
      ]])
      -- uname struct layout is messy across arches; fall back to file reads.
      error("use file")
   end)
   if ok and result then return result end

   -- Read from /proc or uname via io.popen when available.
   local function read_cmd(cmd)
      local f = io.popen(cmd)
      if not f then return nil end
      local s = f:read("*l")
      f:close()
      return s and s:match("^%s*(.-)%s*$") or nil
   end
   local sys = read_cmd("uname -s 2>/dev/null") or "linux"
   local mach = read_cmd("uname -m 2>/dev/null") or "x86_64"
   sys = sys:lower()
   if sys == "linux" then
      -- ok
   elseif sys:find("darwin") then
      sys = "darwin"
   end
   local arch = mach
   if mach == "x86_64" or mach == "amd64" then
      arch = "amd64"
   elseif mach == "aarch64" or mach == "arm64" then
      arch = "arm64"
   elseif mach:match("^armv7") then
      arch = "arm"
   elseif mach:match("^armv6") then
      arch = "arm"
   end
   return sys .. "/" .. arch
end

----------------------------------------------------------------------
-- Token acquisition
----------------------------------------------------------------------

local function heuristic_realm(base_url, repository)
   local realm, service, scope
   if base_url:find("registry%-1%.docker%.io", 1) or base_url:find("docker%.io", 1) then
      realm = "https://auth.docker.io/token"
      service = "registry.docker.io"
      scope = "repository:" .. repository .. ":pull"
   else
      realm = base_url:gsub("/+$", "") .. "/v2/auth"
      service = base_url:match("://([^/]+)") or ""
      scope = "repository:" .. repository .. ":pull"
   end
   return realm, service, scope
end

local function urlencode(s)
   if s == nil then return "" end
   s = tostring(s)
   return (s:gsub("([^%w%-%.%_%~])", function(c)
      return string.format("%%%02X", string.byte(c))
   end))
end

local function request_token(realm, service, scope, opts)
   opts = opts or {}
   local cached = cache_get(realm, service, scope)
   if cached then return "Bearer " .. cached end

   local scheme_host, rest = realm:match("^(https?://[^/]+)(/.*)$")
   if not scheme_host then
      -- realm without path
      scheme_host = realm:match("^(https?://[^/]+)$")
      rest = "/token"
   end
   if not scheme_host then return nil end

   local token_path = rest or "/token"
   local qs = {}
   if service and service ~= "" then
      qs[#qs + 1] = "service=" .. urlencode(service)
   end
   if type(scope) == "table" then
      for _, sc in ipairs(scope) do
         qs[#qs + 1] = "scope=" .. urlencode(sc)
      end
   elseif scope and scope ~= "" then
      qs[#qs + 1] = "scope=" .. urlencode(scope)
   end
   if #qs > 0 then
      token_path = token_path .. (token_path:find("?", 1, true) and "&" or "?") .. table.concat(qs, "&")
   end

   local headers = { ["Accept"] = "application/json" }
   if opts.username and opts.password then
      headers["Authorization"] = "Basic " .. b64encode(opts.username .. ":" .. opts.password)
   end

   local ok, res = pcall(function()
      return mana.run.call_registry_rest(scheme_host, token_path, "GET", mana.json.EMPTY_OBJECT, {
         headers = headers,
         insecure = opts.insecure,
      })
   end)
   if not ok or type(res) ~= "table" then return nil end

   -- Structured 401 from the token endpoint itself
   local is_ch, ch = is_challenge_response(res)
   if is_ch then return nil end

   local body = unwrap_body(res)
   local token, expires_in
   if type(body) == "table" then
      token = body.token or body.access_token
      expires_in = body.expires_in
   elseif type(body) == "string" then
      token = json_string_field(body, "token") or json_string_field(body, "access_token")
   end
   if not token or token == "" then return nil end
   cache_put(realm, service, scope, token, expires_in)
   return "Bearer " .. token
end

--- Obtain an Authorization value for the given repository.
--- `challenge_obj` is the structured 401 body from call_registry_rest, or nil.
--- Returns "Bearer ..." / "Basic ..." / nil.
function M.authorization_from_challenge(base_url, repository, challenge_obj, opts)
   opts = opts or {}
   local header = challenge_obj and challenge_obj.www_authenticate
   local parsed = header and M.parse_www_authenticate(header) or nil

   if parsed and parsed.scheme == "Basic" then
      if opts.username and opts.password then
         return "Basic " .. b64encode(opts.username .. ":" .. opts.password)
      end
      return nil
   end

   local realm, service, scope
   if parsed and parsed.scheme == "Bearer" and parsed.realm then
      realm = parsed.realm
      service = parsed.service
      scope = parsed.scope or ("repository:" .. repository .. ":pull")
   else
      -- Fallback heuristics when WWW-Authenticate is missing/unparseable.
      realm, service, scope = heuristic_realm(base_url, repository)
   end

   return request_token(realm, service, scope, opts)
end

--- Probe + token helper used by older call sites.
--- Returns (authorization_or_nil, early_body_or_nil).
--- If the probe succeeds without auth, early_body is the manifest body.
function M.bearer_token(base_url, repository, reference, extra_headers, opts)
   opts = opts or {}
   local path = "/v2/" .. repository .. "/manifests/" .. (reference or "latest")
   local headers = extra_headers or {
      ["Accept"] = DEFAULT_ACCEPT,
   }

   local probe_ok, probe = pcall(function()
      return mana.run.call_registry_rest(base_url, path, "GET", mana.json.EMPTY_OBJECT, {
         headers = headers,
         insecure = opts.insecure,
      })
   end)

   if probe_ok then
      local is_ch, ch = is_challenge_response(probe)
      if not is_ch then
         return nil, unwrap_body(probe)
      end
      local auth = M.authorization_from_challenge(base_url, repository, ch, opts)
      return auth, nil
   end

   -- Hard error from mana (non-401): fall back to heuristic token attempt.
   local realm, service, scope = heuristic_realm(base_url, repository)
   local auth = request_token(realm, service, scope, opts)
   return auth, nil
end

----------------------------------------------------------------------
-- Platform matching (C6)
----------------------------------------------------------------------

local function parse_platform(s)
   if not s or s == "" then return nil end
   -- os/arch[/variant]
   local os_name, arch, variant = s:match("^([^/]+)/([^/]+)/(.+)$")
   if not os_name then
      os_name, arch = s:match("^([^/]+)/([^/]+)$")
   end
   if not os_name then return nil end
   return { os = os_name, architecture = arch, variant = variant }
end

local function platform_matches(desc_platform, want)
   if not desc_platform or not want then return false end
   if desc_platform.os ~= want.os then return false end
   if desc_platform.architecture ~= want.architecture then return false end
   if want.variant then
      if (desc_platform.variant or "") ~= want.variant then return false end
   end
   return true
end

local function is_manifest_list(data)
   if type(data) ~= "table" then return false end
   local mt = data.mediaType or data["Content-Type"]
   if mt == "application/vnd.docker.distribution.manifest.list.v2+json"
      or mt == "application/vnd.oci.image.index.v1+json" then
      return true
   end
   if type(data.manifests) == "table" and data.manifests[1]
      and type(data.manifests[1]) == "table"
      and data.manifests[1].platform then
      return true
   end
   return false
end

local function select_platform_descriptor(data, platform_str)
   local want = parse_platform(platform_str)
   if not want then
      error("invalid platform string: " .. tostring(platform_str) .. " (expected os/arch[/variant])")
   end
   local manifests = data.manifests
   if type(manifests) ~= "table" then
      error("manifest list has no manifests array")
   end
   for _, desc in ipairs(manifests) do
      if type(desc) == "table" and platform_matches(desc.platform, want) then
         return desc
      end
   end
   error("no matching platform in manifest list for " .. platform_str)
end

----------------------------------------------------------------------
-- fetch_manifest
----------------------------------------------------------------------

local function do_get_manifest(base, path, headers, opts)
   local res = mana.run.call_registry_rest(base, path, "GET", mana.json.EMPTY_OBJECT, {
      headers = headers,
      insecure = opts and opts.insecure,
   })
   return res
end

function M.fetch_manifest(name, opts)
   opts = opts or {}
   local parsed = M.parse_ref(name)
   local base = M.base_url_for(parsed, opts.registry)
   local path = "/v2/" .. parsed.repository .. "/manifests/" .. parsed.reference
   local accept = opts.accept or DEFAULT_ACCEPT

   local headers = { ["Accept"] = accept }
   if opts.authorization then
      headers["Authorization"] = opts.authorization
   end

   -- 1) First request (with optional pre-supplied or cached auth).
   local res, first_err
   local ok, first = pcall(function()
      return do_get_manifest(base, path, headers, opts)
   end)
   if not ok then
      first_err = first
      -- Try heuristic token once on hard failure.
      if not opts.authorization then
         local auth = M.authorization_from_challenge(base, parsed.repository, nil, opts)
         if auth then
            headers["Authorization"] = auth
            ok, first = pcall(function()
               return do_get_manifest(base, path, headers, opts)
            end)
         end
      end
      if not ok then error(first_err or first) end
   end

   local is_ch, ch = is_challenge_response(first)
   if is_ch then
      -- 2) Challenge -> token -> retry once.
      local auth = opts.authorization
         or M.authorization_from_challenge(base, parsed.repository, ch, opts)
      if not auth then
         error("registry authentication required but no token/credentials available")
      end
      headers["Authorization"] = auth
      local ok2, second = pcall(function()
         return do_get_manifest(base, path, headers, opts)
      end)
      if not ok2 then error(second) end
      local is_ch2 = is_challenge_response(second)
      if is_ch2 then
         error("registry authentication failed after token retry")
      end
      res = second
   else
      res = first
   end

   local data = unwrap_body(res)

   -- 3) Multi-arch platform selection.
   if opts.platform and is_manifest_list(data) then
      local desc = select_platform_descriptor(data, opts.platform)
      local digest = desc.digest
      if not digest or digest == "" then
         error("selected platform descriptor has no digest")
      end
      local media = desc.mediaType
      local single_headers = {
         ["Accept"] = media or SINGLE_ACCEPT,
      }
      if headers["Authorization"] then
         single_headers["Authorization"] = headers["Authorization"]
      end
      local single_path = "/v2/" .. parsed.repository .. "/manifests/" .. digest
      local ok3, single_res = pcall(function()
         return do_get_manifest(base, single_path, single_headers, opts)
      end)
      if not ok3 then error(single_res) end
      if is_challenge_response(single_res) then
         -- Token may have been for a different scope; retry once with fresh auth.
         local auth = M.authorization_from_challenge(base, parsed.repository, unwrap_body(single_res), opts)
         if auth then
            single_headers["Authorization"] = auth
            ok3, single_res = pcall(function()
               return do_get_manifest(base, single_path, single_headers, opts)
            end)
            if not ok3 then error(single_res) end
         end
         if is_challenge_response(single_res) then
            error("registry authentication failed fetching platform manifest")
         end
      end
      local single = unwrap_body(single_res)
      if opts.include_index then
         return { manifest = single, index = data, descriptor = desc }, parsed
      end
      return single, parsed
   end

   return data, parsed
end

return M
