-- A fails -> B hard-dep skipped -> C hard-dep on B also skipped.

function run:a()
  error("root-fail")
end

function run:b()
  io.stderr:write("b-should-not-run\n")
  return {}
end

function run:c()
  io.stderr:write("c-should-not-run\n")
  return {}
end

function build:hello()
  local a = mana.build.add_custom_task(run.a, nil)
  local b = mana.build.add_custom_task(run.b, nil)
  local c = mana.build.add_custom_task(run.c, nil)
  b:depends_on(a)
  c:depends_on(b)
end
