-- Documents that the specialised hijack entry point is bound and callable.
-- Do not schedule a real attach against a nonexistent container: that fails the
-- graph. Shape is covered by unit source checks and by the symbol existing.
function build:hello()
    local version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local after = mana.build.add_custom_task(function()
        assert(type(mana.run.call_docker_rest_hijack) == "function", "call_docker_rest_hijack missing")
        assert(type(mana.run.call_docker_rest_raw) == "function", "call_docker_rest_raw missing")
        io.stderr:write("docker-rest-hijack shape ok\n")
    end, nil)
    after:depends_on(version)
end
