-- report() returns 0 (default): mana keeps the ZON printer.
-- Failure path still surfaces RunContextUnsupportedLuaKeyType (or TaskGraphSummary).

function report(rec)
  io.stderr:write("DEFAULT_CB:" .. tostring(rec.level) .. "\n")
  return 0
end

function run:boom()
  return { [true] = "bad" }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
end
