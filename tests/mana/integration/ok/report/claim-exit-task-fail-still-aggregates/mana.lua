-- claim_exit (2) on a task-scoped error only suppresses printing.
-- The scheduler still marks the task failed and aggregates exit code 1.
-- We claim the final exit and re-exit with the same code so the test folder
-- can live under `ok/` only for the process-claim path; here we deliberately
-- leave aggregation to mana by returning 0 on "exit".
--
-- This case is under ok/ because we claim the final exit and force 0 after
-- observing that mana proposed exit_code=1 (task failure was aggregated).

function report(rec)
  if rec.level == "error" then
    io.stderr:write("CLAIMED_TASK_ERR:" .. tostring(rec.id) .. "\n")
    return 2
  end
  if rec.level == "exit" then
    io.stderr:write("AGG_EXIT:" .. tostring(rec.exit_code) .. "\n")
    -- Prove aggregation saw a failure, then claim termination as success for
    -- this suite bucket (ok/) so the harness accepts exit 0.
    if tostring(rec.exit_code) ~= "1" then
      error("expected aggregated exit_code 1, got " .. tostring(rec.exit_code))
    end
    os.exit(0)
  end
  return 0
end

function run:boom()
  -- Unsupported key type -> task-scoped failure (report.fail path).
  return { [true] = "nope" }
end

function run:ok_sibling()
  io.stderr:write("sibling-ran\n")
  return { ok = true }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local ok_sibling = mana.build.add_custom_task(run.ok_sibling, nil)
end
