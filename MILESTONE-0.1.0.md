- side quests:
  - use local arenas instead of a global one and do not pass arena
  - rename all non-ffi pushed functions: newDockerRestTask, dockerBuildkit, ...
  - assert all function arguments and return values, pre/postconditions and invariants
  - all memory must be statically allocated at startup. No memory may be dynamically allocated (or freed and reallocated) after initialization.
  - tests:
    - check if some fatal could be err
    - check for full log.err and log.lua.err coverage
    - split ffi test suites: dispach ./old + dispatch ./pcallable + dispatch linked test suites (./ffi.set_ffi.unwrap for example)
    - reorg tests
    - write tests for warning
    - improve current unit json tests
    - test the compatibility layer
- main quest:
  - ffi implementation:
    - bool specific converters
    - check if some features are not redundant between several ffi functions
    - check for no hidden control flow into the api inherited from LuaJIT
  - add teal support:
    ```c
    // Load the Teal compiler
    luaL_loadbuffer(L, tl_content, strlen(tl_content), "tl.lua");
    lua_call(L, 0, 0);

    // Install the Teal package loader
    // This allows require() to automatically compile .tl files
    lua_getglobal(L, "tl");
    lua_getfield(L, -1, "loader");
    lua_call(L, 0, 0);

    lua_getglobal(L, "require");      // 1. Get the require function
    lua_pushstring(L, user_config_path_tl); // 2. Push the module name string
    if (lua_pcall(L, 1, 1, 0) != 0) { // 3. Call with 1 arg, expect 1 result
        // Handle error via lua_tostring(L, -1)
    }
    // The returned module table is now on the top of the stack
    ```
  - docker-cli poc using Teal
  - options:
    - add log level: add more debug and informations: add log API for Lua ?
    - -f / --file option
    - -j / --jobs option
    - configure log level and jobs into config file
  - other target than Linux only
