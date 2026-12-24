-- Unit tests: docker.network resource module.
local harness = require("harness")
local rec = harness.stub_mana_req()
local Network = rec.load("docker.network")

local function last()
   return rec.last()
end

local function test_ls_filters()
   rec.clear()
   Network.ls_task({ filters = { name = { "bridge" } } })
   local c = last()
   harness.contains(c.path, "/networks", "ls path")
   harness.contains(c.path, "filters=", "ls filters")
end

local function test_create_body()
   local body = Network.build_create_body({
      name = "net1",
      driver = "bridge",
      subnet = "10.200.0.0/24",
      gateway = "10.200.0.1",
      ip_range = "10.200.0.0/25",
      internal = true,
      attachable = true,
      labels = { "k=v" },
   })
   harness.eq(body.Name, "net1", "create Name")
   harness.eq(body.Driver, "bridge", "create Driver")
   harness.eq(body.Internal, true, "create Internal")
   harness.eq(body.Attachable, true, "create Attachable")
   harness.eq(body.Labels.k, "v", "create Labels")
   harness.is_true(body.IPAM ~= nil, "create IPAM present")
   if body.IPAM and body.IPAM.Config and body.IPAM.Config[1] then
      local cfg = body.IPAM.Config[1]
      harness.eq(cfg.Subnet, "10.200.0.0/24", "create Subnet")
      harness.eq(cfg.Gateway, "10.200.0.1", "create Gateway")
   end

   rec.clear()
   Network.create_task(body)
   local c = last()
   harness.contains(c.path, "/networks/create", "create path")
   harness.eq(c.method, "POST", "create POST")
end

local function test_connect_disconnect()
   rec.clear()
   Network.connect_task("net1", "ctr1", nil)
   local c = last()
   harness.contains(c.path, "/networks/net1/connect", "connect path")
   harness.eq(c.body.Container, "ctr1", "connect Container")

   rec.clear()
   Network.disconnect_task("net1", "ctr1", true)
   c = last()
   harness.contains(c.path, "/networks/net1/disconnect", "disconnect path")
   harness.eq(c.body.Container, "ctr1", "disconnect Container")
   harness.eq(c.body.Force, true, "disconnect Force")
end

local function test_prune()
   rec.clear()
   Network.prune_task({ filters = { ["until"] = { "24h" } } })
   local c = last()
   harness.contains(c.path, "/networks/prune", "prune path")
   harness.eq(c.method, "POST", "prune POST")
end

local function test_rm_inspect()
   rec.clear()
   Network.rm_task("net1")
   local c = last()
   harness.contains(c.path, "/networks/net1", "rm path")
   harness.eq(c.method, "DELETE", "rm DELETE")

   rec.clear()
   Network.inspect_task("net1", true)
   c = last()
   harness.contains(c.path, "/networks/net1", "inspect path")
end

test_ls_filters()
test_create_body()
test_connect_disconnect()
test_prune()
test_rm_inspect()

return harness
