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
         mana.json.EMPTY_OBJECT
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

----------------------------------------------------------------------
-- Exec / Stats / Diff
----------------------------------------------------------------------

--- Create an exec instance inside a running container
-- Endpoint: POST /containers/{id}/exec
-- body: { AttachStdin, AttachStdout, AttachStderr, Tty, Cmd, Env, WorkingDir, User, Privileged, ... }
function Container.exec_create_task(id, body)
   return req.rest_task("/containers/" .. id .. "/exec", "POST", body)
end

function Container.exec_create(id, body)
   return req.rest_now("/containers/" .. id .. "/exec", "POST", body)
end

--- Start a previously created exec instance
-- Endpoint: POST /exec/{id}/start
-- body: { Detach, Tty }
function Container.exec_start_task(exec_id, body)
   body = body or mana.json.EMPTY_OBJECT
   -- Detached exec is a normal REST POST; attached exec needs hijack.
   local detach = false
   if type(body) == "table" and body.Detach == true then detach = true end
   if not detach then
      local tty = type(body) == "table" and body.Tty == true
      return req.rest_hijack_task("/exec/" .. exec_id .. "/start", "POST", body, nil, {
         tty = tty,
         stdio = true,
         stdin = type(body) == "table" and body.AttachStdin == true,
         hijack_mode = "session",
      })
   end
   return req.rest_task("/exec/" .. exec_id .. "/start", "POST", body)
end

function Container.exec_start(exec_id, body)
   body = body or mana.json.EMPTY_OBJECT
   local detach = false
   if type(body) == "table" and body.Detach == true then detach = true end
   if not detach then
      local tty = type(body) == "table" and body.Tty == true
      return req.rest_hijack_now("/exec/" .. exec_id .. "/start", "POST", body, nil, {
         tty = tty,
         stdio = true,
         stdin = type(body) == "table" and body.AttachStdin == true,
         hijack_mode = "session",
      })
   end
   return req.rest_now("/exec/" .. exec_id .. "/start", "POST", body)
end

--- Inspect an exec instance
-- Endpoint: GET /exec/{id}/json
function Container.exec_inspect_task(exec_id)
   return req.rest_task("/exec/" .. exec_id .. "/json", "GET", nil)
end

--- One-shot container resource stats (stream=false)
-- Endpoint: GET /containers/{id}/stats
function Container.stats_task(id, stream)
   local q = req.query({
      stream = stream == true,
   })
   return req.rest_task("/containers/" .. id .. "/stats" .. q, "GET", nil)
end

function Container.stats(id, stream)
   local q = req.query({
      stream = stream == true,
   })
   return req.rest_now("/containers/" .. id .. "/stats" .. q, "GET", nil)
end

--- Filesystem changes (docker container diff)
-- Endpoint: GET /containers/{id}/changes
function Container.diff_task(id)
   return req.rest_task("/containers/" .. id .. "/changes", "GET", nil)
end

function Container.diff(id)
   return req.rest_now("/containers/" .. id .. "/changes", "GET", nil)
end

----------------------------------------------------------------------
-- Commit / Export / Archive (cp) / Port / Attach
----------------------------------------------------------------------

--- Commit a container's changes into a new image
-- Endpoint: POST /commit?container=...
-- body: optional Config (Hostname, Env, Cmd, ...)
function Container.commit_task(container, opts)
   opts = opts or {}
   local q = req.query({
      container = container,
      repo      = opts.repo,
      tag       = opts.tag,
      comment   = opts.comment,
      author    = opts.author,
      pause     = opts.pause,
      changes   = opts.changes,
   })
   return req.rest_task("/commit" .. q, "POST", opts.config or mana.json.EMPTY_OBJECT)
end

function Container.commit(container, opts)
   opts = opts or {}
   local q = req.query({
      container = container,
      repo      = opts.repo,
      tag       = opts.tag,
      comment   = opts.comment,
      author    = opts.author,
      pause     = opts.pause,
      changes   = opts.changes,
   })
   return req.rest_now("/commit" .. q, "POST", opts.config or mana.json.EMPTY_OBJECT)
end

--- Export a container's filesystem as a tar stream
-- Endpoint: GET /containers/{id}/export
-- Response is binary; callers that only need a side-effect may discard the body.
function Container.export_task(id, output_path)
   return req.rest_raw_task("/containers/" .. id .. "/export", "GET", nil, output_path)
end

function Container.export(id, output_path)
   return req.rest_raw_now("/containers/" .. id .. "/export", "GET", nil, output_path)
end

--- Get an archive of a path inside a container (docker cp CONTAINER:SRC -)
-- Endpoint: GET /containers/{id}/archive?path=...
function Container.archive_get_task(id, path, output_path)
   local q = req.query({ path = path })
   return req.rest_raw_task("/containers/" .. id .. "/archive" .. q, "GET", nil, output_path)
end

--- Put an archive into a path inside a container (docker cp SRC CONTAINER:DST)
-- Endpoint: PUT /containers/{id}/archive?path=...&noOverwriteDirNonDir=...
-- `tar_file` is a local path to a tar archive sent as the request body.
function Container.archive_put_task(id, path, no_overwrite, tar_file)
   local q = req.query({
      path = path,
      noOverwriteDirNonDir = no_overwrite,
   })
   return req.rest_task("/containers/" .. id .. "/archive" .. q, "PUT", nil, nil, {
      body_file = tar_file,
   })
end

--- List published ports of a container (derived from inspect NetworkSettings.Ports)
-- Not a dedicated Engine endpoint; composed from inspect.
function Container.port_task(id)
   return Container.inspect_task(id, false)
end

--- Attach to a container's stdio streams
-- Endpoint: POST /containers/{id}/attach
-- Streaming attach uses HTTP hijack (response_mode=hijack via rest_hijack_*).
-- When stream is false / logs is true, Engine returns buffered logs without hijack.
function Container.attach_task(id, opts)
   opts = opts or {}
   local q = req.query({
      logs   = opts.logs ~= false,
      stream = opts.stream == true,
      stdin  = opts.stdin == true,
      stdout = opts.stdout ~= false,
      stderr = opts.stderr ~= false,
   })
   -- Streaming attach requires HTTP hijack (Upgrade: tcp).
   if opts.stream == true then
      return req.rest_hijack_task("/containers/" .. id .. "/attach" .. q, "POST", nil, nil, {
         tty = opts.tty == true,
         stdio = opts.stdio ~= false,
         stdin = opts.stdin == true,
         hijack_mode = opts.hijack_mode or "session",
      })
   end
   return req.rest_task("/containers/" .. id .. "/attach" .. q, "POST", nil)
end

--- Imperative streaming attach (run context). Blocks until the stream ends.
function Container.attach_now(id, opts)
   opts = opts or {}
   local q = req.query({
      logs   = opts.logs ~= false,
      stream = true,
      stdin  = opts.stdin == true,
      stdout = opts.stdout ~= false,
      stderr = opts.stderr ~= false,
   })
   return req.rest_hijack_now("/containers/" .. id .. "/attach" .. q, "POST", nil, nil, {
      tty = opts.tty == true,
      stdio = opts.stdio ~= false,
      stdin = opts.stdin == true,
      hijack_mode = opts.hijack_mode or "session",
   })
end

----------------------------------------------------------------------
-- CLI body builders and higher-level composition
----------------------------------------------------------------------

local types = require("docker._types")
local util = require("docker.util")
local version = require("docker._version")

--- Build ContainerCreate body from structured CLI options (see Types.container_create_body).
function Container.build_create_body(opts)
   return types.container_create_body(opts)
end

--- Build container update body from structured options.
function Container.build_update_body(opts)
   return types.update_body_from_opts(opts)
end

--- Parse CONTAINER:PATH for docker cp.
function Container.parse_cp_spec(spec)
   return types.parse_cp_spec(spec)
end

--- Detached run: start the container and return its id string.
function Container.run_detached(id)
   mana.run.call_docker_rest(
      version.API_VERSION,
      "/containers/" .. id .. "/start",
      "POST",
      mana.json.EMPTY_OBJECT
   )
   return id
end

--- Foreground run: attach-then-start (session hijack), wait for exit, optional rm.
--- Raises on non-zero exit status.
function Container.run_foreground(id, opts)
   opts = opts or {}
   local tty = opts.tty == true
   local open_stdin = opts.open_stdin == true
   local auto_rm = opts.auto_rm == true

   -- Non-interactive runs (no TTY, no stdin) can avoid hijack attach entirely:
   -- start -> wait -> (optional) collect is more reliable for short commands
   -- like `run --rm alpine echo hi` in CI without a controlling terminal.
   if not tty and not open_stdin then
      mana.run.call_docker_rest(
         version.API_VERSION,
         "/containers/" .. id .. "/start",
         "POST",
         mana.json.EMPTY_OBJECT
      )
      local wait_res = mana.run.call_docker_rest(
         version.API_VERSION,
         "/containers/" .. id .. "/wait",
         "POST",
         mana.json.EMPTY_OBJECT
      )
      wait_res = util.unwrap_json(wait_res)
      -- Best-effort stdout/stderr logs after exit
      pcall(function()
         local logs = mana.run.call_docker_rest(
            version.API_VERSION,
            "/containers/" .. id .. "/logs?stdout=true&stderr=true",
            "GET",
            mana.json.EMPTY_OBJECT
         )
         logs = util.unwrap_json(logs)
         if type(logs) == "string" and logs ~= "" then
            io.stdout:write(logs)
            if logs:sub(-1) ~= "\n" then io.stdout:write("\n") end
         elseif type(logs) == "table" then
            -- demuxed / structured; try common fields
            if type(logs.data) == "string" then
               io.stdout:write(logs.data)
            end
         end
      end)
      if auto_rm then
         pcall(function()
            mana.run.call_docker_rest(
               version.API_VERSION,
               "/containers/" .. id .. req.query({ force = true, v = false }),
               "DELETE",
               mana.json.EMPTY_OBJECT
            )
         end)
      end
      local status = 0
      if type(wait_res) == "table" then
         status = wait_res.StatusCode or wait_res.Status or 0
      end
      status = tonumber(status) or 0
      if status ~= 0 then
         error("container exited with code " .. tostring(status))
      end
      return status
   end

   local attach_q = req.query({
      stream = true,
      stdout = true,
      stderr = true,
      stdin = open_stdin,
   })
   mana.run.call_docker_rest_hijack(
      version.API_VERSION,
      "/containers/" .. id .. "/attach" .. attach_q,
      "POST",
      mana.json.EMPTY_OBJECT,
      {
         mode = "session",
         tty = tty,
         stdio = true,
         stdin = open_stdin,
         start_after_attach = true,
      }
   )

   local wait_res = mana.run.call_docker_rest(
      version.API_VERSION,
      "/containers/" .. id .. "/wait",
      "POST",
      mana.json.EMPTY_OBJECT
   )
   wait_res = util.unwrap_json(wait_res)

   if auto_rm then
      pcall(function()
         mana.run.call_docker_rest(
            version.API_VERSION,
            "/containers/" .. id .. req.query({ force = true, v = false }),
            "DELETE",
            mana.json.EMPTY_OBJECT
         )
      end)
   end

   local status = 0
   if type(wait_res) == "table" then
      status = wait_res.StatusCode or wait_res.Status or 0
   end
   status = tonumber(status) or 0
   if status ~= 0 then
      error("container exited with code " .. tostring(status))
   end
   return status
end

function Container.exec_now(container_id, opts)
   opts = opts or {}
   local detach = opts.detach == true
   local tty = opts.tty == true
   local body = types.exec_create_body({
      cmd = opts.cmd,
      tty = tty,
      privileged = opts.privileged,
      user = opts.user,
      workdir = opts.workdir,
      env = opts.env,
      attach_stdin = opts.attach_stdin == true,
      attach_stdout = not detach,
      attach_stderr = not detach,
   })
   if not detach then
      body.AttachStdout = true
      body.AttachStderr = true
      if opts.attach_stdin then
         body.AttachStdin = true
      end
   end

   local created = mana.run.call_docker_rest(
      version.API_VERSION,
      "/containers/" .. container_id .. "/exec",
      "POST",
      body
   )
   local exec_id = util.extract_id(created)
   if not exec_id then
      error("exec create did not return an Id")
   end

   if detach then
      mana.run.call_docker_rest(
         version.API_VERSION,
         "/exec/" .. exec_id .. "/start",
         "POST",
         { Detach = true, Tty = tty }
      )
      return exec_id
   end

   local ok = pcall(function()
      mana.run.call_docker_rest_hijack(
         version.API_VERSION,
         "/exec/" .. exec_id .. "/start",
         "POST",
         { Detach = false, Tty = tty },
         {
            mode = "session",
            tty = tty,
            stdio = true,
            stdin = opts.attach_stdin == true,
         }
      )
   end)
   if not ok then
      mana.run.call_docker_rest(
         version.API_VERSION,
         "/exec/" .. exec_id .. "/start",
         "POST",
         { Detach = true, Tty = tty }
      )
      local inspect
      for _ = 1, 600 do
         local res = mana.run.call_docker_rest(
            version.API_VERSION,
            "/exec/" .. exec_id .. "/json",
            "GET",
            mana.json.EMPTY_OBJECT
         )
         res = util.unwrap_json(res)
         inspect = res
         if type(res) == "table" and (res.Running == false or (res.Running == nil and res.ExitCode ~= nil)) then
            break
         end
         util.sleep(0.1)
      end
      local code = 0
      if type(inspect) == "table" then
         code = inspect.ExitCode or 0
      end
      code = tonumber(code) or 0
      if code ~= 0 then
         error("exec exited with code " .. tostring(code))
      end
   end
   return exec_id
end

----------------------------------------------------------------------
-- Higher-level imperative helpers used by the CLI
----------------------------------------------------------------------

--- Normalize Engine /changes response into a list of {Kind, Path}.
function Container.normalize_changes(raw)
   local changes = {}
   if type(raw) ~= "table" then
      return changes
   end
   if #raw > 0 and type(raw[1]) == "table" and (raw[1].Kind ~= nil or raw[1].Path ~= nil) then
      return raw
   elseif type(raw[1]) == "table" then
      local inner = raw[1]
      if inner.Kind ~= nil or inner.Path ~= nil then
         return { inner }
      elseif #inner >= 0 then
         return inner
      end
   end
   return changes
end

--- One-shot stats, unwrapping array wrapper when present.
function Container.stats_now(id)
   local data = Container.stats(id, false)
   if type(data) == "table" and type(data[1]) == "table" and not data.cpu_stats and not data.CpuStats then
      data = data[1]
   end
   return data
end

--- Poll stats for multiple containers. opts: no_stream, iterations (default 30), on_line(id, data).
function Container.stats_poll(ids, opts)
   opts = opts or {}
   local iterations = opts.no_stream and 1 or (opts.iterations or 30)
   local on_line = opts.on_line
   for i = 1, iterations do
      for _, id in ipairs(ids) do
         local ok, data = pcall(Container.stats_now, id)
         if ok and type(data) == "table" then
            if on_line then
               on_line(id, data)
            end
         else
            if opts.on_error then
               opts.on_error(id, data)
            end
         end
      end
      if not opts.no_stream and i < iterations then
         util.sleep(1.0)
      end
   end
end

--- Extract published port lines from an inspect payload.
--- Returns list of strings "host:pub->priv/proto" (or priv/proto when unbound).
function Container.port_lines(inspect_data, filter_port)
   local lines = {}
   local data = util.unwrap_json(inspect_data)
   if type(data) ~= "table" then
      return lines
   end
   local ns = data.NetworkSettings or data.networkSettings
   local ports = ns and (ns.Ports or ns.ports)
   if type(ports) ~= "table" then
      return lines
   end
   for key, bindings in pairs(ports) do
      local priv, proto = tostring(key):match("^(%d+)/(%w+)$")
      if not priv then
         priv = tostring(key)
         proto = "tcp"
      end
      if filter_port and not tostring(key):find("^" .. tostring(filter_port)) then
         -- skip
      elseif type(bindings) == "table" and #bindings > 0 then
         for _, b in ipairs(bindings) do
            if type(b) == "table" then
               local host_ip = b.HostIp or b.HostIP or "0.0.0.0"
               local host_port = b.HostPort or ""
               lines[#lines + 1] = string.format("%s:%s->%s/%s", host_ip, host_port, priv, proto)
            end
         end
      else
         lines[#lines + 1] = string.format("%s/%s", priv, proto)
      end
   end
   return lines
end

--- docker cp implementation. src/dst are CLI specs (CONTAINER:PATH or local path).
function Container.cp_now(src, dst)
   local src_ctr, src_path = types.parse_cp_spec(src)
   local dst_ctr, dst_path = types.parse_cp_spec(dst)
   local ver = version.API_VERSION
   if src_ctr and not dst_ctr then
      local out = dst_path
      if out == "-" then out = nil end
      local res = mana.run.call_docker_rest_raw(
         ver,
         "/containers/" .. src_ctr .. "/archive?path=" .. req.url_encode(src_path),
         "GET",
         mana.json.EMPTY_OBJECT,
         out or "/dev/null"
      )
      local payload = res
      if type(res) == "table" and res[1] then payload = res[1] end
      return { direction = "from_container", payload = payload, path = out }
   elseif dst_ctr and not src_ctr then
      -- Engine PUT /archive expects a tar stream. Build a one-entry tar when
      -- the source is a regular local file (matches `docker cp FILE CTR:PATH`).
      local upload_path = src
      local extract_path = dst_path
      local tmp_tar = nil
      local f = io.open(src, "rb")
      local is_file = f ~= nil
      if f then f:close() end
      if is_file then
         -- Dest path is the full target path inside the container. Extract at
         -- the parent directory with an archive member named like the leaf.
         local parent, leaf = dst_path:match("^(.*)/([^/]+)$")
         if not parent or parent == "" then
            parent = "/"
            leaf = dst_path:gsub("^/", "")
         end
         extract_path = parent
         tmp_tar = (os.getenv("TMPDIR") or "/tmp") .. "/mana-cp-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)) .. ".tar"
         -- Create a tar whose single entry is named `leaf` with the file contents.
         -- Use system tar; portable enough for the POC Linux-only target.
         local src_dir = src:match("(.*/)") or "./"
         local src_base = src:match("([^/]+)$") or src
         -- Copy/rename into a staging dir so the archive member has the dest leaf name.
         local stage = (os.getenv("TMPDIR") or "/tmp") .. "/mana-cp-stage-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
         os.execute('mkdir -p "' .. stage .. '"')
         os.execute('cp "' .. src .. '" "' .. stage .. '/' .. leaf .. '"')
         local tar_rc = os.execute('tar -cf "' .. tmp_tar .. '" -C "' .. stage .. '" "' .. leaf .. '"')
         os.execute('rm -rf "' .. stage .. '"')
         if tar_rc ~= 0 and tar_rc ~= true then
            os.execute('rm -f "' .. tmp_tar .. '"')
            error("container cp: failed to build tar for upload")
         end
         upload_path = tmp_tar
      end
      local ok, err = pcall(function()
         mana.run.call_docker_rest_raw(
            ver,
            "/containers/" .. dst_ctr .. "/archive?path=" .. req.url_encode(extract_path),
            "PUT",
            mana.json.EMPTY_OBJECT,
            "/dev/null",
            nil,
            { body = { kind = "file", path = upload_path } }
         )
      end)
      if tmp_tar then
         os.execute('rm -f "' .. tmp_tar .. '"')
      end
      if not ok then
         error(err)
      end
      return { direction = "to_container", container = dst_ctr, path = dst_path }
   else
      error("container cp expects exactly one of SRC or DEST to be CONTAINER:PATH")
   end
end

function Container.attach_session(id, opts)
   opts = opts or {}
   local no_stdin = opts.no_stdin == true
   local ver = version.API_VERSION
   local tty = false
   local open_stdin = not no_stdin
   local ok_ins, ins = pcall(function()
      return mana.run.call_docker_rest(ver, "/containers/" .. id .. "/json", "GET", mana.json.EMPTY_OBJECT)
   end)
   if ok_ins and type(ins) == "table" then
      local body = ins
      if body.Config == nil and type(body[1]) == "table" then
         body = body[1]
      end
      local cfg = body.Config
      if type(cfg) ~= "table" then cfg = body end
      if type(cfg) == "table" then
         tty = cfg.Tty == true
         if cfg.OpenStdin == false then
            open_stdin = false
         end
      end
   end
   if no_stdin then open_stdin = false end

   local ok, data = pcall(function()
      return mana.run.call_docker_rest_hijack(
         ver,
         "/containers/" .. id .. "/attach?stream=true&logs=true&stdout=true&stderr=true"
            .. (open_stdin and "&stdin=true" or ""),
         "POST",
         mana.json.EMPTY_OBJECT,
         {
            mode = "session",
            tty = tty,
            stdio = true,
            stdin = open_stdin,
         }
      )
   end)
   if not ok then
      local logs = mana.run.call_docker_rest(
         ver,
         "/containers/" .. id .. "/logs?stdout=true&stderr=true&timestamps=false",
         "GET",
         mana.json.EMPTY_OBJECT
      )
      return { ok = false, logs = logs }
   end
   return { ok = true, data = data }
end

return Container

