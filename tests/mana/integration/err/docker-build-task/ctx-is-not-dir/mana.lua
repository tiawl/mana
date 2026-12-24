-- Docker BuildKit task whose build context path is a file, not a directory.
-- Expects CtxIsNotDir (process-level / request validation error).

function build:buildImageBase()
    local build_base = mana.build.add_docker_buildkit_task("v1.56", arg[1], "base:latest", mana.json.EMPTY_OBJECT)
end
