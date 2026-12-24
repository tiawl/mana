-- Engine-facing shapes and pure builders/parsers for the mana docker-cli POC.
--
-- Role:
--   _types.lua  ->  Engine-facing shapes + pure builders/parsers of those shapes
--   _request.lua ->  HTTP task/now wrappers
--   *.lua        ->  resource operations
--   cli_args.lua ->  argv
--   format.lua   ->  human output
--   docker-cli.lua ->  dispatch only
--
-- No mana.run / mana.build calls here.

local Types = {}

----------------------------------------------------------------------
-- Filters  (Engine form: { key = { "v1", "v2" }, ... })
----------------------------------------------------------------------

--- Merge a list of "key=value" CLI filter strings into Engine filters.
function Types.filters_from_cli(filter_list)
   if not filter_list or #filter_list == 0 then
      return nil
   end
   local filters = {}
   for _, f in ipairs(filter_list) do
      if type(f) == "string" and f ~= "" then
         local eq = f:find("=")
         if eq then
            local key = f:sub(1, eq - 1)
            local val = f:sub(eq + 1)
            filters[key] = filters[key] or {}
            filters[key][#filters[key] + 1] = val
         end
      end
   end
   if next(filters) == nil then
      return nil
   end
   return filters
end

--- Normalize a single filter string or table into Engine filters.
function Types.normalize_filters(filter)
   if filter == nil then
      return nil
   end
   if type(filter) == "table" then
      return filter
   end
   if type(filter) == "string" and filter ~= "" then
      return Types.filters_from_cli({ filter })
   end
   return nil
end

----------------------------------------------------------------------
-- Labels / key=value lists
----------------------------------------------------------------------

--- Convert { "a=b", "c=d", "flag" } into a string->string map.
function Types.kv_list_to_map(list)
   local map = {}
   if not list then
      return map
   end
   for _, item in ipairs(list) do
      if type(item) == "string" then
         local eq = item:find("=")
         if eq then
            map[item:sub(1, eq - 1)] = item:sub(eq + 1)
         else
            map[item] = ""
         end
      end
   end
   return map
end

Types.labels_from_kv_list = Types.kv_list_to_map

----------------------------------------------------------------------
-- Memory / CPU / restart / publish parsers
----------------------------------------------------------------------

--- Parse Docker memory strings ("128m", "1G", "512") into bytes.
--- Returns nil when the string is not recognised.
function Types.parse_memory(memory)
   if memory == nil or memory == "" then
      return nil
   end
   local n, unit = tostring(memory):match("^(%d+)([kKmMgG]?)$")
   if not n then
      return nil
   end
   n = tonumber(n)
   unit = (unit or ""):lower()
   if unit == "k" then
      n = n * 1024
   elseif unit == "m" then
      n = n * 1024 * 1024
   elseif unit == "g" then
      n = n * 1024 * 1024 * 1024
   end
   return n
end

--- Parse --cpus value into Engine NanoCpus (CPUs * 1e9).
function Types.parse_cpus(cpus)
   if cpus == nil or cpus == "" then
      return nil
   end
   local n = tonumber(cpus)
   if not n then
      return nil
   end
   return math.floor(n * 1e9)
end

--- Parse restart policy "name" or "name:N" into RestartPolicy table.
function Types.parse_restart(restart)
   if restart == nil or restart == "" then
      return nil
   end
   local policy, max = restart:match("^([^:]+):(%d+)$")
   if policy then
      return { Name = policy, MaximumRetryCount = tonumber(max) or 0 }
   end
   return { Name = restart }
end

--- Parse a single -p/--publish spec into ExposedPorts key + optional PortBindings entry.
--- Returns key, host_port (or nil).
function Types.parse_publish(spec)
   if not spec or spec == "" then
      return nil, nil
   end
   local host_port, cont = spec:match("^(%d+):(.+)$")
   if not host_port then
      cont = spec
      host_port = nil
   end
   local cont_port, proto = cont:match("^(%d+)/(%w+)$")
   if not cont_port then
      cont_port = cont:match("^(%d+)$") or cont
      proto = "tcp"
   end
   local key = cont_port .. "/" .. proto
   return key, host_port
end

--- Apply a list of publish specs onto body (ExposedPorts) and host (PortBindings).
function Types.apply_publishes(body, host, publishes)
   if not publishes or #publishes == 0 then
      return
   end
   host.PortBindings = host.PortBindings or {}
   body.ExposedPorts = body.ExposedPorts or {}
   for _, p in ipairs(publishes) do
      local key, host_port = Types.parse_publish(p)
      if key then
         body.ExposedPorts[key] = {}
         if host_port then
            host.PortBindings[key] = { { HostPort = host_port } }
         end
      end
   end
end

----------------------------------------------------------------------
-- CONTAINER:PATH for docker cp
----------------------------------------------------------------------

--- Parse "CONTAINER:PATH" or plain path. Returns container_id (or nil), path.
function Types.parse_cp_spec(spec)
   if not spec or spec == "" then
      return nil, spec
   end
   -- Windows drive letters (C:\...) must not be treated as container refs.
   if spec:match("^%a:[/\\]") then
      return nil, spec
   end
   local colon = spec:find(":")
   if not colon then
      return nil, spec
   end
   return spec:sub(1, colon - 1), spec:sub(colon + 1)
end

----------------------------------------------------------------------
-- HostConfig / update body builders
----------------------------------------------------------------------

--- Build a HostConfig subset from discrete option fields.
--- opts keys: binds, network, restart, privileged, memory, cpus, cpu_shares, auto_rm, publishes (applied via body)
function Types.host_config_from_opts(opts)
   opts = opts or {}
   local host = {}
   if opts.binds and #opts.binds > 0 then
      host.Binds = opts.binds
   end
   if opts.network and opts.network ~= "" then
      host.NetworkMode = opts.network
   end
   if opts.restart and opts.restart ~= "" then
      host.RestartPolicy = Types.parse_restart(opts.restart)
   end
   if opts.privileged then
      host.Privileged = true
   end
   local mem = Types.parse_memory(opts.memory)
   if mem then
      host.Memory = mem
   end
   local nano = Types.parse_cpus(opts.cpus)
   if nano then
      host.NanoCpus = nano
   end
   if opts.cpu_shares then
      local n = tonumber(opts.cpu_shares)
      if n then
         host.CpuShares = n
      end
   end
   if opts.auto_rm then
      host.AutoRemove = true
   end
   return host
end

--- Container update body from discrete fields (same resource subset as HostConfig).
function Types.update_body_from_opts(opts)
   opts = opts or {}
   local body = {}
   if opts.restart and opts.restart ~= "" then
      body.RestartPolicy = Types.parse_restart(opts.restart)
   end
   local mem = Types.parse_memory(opts.memory)
   if mem then
      body.Memory = mem
   end
   local nano = Types.parse_cpus(opts.cpus)
   if nano then
      body.NanoCpus = nano
   end
   if opts.cpu_shares then
      local n = tonumber(opts.cpu_shares)
      if n then
         body.CpuShares = n
      end
   end
   return body
end

----------------------------------------------------------------------
-- Container create body
----------------------------------------------------------------------

--- Build a ContainerCreate body from structured options (not raw argv).
---
--- opts:
---   image, cmd, name (unused here), entrypoint, workdir, user, hostname,
---   env (list), labels (list of k=v or map), interactive, tty,
---   publishes, volumes/binds, network, restart, privileged, memory, cpus,
---   auto_rm, attach_stdio (for non-detach run)
function Types.container_create_body(opts)
   opts = opts or {}
   local body = {
      Image = opts.image,
      Cmd = opts.cmd,
   }
   if opts.entrypoint and opts.entrypoint ~= "" then
      body.Entrypoint = { opts.entrypoint }
   end
   if opts.workdir and opts.workdir ~= "" then
      body.WorkingDir = opts.workdir
   end
   if opts.user and opts.user ~= "" then
      body.User = opts.user
   end
   if opts.hostname and opts.hostname ~= "" then
      body.Hostname = opts.hostname
   end
   if opts.env and #opts.env > 0 then
      body.Env = opts.env
   end
   if opts.labels then
      if #opts.labels > 0 then
         body.Labels = Types.kv_list_to_map(opts.labels)
      elseif next(opts.labels) then
         body.Labels = opts.labels
      end
   end
   if opts.interactive then
      body.OpenStdin = true
      body.AttachStdin = true
   end
   if opts.tty then
      body.Tty = true
   end

   local host = Types.host_config_from_opts({
      binds = opts.volumes or opts.binds,
      network = opts.network,
      restart = opts.restart,
      privileged = opts.privileged,
      memory = opts.memory,
      cpus = opts.cpus,
      cpu_shares = opts.cpu_shares,
      auto_rm = opts.auto_rm,
   })
   if opts.publishes and #opts.publishes > 0 then
      Types.apply_publishes(body, host, opts.publishes)
   end
   if next(host) then
      body.HostConfig = host
   end
   if opts.attach_stdio then
      body.AttachStdout = true
      body.AttachStderr = true
   end
   return body
end

----------------------------------------------------------------------
-- Exec create body
----------------------------------------------------------------------

function Types.exec_create_body(opts)
   opts = opts or {}
   local body = {
      Cmd = opts.cmd,
      AttachStdout = opts.attach_stdout ~= false,
      AttachStderr = opts.attach_stderr ~= false,
      AttachStdin = opts.attach_stdin == true,
      Tty = opts.tty == true,
      Privileged = opts.privileged == true,
   }
   if opts.user and opts.user ~= "" then
      body.User = opts.user
   end
   if opts.workdir and opts.workdir ~= "" then
      body.WorkingDir = opts.workdir
   end
   if opts.env and #opts.env > 0 then
      body.Env = opts.env
   end
   return body
end

----------------------------------------------------------------------
-- Network / volume create bodies
----------------------------------------------------------------------

function Types.network_create_body(opts)
   opts = opts or {}
   local body = {
      Name = opts.name,
   }
   if opts.driver and opts.driver ~= "" then
      body.Driver = opts.driver
   end
   if opts.internal then
      body.Internal = true
   end
   if opts.attachable then
      body.Attachable = true
   end
   if opts.labels then
      if #opts.labels > 0 then
         body.Labels = Types.kv_list_to_map(opts.labels)
      elseif next(opts.labels) then
         body.Labels = opts.labels
      end
   end
   local ipam_config = {}
   if opts.subnet and opts.subnet ~= "" then
      ipam_config.Subnet = opts.subnet
   end
   if opts.gateway and opts.gateway ~= "" then
      ipam_config.Gateway = opts.gateway
   end
   if opts.ip_range and opts.ip_range ~= "" then
      ipam_config.IPRange = opts.ip_range
   end
   if next(ipam_config) then
      body.IPAM = {
         Config = { ipam_config },
      }
   end
   return body
end

function Types.volume_create_body(opts)
   opts = opts or {}
   local body = {}
   if opts.name and opts.name ~= "" then
      body.Name = opts.name
   end
   if opts.driver and opts.driver ~= "" then
      body.Driver = opts.driver
   end
   if opts.labels then
      if #opts.labels > 0 then
         body.Labels = Types.kv_list_to_map(opts.labels)
      elseif next(opts.labels) then
         body.Labels = opts.labels
      end
   end
   if opts.opts then
      if #opts.opts > 0 then
         body.DriverOpts = Types.kv_list_to_map(opts.opts)
      elseif next(opts.opts) then
         body.DriverOpts = opts.opts
      end
   end
   return body
end

----------------------------------------------------------------------
-- Hijack / attach option shape (documentation + small builder)
----------------------------------------------------------------------

function Types.hijack_opts(opts)
   opts = opts or {}
   return {
      mode = opts.mode or opts.hijack_mode or "session",
      tty = opts.tty,
      stdio = opts.stdio,
      stdin = opts.stdin,
      start_after_attach = opts.start_after_attach,
      auto_tty = opts.auto_tty,
   }
end

----------------------------------------------------------------------
-- AuthConfig (documentation helper)
----------------------------------------------------------------------

function Types.auth_config(opts)
   opts = opts or {}
   local cfg = {}
   if opts.username then cfg.username = opts.username end
   if opts.password then cfg.password = opts.password end
   if opts.serveraddress then cfg.serveraddress = opts.serveraddress end
   if opts.identitytoken then cfg.identitytoken = opts.identitytoken end
   if opts.registrytoken then cfg.registrytoken = opts.registrytoken end
   return cfg
end

return Types
