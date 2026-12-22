dofile("../common.lua")

function build:testSuite()

  assert_true(ptr_size == 4 or ptr_size == 8, "sizeof(void*) baseline")

  -- Basic multi-level pointer ctypes
  assert_true(int32_ptr2_t ~= nil, "int32_t ** not nil")
  local int32_ptr2_t_sz = mana.ffi.static_size_of(int32_ptr2_t)
  assert_true(int32_ptr2_t_sz == 4 or int32_ptr2_t_sz == 8, "sizeof(int32_t **)")
  assert_eq(int32_ptr2_t_sz, ptr_size, "sizeof(int32_t **) == sizeof(void*)")

  assert_true(int32_ptr3_t ~= nil, "int32_t *** not nil")
  assert_eq(mana.ffi.static_size_of(int32_ptr3_t), ptr_size, "sizeof(int32_t ***)")

  assert_true(int32_ptr4_t ~= nil, "int32_t **** not nil")
  assert_eq(mana.ffi.static_size_of(int32_ptr4_t), ptr_size, "sizeof(int32_t ****)")

  -- void* nesting
  assert_true(void_ptr2_t ~= nil, "void ** not nil")
  assert_eq(mana.ffi.static_size_of(void_ptr2_t), ptr_size, "sizeof(void **)")

  assert_true(void_ptr3_t ~= nil, "void *** not nil")
  assert_eq(mana.ffi.static_size_of(void_ptr3_t), ptr_size, "sizeof(void ***)")

  -- char** (common in libc: argv, environ, strtol endptr)
  assert_true(char_ptr2_t ~= nil, "char ** not nil")
  assert_eq(mana.ffi.static_size_of(char_ptr2_t), ptr_size, "sizeof(char **)")

  local const_char_pp = mana.ffi.ctype("libc", "const char **")
  assert_true(const_char_pp ~= nil, "const char ** not nil")
  assert_eq(mana.ffi.static_size_of(const_char_pp), ptr_size, "sizeof(const char **)")

  local char_const_p = mana.ffi.ctype("libc", "char * const *")
  assert_true(char_const_p ~= nil, "char * const * not nil")
  assert_eq(mana.ffi.static_size_of(char_const_p), ptr_size, "sizeof(char * const *)")

  -- Nested pointer cdata: allocate int32_t values, point at them, point at the pointers
  local vals = i32_arr(4)
  mana.ffi.arr_new_index(vals, 0, i32(10))
  mana.ffi.arr_new_index(vals, 1, i32(20))
  mana.ffi.arr_new_index(vals, 2, i32(30))
  mana.ffi.arr_new_index(vals, 3, i32(40))

  local p0 = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(vals))
  assert_eq(pget(p0, 0), 10, "int32_t* [0] via cast of array")
  assert_eq(pget(p0, 3), 40, "int32_t* [3]")

  -- Array of pointers (simulates int32_t *ptrs[4])
  local ptrs = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t *[4]"))
  for i = 0, 3 do
    mana.ffi.arr_new_index(ptrs, i, ptr_add(p0, i))
  end
  assert_eq(pget(mana.ffi.arr_index(ptrs, 0), 0), 10, "ptrs[0][0] through nested pointer")
  assert_eq(pget(mana.ffi.arr_index(ptrs, 1), 0), 20, "ptrs[1][0]")
  assert_eq(pget(mana.ffi.arr_index(ptrs, 2), 0), 30, "ptrs[2][0]")
  assert_eq(pget(mana.ffi.arr_index(ptrs, 3), 0), 40, "ptrs[3][0]")

  -- int32_t ** pointing at the first element of the pointer array
  local pp = mana.ffi.ptr_cast(int32_ptr2_t, mana.ffi.address_of(ptrs))
  assert_eq(pget(pget(pp, 0), 0), 10, "int32_t** [0][0]")
  assert_eq(pget(pget(pp, 1), 0), 20, "int32_t** [1][0]")
  assert_eq(pget(pget(ptr_add(pp, 2), 0), 0), 30, "pget(pp + 2, 0)[0]")
  assert_eq(pget(pget(pp, 3), 0), 40, "int32_t** [3][0]")

  -- Write through nested pointer
  pset(pget(pp, 1), 0, i32(200))
  assert_eq(mana.ffi.arr_index(vals, 1), 200, "write via int32_t** visible in base array")
  mana.ffi.arr_new_index(vals, 1, i32(20))  -- restore

  -- Triple nesting: int32_t *** -> int32_t ** -> int32_t * -> int32_t
  local ptrs2 = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t **[1]"))
  mana.ffi.arr_new_index(ptrs2, 0, pp)
  local ppp = mana.ffi.ptr_cast(int32_ptr3_t, mana.ffi.address_of(ptrs2))
  assert_eq(pget(pget(pget(ppp, 0), 0), 0), 10, "int32_t*** [0][0][0]")
  assert_eq(pget(pget(pget(ppp, 0), 2), 0), 30, "int32_t*** [0][2][0]")
  pset(pget(pget(ppp, 0), i32(0)), 0, i32(11))
  assert_eq(mana.ffi.arr_index(vals, 0), 11, "write via int32_t*** visible in base")
  mana.ffi.arr_new_index(vals, 0, i32(10))  -- restore

  -- NULL nested pointers
  local null_pp = mana.ffi.ptr_cast(int32_ptr2_t, mana.ffi.NULL)
  assert_true(cval(null_pp) == nil, "cast nil to int32_t**")
  local null_p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.NULL)
  assert_true(cval(null_p) == nil, "cast nil to int32_t*")

  -- Pointer-to-array: int32_t (*)[4]
  local ptr_to_arr_t = mana.ffi.ctype("types", "int32_t (*)[4]")
  assert_true(ptr_to_arr_t ~= nil, "int32_t (*)[4] not nil")
  assert_eq(mana.ffi.static_size_of(ptr_to_arr_t), ptr_size, "sizeof(int32_t (*)[4])")
  local pa = mana.ffi.ptr_cast(ptr_to_arr_t, mana.ffi.address_of(vals))
  assert_eq(mana.ffi.arr_index(pget(pa, 0), 1), 20, "int32_t (*)[4] index [0][1]")
  assert_eq(mana.ffi.arr_index(pget(pa, 0), 3), 40, "int32_t (*)[4] index [0][3]")

  -- Array of arrays / multi-dim
  local arr2d_t = mana.ffi.ctype("types", "int32_t [2][3]")
  assert_true(arr2d_t ~= nil, "int32_t [2][3] not nil")
  local a2 = mana.ffi.cdata(arr2d_t)
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 0), 0, i32(1))
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 0), 1, i32(2))
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 0), 2, i32(3))
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 1), 0, i32(4))
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 1), 1, i32(5))
  mana.ffi.arr_new_index(mana.ffi.arr_index(a2, 1), 2, i32(6))
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a2, 0), 0), 1, "2D array [0][0]")
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a2, 1), 2), 6, "2D array [1][2]")

  -- Function pointer types that take / return nested pointers
  local fn_char_pp = mana.ffi.ctype("libc", "char ** (*)(void)")
  assert_true(fn_char_pp ~= nil, "char ** (*)(void) not nil")
  assert_eq(mana.ffi.static_size_of(fn_char_pp), ptr_size, "sizeof(char ** (*)(void))")

  local fn_void_pp = mana.ffi.ctype("libc", "void (*)(void **)")
  assert_true(fn_void_pp ~= nil, "void (*)(void **) not nil")
  assert_eq(mana.ffi.static_size_of(fn_void_pp), ptr_size, "sizeof(void (*)(void **))")

  -- libc: strtol / strtoul with char **endptr (nested pointer out-param)
  do
    local buf = mana.ffi.cdata(mana.ffi.ctype("libc", "char[32]"))
    mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("12345xyz"))
    local endptr = mana.ffi.cdata(mana.ffi.ctype("libc", "char *[1]"))
    mana.ffi.arr_new_index(endptr, 0, mana.ffi.ptr_cast(char_ptr_t, mana.ffi.NULL))

    local n = mana.ffi.call(mana.ffi.C.libc.strtol, mana.ffi.address_of(buf), mana.ffi.address_of(endptr), i(10))
    assert_eq(cval(n), 12345, "strtol parses 12345")
    assert_true(mana.ffi.arr_index(endptr, 0) ~= nil, "strtol sets endptr")
    assert_eq(mana.ffi.string_from_ptr(mana.ffi.arr_index(endptr, 0)), "xyz", "strtol endptr points at remainder")

    mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("0xff"))
    local _u = mana.ffi.call(mana.ffi.C.libc.strtoul, mana.ffi.address_of(buf), mana.ffi.address_of(endptr), i(16))
    assert_eq(cval(_u), 255, "strtoul 0xff base 16")
    assert_eq(mana.ffi.string_from_ptr(mana.ffi.arr_index(endptr, 0)), "", "strtoul endptr at end of string")

    -- NULL endptr is allowed by libc (ignore remainder)
    local n2 = mana.ffi.call(mana.ffi.C.libc.strtol, cstr("42"), mana.ffi.NULL, i(10))
    assert_eq(cval(n2), 42, "strtol with NULL endptr")

    -- strtoll / strtoull also take char **
    mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("-9223372036854775807"))
    local ll = mana.ffi.call(mana.ffi.C.libc.strtoll, mana.ffi.address_of(buf), mana.ffi.address_of(endptr), i(10))
    assert_eq(cval(ll), -9223372036854775807, "strtoll min-ish")
    assert_eq(mana.ffi.string_from_ptr(mana.ffi.arr_index(endptr, 0)), "", "strtoll endptr exhausted")

    io.stderr:write("  [ok] libc strto* with char **endptr\n")
  end

  -- libc: getenv returns char*; setenv/unsetenv exercise char*
  do
    local name = "MANA_FFI_NESTED_PTR_TEST"
    mana.ffi.call(mana.ffi.C.libc.unsetenv, cstr(name))
    assert_true(cval(mana.ffi.call(mana.ffi.C.libc.getenv, cstr(name))) == nil, "getenv missing -> NULL")
    assert_eq(mana.ffi.call(mana.ffi.C.libc.setenv, cstr(name), cstr("nested-ok"), i(1)), 0, "setenv")
    local g = mana.ffi.call(mana.ffi.C.libc.getenv, cstr(name))
    assert_true(g ~= nil, "getenv after setenv")
    assert_eq(mana.ffi.string_from_ptr(g), "nested-ok", "getenv value")
    mana.ffi.call(mana.ffi.C.libc.unsetenv, cstr(name))
    assert_true(cval(mana.ffi.call(mana.ffi.C.libc.getenv, cstr(name))) == nil, "getenv after unsetenv")
    io.stderr:write("  [ok] libc getenv/setenv (char *)\n")
  end

  -- Cast between nested pointer levels
  do
    local as_void_pp = mana.ffi.ptr_cast(void_ptr2_t, mana.ffi.address_of(ptrs))
    assert_true(as_void_pp ~= nil, "cast int32_t** view as void**")
    local back = mana.ffi.ptr_cast(int32_ptr2_t, as_void_pp)
    assert_eq(pget(pget(back, 0), 0), 10, "round-trip cast through void**")

    local as_char_pp = mana.ffi.ptr_cast(char_ptr2_t, mana.ffi.address_of(ptrs))
    assert_true(as_char_pp ~= nil, "cast to char**")
    io.stderr:write("  [ok] nested pointer casts\n")
  end

  -- Pointer difference / arithmetic on nested pointer types
  do
    assert_eq(ptr_diff(pget(pp, 3), pget(pp, 0)), 3, "int32_t** difference (element count)")
    assert_eq(ptr_diff(ptr_add(pp, 3), pp), 3, "int32_t** + 3 difference")
    local mid = ptr_add(pp, 1)
    assert_eq(pget(pget(mid, 0), 0), 20, "(pp + 1)[0][0]")
    assert_eq(pget(pget(mid, -1), 0), 10, "(pp + 1)[-1][0] negative index")
    io.stderr:write("  [ok] nested pointer arithmetic\n")
  end

  -- Struct containing nested pointers (libc-like pattern)
  do
    mana.ffi.namespace("nested_ptr_struct")
    mana.ffi.cdef("nested_ptr_struct", [[
      typedef int int32_t;
      struct argv_view {
        int argc;
        char **argv;
      };
      struct matrix_view {
        int rows;
        int cols;
        int32_t **data;
      };
    ]])
    local argv_view_t = mana.ffi.ctype("nested_ptr_struct", "struct argv_view")
    assert_true(argv_view_t ~= nil, "struct argv_view ctype")
    local av = mana.ffi.cdata(argv_view_t)
    mana.ffi.struct_new_index(av, "argc", i32(0))
    mana.ffi.struct_new_index(av, "argv", mana.ffi.ptr_cast(char_ptr2_t, mana.ffi.NULL))
    assert_eq(mana.ffi.struct_index(av, "argc"), 0, "argv_view.argc")
    assert_true(cval(mana.ffi.struct_index(av, "argv")) == nil, "argv_view.argv NULL")

    local matrix_t = mana.ffi.ctype("nested_ptr_struct", "struct matrix_view")
    local mv = mana.ffi.cdata(matrix_t)
    mana.ffi.struct_new_index(mv, "rows", i32(2))
    mana.ffi.struct_new_index(mv, "cols", i32(2))
    mana.ffi.struct_new_index(mv, "data", pp)
    assert_eq(pget(pget(mana.ffi.struct_index(mv, "data"), 0), 0), 10, "matrix_view.data[0][0]")
    assert_eq(pget(pget(mana.ffi.struct_index(mv, "data"), 1), 0), 20, "matrix_view.data[1][0]")
    io.stderr:write("  [ok] struct with nested pointer members\n")
  end

  -- Mixed: pointer to function pointer, pointer to pointer to function
  do
    local t1 = mana.ffi.ctype("types", "int (**)(int, int)")
    assert_true(t1 ~= nil, "int (**)(int, int) not nil")
    assert_eq(mana.ffi.static_size_of(t1), ptr_size, "sizeof(int (**)(int, int))")

    local t2 = mana.ffi.ctype("types", "int *(*(*)(void))(int)")
    assert_true(t2 ~= nil, "complex nested fn/ptr not nil")
    assert_eq(mana.ffi.static_size_of(t2), ptr_size, "sizeof complex nested fn/ptr")
    io.stderr:write("  [ok] nested function/pointer ctypes\n")
  end

  io.stderr:write("[ok] nested pointer types (edge cases)\n")

  -- Extra pointer / string edge cases on common libc entry points
  do
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcpy, 1, "src")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcpy, "dest", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcpy, {}, "src")
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.strcpy, "dest", {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcmp, 1, "b", 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcmp, "a", 1, 1)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcmp, "a", "b", {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcmp, "a", "b", true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.memcmp, "a", "b", function() end)

    -- labs / llabs type checks (plain Lua values)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.labs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.labs, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.llabs, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.llabs, function() end)
    local i32 = i32(5)
    -- int32 cdata does not convert to long / long long
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.labs, i32)
    assert_fails("CFromLuaUnsupportedFfiType", mana.ffi.C.libc.llabs, i32)
    -- matching kinds succeed
    local _l = l(-5)
    local _ll = ll(-5)
    assert(cval(mana.ffi.call(mana.ffi.C.libc.labs, _l)) == 5)
    assert(cval(mana.ffi.call(mana.ffi.C.libc.llabs, _ll)) == 5)

    io.stderr:write("[ok] extra libc pointer / integer edges\n")
  end

end
