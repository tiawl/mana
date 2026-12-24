-- Soft dependency: after_boom still runs when boom fails and can read
-- boom.status / boom.error_id. Process still exits 1.

function run:boom()
  return { [true] = "bad-key" }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local after_boom = mana.build.add_custom_task(function(self, build_data)
    if boom.status ~= "failed" then
      error("expected boom.status == failed, got " .. tostring(boom.status))
    end
    if boom.error_id == nil or boom.error_id == "" then
      error("expected boom.error_id to be set")
    end
    io.stderr:write("SOFT_RAN status=" .. boom.status .. " error_id=" .. tostring(boom.error_id) .. "\n")
    -- boom.output is mana.json.NULL for a failed dependency
    return { saw_null = (boom.output == mana.json.NULL) or (boom.output == nil) }
  end, nil)
  after_boom:runs_after(boom)
end
