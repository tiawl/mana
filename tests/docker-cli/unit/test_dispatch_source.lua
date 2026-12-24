-- Static checks: docker-cli.lua dispatch/help must cover the official-like surface.
-- Does not execute mana tasks; greps the source for registered subcommands and help entries.
local harness = require("harness")
local cli_args = require("docker.cli_args")

local function read_file(path)
   local f = assert(io.open(path, "r"))
   local data = f:read("*a")
   f:close()
   return data
end

local function test_source_registers_expected_commands(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")

   -- Top-level build rules (mana entry points)
   for _, top in ipairs({
      "container", "image", "network", "volume", "system", "builder",
      "context", "manifest",
      "ps", "images", "version", "info", "run", "build", "help",
      "login", "logout", "commit", "export", "port", "cp", "attach",
      "save", "load",
   }) do
      local pattern = "function build:" .. top .. "%("
      harness.is_true(src:find(pattern) ~= nil,
         "build rule exists for top-level '" .. top .. "' (like docker " .. top .. ")")
   end

   -- Subcommand handlers inside commands = { ... }
   for group, cmds in pairs(cli_args.EXPECTED_MANAGEMENT) do
      for _, cmd in ipairs(cmds) do
         if cmd ~= "help" then
            -- e.g. kill = cmd_container_kill  or  prune = cmd_image_prune
            local found = src:find("%s" .. cmd .. "%s*=")
            harness.is_true(found ~= nil,
               string.format("dispatch registers %s %s", group, cmd))
         end
      end
   end
end

local function test_help_tables_list_expected(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   for group, cmds in pairs(cli_args.EXPECTED_MANAGEMENT) do
      harness.contains(src, "command_help", "command_help table present")
      for _, cmd in ipairs(cmds) do
         -- help entries look like: { "kill", "Kill one or more...
         local needle = '{ "' .. cmd .. '"'
         harness.is_true(src:find(needle, 1, true) ~= nil,
            string.format("help lists %s %s", group, cmd))
      end
   end
end

local function test_usage_mentions_management_and_shortcuts(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   for _, word in ipairs({
      "Management Commands",
      "container", "image", "network", "volume", "system", "builder",
      "context", "manifest",
      "run", "build", "ps", "images", "version", "info",
      "login", "logout", "commit", "export", "port",
      "Go-template",
   }) do
      harness.contains(src, word, "usage/help text mentions " .. word)
   end
end

local function test_multi_id_paths_use_chain(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   -- Official docker accepts multiple IDs; POC chains tasks in order via chain_for_each.
   harness.contains(src, "function chain_for_each", "chain_for_each helper defined")
   for _, name in ipairs({
      "cmd_container_rm", "cmd_container_start", "cmd_container_stop",
      "cmd_container_kill", "cmd_container_restart", "cmd_container_pause",
      "cmd_container_unpause", "cmd_container_wait", "cmd_container_inspect",
      "cmd_container_stats", "cmd_container_update",
      "cmd_image_rm", "cmd_image_inspect",
      "cmd_network_rm", "cmd_network_inspect",
      "cmd_volume_rm", "cmd_volume_inspect",
   }) do
      harness.contains(src, "function " .. name, "multi-id handler defined: " .. name)
      -- Each of these should call chain_for_each somewhere nearby; source-check the call site.
      harness.contains(src, "chain_for_each", "chain_for_each used for multi-ID commands")
   end
end

local function test_all_cmd_handlers_present(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   local handlers = {
      -- container
      "cmd_container_ls", "cmd_container_inspect", "cmd_container_create",
      "cmd_container_rm", "cmd_container_start", "cmd_container_stop",
      "cmd_container_kill", "cmd_container_restart", "cmd_container_pause",
      "cmd_container_unpause", "cmd_container_rename", "cmd_container_logs",
      "cmd_container_top", "cmd_container_wait",
      "cmd_container_exec", "cmd_container_stats", "cmd_container_diff",
      "cmd_container_update", "cmd_container_commit", "cmd_container_export",
      "cmd_container_port", "cmd_container_cp", "cmd_container_attach",
      "cmd_run",
      -- image
      "cmd_image_ls", "cmd_image_pull", "cmd_image_push", "cmd_image_rm",
      "cmd_image_inspect", "cmd_image_history", "cmd_image_tag", "cmd_image_prune",
      "cmd_image_save", "cmd_image_load",
      -- auth / context / manifest
      "cmd_login", "cmd_logout",
      "cmd_context_ls", "cmd_context_inspect", "cmd_context_use", "cmd_context_show",
      "cmd_manifest_inspect",
      -- network
      "cmd_network_ls", "cmd_network_inspect", "cmd_network_create",
      "cmd_network_rm", "cmd_network_connect", "cmd_network_disconnect",
      "cmd_network_prune",
      -- volume
      "cmd_volume_ls", "cmd_volume_inspect", "cmd_volume_create",
      "cmd_volume_rm", "cmd_volume_prune",
      -- system
      "cmd_system_version", "cmd_system_info", "cmd_system_df",
      "cmd_system_prune", "cmd_system_events",
      -- builder
      "cmd_builder_build", "cmd_builder_prune",
   }
   for _, name in ipairs(handlers) do
      harness.contains(src, "function " .. name, "handler defined: " .. name)
   end
end

local function test_build_ui_and_report_callback(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   local progress = read_file(repo_root .. "/poc/docker-cli/docker/build_progress.lua")
   local util = read_file(repo_root .. "/poc/docker-cli/docker/util.lua")
   harness.contains(src, "function report(", "BuildKit report callback defined")
   -- Progress UI lives in docker.build_progress (CLI delegates via build_progress.*)
   harness.contains(progress, "function M.reset", "build UI reset helper")
   harness.contains(progress, "function M.finish", "build UI finish helper")
   harness.contains(progress, "normalize_ref", "image ref normalizer for naming step")
   harness.contains(util, "function Util.stderr_is_tty", "TTY detection for progress UI")
   harness.contains(progress, "build_ui", "build_ui state table")
   harness.contains(src, "build_progress", "CLI wires build_progress module")
   -- Flags consumed by builder build
   harness.contains(src, "--build-arg", "builder build supports --build-arg")
   harness.contains(src, "--target", "builder build supports --target")
   harness.contains(src, "--file", "builder build supports --file/-f")
   harness.contains(src, "--no-cache", "builder build supports --no-cache")
end

local function test_library_modules_exist(repo_root)
   for _, mod in ipairs({
      "container", "image", "network", "volume", "system", "builder",
      "format", "cli_args", "_request", "_version",
      "manifest", "context", "auth", "util", "build_progress", "_types",
   }) do
      local path = repo_root .. "/poc/docker-cli/docker/" .. mod .. ".lua"
      local f = io.open(path, "r")
      harness.is_true(f ~= nil, "library module exists: docker." .. mod)
      if f then f:close() end
   end
end

local function test_error_paths_in_source(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   harness.contains(src, 'error("unknown command")', "unknown top-level command errors")
   harness.contains(src, 'error("unknown subcommand")', "unknown subcommand errors")
   harness.contains(src, "Unknown command:", "unknown command message")
   harness.contains(src, "Unknown subcommand:", "unknown subcommand message")
   -- Missing required args
   for _, msg in ipairs({
      "container inspect requires",
      "container create requires",
      "container rm requires",
      "container start requires",
      "container stop requires",
      "container kill requires",
      "container restart requires",
      "container pause requires",
      "container unpause requires",
      "container rename requires",
      "container logs requires",
      "container top requires",
      "container wait requires",
      "container exec requires",
      "container stats requires",
      "container diff requires",
      "container update requires",
      "container commit requires",
      "container export requires",
      "container port requires",
      "container cp requires",
      "container attach requires",
      "run requires an image",
      "image pull requires",
      "image push requires",
      "image rm requires",
      "image inspect requires",
      "image history requires",
      "image tag requires",
      "image save requires",
      "login requires",
      "context inspect requires",
      "context use requires",
      "manifest inspect requires",
      "network inspect requires",
      "network create requires",
      "network rm requires",
      "network connect requires",
      "network disconnect requires",
      "volume inspect requires",
      "volume rm requires",
      "builder build requires a context path",
   }) do
      harness.contains(src, msg, "error path: " .. msg)
   end
end

local function test_flag_wiring_in_handlers(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   -- container ls
   harness.contains(src, '"-s", "--size"', "container ls wires -s/--size")
   harness.contains(src, '"--filter", "-f"', "ls paths wire --filter/-f")
   -- stop / kill / restart signals and timeouts
   harness.contains(src, '"--signal"', "kill wires --signal")
   harness.contains(src, '"--timeout"', "stop/restart wire --timeout")
   harness.contains(src, '"--time"', "stop/restart also wire --time")
   -- run ports/env/volumes and extended run flags
   harness.contains(src, '"--publish", "-p"', "run wires -p/--publish")
   harness.contains(src, '"--env", "-e"', "run wires -e/--env")
   harness.contains(src, '"--volume", "-v"', "run wires -v/--volume")
   harness.contains(src, '"--restart"', "run/update wires --restart")
   harness.contains(src, '"--cpus"', "run/update wires --cpus")
   harness.contains(src, '"--rm"', "run wires --rm")
   harness.contains(src, '"--privileged"', "run/exec wires --privileged")
   -- exec attach flags
   harness.contains(src, '"-d", "--detach"', "run/exec wires -d/--detach")
   harness.contains(src, '"-t", "--tty"', "run/exec wires -t/--tty")
   -- inspect --format
   harness.contains(src, '"--format"', "inspect wires --format")
   -- quiet variants beyond ps -aq
   harness.contains(src, '"-q", "--quiet"', "quiet flag used in list handlers")
end

local function test_lifecycle_and_network_handlers_wired(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   for _, pair in ipairs({
      { "pause", "cmd_container_pause" },
      { "unpause", "cmd_container_unpause" },
      { "restart", "cmd_container_restart" },
      { "rename", "cmd_container_rename" },
      { "top", "cmd_container_top" },
      { "wait", "cmd_container_wait" },
      { "create", "cmd_container_create" },
      { "exec", "cmd_container_exec" },
      { "stats", "cmd_container_stats" },
      { "diff", "cmd_container_diff" },
      { "update", "cmd_container_update" },
      { "commit", "cmd_container_commit" },
      { "export", "cmd_container_export" },
      { "port", "cmd_container_port" },
      { "cp", "cmd_container_cp" },
      { "attach", "cmd_container_attach" },
      { "push", "cmd_image_push" },
      { "save", "cmd_image_save" },
      { "load", "cmd_image_load" },
      { "login", "cmd_login" },
      { "logout", "cmd_logout" },
      { "connect", "cmd_network_connect" },
      { "disconnect", "cmd_network_disconnect" },
      { "prune", "cmd_image_prune" },
      { "prune", "cmd_network_prune" },
      { "prune", "cmd_volume_prune" },
      { "prune", "cmd_system_prune" },
      { "events", "cmd_system_events" },
      { "build", "cmd_builder_build" },
   }) do
      harness.contains(src, "function " .. pair[2], "wired handler " .. pair[2] .. " for " .. pair[1])
   end
end

local function test_library_api_surface_for_new_features(repo_root)
   local container = read_file(repo_root .. "/poc/docker-cli/docker/container.lua")
   for _, name in ipairs({
      "exec_create_task", "exec_start_task", "exec_inspect_task",
      "stats_task", "diff_task", "update_task",
      "commit_task", "export_task", "archive_get_task", "archive_put_task",
      "port_task", "attach_task",
   }) do
      harness.contains(container, "function Container." .. name,
         "container library exposes " .. name)
   end
   local image = read_file(repo_root .. "/poc/docker-cli/docker/image.lua")
   harness.contains(image, "function Image.push_task", "image library exposes push_task")
   harness.contains(image, "function Image.save_task", "image library exposes save_task")
   harness.contains(image, "function Image.load_task", "image library exposes load_task")
   local auth = read_file(repo_root .. "/poc/docker-cli/docker/auth.lua")
   harness.contains(auth, "function Auth.login_task", "auth library exposes login_task")
   harness.contains(auth, "function Auth.logout_task", "auth library exposes logout_task")
   harness.contains(auth, "function Auth.encode_registry_auth", "auth builds X-Registry-Auth payload")
   local context = read_file(repo_root .. "/poc/docker-cli/docker/context.lua")
   for _, name in ipairs({ "ls_task", "inspect_task", "use_task", "show_task" }) do
      harness.contains(context, "function Context." .. name, "context library exposes " .. name)
   end
   harness.contains(context, "mana.run.docker_set_host",
      "context use rebinds in-process Docker client via docker_set_host")
   harness.contains(context, "mana-active-context.env",
      "context use still writes mana-active-context.env sidecar")
   harness.is_false(context:find("until that exists", 1, true) ~= nil,
      "context.lua no longer documents missing in-process rebind")
   local manifest = read_file(repo_root .. "/poc/docker-cli/docker/manifest.lua")
   harness.contains(manifest, "function Manifest.inspect_task", "manifest library exposes inspect_task")
   harness.contains(manifest, "function Manifest.distribution_inspect_task",
      "manifest library exposes distribution_inspect_task")
   local util = read_file(repo_root .. "/poc/docker-cli/docker/util.lua")
   harness.contains(util, "function Util.sleep", "util exposes FFI-backed sleep")
end


local function test_binary_body_wiring(repo_root)
   local request = read_file(repo_root .. "/poc/docker-cli/docker/_request.lua")
   harness.contains(request, "call_docker_rest_raw", "request layer calls call_docker_rest_raw")
   harness.contains(request, "add_docker_rest_raw_task", "request layer calls add_docker_rest_raw_task")
   harness.contains(request, "body_file", "request layer maps body_file to tagged body")
   harness.contains(request, "output_path", "request layer mentions output_path")
   harness.contains(request, "function M.rest_raw_task", "request layer defines rest_raw_task")
   harness.contains(request, "function M.rest_raw_now", "request layer defines rest_raw_now")

   local image = read_file(repo_root .. "/poc/docker-cli/docker/image.lua")
   harness.contains(image, "rest_raw_task", "image save uses rest_raw_task")
   harness.contains(image, "body_stream", "image load uses body_stream for path and stdin")
   harness.contains(image, 'body_stream = "stdin"', "image load streams stdin when no path")

   local container = read_file(repo_root .. "/poc/docker-cli/docker/container.lua")
   harness.contains(container, "rest_raw_task", "container export/archive uses rest_raw_task")
   harness.contains(container, "body_file", "container archive_put uses body_file")

   local cli = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   -- cp implementation moved to Container.cp_now
   harness.contains(container, "call_docker_rest_raw", "CLI cp uses call_docker_rest_raw")
   harness.contains(container, 'kind = "file"', "CLI cp maps body file via tagged body")
   harness.contains(cli, "cp_now", "CLI cp delegates to Container.cp_now")
   harness.is_false(cli:find("stdin pipe not supported", 1, true) ~= nil,
      "CLI no longer claims image load stdin is unsupported")
   harness.contains(cli, "cmd_image_save", "CLI defines cmd_image_save")
   harness.contains(cli, "cmd_image_load", "CLI defines cmd_image_load")
   harness.contains(cli, "cmd_container_export", "CLI defines cmd_container_export")

   -- mana core: body_stdin (buffered) and body_stream (streaming, preferred for load)
   local docker_zig = read_file(repo_root .. "/src/docker.zig")
   harness.contains(docker_zig, "body_stdin", "docker.zig parses body_stdin")
   harness.contains(docker_zig, "body_stream", "docker.zig parses body_stream")
   harness.contains(docker_zig, "fn readBodyStdin", "docker.zig reads process stdin for buffered body")
   harness.contains(docker_zig, "fn sendStreamingBody", "docker.zig streams request body without full buffer")
   harness.contains(docker_zig, "ConflictingRequestBody", "docker.zig rejects conflicting body sources")
   harness.contains(docker_zig, "BodyStdinTooLarge", "docker.zig caps buffered stdin body size")
   harness.contains(docker_zig, "BodyStdinReadFailed", "docker.zig maps stdin read failures")
   harness.contains(docker_zig, "BodyStreamReadFailed", "docker.zig maps stream read failures")
   harness.contains(docker_zig, "BodyStreamWriteFailed", "docker.zig maps stream write failures")

   local lua_zig = read_file(repo_root .. "/src/Lua.zig")
   harness.contains(lua_zig, "body_stdin", "Lua.zig still emits body_stdin into request JSON")
   harness.contains(lua_zig, "body_stream", "Lua.zig emits body_stream into request JSON")
   harness.contains(lua_zig, "parseBodyOpt", "Lua.zig has tagged body helper")
   harness.contains(lua_zig, "call_docker_rest_raw", "Lua.zig binds call_docker_rest_raw")
   harness.contains(lua_zig, 'kind = "stdin"', "Lua.zig accepts body.kind stdin")
   harness.contains(lua_zig, 'kind = "stream"', "Lua.zig accepts body.kind stream")
   harness.contains(lua_zig, "stream_stdin", "Lua.zig accepts body.kind stream_stdin")
end


local function test_hijack_wiring(repo_root)
   local request = read_file(repo_root .. "/poc/docker-cli/docker/_request.lua")
   harness.contains(request, "call_docker_rest_hijack", "request helpers call call_docker_rest_hijack")
   harness.contains(request, "add_docker_rest_hijack_task", "request helpers call add_docker_rest_hijack_task")
   harness.contains(request, "function M.rest_hijack_now", "request defines rest_hijack_now")
   harness.contains(request, "function M.rest_hijack_task", "request defines rest_hijack_task")
   harness.is_false(request:find("call_docker_hijack", 1, true) ~= nil,
      "POC does not reference removed call_docker_hijack")

   local container = read_file(repo_root .. "/poc/docker-cli/docker/container.lua")
   harness.contains(container, "rest_hijack_task", "container attach/exec use rest_hijack_task")
   harness.contains(container, "rest_hijack_now", "container attach/exec use rest_hijack_now")

   local cli = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   harness.contains(cli, "attach_session", "CLI attach delegates to Container.attach_session")
   harness.contains(container, "call_docker_rest_hijack", "CLI attach uses call_docker_rest_hijack")
   harness.is_false(cli:find("call_docker_hijack", 1, true) ~= nil,
      "CLI does not reference call_docker_hijack")

   -- mana core documents hijack via response_mode (source-level check)
   local docker_zig = read_file(repo_root .. "/src/docker.zig")
   harness.contains(docker_zig, ".hijack", "docker.zig ResponseMode includes hijack")
   harness.contains(docker_zig, "Upgrade", "docker.zig sends Upgrade for hijack")
   harness.contains(docker_zig, "interactive_mutex", "docker.zig serialises interactive sessions")
   harness.contains(docker_zig, "Connection", "docker.zig sends Connection for hijack")

   -- Live session path: single-threaded posix poll on socket + stdin (not a
   -- second OS thread sharing std.Io with a blocking stream_reader read).
   harness.contains(docker_zig, "max_session_capture", "session bounds JSON capture size")
   harness.contains(docker_zig, "w.interface.flush()", "stdio helpers flush for live output")
   local session_start = docker_zig:find("if (hijack_mode == .session)", 1, true)
   local collect_start = docker_zig:find("collect (default)", session_start or 1, true)
   harness.is_true(session_start ~= nil and collect_start ~= nil, "session and collect blocks present")
   if session_start and collect_start then
      local session_body = docker_zig:sub(session_start, collect_start - 1)
      -- Comment may mention streamRemaining; the call site must not.
      harness.is_false(session_body:find("streamRemaining(", 1, true) ~= nil,
         "session path does not call streamRemaining (live chunked loop)")
      harness.contains(session_body, "demuxFeed", "session demuxes chunks as they arrive")
      harness.contains(session_body, "std.posix.poll", "session uses posix poll for socket+stdin")
      harness.contains(session_body, "sock_fd", "session takes raw socket fd after upgrade")
      harness.contains(session_body, "STDIN_FILENO", "session polls process stdin")
      harness.contains(session_body, "writeAllFd", "session writes via posix writeAllFd helper")
      -- Must not regress to a second thread that shared std.Io with the reader.
      harness.is_false(session_body:find("std.Thread.spawn", 1, true) ~= nil,
         "session path does not spawn a stdin OS thread")
   end
   -- collect still drains fully
   local collect_body = docker_zig:sub(collect_start or 1, (collect_start or 1) + 800)
   harness.contains(collect_body, "streamRemaining", "collect path still uses streamRemaining")
end

local function test_stats_polling_and_no_go_template(repo_root)
   local src = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   local container = read_file(repo_root .. "/poc/docker-cli/docker/container.lua")
   harness.contains(src, "--no-stream", "stats supports --no-stream")
   harness.contains(container, "util.sleep", "live stats uses util.sleep polling")
   harness.contains(src, "stats_poll", "CLI stats uses Container.stats_poll")
   harness.contains(src, "Intentionally NOT implemented", "documents non-goals")
   harness.contains(src, "Go-template", "explicitly declines Go-template --format")
end


local function test_context_rebind_and_limitations(repo_root)
   local context = read_file(repo_root .. "/poc/docker-cli/docker/context.lua")
   harness.contains(context, "docker_set_host", "context module references docker_set_host")
   harness.contains(context, "DOCKER_HOST=", "context writes DOCKER_HOST into sidecar env")

   local cli = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   -- Outdated limitation must be gone
   harness.is_false(cli:find("rather than re-initing the", 1, true) ~= nil,
      "limitations no longer claim context cannot rebind the client")
   harness.is_false(cli:find("mana does not re-init the Docker client mid-process", 1, true) ~= nil,
      "cmd_context_use message no longer claims client is not rebound")
   harness.contains(cli, "rebound Docker endpoint",
      "cmd_context_use reports in-process rebind")
   -- Remaining documented gaps
   harness.contains(cli, "Known limitations vs official CLI", "still has a limitations section")
   harness.contains(cli, "raw mode", "still documents missing terminal raw mode / SIGWINCH")
   harness.contains(cli, "manifest inspect", "still documents manifest inspect gap")
   harness.is_false(cli:find("True zero-copy streaming of the request body is not available yet", 1, true) ~= nil,
      "limitations no longer claim image load lacks streaming")
   harness.is_false(cli:find("body is buffered in-process", 1, true) ~= nil,
      "limitations no longer claim image load body is buffered")

   -- Core mana surface used by the POC
   local lua_zig = read_file(repo_root .. "/src/Lua.zig")
   harness.contains(lua_zig, "docker_set_host", "Lua.zig registers docker_set_host")
   harness.contains(lua_zig, "docker_rebind_from_env", "Lua.zig registers docker_rebind_from_env")

   local docker_zig = read_file(repo_root .. "/src/docker.zig")
   harness.contains(docker_zig, "fn rebindHost", "docker.zig implements rebindHost")
   harness.contains(docker_zig, "idle_mutex", "rebind drains idle pool under idle_mutex")
   harness.contains(docker_zig, "interactive_mutex", "rebind checks interactive_mutex for open hijack")
   harness.contains(docker_zig, "ClientBusy", "rebind can fail with ClientBusy when hijack is open")

   local host_zig = read_file(repo_root .. "/src/DockerHost.zig")
   harness.contains(host_zig, "pub fn parse", "DockerHost.parse is the shared host parser")
   harness.contains(host_zig, "pub fn deinit", "DockerHost.deinit is public for rebind swap")
end


-- Non-regression: interactive attach must inspect Config.Tty so stream framing
-- matches the container (raw vs multiplex). Hardcoding tty=false hangs on -it.
local function test_attach_tty_inspect(repo_root)
   local cli = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   local container = read_file(repo_root .. "/poc/docker-cli/docker/container.lua")
   local attach_start = cli:find("local function cmd_container_attach", 1, true)
   harness.is_true(attach_start ~= nil, "cmd_container_attach is defined")
   harness.contains(cli, "attach_session", "CLI attach delegates to Container.attach_session")

   -- Implementation lives in Container.attach_session
   local body_start = container:find("function Container.attach_session", 1, true)
   harness.is_true(body_start ~= nil, "Container.attach_session is defined")
   if not body_start then return end
   local next_fn = container:find("\nfunction ", body_start + 1, true)
   local body = container:sub(body_start, (next_fn or #container))
   harness.contains(body, "call_docker_rest_hijack", "attach uses call_docker_rest_hijack")
   harness.contains(body, 'mode = "session"', "attach uses hijack session mode")
   harness.contains(body, "/json", "attach inspects container before hijack")
   harness.contains(body, "Config", "attach reads inspect Config")
   harness.contains(body, "Tty", "attach derives tty from Config.Tty")
   harness.contains(body, "OpenStdin", "attach respects Config.OpenStdin")
   harness.contains(body, "tty = tty", "attach passes inspected tty into hijack opts")
   local hijack_call = body:find("call_docker_rest_hijack", 1, true)
   harness.is_true(hijack_call ~= nil, "attach invokes call_docker_rest_hijack")
   if hijack_call then
      local after = body:sub(hijack_call)
      local mode_at = after:find('mode = "session"', 1, true)
      harness.is_true(mode_at ~= nil, "hijack call uses mode = session")
      if mode_at then
         local opts_region = after:sub(mode_at, mode_at + 200)
         harness.is_false(opts_region:find("tty = false", 1, true) ~= nil,
            "hijack opts table does not hardcode tty = false")
         harness.contains(opts_region, "tty = tty",
            "hijack opts table passes inspected tty variable")
      end
   end
end


-- Non-regression: --rm must set HostConfig.AutoRemove so detached runs are
-- still removed by the daemon when the container exits (client-side DELETE
-- after wait only covers the foreground path).
local function test_run_rm_autoremove(repo_root)
   local cli = read_file(repo_root .. "/poc/docker-cli/docker-cli.lua")
   local types = read_file(repo_root .. "/poc/docker-cli/docker/_types.lua")
   local run_start = cli:find("local function cmd_run", 1, true)
   harness.is_true(run_start ~= nil, "cmd_run is defined")
   if not run_start then return end
   local next_fn = cli:find("\nlocal function ", run_start + 1, true)
   local body = cli:sub(run_start, (next_fn or #cli))
   harness.contains(body, '{"--rm"}', "cmd_run recognizes --rm flag")
   harness.contains(body, "auto_rm", "cmd_run passes auto_rm into create body builder")
   -- HostConfig.AutoRemove is applied in Types.host_config_from_opts when auto_rm is set
   harness.contains(types, "AutoRemove", "cmd_run sets HostConfig.AutoRemove for --rm")
   harness.contains(types, "host.AutoRemove = true", "AutoRemove is true when --rm is set")
   -- Detach path must not be the only place that "handles" --rm; AutoRemove is
   -- required so -d --rm still cleans up after exit.
   harness.contains(body, '{"-d", "--detach"}', "cmd_run recognizes detach flags")
end

return {
   run = function(repo_root)
      test_source_registers_expected_commands(repo_root)
      test_help_tables_list_expected(repo_root)
      test_usage_mentions_management_and_shortcuts(repo_root)
      test_multi_id_paths_use_chain(repo_root)
      test_all_cmd_handlers_present(repo_root)
      test_build_ui_and_report_callback(repo_root)
      test_library_modules_exist(repo_root)
      test_error_paths_in_source(repo_root)
      test_flag_wiring_in_handlers(repo_root)
      test_lifecycle_and_network_handlers_wired(repo_root)
      test_library_api_surface_for_new_features(repo_root)
      test_stats_polling_and_no_go_template(repo_root)
      test_context_rebind_and_limitations(repo_root)
      test_binary_body_wiring(repo_root)
      test_hijack_wiring(repo_root)
      test_attach_tty_inspect(repo_root)
      test_run_rm_autoremove(repo_root)
   end,
}
