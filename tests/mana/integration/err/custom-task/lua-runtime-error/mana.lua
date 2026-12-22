-- Custom task raises a plain Lua runtime error (concatenating a table with a
-- string).  Task is marked failed; pool thread is replaced on closeThread
-- failure so the graph can still aggregate TaskGraphSummary.

function run:hello(build_data)
    io.stderr:write(({}).."\n")
    return {
        hello = "world"
    }
end

function build:hello()
    local hello = mana.build.add_custom_task(run.hello, nil)
end
