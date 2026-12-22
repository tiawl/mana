-- If report() itself errors, mana must fall back to the default printer
-- and still complete aggregation (no infinite recursion).

function report(rec)
  error("callback-blew-up:" .. tostring(rec.level))
end

function run:boom()
  return { [true] = "bad" }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
end
