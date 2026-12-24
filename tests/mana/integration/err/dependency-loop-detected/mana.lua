-- Task dependency graph contains a cycle.
-- Expects a dependency-loop error at build time.

function build:getPlatform()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    get_docker_version:depends_on(get_docker_version)
end
