-- Task-scoped failure: custom task returns a table with a non-string key.
-- Under isolation this marks the task failed (report.fail with
-- RunContextUnsupportedLuaKeyType) and still emits TaskGraphSummary.

function run:hello(build_data)
    io.stderr:write("Hello world !\n")
    return { [true] = "value" }
end

function build:hello()
    local hello_world = mana.build.add_custom_task(run.hello, nil)
end
