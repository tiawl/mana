-- Task-scoped failure: custom task returns a Lua function (unsupported JSON
-- type).  Isolated as task failed + TaskGraphSummary; error id remains
-- RunContextUnsupportedLuaType.

function dummy() end

function run:hello(build_data)
    io.stderr:write("Hello world !\n")
    return dummy
end

function build:hello()
    local hello_world = mana.build.add_custom_task(run.hello, nil)
end
