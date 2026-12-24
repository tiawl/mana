-- Unit tests: docker.system resource module.
local harness = require("harness")
local rec = harness.stub_mana_req()
local System = rec.load("docker.system")

local function last()
   return rec.last()
end

local function test_version_info_df()
   rec.clear()
   System.version_task()
   harness.contains(last().path, "/version", "version path")

   rec.clear()
   System.info_task()
   harness.contains(last().path, "/info", "info path")

   rec.clear()
   System.df_task(true)
   local c = last()
   harness.contains(c.path, "/system/df", "df path")
   harness.contains(c.path, "verbose=true", "df verbose")
end

local function test_events()
   rec.clear()
   System.events_task({
      since = "100",
      ["until"] = "200",
      filters = { type = { "container" } },
   })
   local c = last()
   harness.contains(c.path, "/events", "events path")
   harness.contains(c.path, "since=100", "events since")
   harness.contains(c.path, "until=200", "events until")
   harness.contains(c.path, "filters=", "events filters")
end

local function test_prune_task_shape()
   -- prune_task returns a custom mana task; exercise construction without running.
   local task = System.prune_task({ volumes = true, build_cache = true })
   harness.is_true(task ~= nil, "prune_task returns a task handle")
   harness.is_true(type(task._fn) == "function" or task.depends_on ~= nil, "prune_task is custom task shaped")
end

test_version_info_df()
test_events()
test_prune_task_shape()

return harness
