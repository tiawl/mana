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
   local src = read_file(repo_root .. "/docker/docker-cli.lua")

   -- Top-level build rules (mana entry points)
   for _, top in ipairs({
      "container", "image", "network", "volume", "system", "builder",
      "ps", "images", "version", "info", "run", "build", "help",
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
   local src = read_file(repo_root .. "/docker/docker-cli.lua")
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
   local src = read_file(repo_root .. "/docker/docker-cli.lua")
   for _, word in ipairs({
      "Management Commands",
      "container", "image", "network", "volume", "system", "builder",
      "run", "build", "ps", "images", "version", "info",
   }) do
      harness.contains(src, word, "usage/help text mentions " .. word)
   end
end

local function test_multi_id_paths_use_chain(repo_root)
   local src = read_file(repo_root .. "/docker/docker-cli.lua")
   -- Official docker accepts multiple IDs for these; POC should chain them.
   for _, name in ipairs({
      "cmd_container_rm", "cmd_container_start", "cmd_container_stop",
      "cmd_container_kill", "cmd_container_inspect", "cmd_image_rm",
      "cmd_network_rm", "cmd_volume_rm",
   }) do
      harness.contains(src, name, "implements " .. name)
   end
   harness.contains(src, "chain_for_each", "multi-ID helper present")
end

local function test_library_modules_exist(repo_root)
   for _, mod in ipairs({
      "container", "image", "network", "volume", "system", "builder",
      "format", "cli_args", "_request", "_version",
   }) do
      local path = repo_root .. "/docker/docker/" .. mod .. ".lua"
      local f = io.open(path, "r")
      harness.is_true(f ~= nil, "library module exists: docker." .. mod)
      if f then f:close() end
   end
end

return {
   run = function(repo_root)
      test_source_registers_expected_commands(repo_root)
      test_help_tables_list_expected(repo_root)
      test_usage_mentions_management_and_shortcuts(repo_root)
      test_multi_id_paths_use_chain(repo_root)
      test_library_modules_exist(repo_root)
   end,
}
