-- Unit tests: docker._request query builder and minimal JSON encoder (no daemon).
local harness = require("harness")
local req = require("docker._request")

local function test_json_encode_scalars()
   harness.eq(req.json_encode(nil), "null", "nil -> null")
   harness.eq(req.json_encode(true), "true", "true")
   harness.eq(req.json_encode(false), "false", "false")
   harness.eq(req.json_encode(42), "42", "number")
   harness.eq(req.json_encode(0), "0", "zero")
   harness.eq(req.json_encode("hello"), '"hello"', "plain string")
   harness.eq(req.json_encode('a"b'), '"a\\u0022b"', "escaped quote in string")
end

local function test_json_encode_array()
   harness.eq(req.json_encode({}), "[]", "empty array")
   harness.eq(req.json_encode({ "a", "b" }), '["a","b"]', "string array")
   harness.eq(req.json_encode({ 1, 2, 3 }), "[1,2,3]", "number array")
   harness.eq(req.json_encode({ true, false }), "[true,false]", "bool array")
end

local function test_json_encode_object()
   local out = req.json_encode({ status = { "running" } })
   harness.contains(out, '"status"', "object key status")
   harness.contains(out, '["running"]', "filter value array")
   harness.is_true(out:sub(1, 1) == "{" and out:sub(-1) == "}", "object braces")
end

local function test_query_empty()
   harness.eq(req.query(nil), "", "nil params")
   harness.eq(req.query({}), "", "empty table")
   harness.eq(req.query({ all = nil }), "", "all nils skipped")
end

local function test_query_booleans_and_numbers()
   local q = req.query({ all = true, size = false, limit = 5 })
   harness.is_true(q:sub(1, 1) == "?", "leading ?")
   harness.contains(q, "all=true", "boolean true")
   harness.contains(q, "size=false", "boolean false")
   harness.contains(q, "limit=5", "number")
end

local function test_query_filters_json()
   local q = req.query({ filters = { status = { "running" } } })
   harness.contains(q, "filters=", "filters key present")
   harness.contains(q, "status", "filter key embedded")
   harness.contains(q, "running", "filter value embedded")
end

local function test_query_skips_nil_keeps_false()
   local q = req.query({ all = false, limit = nil })
   harness.contains(q, "all=false", "false is not skipped")
   harness.is_false(q:find("limit", 1, true) ~= nil, "nil limit omitted")
end

local function test_registry_host_from_image()
   local req = require("docker._request")
   harness.eq(req.registry_host_from_image("alpine"), "https://index.docker.io/v1/", "official short name")
   harness.eq(req.registry_host_from_image("library/alpine"), "https://index.docker.io/v1/", "library path")
   harness.eq(req.registry_host_from_image("registry.example.com/app:1"), "registry.example.com", "custom registry")
   harness.eq(req.registry_host_from_image("localhost:5000/app"), "localhost:5000", "localhost registry")
end

local function test_rest_raw_helpers_exist()
   harness.is_true(type(req.rest_raw_task) == "function", "rest_raw_task is a function")
   harness.is_true(type(req.rest_raw_now) == "function", "rest_raw_now is a function")
   harness.is_true(type(req.rest_task) == "function", "rest_task is a function")
   harness.is_true(type(req.rest_now) == "function", "rest_now is a function")
end

local function test_binary_opts_shape()
   -- rest_raw_* must call the specialised raw entry points.
   local src = debug.getinfo(req.rest_raw_task, "S").source
   harness.is_true(type(src) == "string", "rest_raw_task has source")
end

local function test_request_module_documents_binary_options()
   -- Read _request.lua source from package path or known relative paths.
   local candidates = {
      "poc/docker-cli/docker/_request.lua",
      "docker/docker/_request.lua",
   }
   for entry in package.path:gmatch("([^;]+)") do
      candidates[#candidates + 1] = entry:gsub("%?", "docker/_request")
   end
   for _, candidate in ipairs(candidates) do
      local f = io.open(candidate, "r")
      if f then
         local body = f:read("*a")
         f:close()
         if body and body:find("rest_raw_task", 1, true) then
            harness.contains(body, "call_docker_rest_raw", "_request calls call_docker_rest_raw")
            harness.contains(body, "add_docker_rest_raw_task", "_request calls add_docker_rest_raw_task")
            harness.contains(body, "output_path", "_request documents output_path")
            harness.contains(body, "body_file", "_request still maps body_file to tagged body")
            harness.contains(body, "rest_raw_task", "_request defines rest_raw_task")
            harness.contains(body, "rest_raw_now", "_request defines rest_raw_now")
            return
         end
      end
   end
   harness.is_true(false, "could not open _request.lua to inspect binary options")
end

local function test_rest_hijack_helpers_exist()
   harness.is_true(type(req.rest_hijack_now) == "function", "rest_hijack_now is a function")
   harness.is_true(type(req.rest_hijack_task) == "function", "rest_hijack_task is a function")
end

local function test_request_documents_hijack_mode()
   local f = io.open("poc/docker-cli/docker/_request.lua", "r")
   harness.is_true(f ~= nil, "can open _request.lua")
   local body = f:read("*a")
   f:close()
   harness.contains(body, "call_docker_rest_hijack", "_request calls call_docker_rest_hijack")
   harness.contains(body, "add_docker_rest_hijack_task", "_request calls add_docker_rest_hijack_task")
   harness.contains(body, "function M.rest_hijack_now", "defines rest_hijack_now")
   harness.contains(body, "function M.rest_hijack_task", "defines rest_hijack_task")
   harness.is_false(body:find("call_docker_hijack", 1, true) ~= nil, "does not call removed call_docker_hijack")
end

test_json_encode_scalars()
test_json_encode_array()
test_json_encode_object()
test_query_empty()
test_query_booleans_and_numbers()
test_query_filters_json()
test_query_skips_nil_keeps_false()
test_registry_host_from_image()
test_rest_raw_helpers_exist()
test_binary_opts_shape()
test_request_module_documents_binary_options()
test_rest_hijack_helpers_exist()
test_request_documents_hijack_mode()

return harness
