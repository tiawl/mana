-- Emulates `docker image ...` management commands.

local req = require("docker._request")
local types = require("docker._types")

local Image = {}

----------------------------------------------------------------------
-- List / Inspect / History
----------------------------------------------------------------------

--- List images
-- Endpoint: GET /images/json
function Image.ls_task(opts)
   local q = req.query({
      all     = opts and opts.all,
      filters = opts and opts.filters,
      digests = opts and opts.digests,
   })
   return req.rest_task("/images/json" .. q, "GET", nil)
end

function Image.ls(opts)
   local q = req.query({
      all     = opts and opts.all,
      filters = opts and opts.filters,
      digests = opts and opts.digests,
   })
   return req.rest_now("/images/json" .. q, "GET", nil)
end

--- Inspect an image
-- Endpoint: GET /images/{name}/json
function Image.inspect_task(name)
   return req.rest_task("/images/" .. name .. "/json", "GET", nil)
end

function Image.inspect(name)
   return req.rest_now("/images/" .. name .. "/json", "GET", nil)
end

--- Image history
-- Endpoint: GET /images/{name}/history
function Image.history_task(name)
   return req.rest_task("/images/" .. name .. "/history", "GET", nil)
end

----------------------------------------------------------------------
-- Pull / Remove / Tag / Prune
----------------------------------------------------------------------

--- Pull an image (create from registry)
-- Endpoint: POST /images/create
-- Note: this is a long-running / streaming endpoint; mana collects the
-- status messages into the task output.
function Image.pull_task(from_image, tag, from_src)
   local q = req.query({
      fromImage = from_image,
      tag       = tag or "latest",
      fromSrc   = from_src,
   })
   return req.rest_task("/images/create" .. q, "POST", nil)
end

function Image.pull(from_image, tag)
   local q = req.query({
      fromImage = from_image,
      tag       = tag or "latest",
   })
   return req.rest_now("/images/create" .. q, "POST", nil)
end

--- Remove an image
-- Endpoint: DELETE /images/{name}
function Image.rm_task(name, force, noprune)
   local q = req.query({
      force   = force,
      noprune = noprune,
   })
   return req.rest_task("/images/" .. name .. q, "DELETE", nil)
end

function Image.rm(name, force, noprune)
   local q = req.query({
      force   = force,
      noprune = noprune,
   })
   return req.rest_now("/images/" .. name .. q, "DELETE", nil)
end

--- Tag an image
-- Endpoint: POST /images/{name}/tag
function Image.tag_task(name, repo, tag)
   local q = req.query({
      repo = repo,
      tag  = tag,
   })
   return req.rest_task("/images/" .. name .. "/tag" .. q, "POST", nil)
end

--- Prune unused images
-- Endpoint: POST /images/prune
function Image.prune_task(opts)
   local q = req.query({
      filters = opts and opts.filters,
   })
   return req.rest_task("/images/prune" .. q, "POST", nil)
end

return Image
