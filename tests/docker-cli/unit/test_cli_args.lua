-- Unit tests: argument parsing should match official Docker CLI conventions.
local harness = require("harness")
local cli_args = require("docker.cli_args")

local function test_has_flag()
   harness.is_true(cli_args.has_flag({"-a", "x"}, {"-a", "--all"}), "detect short -a")
   harness.is_true(cli_args.has_flag({"--all"}, {"-a", "--all"}), "detect long --all")
   harness.is_false(cli_args.has_flag({"-q"}, {"-a", "--all"}), "missing flag is false")
   harness.is_true(cli_args.has_flag({"-aq"}, {"-aq"}), "exact token match only")
   -- Clustered short flags: docker accepts `ps -aq` as -a and -q together
   harness.is_true(cli_args.has_flag({"-aq"}, {"-a", "--all"}), "clustered -a in -aq")
   harness.is_true(cli_args.has_flag({"-aq"}, {"-q", "--quiet"}), "clustered -q in -aq")
   harness.is_false(cli_args.has_flag({"-aq"}, {"-s", "--size"}), "clustered does not invent -s")
   harness.is_true(cli_args.has_flag({"-asq"}, {"-s", "--size"}), "middle letter in cluster")
   harness.is_true(cli_args.has_flag({"-s"}, {"-s", "--size"}), "size short flag")
   harness.is_true(cli_args.has_flag({"--size"}, {"-s", "--size"}), "size long flag")
   harness.is_true(cli_args.has_flag({"-d"}, {"-d", "--detach"}), "detach short")
   harness.is_true(cli_args.has_flag({"--no-cache"}, {"--no-cache"}), "build --no-cache")
   harness.is_true(cli_args.has_flag({"--pull"}, {"--pull"}), "build --pull")
   harness.is_true(cli_args.has_flag({"-f", "--force"}, {"-f", "--force"}), "force short exact")
end

local function test_get_flag_value()
   harness.eq(cli_args.get_flag_value({"--name", "foo"}, "--name", ""), "foo", "long space value")
   harness.eq(cli_args.get_flag_value({"--name=bar"}, "--name", ""), "bar", "long equals value")
   harness.eq(cli_args.get_flag_value({"-t", "30"}, "--time", "-t"), "30", "short value")
   harness.eq(cli_args.get_flag_value({"-t=15"}, "--time", "-t"), "15", "short equals value")
   harness.eq(cli_args.get_flag_value({"-a"}, "--name", ""), nil, "absent flag")
   harness.eq(cli_args.get_flag_value({"--signal", "SIGTERM"}, "--signal", "-s"), "SIGTERM", "--signal value")
   harness.eq(cli_args.get_flag_value({"-s", "KILL"}, "--signal", "-s"), "KILL", "-s signal value")
   harness.eq(cli_args.get_flag_value({"--timeout", "10"}, "--timeout", "-t"), "10", "--timeout value")
   harness.eq(cli_args.get_flag_value({"-t", "5"}, "--timeout", "-t"), "5", "-t timeout value")
   harness.eq(cli_args.get_flag_value({"--filter", "status=running"}, "--filter", "-f"), "status=running", "--filter value")
   harness.eq(cli_args.get_flag_value({"-f", "name=web"}, "--filter", "-f"), "name=web", "-f filter value")
   harness.eq(cli_args.get_flag_value({"--file", "Dockerfile.dev"}, "--file", "-f"), "Dockerfile.dev", "build --file")
   harness.eq(cli_args.get_flag_value({"-f", "Dockerfile.prod"}, "--file", "-f"), "Dockerfile.prod", "build -f")
   harness.eq(cli_args.get_flag_value({"--target", "runtime"}, "--target", ""), "runtime", "build --target")
   harness.eq(cli_args.get_flag_value({"--format", "json"}, "--format", ""), "json", "--format json")
   harness.eq(cli_args.get_flag_value({"--condition", "not-running"}, "--condition", ""), "not-running", "wait --condition")
   harness.eq(cli_args.get_flag_value({"--since", "1h"}, "--since", ""), "1h", "events --since")
   harness.eq(cli_args.get_flag_value({"--until", "now"}, "--until", ""), "now", "events --until")
   harness.eq(cli_args.get_flag_value({"--username", "alice"}, "--username", "-u"), "alice", "login --username")
   harness.eq(cli_args.get_flag_value({"-u", "bob"}, "--username", "-u"), "bob", "login -u")
   harness.eq(cli_args.get_flag_value({"--password", "s3cr3t"}, "--password", "-p"), "s3cr3t", "login --password")
   harness.eq(cli_args.get_flag_value({"--output", "out.tar"}, "--output", "-o"), "out.tar", "export/save --output")
   harness.eq(cli_args.get_flag_value({"-o", "img.tar"}, "--output", "-o"), "img.tar", "save -o")
   harness.eq(cli_args.get_flag_value({"--input", "img.tar"}, "--input", "-i"), "img.tar", "load --input")
   harness.eq(cli_args.get_flag_value({"--author", "me"}, "--author", "-a"), "me", "commit --author")
end

local function test_get_all_flag_values()
   local vals = cli_args.get_all_flag_values(
      {"-e", "A=1", "-e", "B=2", "--env", "C=3"},
      "--env", "-e")
   harness.eq(vals, {"A=1", "B=2", "C=3"}, "collect repeated -e/--env like docker run")
   local tags = cli_args.get_all_flag_values(
      {"-t", "a:1", "--tag", "b:2", "--tag=c:3"},
      "--tag", "-t")
   harness.eq(tags, {"a:1", "b:2", "c:3"}, "collect multiple -t/--tag like docker build")
   local ports = cli_args.get_all_flag_values(
      {"-p", "8080:80", "--publish", "443:443"},
      "--publish", "-p")
   harness.eq(ports, {"8080:80", "443:443"}, "collect -p/--publish like docker run")
   local vols = cli_args.get_all_flag_values(
      {"-v", "/data:/data", "--volume", "v1:/mnt"},
      "--volume", "-v")
   harness.eq(vols, {"/data:/data", "v1:/mnt"}, "collect -v/--volume like docker run")
   local bargs = cli_args.get_all_flag_values(
      {"--build-arg", "VERSION=1", "--build-arg=DEBUG=true"},
      "--build-arg", "")
   harness.eq(bargs, {"VERSION=1", "DEBUG=true"}, "collect --build-arg like docker build")
   local labels = cli_args.get_all_flag_values(
      {"-l", "a=1", "--label", "b=2"},
      "--label", "-l")
   harness.eq(labels, {"a=1", "b=2"}, "collect -l/--label")
end

local function test_free_args()
   -- Official docker: flags may appear before/after operands; we skip known value-flags.
   harness.eq(
      cli_args.free_args({"--all", "c1", "c2"}),
      {"c1", "c2"},
      "operands after boolean flag")
   harness.eq(
      cli_args.free_args({"-f", "status=running", "c1"}),
      {"c1"},
      "skip value of -f/--filter")
   harness.eq(
      cli_args.free_args({"--name", "x", "nginx", "echo", "hi"}),
      {"nginx", "echo", "hi"},
      "create/run style: image and cmd after --name")
   harness.eq(
      cli_args.free_args({"-e", "FOO=1", "-p", "80:80", "-v", "/tmp:/tmp", "alpine", "sleep", "1"}),
      {"alpine", "sleep", "1"},
      "run-style free args skip -e/-p/-v values")
   harness.eq(
      cli_args.free_args({"--build-arg", "A=1", "-f", "DF", "--target", "stage", "-t", "img:1", "."}),
      {"."},
      "build-style free args keep only context")
   harness.eq(
      cli_args.free_args({"--signal", "SIGKILL", "c1", "c2"}),
      {"c1", "c2"},
      "kill-style free args after --signal")
   harness.eq(
      cli_args.free_args({"--timeout", "3", "c1"}),
      {"c1"},
      "stop-style free args after --timeout")
   harness.eq(
      cli_args.free_args({"--format", "json", "c1"}),
      {"c1"},
      "inspect free args after --format")
   harness.eq(
      cli_args.free_args({"-d", "--name=web", "nginx:alpine"}),
      {"nginx:alpine"},
      "boolean -d and equals-form --name")
   harness.eq(
      cli_args.free_args({"--", "-weird", "still"}),
      {"-weird", "still"},
      "-- ends flag parsing")
   harness.eq(
      cli_args.free_args({"-f"}),
      {},
      "bare -f (force) does not invent a free arg")
   harness.eq(
      cli_args.free_args({"-f", "status=running", "c1"}),
      {"c1"},
      " -f with value still skips filter value")
   harness.eq(
      cli_args.free_args({"--force", "c1"}),
      {"c1"},
      "boolean --force leaves operands")
end

local function test_parse_filter()
   harness.eq(
      cli_args.parse_filter("status=running"),
      { status = { "running" } },
      "filter key=value")
   harness.eq(
      cli_args.parse_filter("name=web"),
      { name = { "web" } },
      "filter name=web")
   harness.eq(
      cli_args.parse_filter("dangling=true"),
      { dangling = { "true" } },
      "filter dangling=true")
   harness.eq(cli_args.parse_filter(""), nil, "empty filter")
   harness.eq(cli_args.parse_filter("nocolon"), nil, "invalid filter")
end

local function test_split_image_ref()
   local n, t = cli_args.split_image_ref("nginx", nil)
   harness.eq(n, "nginx", "name only")
   harness.eq(t, "latest", "default latest")
   n, t = cli_args.split_image_ref("nginx:alpine", nil)
   harness.eq(n, "nginx", "name from name:tag")
   harness.eq(t, "alpine", "tag from name:tag")
   n, t = cli_args.split_image_ref("nginx", "1.25")
   harness.eq(t, "1.25", "explicit tag wins")
   n, t = cli_args.split_image_ref("nginx@sha256:deadbeef", nil)
   harness.eq(n, "nginx@sha256:deadbeef", "digest ref keeps colon in sha")
   harness.eq(t, "latest", "digest still defaults tag when no explicit")
end

local function test_split_tag_target()
   local repo, tag = cli_args.split_tag_target("myrepo/app:v1")
   harness.eq(repo, "myrepo/app", "repo with slash")
   harness.eq(tag, "v1", "tag")
   repo, tag = cli_args.split_tag_target("plain")
   harness.eq(repo, "plain", "no tag repo")
   harness.eq(tag, "latest", "default tag")
   repo, tag = cli_args.split_tag_target("registry.example/ns/app:1.0")
   harness.eq(repo, "registry.example/ns/app", "multi-slash repo")
   harness.eq(tag, "1.0", "tag after last colon pair")
end

local function test_value_flags_cover_common_options()
   -- Ensure VALUE_FLAGS includes the flags the gap table cares about so free_args skips them.
   -- Note: bare "-t" is intentionally NOT a global VALUE_FLAG (exec/run --tty
   -- vs stop --time vs build --tag). free_args handles -t with heuristics.
   local needed = {
      "-f", "--filter", "--format", "--timeout", "--time",
      "--signal", "--name", "--tag", "--file", "--target",
      "--build-arg", "-e", "--env", "-p", "--publish", "-v", "--volume",
      -- flags added for run/exec/update surface
      "--restart", "--cpus", "--cpu-shares", "--hostname", "--memory",
      -- additional management / builder / registry flags
      "--keep-storage", "--opt", "--driver", "--condition",
      "--output", "--input", "--author", "--message",
   }
   for _, flag in ipairs(needed) do
      harness.is_true(cli_args.VALUE_FLAGS[flag] == true, "VALUE_FLAGS has " .. flag)
   end
end

local function test_free_args_cp_commit_export_load()
   harness.eq(
      cli_args.free_args({"-o", "out.tar", "c1"}),
      {"c1"},
      "export -o value skipped")
   harness.eq(
      cli_args.free_args({"--output", "out.tar", "c1"}),
      {"c1"},
      "export --output value skipped")
   -- -a is VALUE_FLAGS for --author; free_args skips the following token.
   harness.eq(
      cli_args.free_args({"-m", "msg", "--author", "author", "c1", "img:1"}),
      {"c1", "img:1"},
      "commit free args keep container and repo")
   -- --input is the load value flag; bare -i is also interactive in other commands.
   harness.eq(
      cli_args.free_args({"--input", "in.tar"}),
      {},
      "load --input consumes input path")
   harness.eq(
      cli_args.free_args({"c1:/etc/hostname", "/tmp/h"}),
      {"c1:/etc/hostname", "/tmp/h"},
      "cp free args keep both operands")
end

local function test_format_go_template_is_value()
   -- --format '{{.Id}}' is accepted as a value token; rendering is intentionally
   -- unsupported (json / table only). free_args must still skip the template string.
   harness.eq(
      cli_args.free_args({"--format", "{{.Id}}", "c1"}),
      {"c1"},
      "Go-template --format value is skipped by free_args")
   harness.eq(
      cli_args.get_flag_value({"--format", "{{.Id}}"}, "--format", ""),
      "{{.Id}}",
      "get_flag_value returns Go-template string as-is")
end

local function test_free_args_new_run_update_flags()
   -- --restart / --cpus / --memory must be skipped as value flags
   harness.eq(
      cli_args.free_args({"--restart", "unless-stopped", "c1"}),
      {"c1"},
      "free_args skips --restart value")
   harness.eq(
      cli_args.free_args({"--cpus", "1.5", "c1"}),
      {"c1"},
      "free_args skips --cpus value")
   harness.eq(
      cli_args.free_args({"--memory", "64m", "c1"}),
      {"c1"},
      "free_args skips --memory value")
   harness.eq(
      cli_args.free_args({"--hostname", "web", "c1"}),
      {"c1"},
      "free_args skips --hostname value")
   -- exec style: boolean flags then container then command operands
   harness.eq(
      cli_args.free_args({"--tty", "-i", "myctr", "echo", "hi"}),
      {"myctr", "echo", "hi"},
      "free_args keeps exec command operands after boolean flags")
   harness.eq(
      cli_args.free_args({"-t", "myctr", "echo", "hi"}),
      {"myctr", "echo", "hi"},
      "exec -t is boolean tty (does not consume container name)")
   harness.eq(
      cli_args.free_args({"-t", "10", "myctr"}),
      {"myctr"},
      "stop -t 10 still consumes numeric timeout")
   -- dashed command args need -- terminator (same as docker)
   harness.eq(
      cli_args.free_args({"--tty", "myctr", "--", "ls", "-la", "/"}),
      {"myctr", "ls", "-la", "/"},
      "free_args -- terminator keeps prior operands then rest including dashed args")
end

local function test_expected_command_surface()
   -- Parity checklist vs official docker management groups we claim to emulate
   for group, cmds in pairs(cli_args.EXPECTED_MANAGEMENT) do
      harness.is_true(#cmds >= 2, group .. " has subcommands")
      local has_help = false
      local has_ls_or_core = false
      for _, c in ipairs(cmds) do
         if c == "help" then has_help = true end
         if c == "ls" or c == "version" or c == "build" or c == "inspect" then has_ls_or_core = true end
      end
      harness.is_true(has_help, group .. " lists help subcommand")
      harness.is_true(has_ls_or_core, group .. " has a primary action")
   end
   local top = {}
   for _, c in ipairs(cli_args.EXPECTED_TOP_LEVEL) do top[c] = true end
   harness.is_true(top.ps and top.images and top.run and top.build,
      "top-level shortcuts include ps/images/run/build like docker")

   -- Lifecycle / network surface claimed by EXPECTED_MANAGEMENT
   local container = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.container) do container[c] = true end
   for _, c in ipairs({
      "create", "start", "pause", "unpause", "restart", "rename", "top", "wait",
      "exec", "stats", "diff", "update",
      "commit", "export", "port", "cp", "attach",
   }) do
      harness.is_true(container[c], "EXPECTED container includes " .. c)
   end
   local network = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.network) do network[c] = true end
   harness.is_true(network.connect and network.disconnect, "EXPECTED network includes connect/disconnect")
   local system = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.system) do system[c] = true end
   harness.is_true(system.prune and system.events, "EXPECTED system includes prune/events")
   local image = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.image) do image[c] = true end
   harness.is_true(image.prune, "EXPECTED image includes prune")
   harness.is_true(image.push, "EXPECTED image includes push")
   harness.is_true(image.save and image.load, "EXPECTED image includes save/load")
   local volume = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.volume) do volume[c] = true end
   harness.is_true(volume.prune, "EXPECTED volume includes prune")
   local builder = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.builder) do builder[c] = true end
   harness.is_true(builder.build and builder.prune, "EXPECTED builder includes build/prune")
   local context = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.context or {}) do context[c] = true end
   harness.is_true(context.ls and context.use and context.show, "EXPECTED context includes ls/use/show")
   local manifest = {}
   for _, c in ipairs(cli_args.EXPECTED_MANAGEMENT.manifest or {}) do manifest[c] = true end
   harness.is_true(manifest.inspect, "EXPECTED manifest includes inspect")
   harness.is_true(top.login and top.logout, "top-level includes login/logout")
   harness.is_true(top.commit and top.port and top.cp, "top-level includes commit/port/cp")
   harness.is_true(top.save and top.load, "top-level includes save/load")
   harness.is_true(top.context and top.manifest, "top-level includes context/manifest")
end

test_has_flag()
test_get_flag_value()
test_get_all_flag_values()
test_free_args()
test_free_args_new_run_update_flags()
test_free_args_cp_commit_export_load()
test_format_go_template_is_value()
test_parse_filter()
test_split_image_ref()
test_split_tag_target()
test_value_flags_cover_common_options()
test_expected_command_surface()

return harness
