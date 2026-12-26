-- Emulates the majority of `docker container ...` management commands
-- via the Docker Engine API.

local req = require("docker._request")
local types = require("docker._types")

local Container = {}

----------------------------------------------------------------------
-- List / Inspect
----------------------------------------------------------------------

--- List containers (docker container ls / docker ps)
-- Endpoint: GET /containers/json
function Container.ls_task(opts)
   local q = req.query({
      all     = opts and opts.all,
      limit   = opts and opts.limit,
      size    = opts and opts.size,
      filters = opts and opts.filters,
   })
   return req.rest_task("/containers/json" .. q, "GET", nil)
end

function Container.ls(opts)
   local q = req.query({
      all     = opts and opts.all,
      limit   = opts and opts.limit,
      size    = opts and opts.size,
      filters = opts and opts.filters,
   })
   return req.rest_now("/containers/json" .. q, "GET", nil)
end

--- Inspect a container
-- Endpoint: GET /containers/{id}/json
function Container.inspect_task(id, size)
   local q = size and "?size=true" or ""
   return req.rest_task("/containers/" .. id .. "/json" .. q, "GET", nil)
end

function Container.inspect(id, size)
   local q = size and "?size=true" or ""
   return req.rest_now("/containers/" .. id .. "/json" .. q, "GET", nil)
end

----------------------------------------------------------------------
-- Create / Start / Stop / Kill / Restart / Pause / Unpause
----------------------------------------------------------------------

-- ContainerCreateBody shape (documentation):
--   Hostname, Domainname, User, AttachStdin, AttachStdout, AttachStderr,
--   Tty, OpenStdin, StdinOnce, Env, Cmd, Entrypoint, Image, Labels,
--   Volumes, WorkingDir, NetworkDisabled, MacAddress, ExposedPorts,
--   HostConfig, NetworkingConfig, ...

--- Create a container
-- Endpoint: POST /containers/create
function Container.create_task(name, body)
   local path = "/containers/create"
   if name and name ~= "" then
      path = path .. "?name=" .. name
   end
   return req.rest_task(path, "POST", body)
end

function Container.create(name, body)
   local path = "/containers/create"
   if name and name ~= "" then
      path = path .. "?name=" .. name
   end
   return req.rest_now(path, "POST", body)
end

--- Start a container
-- Endpoint: POST /containers/{id}/start
function Container.start_task(id)
   return req.rest_task("/containers/" .. id .. "/start", "POST", nil)
end

function Container.start(id)
   return req.rest_now("/containers/" .. id .. "/start", "POST", nil)
end

--- Stop a container
-- Endpoint: POST /containers/{id}/stop
function Container.stop_task(id, timeout)
   local q = timeout and ("?t=" .. tostring(timeout)) or ""
   return req.rest_task("/containers/" .. id .. "/stop" .. q, "POST", nil)
end

function Container.stop(id, timeout)
   local q = timeout and ("?t=" .. tostring(timeout)) or ""
   return req.rest_now("/containers/" .. id .. "/stop" .. q, "POST", nil)
end

--- Kill a container
-- Endpoint: POST /containers/{id}/kill
function Container.kill_task(id, signal)
   local q = signal and ("?signal=" .. signal) or ""
   return req.rest_task("/containers/" .. id .. "/kill" .. q, "POST", nil)
end

function Container.kill(id, signal)
   local q = signal and ("?signal=" .. signal) or ""
   return req.rest_now("/containers/" .. id .. "/kill" .. q, "POST", nil)
end

--- Restart a container
-- Endpoint: POST /containers/{id}/restart
function Container.restart_task(id, timeout)
   local q = timeout and ("?t=" .. tostring(timeout)) or ""
   return req.rest_task("/containers/" .. id .. "/restart" .. q, "POST", nil)
end

function Container.restart(id, timeout)
   local q = timeout and ("?t=" .. tostring(timeout)) or ""
   return req.rest_now("/containers/" .. id .. "/restart" .. q, "POST", nil)
end

--- Pause / Unpause
function Container.pause_task(id)
   return req.rest_task("/containers/" .. id .. "/pause", "POST", nil)
end

function Container.unpause_task(id)
   return req.rest_task("/containers/" .. id .. "/unpause", "POST", nil)
end

----------------------------------------------------------------------
-- Remove / Rename / Update
----------------------------------------------------------------------

--- Remove a container
-- Endpoint: DELETE /containers/{id}
function Container.rm_task(id, force, volumes)
   local q = req.query({
      force = force,
      v     = volumes,
   })
   return req.rest_task("/containers/" .. id .. q, "DELETE", nil)
end

function Container.rm(id, force, volumes)
   local q = req.query({
      force = force,
      v     = volumes,
   })
   return req.rest_now("/containers/" .. id .. q, "DELETE", nil)
end

--- Rename
-- Endpoint: POST /containers/{id}/rename
function Container.rename_task(id, new_name)
   return req.rest_task("/containers/" .. id .. "/rename?name=" .. new_name, "POST", nil)
end

----------------------------------------------------------------------
-- Higher-level composition: "run" = create + start
----------------------------------------------------------------------

--- Create and start a container (rough equivalent of `docker run -d`)
-- Returns the start task; the create task is a hard dependency.
function Container.run_task(name, body)
   local create = Container.create_task(name, body)
   local start = mana.build.add_custom_task(function(self, build_data)
      -- The create task's output is available via the captured Task.
      local id = create.output[1].Id
      return mana.run.call_docker_rest(
         require("docker._version").API_VERSION,
         "/containers/" .. id .. "/start",
         "POST",
         JSON_EMPTY_OBJECT
      )
   end, nil)
   start:depends_on(create)
   return start
end

----------------------------------------------------------------------
-- Logs / Top / Stats / Wait (basic)
----------------------------------------------------------------------

--- Container logs (non-streaming collect)
-- Endpoint: GET /containers/{id}/logs
function Container.logs_task(id, opts)
   local params = {
      stdout     = opts and opts.stdout ~= false, -- default true
      stderr     = opts and opts.stderr ~= false,
      timestamps = opts and opts.timestamps,
      tail       = opts and opts.tail,
      follow     = opts and opts.follow,
      since      = opts and opts.since,
   }
   -- Engine query key is "until" (reserved word in some languages)
   if opts and opts["until"] then
      params["until"] = opts["until"]
   end
   local q = req.query(params)
   return req.rest_task("/containers/" .. id .. "/logs" .. q, "GET", nil)
end

--- List processes running inside a container
-- Endpoint: GET /containers/{id}/top
function Container.top_task(id, ps_args)
   local q = ps_args and ("?ps_args=" .. tostring(ps_args)) or ""
   return req.rest_task("/containers/" .. id .. "/top" .. q, "GET", nil)
end

--- Wait until a container stops
-- Endpoint: POST /containers/{id}/wait
function Container.wait_task(id, condition)
   local q = condition and ("?condition=" .. condition) or ""
   return req.rest_task("/containers/" .. id .. "/wait" .. q, "POST", nil)
end

--- Update a container's configuration
-- Endpoint: POST /containers/{id}/update
function Container.update_task(id, body)
   return req.rest_task("/containers/" .. id .. "/update", "POST", body)
end

return Container
