local function expected_failure(err_id, func, ...)
  local ok, err = pcall(func, ...)
  if ok then
    error("is expected to fail but it succeed")
  end
  if err:id() ~= err_id then
    error("is expected to fail with " .. err_id .. " but fail with " .. err:id())
  end
  io.stderr:write("      [ok] " .. err_id .. "\n")
end

function run:testSuite(outputs, build_data)
  do
    expected_failure("RunContextWrongContext", newCustomTask, "bye", function() end, nil)
    expected_failure("RunContextWrongContext", newDockerTask, "get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", newDockerBuildTask, "build_base", "v1.56", ".", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("RunContextWrongContext", newMutex, "myMutex")
    expected_failure("RunContextWrongContext", taskDependsOn, "task1", "task2")
    io.stderr:write("    [ok] run context wrong context\n")
  end

  do
    expected_failure("ClientDockerApiVersionExpectedString", docker, 10, "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerEndpointExpectedString", docker, "v1.56", 10, "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerHttpMethodExpectedString", docker, "v1.56", "/version", 10, JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerParametersUnsupportedLuaType", docker, "v1.56", "/version", "GET", function() end)
    expected_failure("ClientDockerParametersUnsupportedLuaKeyType", docker, "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("ClientDockerParametersUnexpectedJsonKind", docker, "v1.56", "/version", "GET", 5)
    expected_failure("ClientDockerUnknownDockerApiVersion", docker, "not adockerversion", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerUnknownHttpMethod", docker, "v1.56", "/version", "UNKNOWN", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] docker\n")
  end

  do
    expected_failure("ClientDockerBuildApiVersionExpectedString", dockerBuild, 10, ".", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildContextExpectedString", dockerBuild, "v1.56", 52, "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildTagExpectedString", dockerBuild, "v1.56", ".", 52, JSON_EMPTY_OBJECT)
    expected_failure("ClientDockerBuildParametersUnsupportedLuaType", dockerBuild, "v1.56", ".", "base:latest", function() end)
    expected_failure("ClientDockerBuildParametersUnsupportedLuaKeyType", dockerBuild, "v1.56", ".", "base:latest", { [true] = 0 })
    expected_failure("ClientDockerBuildParametersUnexpectedJsonKind", dockerBuild, "v1.56", ".", "base:latest", 77)
    expected_failure("ClientDockerBuildUnknownDockerApiVersion", dockerBuild, "not adockerversion", ".", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] dockerBuild\n")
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
    expected_failure("NewDockerTaskTaskIdExpectedString", newDockerTask, 10, "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerTaskApiVersionExpectedString", newDockerTask, "get_docker_version", 10, "/unknown", "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerTaskEndpointExpectedString", newDockerTask, "get_docker_version", "v1.56", 10, "GET", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerTaskHttpMethodExpectedString", newDockerTask, "get_docker_version", "v1.56", "/version", 10, JSON_EMPTY_OBJECT)
    expected_failure("NewDockerTaskParametersUnsupportedLuaType", newDockerTask, "get_docker_version", "v1.56", "/version", "GET", function() end)
    expected_failure("NewDockerTaskParametersUnsupportedLuaKeyType", newDockerTask, "get_docker_version", "v1.56", "/version", "GET", { [true] = "value" })
    expected_failure("NewDockerTaskParametersUnexpectedJsonKind", newDockerTask, "get_docker_version", "v1.56", "/version", "GET", 5)
    expected_failure("NewDockerTaskUnknownHttpMethod", newDockerTask, "get_docker_version", "v1.56", "/version", "UNKNOWN", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerTaskUnknownDockerApiVersion", newDockerTask, "get_docker_version", "not adockerversion", "/version", "GET", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] newDockerTask\n")
  end

  do
    expected_failure("NewDockerBuildTaskTaskIdExpectedString", newDockerBuildTask, 10, "v1.56", "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildTaskApiVersionExpectedString", newDockerBuildTask, "build_base", 10, "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildTaskContextExpectedString", newDockerBuildTask, "build_base", "v1.56", 47, "base:latest", JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildTaskTagExpectedString", newDockerBuildTask, "build_base", "v1.56", "/tmp", 47, JSON_EMPTY_OBJECT)
    expected_failure("NewDockerBuildTaskParametersUnsupportedLuaType", newDockerBuildTask, "build_base", "v1.56", "/tmp", "base:latest", function() end)
    expected_failure("NewDockerBuildTaskParametersUnsupportedLuaKeyType", newDockerBuildTask, "build_base", "v1.56", "/tmp", "base:latest", { [true] = "value" })
    expected_failure("NewDockerBuildTaskParametersUnexpectedJsonKind", newDockerBuildTask, "build_base", "v1.56", "/tmp", "base:latest", 5)
    expected_failure("NewDockerBuildTaskUnknownDockerApiVersion", newDockerBuildTask, "build_base", "not adockerversion", "/tmp", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] newDockerBuildTask\n")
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
      newDockerTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
      newDockerTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    end)
    expected_failure("UndefinedChildTaskId", function()
      newDockerTask("get_docker_version_2", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
      taskDependsOn("get_platform", "get_docker_version_2")
    end)
    expected_failure("UndefinedParentTaskId", function()
      newDockerTask("get_docker_version_3", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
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
    expected_failure("BuildContextWrongContext", docker, "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    expected_failure("BuildContextWrongContext", dockerBuild, "v1.56", ".", "base:latest", JSON_EMPTY_OBJECT)
    io.stderr:write("    [ok] build context wrong context\n")
  end

  newCustomTask("test_suite", run.testSuite, nil)

  io.stderr:write("  [ok] build context\n")
end
