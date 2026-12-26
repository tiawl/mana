-- Unit tests: argument parsing should match official Docker CLI conventions.
local harness = require("harness")
local cli_args = require("docker.cli_args")

local function test_has_flag()
   harness.is_true(cli_args.has_flag({"-a", "x"}, {"-a", "--all"}), "detect short -a")
   harness.is_true(cli_args.has_flag({"--all"}, {"-a", "--all"}), "detect long --all")
   harness.is_false(cli_args.has_flag({"-q"}, {"-a", "--all"}), "missing flag is false")
   harness.is_true(cli_args.has_flag({"-aq"}, {"-aq"}), "exact token match only")
end

local function test_get_flag_value()
   harness.eq(cli_args.get_flag_value({"--name", "foo"}, "--name", ""), "foo", "long space value")
   harness.eq(cli_args.get_flag_value({"--name=bar"}, "--name", ""), "bar", "long equals value")
   harness.eq(cli_args.get_flag_value({"-t", "30"}, "--time", "-t"), "30", "short value")
   harness.eq(cli_args.get_flag_value({"-t=15"}, "--time", "-t"), "15", "short equals value")
   harness.eq(cli_args.get_flag_value({"-a"}, "--name", ""), nil, "absent flag")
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
      cli_args.free_args({"a", "--", "-weird", "b"}),
      {"a", "-weird", "b"},
      "-- ends option parsing like docker")
   harness.eq(
      cli_args.free_args({"-t", "myimg:latest", "."}),
      {"."},
      "build context is free arg; -t value skipped")
end

local function test_parse_filter()
   harness.eq(
      cli_args.parse_filter("status=running"),
      { status = { "running" } },
      "filter key=value")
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
end

local function test_split_tag_target()
   local repo, tag = cli_args.split_tag_target("myrepo/app:v1")
   harness.eq(repo, "myrepo/app", "repo with slash")
   harness.eq(tag, "v1", "tag")
   repo, tag = cli_args.split_tag_target("plain")
   harness.eq(repo, "plain", "no tag repo")
   harness.eq(tag, "latest", "default tag")
end

local function test_expected_command_surface()
   -- Parity checklist vs official docker management groups we claim to emulate
   for group, cmds in pairs(cli_args.EXPECTED_MANAGEMENT) do
      harness.is_true(#cmds >= 3, group .. " has subcommands")
      local has_help = false
      local has_ls_or_core = false
      for _, c in ipairs(cmds) do
         if c == "help" then has_help = true end
         if c == "ls" or c == "version" or c == "build" then has_ls_or_core = true end
      end
      harness.is_true(has_help, group .. " lists help subcommand")
      harness.is_true(has_ls_or_core, group .. " has a primary action")
   end
   local top = {}
   for _, c in ipairs(cli_args.EXPECTED_TOP_LEVEL) do top[c] = true end
   harness.is_true(top.ps and top.images and top.run and top.build,
      "top-level shortcuts include ps/images/run/build like docker")
end

test_has_flag()
test_get_flag_value()
test_get_all_flag_values()
test_free_args()
test_parse_filter()
test_split_image_ref()
test_split_tag_target()
test_expected_command_surface()

return harness
