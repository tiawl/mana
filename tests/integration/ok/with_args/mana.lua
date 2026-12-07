function run:getPlatform(outputs, build_data)
    io.stderr:write(outputs.get_docker_version[1].Platform.Name .. "\n")
end

function build:getPlatform()
    newDockerRestTask("get_docker_version", self.argv[1], self.argv[2], self.argv[3], JSON_EMPTY_OBJECT)
    newCustomTask("get_platform", run.getPlatform, nil)
    taskDependsOn("get_platform", "get_docker_version")
    newDockerBuildkitTask("build_base", self.argv[1], self.argv[4], "base:latest", JSON_EMPTY_OBJECT)
end
