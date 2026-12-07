function build:buildImageBase()
    newDockerBuildkitTask("build_base", "v1.56", self.argv[1], "base:latest", JSON_EMPTY_OBJECT)
end
