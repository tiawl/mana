-- Unit tests for docker.auth pure helpers (base64 / registry auth encoding).
local harness = require("harness")

-- Avoid loading full auth module which references mana in task constructors;
-- exercise encode helpers by loading the file with a stubbed mana.
package.loaded["docker.auth"] = nil
_G.mana = _G.mana or {
   build = { add_custom_task = function(_, fn) return { output = nil, depends_on = function() end } end },
}
local auth = require("docker.auth")

local function test_build_registry_auth()
   local obj = auth.build_registry_auth("alice", "secret", "docker.io", "a@b.c")
   harness.eq(obj.username, "alice", "username preserved")
   harness.eq(obj.password, "secret", "password preserved")
   harness.eq(obj.serveraddress, "https://index.docker.io/v1/", "docker.io normalized")
   harness.eq(obj.email, "a@b.c", "email preserved")
end

local function test_encode_registry_auth()
   local encoded = auth.encode_registry_auth("u", "p", "registry.example.com", "")
   harness.is_true(type(encoded) == "string" and #encoded > 0, "encode returns non-empty string")
   -- base64 alphabet only
   harness.is_true(encoded:match("^[A-Za-z0-9+/=]+$") ~= nil, "encode is base64-shaped")
end

local function test_normalize_via_login_task_shape()
   -- login_task returns a mana task userdata-like table from our stub
   local task = auth.login_task({ username = "x", password = "y", serveraddress = "example.com" })
   harness.is_true(task ~= nil, "login_task returns a task")
end

local function test_empty_password_and_missing_fields()
   local obj = auth.build_registry_auth("alice", "", "docker.io", nil)
   harness.eq(obj.username, "alice", "username with empty password")
   harness.eq(obj.password, "", "empty password preserved")
   local encoded = auth.encode_registry_auth("u", "", "registry.example.com", "")
   harness.is_true(type(encoded) == "string" and #encoded > 0, "encode with empty password still base64")
end

test_build_registry_auth()
test_encode_registry_auth()
test_normalize_via_login_task_shape()
test_empty_password_and_missing_fields()

return harness
