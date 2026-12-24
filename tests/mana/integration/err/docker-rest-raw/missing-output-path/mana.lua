-- Missing required output_path for the raw specialised function should error at call time.
function build:hello()
    -- Intentionally wrong arity: no output_path
    mana.build.add_docker_rest_raw_task("v1.56", "/images/alpine/get", "GET", mana.json.EMPTY_OBJECT)
end
