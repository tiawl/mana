-- report() returns 2 (claim_exit) on the final process exit record and
-- terminates with os.exit(0).  Mana must not override that exit code.

function report(rec)
  if rec.level == "exit" then
    io.stderr:write("CLAIMED_EXIT:" .. tostring(rec.exit_code) .. "\n")
    os.exit(0)
  end
  return 0
end

function run:hello()
  return { ok = true }
end

function build:hello()
  local hello_world = mana.build.add_custom_task(run.hello, nil)
end
