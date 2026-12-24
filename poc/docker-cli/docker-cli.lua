-- Emulates the Docker client CLI using mana.
--
-- Command line tree ---------------------------------------------------------
--
--   mana -f poc/docker-cli/docker-cli.lua
--     -h, --help | help          # show top-level help
--
--     # ---- Management ----
--     container
--       ls | list
--         -a, --all
--         -q, --quiet
--         -s, --size
--         --filter, -f STATUS=...
--       inspect CONTAINER [CONTAINER...]
--         --format json | <other>   # non Go-template; json dump supported
--       create [OPTIONS] IMAGE [CMD...]
--         --name
--         -e, --env
--         -l, --label
--         -p, --publish
--         -v, --volume
--         --network
--         --restart
--         --hostname, -h
--         -i, --interactive
--         -t, --tty
--         --privileged
--         -m, --memory
--         --cpus
--       rm | remove CONTAINER [CONTAINER...]
--         -f, --force
--       start CONTAINER [CONTAINER...]
--       stop CONTAINER [CONTAINER...]
--         -t, --time
--       kill CONTAINER [CONTAINER...]
--         -s, --signal
--       restart CONTAINER [CONTAINER...]
--         -t, --time
--       pause CONTAINER [CONTAINER...]
--       unpause CONTAINER [CONTAINER...]
--       rename CONTAINER NEW_NAME
--       logs CONTAINER
--         -f, --follow
--         --tail
--         -t, --timestamps
--       top CONTAINER [ps OPTIONS...]
--       wait CONTAINER [CONTAINER...]
--       exec CONTAINER COMMAND [ARG...]
--         -d, --detach
--         -t, --tty
--         --privileged
--         -u, --user
--         -w, --workdir
--         -e, --env
--       stats [CONTAINER...]
--         --no-stream
--       diff CONTAINER
--       update CONTAINER [CONTAINER...]
--         --restart
--         -m, --memory
--         --cpus
--         --cpu-shares
--       commit CONTAINER [REPOSITORY[:TAG]]
--         -m, --message
--         -a, --author
--         -p, --pause
--       export CONTAINER
--         -o, --output
--       port CONTAINER [PRIVATE_PORT[/PROTO]]
--       cp SRC DEST                  # CONTAINER:PATH <-> local path
--       attach CONTAINER
--         --no-stdin
--         --sig-proxy                # recognized; full signal proxy best-effort
--       help
--
--     image
--       ls | list
--         -a, --all
--         -q, --quiet
--         --digests
--         -f, --filter
--       pull NAME[:TAG]
--       push NAME[:TAG]
--       rm | remove IMAGE [IMAGE...]
--         -f, --force
--         --no-prune
--       inspect IMAGE [IMAGE...]
--         --format json | <other>
--       history IMAGE
--         -q, --quiet
--       tag SOURCE TARGET
--       prune
--         -a, --all
--       save IMAGE [IMAGE...]
--         -o, --output
--       load
--         -i, --input                 # local tar; omit or "-" to read stdin
--         -q, --quiet
--       help
--
--     network
--       ls | list
--         -q, --quiet
--         -f, --filter
--       create NETWORK
--         --driver
--         --subnet
--         --gateway
--         --ip-range
--         -l, --label
--         --internal
--         --attachable
--       rm | remove NETWORK [NETWORK...]
--       inspect NETWORK [NETWORK...]
--       connect NETWORK CONTAINER
--       disconnect NETWORK CONTAINER
--       prune
--       help
--
--     volume
--       ls | list
--         -q, --quiet
--         -f, --filter
--       create VOLUME
--         --driver
--         -l, --label
--         --opt
--       rm | remove VOLUME [VOLUME...]
--         -f, --force
--       inspect VOLUME [VOLUME...]
--       prune
--         -f, --force
--       help
--
--     system
--       version
--       info
--       df
--       events
--         --since
--         --until
--         --filter
--       prune
--         -a, --all
--         -f, --force
--         --volumes
--       help
--
--     builder
--       build PATH | URL
--         -t, --tag
--         -f, --file
--         --build-arg
--         --target
--         --no-cache
--         --pull
--         --quiet, -q
--       prune
--         -a, --all
--         -f, --force
--         --keep-storage
--       help
--
--     context
--       ls | list
--       inspect CONTEXT [CONTEXT...]
--       use CONTEXT
--       show
--       help
--
--     manifest
--       inspect IMAGE
--         --platform os/arch[/variant]
--         --registry URL
--       help
--
--     # ---- Top-level shortcuts / commands ----
--     run [OPTIONS] IMAGE [CMD...]   # same create-ish flags + -d/--detach, --rm
--     build ...                      # same as builder build
--     ps                             # alias: container ls
--     images                         # alias: image ls
--     version                        # alias: system version
--     info                           # alias: system info
--     login [SERVER]
--       -u, --username
--       -p, --password
--     logout [SERVER]
--     commit ...                     # top-level alias of container commit
--     export ...
--     port ...
--     cp ...
--     attach ...
--     save ...
--     load ...
--
------------------------------------------------------------------------------
--
-- The rule name is the top-level Docker command (container, image, ...).
-- Everything after it is treated as Docker CLI arguments / subcommands.
--
-- Proof-of-concept: common management commands with multi-ID support and a
-- practical subset of flags. Extend the dispatch tables to grow it further.
--
-- Known limitations vs official CLI:
--   * Interactive attach/exec/run: HTTP hijack + session mode is implemented
--     (streaming, concurrent stdin, auto raw mode + SIGWINCH resize on a local
--     TTY, attach-then-start for non-detach `run`). Remaining gaps vs the
--     official CLI are mainly full signal-proxy semantics (`--sig-proxy` is
--     recognized but best-effort) and related interactive edge cases.
--   * `manifest inspect` prefers the registry manifest API via
--     mana.run.call_registry_rest (see docker.registry). Falls back to Engine
--     /distribution or /images inspect when the registry call fails.
--     Token handling is challenge-driven (WWW-Authenticate Bearer/Basic) with
--     heuristic fallback; --platform os/arch[/variant] selects a single
--     platform from multi-arch lists/indexes.
--
-- Intentionally NOT implemented:
--   * Go-template `--format` rendering ({{.Id}}, etc.). Only plain tables,
--     quiet mode, and a minimal `json` dump are supported. Users who need
--     Go templates should call the Engine API directly or post-process JSON.

package.path = table.concat({
   "./?.lua",
   "./docker-cli/?.lua",
   "./poc/docker-cli/?.lua",
}, ";") .. ";" .. package.path

local docker = require("docker")

----------------------------------------------------------------------
-- BuildKit progress via mana's report callback (docker.build_progress)
--
-- mana reports structured BuildKit events at level "note" (see DOC.md).
-- build_progress formats them like official `docker builder build` and
-- suppresses the default ZON printer (return 1 from report).
----------------------------------------------------------------------

local build_progress = require("docker.build_progress")

function report(rec)
   return build_progress.report(rec)
end

----------------------------------------------------------------------
-- Argument helpers (shared with tests)
----------------------------------------------------------------------

local cli_args = require("docker.cli_args")
local has_flag = cli_args.has_flag
local get_flag_value = cli_args.get_flag_value
local get_all_flag_values = cli_args.get_all_flag_values
local slice = cli_args.slice
local free_args = cli_args.free_args

local util = require("docker.util")

-- Chain tasks: each depends on the previous; returns the last show task.
local function chain_for_each(ids, make_task, on_each)
   if #ids == 0 then
      error("requires at least one argument")
   end
   local prev = nil
   local last_show = nil
   for _, id in ipairs(ids) do
      local task = make_task(id)
      local show = mana.build.add_custom_task(function()
         on_each(id, task)
      end, nil)
      show:depends_on(task)
      if prev then
         task:depends_on(prev)
      end
      prev = show
      last_show = show
   end
   return last_show
end

----------------------------------------------------------------------
-- Container commands
----------------------------------------------------------------------

local function cmd_container_ls(args)
   local opts = {
      all = has_flag(args, {"-a", "--all", "-aq"}),
      size = has_flag(args, {"-s", "--size"}),
   }
   local limit = get_flag_value(args, "--last", "-n")
   if limit then opts.limit = tonumber(limit) end
   local filter = get_flag_value(args, "--filter", "-f")
   if filter then
      -- simple key=value filter
      local eq = filter:find("=")
      if eq then
         opts.filters = { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
      end
   end
   local task = docker.container.ls_task(opts)
   local show = mana.build.add_custom_task(function()
      local containers = (task.output and task.output[1]) or {}
      if has_flag(args, {"-q", "--quiet"}) then
         for _, c in ipairs(containers) do
            io.stdout:write((c.Id or ""):sub(1, 12) .. "\n")
         end
      else
         io.stdout:write(docker.format.containers(containers) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container inspect requires at least one container ID/name")
   end
   local size = has_flag(args, {"-s", "--size"})
   local fmt = get_flag_value(args, "--format", "")
   local as_json = (fmt == "json")
   return chain_for_each(pos, function(id)
      return docker.container.inspect_task(id, size)
   end, function(id, task)
      local data = (task.output and task.output[1]) or {}
      if as_json then
         local ok, encoded = pcall(docker.format.json_like, data)
         if ok then
            io.stdout:write(encoded .. "\n")
         else
            -- Fall back to summary if encode hits non-JSON types in the payload.
            io.stdout:write(docker.format.inspect_summary("container", id, data) .. "\n")
         end
      else
         io.stdout:write(docker.format.inspect_summary("container", id, data) .. "\n")
      end
   end)
end

local function cmd_container_create(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container create requires an image")
   end
   local image = pos[1]
   local name = get_flag_value(args, "--name", "")
   local cmd = nil
   if #pos > 1 then
      cmd = slice(pos, 2)
   end
   local body = docker.container.build_create_body({
      image = image,
      cmd = cmd,
      entrypoint = get_flag_value(args, "--entrypoint", ""),
      workdir = get_flag_value(args, "--workdir", "-w"),
      user = get_flag_value(args, "--user", "-u"),
      env = get_all_flag_values(args, "--env", "-e"),
      labels = get_all_flag_values(args, "--label", "-l"),
      interactive = has_flag(args, {"-i", "--interactive"}),
      tty = has_flag(args, {"-t", "--tty"}),
   })
   local task = docker.container.create_task(name, body)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write((res.Id or "created") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_rm(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container rm requires at least one container")
   end
   local force = has_flag(args, {"-f", "--force"})
   local volumes = has_flag(args, {"-v", "--volumes"})
   return chain_for_each(pos, function(id)
      return docker.container.rm_task(id, force, volumes)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_start(args)
   local pos = free_args(args)
   if #pos == 0 then error("container start requires at least one container") end
   return chain_for_each(pos, function(id)
      return docker.container.start_task(id)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_stop(args)
   local pos = free_args(args)
   if #pos == 0 then error("container stop requires at least one container") end
   -- Official docker accepts --time, --timeout, and -t interchangeably.
   local t1 = get_flag_value(args, "--timeout", "")
   local t2 = get_flag_value(args, "--time", "")
   local t3 = get_flag_value(args, "-t", "")
   local timeout = tonumber(t1 or t2 or t3)
   return chain_for_each(pos, function(id)
      return docker.container.stop_task(id, timeout)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_kill(args)
   local pos = free_args(args)
   if #pos == 0 then error("container kill requires at least one container") end
   local signal = get_flag_value(args, "--signal", "-s")
   return chain_for_each(pos, function(id)
      return docker.container.kill_task(id, signal)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_restart(args)
   local pos = free_args(args)
   if #pos == 0 then error("container restart requires at least one container") end
   -- Official docker accepts --time, --timeout, and -t interchangeably.
   local t1 = get_flag_value(args, "--timeout", "")
   local t2 = get_flag_value(args, "--time", "")
   local t3 = get_flag_value(args, "-t", "")
   local timeout = tonumber(t1 or t2 or t3)
   return chain_for_each(pos, function(id)
      return docker.container.restart_task(id, timeout)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_pause(args)
   local pos = free_args(args)
   if #pos == 0 then error("container pause requires at least one container") end
   return chain_for_each(pos, function(id)
      return docker.container.pause_task(id)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_unpause(args)
   local pos = free_args(args)
   if #pos == 0 then error("container unpause requires at least one container") end
   return chain_for_each(pos, function(id)
      return docker.container.unpause_task(id)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_container_rename(args)
   local pos = free_args(args)
   if #pos < 2 then
      error("container rename requires CONTAINER and NEW_NAME")
   end
   local id, new_name = pos[1], pos[2]
   local task = docker.container.rename_task(id, new_name)
   local show = mana.build.add_custom_task(function()
      -- rename returns empty body on success
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_logs(args)
   local pos = free_args(args)
   if #pos == 0 then error("container logs requires a container") end
   local id = pos[1]
   local opts = {
      timestamps = has_flag(args, {"-t", "--timestamps"}),
      follow = has_flag(args, {"-f", "--follow"}),
      tail = get_flag_value(args, "--tail", ""),
      since = get_flag_value(args, "--since", ""),
      ["until"] = get_flag_value(args, "--until", ""),
   }
   local task = docker.container.logs_task(id, opts)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or ""
      if type(data) == "table" then
         -- some engines wrap logs; dump best-effort
         io.stdout:write(docker.format.json_like(data) .. "\n")
      else
         io.stdout:write(tostring(data))
         if tostring(data):sub(-1) ~= "\n" then
            io.stdout:write("\n")
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_top(args)
   local pos = free_args(args)
   if #pos == 0 then error("container top requires a container") end
   local id = pos[1]
   local ps_args = get_flag_value(args, "--ps-args", "") or table.concat(slice(pos, 2), " ")
   if ps_args == "" then ps_args = nil end
   local task = docker.container.top_task(id, ps_args)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or {}
      local titles = data.Titles or {}
      local processes = data.Processes or {}
      if #titles > 0 then
         io.stdout:write(table.concat(titles, "\t") .. "\n")
      end
      for _, proc in ipairs(processes) do
         if type(proc) == "table" then
            io.stdout:write(table.concat(proc, "\t") .. "\n")
         else
            io.stdout:write(tostring(proc) .. "\n")
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_wait(args)
   local pos = free_args(args)
   if #pos == 0 then error("container wait requires at least one container") end
   local condition = get_flag_value(args, "--condition", "")
   return chain_for_each(pos, function(id)
      return docker.container.wait_task(id, condition)
   end, function(id, task)
      local data = (task.output and task.output[1]) or {}
      local status = data.StatusCode
      if status ~= nil then
         io.stdout:write(tostring(status) .. "\n")
      else
         io.stdout:write(id .. "\n")
      end
   end)
end

-- docker run ~ create + start
-- When -d/--detach is set: print container id and return.
-- Otherwise: session hijack attach-then-start, wait, optional --rm
-- (see Container.run_detached / Container.run_foreground).
local function cmd_run(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("run requires an image")
   end
   local image = pos[1]
   local name = get_flag_value(args, "--name", "")
   local cmd = nil
   if #pos > 1 then
      cmd = slice(pos, 2)
   end
   local detach = has_flag(args, {"-d", "--detach"})
   local auto_rm = has_flag(args, {"--rm"})
   local body = docker.container.build_create_body({
      image = image,
      cmd = cmd,
      entrypoint = get_flag_value(args, "--entrypoint", ""),
      workdir = get_flag_value(args, "--workdir", "-w"),
      user = get_flag_value(args, "--user", "-u"),
      hostname = get_flag_value(args, "--hostname", "-h"),
      env = get_all_flag_values(args, "--env", "-e"),
      labels = get_all_flag_values(args, "--label", "-l"),
      interactive = has_flag(args, {"-i", "--interactive"}),
      tty = has_flag(args, {"-t", "--tty"}),
      publishes = get_all_flag_values(args, "--publish", "-p"),
      volumes = get_all_flag_values(args, "--volume", "-v"),
      network = get_flag_value(args, "--network", ""),
      restart = get_flag_value(args, "--restart", ""),
      privileged = has_flag(args, {"--privileged"}),
      memory = get_flag_value(args, "--memory", "-m"),
      cpus = get_flag_value(args, "--cpus", ""),
      auto_rm = auto_rm,
      attach_stdio = not detach,
   })
   local create = docker.container.create_task(name, body)
   local tty = body.Tty == true
   local open_stdin = body.OpenStdin == true or body.AttachStdin == true
   local start = mana.build.add_custom_task(function()
      local id = create.output[1].Id
      if detach then
         docker.container.run_detached(id)
         io.stdout:write(id .. "\n")
         return
      end
      docker.container.run_foreground(id, {
         tty = tty,
         open_stdin = open_stdin,
         auto_rm = auto_rm,
      })
   end, nil)

   start:depends_on(create)
   return start
end


----------------------------------------------------------------------
-- Extra container commands: exec / stats / diff / update
----------------------------------------------------------------------

local unwrap_json = util.unwrap_json
local extract_id = util.extract_id

local function cmd_container_exec(args)
   local id, cmd = cli_args.parse_exec_argv(args)
   if not id then
      error("container exec requires a container and a command")
   end
   return mana.build.add_custom_task(function()
      docker.container.exec_now(id, {
         detach = has_flag(args, {"-d", "--detach"}),
         tty = has_flag(args, {"-t", "--tty"}),
         privileged = has_flag(args, {"--privileged"}),
         user = get_flag_value(args, "--user", "-u"),
         workdir = get_flag_value(args, "--workdir", "-w"),
         env = get_all_flag_values(args, "--env", "-e"),
         cmd = cmd,
         attach_stdin = has_flag(args, {"-i", "--interactive"}),
      })
   end, nil)
end


local function cmd_container_stats(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container stats requires at least one container")
   end
   local no_stream = has_flag(args, {"--no-stream"})
   return mana.build.add_custom_task(function()
      docker.container.stats_poll(pos, {
         no_stream = no_stream,
         on_line = function(id, data)
            io.stdout:write(docker.format.stats_line(id, data) .. "\n")
            io.stdout:flush()
         end,
         on_error = function(id, err)
            io.stderr:write("stats: " .. tostring(id) .. ": " .. tostring(err) .. "\n")
         end,
      })
   end, nil)
end


local function cmd_container_diff(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container diff requires a container")
   end
   local id = pos[1]
   return mana.build.add_custom_task(function()
      local ok, raw = pcall(docker.container.diff, id)
      if not ok then
         error("container diff failed: " .. tostring(raw))
      end
      local changes = docker.container.normalize_changes(raw)
      local out = docker.format.diff_changes(changes)
      if out ~= "" then
         io.stdout:write(out .. "\n")
      end
   end, nil)
end


local function cmd_container_update(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("container update requires at least one container")
   end
   local body = docker.container.build_update_body({
      restart = get_flag_value(args, "--restart", ""),
      memory = get_flag_value(args, "--memory", "-m"),
      cpus = get_flag_value(args, "--cpus", ""),
      cpu_shares = get_flag_value(args, "--cpu-shares", ""),
   })
   if next(body) == nil then
      error("container update requires at least one flag (--restart, --memory, --cpus, ...)")
   end
   return chain_for_each(pos, function(id)
      return docker.container.update_task(id, body)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

----------------------------------------------------------------------
-- Container extras: commit / export / port / cp / attach
----------------------------------------------------------------------

local function cmd_container_commit(args)
   local pos = free_args(args)
   if #pos == 0 then error("container commit requires a container") end
   local container = pos[1]
   local repo, tag = nil, nil
   if pos[2] then
      repo, tag = cli_args.split_tag_target(pos[2])
   end
   local opts = {
      repo = repo,
      tag = tag,
      comment = get_flag_value(args, "--message", "-m"),
      author = get_flag_value(args, "--author", "-a"),
   }
   -- Only send pause when the user explicitly requested it (or disabled it).
   -- Defaulting pause=true caused DockerHttpStatus failures on some daemons
   -- when combined with short-lived / already-exiting containers.
   if has_flag(args, {"-p", "--pause"}) then
      opts.pause = true
   elseif has_flag(args, {"--pause=false"}) or has_flag(args, {"-p=false"}) then
      opts.pause = false
   end
   local task = docker.container.commit_task(container, opts)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      local id = res.Id or res.id or ""
      io.stdout:write(id .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_export(args)
   local pos = free_args(args)
   if #pos == 0 then error("container export requires a container") end
   local id = pos[1]
   local output = get_flag_value(args, "--output", "-o")
   local task = docker.container.export_task(id, output)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      if type(res) == "table" and res.path then
         io.stderr:write("export: wrote " .. tostring(res.size or "?") .. " bytes to " .. tostring(res.path) .. "\n")
      elseif type(res) == "table" and res.data then
         io.stdout:write(res.data)
      elseif type(res) == "table" and res.binary then
         io.stderr:write("export: received " .. tostring(res.size or 0) .. " bytes\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_port(args)
   local pos = free_args(args)
   if #pos == 0 then error("container port requires a container") end
   local id = pos[1]
   local filter_port = pos[2]
   local task = docker.container.inspect_task(id, false)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or task.output
      for _, line in ipairs(docker.container.port_lines(data, filter_port)) do
         io.stdout:write(line .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end



local function cmd_container_cp(args)
   local pos = free_args(args)
   if #pos < 2 then error("container cp requires SRC and DEST") end
   return mana.build.add_custom_task(function()
      local result = docker.container.cp_now(pos[1], pos[2])
      if result.direction == "from_container" then
         local payload = result.payload
         if type(payload) == "table" and payload.path then
            io.stderr:write("cp: wrote " .. tostring(payload.size or "?") .. " bytes to " .. tostring(payload.path) .. "\n")
         elseif type(payload) == "table" and payload.data then
            io.stdout:write(payload.data)
         end
      else
         io.stdout:write(result.container .. ":" .. result.path .. "\n")
      end
   end, nil)
end


local function cmd_container_attach(args)
   local pos = free_args(args)
   if #pos == 0 then error("container attach requires a container") end
   local id = pos[1]
   local no_stdin = has_flag(args, {"--no-stdin"})
   -- --sig-proxy recognized; full signal proxy remains best-effort
   local _sig_proxy = not has_flag(args, {"--sig-proxy=false"})
   return mana.build.add_custom_task(function()
      local result = docker.container.attach_session(id, { no_stdin = no_stdin })
      if not result.ok then
         local logs = result.logs
         if type(logs) == "string" then
            io.stdout:write(logs)
         elseif type(logs) == "table" then
            for _, line in ipairs(logs) do
               if type(line) == "string" then io.stdout:write(line) end
            end
         end
         return
      end
      local data = result.data
      if type(data) == "table" then
         local row = data[1] or data
         if type(row) == "table" and row.hijack then
            return -- already mirrored via stdio
         end
      end
      if type(data) == "string" then
         io.stdout:write(data)
      end
   end, nil)
end


----------------------------------------------------------------------
-- Image commands
----------------------------------------------------------------------

local function cmd_image_ls(args)
   local opts = {
      all = has_flag(args, {"-a", "--all"}),
      digests = has_flag(args, {"--digests"}),
   }
   local filter = get_flag_value(args, "--filter", "-f")
   if filter then
      local eq = filter:find("=")
      if eq then
         opts.filters = { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
      end
   end
   local task = docker.image.ls_task(opts)
   local show = mana.build.add_custom_task(function()
      local images = (task.output and task.output[1]) or {}
      if has_flag(args, {"-q", "--quiet"}) then
         for _, img in ipairs(images) do
            local id = (img.Id or ""):gsub("^sha256:", ""):sub(1, 12)
            io.stdout:write(id .. "\n")
         end
      else
         io.stdout:write(docker.format.images(images) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_pull(args)
   local pos = free_args(args)
   if #pos == 0 then error("image pull requires an image name") end
   local name = pos[1]
   local tag = pos[2] or "latest"
   local colon = name:find(":")
   if colon and not pos[2] then
      tag = name:sub(colon + 1)
      name = name:sub(1, colon - 1)
   end
   local task = docker.image.pull_task(name, tag)
   local show = mana.build.add_custom_task(function()
      io.stdout:write(name .. ":" .. tag .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_rm(args)
   local pos = free_args(args)
   if #pos == 0 then error("image rm requires at least one image") end
   local force = has_flag(args, {"-f", "--force"})
   local noprune = has_flag(args, {"--no-prune"})
   return chain_for_each(pos, function(name)
      return docker.image.rm_task(name, force, noprune)
   end, function(name, _task)
      io.stdout:write(name .. "\n")
   end)
end

local function cmd_image_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("image inspect requires at least one image") end
   local fmt = get_flag_value(args, "--format", "")
   local as_json = (fmt == "json")
   return chain_for_each(pos, function(name)
      return docker.image.inspect_task(name)
   end, function(name, task)
      local data = (task.output and task.output[1]) or {}
      if as_json then
         local ok, encoded = pcall(docker.format.json_like, data)
         if ok then
            io.stdout:write(encoded .. "\n")
         else
            io.stdout:write(docker.format.inspect_summary("image", name, data) .. "\n")
         end
      else
         io.stdout:write(docker.format.inspect_summary("image", name, data) .. "\n")
      end
   end)
end

local function cmd_image_history(args)
   local pos = free_args(args)
   if #pos == 0 then error("image history requires an image") end
   local task = docker.image.history_task(pos[1])
   local show = mana.build.add_custom_task(function()
      local layers = (task.output and task.output[1]) or {}
      if has_flag(args, {"-q", "--quiet"}) then
         for _, h in ipairs(layers) do
            local id = (h.Id or ""):gsub("^sha256:", ""):sub(1, 12)
            io.stdout:write(id .. "\n")
         end
      else
         io.stdout:write(docker.format.history(layers) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_tag(args)
   local pos = free_args(args)
   if #pos < 2 then
      error("image tag requires SOURCE_IMAGE and TARGET_IMAGE[:TAG]")
   end
   local source = pos[1]
   local target = pos[2]
   local repo, tag = target, "latest"
   local colon = target:find(":")
   if colon then
      repo = target:sub(1, colon - 1)
      tag = target:sub(colon + 1)
   end
   local task = docker.image.tag_task(source, repo, tag)
   local show = mana.build.add_custom_task(function()
      -- tag returns empty body
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_push(args)
   local pos = free_args(args)
   if #pos == 0 then error("image push requires an image name") end
   local name = pos[1]
   local repo, tag = cli_args.split_image_ref(name, pos[2])
   -- push_task wants full name; keep original name for path, tag query optional
   local colon = name:find(":")
   local push_tag = pos[2] or (colon and name:sub(colon + 1)) or nil
   local task = docker.image.push_task(name, push_tag)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or {}
      local lines = docker.format.registry_status_stream(data)
      if #lines > 0 then
         for _, line in ipairs(lines) do
            io.stderr:write(line .. "\n")
         end
      else
         io.stdout:write(name .. (push_tag and (":" .. push_tag) or "") .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_image_prune(args)
   local opts = {}
   if has_flag(args, {"-a", "--all"}) then
      opts.filters = { dangling = { "false" } }
   end
   local task = docker.image.prune_task(opts)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write(docker.format.image_prune(res) .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end


----------------------------------------------------------------------
-- Image save / load
----------------------------------------------------------------------

local function cmd_image_save(args)
   local pos = free_args(args)
   if #pos == 0 then error("image save requires at least one image") end
   local output = get_flag_value(args, "--output", "-o")
   local names = pos
   local task
   if #names == 1 then
      task = docker.image.save_task(names[1], output)
   else
      task = docker.image.save_task(names, output)
   end
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      if type(res) == "table" and res.path then
         io.stderr:write("save: wrote " .. tostring(res.size or "?") .. " bytes to " .. tostring(res.path) .. "\n")
      elseif type(res) == "table" and res.data then
         io.stdout:write(res.data)
      elseif type(res) == "table" and res.binary then
         io.stderr:write("save: received " .. tostring(res.size or 0) .. " bytes\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_load(args)
   local input = get_flag_value(args, "--input", "-i")
   local quiet = has_flag(args, {"-q", "--quiet"})
   -- Official CLI: no -i (or -i -) reads the tar from process stdin.
   local task = docker.image.load_task(quiet, input)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or task.output or {}
      if type(res) == "table" then
         local stream = res.stream or res.Stream
         if stream then
            io.stdout:write(tostring(stream) .. "\n")
         elseif not quiet then
            io.stdout:write("Loaded image\n")
         end
      elseif not quiet then
         io.stdout:write("Loaded image\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_login(args)
   local pos = free_args(args)
   local server = pos[1]
   local user = get_flag_value(args, "--username", "-u")
   local pass = get_flag_value(args, "--password", "-p")
   local password_stdin = has_flag(args, {"--password-stdin"})
   if password_stdin and (not pass or pass == "") then
      pass = io.stdin:read("*a") or ""
      pass = pass:gsub("\r?\n$", "")
   end
   if not user or user == "" then
      error("login requires --username / -u")
   end
   local task = docker.auth.login_task({
      username = user,
      password = pass or "",
      serveraddress = server,
   })
   local show = mana.build.add_custom_task(function()
      local res = task.output
      if type(res) == "table" and res[1] then res = res[1] end
      if type(res) == "table" then
         io.stdout:write((res.Status or "Login Succeeded") .. "\n")
         if res.Note then io.stderr:write(res.Note .. "\n") end
      else
         io.stdout:write("Login Succeeded\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_logout(args)
   local pos = free_args(args)
   local server = pos[1]
   local task = docker.auth.logout_task(server)
   local show = mana.build.add_custom_task(function()
      local res = task.output
      if type(res) == "table" and res[1] then res = res[1] end
      if type(res) == "table" and res.Status then
         io.stdout:write(res.Status .. "\n")
      else
         io.stdout:write("Removing login credentials\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Context commands
----------------------------------------------------------------------

local function cmd_context_ls(args)
   local task = docker.context.ls_task()
   local show = mana.build.add_custom_task(function()
      local list = task.output
      if type(list) == "table" and type(list[1]) == "table" and list[1].Name then
         -- already array of contexts
      elseif type(list) == "table" and list[1] and type(list[1]) == "table" then
         list = list[1]
      end
      if has_flag(args, {"-q", "--quiet"}) then
         for _, c in ipairs(list or {}) do
            if type(c) == "table" then io.stdout:write((c.Name or "") .. "\n") end
         end
         return
      end
      io.stdout:write(string.format("%-15s %-40s %s\n", "NAME", "DESCRIPTION", "DOCKER ENDPOINT"))
      for _, c in ipairs(list or {}) do
         if type(c) == "table" then
            local name = c.Name or ""
            if c.Current then name = name .. " *" end
            io.stdout:write(string.format("%-15s %-40s %s\n",
               name, (c.Description or ""):sub(1, 40), c.DockerEndpoint or ""))
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_context_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("context inspect requires a name") end
   local task = docker.context.inspect_task(pos[1])
   local show = mana.build.add_custom_task(function()
      local c = task.output
      if type(c) == "table" and c[1] then c = c[1] end
      if type(c) == "table" then
         local ok, encoded = pcall(docker.format.json_like, c)
         if ok then
            io.stdout:write(encoded .. "\n")
         else
            io.stdout:write(tostring(c.Name) .. " " .. tostring(c.DockerEndpoint) .. "\n")
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_context_use(args)
   local pos = free_args(args)
   if #pos == 0 then error("context use requires a name") end
   local task = docker.context.use_task(pos[1])
   local show = mana.build.add_custom_task(function()
      local c = task.output
      if type(c) == "table" and c[1] then c = c[1] end
      io.stdout:write((type(c) == "table" and c.Name or pos[1]) .. "\n")
      io.stderr:write("context: switched currentContext and rebound Docker endpoint (sidecar ~/.docker/mana-active-context.env also updated)\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_context_show(args)
   local task = docker.context.show_task()
   local show = mana.build.add_custom_task(function()
      local name = task.output
      if type(name) == "table" then name = name[1] or name end
      io.stdout:write(tostring(name or "default") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Manifest commands
----------------------------------------------------------------------

local function cmd_manifest_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("manifest inspect requires a name") end
   local name = pos[1]
   local registry_override = get_flag_value(args, "--registry", "")
   local platform = get_flag_value(args, "--platform", "")
   local engine_task = docker.image.inspect_task(name)
   local show = mana.build.add_custom_task(function()
      local engine_data = (engine_task.output and engine_task.output[1]) or engine_task.output
      local data = docker.manifest.inspect(name, {
         registry = registry_override ~= "" and registry_override or nil,
         platform = platform ~= "" and platform or nil,
         engine_data = engine_data,
      })
      if data == nil then
         error("manifest inspect: no data for " .. tostring(name))
      end
      local ok2, encoded = pcall(docker.format.json_like, data)
      if ok2 then
         io.stdout:write(encoded .. "\n")
      else
         io.stdout:write(docker.format.inspect_summary("manifest", name, data) .. "\n")
      end
   end, nil)
   show:depends_on(engine_task)
   return show
end


----------------------------------------------------------------------
-- Network commands
----------------------------------------------------------------------

local function cmd_network_ls(args)
   local opts = {}
   local filter = get_flag_value(args, "--filter", "-f")
   if filter then
      local eq = filter:find("=")
      if eq then
         opts.filters = { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
      end
   end
   local task = docker.network.ls_task(opts)
   local show = mana.build.add_custom_task(function()
      local nets = (task.output and task.output[1]) or {}
      if has_flag(args, {"-q", "--quiet"}) then
         for _, n in ipairs(nets) do
            io.stdout:write((n.Id or ""):sub(1, 12) .. "\n")
         end
      else
         io.stdout:write(docker.format.networks(nets) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_network_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("network inspect requires at least one network") end
   local verbose = has_flag(args, {"-v", "--verbose"})
   return chain_for_each(pos, function(id)
      return docker.network.inspect_task(id, verbose)
   end, function(id, task)
      local data = (task.output and task.output[1]) or {}
      io.stdout:write(docker.format.inspect_summary("network", id, data) .. "\n")
   end)
end

local function cmd_network_create(args)
   local pos = free_args(args)
   if #pos == 0 then
      error("network create requires a name")
   end
   local body = docker.network.build_create_body({
      name = pos[1],
      driver = get_flag_value(args, "--driver", ""),
      subnet = get_flag_value(args, "--subnet", ""),
      gateway = get_flag_value(args, "--gateway", ""),
      ip_range = get_flag_value(args, "--ip-range", ""),
      labels = get_all_flag_values(args, "--label", "-l"),
      internal = has_flag(args, {"--internal"}),
      attachable = has_flag(args, {"--attachable"}),
   })
   local task = docker.network.create_task(body)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write((res.Id or res.ID or pos[1]) .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_network_rm(args)
   local pos = free_args(args)
   if #pos == 0 then error("network rm requires at least one network") end
   return chain_for_each(pos, function(id)
      return docker.network.rm_task(id)
   end, function(id, _task)
      io.stdout:write(id .. "\n")
   end)
end

local function cmd_network_connect(args)
   local pos = free_args(args)
   if #pos < 2 then
      error("network connect requires NETWORK and CONTAINER")
   end
   local network_id, container = pos[1], pos[2]
   local endpoint = nil
   local ip = get_flag_value(args, "--ip", "")
   local aliases = get_all_flag_values(args, "--alias", "")
   if ip or #aliases > 0 then
      endpoint = {
         IPAMConfig = ip and { IPv4Address = ip } or nil,
         Aliases = #aliases > 0 and aliases or nil,
      }
   end
   local task = docker.network.connect_task(network_id, container, endpoint)
   local show = mana.build.add_custom_task(function() end, nil)
   show:depends_on(task)
   return show
end

local function cmd_network_disconnect(args)
   local pos = free_args(args)
   if #pos < 2 then
      error("network disconnect requires NETWORK and CONTAINER")
   end
   local force = has_flag(args, {"-f", "--force"})
   local task = docker.network.disconnect_task(pos[1], pos[2], force)
   local show = mana.build.add_custom_task(function() end, nil)
   show:depends_on(task)
   return show
end

local function cmd_network_prune(args)
   local opts = {}
   local filters = cli_args.filters_from_cli(get_all_flag_values(args, "--filter", "-f"))
   if filters then opts.filters = filters end
   local task = docker.network.prune_task(next(opts) and opts or nil)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      local deleted = res.NetworksDeleted
      if type(deleted) == "table" then
         local i = 1
         while deleted[i] ~= nil do
            io.stdout:write(tostring(deleted[i]) .. "\n")
            i = i + 1
            if i > 10000 then break end
         end
      end
      io.stdout:write("Network prune complete.\n")
   end, nil)
   show:depends_on(task)
   return show
end


----------------------------------------------------------------------
-- Volume commands
----------------------------------------------------------------------





local function cmd_volume_ls(args)
   local quiet = has_flag(args, {"-q", "--quiet"})
   local filters = cli_args.filters_from_cli(get_all_flag_values(args, "--filter", "-f"))
   local opts = {}
   if filters then opts.filters = filters end
   local task = docker.volume.ls_task(next(opts) and opts or nil)
   local show = mana.build.add_custom_task(function()
      -- Engine GET /volumes returns { Volumes = [...], Warnings = ... }.
      -- mana stores the decoded body in task.output (often as a one-element array).
      local raw = task.output
      local data = raw
      if type(raw) == "table" and raw[1] ~= nil and raw.Volumes == nil then
         data = raw[1]
      end
      local list = docker.volume.list_from_output(data)
      if #list == 0 and data ~= raw then
         list = docker.volume.list_from_output(raw)
      end
      if quiet then
         for _, v in ipairs(list) do
            local name = docker.volume.name_of(v)
            if name ~= "" then io.stdout:write(name .. "\n") end
         end
      else
         local rows = {}
         for _, v in ipairs(list) do
            rows[#rows + 1] = {
               Name = docker.volume.name_of(v),
               Driver = docker.volume.driver_of(v),
            }
         end
         io.stdout:write(docker.format.volumes({ Volumes = rows }) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_volume_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("volume inspect requires at least one volume") end
   return chain_for_each(pos, function(name)
      return docker.volume.inspect_task(name)
   end, function(name, task)
      local data = (task.output and task.output[1]) or {}
      io.stdout:write(docker.format.inspect_summary("volume", name, data) .. "\n")
   end)
end

local function cmd_volume_create(args)
   local pos = free_args(args)
   local name = pos[1]
   local body = docker.volume.build_create_body({
      name = name,
      driver = get_flag_value(args, "--driver", ""),
      labels = get_all_flag_values(args, "--label", "-l"),
      opts = get_all_flag_values(args, "--opt", ""),
   })
   local task = docker.volume.create_task(body)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write((res.Name or name or "created") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_volume_rm(args)
   local pos = free_args(args)
   if #pos == 0 then error("volume rm requires at least one volume") end
   local force = has_flag(args, {"-f", "--force"})
   return chain_for_each(pos, function(name)
      return docker.volume.rm_task(name, force)
   end, function(name, _task)
      io.stdout:write(name .. "\n")
   end)
end

local function cmd_volume_prune(args)
   local task = docker.volume.prune_task()
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      if res.VolumesDeleted then
         for _, n in ipairs(res.VolumesDeleted) do
            io.stdout:write(tostring(n) .. "\n")
         end
      end
      local space = res.SpaceReclaimed or 0
      io.stdout:write("Total reclaimed space: " .. tostring(space) .. "B\n")
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- System commands
----------------------------------------------------------------------

local function cmd_system_version(args)
   local task = docker.system.version_task()
   local show = mana.build.add_custom_task(function()
      local v = (task.output and task.output[1]) or {}
      io.stdout:write("Client: mana-docker-cli (emulation)\n")
      io.stdout:write("Server:\n")
      io.stdout:write("  Version:    " .. tostring(v.Version or "?") .. "\n")
      io.stdout:write("  API:        " .. tostring(v.ApiVersion or "?") .. "\n")
      io.stdout:write("  Go:         " .. tostring(v.GoVersion or "?") .. "\n")
      io.stdout:write("  Platform:   " .. tostring((v.Platform and v.Platform.Name) or "?") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_system_info(args)
   local task = docker.system.info_task()
   local show = mana.build.add_custom_task(function()
      local i = (task.output and task.output[1]) or {}
      io.stdout:write("Containers:  " .. tostring(i.Containers or 0) .. "\n")
      io.stdout:write(" Running:    " .. tostring(i.ContainersRunning or 0) .. "\n")
      io.stdout:write(" Paused:     " .. tostring(i.ContainersPaused or 0) .. "\n")
      io.stdout:write(" Stopped:    " .. tostring(i.ContainersStopped or 0) .. "\n")
      io.stdout:write("Images:      " .. tostring(i.Images or 0) .. "\n")
      io.stdout:write("Server:      " .. tostring(i.ServerVersion or "?") .. "\n")
      io.stdout:write("OS:          " .. tostring(i.OperatingSystem or "?") .. "\n")
      io.stdout:write("Arch:        " .. tostring(i.Architecture or "?") .. "\n")
      io.stdout:write("CPUs:        " .. tostring(i.NCPU or "?") .. "\n")
      io.stdout:write("Memory:      " .. tostring(i.MemTotal or "?") .. "\n")
      io.stdout:write("Docker Root: " .. tostring(i.DockerRootDir or "?") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_system_df(args)
   local verbose = has_flag(args, {"-v", "--verbose"})
   local task = docker.system.df_task(verbose)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or task.output
      if has_flag(args, {"--format"}) or get_flag_value(args, "--format", "") == "json" then
         io.stdout:write(docker.format.json_like(data) .. "\n")
      else
         io.stdout:write(docker.format.system_df(data) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_system_prune(args)
   local opts = {
      volumes = has_flag(args, {"--volumes"}),
      build_cache = true,
   }
   -- all / force: POC always runs without interactive confirm
   local task = docker.system.prune_task(opts)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write("System prune complete.\n")
      if res.containers then
         io.stdout:write("  containers pruned\n")
      end
      if res.networks then
         io.stdout:write("  networks pruned\n")
      end
      if res.images then
         io.stdout:write("  images pruned\n")
      end
      if res.volumes then
         io.stdout:write("  volumes pruned\n")
      end
      if res.build_cache then
         io.stdout:write("  build cache pruned\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_system_events(args)
   -- Engine API expects unix timestamps or RFC3339; relative CLI forms like "1s"
   -- are not converted here. Pass absolute values for deterministic collection.
   local opts = {
      since = get_flag_value(args, "--since", ""),
      ["until"] = get_flag_value(args, "--until", ""),
   }
   local filter = get_flag_value(args, "--filter", "-f")
   if filter then
      local eq = filter:find("=")
      if eq then
         opts.filters = { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
      end
   end
   local task = docker.system.events_task(opts)
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or {}
      -- events may be an array of objects collected until connection close
      if type(data) == "table" then
         if data[1] then
            for _, ev in ipairs(data) do
               io.stdout:write(docker.format.json_like(ev) .. "\n")
            end
         else
            io.stdout:write(docker.format.json_like(data) .. "\n")
         end
      else
         io.stdout:write(tostring(data) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Builder commands
----------------------------------------------------------------------

local function cmd_builder_build(args)
   local pos = free_args(args)
   if #pos < 1 then
      error("builder build requires a context path")
   end
   local context = pos[1]
   local tags = get_all_flag_values(args, "--tag", "-t")
   local tag = tags[1] or pos[2] or "image:latest"
   local build_args = get_all_flag_values(args, "--build-arg", "")
   local labels = get_all_flag_values(args, "--label", "")
   local extra = docker.builder.build_extra({
      dockerfile = get_flag_value(args, "--file", "-f"),
      target = get_flag_value(args, "--target", ""),
      networkmode = get_flag_value(args, "--network", ""),
      nocache = has_flag(args, {"--no-cache"}),
      pull = has_flag(args, {"--pull"}),
      buildargs = #build_args > 0 and cli_args.parse_kv_list(build_args) or nil,
      labels = #labels > 0 and cli_args.parse_kv_list(labels) or nil,
   })
   build_progress.reset(tag)
   local task = docker.builder.build_task(context, tag, extra)
   local show = mana.build.add_custom_task(function()
      build_progress.finish(tag)
      local image_id = build_progress.ui.image_id
      if image_id and image_id ~= "" then
         io.stdout:write(image_id .. "\n")
         for i = 2, #tags do
            local repo, ttag = cli_args.split_tag_target(tags[i])
            pcall(function()
               docker.image.tag(image_id, repo, ttag)
            end)
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end


local function cmd_builder_prune(args)
   local opts = {
      all = has_flag(args, {"-a", "--all"}),
   }
   local keep = get_flag_value(args, "--keep-storage", "")
   if keep then opts.keep_storage = keep end
   local task = docker.builder.prune_task(opts)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      local space = res.SpaceReclaimed or 0
      io.stdout:write("Total reclaimed space: " .. tostring(space) .. "B\n")
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Dispatch table + help
----------------------------------------------------------------------

local command_help = {
   container = {
      { "ls",       "List containers" },
      { "list",     "Alias for ls" },
      { "inspect",  "Display detailed information on one or more containers" },
      { "create",   "Create a new container" },
      { "rm",       "Remove one or more containers" },
      { "remove",   "Alias for rm" },
      { "start",    "Start one or more stopped containers" },
      { "stop",     "Stop one or more running containers" },
      { "kill",     "Kill one or more running containers" },
      { "restart",  "Restart one or more containers" },
      { "pause",    "Pause all processes within one or more containers" },
      { "unpause",  "Unpause all processes within one or more containers" },
      { "rename",   "Rename a container" },
      { "logs",     "Fetch the logs of a container" },
      { "top",      "Display the running processes of a container" },
      { "wait",     "Block until one or more containers stop" },
      { "exec",     "Run a command in a running container" },
      { "stats",    "Display container resource usage statistics (poll live; --no-stream for one-shot)" },
      { "diff",     "Inspect changes to files or directories on a container's filesystem" },
      { "update",   "Update configuration of one or more containers" },
      { "commit",   "Create a new image from a container's changes" },
      { "export",   "Export a container's filesystem as a tar archive" },
      { "port",     "List port mappings for a container" },
      { "cp",       "Copy files/folders between a container and the local filesystem" },
      { "attach",   "Attach to a running container (HTTP hijack stream)" },
      { "help",     "Show this help" },
   },
   image = {
      { "ls",       "List images" },
      { "list",     "Alias for ls" },
      { "pull",     "Download an image from a registry" },
      { "push",     "Upload an image to a registry" },
      { "rm",       "Remove one or more images" },
      { "remove",   "Alias for rm" },
      { "inspect",  "Display detailed information on one or more images" },
      { "history",  "Show the history of an image" },
      { "tag",      "Create a tag TARGET_IMAGE that refers to SOURCE_IMAGE" },
      { "prune",    "Remove unused images" },
      { "save",     "Save one or more images to a tar archive" },
      { "load",     "Load an image from a tar archive" },
      { "help",     "Show this help" },
   },
   network = {
      { "ls",          "List networks" },
      { "list",        "Alias for ls" },
      { "inspect",     "Display detailed information on one or more networks" },
      { "create",      "Create a network" },
      { "rm",          "Remove one or more networks" },
      { "remove",      "Alias for rm" },
      { "connect",     "Connect a container to a network" },
      { "disconnect",  "Disconnect a container from a network" },
      { "prune",       "Remove all unused networks" },
      { "help",        "Show this help" },
   },
   volume = {
      { "ls",       "List volumes" },
      { "list",     "Alias for ls" },
      { "inspect",  "Display detailed information on one or more volumes" },
      { "create",   "Create a volume" },
      { "rm",       "Remove one or more volumes" },
      { "remove",   "Alias for rm" },
      { "prune",    "Remove all unused local volumes" },
      { "help",     "Show this help" },
   },
   system = {
      { "version",  "Show the Docker version information" },
      { "info",     "Display system-wide information" },
      { "df",       "Show docker disk usage" },
      { "prune",    "Remove unused data" },
      { "events",   "Get real time events from the server" },
      { "help",     "Show this help" },
   },
   builder = {
      { "build",  "Build an image from a Dockerfile" },
      { "prune",  "Remove build cache" },
      { "help",   "Show this help" },
   },
   context = {
      { "ls",      "List contexts" },
      { "list",    "Alias for ls" },
      { "inspect", "Display detailed information on one or more contexts" },
      { "use",     "Set the current docker context" },
      { "show",    "Print the name of the current context" },
      { "help",    "Show this help" },
   },
   manifest = {
      { "inspect", "Display an image manifest (--platform os/arch[/variant], --registry URL)" },
      { "help",    "Show this help" },
   },
}

local function print_command_help(top)
   local entries = command_help[top]
   if not entries then
      io.stderr:write("No help available for '" .. tostring(top) .. "'\n")
      return
   end
   io.stderr:write("Usage: mana -f docker/docker-cli.lua " .. top .. " COMMAND\n\n")
   io.stderr:write("Commands:\n")
   for _, e in ipairs(entries) do
      io.stderr:write(string.format("  %-14s %s\n", e[1], e[2]))
   end
   io.stderr:write("\nRun 'mana -f docker/docker-cli.lua " .. top .. " COMMAND --help' for more information on a command.\n")
end

local function make_help_handler(top)
   return function(_args)
      print_command_help(top)
   end
end

local commands = {
   container = {
      ls      = cmd_container_ls,
      list    = cmd_container_ls,
      inspect = cmd_container_inspect,
      create  = cmd_container_create,
      rm      = cmd_container_rm,
      remove  = cmd_container_rm,
      start   = cmd_container_start,
      stop    = cmd_container_stop,
      kill    = cmd_container_kill,
      restart = cmd_container_restart,
      pause   = cmd_container_pause,
      unpause = cmd_container_unpause,
      rename  = cmd_container_rename,
      logs    = cmd_container_logs,
      top     = cmd_container_top,
      wait    = cmd_container_wait,
      exec    = cmd_container_exec,
      stats   = cmd_container_stats,
      diff    = cmd_container_diff,
      update  = cmd_container_update,
      commit  = cmd_container_commit,
      export  = cmd_container_export,
      port    = cmd_container_port,
      cp      = cmd_container_cp,
      attach  = cmd_container_attach,
      help    = make_help_handler("container"),
   },
   image = {
      ls      = cmd_image_ls,
      list    = cmd_image_ls,
      pull    = cmd_image_pull,
      push    = cmd_image_push,
      rm      = cmd_image_rm,
      remove  = cmd_image_rm,
      inspect = cmd_image_inspect,
      history = cmd_image_history,
      tag     = cmd_image_tag,
      prune   = cmd_image_prune,
      save    = cmd_image_save,
      load    = cmd_image_load,
      help    = make_help_handler("image"),
   },
   network = {
      ls         = cmd_network_ls,
      list       = cmd_network_ls,
      inspect    = cmd_network_inspect,
      create     = cmd_network_create,
      rm         = cmd_network_rm,
      remove     = cmd_network_rm,
      connect    = cmd_network_connect,
      disconnect = cmd_network_disconnect,
      prune      = cmd_network_prune,
      help       = make_help_handler("network"),
   },
   volume = {
      ls      = cmd_volume_ls,
      list    = cmd_volume_ls,
      inspect = cmd_volume_inspect,
      create  = cmd_volume_create,
      rm      = cmd_volume_rm,
      remove  = cmd_volume_rm,
      prune   = cmd_volume_prune,
      help    = make_help_handler("volume"),
   },
   system = {
      version = cmd_system_version,
      info    = cmd_system_info,
      df      = cmd_system_df,
      prune   = cmd_system_prune,
      events  = cmd_system_events,
      help    = make_help_handler("system"),
   },
   builder = {
      build = cmd_builder_build,
      prune = cmd_builder_prune,
      help  = make_help_handler("builder"),
   },
   -- top-level shortcuts matching official docker
   ps      = function(args) return cmd_container_ls(args) end,
   images  = function(args) return cmd_image_ls(args) end,
   version = function(args) return cmd_system_version(args) end,
   info    = function(args) return cmd_system_info(args) end,
   run     = function(args) return cmd_run(args) end,
   build   = function(args) return cmd_builder_build(args) end,
   login   = function(args) return cmd_login(args) end,
   logout  = function(args) return cmd_logout(args) end,
   commit  = function(args) return cmd_container_commit(args) end,
   export  = function(args) return cmd_container_export(args) end,
   port    = function(args) return cmd_container_port(args) end,
   cp      = function(args) return cmd_container_cp(args) end,
   attach  = function(args) return cmd_container_attach(args) end,
   save    = function(args) return cmd_image_save(args) end,
   load    = function(args) return cmd_image_load(args) end,
   context = {
      ls      = cmd_context_ls,
      list    = cmd_context_ls,
      inspect = cmd_context_inspect,
      use     = cmd_context_use,
      show    = cmd_context_show,
      help    = make_help_handler("context"),
   },
   manifest = {
      inspect = cmd_manifest_inspect,
      help    = make_help_handler("manifest"),
   },
}

local function usage()
   io.stderr:write([[
mana-docker-cli - Emulates the Docker client CLI using mana.

Usage:
  mana -f docker/docker-cli.lua COMMAND [SUBCOMMAND] [OPTIONS] [ARGS...]

Management Commands:
  container    Manage containers
  image        Manage images
  network      Manage networks
  volume       Manage volumes
  system       Manage Docker
  builder      Manage builds
  context      Manage client contexts (client-side)
  manifest     Inspect image manifests (Engine / distribution)

Commands:
  run          Create and start a container
  build        Build an image from a Dockerfile
  ps           List containers
  images       List images
  version      Show the Docker version information
  info         Display system-wide information
  login        Log in to a registry (writes ~/.docker/config.json)
  logout       Log out from a registry
  commit       Create a new image from a container's changes
  export       Export a container's filesystem as a tar archive
  port         List port mappings for a container
  cp           Copy files/folders between a container and the local filesystem
  attach       Attach to a container (HTTP hijack stream)
  save         Save one or more images to a tar archive
  load         Load an image from a tar archive
  help         Show this help

Notes:
  * Go-template --format is intentionally not implemented.
  * Attach/exec/run use HTTP hijack session mode (auto raw mode + SIGWINCH on a local TTY); --sig-proxy remains best-effort.

Run 'mana -f docker/docker-cli.lua COMMAND help' to list subcommands for a management command.
]])
end

----------------------------------------------------------------------
-- Core dispatcher
----------------------------------------------------------------------

local function dispatch(top, rest)
   rest = rest or {}

   if top == nil or top == "-h" or top == "--help" or top == "help" then
      usage()
      return
   end

   local handler = commands[top]
   if not handler then
      io.stderr:write("Unknown command: " .. tostring(top) .. "\n\n")
      usage()
      error("unknown command")
   end

   if type(handler) == "function" then
      handler(rest)
      return
   end

   if #rest == 0 then
      print_command_help(top)
      return
   end

   local sub = rest[1]
   if sub == "-h" or sub == "--help" then
      print_command_help(top)
      return
   end

   local subargs = slice(rest, 2)
   -- allow COMMAND SUBCOMMAND --help
   if has_flag(subargs, {"-h", "--help"}) then
      print_command_help(top)
      return
   end

   local subhandler = handler[sub]
   if not subhandler then
      io.stderr:write("Unknown subcommand: " .. top .. " " .. tostring(sub) .. "\n\n")
      print_command_help(top)
      error("unknown subcommand")
   end

   subhandler(subargs)
end

----------------------------------------------------------------------
-- Mana rules - one per top-level Docker command
----------------------------------------------------------------------

function build:container()
   dispatch("container", arg or {})
end

function build:image()
   dispatch("image", arg or {})
end

function build:network()
   dispatch("network", arg or {})
end

function build:volume()
   dispatch("volume", arg or {})
end

function build:system()
   dispatch("system", arg or {})
end

function build:builder()
   dispatch("builder", arg or {})
end

function build:ps()
   dispatch("ps", arg or {})
end

function build:images()
   dispatch("images", arg or {})
end

function build:version()
   dispatch("version", arg or {})
end

function build:info()
   dispatch("info", arg or {})
end

function build:run()
   dispatch("run", arg or {})
end

function build:build()
   dispatch("build", arg or {})
end

function build:context()
   dispatch("context", arg or {})
end

function build:manifest()
   dispatch("manifest", arg or {})
end

function build:login()
   dispatch("login", arg or {})
end

function build:logout()
   dispatch("logout", arg or {})
end

function build:commit()
   dispatch("commit", arg or {})
end

function build:export()
   dispatch("export", arg or {})
end

function build:port()
   dispatch("port", arg or {})
end

function build:cp()
   dispatch("cp", arg or {})
end

function build:attach()
   dispatch("attach", arg or {})
end

function build:save()
   dispatch("save", arg or {})
end

function build:load()
   dispatch("load", arg or {})
end

function build:help()
   usage()
end
