-- Task-failure isolation:
--   * boom fails (unsupported key type)
--   * ok_sibling still runs (sibling continues)
--   * after_boom depends on boom and must be skipped
--   * process exits with code 1 and TaskGraphSummary is reported

function run:boom()
  return { [true] = "bad-key" }
end

function run:ok_sibling()
  io.stderr:write("sibling-ran\n")
  return { ok = true }
end

function run:after_boom()
  -- Must not run: dependency failed.
  io.stderr:write("after-boom-should-not-run\n")
  return { leaked = true }
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local ok_sibling = mana.build.add_custom_task(run.ok_sibling, nil)
  local after_boom = mana.build.add_custom_task(run.after_boom, nil)
  after_boom:depends_on(boom)
end
