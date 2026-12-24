-- Emulates `docker system ...`, `docker info`, `docker version`, etc.

local req = require("docker._request")
local types = require("docker._types")

local System = {}

----------------------------------------------------------------------
-- Version / Info
----------------------------------------------------------------------

--- Docker version information
-- Endpoint: GET /version
function System.version_task()
   return req.rest_task("/version", "GET", nil)
end

function System.version()
   return req.rest_now("/version", "GET", nil)
end

--- System-wide information
-- Endpoint: GET /info
function System.info_task()
   return req.rest_task("/info", "GET", nil)
end

function System.info()
   return req.rest_now("/info", "GET", nil)
end

----------------------------------------------------------------------
-- Disk usage / Events / Prune
----------------------------------------------------------------------

--- Disk usage
-- Endpoint: GET /system/df
function System.df_task(verbose)
   local q = verbose and "?verbose=true" or ""
   return req.rest_task("/system/df" .. q, "GET", nil)
end

function System.df(verbose)
   local q = verbose and "?verbose=true" or ""
   return req.rest_now("/system/df" .. q, "GET", nil)
end

--- System events (collects until the connection closes or timeout)
-- Endpoint: GET /events
-- For long-running streams prefer a custom task that processes chunks.
function System.events_task(opts)
   local q = req.query({
      since   = opts and opts.since,
      ["until"] = opts and opts["until"],
      filters = opts and opts.filters,
   })
   return req.rest_task("/events" .. q, "GET", nil)
end

--- Prune everything (containers, networks, images, build cache, volumes)
-- This is a convenience composition, not a single Engine endpoint.
function System.prune_task(opts)
   -- We return a custom task that sequences the individual prune calls.
   -- Users who want finer control can call the resource-specific prune_* themselves.
   return mana.build.add_custom_task(function()
      local results = {}
      if not opts or opts.containers ~= false then
         results.containers = mana.run.call_docker_rest(
            require("docker._version").API_VERSION,
            "/containers/prune", "POST", mana.json.EMPTY_OBJECT
         )
      end
      if not opts or opts.networks ~= false then
         results.networks = mana.run.call_docker_rest(
            require("docker._version").API_VERSION,
            "/networks/prune", "POST", mana.json.EMPTY_OBJECT
         )
      end
      if not opts or opts.images ~= false then
         results.images = mana.run.call_docker_rest(
            require("docker._version").API_VERSION,
            "/images/prune", "POST", mana.json.EMPTY_OBJECT
         )
      end
      if opts and opts.volumes then
         results.volumes = mana.run.call_docker_rest(
            require("docker._version").API_VERSION,
            "/volumes/prune", "POST", mana.json.EMPTY_OBJECT
         )
      end
      -- build cache prune is under /build/prune in newer APIs
      if opts and opts.build_cache then
         results.build_cache = mana.run.call_docker_rest(
            require("docker._version").API_VERSION,
            "/build/prune", "POST", mana.json.EMPTY_OBJECT
         )
      end
      return results
   end, nil)
end

return System
