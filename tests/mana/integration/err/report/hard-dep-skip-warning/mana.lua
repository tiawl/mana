-- Hard dependency: after_boom must NOT run; TaskSkippedDueToDependency is warned.

function run:boom()
  error("intentional-hard-fail")
end

function run:after_boom()
  io.stderr:write("after-boom-should-not-run\n")
  return { leaked = true }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local after_boom = mana.build.add_custom_task(run.after_boom, nil)
  after_boom:depends_on(boom)
end
