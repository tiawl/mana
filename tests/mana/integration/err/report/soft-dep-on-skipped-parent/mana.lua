-- root fails -> mid is hard-skipped (skipped) -> leaf is soft on mid and still runs.
-- leaf must see mid.status == "skipped" and an error_id.

function run:root()
  error("root-down")
end

function run:mid()
  io.stderr:write("mid-should-not-run\n")
  return {}
end

function build:hello()
  local root = mana.build.add_custom_task(run.root, nil)
  local mid = mana.build.add_custom_task(run.mid, nil)
  local leaf = mana.build.add_custom_task(function(self, build_data)
    if mid.status ~= "skipped" then
      error("expected mid skipped, got " .. tostring(mid.status))
    end
    if mid.error_id == nil then
      error("expected error_id on skipped status")
    end
    io.stderr:write("LEAF_ON_SKIPPED " .. mid.status .. " " .. tostring(mid.error_id) .. "\n")
    return {}
  end, nil)
  mid:depends_on(root)
  leaf:runs_after(mid)
end
