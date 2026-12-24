-- Unit tests: docker.image resource module paths and query shapes.
local harness = require("harness")
local rec = harness.stub_mana_req()
local Image = rec.load("docker.image")

local function last()
   return rec.last()
end

local function test_ls_digests_filters()
   rec.clear()
   Image.ls_task({ all = true, digests = true, filters = { dangling = { "true" } } })
   local c = last()
   harness.contains(c.path, "/images/json", "ls path")
   harness.contains(c.path, "all=true", "ls all")
   harness.contains(c.path, "digests=true", "ls digests")
   harness.contains(c.path, "filters=", "ls filters")
end

local function test_push()
   rec.clear()
   Image.push_task("myrepo/app", "v1")
   local c = last()
   harness.contains(c.path, "/images/myrepo/app/push", "push path")
   harness.contains(c.path, "tag=v1", "push tag query")
   harness.eq(c.method, "POST", "push POST")
   -- headers may be nil when no credentials; path must still be exercised
end

local function test_rm_force_noprune()
   rec.clear()
   Image.rm_task("img:1", true, true)
   local c = last()
   harness.contains(c.path, "/images/img:1", "rm path")
   harness.contains(c.path, "force=true", "rm force")
   harness.contains(c.path, "noprune=true", "rm noprune")
   harness.eq(c.method, "DELETE", "rm DELETE")
end

local function test_prune()
   rec.clear()
   Image.prune_task({ filters = { dangling = { "true" } } })
   local c = last()
   harness.contains(c.path, "/images/prune", "prune path")
   harness.contains(c.path, "filters=", "prune filters")
   harness.eq(c.method, "POST", "prune POST")
end

local function test_save_load()
   rec.clear()
   Image.save_task("alpine:latest", "/tmp/alpine.tar")
   local c = last()
   harness.eq(c.kind, "rest_raw_task", "save uses rest_raw_task")
   harness.contains(c.path, "/images/alpine:latest/get", "save single path")
   harness.eq(c.output_path, "/tmp/alpine.tar", "save output_path")

   rec.clear()
   Image.save_task({ "a:1", "b:2" }, "/tmp/multi.tar")
   c = last()
   harness.contains(c.path, "/images/get", "save multi path")
   harness.contains(c.path, "names=", "save multi names query")

   rec.clear()
   Image.load_task(true, "/tmp/alpine.tar")
   c = last()
   harness.eq(c.kind, "rest_raw_task", "load uses rest_raw_task")
   harness.contains(c.path, "/images/load", "load path")
   harness.contains(c.path, "quiet=true", "load quiet")
end

local function test_pull_tag_history()
   rec.clear()
   Image.pull_task("alpine", "3.19")
   local c = last()
   harness.contains(c.path, "/images/create", "pull path")
   harness.contains(c.path, "fromImage=alpine", "pull fromImage")
   harness.contains(c.path, "tag=3.19", "pull tag")

   rec.clear()
   Image.tag_task("alpine:latest", "my/alpine", "v1")
   c = last()
   harness.contains(c.path, "/images/alpine:latest/tag", "tag path")
   -- slash in repo may be URL-encoded as %2F
   harness.is_true(
      c.path:find("repo=my/alpine", 1, true) ~= nil or c.path:find("repo=my%2Falpine", 1, true) ~= nil,
      "tag repo query present (raw or encoded)")

   rec.clear()
   Image.history_task("alpine:latest")
   c = last()
   harness.contains(c.path, "/images/alpine:latest/history", "history path")
end

test_ls_digests_filters()
test_push()
test_rm_force_noprune()
test_prune()
test_save_load()
test_pull_tag_history()

return harness
