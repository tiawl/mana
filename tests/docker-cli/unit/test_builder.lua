-- Unit tests: docker.builder + build_progress.
local harness = require("harness")
local rec = harness.stub_mana_req()
local Builder = rec.load("docker.builder")

local function last()
   return rec.last()
end

local function test_build_task()
   rec.clear()
   local extra = Builder.build_extra({
      dockerfile = "Dockerfile.dev",
      target = "runtime",
      nocache = true,
      pull = true,
      buildargs = { MSG = "hi" },
   })
   harness.is_true(extra ~= nil, "build_extra non-nil")
   harness.eq(extra.dockerfile, "Dockerfile.dev", "build_extra dockerfile")
   harness.eq(extra.target, "runtime", "build_extra target")
   harness.eq(extra.nocache, true, "build_extra nocache")
   harness.eq(extra.pull, true, "build_extra pull")
   harness.is_true(type(extra.buildargs) == "string", "buildargs JSON-encoded string")

   Builder.build_task("./ctx", "img:1", extra)
   local c = last()
   harness.eq(c.kind, "buildkit_task", "build_task uses buildkit_task")
   harness.eq(c.path, "./ctx", "build context path")
end

local function test_prune()
   rec.clear()
   Builder.prune_task({ all = true, keep_storage = "1GB" })
   local c = last()
   harness.contains(c.path, "/build/prune", "prune path")
   harness.contains(c.path, "all=true", "prune all")
   harness.contains(c.path, "keepstorage=", "prune keepstorage")
   harness.eq(c.method, "POST", "prune POST")
end

local function test_build_progress()
   package.loaded["docker.build_progress"] = nil
   local bp = require("docker.build_progress")

   bp.reset("img:test")
   harness.is_true(true, "reset does not error")

   -- Inactive report should not suppress
   local r0 = bp.report(nil)
   harness.eq(r0, 0, "nil rec returns 0")

   -- After reset, BuildKit note events suppress default printer
   local r1 = bp.report({
      level = "note",
      details = { kind = "vertex", phase = "start", digest = "sha256:abc", name = "RUN echo", step = 1 },
   })
   harness.eq(r1, 1, "vertex note returns 1 (suppress default)")

   local r2 = bp.report({
      level = "note",
      details = { kind = "log", data = "hello" },
   })
   harness.eq(r2, 1, "log note returns 1")

   local r3 = bp.report({
      level = "note",
      details = { kind = "image_id", id = "sha256:deadbeef" },
   })
   harness.eq(r3, 1, "image_id note returns 1")

   local r4 = bp.report({ level = "error", details = { kind = "vertex" } })
   harness.eq(r4, 0, "non-note level returns 0")

   bp.finish("img:test")
   harness.is_true(true, "finish does not error")
end

test_build_task()
test_prune()
test_build_progress()

return harness
