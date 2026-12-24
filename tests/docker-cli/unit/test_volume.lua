-- Unit tests: docker.volume resource module.
local harness = require("harness")
local rec = harness.stub_mana_req()
local Volume = rec.load("docker.volume")

local function last()
   return rec.last()
end

local function test_ls_filters()
   rec.clear()
   Volume.ls_task({ filters = { name = { "data" } } })
   local c = last()
   harness.contains(c.path, "/volumes", "ls path")
   harness.contains(c.path, "filters=", "ls filters")
end

local function test_create_body()
   local body = Volume.build_create_body({
      name = "vol1",
      driver = "local",
      opts = { type = "tmpfs", device = "tmpfs" },
      labels = { "env=test" },
   })
   harness.eq(body.Name, "vol1", "create Name")
   harness.eq(body.Driver, "local", "create Driver")
   harness.is_true(body.DriverOpts ~= nil, "create DriverOpts field")
   harness.eq(body.DriverOpts.type, "tmpfs", "create DriverOpts.type")
   if body.Labels then
      harness.eq(body.Labels.env, "test", "create Labels")
   end

   rec.clear()
   Volume.create_task(body)
   local c = last()
   harness.contains(c.path, "/volumes/create", "create path")
   harness.eq(c.method, "POST", "create POST")
end

local function test_prune_rm()
   rec.clear()
   Volume.prune_task({ filters = { label = { "env=test" } } })
   local c = last()
   harness.contains(c.path, "/volumes/prune", "prune path")

   rec.clear()
   Volume.rm_task("vol1", true)
   c = last()
   harness.contains(c.path, "/volumes/vol1", "rm path")
   harness.contains(c.path, "force=true", "rm force")
   harness.eq(c.method, "DELETE", "rm DELETE")
end

local function test_list_from_output()
   local list = Volume.list_from_output({ Volumes = { { Name = "a", Driver = "local" } } })
   harness.eq(#list, 1, "list_from_output unwraps Volumes")
   harness.eq(Volume.name_of(list[1]), "a", "name_of")
   harness.eq(Volume.driver_of(list[1]), "local", "driver_of")
end

test_ls_filters()
test_create_body()
test_prune_rm()
test_list_from_output()

return harness
