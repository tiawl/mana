-- Unknown key in hijack_opts should raise a structured Lua error.
function build:hello()
    mana.build.add_docker_rest_hijack_task(
        "v1.56",
        "/containers/x/attach",
        "POST",
        mana.json.EMPTY_OBJECT,
        { mode = "session", not_a_real_key = true }
    )
end
