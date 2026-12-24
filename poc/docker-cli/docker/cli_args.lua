-- Shared CLI argument helpers for the mana docker-cli POC.
-- Pure Lua: no mana runtime dependency. Used by docker-cli.lua and tests.

local M = {}

-- Flags that consume the following positional token as a value.
-- Boolean flags (e.g. -d/--detach, -a/--all, -q/--quiet) must NOT appear here.
M.VALUE_FLAGS = {
   ["-f"] = true, ["--filter"] = true, ["--format"] = true,
   -- Note: bare "-t" is NOT a global value flag (conflicts with --tty on exec/run).
   -- free_args treats "-t <number>" as timeout; otherwise -t is boolean tty.
   ["--timeout"] = true, ["--time"] = true,
   ["--signal"] = true, ["--name"] = true, ["-n"] = true,
   ["--tag"] = true, ["--file"] = true, ["--target"] = true,
   ["--network"] = true, ["--build-arg"] = true, ["-e"] = true,
   ["--env"] = true, ["-p"] = true, ["--publish"] = true,
   ["-v"] = true, ["--volume"] = true, ["--entrypoint"] = true,
   ["-w"] = true, ["--workdir"] = true, ["-u"] = true, ["--user"] = true,
   ["--label"] = true, ["-l"] = true, ["--driver"] = true,
   ["--opt"] = true, ["-o"] = true, ["--ip"] = true, ["--alias"] = true,
   ["--tail"] = true, ["--since"] = true, ["--until"] = true,
   ["--repo"] = true, ["--message"] = true, ["-m"] = true,
   ["--condition"] = true, ["--ps-args"] = true, ["--last"] = true,
   ["--keep-storage"] = true,
   ["--restart"] = true, ["--cpus"] = true, ["--cpu-shares"] = true,
   ["--username"] = true, ["-u"] = true, ["--password"] = true,
   ["--author"] = true, ["--output"] = true, ["--input"] = true,
   ["--hostname"] = true, ["-h"] = true, ["--memory"] = true,
}

function M.has_flag(args, wanted)
   for _, a in ipairs(args) do
      for _, w in ipairs(wanted) do
         if a == w then
            return true
         end
      end
      -- Clustered short flags: docker accepts `ps -aq` as -a and -q together.
      if a:sub(1, 1) == "-" and a:sub(2, 2) ~= "-" and #a > 2 then
         for i = 2, #a do
            local single = "-" .. a:sub(i, i)
            for _, w in ipairs(wanted) do
               if single == w then
                  return true
               end
            end
         end
      end
   end
   return false
end

function M.get_flag_value(args, long, short)
   short = short or ""
   for i, a in ipairs(args) do
      if a == long or (short ~= "" and a == short) then
         return args[i + 1]
      end
      local prefix = long .. "="
      if a:sub(1, #prefix) == prefix then
         return a:sub(#prefix + 1)
      end
      if short ~= "" then
         local sp = short .. "="
         if a:sub(1, #sp) == sp then
            return a:sub(#sp + 1)
         end
      end
   end
   return nil
end

function M.get_all_flag_values(args, long, short)
   short = short or ""
   local values = {}
   local i = 1
   while i <= #args do
      local a = args[i]
      if a == long or (short ~= "" and a == short) then
         if args[i + 1] then
            values[#values + 1] = args[i + 1]
            i = i + 2
         else
            i = i + 1
         end
      else
         local prefix = long .. "="
         if a:sub(1, #prefix) == prefix then
            values[#values + 1] = a:sub(#prefix + 1)
            i = i + 1
         else
            i = i + 1
         end
      end
   end
   return values
end

function M.slice(args, from)
   local res = {}
   for i = from, #args do
      res[#res + 1] = args[i]
   end
   return res
end

function M.free_args(args)
   local res = {}
   local skip_next = false
   for i, a in ipairs(args) do
      if skip_next then
         skip_next = false
      elseif a == "--" then
         for j = i + 1, #args do
            res[#res + 1] = args[j]
         end
         break
      elseif a:sub(1, 1) == "-" then
         local nxt = args[i + 1]
         -- `-t` is ambiguous across docker subcommands:
         --   stop/restart -t 10  -> timeout (numeric)
         --   build -t img:tag    -> --tag (image ref, often contains : or /)
         --   exec/run -t         -> --tty (boolean; next token is a name/command)
         if a == "-t" then
            if nxt and nxt:match("^%d+$") then
               skip_next = true
            elseif nxt and nxt:sub(1, 1) ~= "-" and (nxt:find(":") or nxt:find("/")) then
               skip_next = true
            end
         elseif a == "-a" then
            -- Ambiguous short flag:
            --   ps/ls -a              -> boolean --all (no value)
            --   commit -a "Author"    -> --author with a value token
            -- Consume the next token only when it looks like an author value
            -- (present, not another flag). Boolean `-a` with no following
            -- operand still works because skip_next stays false.
            if nxt and nxt:sub(1, 1) ~= "-" then
               skip_next = true
            end
         elseif M.VALUE_FLAGS[a] then
            -- Only consume the next token when it looks like a value, not another
            -- flag. This lets `prune -f` treat -f as boolean force while
            -- `ps -f status=running` still skips the filter value.
            if nxt and nxt:sub(1, 1) ~= "-" then
               skip_next = true
            end
         end
      else
         res[#res + 1] = a
      end
   end
   return res
end

function M.parse_filter(filter)
   if not filter or filter == "" then
      return nil
   end
   local eq = filter:find("=")
   if not eq then
      return nil
   end
   return { [filter:sub(1, eq - 1)] = { filter:sub(eq + 1) } }
end

--- Convert repeated "key=value" CLI tokens into a string->string map
--- (labels, driver opts, build-args, etc.).
function M.parse_kv_list(list)
   local types = require("docker._types")
   return types.kv_list_to_map(list)
end

--- Merge repeated --filter key=value into Engine filters object.
function M.filters_from_cli(filter_list)
   local types = require("docker._types")
   return types.filters_from_cli(filter_list)
end


function M.split_image_ref(name, explicit_tag)
   if explicit_tag then
      return name, explicit_tag
   end
   local colon = name:find(":")
   if colon and not name:find("@sha256:", 1, true) then
      return name:sub(1, colon - 1), name:sub(colon + 1)
   end
   return name, "latest"
end

function M.split_tag_target(target)
   local colon = target:find(":")
   if colon then
      return target:sub(1, colon - 1), target:sub(colon + 1)
   end
   return target, "latest"
end


--- Parse `docker exec [OPTIONS] CONTAINER COMMAND [ARG...]` style argv.
--- value_flags: set of flags that consume the next token.
--- Returns container_id, cmd_list (or nil, nil).
function M.parse_exec_argv(args, value_flags)
   value_flags = value_flags or {
      ["-u"] = true, ["--user"] = true,
      ["-w"] = true, ["--workdir"] = true,
      ["-e"] = true, ["--env"] = true,
   }
   local id, cmd
   local i = 1
   while i <= #args do
      local a = args[i]
      if a == "--" then
         local rest = {}
         for j = i + 1, #args do rest[#rest + 1] = args[j] end
         if not id then
            if #rest < 2 then return nil, nil end
            id = rest[1]
            cmd = {}
            for j = 2, #rest do cmd[#cmd + 1] = rest[j] end
         else
            cmd = rest
         end
         break
      elseif a:sub(1, 1) == "-" then
         if value_flags[a] then
            i = i + 2
         else
            i = i + 1
         end
      else
         if not id then
            id = a
            cmd = {}
            for j = i + 1, #args do cmd[#cmd + 1] = args[j] end
            break
         end
         i = i + 1
      end
   end
   if not id or not cmd or #cmd < 1 then
      return nil, nil
   end
   return id, cmd
end

M.EXPECTED_MANAGEMENT = {
   container = {
      "ls", "list", "inspect", "create", "rm", "remove",
      "start", "stop", "kill", "restart", "pause", "unpause",
      "rename", "logs", "top", "wait",
      "exec", "stats", "diff", "update",
      "commit", "export", "port", "cp", "attach",
      "help",
   },
   image = {
      "ls", "list", "pull", "push", "rm", "remove", "inspect",
      "history", "tag", "prune", "save", "load", "help",
   },
   context = {
      "ls", "list", "inspect", "use", "show", "help",
   },
   manifest = {
      "inspect", "help",
   },
   network = {
      "ls", "list", "inspect", "create", "rm", "remove",
      "connect", "disconnect", "prune", "help",
   },
   volume = {
      "ls", "list", "inspect", "create", "rm", "remove", "prune", "help",
   },
   system = {
      "version", "info", "df", "prune", "events", "help",
   },
   builder = {
      "build", "prune", "help",
   },
}

M.EXPECTED_TOP_LEVEL = {
   "container", "image", "network", "volume", "system", "builder",
   "context", "manifest",
   "ps", "images", "version", "info", "run", "build", "help",
   "login", "logout", "commit", "export", "port", "cp", "attach",
   "save", "load",
}

M.OFFICIAL_HEADERS = {
   containers = { "CONTAINER ID", "IMAGE", "COMMAND", "CREATED", "STATUS", "PORTS", "NAMES" },
   images = { "REPOSITORY", "TAG", "IMAGE ID", "CREATED", "SIZE" },
   networks = { "NETWORK ID", "NAME", "DRIVER", "SCOPE" },
   volumes = { "DRIVER", "VOLUME NAME" },
   history = { "IMAGE", "CREATED", "CREATED BY", "SIZE", "COMMENT" },
}

return M
