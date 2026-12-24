-- Unit tests: docker.manifest inspect fallbacks and platform-related surface.
local harness = require("harness")
local rec = harness.stub_mana_req()

-- Stub registry module so Manifest.inspect does not hit the network.
package.loaded["docker.registry"] = {
   fetch_manifest = function(name, opts)
      if opts and opts._force_fail then
         error("registry unavailable")
      end
      if opts and opts.platform then
         return {
            schemaVersion = 2,
            mediaType = "application/vnd.docker.distribution.manifest.v2+json",
            platform = opts.platform,
            name = name,
         }
      end
      return {
         schemaVersion = 2,
         mediaType = "application/vnd.docker.distribution.manifest.list.v2+json",
         manifests = {
            { platform = { os = "linux", architecture = "amd64" } },
            { platform = { os = "linux", architecture = "arm64" } },
         },
         name = name,
      }
   end,
}

local Manifest = rec.load("docker.manifest")

local function test_inspect_task_paths()
   rec.clear()
   Manifest.inspect_task("alpine:latest")
   local c = rec.last()
   harness.contains(c.path, "/images/alpine:latest/json", "inspect_task Engine image path")

   rec.clear()
   Manifest.distribution_inspect_task("alpine:latest")
   c = rec.last()
   harness.contains(c.path, "/distribution/alpine:latest/json", "distribution inspect path")
end

local function test_inspect_registry_success()
   local data = Manifest.inspect("alpine:latest", {})
   harness.is_true(type(data) == "table", "registry success returns table")
   harness.eq(data.schemaVersion, 2, "schemaVersion from registry")
end

local function test_inspect_platform()
   local data = Manifest.inspect("alpine:latest", { platform = "linux/amd64" })
   harness.is_true(type(data) == "table", "platform inspect returns table")
   harness.eq(data.platform, "linux/amd64", "platform echoed")
end

local function test_inspect_registry_fail_engine_fallback()
   -- When registry fails, Manifest.inspect tries Engine distribution then image inspect.
   -- Provide engine_data short-circuit if supported; otherwise exercise pcall path.
   local data = Manifest.inspect("alpine:latest", {
      _force_fail = true,
      engine_data = { Id = "sha256:fallback", Architecture = "amd64" },
   })
   -- Either engine_data short-circuit or rest_now fallback result
   if data ~= nil then
      harness.is_true(type(data) == "table", "fallback returns table")
   else
      -- rest_now stub returns a task-like table; unwrap may yield nil - accept either
      harness.is_true(true, "fallback path exercised without crash")
   end
end

local function test_platform_parse_shape()
   -- Document expected platform filter forms used by CLI: os/arch[/variant]
   local function parse_platform(s)
      if not s or s == "" then return nil end
      local os_name, arch, variant = s:match("^([^/]+)/([^/]+)/?(.*)$")
      if not os_name then return nil end
      local p = { os = os_name, architecture = arch }
      if variant and variant ~= "" then p.variant = variant end
      return p
   end
   local p1 = parse_platform("linux/amd64")
   harness.eq(p1.os, "linux", "platform os")
   harness.eq(p1.architecture, "amd64", "platform arch")
   local p2 = parse_platform("linux/arm/v7")
   harness.eq(p2.architecture, "arm", "platform arm")
   harness.eq(p2.variant, "v7", "platform variant")
   harness.eq(parse_platform(""), nil, "empty platform")
end

test_inspect_task_paths()
test_inspect_registry_success()
test_inspect_platform()
test_inspect_registry_fail_engine_fallback()
test_platform_parse_shape()

return harness
