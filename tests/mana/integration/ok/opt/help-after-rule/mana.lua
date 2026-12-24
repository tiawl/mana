-- --help appears after the rule name; help should still win (exit info).

function build:getPlatform()
    io.stderr:write(arg[1] .. "\n")
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local get_platform = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
    end, nil)
    get_platform:depends_on(get_docker_version)
end
