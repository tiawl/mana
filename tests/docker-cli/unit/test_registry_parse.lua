-- Unit tests for docker.registry reference parsing and WWW-Authenticate
-- challenge parsing (no daemon required).
local harness = require("harness")
local registry = require("docker.registry")

local function test_parse_official()
   local p = registry.parse_ref("alpine")
   harness.eq(p.registry, "docker.io", "alpine registry")
   harness.eq(p.repository, "library/alpine", "alpine repo")
   harness.eq(p.reference, "latest", "alpine tag")
   harness.is_true(p.is_hub, "alpine is hub")
end

local function test_parse_ghcr()
   local p = registry.parse_ref("ghcr.io/org/img:v2")
   harness.eq(p.registry, "ghcr.io", "ghcr host")
   harness.eq(p.repository, "org/img", "ghcr repo")
   harness.eq(p.reference, "v2", "ghcr tag")
end

local function test_www_authenticate_bearer()
   local h = 'Bearer realm="https://auth.docker.io/token",service="registry.docker.io",scope="repository:library/alpine:pull"'
   local p = registry.parse_www_authenticate(h)
   harness.eq(p.scheme, "Bearer", "scheme")
   harness.eq(p.realm, "https://auth.docker.io/token", "realm")
   harness.eq(p.service, "registry.docker.io", "service")
   harness.eq(p.scope, "repository:library/alpine:pull", "scope")
end

local function test_www_authenticate_multi_scope()
   local h = 'Bearer realm="https://example/token",service="svc",scope="repository:foo:pull",scope="repository:foo:push"'
   local p = registry.parse_www_authenticate(h)
   harness.eq(type(p.scope), "table", "scope is list")
   harness.eq(#p.scope, 2, "two scopes")
end

local function test_www_authenticate_basic()
   local h = 'Basic realm="Registry"'
   local p = registry.parse_www_authenticate(h)
   harness.eq(p.scheme, "Basic", "basic scheme")
   harness.eq(p.realm, "Registry", "basic realm")
end

local function test_www_authenticate_prefer_bearer()
   local h = 'Basic realm="x", Bearer realm="https://auth.example/token",service="s",scope="repository:r:pull"'
   local p = registry.parse_www_authenticate(h)
   harness.eq(p.scheme, "Bearer", "prefer bearer over basic")
   harness.eq(p.realm, "https://auth.example/token", "bearer realm")
end

local function test_www_authenticate_empty()
   harness.eq(registry.parse_www_authenticate(nil), nil, "nil")
   harness.eq(registry.parse_www_authenticate(""), nil, "empty")
end

local function test_host_platform()
   local hp = registry.host_platform()
   harness.eq(type(hp), "string", "host_platform type")
   harness.is_true(hp:find("/") ~= nil, "host_platform has slash: " .. tostring(hp))
end

test_parse_official()
test_parse_ghcr()
test_www_authenticate_bearer()
test_www_authenticate_multi_scope()
test_www_authenticate_basic()
test_www_authenticate_prefer_bearer()
test_www_authenticate_empty()
test_host_platform()

return harness
