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

function run:testSuite(outputs, build_data)
  do
    expected_failure("RunContextWrongContext", newCustomTask, "bye", function() end, nil)
    expected_failure("RunContextWrongContext", newDockerRestTask, "get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", newDockerBuildkitTask, "build_base", "v1.56", ".", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", newMutex, "myMutex")
    expected_failure("RunContextWrongContext", taskDependsOn, "task1", "task2")
    io.stderr:write("    [ok] run context wrong context\n")
  end

  do
    expected_failure("ClientDockerRestApiVersionExpectedString", dockerRest, 10, "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerRestEndpointExpectedString", dockerRest, "v1.56", 10, "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerRestHttpMethodExpectedString", dockerRest, "v1.56", "/version", 10, JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerRestParametersUnsupportedLuaType", dockerRest, "v1.56", "/version", "GET", function() end)
    expected_failure("ClientDockerRestParametersUnsupportedLuaKeyType", dockerRest, "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("ClientDockerRestParametersUnexpectedJsonKind", dockerRest, "v1.56", "/version", "GET", 5)
    expected_failure("ClientDockerRestUnknownDockerApiVersion", dockerRest, "not adockerversion", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerRestUnknownHttpMethod", dockerRest, "v1.56", "/version", "UNKNOWN", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] dockerRest\n")
  end

  do
    expected_failure("ClientDockerBuildkitApiVersionExpectedString", dockerBuildkit, 10, ".", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitContextExpectedString", dockerBuildkit, "v1.56", 52, "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitTagExpectedString", dockerBuildkit, "v1.56", ".", 52, JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildkitParametersUnsupportedLuaType", dockerBuildkit, "v1.56", ".", "base:latest", function() end)
    expected_failure("ClientDockerBuildkitParametersUnsupportedLuaKeyType", dockerBuildkit, "v1.56", ".", "base:latest", { [true] = 0 })
    expected_failure("ClientDockerBuildkitParametersUnexpectedJsonKind", dockerBuildkit, "v1.56", ".", "base:latest", 77)
    expected_failure("ClientDockerBuildkitUnknownDockerApiVersion", dockerBuildkit, "not adockerversion", ".", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] dockerBuildkit\n")
  end

  do
    expected_failure("LockMutexMutexIdExpectedString", lockMutex, 10)
    expected_failure("LockMutexMutexIdUnknown", lockMutex, "unknown")
    expected_failure("UnlockMutexMutexIdExpectedString", unlockMutex, 10)
    expected_failure("UnlockMutexMutexIdUnknown", unlockMutex, "unknown")
    io.stderr:write("    [ok] lockMutex/unlockMutex\n")
  end

  io.stderr:write("  [ok] run context\n")
  io.stderr:write("=== All pcallable errors tests passed ===\n")
end

function build:testSuite()
  io.stderr:write("=== Pcallable errors test suite ===\n")

  do
    expected_failure("NewDockerRestTaskTaskIdExpectedString", newDockerRestTask, 10, "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskApiVersionExpectedString", newDockerRestTask, "get_docker_version", 10, "/unknown", "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskEndpointExpectedString", newDockerRestTask, "get_docker_version", "v1.56", 10, "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskHttpMethodExpectedString", newDockerRestTask, "get_docker_version", "v1.56", "/version", 10, JSON_EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskParametersUnsupportedLuaType", newDockerRestTask, "get_docker_version", "v1.56", "/version", "GET", function() end)
    expected_failure("NewDockerRestTaskParametersUnsupportedLuaKeyType", newDockerRestTask, "get_docker_version", "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("NewDockerRestTaskParametersUnexpectedJsonKind", newDockerRestTask, "get_docker_version", "v1.56", "/version", "GET", 5)
    expected_failure("NewDockerRestTaskUnknownHttpMethod", newDockerRestTask, "get_docker_version", "v1.56", "/version", "UNKNOWN", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerRestTaskUnknownDockerApiVersion", newDockerRestTask, "get_docker_version", "not adockerversion", "/version", "GET", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] newDockerRestTask\n")
  end

  do
    expected_failure("NewDockerBuildkitTaskTaskIdExpectedString", newDockerBuildkitTask, 10, "v1.56", "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskApiVersionExpectedString", newDockerBuildkitTask, "build_base", 10, "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskContextExpectedString", newDockerBuildkitTask, "build_base", "v1.56", 47, "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskTagExpectedString", newDockerBuildkitTask, "build_base", "v1.56", "/tmp", 47, JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildkitTaskParametersUnsupportedLuaType", newDockerBuildkitTask, "build_base", "v1.56", "/tmp", "base:latest", function() end)
    expected_failure("NewDockerBuildkitTaskParametersUnsupportedLuaKeyType", newDockerBuildkitTask, "build_base", "v1.56", "/tmp", "base:latest", { [true] = "value" })
    expected_failure("NewDockerBuildkitTaskParametersUnexpectedJsonKind", newDockerBuildkitTask, "build_base", "v1.56", "/tmp", "base:latest", 5)
    expected_failure("NewDockerBuildkitTaskUnknownDockerApiVersion", newDockerBuildkitTask, "build_base", "not adockerversion", "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] newDockerBuildkitTask\n")
  end

  do
    expected_failure("NewCustomTaskTaskIdExpectedString", newCustomTask, 10, function() end, nil)
    expected_failure("NewCustomTaskFunctionExpectedFunction", newCustomTask, "hello", 10, nil)
    expected_failure("DuplicatedTaskId", function()
      newCustomTask("dup_custom", function() end, nil)
      newCustomTask("dup_custom", function() end, nil)
    end)
    io.stderr:write("    [ok] newCustomTask\n")
  end

  do
    expected_failure("TaskDependsOnChildIdExpectedString", taskDependsOn, 10, "parent")
    expected_failure("TaskDependsOnParentIdExpectedString", taskDependsOn, "child", 10)
    expected_failure("DuplicatedTaskId", function()
      newDockerRestTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
      newDockerRestTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    end)
    expected_failure("UndefinedChildTaskId", function()
      newDockerRestTask("get_docker_version_2", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
      taskDependsOn("get_platform", "get_docker_version_2")
    end)
    expected_failure("UndefinedParentTaskId", function()
      newDockerRestTask("get_docker_version_3", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
      taskDependsOn("get_docker_version_3", "get_platform")
    end)
    io.stderr:write("    [ok] taskDependsOn\n")
  end

  do
    expected_failure("NewMutexMutexIdExpectedString", newMutex, 10)
    expected_failure("NewMutexMutexIdAlreadyExists", function()
      newMutex("mutex")
      newMutex("mutex")
    end)
    io.stderr:write("    [ok] newMutex\n")
  end

  do
    newMutex("accessMessage")
    expected_failure("BuildContextWrongContext", lockMutex, "accessMessage")
    expected_failure("BuildContextWrongContext", unlockMutex, "accessMessage")
    expected_failure("BuildContextWrongContext", dockerRest, "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("BuildContextWrongContext", dockerBuildkit, "v1.56", ".", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] build context wrong context\n")
  end

  newCustomTask("test_suite", run.testSuite, nil)

  io.stderr:write("  [ok] build context\n")
end
