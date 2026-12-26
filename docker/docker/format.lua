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
function Format.volumes(vols)
   local list = vols
   if type(vols) == "table" and vols.Volumes then
      list = vols.Volumes
   end
   local headers = {"DRIVER", "VOLUME NAME"}
   local rows = {}
   for _, v in ipairs(list or {}) do
      table.insert(rows, {v.Driver or "", v.Name or ""})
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
   return req.json_encode(data or {})
end

return Format
