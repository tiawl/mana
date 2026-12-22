-- Two independent tasks both fail; summary must cover both; siblings not blocked.

function run:boom_a()
  return { [true] = "a" }
end

function run:boom_b()
  error("b-fail")
end

function run:ok_sibling()
  io.stderr:write("sibling-ran\n")
  return { ok = true }
end

function build:hello()
  local boom_a = mana.build.add_custom_task(run.boom_a, nil)
  local boom_b = mana.build.add_custom_task(run.boom_b, nil)
  local ok_sibling = mana.build.add_custom_task(run.ok_sibling, nil)
end
