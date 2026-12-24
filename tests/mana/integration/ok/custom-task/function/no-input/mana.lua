-- Custom task with no dependency inputs; depends only on a Docker version
-- fetch for ordering.  Prints a greeting and returns a small JSON object.

function run:hello()
    io.stderr:write("Hello world !\n")
    return {
        hello = "world"
    }
end

function build:hello()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local hello_world = mana.build.add_custom_task(run.hello, nil)
    hello_world:depends_on(get_docker_version)
end
