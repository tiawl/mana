-- report() returns 1 (handled): mana must not print the default ZON record.
-- Custom marker lines prove the callback ran for process exit.

function report(rec)
  if rec.level == "exit" then
    io.stderr:write("HANDLED_EXIT:" .. tostring(rec.exit_code) .. "\n")
    return 1
  end
  io.stderr:write("HANDLED:" .. tostring(rec.level) .. ":" .. tostring(rec.id) .. "\n")
  return 1
end

function run:hello()
  io.stderr:write("hello-ok\n")
  return { hello = "world" }
end

function build:hello()
  local hello_world = mana.build.add_custom_task(run.hello, nil)
end
