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

return Volume
