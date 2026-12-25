-- Stub for future `docker context` support.
-- Docker contexts are mostly a client-side concept (stored in
-- ~/.docker/contexts). Emulating them fully would require
-- reading/writing those files and switching the Engine endpoint
-- that mana talks to. Left as a placeholder for later evolution.

local Context = {}

function Context.ls_task()
   error("docker.context is not yet implemented - contexts are client-side")
end

function Context.use_task(name)
   error("docker.context is not yet implemented - contexts are client-side")
end

return Context
