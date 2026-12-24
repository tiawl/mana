-- Custom task depending on more than two upstream tasks (multi-input DAG).

function build:hello()
    local build_data = { sent = "to run context" }
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local hello_world = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
        io.stderr:write("Hello world !\n")
        io.stderr:write(build_data.sent.."\n")
        return {
            hello = "world"
        }
    end, build_data)
    hello_world:depends_on(get_docker_version)
end
