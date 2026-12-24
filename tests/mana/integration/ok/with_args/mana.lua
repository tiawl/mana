-- Happy path with extra CLI arguments forwarded into the build context.

function build:getPlatform()
    local get_docker_version = mana.build.add_docker_rest_task(arg[1], arg[2], arg[3], mana.json.EMPTY_OBJECT)
    local get_platform = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
    end, nil)
    get_platform:depends_on(get_docker_version)
    local build_base = mana.build.add_docker_buildkit_task(arg[1], arg[4], "base:latest", mana.json.EMPTY_OBJECT)
end
