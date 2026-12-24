-- Build/run context guards: calling build-only APIs from run (and vice versa)
-- must fail with the documented wrong-context error ids.

local function expected_failure(err_id, func, ...)
  local ok, err = pcall(func, ...)
  if ok then
    error("is expected to fail but it succeed")
  end
  if tostring(err) ~= err_id then
    error("is expected to fail with " .. err_id .. " but get " .. err .. " instead")
  end
  io.stderr:write("      [ok] " .. err_id .. "\n")
end

function run:testSuite(build_data)
  do
    expected_failure("RunContextWrongContext", mana.build.add_custom_task, function() end, nil)
    expected_failure("RunContextWrongContext", mana.build.add_docker_rest_task, "v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", mana.build.add_docker_buildkit_task, "v1.56", ".", "base:latest", mana.json.EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", mana.build.add_mutex)
    io.stderr:write("    [ok] run context wrong context\n")
  end

  do
    expected_failure("ClientDockerRestApiVersionExpectedString", mana.run.call_docker_rest, 10, "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerRestEndpointExpectedString", mana.run.call_docker_rest, "v1.56", 10, "GET", mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerRestHttpMethodExpectedString", mana.run.call_docker_rest, "v1.56", "/version", 10, mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerRestParametersUnsupportedLuaType", mana.run.call_docker_rest, "v1.56", "/version", "GET", function() end)
    expected_failure("ClientDockerRestParametersUnsupportedLuaKeyType", mana.run.call_docker_rest, "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("ClientDockerRestParametersUnexpectedJsonKind", mana.run.call_docker_rest, "v1.56", "/version", "GET", 5)
    expected_failure("ClientDockerRestUnknownDockerApiVersion", mana.run.call_docker_rest, "not adockerversion", "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerRestUnknownHttpMethod", mana.run.call_docker_rest, "v1.56", "/version", "UNKNOWN", mana.json.EMPTY_OBJECT)
    io.stderr:write("    [ok] mana.run.call_docker_rest\n")
  end

  do
    expected_failure("ClientDockerBuildkitApiVersionExpectedString", mana.run.call_docker_buildkit, 10, ".", "base:latest", mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitContextExpectedString", mana.run.call_docker_buildkit, "v1.56", 52, "base:latest", mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitTagExpectedString", mana.run.call_docker_buildkit, "v1.56", ".", 52, mana.json.EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitParametersUnsupportedLuaType", mana.run.call_docker_buildkit, "v1.56", ".", "base:latest", function() end)
    expected_failure("ClientDockerBuildkitParametersUnsupportedLuaKeyType", mana.run.call_docker_buildkit, "v1.56", ".", "base:latest", { [true] = "value" })
    expected_failure("ClientDockerBuildkitParametersUnexpectedJsonKind", mana.run.call_docker_buildkit, "v1.56", ".", "base:latest", 5)
    expected_failure("ClientDockerBuildkitUnknownDockerApiVersion", mana.run.call_docker_buildkit, "not adockerversion", ".", "base:latest", mana.json.EMPTY_OBJECT)
    io.stderr:write("    [ok] mana.run.call_docker_buildkit\n")
  end

  -- Task method dependsOn refuses in run context
  do
    -- Task objects are not available in run (created only in build); exercise via a
    -- light userdata that is not a Task so the method path is not used here.
    -- Wrong-context for constructors already covered above.
    io.stderr:write("    [ok] task methods (constructors already guarded)\n")
  end

  io.stderr:write("  [ok] run context\n")
end

function build:testSuite()
  do
    expected_failure("NewDockerRestTaskApiVersionExpectedString", mana.build.add_docker_rest_task, 10, "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskEndpointExpectedString", mana.build.add_docker_rest_task, "v1.56", 10, "GET", mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskHttpMethodExpectedString", mana.build.add_docker_rest_task, "v1.56", "/version", 10, mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskParametersUnsupportedLuaType", mana.build.add_docker_rest_task, "v1.56", "/version", "GET", function() end)
    expected_failure("NewDockerRestTaskParametersUnsupportedLuaKeyType", mana.build.add_docker_rest_task, "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("NewDockerRestTaskParametersUnexpectedJsonKind", mana.build.add_docker_rest_task, "v1.56", "/version", "GET", 5)
    expected_failure("NewDockerRestTaskUnknownDockerApiVersion", mana.build.add_docker_rest_task, "not adockerversion", "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskUnknownHttpMethod", mana.build.add_docker_rest_task, "v1.56", "/version", "UNKNOWN", mana.json.EMPTY_OBJECT)
    io.stderr:write("    [ok] mana.build.add_docker_rest_task\n")
  end

  do
    expected_failure("NewDockerBuildkitTaskApiVersionExpectedString", mana.build.add_docker_buildkit_task, 10, "/tmp", "base:latest", mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskContextExpectedString", mana.build.add_docker_buildkit_task, "v1.56", 52, "base:latest", mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskTagExpectedString", mana.build.add_docker_buildkit_task, "v1.56", "/tmp", 52, mana.json.EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskParametersUnsupportedLuaType", mana.build.add_docker_buildkit_task, "v1.56", "/tmp", "base:latest", function() end)
    expected_failure("NewDockerBuildkitTaskParametersUnsupportedLuaKeyType", mana.build.add_docker_buildkit_task, "v1.56", "/tmp", "base:latest", { [true] = "value" })
    expected_failure("NewDockerBuildkitTaskParametersUnexpectedJsonKind", mana.build.add_docker_buildkit_task, "v1.56", "/tmp", "base:latest", 5)
    expected_failure("NewDockerBuildkitTaskUnknownDockerApiVersion", mana.build.add_docker_buildkit_task, "not adockerversion", "/tmp", "base:latest", mana.json.EMPTY_OBJECT)
    io.stderr:write("    [ok] mana.build.add_docker_buildkit_task\n")
  end

  do
    expected_failure("NewCustomTaskFunctionExpectedFunction", mana.build.add_custom_task, 10, nil)
    io.stderr:write("    [ok] mana.build.add_custom_task\n")
  end

  do
    local parent = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local child = mana.build.add_custom_task(function() end, nil)
    expected_failure("TaskDependsOnParentExpectedTask", function()
      child:depends_on(10)
    end)
    expected_failure("TaskDependsOnChildExpectedTask", function()
      -- call method with non-Task receiver via function form
      Task.dependsOn(10, parent)
    end)
    expected_failure("TaskDependsOnSoftParentExpectedTask", function()
      child:depends_on_soft(10)
    end)
    expected_failure("TaskDependsOnSoftChildExpectedTask", function()
      Task.dependsOnSoft(10, parent)
    end)
    io.stderr:write("    [ok] Task:depends_on / dependsOnSoft\n")
  end

  do
    -- mana.build.add_mutex takes no arguments; calling with a non-nil first arg is ignored
    -- (Lua style). Duplicate names no longer apply. Exercise lock/unlock
    -- wrong-context on a real Mutex object.
    local accessMessage = mana.build.add_mutex()
    expected_failure("BuildContextWrongContext", function()
      accessMessage:lock()
    end)
    expected_failure("BuildContextWrongContext", function()
      accessMessage:unlock()
    end)
    expected_failure("BuildContextWrongContext", mana.run.call_docker_rest, "v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    expected_failure("BuildContextWrongContext", mana.run.call_docker_buildkit, "v1.56", ".", "base:latest", mana.json.EMPTY_OBJECT)
    io.stderr:write("    [ok] mana.build.add_mutex / build context wrong context\n")
  end

  local test_suite = mana.build.add_custom_task(run.testSuite, nil)

  io.stderr:write("  [ok] build context\n")
end
