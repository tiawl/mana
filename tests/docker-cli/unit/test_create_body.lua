-- Unit tests: shared create-body helpers in docker._types.
local harness = require("harness")
-- types is pure Lua; no request stub required.
package.loaded["docker._types"] = nil
local Types = require("docker._types")

local function test_parse_memory_cpus_restart()
   harness.eq(Types.parse_memory("128m"), 128 * 1024 * 1024, "128m")
   harness.eq(Types.parse_memory("1G"), 1024 * 1024 * 1024, "1G")
   harness.eq(Types.parse_memory("512"), 512, "bare bytes")
   harness.eq(Types.parse_memory(""), nil, "empty memory")

   harness.eq(Types.parse_cpus("1.5"), math.floor(1.5 * 1e9), "1.5 cpus -> NanoCpus")
   harness.eq(Types.parse_cpus(""), nil, "empty cpus")

   local rp = Types.parse_restart("on-failure:3")
   harness.eq(rp.Name, "on-failure", "restart name")
   harness.eq(rp.MaximumRetryCount, 3, "restart retry count")
   local rp2 = Types.parse_restart("unless-stopped")
   harness.eq(rp2.Name, "unless-stopped", "restart unless-stopped")
end

local function test_container_create_body_flags()
   local body = Types.container_create_body({
      image = "nginx",
      cmd = { "nginx", "-g", "daemon off;" },
      hostname = "web",
      env = { "FOO=1" },
      labels = { "app=web" },
      interactive = true,
      tty = true,
      privileged = true,
      restart = "always",
      memory = "64m",
      cpus = "0.5",
      cpu_shares = "1024",
      volumes = { "/data:/data:ro" },
      publishes = { "8080:80/tcp" },
      auto_rm = true,
      network = "bridge",
   })
   harness.eq(body.Image, "nginx", "Image")
   harness.eq(body.Hostname, "web", "Hostname")
   harness.eq(body.Tty, true, "Tty")
   harness.eq(body.OpenStdin, true, "OpenStdin")
   harness.contains_keys(body.HostConfig, { "Privileged", "AutoRemove", "RestartPolicy", "Memory", "NanoCpus" }, "HostConfig keys")
   harness.eq(body.HostConfig.AutoRemove, true, "AutoRemove from --rm")
   harness.eq(body.HostConfig.NetworkMode, "bridge", "NetworkMode")
   harness.eq(body.Labels.app, "web", "Labels")
end

local function test_exec_create_body()
   local body = Types.exec_create_body({
      cmd = { "sh", "-c", "echo hi" },
      tty = true,
      attach_stdin = true,
      privileged = true,
      user = "root",
      workdir = "/tmp",
      env = { "X=1" },
   })
   harness.eq_table(body.Cmd, { "sh", "-c", "echo hi" }, "exec Cmd")
   harness.eq(body.Tty, true, "exec Tty")
   harness.eq(body.AttachStdin, true, "exec AttachStdin")
   harness.eq(body.Privileged, true, "exec Privileged")
   harness.eq(body.User, "root", "exec User")
   harness.eq(body.WorkingDir, "/tmp", "exec WorkingDir")
end

local function test_network_volume_bodies()
   local n = Types.network_create_body({
      name = "n1",
      driver = "bridge",
      subnet = "10.1.0.0/16",
      gateway = "10.1.0.1",
      internal = true,
      attachable = true,
      labels = { "a=b" },
   })
   harness.eq(n.Name, "n1", "net Name")
   harness.eq(n.Driver, "bridge", "net Driver")
   harness.eq(n.Internal, true, "net Internal")
   harness.eq(n.Attachable, true, "net Attachable")

   local v = Types.volume_create_body({
      name = "v1",
      driver = "local",
      opts = { type = "tmpfs" },
      labels = { "env=ci" },
   })
   harness.eq(v.Name, "v1", "vol Name")
   harness.eq(v.Driver, "local", "vol Driver")
   harness.eq(v.DriverOpts.type, "tmpfs", "vol DriverOpts")
end

local function test_parse_cp_spec()
   local c, p = Types.parse_cp_spec("myctr:/etc/hostname")
   harness.eq(c, "myctr", "cp container")
   harness.eq(p, "/etc/hostname", "cp path")
   local c2, p2 = Types.parse_cp_spec("/local/path")
   -- local path has no container prefix
   harness.is_true(c2 == nil or c2 == "" or p2 ~= nil, "local path parse")
end

local function test_update_body()
   local body = Types.update_body_from_opts({
      restart = "on-failure:2",
      memory = "32m",
      cpus = "1",
      cpu_shares = "512",
   })
   harness.contains_keys(body, { "RestartPolicy", "Memory", "NanoCpus", "CpuShares" }, "update keys")
end

test_parse_memory_cpus_restart()
test_container_create_body_flags()
test_exec_create_body()
test_network_volume_bodies()
test_parse_cp_spec()
test_update_body()

return harness
