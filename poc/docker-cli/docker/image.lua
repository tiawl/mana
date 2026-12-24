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
-- When credentials exist for the registry (docker.auth / login), sends
-- X-Registry-Auth automatically.
function Image.pull_task(from_image, tag, from_src)
   local q = req.query({
      fromImage = from_image,
      tag       = tag or "latest",
      fromSrc   = from_src,
   })
   local headers = req.registry_auth_headers(from_image)
   return req.rest_task("/images/create" .. q, "POST", nil, headers)
end

function Image.pull(from_image, tag)
   local q = req.query({
      fromImage = from_image,
      tag       = tag or "latest",
   })
   local headers = req.registry_auth_headers(from_image)
   return req.rest_now("/images/create" .. q, "POST", nil, headers)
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

function Image.tag(name, repo, tag)
   local q = req.query({
      repo = repo,
      tag  = tag,
   })
   return req.rest_now("/images/" .. name .. "/tag" .. q, "POST", nil)
end

--- Prune unused images
-- Endpoint: POST /images/prune
function Image.prune_task(opts)
   local q = ""
   if opts and opts.filters then
      q = req.query({ filters = opts.filters })
   end
   -- POST body must be a JSON object (nil -> mana.json.EMPTY_OBJECT inside rest_task).
   return req.rest_task("/images/prune" .. q, "POST", nil)
end

----------------------------------------------------------------------
-- Push / Save / Load (registry & archive)
----------------------------------------------------------------------

--- Push an image to a registry
-- Endpoint: POST /images/{name}/push
-- Note: long-running / streaming; mana collects status messages into task output.
-- Sends X-Registry-Auth when docker.auth has credentials for the registry
-- (populated by `docker login` / Auth.login_task).
function Image.push_task(name, tag)
   local q = req.query({
      tag = tag,
   })
   local headers = req.registry_auth_headers(name)
   -- name may already include a tag; Engine accepts /images/{name}/push
   return req.rest_task("/images/" .. name .. "/push" .. q, "POST", nil, headers)
end

function Image.push(name, tag)
   local q = req.query({
      tag = tag,
   })
   local headers = req.registry_auth_headers(name)
   return req.rest_now("/images/" .. name .. "/push" .. q, "POST", nil, headers)
end

--- Save image(s) as a tar stream
-- Endpoint: GET /images/{name}/get  (single) or GET /images/get?names=...
-- Uses response_mode=raw; optional output_path writes the tar to disk.
function Image.save_task(names, output_path)
   if type(names) == "string" then
      return req.rest_raw_task("/images/" .. names .. "/get", "GET", nil, output_path)
   end
   local q = req.query({ names = names })
   return req.rest_raw_task("/images/get" .. q, "GET", nil, output_path)
end

--- Load an image from a tar archive body
-- Endpoint: POST /images/load
-- tar_file: local path -> streamed body from file (Content-Length, no size cap);
--           nil/false/"-" -> streamed body from process stdin (chunked, no size cap).
-- Uses body_stream so large tars are not buffered in-process (unlike body_file /
-- body_stdin which share a 512 MiB hard cap).
-- Uses rest_raw_* so the tagged body is accepted; progress JSON is still returned.
function Image.load_task(quiet, tar_file)
   local q = req.query({ quiet = quiet })
   local opts
   if tar_file and tar_file ~= "" and tar_file ~= "-" then
      -- Prefer body_file for local paths: widely supported and does not depend
      -- on stream upload plumbing. body_stream remains available for huge tars.
      opts = { body_file = tar_file }
   else
      opts = { body_stream = "stdin" }
   end
   return req.rest_raw_task("/images/load" .. q, "POST", nil, "/dev/null", nil, opts)
end

function Image.load(quiet, tar_file)
   local q = req.query({ quiet = quiet })
   local opts
   if tar_file and tar_file ~= "" and tar_file ~= "-" then
      opts = { body_stream = tar_file }
   else
      opts = { body_stream = "stdin" }
   end
   return req.rest_raw_now("/images/load" .. q, "POST", nil, "/dev/null", nil, opts)
end

--- Import an image from a remote URL or body (POST /images/create?fromSrc=...)
function Image.import_task(from_src, repo, tag)
   local q = req.query({
      fromSrc = from_src or "-",
      repo    = repo,
      tag     = tag,
   })
   return req.rest_task("/images/create" .. q, "POST", nil)
end

return Image
