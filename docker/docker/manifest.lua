-- Stub for future `docker manifest` support.
-- Manifest operations talk to registries rather than the local Engine.
-- They can be added later by extending the request layer with
-- registry authentication helpers.

local Manifest = {}

function Manifest.inspect_task(name)
   error("docker.manifest is not yet implemented")
end

return Manifest
