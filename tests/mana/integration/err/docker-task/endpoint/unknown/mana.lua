-- Docker REST task against an unknown/invalid endpoint; exercises error
-- surfacing from the Docker client without aborting unrelated paths.

function build:getPlatform()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/unknown", "GET", mana.json.EMPTY_OBJECT)
    local get_platform = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
    end, nil)
    get_platform:depends_on(get_docker_version)
end
