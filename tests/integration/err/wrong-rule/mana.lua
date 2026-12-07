function run:getPlatform(outputs, build_data)
    io.stderr:write(outputs.get_docker_version[1].Platform.Name .. "\n")
end

function build:get-platform()
    newDockerRestTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    newCustomTask("get_platform", run.getPlatform, nil)
    taskDependsOn("get_platform", "get_docker_version")
end
