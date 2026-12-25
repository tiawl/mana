-- Emulates the Docker client CLI using mana.
--
-- Usage examples:
--
--   mana -t docker-cli.lua container ls
--   mana -t docker-cli.lua container ls --all
--   mana -t docker-cli.lua container inspect <id>
--   mana -t docker-cli.lua image ls
--   mana -t docker-cli.lua image pull nginx alpine
--   mana -t docker-cli.lua network ls
--   mana -t docker-cli.lua volume ls
--   mana -t docker-cli.lua system version
--   mana -t docker-cli.lua system info
--   mana -t docker-cli.lua system df
--   mana -t docker-cli.lua builder build ./context myimage:latest
--
--   # shortcuts
--   mana -t docker-cli.lua ps
--   mana -t docker-cli.lua images
--   mana -t docker-cli.lua version
--   mana -t docker-cli.lua info
--
-- The rule name is the top-level Docker command (container, image, ...).
-- Everything after it is treated as Docker CLI arguments / subcommands.
--
-- This is a proof-of-concept: only the most common management commands and a
-- subset of flags are implemented. Extend the dispatch tables to grow it.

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
--
-- Target shape (TTY - full model + ANSI redraw, header always on top):
--   [+] Building 1.2s (6/6) FINISHED                                          docker:default
--    => [internal] load build definition from Dockerfile                      0.0s
--    => => transferring dockerfile: 145B                                      0.0s
--    => [internal] load metadata for docker.io/library/alpine:3.22            1.0s
--    => CACHED [2/2] RUN ...                                                  0.0s
--    => exporting to image                                                    0.0s
--    => => writing image sha256:...                                           0.0s
--    => => naming to docker.io/library/base:latest
--
-- Non-TTY (pipe / CI): append-only ` => ` lines, summary printed at the end.
----------------------------------------------------------------------

-- TTY detection via mana.ffi + libc isatty(2).  Cached once.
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
   lines_drawn = 0, -- how many lines the last TTY paint occupied
   -- Ordered vertex list for stable rendering order
   vertices = {}, -- { key, name, cached, ms, done, statuses = { {id, ms, done}, ... } }
   by_key = {}, -- key -> vertex entry
   by_step = {}, -- step number -> vertex entry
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
   -- Fall back to the most recently started/finished vertex
   return build_ui.vertices[#build_ui.vertices]
end

local function render_lines()
   local out = {}
   local n = build_ui.vertex_done
   local total = math.max(build_ui.vertex_total, n)
   local secs = format_duration_ms(build_ui.total_ms)
   local state = build_ui.finished and "FINISHED" or "..."
   -- Header always first (official docker client style)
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
      -- Move cursor up over the previous block and clear downward, then redraw.
      if build_ui.lines_drawn > 0 then
         io.stderr:write(string.format("\27[%dA\27[J", build_ui.lines_drawn))
      end
      io.stderr:write(table.concat(lines, "\n") .. "\n")
      io.stderr:flush()
      build_ui.lines_drawn = #lines
   else
      -- Non-TTY: only emit lines that are newly completed (append-only).
      -- Track how many vertex/status lines we have already printed.
      -- (Header is deferred until finish_build_ui.)
   end
end

-- Append-only emission for non-TTY (print each finished line once).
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
         -- Warnings go below the progress block without breaking the TTY redraw.
         if build_ui.tty and build_ui.lines_drawn > 0 then
            -- leave the block as-is; write warning after it
         end
         io.stderr:write(" WARNING: " .. tostring(d.short or "") .. "\n")
         io.stderr:flush()
         if build_ui.tty then
            build_ui.lines_drawn = 0 -- force full redraw next time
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
      -- Suppress RUN logs in the default docker TTY view.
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

-- Finalise: mark FINISHED, paint once more (TTY) or print header (plain).
local function finish_build_ui(tag)
   if not build_ui.active then return end
   build_ui.finished = true

   -- Naming line under the export vertex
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
      paint() -- header now says FINISHED
   else
      -- Non-TTY: print the summary header after all step lines.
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
      -- also support --flag=value
      local prefix = long .. "="
      if a:sub(1, #prefix) == prefix then
         return a:sub(#prefix + 1)
      end
   end
   return nil
end

-- Copy a slice of a string array without using table.unpack
local function slice(args, from)
   local res = {}
   for i = from, #args do
      table.insert(res, args[i])
   end
   return res
end

-- Collect free positional arguments after the command/subcommand,
-- ignoring flags.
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
         -- crude list of flags that take a value
         if a == "-f" or a == "--filter" or a == "--format" or
            a == "-t" or a == "--timeout" or a == "--time" or
            a == "--signal" or a == "--name" or a == "-n" or
            a == "--tag" then
            skip_next = true
         end
      else
         table.insert(res, a)
      end
   end
   return res
end

----------------------------------------------------------------------
-- Command implementations (each returns a Task or creates tasks)
----------------------------------------------------------------------

local function cmd_container_ls(args)
   local opts = {
      all = has_flag(args, {"-a", "--all", "-aq"}),
      size = has_flag(args, {"-s", "--size"}),
   }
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
   -- For simplicity inspect the first one; real CLI accepts multiple
   local id = pos[1]
   local task = docker.container.inspect_task(id, has_flag(args, {"-s", "--size"}))
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or {}
      -- crude pretty-print; a real implementation would use a JSON encoder
      io.stdout:write("Inspect " .. id .. ":\n")
      -- mana already decoded JSON; we just dump a few interesting fields
      if data.Id then io.stdout:write("  Id:      " .. tostring(data.Id) .. "\n") end
      if data.Name then io.stdout:write("  Name:    " .. tostring(data.Name) .. "\n") end
      if data.State and data.State.Status then
         io.stdout:write("  Status:  " .. tostring(data.State.Status) .. "\n")
      end
      if data.Config and data.Config.Image then
         io.stdout:write("  Image:   " .. tostring(data.Config.Image) .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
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
   -- For demo we only remove the first; real CLI loops
   local id = pos[1]
   local task = docker.container.rm_task(id, force, volumes)
   local show = mana.build.add_custom_task(function()
      io.stdout:write(id .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_start(args)
   local pos = free_args(args)
   if #pos == 0 then error("container start requires a container") end
   local task = docker.container.start_task(pos[1])
   local show = mana.build.add_custom_task(function()
      io.stdout:write(pos[1] .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_container_stop(args)
   local pos = free_args(args)
   if #pos == 0 then error("container stop requires a container") end
   local t1 = get_flag_value(args, "--time", "")
   local t2 = get_flag_value(args, "-t", "")
   local timeout = tonumber(t1 or t2)
   local task = docker.container.stop_task(pos[1], timeout)
   local show = mana.build.add_custom_task(function()
      io.stdout:write(pos[1] .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Image commands
----------------------------------------------------------------------

local function cmd_image_ls(args)
   local opts = {
      all = has_flag(args, {"-a", "--all"}),
      digests = has_flag(args, {"--digests"}),
   }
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
   -- support name:tag syntax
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
   if #pos == 0 then error("image rm requires an image") end
   local force = has_flag(args, {"-f", "--force"})
   local task = docker.image.rm_task(pos[1], force)
   local show = mana.build.add_custom_task(function()
      io.stdout:write(pos[1] .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_image_inspect(args)
   local pos = free_args(args)
   if #pos == 0 then error("image inspect requires an image") end
   local task = docker.image.inspect_task(pos[1])
   local show = mana.build.add_custom_task(function()
      local data = (task.output and task.output[1]) or {}
      io.stdout:write("Inspect " .. pos[1] .. "\n")
      if data.Id then io.stdout:write("  Id: " .. tostring(data.Id) .. "\n") end
   end, nil)
   show:depends_on(task)
   return show
end

----------------------------------------------------------------------
-- Network / Volume / System / Builder
----------------------------------------------------------------------

local function cmd_network_ls(args)
   local task = docker.network.ls_task()
   local show = mana.build.add_custom_task(function()
      local nets = (task.output and task.output[1]) or {}
      io.stdout:write(string.format("%-20s %-15s %-10s %s\n", "NETWORK ID", "NAME", "DRIVER", "SCOPE"))
      for _, n in ipairs(nets) do
         local id = (n.Id or ""):sub(1, 12)
         io.stdout:write(string.format("%-20s %-15s %-10s %s\n",
            id, n.Name or "", n.Driver or "", n.Scope or ""))
      end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_volume_ls(args)
   local task = docker.volume.ls_task()
   local show = mana.build.add_custom_task(function()
      local vols = (task.output and task.output[1]) or {}
      -- Engine returns { Volumes = { ... }, Warnings = ... }
      local list = vols.Volumes or vols
      io.stdout:write(string.format("%-20s %s\n", "DRIVER", "VOLUME NAME"))
      for _, v in ipairs(list) do
         io.stdout:write(string.format("%-20s %s\n", v.Driver or "", v.Name or ""))
      end
   end, nil)
   show:depends_on(task)
   return show
end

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
      io.stdout:write(" Images:     " .. tostring(i.Images or 0) .. "\n")
      io.stdout:write(" Server:     " .. tostring(i.ServerVersion or "?") .. "\n")
      io.stdout:write(" OS:         " .. tostring(i.OperatingSystem or "?") .. "\n")
      io.stdout:write(" CPUs:       " .. tostring(i.NCPU or "?") .. "\n")
      io.stdout:write(" Memory:     " .. tostring(i.MemTotal or "?") .. "\n")
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_system_df(args)
   local task = docker.system.df_task(has_flag(args, {"-v", "--verbose"}))
   local show = mana.build.add_custom_task(function()
      local df = (task.output and task.output[1]) or {}
      io.stdout:write("Disk usage summary (raw JSON keys present):\n")
      if df.LayersSize then io.stdout:write("  LayersSize: " .. tostring(df.LayersSize) .. "\n") end
      if df.Images then io.stdout:write("  Images:     " .. tostring(#df.Images) .. " entries\n") end
      if df.Containers then io.stdout:write("  Containers: " .. tostring(#df.Containers) .. " entries\n") end
      if df.Volumes then io.stdout:write("  Volumes:    " .. tostring(#df.Volumes) .. " entries\n") end
   end, nil)
   show:depends_on(task)
   return show
end

local function cmd_builder_build(args)
   local pos = free_args(args)
   if #pos < 1 then
      error("builder build requires a context path")
   end
   local context = pos[1]
   local tag = get_flag_value(args, "--tag", "-t") or pos[2] or "image:latest"
   reset_build_ui(tag)
   local task = docker.builder.build_task(context, tag, nil)
   local show = mana.build.add_custom_task(function()
      -- Progress lines were streamed by report() during the build.
      -- Print the official-style summary footer and the image reference.
      finish_build_ui(tag)
      local image_id = build_ui.image_id
      if image_id and image_id ~= "" then
         io.stdout:write(image_id .. "\n")
      end
   end, nil)
   show:depends_on(task)
   return show
end



----------------------------------------------------------------------
-- Dispatch table
----------------------------------------------------------------------

-- Human-readable descriptions for each implemented subcommand (and aliases).
-- Used by the per-resource `help` subcommand.
local command_help = {
   container = {
      { "ls",      "List containers" },
      { "list",    "Alias for ls" },
      { "inspect", "Display detailed information on one or more containers" },
      { "create",  "Create a new container" },
      { "rm",      "Remove one or more containers" },
      { "remove",  "Alias for rm" },
      { "start",   "Start one or more stopped containers" },
      { "stop",    "Stop one or more running containers" },
      { "help",    "Show this help" },
   },
   image = {
      { "ls",      "List images" },
      { "list",    "Alias for ls" },
      { "pull",    "Download an image from a registry" },
      { "rm",      "Remove one or more images" },
      { "remove",  "Alias for rm" },
      { "inspect", "Display detailed information on one or more images" },
      { "help",    "Show this help" },
   },
   network = {
      { "ls",   "List networks" },
      { "list", "Alias for ls" },
      { "help", "Show this help" },
   },
   volume = {
      { "ls",   "List volumes" },
      { "list", "Alias for ls" },
      { "help", "Show this help" },
   },
   system = {
      { "version", "Show the Docker version information" },
      { "info",    "Display system-wide information" },
      { "df",      "Show docker disk usage" },
      { "help",    "Show this help" },
   },
   builder = {
      { "build", "Build an image from a Dockerfile" },
      { "help",  "Show this help" },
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
      io.stderr:write(string.format("  %-12s %s\n", e[1], e[2]))
   end
   io.stderr:write("\nRun 'mana -t docker-cli.lua " .. top .. " COMMAND --help' for more information on a command.\n")
end

-- Shared help handlers (one per resource); attached into the dispatch tables below.
local function make_help_handler(top)
   return function(_args)
      print_command_help(top)
   end
end

local commands = {
   container = {
      ls      = cmd_container_ls,
      list    = cmd_container_ls,          -- alias
      inspect = cmd_container_inspect,
      create  = cmd_container_create,
      rm      = cmd_container_rm,
      remove  = cmd_container_rm,
      start   = cmd_container_start,
      stop    = cmd_container_stop,
      help    = make_help_handler("container"),
      -- add kill, restart, logs, ... as needed
   },
   image = {
      ls      = cmd_image_ls,
      list    = cmd_image_ls,
      pull    = cmd_image_pull,
      rm      = cmd_image_rm,
      remove  = cmd_image_rm,
      inspect = cmd_image_inspect,
      help    = make_help_handler("image"),
   },
   network = {
      ls      = cmd_network_ls,
      list    = cmd_network_ls,
      help    = make_help_handler("network"),
      -- create, rm, inspect, connect, disconnect can be added the same way
   },
   volume = {
      ls      = cmd_volume_ls,
      list    = cmd_volume_ls,
      help    = make_help_handler("volume"),
   },
   system = {
      version = cmd_system_version,
      info    = cmd_system_info,
      df      = cmd_system_df,
      help    = make_help_handler("system"),
   },
   builder = {
      build   = cmd_builder_build,
      help    = make_help_handler("builder"),
   },
   -- top-level shortcuts that real docker also supports
   ps      = function(args) return cmd_container_ls(args) end,
   images  = function(args) return cmd_image_ls(args) end,
   version = function(args) return cmd_system_version(args) end,
   info    = function(args) return cmd_system_info(args) end,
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

-- Dispatch a top-level command + remaining args (subcommand / flags / positionals).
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
      -- top-level shortcut (ps, images, ...)
      handler(rest)
      return
   end

   -- resource + subcommand
   if #rest == 0 then
      -- No subcommand: show per-command help (same as `COMMAND help`)
      print_command_help(top)
      return
   end

   local sub = rest[1]
   if sub == "-h" or sub == "--help" then
      print_command_help(top)
      return
   end

   local subargs = slice(rest, 2)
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
--
--   mana -t docker-cli.lua container ls --all
--   mana -t docker-cli.lua image pull nginx
--   mana -t docker-cli.lua system version
--   mana -t docker-cli.lua ps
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

-- Optional help rule
function build:help()
   usage()
end
