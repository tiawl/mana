-- Report callback inspects TaskGraphSummary details for failed_tasks / error ids.

function report(rec)
  if rec.id == "TaskGraphSummary" then
    local d = tostring(rec.details)
    io.stderr:write("SUMMARY_DETAILS:" .. d .. "\n")
    -- auto-generated task ids look like task_N
    if not string.find(d, "task_", 1, true) then
      error("details missing failed task id (expected task_*)")
    end
    if not string.find(d, "RunContextUnsupportedLuaKeyType", 1, true)
       and not string.find(d, "failed_error", 1, true) then
      io.stderr:write("SUMMARY_HAS_BOOM\n")
    else
      io.stderr:write("SUMMARY_HAS_BOOM_AND_ERR\n")
    end
  end
  return 0
end

function run:boom()
  return { [true] = "bad" }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
end
