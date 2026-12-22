-- Task.status / Task.error_id are readable on a soft-dependency parent.

function run:boom()
  return { [true] = "x" }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local check = mana.build.add_custom_task(function(self, build_data)
    if boom.status ~= "failed" then
      error("expected boom.status failed, got " .. tostring(boom.status))
    end
    if boom.error_id == nil or boom.error_id == "" then
      error("expected boom.error_id")
    end
    io.stderr:write("STATUSES_OK " .. boom.status .. " " .. tostring(boom.error_id) .. "\n")
    return {}
  end, nil)
  check:runs_after(boom)
end
