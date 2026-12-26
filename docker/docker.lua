-- Public entry point for the mana Docker CLI emulation library.
--
-- Usage (inside a mana configuration):
--
--   local docker = require("docker")
--
--   function build:ps()
--      local task = docker.container.ls_task({ all = true })
--      local show = mana.build.add_custom_task(function()
--         local containers = task.output[1]
--         io.stderr:write(docker.format.containers(containers) .. "\n")
--      end, nil)
--      show:depends_on(task)
--   end
--
-- Design goals:
--   * Mirror the official Docker CLI hierarchy (docker.container.ls, ...)
--   * Prefer declarative Task-returning functions so mana can schedule them
--   * Keep a thin layer over the Engine API for easy evolution
--   * Single API_VERSION constant to bump when targeting newer daemons

local docker = {
   -- Resource modules
   container = require("docker.container"),
   image     = require("docker.image"),
   network   = require("docker.network"),
   volume    = require("docker.volume"),
   system    = require("docker.system"),
   builder   = require("docker.builder"),

   -- Stubs for future work
   context   = require("docker.context"),
   manifest  = require("docker.manifest"),

   -- Optional formatters
   format    = require("docker.format"),

   -- Version information
   version   = require("docker._version"),
}

-- CLI-style aliases (optional sugar)
docker.ps      = docker.container.ls_task
docker.images  = docker.image.ls_task
docker.networks = docker.network.ls_task
docker.volumes = docker.volume.ls_task
docker.info    = docker.system.info_task
docker.version_info = docker.system.version_task   -- avoid clash with module field
docker.run     = docker.container.run_task
docker.build   = docker.builder.build_task

return docker
