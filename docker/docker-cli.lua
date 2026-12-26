-- Emulates the Docker client CLI using mana.
--
-- Usage examples:
--
--   mana -t docker-cli.lua container ls
--   mana -t docker-cli.lua container ls --all
--   mana -t docker-cli.lua container inspect <id> [id...]
--   mana -t docker-cli.lua container kill <id> [id...]
--   mana -t docker-cli.lua container logs <id>
--   mana -t docker-cli.lua image ls
--   mana -t docker-cli.lua image pull nginx:alpine
--   mana -t docker-cli.lua image tag src repo:tag
--   mana -t docker-cli.lua network create mynet
--   mana -t docker-cli.lua volume create myvol
--   mana -t docker-cli.lua system version
--   mana -t docker-cli.lua system prune
--   mana -t docker-cli.lua builder build ./context -t myimage:latest
--   mana -t docker-cli.lua run --name myctr -d nginx:alpine
--
--   # shortcuts
--   mana -t docker-cli.lua ps
--   mana -t docker-cli.lua images
--   mana -t docker-cli.lua version
--   mana -t docker-cli.lua info
--   mana -t docker-cli.lua build ./context -t myimage:latest
--
-- The rule name is the top-level Docker command (container, image, ...).
-- Everything after it is treated as Docker CLI arguments / subcommands.
--
-- Proof-of-concept: common management commands with multi-ID support and a
-- practical subset of flags. Extend the dispatch tables to grow it further.

package.path = table.concat({
   "./?.lua",
   "./?/init.lua",
   "./docker/?.lua",
   "./docker/?/init.lua",
}, ";") .. ";" .. package.path

local docker = require("docker")

----------------------------------------------------------------------
-- BuildKit progress via mana's report callback
--
-- mana reports structured BuildKit events at level "note" (see DOC.md).
-- This callback formats them like the official `docker builder build`
-- progress UI and suppresses the default ZON printer (return 1).
----------------------------------------------------------------------

local _stderr_is_tty = nil
local function stderr_is_tty()
   if _stderr_is_tty ~= nil then return _stderr_is_tty end
   local ok, result = pcall(function()
      mana.ffi.namespace("libc")
      mana.ffi.cdef("libc", [[ int isatty(int fd); ]])
      pcall(mana.ffi.bind, "libc")
      local int_t = mana.ffi.ctype("libc", "int")
      local fd = mana.ffi.int_cast(int_t, 2) -- STDERR_FILENO
      local r = mana.ffi.call(mana.ffi.C.libc.isatty, fd)
      return mana.ffi.number_from_int(r) ~= 0
   end)
   _stderr_is_tty = ok and result or false
   return _stderr_is_tty
end

local build_ui = {
   active = false,
   tty = false,
   lines_drawn = 0,
   vertices = {},
   by_key = {},
   by_step = {},
   total_ms = 0,
   vertex_done = 0,
   vertex_total = 0,
   image_id = nil,
   tag = nil,
   finished = false,
}

local function reset_build_ui(tag)
   build_ui.active = true
   build_ui.tty = stderr_is_tty()
   build_ui.lines_drawn = 0
   build_ui.vertices = {}
   build_ui.by_key = {}
   build_ui.by_step = {}
   build_ui.total_ms = 0
   build_ui.vertex_done = 0
   build_ui.vertex_total = 0
   build_ui.image_id = nil
   build_ui.tag = tag
   build_ui.finished = false
end

local function format_duration_ms(ms)
   if ms == nil then return "0.0s" end
   local n = tonumber(ms)
   if not n then return "0.0s" end
   if n < 0 then n = 0 end
   return string.format("%.1fs", n / 1000)
end

local function progress_line(prefix, text, duration)
   local left = prefix .. text
   local dur = duration or ""
   local width = 100
   if #left + 1 + #dur < width then
      return left .. string.rep(" ", width - #left - #dur) .. dur
   end
   return left .. " " .. dur
end

local function normalize_ref(tag)
   if not tag or tag == "" then return nil end
   local ref = tag
   if not ref:find(":", 1, true) then
      ref = ref .. ":latest"
   end
   if not ref:find("/", 1, true) then
      ref = "docker.io/library/" .. ref
   end
   return ref
end

local function ensure_vertex(key, name, step)
   local v = build_ui.by_key[key]
   if v then
      if name and name ~= "" then v.name = name end
      if step then
         v.step = step
         build_ui.by_step[step] = v
         if step > build_ui.vertex_total then build_ui.vertex_total = step end
      end
      return v
   end
   v = {
      key = key,
      name = name or key,
      step = step,
      cached = false,
      ms = 0,
      done = false,
      statuses = {},
      status_by_id = {},
   }
   build_ui.vertices[#build_ui.vertices + 1] = v
   build_ui.by_key[key] = v
   if step then
      build_ui.by_step[step] = v
      if step > build_ui.vertex_total then build_ui.vertex_total = step end
   end
   return v
end

local function find_vertex_for_status(d)
   if d.vertex and build_ui.by_key[d.vertex] then
      return build_ui.by_key[d.vertex]
   end
   local step = tonumber(d.step)
   if step and build_ui.by_step[step] then
      return build_ui.by_step[step]
   end
   return build_ui.vertices[#build_ui.vertices]
end

local function render_lines()
   local out = {}
   local n = build_ui.vertex_done
   local total = math.max(build_ui.vertex_total, n)
   local secs = format_duration_ms(build_ui.total_ms)
   local state = build_ui.finished and "FINISHED" or "..."
   local header = string.format(
      "[+] Building %s (%d/%d) %s",
      secs, n, total, state
   )
   local pad = math.max(2, 72 - #header)
   out[#out + 1] = header .. string.rep(" ", pad) .. "docker:default"

   for _, v in ipairs(build_ui.vertices) do
      local label = (v.cached and "CACHED " or "") .. (v.name or "")
      local dur = v.done and format_duration_ms(v.ms) or ""
      out[#out + 1] = progress_line(" => ", label, dur)
      for _, s in ipairs(v.statuses) do
         local sdur = s.done and format_duration_ms(s.ms) or ""
         out[#out + 1] = progress_line(" => => ", s.id or "", sdur)
      end
   end
   return out
end

local function paint()
   if not build_ui.active then return end
   local lines = render_lines()

   if build_ui.tty then
      if build_ui.lines_drawn > 0 then
         io.stderr:write(string.format("\27[%dA\27[J", build_ui.lines_drawn))
      end
      io.stderr:write(table.concat(lines, "\n") .. "\n")
      io.stderr:flush()
      build_ui.lines_drawn = #lines
   end
end

local function emit_plain_vertex(v)
   if build_ui.tty then return end
   local label = (v.cached and "CACHED " or "") .. (v.name or "")
   io.stderr:write(progress_line(" => ", label, format_duration_ms(v.ms)) .. "\n")
   io.stderr:flush()
end

local function emit_plain_status(s)
   if build_ui.tty then return end
   io.stderr:write(progress_line(" => => ", s.id or "", format_duration_ms(s.ms)) .. "\n")
   io.stderr:flush()
end

function report(rec)
   if not rec then return 0 end
   if not build_ui.active then return 0 end

   local d = rec.details
   if type(d) ~= "table" then
      return 0
   end

   if rec.level == "warning" then
      if d.kind == "warning" or d.short then
         io.stderr:write(" WARNING: " .. tostring(d.short or "") .. "\n")
         io.stderr:flush()
         if build_ui.tty then
            build_ui.lines_drawn = 0
         end
         return 1
      end
      return 0
   end

   if rec.level ~= "note" then
      return 0
   end

   local kind = d.kind
   if not kind then return 0 end

   if kind == "vertex" then
      local key = d.digest or d.name or tostring(d.step or "?")
      local v = ensure_vertex(key, d.name, tonumber(d.step))
      if d.phase == "start" then
         if d.cached == true then v.cached = true end
         paint()
      elseif d.phase == "done" then
         v.done = true
         v.cached = (d.cached == true) or v.cached
         v.ms = tonumber(d.duration_ms) or v.ms or 0
         if d.name and d.name ~= "" then v.name = d.name end
         build_ui.total_ms = build_ui.total_ms + (tonumber(d.duration_ms) or 0)
         build_ui.vertex_done = build_ui.vertex_done + 1
         emit_plain_vertex(v)
         paint()
      end
      return 1

   elseif kind == "status" then
      local v = find_vertex_for_status(d)
      if not v then return 1 end
      local id = d.id or ""
      local s = v.status_by_id[id]
      if not s then
         s = { id = id, ms = 0, done = false }
         v.statuses[#v.statuses + 1] = s
         v.status_by_id[id] = s
      end
      if d.phase == "start" then
         paint()
      elseif d.phase == "done" then
         s.done = true
         s.ms = tonumber(d.duration_ms) or 0
         emit_plain_status(s)
         paint()
      end
      return 1

   elseif kind == "log" then
      return 1

   elseif kind == "image_id" then
      local id = d.id or ""
      build_ui.image_id = id
      local v = find_vertex_for_status(d) or build_ui.vertices[#build_ui.vertices]
      if v then
         local sid = "writing image " .. id
         if not v.status_by_id[sid] then
            local s = { id = sid, ms = 0, done = true }
            v.statuses[#v.statuses + 1] = s
            v.status_by_id[sid] = s
            emit_plain_status(s)
         end
      end
      paint()
      return 1
   end

   return 0
end

local function finish_build_ui(tag)
   if not build_ui.active then return end
   build_ui.finished = true

   local ref = normalize_ref(tag or build_ui.tag)
   if ref then
      local v = build_ui.vertices[#build_ui.vertices]
      if v then
         local sid = "naming to " .. ref
         if not v.status_by_id[sid] then
            local s = { id = sid, ms = 0, done = true }
            v.statuses[#v.statuses + 1] = s
            v.status_by_id[sid] = s
            emit_plain_status(s)
         end
      end
   end

   if build_ui.tty then
      paint()
   else
      local n = build_ui.vertex_done
      local total = math.max(build_ui.vertex_total, n)
      local secs = format_duration_ms(build_ui.total_ms)
      local header = string.format(
         "[+] Building %s (%d/%d) FINISHED",
         secs, n, total
      )
      local pad = math.max(2, 72 - #header)
      io.stderr:write(header .. string.rep(" ", pad) .. "docker:default\n")
      io.stderr:flush()
   end
   build_ui.active = false
end


----------------------------------------------------------------------
-- Tiny argument parser
----------------------------------------------------------------------

local function has_flag(args, wanted)
   for _, a in ipairs(args) do
      for _, w in ipairs(wanted) do
         if a == w then
            return true
         end
      end
   end
   return false
end

local function get_flag_value(args, long, short)
   for i, a in ipairs(args) do
      if a == long or (short ~= "" and a == short) then
         return args[i + 1]
      end
      local prefix = long .. "="
      if a:sub(1, #prefix) == prefix then
         return a:sub(#prefix + 1)
      end
      if short ~= "" then
         local sp = short .. "="
         if a:sub(1, #sp) == sp then
            return a:sub(#sp + 1)
         end
      end
   end
   return nil
end

local function get_all_flag_values(args, long, short)
   local values = {}
   local i = 1
   while i <= #args do
      local a = args[i]
      if a == long or (short ~= "" and a == short) then
         if args[i + 1] then
            values[#values + 1] = args[i + 1]
            i = i + 2
         else
            i = i + 1
         end
      else
         local prefix = long .. "="
         if a:sub(1, #prefix) == prefix then
            values[#values + 1] = a:sub(#prefix + 1)
            i = i + 1
         else
            i = i + 1
         end
      end
   end
   return values
end

local function slice(args, from)
   local res = {}
   for i = from, #args do
      table.insert(res, args[i])
   end
   return res
end

-- Flags that take a following value (used by free_args).
local VALUE_FLAGS = {
   ["-f"] = true, ["--filter"] = true, ["--format"] = true,
   ["-t"] = true, ["--timeout"] = true, ["--time"] = true,
   ["--signal"] = true, ["--name"] = true, ["-n"] = true,
   ["--tag"] = true, ["--file"] = true, ["--target"] = true,
   ["--network"] = true, ["--build-arg"] = true, ["-e"] = true,
   ["--env"] = true, ["-p"] = true, ["--publish"] = true,
   ["-v"] = true, ["--volume"] = true, ["--entrypoint"] = true,
   ["-w"] = true, ["--workdir"] = true, ["-u"] = true, ["--user"] = true,
   ["--label"] = true, ["-l"] = true, ["--driver"] = true,
   ["--opt"] = true, ["--ip"] = true, ["--alias"] = true,
   ["--tail"] = true, ["--since"] = true, ["--until"] = true,
   ["--repo"] = true, ["--message"] = true, ["-m"] = true,
   ["--condition"] = true, ["--ps-args"] = true,
}

local function free_args(args)
   local res = {}
   local skip_next = false
   for i, a in ipairs(args) do
      if skip_next then
         skip_next = false
      elseif a == "--" then
         for j = i + 1, #args do
            table.insert(res, args[j])
         end
         break
      elseif a:sub(1, 1) == "-" then
         if VALUE_FLAGS[a] then
            skip_next = true
         elseif not a:find("=", 1, true) then
            -- bare flag
         end
      else
         table.insert(res, a)
      end
   end
   return res
end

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
   local as_json = has_flag(args, {"--format"}) and (get_flag_value(args, "--format", "") == "json")
   return chain_for_each(pos, function(id)
      return docker.container.inspect_task(id, size)
   end, function(id, task)
      local data = (task.output and task.output[1]) or {}
      if as_json then
         io.stdout:write(docker.format.json_like(data) .. "\n")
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
   local body = {
      Image = image,
      Cmd = cmd,
   }
   local entrypoint = get_flag_value(args, "--entrypoint", "")
   if entrypoint then body.Entrypoint = { entrypoint } end
   local workdir = get_flag_value(args, "--workdir", "-w")
   if workdir then body.WorkingDir = workdir end
   local user = get_flag_value(args, "--user", "-u")
   if user then body.User = user end
   local envs = get_all_flag_values(args, "--env", "-e")
   if #envs > 0 then body.Env = envs end
   local labels = get_all_flag_values(args, "--label", "-l")
   if #labels > 0 then
      body.Labels = {}
      for _, l in ipairs(labels) do
         local eq = l:find("=")
         if eq then
            body.Labels[l:sub(1, eq - 1)] = l:sub(eq + 1)
         else
            body.Labels[l] = ""
         end
      end
   end
   if has_flag(args, {"-i", "--interactive"}) then
      body.OpenStdin = true
      body.AttachStdin = true
   end
   if has_flag(args, {"-t", "--tty"}) then
      body.Tty = true
   end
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
   local t1 = get_flag_value(args, "--time", "")
   local t2 = get_flag_value(args, "-t", "")
   local timeout = tonumber(t1 or t2)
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
   local t1 = get_flag_value(args, "--time", "")
   local t2 = get_flag_value(args, "-t", "")
   local timeout = tonumber(t1 or t2)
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

-- docker run ~ create + start (detached-oriented POC)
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
   local body = {
      Image = image,
      Cmd = cmd,
   }
   local entrypoint = get_flag_value(args, "--entrypoint", "")
   if entrypoint then body.Entrypoint = { entrypoint } end
   local workdir = get_flag_value(args, "--workdir", "-w")
   if workdir then body.WorkingDir = workdir end
   local user = get_flag_value(args, "--user", "-u")
   if user then body.User = user end
   local envs = get_all_flag_values(args, "--env", "-e")
   if #envs > 0 then body.Env = envs end
   local labels = get_all_flag_values(args, "--label", "-l")
   if #labels > 0 then
      body.Labels = {}
      for _, l in ipairs(labels) do
         local eq = l:find("=")
         if eq then
            body.Labels[l:sub(1, eq - 1)] = l:sub(eq + 1)
         else
            body.Labels[l] = ""
         end
      end
   end
   if has_flag(args, {"-i", "--interactive"}) then
      body.OpenStdin = true
      body.AttachStdin = true
   end
   if has_flag(args, {"-t", "--tty"}) then
      body.Tty = true
   end
   -- HostConfig-ish bits we can pass through the create body
   local host = {}
   local publishes = get_all_flag_values(args, "--publish", "-p")
   if #publishes > 0 then
      host.PortBindings = {}
      body.ExposedPorts = body.ExposedPorts or {}
      for _, p in ipairs(publishes) do
         -- hostPort:containerPort[/proto]
         local host_port, cont = p:match("^(%d+):(.+)$")
         if not host_port then
            cont = p
            host_port = nil
         end
         local cont_port, proto = cont:match("^(%d+)/(%w+)$")
         if not cont_port then
            cont_port = cont:match("^(%d+)$") or cont
            proto = "tcp"
         end
         local key = cont_port .. "/" .. proto
         body.ExposedPorts[key] = {}
         if host_port then
            host.PortBindings[key] = { { HostPort = host_port } }
         end
      end
   end
   local volumes = get_all_flag_values(args, "--volume", "-v")
   if #volumes > 0 then
      host.Binds = volumes
   end
   local network = get_flag_value(args, "--network", "")
   if network then
      host.NetworkMode = network
   end
   if next(host) then
      body.HostConfig = host
   end

   local detach = has_flag(args, {"-d", "--detach"})
   local create = docker.container.create_task(name, body)
   local start = mana.build.add_custom_task(function()
      local id = create.output[1].Id
      mana.run.call_docker_rest(
         require("docker._version").API_VERSION,
         "/containers/" .. id .. "/start",
         "POST",
         JSON_EMPTY_OBJECT
      )
      io.stdout:write(id .. "\n")
      if not detach then
         -- POC: detached start only; attach/stream is not implemented.
         io.stderr:write("note: mana-docker-cli run always detaches; use container logs to follow output\n")
      end
   end, nil)
   start:depends_on(create)
   return start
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
   local as_json = has_flag(args, {"--format"}) and (get_flag_value(args, "--format", "") == "json")
   return chain_for_each(pos, function(name)
      return docker.image.inspect_task(name)
   end, function(name, task)
      local data = (task.output and task.output[1]) or {}
      if as_json then
         io.stdout:write(docker.format.json_like(data) .. "\n")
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

local function cmd_image_prune(args)
   local opts = {}
   if has_flag(args, {"-a", "--all"}) then
      opts.filters = { dangling = { "false" } }
   end
   local task = docker.image.prune_task(opts)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      local space = res.SpaceReclaimed or 0
      io.stdout:write("Deleted Images:\n")
      if res.ImagesDeleted then
         for _, d in ipairs(res.ImagesDeleted) do
            if d.Deleted then
               io.stdout:write("deleted: " .. tostring(d.Deleted) .. "\n")
            elseif d.Untagged then
               io.stdout:write("untagged: " .. tostring(d.Untagged) .. "\n")
            end
         end
      end
      io.stdout:write("Total reclaimed space: " .. tostring(space) .. "B\n")
   end, nil)
   show:depends_on(task)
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
   if #pos == 0 then error("network create requires a name") end
   local body = {
      Name = pos[1],
      Driver = get_flag_value(args, "--driver", "-d") or "bridge",
      CheckDuplicate = true,
   }
   if has_flag(args, {"--internal"}) then body.Internal = true end
   if has_flag(args, {"--attachable"}) then body.Attachable = true end
   if has_flag(args, {"--ipv6"}) then body.EnableIPv6 = true end
   local labels = get_all_flag_values(args, "--label", "-l")
   if #labels > 0 then
      body.Labels = {}
      for _, l in ipairs(labels) do
         local eq = l:find("=")
         if eq then
            body.Labels[l:sub(1, eq - 1)] = l:sub(eq + 1)
         else
            body.Labels[l] = ""
         end
      end
   end
   local opts = get_all_flag_values(args, "--opt", "-o")
   if #opts > 0 then
      body.Options = {}
      for _, o in ipairs(opts) do
         local eq = o:find("=")
         if eq then
            body.Options[o:sub(1, eq - 1)] = o:sub(eq + 1)
         end
      end
   end
   local task = docker.network.create_task(body)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write((res.Id or pos[1]) .. "\n")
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
   local task = docker.network.prune_task()
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      if res.NetworksDeleted then
         for _, id in ipairs(res.NetworksDeleted) do
            io.stdout:write(tostring(id) .. "\n")
         end
      end
   end, nil)
   show:depends_on(task)
   return show
end


----------------------------------------------------------------------
-- Volume commands
----------------------------------------------------------------------

local function cmd_volume_ls(args)
   local opts = {}
   local filter = get_flag_value(args, "--filter", "-f")
   if filter then
      local eq = filter:find("=")
      if eq then
         opts.filters = { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
      end
   end
   local task = docker.volume.ls_task(opts)
   local show = mana.build.add_custom_task(function()
      local vols = (task.output and task.output[1]) or {}
      if has_flag(args, {"-q", "--quiet"}) then
         local list = vols.Volumes or vols
         for _, v in ipairs(list or {}) do
            io.stdout:write((v.Name or "") .. "\n")
         end
      else
         io.stdout:write(docker.format.volumes(vols) .. "\n")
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
   local name = pos[1] or get_flag_value(args, "--name", "")
   local body = {
      Name = name,
      Driver = get_flag_value(args, "--driver", "-d") or "local",
   }
   local labels = get_all_flag_values(args, "--label", "-l")
   if #labels > 0 then
      body.Labels = {}
      for _, l in ipairs(labels) do
         local eq = l:find("=")
         if eq then
            body.Labels[l:sub(1, eq - 1)] = l:sub(eq + 1)
         else
            body.Labels[l] = ""
         end
      end
   end
   local opts = get_all_flag_values(args, "--opt", "-o")
   if #opts > 0 then
      body.DriverOpts = {}
      for _, o in ipairs(opts) do
         local eq = o:find("=")
         if eq then
            body.DriverOpts[o:sub(1, eq - 1)] = o:sub(eq + 1)
         end
      end
   end
   local task = docker.volume.create_task(body)
   local show = mana.build.add_custom_task(function()
      local res = (task.output and task.output[1]) or {}
      io.stdout:write((res.Name or name or "") .. "\n")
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
   local task = docker.system.df_task(has_flag(args, {"-v", "--verbose"}))
   local show = mana.build.add_custom_task(function()
      local df = (task.output and task.output[1]) or {}
      io.stdout:write("TYPE            TOTAL     ACTIVE    SIZE      RECLAIMABLE\n")
      local function row(kind, total, active, size, reclaim)
         io.stdout:write(string.format("%-16s%-10s%-10s%-10s%s\n",
            kind,
            tostring(total or 0),
            tostring(active or 0),
            tostring(size or 0),
            tostring(reclaim or 0)))
      end
      if df.Images then
         local active = 0
         for _, img in ipairs(df.Images) do
            if (img.Containers or 0) > 0 then active = active + 1 end
         end
         row("Images", #df.Images, active, df.LayersSize, nil)
      end
      if df.Containers then
         local active = 0
         for _, c in ipairs(df.Containers) do
            if c.State == "running" then active = active + 1 end
         end
         row("Containers", #df.Containers, active, nil, nil)
      end
      if df.Volumes then
         row("Local Volumes", #df.Volumes, nil, nil, nil)
      end
      if df.BuildCache then
         row("Build Cache", #df.BuildCache, nil, nil, nil)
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
   local extra = {}
   local dockerfile = get_flag_value(args, "--file", "-f")
   if dockerfile then extra.dockerfile = dockerfile end
   local target = get_flag_value(args, "--target", "")
   if target then extra.target = target end
   local network = get_flag_value(args, "--network", "")
   if network then extra.networkmode = network end
   if has_flag(args, {"--no-cache"}) then extra.nocache = true end
   if has_flag(args, {"--pull"}) then extra.pull = true end
   local build_args = get_all_flag_values(args, "--build-arg", "")
   if #build_args > 0 then
      extra.buildargs = {}
      for _, ba in ipairs(build_args) do
         local eq = ba:find("=")
         if eq then
            extra.buildargs[ba:sub(1, eq - 1)] = ba:sub(eq + 1)
         end
      end
   end
   local labels = get_all_flag_values(args, "--label", "")
   if #labels > 0 then
      extra.labels = {}
      for _, l in ipairs(labels) do
         local eq = l:find("=")
         if eq then
            extra.labels[l:sub(1, eq - 1)] = l:sub(eq + 1)
         end
      end
   end
   -- Extra tags: tag the primary result after build if multiple -t given
   reset_build_ui(tag)
   local task = docker.builder.build_task(context, tag, extra)
   local show = mana.build.add_custom_task(function()
      finish_build_ui(tag)
      local image_id = build_ui.image_id
      if image_id and image_id ~= "" then
         io.stdout:write(image_id .. "\n")
         -- apply additional tags
         for i = 2, #tags do
            local t = tags[i]
            local repo, ttag = t, "latest"
            local colon = t:find(":")
            if colon then
               repo = t:sub(1, colon - 1)
               ttag = t:sub(colon + 1)
            end
            pcall(function()
               mana.run.call_docker_rest(
                  require("docker._version").API_VERSION,
                  "/images/" .. image_id .. "/tag" .. require("docker._request").query({
                     repo = repo,
                     tag = ttag,
                  }),
                  "POST",
                  JSON_EMPTY_OBJECT
               )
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
      { "help",     "Show this help" },
   },
   image = {
      { "ls",       "List images" },
      { "list",     "Alias for ls" },
      { "pull",     "Download an image from a registry" },
      { "rm",       "Remove one or more images" },
      { "remove",   "Alias for rm" },
      { "inspect",  "Display detailed information on one or more images" },
      { "history",  "Show the history of an image" },
      { "tag",      "Create a tag TARGET_IMAGE that refers to SOURCE_IMAGE" },
      { "prune",    "Remove unused images" },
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
}

local function print_command_help(top)
   local entries = command_help[top]
   if not entries then
      io.stderr:write("No help available for '" .. tostring(top) .. "'\n")
      return
   end
   io.stderr:write("Usage: mana -t docker-cli.lua " .. top .. " COMMAND\n\n")
   io.stderr:write("Commands:\n")
   for _, e in ipairs(entries) do
      io.stderr:write(string.format("  %-14s %s\n", e[1], e[2]))
   end
   io.stderr:write("\nRun 'mana -t docker-cli.lua " .. top .. " COMMAND --help' for more information on a command.\n")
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
      help    = make_help_handler("container"),
   },
   image = {
      ls      = cmd_image_ls,
      list    = cmd_image_ls,
      pull    = cmd_image_pull,
      rm      = cmd_image_rm,
      remove  = cmd_image_rm,
      inspect = cmd_image_inspect,
      history = cmd_image_history,
      tag     = cmd_image_tag,
      prune   = cmd_image_prune,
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
}

local function usage()
   io.stderr:write([[
mana-docker-cli - Emulates the Docker client CLI using mana.

Usage:
  mana -t docker-cli.lua COMMAND [SUBCOMMAND] [OPTIONS] [ARGS...]

Management Commands:
  container    Manage containers
  image        Manage images
  network      Manage networks
  volume       Manage volumes
  system       Manage Docker
  builder      Manage builds

Commands:
  run          Create and start a container (detached)
  build        Build an image from a Dockerfile
  ps           List containers
  images       List images
  version      Show the Docker version information
  info         Display system-wide information
  help         Show this help

Run 'mana -t docker-cli.lua COMMAND help' to list subcommands for a management command.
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

function build:help()
   usage()
end
