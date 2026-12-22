-- Soft dep runs after failure, recovers, and claim_exit forces process exit 0
-- after verifying mana aggregated exit_code=1.

function report(rec)
  if rec.level == "exit" then
    io.stderr:write("AGG_EXIT:" .. tostring(rec.exit_code) .. "\n")
    if tostring(rec.exit_code) ~= "1" then
      error("expected aggregated exit_code 1, got " .. tostring(rec.exit_code))
    end
    os.exit(0)
  end
  return 0
end

function run:boom()
  error("recoverable")
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local recover = mana.build.add_custom_task(function(self, build_data)
    if boom.status ~= "failed" then
      error("recover expected boom failed")
    end
    io.stderr:write("RECOVERED error_id=" .. tostring(boom.error_id) .. "\n")
    return { recovered = true }
  end, nil)
  recover:runs_after(boom)
end
