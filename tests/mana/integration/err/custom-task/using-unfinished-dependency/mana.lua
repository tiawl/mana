-- Dependency order is inverted: get_docker_version depends on hello_world,
-- so hello_world runs first without the Docker version output and errors when
-- indexing it.  Task-scoped Lua runtime failure under isolation.

function build:hello()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local hello_world = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
        return {
            hello = "world"
        }
    end, nil)
    -- intentional inversion: version waits on hello instead of the reverse
    get_docker_version:depends_on(hello_world)
end
