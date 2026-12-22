-- Same failed parent: hard child skipped, soft child runs.

function run:boom()
  return { [true] = "bad" }
end

function run:hard_child()
  io.stderr:write("hard-child-should-not-run\n")
  return {}
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local hard_child = mana.build.add_custom_task(run.hard_child, nil)
  local soft_child = mana.build.add_custom_task(function(self, build_data)
    if boom.status ~= "failed" then
      error("soft_child expected boom failed")
    end
    io.stderr:write("soft-child-ran\n")
    return { ok = true }
  end, nil)
  hard_child:depends_on(boom)
  soft_child:runs_after(boom)
end
