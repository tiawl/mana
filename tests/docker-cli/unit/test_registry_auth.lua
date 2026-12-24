-- Unit tests for docker.registry auth helpers: WWW-Authenticate parsing,
-- reference edge cases used by the challenge flow, and host_platform().
-- No Docker daemon / mana binary required (mana is stubbed for require).
local harness = require("harness")

-- registry.lua references mana.run / mana.json at call time; stub so require succeeds.
_G.mana = _G.mana or {
   run = {
      call_registry_rest = function()
         error("call_registry_rest must not be invoked in unit tests")
      end,
   },
   json = { EMPTY_OBJECT = {} },
   ffi = {
      namespace = function() end,
      cdef = function() end,
   },
}

package.loaded["docker.registry"] = nil
local ok, registry = pcall(require, "docker.registry")
if not ok then
   package.path = (package.path or "") .. ";./poc/docker-cli/docker/?.lua"
   package.loaded["registry"] = nil
   registry = require("registry")
end

----------------------------------------------------------------------
-- parse_www_authenticate
----------------------------------------------------------------------

local function test_www_authenticate_bearer()
   local h = 'Bearer realm="https://auth.docker.io/token",service="registry.docker.io",scope="repository:library/alpine:pull"'
   local p = registry.parse_www_authenticate(h)
   harness.is_true(p ~= nil, "bearer parses")
   harness.eq(p.scheme, "Bearer", "scheme")
   harness.eq(p.realm, "https://auth.docker.io/token", "realm")
   harness.eq(p.service, "registry.docker.io", "service")
   harness.eq(p.scope, "repository:library/alpine:pull", "scope")
end

local function test_www_authenticate_multi_scope()
   local h = 'Bearer realm="https://example/token",service="svc",scope="repository:foo:pull",scope="repository:foo:push"'
   local p = registry.parse_www_authenticate(h)
   harness.is_true(p ~= nil, "multi-scope parses")
   harness.eq(type(p.scope), "table", "scope is list")
   harness.eq(#p.scope, 2, "two scopes")
   harness.eq(p.scope[1], "repository:foo:pull", "scope[1]")
   harness.eq(p.scope[2], "repository:foo:push", "scope[2]")
end

local function test_www_authenticate_basic()
   local h = 'Basic realm="Registry"'
   local p = registry.parse_www_authenticate(h)
   harness.is_true(p ~= nil, "basic parses")
   harness.eq(p.scheme, "Basic", "basic scheme")
   harness.eq(p.realm, "Registry", "basic realm")
end

local function test_www_authenticate_prefer_bearer()
   local h = 'Basic realm="x", Bearer realm="https://auth.example/token",service="s",scope="repository:r:pull"'
   local p = registry.parse_www_authenticate(h)
   harness.is_true(p ~= nil, "mixed header parses")
   harness.eq(p.scheme, "Bearer", "prefer bearer over basic")
   harness.eq(p.realm, "https://auth.example/token", "bearer realm")
   harness.eq(p.service, "s", "bearer service")
end

local function test_www_authenticate_unquoted_params()
   local h = "Bearer realm=https://auth.example/token,service=registry,scope=repository:x:pull"
   local p = registry.parse_www_authenticate(h)
   harness.is_true(p ~= nil, "unquoted parses")
   harness.eq(p.scheme, "Bearer", "unquoted scheme")
   harness.eq(p.realm, "https://auth.example/token", "unquoted realm")
   harness.eq(p.service, "registry", "unquoted service")
   harness.eq(p.scope, "repository:x:pull", "unquoted scope")
end

local function test_www_authenticate_empty()
   harness.eq(registry.parse_www_authenticate(nil), nil, "nil header")
   harness.eq(registry.parse_www_authenticate(""), nil, "empty header")
   harness.eq(registry.parse_www_authenticate("   "), nil, "whitespace-only falls through or nil")
end

local function test_www_authenticate_unknown_scheme()
   local p = registry.parse_www_authenticate('Digest realm="x"')
   harness.eq(p, nil, "unsupported Digest scheme yields nil")
end

----------------------------------------------------------------------
-- parse_ref (auth-relevant edge cases)
----------------------------------------------------------------------

local function test_parse_ref_official()
   local p = registry.parse_ref("alpine")
   harness.eq(p.registry, "docker.io", "alpine registry")
   harness.eq(p.repository, "library/alpine", "alpine repo")
   harness.eq(p.reference, "latest", "alpine tag")
   harness.is_true(p.is_hub, "alpine is hub")
   harness.eq(p.base_url, "https://registry-1.docker.io", "hub base_url")
end

local function test_parse_ref_ghcr()
   local p = registry.parse_ref("ghcr.io/org/img:v2")
   harness.eq(p.registry, "ghcr.io", "ghcr host")
   harness.eq(p.repository, "org/img", "ghcr repo")
   harness.eq(p.reference, "v2", "ghcr tag")
   harness.is_false(p.is_hub, "ghcr is not hub")
end

local function test_parse_ref_digest()
   local p = registry.parse_ref("alpine@sha256:abc123")
   harness.eq(p.repository, "library/alpine", "digest repo")
   harness.eq(p.reference, "sha256:abc123", "digest ref")
end

----------------------------------------------------------------------
-- host_platform
----------------------------------------------------------------------

local function test_host_platform()
   local hp = registry.host_platform()
   harness.eq(type(hp), "string", "host_platform type")
   harness.is_true(hp:find("/") ~= nil, "host_platform has os/arch slash: " .. tostring(hp))
   local os_name, arch = hp:match("^([^/]+)/([^/]+)$")
   harness.is_true(os_name ~= nil and arch ~= nil, "host_platform is os/arch")
end

----------------------------------------------------------------------
-- Run
----------------------------------------------------------------------

test_www_authenticate_bearer()
test_www_authenticate_multi_scope()
test_www_authenticate_basic()
test_www_authenticate_prefer_bearer()
test_www_authenticate_unquoted_params()
test_www_authenticate_empty()
test_www_authenticate_unknown_scheme()
test_parse_ref_official()
test_parse_ref_ghcr()
test_parse_ref_digest()
test_host_platform()

return harness
