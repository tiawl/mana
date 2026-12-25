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

return Builder
