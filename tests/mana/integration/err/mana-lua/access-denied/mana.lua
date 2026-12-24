-- mana.lua exists but is not readable (permission denied).
-- Expects ScriptAccessDenied.

function build:getPlatform()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local get_platform = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
    end, nil)
    get_platform:depends_on(get_docker_version)
end
