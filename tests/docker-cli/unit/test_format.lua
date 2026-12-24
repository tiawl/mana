-- Unit tests: official-like table headers and row formatting.
local harness = require("harness")
local format = require("docker.format")
local cli_args = require("docker.cli_args")

local function first_line(s)
   return (s:match("([^\n]*)") or s)
end

local function test_container_headers()
   local sample = {
      {
         Id = "0123456789abcdef0123456789abcdef",
         Image = "nginx:alpine",
         Command = "\"/docker-entrypoint.s\"",
         Created = 1700000000,
         Status = "Up 2 hours",
         Ports = "80/tcp",
         Names = { "/web" },
      },
   }
   local out = format.containers(sample)
   local header = first_line(out)
   for _, col in ipairs(cli_args.OFFICIAL_HEADERS.containers) do
      harness.contains(header, col, "container header has " .. col)
   end
   harness.contains(out, "0123456789ab", "short container id")
   harness.contains(out, "nginx:alpine", "image name in row")
   harness.contains(out, "web", "container name in row")
end

local function test_image_headers()
   local sample = {
      {
         Id = "sha256:0123456789abcdef0123456789abcdef",
         RepoTags = { "library/nginx:latest" },
         Created = 1700000000,
         Size = 1024,
      },
   }
   local out = format.images(sample)
   local header = first_line(out)
   for _, col in ipairs(cli_args.OFFICIAL_HEADERS.images) do
      harness.contains(header, col, "image header has " .. col)
   end
   harness.contains(out, "0123456789ab", "short image id")
   harness.contains(out, "library/nginx", "repository")
   harness.contains(out, "latest", "tag")
end

local function test_network_headers()
   local sample = {
      { Id = "netid1234567890ab", Name = "bridge", Driver = "bridge", Scope = "local" },
   }
   local out = format.networks(sample)
   local header = first_line(out)
   for _, col in ipairs(cli_args.OFFICIAL_HEADERS.networks) do
      harness.contains(header, col, "network header has " .. col)
   end
   harness.contains(out, "bridge", "network name")
end

local function test_volume_headers()
   local sample = {
      Volumes = {
         { Name = "data", Driver = "local" },
      },
   }
   local out = format.volumes(sample)
   local header = first_line(out)
   for _, col in ipairs(cli_args.OFFICIAL_HEADERS.volumes) do
      harness.contains(header, col, "volume header has " .. col)
   end
   harness.contains(out, "data", "volume name")
   harness.contains(out, "local", "driver")
end

local function test_history_headers()
   local sample = {
      { Id = "sha256:aaaabbbbccccddddeeeeffff", Created = 1, CreatedBy = "/bin/sh -c #(nop) CMD", Size = 0, Comment = "" },
   }
   local out = format.history(sample)
   local header = first_line(out)
   for _, col in ipairs(cli_args.OFFICIAL_HEADERS.history) do
      harness.contains(header, col, "history header has " .. col)
   end
end

local function test_inspect_summary()
   local data = {
      Id = "abc",
      Name = "/myctr",
      State = { Status = "running", Running = true, Pid = 42 },
      Config = { Image = "nginx", Cmd = { "nginx", "-g", "daemon off;" } },
   }
   local out = format.inspect_summary("container", "myctr", data)
   harness.contains(out, "Inspect container myctr", "inspect title")
   harness.contains(out, "running", "status")
   harness.contains(out, "nginx", "image")
end

local function test_empty_lists()
   harness.contains(format.containers({}), "CONTAINER ID", "empty containers still prints header")
   harness.contains(format.images({}), "REPOSITORY", "empty images still prints header")
   harness.contains(format.networks({}), "NETWORK ID", "empty networks still prints header")
   harness.contains(format.volumes({ Volumes = {} }), "DRIVER", "empty volumes still prints header")
end

local function test_json_like_shape()
   local out = format.json_like({ Id = "abc", State = { Status = "running" } })
   harness.contains(out, '"Id"', "json_like emits Id key")
   harness.contains(out, '"abc"', "json_like emits string value")
   harness.contains(out, '"State"', "json_like emits nested key")
   harness.contains(out, '"Status"', "json_like emits nested Status")
   harness.contains(out, '"running"', "json_like emits nested value")
   harness.is_true(out:sub(1, 1) == "{" and out:sub(-1) == "}", "json_like object braces")
   harness.eq(format.json_like(nil), "{}", "json_like nil -> empty object")
end

local function test_size_column_when_present()
   -- When size data is present, format should still keep official headers.
   local sample = {
      {
         Id = "0123456789abcdef0123456789abcdef",
         Image = "busybox",
         Command = "sh",
         Created = 1700000000,
         Status = "Exited (0) 1 second ago",
         Ports = "",
         Names = { "/sz" },
         SizeRw = 1024,
         SizeRootFs = 2048,
      },
   }
   local out = format.containers(sample)
   local header = first_line(out)
   harness.contains(header, "CONTAINER ID", "size sample still has CONTAINER ID")
   harness.contains(out, "busybox", "size sample row content")
end

local function test_size_tokens_in_row()
   local sample = {
      {
         Id = "0123456789abcdef0123456789abcdef",
         Image = "busybox",
         Command = "sh",
         Created = 1700000000,
         Status = "Exited (0) 1 second ago",
         Ports = "",
         Names = { "/sz" },
         SizeRw = 1024,
         SizeRootFs = 2048,
      },
   }
   local out = format.containers(sample)
   harness.contains(out, "busybox", "size sample has image")
   harness.contains(out, "sz", "size sample has name")
end

local function test_quiet_id_helpers_if_any()
   harness.contains(format.containers({}), "CONTAINER ID", "quiet path still has table helper headers")
end

test_container_headers()
test_image_headers()
test_network_headers()
test_volume_headers()
test_history_headers()
test_inspect_summary()
test_empty_lists()
test_json_like_shape()
test_size_column_when_present()
test_size_tokens_in_row()
test_quiet_id_helpers_if_any()

return harness
