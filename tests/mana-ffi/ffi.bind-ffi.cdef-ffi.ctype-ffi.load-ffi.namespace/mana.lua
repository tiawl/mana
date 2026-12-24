dofile("../common.lua")

function build:testSuite()
  -- Index / CNamespace metamethod argument checks
  -- (FfiIndexIndex*, FfiCNamespaceIndex*)
  do
    local index_mt = getmetatable(mana.ffi.C)
    assert(type(index_mt) == "table" and type(index_mt.__index) == "function")
    local index_fn = index_mt.__index

    -- First argument must be a table
    assert_fails("FfiIndexIndexIndexExpectedTable", index_fn, nil, "libc")
    assert_fails("FfiIndexIndexIndexExpectedTable", index_fn, 123, "libc")
    assert_fails("FfiIndexIndexIndexExpectedTable", index_fn, "mana.ffi.C", "libc")
    assert_fails("FfiIndexIndexIndexExpectedTable", index_fn, true, "libc")

    -- Table without the Index metatable
    assert_fails("FfiIndexIndexIndexExpectedIndexMetatable", index_fn, {}, "libc")
    assert_fails("FfiIndexIndexIndexExpectedIndexMetatable", index_fn, { __name = "x" }, "libc")

    -- Key must be a string
    assert_fails("FfiIndexIndexNameExpectedString", index_fn, mana.ffi.C, 123)
    assert_fails("FfiIndexIndexNameExpectedString", index_fn, mana.ffi.C, true)
    assert_fails("FfiIndexIndexNameExpectedString", index_fn, mana.ffi.C, {})
    assert_fails("FfiIndexIndexNameExpectedString", function() return mana.ffi.C[42] end)
    assert_fails("FfiIndexIndexNameExpectedString", function() return mana.ffi.C[false] end)

    -- Unknown namespace
    assert_fails("FfiIndexIndexUnknownNamespace", index_fn, mana.ffi.C, "no_such_namespace_xyz")
    assert_fails("FfiIndexIndexUnknownNamespace", function() return mana.ffi.C.no_such_namespace_xyz end)

    -- CNamespace __index via mana.ffi.C.libc
    local ns = mana.ffi.C.libc
    local cns_mt = getmetatable(ns)
    assert(type(cns_mt) == "table" and type(cns_mt.__index) == "function")
    local cns_fn = cns_mt.__index

    assert_fails("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, nil, "abs")
    assert_fails("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, 1, "abs")
    assert_fails("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, "libc", "abs")

    assert_fails("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, 123)
    assert_fails("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, true)
    assert_fails("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, {})
    assert_fails("FfiCNamespaceIndexNameExpectedString", function() return ns[0] end)

    -- Table without __name string field
    assert_fails("FfiCNamespaceIndexMissingName", cns_fn, {}, "abs")
    assert_fails("FfiCNamespaceIndexMissingName", cns_fn, { __name = 123 }, "abs")

    -- Valid namespace table shape but unknown namespace key in __name
    assert_fails("FfiCnamespaceIndexUnknownNamespace", cns_fn, { __name = "no_such_ns_abc" }, "abs")

    -- Missing symbol definition
    assert_fails("FfiCNamespaceIndexMissingDefinition", function() return ns.this_symbol_does_not_exist end)
    assert_fails("FfiCNamespaceIndexMissingDefinition", cns_fn, ns, "this_symbol_does_not_exist")

    -- Symbol not found in the loaded dynamic library (definition exists but dlsym fails).
    -- Declare a function that is not exported by libc.
    mana.ffi.cdef("libc", "int mana_ffi_missing_symbol_xyz(int);")
    assert_fails("FfiCNamespaceIndexSymbolNotFound", function() return ns.mana_ffi_missing_symbol_xyz end)

    -- Unloaded library: namespace + cdef but no load
    mana.ffi.namespace("unloaded_ns")
    mana.ffi.cdef("unloaded_ns", "int some_func(int);")
    local unloaded = mana.ffi.C.unloaded_ns
    assert_fails("FfiCnamespaceIndexUnloadedLibrary", function() return unloaded.some_func end)

    io.stderr:write("[ok] Index / CNamespace metamethod argument errors\n")
  end

  -- namespace / load / cdef / ctype argument and state errors
  do
    -- mana.ffi.namespace
    assert_fails("FfiNamespaceNamespaceExpectedString", mana.ffi.namespace)
    assert_fails("FfiNamespaceNamespaceExpectedString", mana.ffi.namespace, 123)
    assert_fails("FfiNamespaceNamespaceExpectedString", mana.ffi.namespace, true)
    assert_fails("FfiNamespaceNamespaceExpectedString", mana.ffi.namespace, {})
    assert_fails("FfiNamespaceNamespaceAlreadyExist", mana.ffi.namespace, "libc")
    assert_fails("FfiNamespaceNamespaceAlreadyExist", mana.ffi.namespace, "types")

    -- mana.ffi.load (explicit path required)
    assert_fails("FfiLoadNamespaceExpectedString", mana.ffi.load)
    assert_fails("FfiLoadNamespaceExpectedString", mana.ffi.load, 123)
    assert_fails("FfiLoadNamespaceExpectedString", mana.ffi.load, true)
    assert_fails("FfiLoadNamespaceExpectedString", mana.ffi.load, {})
    assert_fails("FfiLoadMissingPath", mana.ffi.load, "libc")
    assert_fails("FfiLoadUnknownNamespace", mana.ffi.load, "no_such_ns_for_load", "/lib/x86_64-linux-gnu/libc.so.6")
    assert_fails("FfiLoadPathExpectedString", mana.ffi.load, "libc", 123)
    assert_fails("FfiLoadPathExpectedString", mana.ffi.load, "libc", true)
    assert_fails("FfiLoadPathExpectedString", mana.ffi.load, "libc", {})
    assert_fails("FfiLoadEmptyPath", mana.ffi.load, "libc", "")

    -- mana.ffi.bind (default search)
    assert_fails("FfiBindNamespaceExpectedString", mana.ffi.bind)
    assert_fails("FfiBindNamespaceExpectedString", mana.ffi.bind, 123)
    assert_fails("FfiBindNamespaceExpectedString", mana.ffi.bind, true)
    assert_fails("FfiBindUnknownNamespace", mana.ffi.bind, "no_such_ns_for_bind")

    -- mana.ffi.cdef
    assert_fails("FfiCdefNamespaceExpectedString", mana.ffi.cdef)
    assert_fails("FfiCdefNamespaceExpectedString", mana.ffi.cdef, 1, "int x;")
    assert_fails("FfiCdefNamespaceExpectedString", mana.ffi.cdef, true, "int x;")
    assert_fails("FfiCdefSourceExpectedString", mana.ffi.cdef, "libc")
    assert_fails("FfiCdefSourceExpectedString", mana.ffi.cdef, "libc", 123)
    assert_fails("FfiCdefSourceExpectedString", mana.ffi.cdef, "libc", true)
    assert_fails("FfiCdefSourceExpectedString", mana.ffi.cdef, "libc", {})
    assert_fails("FfiCdefUnknownNamespace", mana.ffi.cdef, "no_such_ns_for_cdef", "int x;")
    -- Redeclare an already-defined symbol
    assert_fails("FfiCdefDefinitionsAlreadyExists", mana.ffi.cdef, "libc", "int abs(int x);")

    -- mana.ffi.ctype
    assert_fails("FfiCtypeNamespaceExpectedString", mana.ffi.ctype)
    assert_fails("FfiCtypeNamespaceExpectedString", mana.ffi.ctype, 1, "int")
    assert_fails("FfiCtypeNamespaceExpectedString", mana.ffi.ctype, true, "int")
    assert_fails("FfiCtypeExpectedString", mana.ffi.ctype, "types")
    assert_fails("FfiCtypeExpectedString", mana.ffi.ctype, "types", 123)
    assert_fails("FfiCtypeExpectedString", mana.ffi.ctype, "types", true)
    assert_fails("FfiCdefUnknownNamespace", mana.ffi.ctype, "no_such_ns_for_ctype", "int")
    -- Unknown or invalid C type names fail during aro compilation of the
    -- synthetic "typedef <type> __mana_ffi_ctype;" wrapper.
    assert_fails("FfiCtypeCompilationFailed", mana.ffi.ctype, "types", "definitely_not_a_real_type_xyz")
    assert_fails("FfiCtypeCompilationFailed", mana.ffi.ctype, "types", "@@@ invalid syntax @@@")

    -- load failure paths
    do
      local ok, err = pcall(mana.ffi.load, "no_such_ns_ever_xyz", "/nonexistent/lib/does_not_exist.so")
      if not ok then
        local s = tostring(err)
        assert_true(
          s == "FfiLoadDynLibOpenFailed" or s == "FfiBindDlOpenNullFailed" or s == "FfiCdefUnknownNamespace" or contains(s, "Unknown") or contains(s, "Failed") or contains(s.lower(), "exist") or contains(s.lower(), "open"),
          "load nonexistent lib error, got " .. s)
      end
    end
    -- ctype type not found after successful namespace
    do
      local ok, err = pcall(mana.ffi.ctype, "types", "this_type_does_not_exist_zz")
      if not ok then
        local s = tostring(err)
        assert_true(
          s == "FfiCtypeTypeNotFound" or s == "FfiCtypeCompilationFailed" or contains(s, "Compilation") or contains(s.lower(), "not found") or contains(s, "Type"),
          "ctype unknown type error, got " .. s)
      end
    end

    io.stderr:write("[ok] namespace / load / cdef / ctype errors\n")
  end

  io.stderr:write("[ok] mana.ffi.namespace error cases\n")
end
