-- Explicit sibling proof: stderr must contain sibling-ran even though boom fails.
-- Harness only checks error id; sibling side-effect is validated via stderrMatch
-- when we also match TaskGraphSummary through .err.

function run:boom()
  error("intentional-lua-error")
end

function run:ok_sibling()
  io.stderr:write("sibling-ran\n")
  return { ok = true }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local ok_sibling = mana.build.add_custom_task(run.ok_sibling, nil)
end
