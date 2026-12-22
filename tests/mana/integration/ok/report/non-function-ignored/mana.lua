-- A non-function global `report` must be ignored (default ZON path).
-- Successful graph -> exit 0.

report = "not a function"

function run:hello()
  io.stderr:write("plain-ok\n")
  return { hello = "world" }
end

function build:hello()
  local hello_world = mana.build.add_custom_task(run.hello, nil)
end
