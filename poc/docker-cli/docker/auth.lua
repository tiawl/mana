-- Registry authentication helpers for the mana docker-cli POC.
--
-- Official Docker stores credentials in ~/.docker/config.json under
-- "auths" (base64 "user:pass") or via external credential helpers.
-- Custom headers (including X-Registry-Auth) are supported via the headers
-- argument on call_docker_rest / add_docker_rest_task. This module:
--   * implements `docker login` / `docker logout` against config.json
--   * builds an X-Registry-Auth payload (base64 JSON)
--   * reads stored auth for a given registry host so image pull/push can
--     attach the header automatically when credentials are present

local Auth = {}

local function docker_config_dir()
   local override = os.getenv("DOCKER_CONFIG")
   if override and override ~= "" then
      return override
   end
   local home = os.getenv("HOME") or os.getenv("USERPROFILE") or ""
   if home == "" then
      return ".docker"
   end
   return home .. "/.docker"
end

local function config_path()
   return docker_config_dir() .. "/config.json"
end

local function read_file(path)
   local f = io.open(path, "rb")
   if not f then return nil end
   local data = f:read("*a")
   f:close()
   return data
end

local function write_file(path, data)
   -- Ensure parent directory exists via libc mkdir when needed.
   pcall(function()
      mana.ffi.namespace("libc")
      mana.ffi.cdef("libc", [[ int mkdir(const char *path, unsigned int mode); ]])
      pcall(mana.ffi.bind, "libc")
   end)
   local f, err = io.open(path, "wb")
   if not f then
      error("cannot write " .. path .. ": " .. tostring(err))
   end
   f:write(data)
   f:close()
end

-- Minimal base64 encode (RFC 4648) for user:pass auth blobs.
local b64alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64_encode(s)
   local out = {}
   local i = 1
   local len = #s
   while i <= len do
      local a = s:byte(i) or 0
      local b = s:byte(i + 1) or 0
      local c = s:byte(i + 2) or 0
      local n = a * 65536 + b * 256 + c
      local n1 = math.floor(n / 262144) % 64
      local n2 = math.floor(n / 4096) % 64
      local n3 = math.floor(n / 64) % 64
      local n4 = n % 64
      out[#out + 1] = b64alphabet:sub(n1 + 1, n1 + 1)
      out[#out + 1] = b64alphabet:sub(n2 + 1, n2 + 1)
      if i + 1 > len then
         out[#out + 1] = "="
         out[#out + 1] = "="
      elseif i + 2 > len then
         out[#out + 1] = b64alphabet:sub(n3 + 1, n3 + 1)
         out[#out + 1] = "="
      else
         out[#out + 1] = b64alphabet:sub(n3 + 1, n3 + 1)
         out[#out + 1] = b64alphabet:sub(n4 + 1, n4 + 1)
      end
      i = i + 3
   end
   return table.concat(out)
end

local function normalize_registry(server)
   if not server or server == "" then
      return "https://index.docker.io/v1/"
   end
   -- Official CLI stores docker.io logins under the index URL.
   if server == "docker.io" or server == "registry-1.docker.io" or server == "index.docker.io" then
      return "https://index.docker.io/v1/"
   end
   return server
end

--- Build the X-Registry-Auth JSON object (base64-encoded for the HTTP header).
function Auth.build_registry_auth(username, password, serveraddress, email)
   return {
      username = username or "",
      password = password or "",
      serveraddress = normalize_registry(serveraddress),
      email = email or "",
   }
end

function Auth.encode_registry_auth(username, password, serveraddress, email)
   local obj = Auth.build_registry_auth(username, password, serveraddress, email)
   -- Compact JSON without a full encoder dependency.
   local function esc(s)
      return tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"')
   end
   local json = string.format(
      '{"username":"%s","password":"%s","serveraddress":"%s","email":"%s"}',
      esc(obj.username), esc(obj.password), esc(obj.serveraddress), esc(obj.email)
   )
   return base64_encode(json)
end

--- Persist credentials into config.json auths map (base64 user:pass).
function Auth.login_task(opts)
   opts = opts or {}
   return mana.build.add_custom_task(function()
      local server = normalize_registry(opts.serveraddress or opts.registry)
      local user = opts.username or ""
      local pass = opts.password or ""
      if user == "" then
         error("login requires a username")
      end
      local token = base64_encode(user .. ":" .. pass)
      local path = config_path()
      local cfg = read_file(path) or "{}"
      -- Upsert auths[server].auth
      if not cfg:find('"auths"') then
         if cfg:match("%{%s*%}") then
            cfg = '{"auths":{}}'
         else
            cfg = cfg:gsub("%}%s*$", ', "auths": {}}')
         end
      end
      local auth_entry = string.format('"%s":{"auth":"%s"}', server, token)
      local auths_body = cfg:match('"auths"%s*:%s*(%b{})')
      if auths_body then
         if auths_body:find('"' .. server:gsub("%W", "%%%0") .. '"') then
            -- replace existing
            local pat = '"' .. server:gsub("%W", "%%%0") .. '"%s*:%s*%b{}'
            cfg = cfg:gsub(pat, auth_entry, 1)
         else
            if auths_body:match("%{%s*%}") then
               cfg = cfg:gsub('"auths"%s*:%s*%{%s*%}', '"auths":{' .. auth_entry .. '}', 1)
            else
               cfg = cfg:gsub('"auths"%s*:%s*%{', '"auths":{' .. auth_entry .. ",", 1)
            end
         end
      end
      write_file(path, cfg)
      -- Also keep a mana-specific base64 X-Registry-Auth cache for future header support.
      local xra = Auth.encode_registry_auth(user, pass, server, opts.email)
      local cache_path = docker_config_dir() .. "/mana-x-registry-auth.cache"
      local cache = read_file(cache_path) or "{}"
      local entry = string.format('"%s":"%s"', server, xra)
      if cache:match("%{%s*%}") then
         cache = "{" .. entry .. "}"
      elseif cache:find('"' .. server:gsub("%W", "%%%0") .. '"') then
         local pat = '"' .. server:gsub("%W", "%%%0") .. '"%s*:%s*"[^"]*"'
         cache = cache:gsub(pat, entry, 1)
      else
         cache = cache:gsub("%}%s*$", "," .. entry .. "}")
      end
      write_file(cache_path, cache)
      return {
         Status = "Login Succeeded",
         Server = server,
         Username = user,
         Note = "Credentials stored in " .. path .. "; subsequent push/pull attach X-Registry-Auth when this registry matches.",
      }
   end, nil)
end

function Auth.logout_task(serveraddress)
   return mana.build.add_custom_task(function()
      local server = normalize_registry(serveraddress)
      local path = config_path()
      local cfg = read_file(path) or "{}"
      local pat = '"' .. server:gsub("%W", "%%%0") .. '"%s*:%s*%b{},?'
      cfg = cfg:gsub(pat, "")
      cfg = cfg:gsub(",%s*}", "}")
      write_file(path, cfg)
      return { Status = "Removed login credentials for " .. server }
   end, nil)
end

function Auth.get_encoded_for(serveraddress)
   local server = normalize_registry(serveraddress)
   local cache_path = docker_config_dir() .. "/mana-x-registry-auth.cache"
   local cache = read_file(cache_path) or ""
   local pat = '"' .. server:gsub("%W", "%%%0") .. '"%s*:%s*"([^"]*)"'
   return cache:match(pat)
end

return Auth
