- side quests:
  - write tests for warning
  - add log level: add more debug and informations
  - -f / --file option
  - check if some fatal could be err
  - check for full log.err and log.lua.err coverage
  - check incoherences, potential bugs, optimizations, variable renaming and code simplifications
  - assert all function arguments and return values, pre/postconditions and invariants
  - all memory must be statically allocated at startup. No memory may be dynamically allocated (or freed and reallocated) after initialization.
  - reorg tests ?
  - improve current unit json tests
- main quest:
  - ffi implementation:
    - check for no hidden control flow into the api inherited from LuaJIT
    - Document the build vs run restriction on ffi.load prominently (it is easy to hit in an async scheduler).
    - ffi.gc(cdata, finalizer) -> ffi.defer: Essential for safe resource management (malloc/free, file handles, library-specific cleanup). Without it users must manually track lifetimes, which is error-prone in an async scheduler.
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
  - doc: check doc consistence with tests and source code
    - A “10-minute FFI” page: load libc, call a few functions, allocate a buffer, fill a struct, call a callback.
    - Side-by-side LuaJIT - mana (especially namespaces, ctype/cdata, set/unwrap).
    - Explicit list of supported / unsupported features (variadic callbacks, va_list, aggregates in varargs, etc.).
    - Real examples tied to mana’s domain (e.g. talking to a C library from a task without blocking the scheduler incorrectly).
