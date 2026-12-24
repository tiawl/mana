-- Documents that the specialised raw entry point is bound and callable.
-- Avoid scheduling a real raw/body-file request here: that requires a valid
-- tar on disk and would fail the graph. Shape is covered by unit source checks
-- and by the specialised function existing in the build context.
function build:hello()
    local version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local after = mana.build.add_custom_task(function()
        -- Ensure the specialised symbols exist on mana.run (rebound in run context).
        assert(type(mana.run.call_docker_rest_raw) == "function", "call_docker_rest_raw missing")
        assert(type(mana.run.call_docker_rest_hijack) == "function", "call_docker_rest_hijack missing")
        io.stderr:write("docker-rest-raw shape ok\n")
    end, nil)
    after:depends_on(version)
end
