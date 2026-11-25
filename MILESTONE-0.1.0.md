- side quests:
  - make docker.Client a singleton
  - remove jq dependency
  - remove src/client.zig and dispatch its content
  - write tests for warning
  - add log level:
    - add more debug and informations
    - configure hook ?
- main quest:
  - ffi implementation:
    - finish ok test:
      - check incoherences, potential bugs, refactoring, optimizations
      - more complete tests for the very last tests
    - compare with luajit ffi features:
      - ffi.gc(cdata, finalizer) -> ffi.defer: Essential for safe resource management (malloc/free, file handles, library-specific cleanup). Without it users must manually track lifetimes, which is error-prone in an async scheduler.
      - ffi.metatype(ct, metatable): Lets you attach methods, __tostring, __eq, operators, etc. to C types. Transforms raw structs into pleasant Lua objects.
      - More complete set of metamethods on cdata (__tostring, __len, __concat, bitwise operators where meaningful, etc.).
      - Cleaner pointer/array indexing and arithmetic edge cases.
      - Fuller variadic support and easier vararg handling.
      - Better support for anonymous structs/unions, flexible array members, and some GCC/MSVC attributes that LuaJIT accepts.
      - should we use vm.raiseError() instead of log.err for Lua errors ?
  - test ffi error cases
  - add teal support:
    ```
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
  - doc
