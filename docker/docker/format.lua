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
            table.insert(p, tostring(port.PublicPort or "") .. "->" .. tostring(port.PrivatePort or ""))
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

return Format
