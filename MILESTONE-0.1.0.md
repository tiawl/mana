- side quests:
  - assert all function arguments and return values, pre/postconditions and invariants
  - tests:
    - check if some fatal could be err
    - check for full report.err and report.lua.err coverage
    - write tests for warning
    - improve current unit json tests
    - test the compatibility layer
- main quest:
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
    - add log level option + add more debug and informations + add report API for Lua
    - -f / --file option
    - configure log level and jobs into config file
