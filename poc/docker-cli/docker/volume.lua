-- Emulates `docker volume ...` management commands.

local req = require("docker._request")
local types = require("docker._types")

local Volume = {}

----------------------------------------------------------------------
-- List / Inspect
----------------------------------------------------------------------

function Volume.ls_task(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_task("/volumes" .. q, "GET", nil)
end

function Volume.ls(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_now("/volumes" .. q, "GET", nil)
end

function Volume.inspect_task(name)
   return req.rest_task("/volumes/" .. name, "GET", nil)
end

function Volume.inspect(name)
   return req.rest_now("/volumes/" .. name, "GET", nil)
end

----------------------------------------------------------------------
-- Create / Remove / Prune
----------------------------------------------------------------------

-- VolumeCreateBody shape (documentation):
--   Name, Driver, DriverOpts, Labels

function Volume.create_task(body)
   return req.rest_task("/volumes/create", "POST", body)
end

function Volume.create(body)
   return req.rest_now("/volumes/create", "POST", body)
end

function Volume.rm_task(name, force)
   local q = req.query({ force = force })
   return req.rest_task("/volumes/" .. name .. q, "DELETE", nil)
end

function Volume.rm(name, force)
   local q = req.query({ force = force })
   return req.rest_now("/volumes/" .. name .. q, "DELETE", nil)
end

function Volume.prune_task(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_task("/volumes/prune" .. q, "POST", nil)
end

--- Build VolumeCreate body from structured CLI options.
function Volume.build_create_body(opts)
   return types.volume_create_body(opts)
end

local util = require("docker.util")

function Volume.is_json_map(v)
   return util.is_json_map(v)
end

--- Normalize Engine /volumes list output into an array of volume objects.
--- Accepts the raw REST result, a one-element task.output wrapper, or {Volumes=...}.
function Volume.list_from_output(vols)
   if vols == nil or type(vols) ~= "table" then
      return {}
   end

   -- Prefer the standard Engine envelope: { Volumes = { ... }, Warnings = ... }
   if type(vols.Volumes) == "table" then
      return Volume._coerce_volume_list(vols.Volumes)
   end

   -- Unwrap a single-element array wrapper from task.output / REST helpers:
   --   { { Volumes = {...} } }  or  { { Name=..., Driver=... } }
   if #vols == 1 and type(vols[1]) == "table" then
      local only = vols[1]
      if type(only.Volumes) == "table" then
         return Volume._coerce_volume_list(only.Volumes)
      end
      if only.Name or only.Driver or only.Mountpoint or only.name then
         return { only }
      end
      -- Double wrap: { { { Volumes = ... } } } or { { vol, vol, ... } }
      local nested = Volume.list_from_output(only)
      if #nested > 0 then
         return nested
      end
   end

   -- Already a list of volume objects (array part)
   if #vols > 0 then
      local first = vols[1]
      if type(first) == "table" and (first.Name or first.Driver or first.Mountpoint or first.name) then
         return Volume._coerce_volume_list(vols)
      end
   end

   -- Single volume object
   if vols.Name or vols.Driver or vols.Mountpoint or vols.name then
      return { vols }
   end

   -- Nested wrappers: walk array entries looking for Volumes or volume objects
   local list = {}
   for _, v in ipairs(vols) do
      if type(v) == "table" and type(v.Volumes) == "table" then
         for _, inner in ipairs(Volume._coerce_volume_list(v.Volumes)) do
            list[#list + 1] = inner
         end
      elseif type(v) == "table" and (v.Name or v.Driver or v.Mountpoint or v.name) then
         list[#list + 1] = v
      end
   end
   if #list > 0 then
      return list
   end

   -- Map-shaped Volumes-like table (string keys -> volume objects)
   for _, v in pairs(vols) do
      if type(v) == "table" and (v.Name or v.name or v.Driver or v.Mountpoint) then
         list[#list + 1] = v
      end
   end
   return list
end

--- Coerce a Volumes field (array or map) into an array of volume tables.
function Volume._coerce_volume_list(vols)
   if type(vols) ~= "table" then
      return {}
   end
   local list = {}
   if #vols > 0 then
      for _, v in ipairs(vols) do
         if type(v) == "table" then
            list[#list + 1] = v
         end
      end
      if #list > 0 then
         return list
      end
   end
   for _, v in pairs(vols) do
      if type(v) == "table" and (v.Name or v.name or v.Driver or v.Mountpoint) then
         list[#list + 1] = v
      end
   end
   return list
end

function Volume.name_of(v)
   if type(v) ~= "table" then
      return ""
   end
   local n = v.Name or v.name
   if n == nil then
      return ""
   end
   return tostring(n)
end

function Volume.driver_of(v)
   if type(v) ~= "table" then
      return ""
   end
   local d = v.Driver or v.driver
   if d == nil then
      return ""
   end
   return tostring(d)
end

return Volume
