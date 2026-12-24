-- Custom task that exercises Docker-related helpers from the run context.

function run:hello(build_data)
    io.stderr:write(mana.run.call_docker_rest("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)[1].Platform.Name .. "\n")
    return {
        hello = "world"
    }
end

function build:hello()
    local version = mana.build.add_custom_task(run.hello, nil)
end
