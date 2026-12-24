-- docker context support (client-side).
--
-- Docker contexts live under ~/.docker/contexts/meta/<hash>/meta.json
-- (and optionally tls/). Emulating them means reading those files and
-- switching the Engine endpoint mana talks to.
--
-- Endpoint switching uses mana.run.docker_set_host (in-process rebind of the
-- Docker client). A mana-active-context.env sidecar is still written so
-- subprocesses / external tools can pick up DOCKER_HOST. List / inspect /
-- show / use work fully for the common unix/tcp cases.

local Context = {}

local function home_dir()
   return os.getenv("HOME") or os.getenv("USERPROFILE") or ""
end

local function docker_config_dir()
   local override = os.getenv("DOCKER_CONFIG")
   if override and override ~= "" then
      return override
   end
   local home = home_dir()
   if home == "" then
      return ".docker"
   end
   return home .. "/.docker"
end

local function contexts_meta_root()
   return docker_config_dir() .. "/contexts/meta"
end

local function read_file(path)
   local f, err = io.open(path, "rb")
   if not f then
      return nil, err
   end
   local data = f:read("*a")
   f:close()
   return data
end

-- Minimal JSON object field extractor (avoids a full parser dependency).
local function json_string_field(blob, key)
   if not blob then return nil end
   local pat = '"' .. key .. '"%s*:%s*"([^"]*)"'
   return blob:match(pat)
end

local function json_nested_string(blob, outer, inner)
   if not blob then return nil end
   local start = blob:find('"' .. outer .. '"%s*:')
   if not start then return nil end
   local sub = blob:sub(start)
   return sub:match('"' .. inner .. '"%s*:%s*"([^"]*)"')
end

local function read_meta_json(hash)
   local path = contexts_meta_root() .. "/" .. hash .. "/meta.json"
   return read_file(path)
end

local function scan_contexts()
   local results = {}
   local cfg = read_file(docker_config_dir() .. "/config.json") or "{}"
   local current = json_string_field(cfg, "currentContext") or "default"

   table.insert(results, {
      Name = "default",
      Description = "Current DOCKER_HOST based environment",
      DockerEndpoint = os.getenv("DOCKER_HOST") or "unix:///var/run/docker.sock",
      Current = (current == "default" or current == ""),
   })

   -- Sidecar map written by context create / use helpers.
   local map_blob = read_file(contexts_meta_root() .. "/mana-name-map.json") or ""
   for name, hash in map_blob:gmatch('"([^"]+)"%s*:%s*"([^"]+)"') do
      local meta = read_meta_json(hash)
      if meta then
         local endpoint = json_nested_string(meta, "Endpoints", "Host")
            or json_string_field(meta, "Host")
            or ""
         local desc = json_string_field(meta, "Description") or ""
         local cname = json_string_field(meta, "Name") or name
         table.insert(results, {
            Name = cname,
            Description = desc,
            DockerEndpoint = endpoint,
            Current = (cname == current),
            Hash = hash,
         })
      end
   end

   return results, current
end

function Context.ls_task()
   return mana.build.add_custom_task(function()
      local list = select(1, scan_contexts())
      return list
   end, nil)
end

function Context.inspect_task(name)
   return mana.build.add_custom_task(function()
      local list = select(1, scan_contexts())
      for _, c in ipairs(list) do
         if c.Name == name then
            return c
         end
      end
      error("context not found: " .. tostring(name))
   end, nil)
end

function Context.use_task(name)
   return mana.build.add_custom_task(function()
      local list, _ = scan_contexts()
      local found = nil
      for _, c in ipairs(list) do
         if c.Name == name then
            found = c
            break
         end
      end
      if not found then
         error("context not found: " .. tostring(name))
      end
      local cfg_path = docker_config_dir() .. "/config.json"
      local cfg = read_file(cfg_path) or "{}"
      if cfg:find('"currentContext"') then
         cfg = cfg:gsub('"currentContext"%s*:%s*"[^"]*"',
            '"currentContext": "' .. name .. '"')
      else
         if cfg:match("%}%s*$") then
            cfg = cfg:gsub("%}%s*$", ', "currentContext": "' .. name .. '"}')
         else
            cfg = '{"currentContext": "' .. name .. '"}'
         end
      end
      local f = io.open(cfg_path, "wb")
      if f then
         f:write(cfg)
         f:close()
      end

      local endpoint = found.DockerEndpoint
      if endpoint and endpoint ~= "" then
         -- Persist for subprocesses / external tools.
         local env_path = docker_config_dir() .. "/mana-active-context.env"
         local ef = io.open(env_path, "wb")
         if ef then
            ef:write("DOCKER_HOST=" .. endpoint .. "\n")
            ef:write("DOCKER_CONTEXT=" .. name .. "\n")
            ef:close()
         end
         -- In-process rebind so subsequent mana Docker calls use the new endpoint.
         -- Fails if a hijack session is open; otherwise drains the idle pool.
         mana.run.docker_set_host(endpoint)
      end
      return found
   end, nil)
end

function Context.show_task()
   return mana.build.add_custom_task(function()
      local _, current = scan_contexts()
      return current or "default"
   end, nil)
end

Context._docker_config_dir = docker_config_dir
Context._scan = scan_contexts

return Context
