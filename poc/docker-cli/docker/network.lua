-- Emulates `docker network ...` management commands.

local req = require("docker._request")
local types = require("docker._types")

local Network = {}

----------------------------------------------------------------------
-- List / Inspect
----------------------------------------------------------------------

function Network.ls_task(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_task("/networks" .. q, "GET", nil)
end

function Network.ls(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_now("/networks" .. q, "GET", nil)
end

function Network.inspect_task(id, verbose, scope)
   local q = req.query({
      verbose = verbose,
      scope   = scope,
   })
   return req.rest_task("/networks/" .. id .. q, "GET", nil)
end

function Network.inspect(id, verbose, scope)
   local q = req.query({
      verbose = verbose,
      scope   = scope,
   })
   return req.rest_now("/networks/" .. id .. q, "GET", nil)
end

----------------------------------------------------------------------
-- Create / Remove / Connect / Disconnect / Prune
----------------------------------------------------------------------

-- NetworkCreateBody shape (documentation):
--   Name, CheckDuplicate, Driver, Internal, Attachable, Ingress,
--   IPAM, EnableIPv6, Options, Labels

function Network.create_task(body)
   return req.rest_task("/networks/create", "POST", body)
end

function Network.create(body)
   return req.rest_now("/networks/create", "POST", body)
end

function Network.rm_task(id)
   return req.rest_task("/networks/" .. id, "DELETE", nil)
end

function Network.rm(id)
   return req.rest_now("/networks/" .. id, "DELETE", nil)
end

--- Connect a container to a network
-- Endpoint: POST /networks/{id}/connect
function Network.connect_task(network_id, container, endpoint_config)
   local body = {
      Container = container,
      EndpointConfig = endpoint_config,
   }
   return req.rest_task("/networks/" .. network_id .. "/connect", "POST", body)
end

--- Disconnect a container from a network
function Network.disconnect_task(network_id, container, force)
   local body = {
      Container = container,
      Force = force,
   }
   return req.rest_task("/networks/" .. network_id .. "/disconnect", "POST", body)
end

function Network.prune_task(opts)
   local q = ""
   if opts and opts.filters then
      q = req.query({ filters = opts.filters })
   end
   return req.rest_task("/networks/prune" .. q, "POST", nil)
end

--- Build NetworkCreate body from structured CLI options.
function Network.build_create_body(opts)
   return types.network_create_body(opts)
end

return Network
