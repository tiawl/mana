-- docker manifest support (registry-facing).
local req = require("docker._request")
local registry = require("docker.registry")
local util = require("docker.util")

local Manifest = {}

local function is_auth_challenge(obj)
   if type(obj) ~= "table" then return false end
   if obj[1] ~= nil and type(obj[1]) == "table" then obj = obj[1] end
   local s = obj.status
   return s == 401 or s == 403
end

--- Inspect an image manifest.
--- Prefer registry API; fall back to optional engine_data then /distribution then /images.
--- opts: platform, registry, ..., engine_data (pre-fetched image inspect)
function Manifest.inspect(name, opts)
   opts = opts or {}
   local ok_reg, reg_data = pcall(function()
      return registry.fetch_manifest(name, opts)
   end)
   if ok_reg and reg_data ~= nil and not is_auth_challenge(reg_data) then
      return reg_data
   end
   if opts.engine_data ~= nil then
      return opts.engine_data
   end
   local ok2, res = pcall(function()
      return req.rest_now("/distribution/" .. name .. "/json", "GET", nil)
   end)
   if ok2 and type(res) == "table" then
      return util.unwrap_json(res)
   end
   local ok3, img = pcall(function()
      return req.rest_now("/images/" .. name .. "/json", "GET", nil)
   end)
   if ok3 then
      return util.unwrap_json(img)
   end
   return nil
end

function Manifest.inspect_task(name)
   return req.rest_task("/images/" .. name .. "/json", "GET", nil)
end

function Manifest.distribution_inspect_task(name)
   return req.rest_task("/distribution/" .. name .. "/json", "GET", nil)
end

function Manifest.distribution_inspect(name)
   return req.rest_now("/distribution/" .. name .. "/json", "GET", nil)
end

return Manifest
