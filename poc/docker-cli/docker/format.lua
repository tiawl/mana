-- Optional pretty-printers that turn raw Engine JSON into
-- human-readable tables similar to the official CLI.
-- These are pure functions; they never talk to the daemon.

local Format = {}

-- Very small helper to pad a string
local function pad(s, width)
   s = tostring(s or "")
   if #s >= width then
      return s
   end
   return s .. string.rep(" ", width - #s)
end

--- Format the result of Container.ls / Image.ls etc. as a simple table.
-- This is intentionally minimal; users can replace it with their own
-- formatting logic or a proper table library.
function Format.table(headers, rows)
   local widths = {}
   for i, h in ipairs(headers) do
      widths[i] = #h
   end
   for _, row in ipairs(rows) do
      for i, cell in ipairs(row) do
         local len = #tostring(cell or "")
         if len > (widths[i] or 0) then
            widths[i] = len
         end
      end
   end

   local lines = {}
   local header_line = {}
   for i, h in ipairs(headers) do
      table.insert(header_line, pad(h, widths[i] + 2))
   end
   table.insert(lines, table.concat(header_line))

   for _, row in ipairs(rows) do
      local cells = {}
      for i, cell in ipairs(row) do
         table.insert(cells, pad(tostring(cell or ""), widths[i] + 2))
      end
      table.insert(lines, table.concat(cells))
   end
   return table.concat(lines, "\n")
end

--- Convenience: turn a container list response into a ps-like string.
-- Expects the raw JSON array that Engine returns for /containers/json.
function Format.containers(containers)
   local headers = {"CONTAINER ID", "IMAGE", "COMMAND", "CREATED", "STATUS", "PORTS", "NAMES"}
   local rows = {}
   for _, c in ipairs(containers or {}) do
      local id = (c.Id or ""):sub(1, 12)
      local image = c.Image or ""
      local cmd = ""
      if c.Command then
         cmd = tostring(c.Command)
         if #cmd > 20 then cmd = cmd:sub(1, 17) .. "..." end
      end
      local created = tostring(c.Created or "")
      local status = c.Status or ""
      local ports = ""
      if c.Ports then
         local p = {}
         for _, port in ipairs(c.Ports) do
            if port.PublicPort and port.PublicPort ~= 0 then
               table.insert(p, tostring(port.PublicPort) .. "->" .. tostring(port.PrivatePort or ""))
            elseif port.PrivatePort then
               table.insert(p, tostring(port.PrivatePort) .. "/" .. tostring(port.Type or "tcp"))
            end
         end
         ports = table.concat(p, ", ")
      end
      local names = ""
      if c.Names then
         names = table.concat(c.Names, ", "):gsub("^/", "")
      end
      table.insert(rows, {id, image, cmd, created, status, ports, names})
   end
   return Format.table(headers, rows)
end

--- Convenience for image list
function Format.images(images)
   local headers = {"REPOSITORY", "TAG", "IMAGE ID", "CREATED", "SIZE"}
   local rows = {}
   for _, img in ipairs(images or {}) do
      local repo, tag = "<none>", "<none>"
      if img.RepoTags and #img.RepoTags > 0 then
         local rt = img.RepoTags[1]
         local colon = rt:find(":")
         if colon then
            repo = rt:sub(1, colon - 1)
            tag  = rt:sub(colon + 1)
         else
            repo = rt
         end
      end
      local id = (img.Id or ""):gsub("^sha256:", ""):sub(1, 12)
      local created = tostring(img.Created or "")
      local size = tostring(img.Size or 0)
      table.insert(rows, {repo, tag, id, created, size})
   end
   return Format.table(headers, rows)
end

--- Network list (docker network ls)
function Format.networks(nets)
   local headers = {"NETWORK ID", "NAME", "DRIVER", "SCOPE"}
   local rows = {}
   for _, n in ipairs(nets or {}) do
      local id = (n.Id or ""):sub(1, 12)
      table.insert(rows, {id, n.Name or "", n.Driver or "", n.Scope or ""})
   end
   return Format.table(headers, rows)
end

--- Volume list (docker volume ls)
-- Engine returns { Volumes = { ... }, Warnings = ... } or a bare array.
-- mana may also wrap the payload as a 1-element array of that object.
function Format.volumes(vols)
   local list = vols
   if type(vols) == "table" then
      -- Unwrap a single-element wrapper: { { Volumes = {...} } } or { { Name=... } }
      if #vols == 1 and type(vols[1]) == "table" then
         local inner = vols[1]
         if inner.Volumes ~= nil or inner.Name or inner.Driver then
            vols = inner
            list = inner
         end
      end
      if type(vols) == "table" and vols.Volumes ~= nil then
         list = vols.Volumes
      end
   end
   if type(list) ~= "table" then
      list = {}
   end
   -- Volumes may be null in JSON -> Lua nil already handled; also tolerate map-like tables
   local headers = {"DRIVER", "VOLUME NAME"}
   local rows = {}
   local n = #list
   if n > 0 then
      for _, v in ipairs(list) do
         if type(v) == "table" then
            table.insert(rows, {v.Driver or "", v.Name or ""})
         end
      end
   else
      for _, v in pairs(list) do
         if type(v) == "table" and (v.Name or v.Driver) then
            table.insert(rows, {v.Driver or "", v.Name or ""})
         end
      end
   end
   return Format.table(headers, rows)
end

--- Image history (docker image history)
function Format.history(layers)
   local headers = {"IMAGE", "CREATED", "CREATED BY", "SIZE", "COMMENT"}
   local rows = {}
   for _, h in ipairs(layers or {}) do
      local id = (h.Id or ""):gsub("^sha256:", ""):sub(1, 12)
      local created = tostring(h.Created or "")
      local by = tostring(h.CreatedBy or "")
      if #by > 45 then by = by:sub(1, 42) .. "..." end
      local size = tostring(h.Size or 0)
      local comment = tostring(h.Comment or "")
      table.insert(rows, {id, created, by, size, comment})
   end
   return Format.table(headers, rows)
end

--- Crude pretty-print of an inspect payload (subset of interesting fields).
function Format.inspect_summary(kind, id, data)
   local lines = {"Inspect " .. tostring(kind) .. " " .. tostring(id) .. ":"}
   local function add(label, value)
      if value ~= nil then
         table.insert(lines, "  " .. label .. ": " .. tostring(value))
      end
   end
   if type(data) ~= "table" then
      table.insert(lines, "  (empty or non-table response)")
      return table.concat(lines, "\n")
   end
   add("Id", data.Id or data.ID)
   add("Name", data.Name)
   if data.State and type(data.State) == "table" then
      add("Status", data.State.Status)
      add("Running", data.State.Running)
      add("Pid", data.State.Pid)
      add("ExitCode", data.State.ExitCode)
   end
   if data.Config and type(data.Config) == "table" then
      add("Image", data.Config.Image)
      if data.Config.Cmd then
         local cmd = data.Config.Cmd
         if type(cmd) == "table" then
            add("Cmd", table.concat(cmd, " "))
         else
            add("Cmd", cmd)
         end
      end
   end
   if data.RepoTags then
      if type(data.RepoTags) == "table" then
         add("RepoTags", table.concat(data.RepoTags, ", "))
      else
         add("RepoTags", data.RepoTags)
      end
   end
   add("Driver", data.Driver)
   add("Scope", data.Scope)
   add("Mountpoint", data.Mountpoint)
   add("Created", data.Created)
   return table.concat(lines, "\n")
end

--- Minimal JSON-ish dump for --format json style inspect.
function Format.json_like(data)
   local req = require("docker._request")
   -- Empty Lua tables encode as [] (array heuristic). For inspect --format json
   -- nil/empty payload should look like an object.
   if data == nil then
      return "{}"
   end
   return req.json_encode(data)
end

--- One-line stats summary similar to `docker stats --no-stream`.
function Format.stats_line(id, data)
   local name = id
   if type(data) == "table" and data.name then
      name = tostring(data.name):gsub("^/", "")
   end
   local cpu, mem, net = "?", "?", "?"
   if type(data) == "table" then
      local cpu_stats = data.cpu_stats or data.CpuStats
      local precpu = data.precpu_stats or data.PreCpuStats
      if cpu_stats and precpu and cpu_stats.cpu_usage and precpu.cpu_usage then
         local total = (cpu_stats.cpu_usage.total_usage or 0) - (precpu.cpu_usage.total_usage or 0)
         local system = (cpu_stats.system_cpu_usage or 0) - (precpu.system_cpu_usage or 0)
         local ncpu = cpu_stats.online_cpus
         if not ncpu or ncpu == 0 then
            ncpu = #(cpu_stats.cpu_usage.percpu_usage or {})
         end
         if not ncpu or ncpu == 0 then ncpu = 1 end
         if system > 0 then
            cpu = string.format("%.2f%%", (total / system) * ncpu * 100)
         end
      end
      local mem_stats = data.memory_stats or data.MemoryStats
      if mem_stats then
         local usage = mem_stats.usage or 0
         local limit = mem_stats.limit or 0
         local function human(n)
            if n >= 1024 * 1024 * 1024 then
               return string.format("%.2fGiB", n / (1024 * 1024 * 1024))
            elseif n >= 1024 * 1024 then
               return string.format("%.2fMiB", n / (1024 * 1024))
            elseif n >= 1024 then
               return string.format("%.2fKiB", n / 1024)
            end
            return tostring(n) .. "B"
         end
         if limit > 0 then
            mem = string.format("%s / %s (%.2f%%)", human(usage), human(limit), (usage / limit) * 100)
         else
            mem = human(usage)
         end
      end
      local networks = data.networks or data.Networks
      if type(networks) == "table" then
         local rx, tx = 0, 0
         for _, n in pairs(networks) do
            if type(n) == "table" then
               rx = rx + (n.rx_bytes or n.RxBytes or 0)
               tx = tx + (n.tx_bytes or n.TxBytes or 0)
            end
         end
         local function human_net(n)
            if n >= 1024 * 1024 then
               return string.format("%.2fMB", n / (1024 * 1024))
            elseif n >= 1024 then
               return string.format("%.2fKB", n / 1024)
            end
            return tostring(n) .. "B"
         end
         net = human_net(rx) .. " / " .. human_net(tx)
      end
   end
   return string.format("%-20s %10s %s %s", name, cpu, mem, net)
end


--- Format container filesystem changes (docker container diff).
--- Kind: 0=C, 1=A, 2=D
function Format.diff_changes(changes)
   local kind_map = { [0] = "C", [1] = "A", [2] = "D" }
   local lines = {}
   for _, c in ipairs(changes or {}) do
      if type(c) == "table" then
         local kind = kind_map[c.Kind] or tostring(c.Kind or "?")
         lines[#lines + 1] = kind .. " " .. tostring(c.Path or "")
      end
   end
   return table.concat(lines, "\n")
end

--- Format system df payload roughly like `docker system df`.
function Format.system_df(data)
   local lines = {}
   if type(data) ~= "table" then
      return tostring(data)
   end
   data = data[1] or data
   local function add_section(title, rows, headers)
      lines[#lines + 1] = title
      if type(rows) == "table" and #rows > 0 then
         -- fall back to simple key dump
         for _, row in ipairs(rows) do
            if type(row) == "table" then
               local parts = {}
               for _, h in ipairs(headers or {}) do
                  parts[#parts + 1] = tostring(row[h] or "")
               end
               if #parts > 0 then
                  lines[#lines + 1] = table.concat(parts, "\t")
               end
            end
         end
      end
   end
   if data.LayersSize ~= nil or data.Images then
      lines[#lines + 1] = string.format("Images: LayersSize=%s", tostring(data.LayersSize or "?"))
   end
   if data.Containers then
      lines[#lines + 1] = string.format("Containers: %s", tostring(#data.Containers))
   end
   if data.Volumes then
      lines[#lines + 1] = string.format("Volumes: %s", tostring(#data.Volumes))
   end
   if data.BuildCache then
      lines[#lines + 1] = string.format("BuildCache entries: %s", tostring(#data.BuildCache))
   end
   -- Prefer json_like for full detail when structure is complex
   if #lines == 0 then
      return Format.json_like(data)
   end
   return table.concat(lines, "\n")
end


--- Print image prune result (ImagesDeleted + SpaceReclaimed).
function Format.image_prune(res)
   res = res or {}
   local lines = { "Deleted Images:" }
   local deleted = res.ImagesDeleted
   if type(deleted) == "table" then
      local i = 1
      while true do
         local d = deleted[i]
         if d == nil then break end
         if type(d) == "table" then
            if d.Deleted then
               lines[#lines + 1] = "deleted: " .. tostring(d.Deleted)
            elseif d.Untagged then
               lines[#lines + 1] = "untagged: " .. tostring(d.Untagged)
            end
         end
         i = i + 1
         if i > 10000 then break end
      end
   end
   local space = res.SpaceReclaimed or 0
   lines[#lines + 1] = "Total reclaimed space: " .. tostring(space) .. "B"
   return table.concat(lines, "\n")
end

--- Print push/pull status message stream to a list of lines.
function Format.registry_status_stream(data)
   local lines = {}
   if type(data) ~= "table" then
      return lines
   end
   if data[#data] and type(data[#data]) == "table" and data[#data].status then
      for _, line in ipairs(data) do
         if type(line) == "table" and line.status then
            local msg = line.status
            if line.progress then msg = msg .. " " .. tostring(line.progress) end
            lines[#lines + 1] = msg
         end
      end
   end
   return lines
end

return Format
