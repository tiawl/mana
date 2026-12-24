-- BuildKit-focused helpers (docker builder / docker build).

local req = require("docker._request")

local Builder = {}

----------------------------------------------------------------------
-- Build an image with BuildKit
----------------------------------------------------------------------

--- Build an image from a context directory.
-- Uses mana's dedicated BuildKit helper under the hood.
--
-- @param context  Path to the build context (directory containing Dockerfile)
-- @param tag      Image name:tag to produce
-- @param extra    Optional table of extra build parameters
--                 (buildargs, labels, target, networkmode, ...)
function Builder.build_task(context, tag, extra)
   return req.buildkit_task(context, tag, extra)
end

-- Imperative version (rarely useful for builds, but provided for consistency)
function Builder.build(context, tag, extra)
   -- There is no direct mana.run.call_docker_buildkit in the public docs
   -- at the time of writing; fall back to a one-shot task if needed.
   -- For now we document that builds should use the declarative form.
   error("Builder.build (imperative) is not supported; use Builder.build_task inside a mana build: rule")
end

----------------------------------------------------------------------
-- Build cache prune (when available)
----------------------------------------------------------------------

function Builder.prune_task(opts)
   local q = req.query({
      all         = opts and opts.all,
      filters     = opts and opts.filters,
      keepstorage = opts and opts.keep_storage,
   })
   return req.rest_task("/build/prune" .. q, "POST", nil)
end

----------------------------------------------------------------------
-- BuildKit progress UI (report callback helpers)
----------------------------------------------------------------------


--- Build the extra BuildKit parameter table from structured options.
--- Stringifies buildargs/labels maps as JSON (Engine query requirement).
function Builder.build_extra(opts)
   opts = opts or {}
   local extra = {}
   if opts.dockerfile and opts.dockerfile ~= "" then
      extra.dockerfile = opts.dockerfile
   end
   if opts.target and opts.target ~= "" then
      extra.target = opts.target
   end
   if opts.networkmode and opts.networkmode ~= "" then
      extra.networkmode = opts.networkmode
   end
   if opts.nocache then extra.nocache = true end
   if opts.pull then extra.pull = true end
   local req = require("docker._request")
   if opts.buildargs then
      if type(opts.buildargs) == "table" then
         extra.buildargs = req.json_encode(opts.buildargs)
      else
         extra.buildargs = opts.buildargs
      end
   end
   if opts.labels then
      if type(opts.labels) == "table" then
         extra.labels = req.json_encode(opts.labels)
      else
         extra.labels = opts.labels
      end
   end
   if next(extra) == nil then
      return nil
   end
   return extra
end

Builder.progress = require("docker.build_progress")

return Builder
