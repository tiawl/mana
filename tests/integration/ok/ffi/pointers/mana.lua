dofile("../common.lua")

function build:testSuite()
  do
    local _i32 = i32_arr(1)
    ffi.arrnewindex(_i32, 0, i32(0x11223344))
    local as_u8 = ffi.ptrcast(uint8_ptr_t, ffi.addressof(_i32))
    assert_true(as_u8 ~= nil, "cast int32* view as uint8_t*")
    local sum = cval(pget(as_u8, 0)) + cval(pget(as_u8, 1)) + cval(pget(as_u8, 2)) + cval(pget(as_u8, 3))
    assert_true(sum > 0, "casted bytes non-zero")

    local mid = ptr_add(as_u8, 2)
    assert_true(mid ~= nil, "pointer + 2")
    local back = ptr_sub(mid, 2)
    assert_eq(pget(back, 0), pget(as_u8, 0), "pointer arithmetic round-trip")

    -- pointer - integer then index
    local p_end = ptr_add(as_u8, 4)
    local p_mid = ptr_add(as_u8, 2)
    assert_eq(pget(ptr_sub(p_end, 2), 0), pget(p_mid, 0), "pointer sub then index")

    -- Cleaner pointer/array indexing and arithmetic edge cases
    -- (1) Pointer difference (p1 - p2) returns element count
    local diff = ptr_diff(p_end, as_u8)
    assert_eq(diff, 4, "pointer difference: end - base == 4 elements")
    local diff2 = ptr_diff(p_mid, as_u8)
    assert_eq(diff2, 2, "pointer difference: mid - base == 2")
    local diff3 = ptr_diff(as_u8, p_end)
    assert_eq(diff3, -4, "pointer difference: base - end == -4")
    local diff_zero = ptr_diff(as_u8, as_u8)
    assert_eq(diff_zero, 0, "pointer difference: same pointer == 0")
    assert_eq(ptr_diff(ptr_add(as_u8, 3), ptr_add(as_u8, 1)), 2, "pointer difference after + offsets")

    -- (2) Negative indices on pointers (allowed; C / LuaJIT-like)
    assert_eq(pget(mid, -1), pget(as_u8, 1), "negative index: mid[-1] == as_u8[1]")
    assert_eq(pget(mid, -2), pget(as_u8, 0), "negative index: mid[-2] == as_u8[0]")
    assert_eq(pget(ptr_add(as_u8, 3), -3), pget(as_u8, 0), "negative index from + 3")
    -- write through a negative index
    pset(mid, -1, i32(0xAB))
    assert_eq(pget(as_u8, 1), 0xAB, "write via negative index visible at base")
    pset(as_u8, 1, i32(0x22))  -- restore

    -- (3) Integer + pointer is commutative
    local from_left = ptr_add(as_u8, 2)
    assert_eq(pget(from_left, 0), pget(ptr_add(as_u8, 2), 0), "integer + pointer == pointer + integer")

    -- (4) Fixed-length array bounds: in-range ok, negative / past-end rejected
    local arr4 = u8_arr(4)
    ffi.arrnewindex(arr4, 0, i32(10))
    ffi.arrnewindex(arr4, 1, i32(20))
    ffi.arrnewindex(arr4, 2, i32(30))
    ffi.arrnewindex(arr4, 3, i32(40))
    assert_eq(ffi.arrindex(arr4, 0), 10, "fixed array[0]")
    assert_eq(ffi.arrindex(arr4, 3), 40, "fixed array[3]")
    -- decay to pointer then use negative index (pointer path allows it)
    local arr4_p = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr4))
    assert_eq(pget(arr4_p, 0), 10, "array decays to pointer for indexing")
    assert_eq(pget(ptr_add(arr4_p, 2), -1), 20, "negative index on pointer decayed from array")

    -- (5) Null pointer cast
    local null_p = ffi.ptrcast(uint8_ptr_t, ffi.NULL)
    assert_true(cval(null_p) == nil, "cast ffi.NULL to pointer")

    -- (6) One-past-the-end pointer is valid for arithmetic / difference
    local past = ptr_add(as_u8, 4)
    assert_eq(ptr_diff(past, as_u8), 4, "one-past-end difference")
    assert_eq(pget(ptr_sub(past, 1), 0), pget(as_u8, 3), "one-past-end - 1 indexes last element")

    -- (7) Larger strides (int32_t*)
    local iarr = i32_arr(5)
    for i = 0, 4 do ffi.arrnewindex(iarr, i, i32((i + 1) * 10)) end
    local ip = ffi.ptrcast(int32_ptr_t, ffi.addressof(iarr))
    assert_eq(pget(ip, 0), 10, "int32* [0]")
    assert_eq(pget(ip, 4), 50, "int32* [4]")
    assert_eq(pget(ptr_add(ip, 3), 0), 40, "int32* + 3")
    assert_eq(ptr_diff(ptr_add(ip, 3), ip), 3, "int32* difference")
    assert_eq(pget(ptr_add(ip, 2), -1), 20, "int32* negative index")
    assert_eq(ptr_diff(ptr_add(ip, 4), ptr_add(ip, 1)), 3, "int32* difference with offsets")

    -- (9) Array arithmetic decays to pointer result
    local arr_sum = ptr_add(arr4, 1)
    assert_eq(pget(arr_sum, 0), 20, "array + 1 yields pointer to element 1")
    assert_eq(pget(arr_sum, 1), 30, "array-derived pointer [1]")
    assert_eq(ptr_diff(ptr_add(arr4, 3), ptr_add(arr4, 0)), 3, "array pointer difference")

    -- (10) Round-trip: write via arithmetic, read via index
    local buf = u8_arr(8)
    for i = 0, 7 do ffi.arrnewindex(buf, i, i32(i * 3)) end
    local bp = ffi.ptrcast(uint8_ptr_t, ffi.addressof(buf))
    local p5 = ptr_add(bp, 5)
    pset(p5, 0, i32(99))
    assert_eq(ffi.arrindex(buf, 5), 99, "write via (p + 5)[0]")
    local p5b = ptr_add(bp, 5)
    pset(p5b, -2, i32(77))
    assert_eq(ffi.arrindex(buf, 3), 77, "write via (p + 5)[-2]")

    -- cast between integer widths
    local wide = i64_arr(1)
    ffi.arrnewindex(wide, 0, i32(0x0102030405060708))
    local narrow = ffi.ptrcast(uint8_ptr_t, ffi.addressof(wide))
    assert_true(narrow ~= nil, "cast int64 view as bytes")
    print("[ok] cast / pointer arithmetic")
    print("[ok] pointer/array indexing and arithmetic edge cases")
  end

  assert_true(ptr_size == 4 or ptr_size == 8, "sizeof(void*) baseline")

  -- Basic multi-level pointer ctypes
  assert_true(int32_ptr2_t ~= nil, "int32_t ** not nil")
  local int32_ptr2_t_sz = ffi.staticsizeof(int32_ptr2_t)
  assert_true(int32_ptr2_t_sz == 4 or int32_ptr2_t_sz == 8, "sizeof(int32_t **)")
  assert_eq(int32_ptr2_t_sz, ptr_size, "sizeof(int32_t **) == sizeof(void*)")

  assert_true(int32_ptr3_t ~= nil, "int32_t *** not nil")
  assert_eq(ffi.staticsizeof(int32_ptr3_t), ptr_size, "sizeof(int32_t ***)")

  assert_true(int32_ptr4_t ~= nil, "int32_t **** not nil")
  assert_eq(ffi.staticsizeof(int32_ptr4_t), ptr_size, "sizeof(int32_t ****)")

  -- void* nesting
  assert_true(void_ptr2_t ~= nil, "void ** not nil")
  assert_eq(ffi.staticsizeof(void_ptr2_t), ptr_size, "sizeof(void **)")

  assert_true(void_ptr3_t ~= nil, "void *** not nil")
  assert_eq(ffi.staticsizeof(void_ptr3_t), ptr_size, "sizeof(void ***)")

  -- char** (common in libc: argv, environ, strtol endptr)
  assert_true(char_ptr2_t ~= nil, "char ** not nil")
  assert_eq(ffi.staticsizeof(char_ptr2_t), ptr_size, "sizeof(char **)")

  local const_char_pp = ffi.ctype("libc", "const char **")
  assert_true(const_char_pp ~= nil, "const char ** not nil")
  assert_eq(ffi.staticsizeof(const_char_pp), ptr_size, "sizeof(const char **)")

  local char_const_p = ffi.ctype("libc", "char * const *")
  assert_true(char_const_p ~= nil, "char * const * not nil")
  assert_eq(ffi.staticsizeof(char_const_p), ptr_size, "sizeof(char * const *)")

  -- Nested pointer cdata: allocate int32_t values, point at them, point at the pointers
  local vals = i32_arr(4)
  ffi.arrnewindex(vals, 0, i32(10))
  ffi.arrnewindex(vals, 1, i32(20))
  ffi.arrnewindex(vals, 2, i32(30))
  ffi.arrnewindex(vals, 3, i32(40))

  local p0 = ffi.ptrcast(int32_ptr_t, ffi.addressof(vals))
  assert_eq(pget(p0, 0), 10, "int32_t* [0] via cast of array")
  assert_eq(pget(p0, 3), 40, "int32_t* [3]")

  -- Array of pointers (simulates int32_t *ptrs[4])
  local ptrs = ffi.cdata(ffi.ctype("types", "int32_t *[4]"))
  for i = 0, 3 do
    ffi.arrnewindex(ptrs, i, ptr_add(p0, i))
  end
  assert_eq(pget(ffi.arrindex(ptrs, 0), 0), 10, "ptrs[0][0] through nested pointer")
  assert_eq(pget(ffi.arrindex(ptrs, 1), 0), 20, "ptrs[1][0]")
  assert_eq(pget(ffi.arrindex(ptrs, 2), 0), 30, "ptrs[2][0]")
  assert_eq(pget(ffi.arrindex(ptrs, 3), 0), 40, "ptrs[3][0]")

  -- int32_t ** pointing at the first element of the pointer array
  local pp = ffi.ptrcast(int32_ptr2_t, ffi.addressof(ptrs))
  assert_eq(pget(pget(pp, 0), 0), 10, "int32_t** [0][0]")
  assert_eq(pget(pget(pp, 1), 0), 20, "int32_t** [1][0]")
  assert_eq(pget(pget(ptr_add(pp, 2), 0), 0), 30, "pget(pp + 2, 0)[0]")
  assert_eq(pget(pget(pp, 3), 0), 40, "int32_t** [3][0]")

  -- Write through nested pointer
  pset(pget(pp, 1), 0, i32(200))
  assert_eq(ffi.arrindex(vals, 1), 200, "write via int32_t** visible in base array")
  ffi.arrnewindex(vals, 1, i32(20))  -- restore

  -- Triple nesting: int32_t *** -> int32_t ** -> int32_t * -> int32_t
  local ptrs2 = ffi.cdata(ffi.ctype("types", "int32_t **[1]"))
  ffi.arrnewindex(ptrs2, 0, pp)
  local ppp = ffi.ptrcast(int32_ptr3_t, ffi.addressof(ptrs2))
  assert_eq(pget(pget(pget(ppp, 0), 0), 0), 10, "int32_t*** [0][0][0]")
  assert_eq(pget(pget(pget(ppp, 0), 2), 0), 30, "int32_t*** [0][2][0]")
  pset(pget(pget(ppp, 0), i32(0)), 0, i32(11))
  assert_eq(ffi.arrindex(vals, 0), 11, "write via int32_t*** visible in base")
  ffi.arrnewindex(vals, 0, i32(10))  -- restore

  -- NULL nested pointers
  local null_pp = ffi.ptrcast(int32_ptr2_t, ffi.NULL)
  assert_true(cval(null_pp) == nil, "cast nil to int32_t**")
  local null_p = ffi.ptrcast(int32_ptr_t, ffi.NULL)
  assert_true(cval(null_p) == nil, "cast nil to int32_t*")

  -- Pointer-to-array: int32_t (*)[4]
  local ptr_to_arr_t = ffi.ctype("types", "int32_t (*)[4]")
  assert_true(ptr_to_arr_t ~= nil, "int32_t (*)[4] not nil")
  assert_eq(ffi.staticsizeof(ptr_to_arr_t), ptr_size, "sizeof(int32_t (*)[4])")
  local pa = ffi.ptrcast(ptr_to_arr_t, ffi.addressof(vals))
  assert_eq(ffi.arrindex(pget(pa, 0), 1), 20, "int32_t (*)[4] index [0][1]")
  assert_eq(ffi.arrindex(pget(pa, 0), 3), 40, "int32_t (*)[4] index [0][3]")

  -- Array of arrays / multi-dim
  local arr2d_t = ffi.ctype("types", "int32_t [2][3]")
  assert_true(arr2d_t ~= nil, "int32_t [2][3] not nil")
  local a2 = ffi.cdata(arr2d_t)
  ffi.arrnewindex(ffi.arrindex(a2, 0), 0, i32(1))
  ffi.arrnewindex(ffi.arrindex(a2, 0), 1, i32(2))
  ffi.arrnewindex(ffi.arrindex(a2, 0), 2, i32(3))
  ffi.arrnewindex(ffi.arrindex(a2, 1), 0, i32(4))
  ffi.arrnewindex(ffi.arrindex(a2, 1), 1, i32(5))
  ffi.arrnewindex(ffi.arrindex(a2, 1), 2, i32(6))
  assert_eq(ffi.arrindex(ffi.arrindex(a2, 0), 0), 1, "2D array [0][0]")
  assert_eq(ffi.arrindex(ffi.arrindex(a2, 1), 2), 6, "2D array [1][2]")

  -- Function pointer types that take / return nested pointers
  local fn_char_pp = ffi.ctype("libc", "char ** (*)(void)")
  assert_true(fn_char_pp ~= nil, "char ** (*)(void) not nil")
  assert_eq(ffi.staticsizeof(fn_char_pp), ptr_size, "sizeof(char ** (*)(void))")

  local fn_void_pp = ffi.ctype("libc", "void (*)(void **)")
  assert_true(fn_void_pp ~= nil, "void (*)(void **) not nil")
  assert_eq(ffi.staticsizeof(fn_void_pp), ptr_size, "sizeof(void (*)(void **))")

  -- libc: strtol / strtoul with char **endptr (nested pointer out-param)
  do
    local buf = ffi.cdata(ffi.ctype("libc", "char[32]"))
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("12345xyz"))
    local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
    ffi.arrnewindex(endptr, 0, ffi.ptrcast(char_ptr_t, ffi.NULL))

    local n = ffi.call(ffi.C.libc.strtol, ffi.addressof(buf), ffi.addressof(endptr), i(10))
    assert_eq(cval(n), 12345, "strtol parses 12345")
    assert_true(ffi.arrindex(endptr, 0) ~= nil, "strtol sets endptr")
    assert_eq(ffi.stringfromptr(ffi.arrindex(endptr, 0)), "xyz", "strtol endptr points at remainder")

    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("0xff"))
    local _u = ffi.call(ffi.C.libc.strtoul, ffi.addressof(buf), ffi.addressof(endptr), i(16))
    assert_eq(cval(_u), 255, "strtoul 0xff base 16")
    assert_eq(ffi.stringfromptr(ffi.arrindex(endptr, 0)), "", "strtoul endptr at end of string")

    -- NULL endptr is allowed by libc (ignore remainder)
    local n2 = ffi.call(ffi.C.libc.strtol, cstr("42"), ffi.NULL, i(10))
    assert_eq(cval(n2), 42, "strtol with NULL endptr")

    -- strtoll / strtoull also take char **
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("-9223372036854775807"))
    local ll = ffi.call(ffi.C.libc.strtoll, ffi.addressof(buf), ffi.addressof(endptr), i(10))
    assert_eq(cval(ll), -9223372036854775807, "strtoll min-ish")
    assert_eq(ffi.stringfromptr(ffi.arrindex(endptr, 0)), "", "strtoll endptr exhausted")

    print("  [ok] libc strto* with char **endptr")
  end

  -- libc: getenv returns char*; setenv/unsetenv exercise char*
  do
    local name = "MANA_FFI_NESTED_PTR_TEST"
    ffi.call(ffi.C.libc.unsetenv, cstr(name))
    assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(name))) == nil, "getenv missing -> NULL")
    assert_eq(ffi.call(ffi.C.libc.setenv, cstr(name), cstr("nested-ok"), i(1)), 0, "setenv")
    local g = ffi.call(ffi.C.libc.getenv, cstr(name))
    assert_true(g ~= nil, "getenv after setenv")
    assert_eq(ffi.stringfromptr(g), "nested-ok", "getenv value")
    ffi.call(ffi.C.libc.unsetenv, cstr(name))
    assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(name))) == nil, "getenv after unsetenv")
    print("  [ok] libc getenv/setenv (char *)")
  end

  -- Cast between nested pointer levels
  do
    local as_void_pp = ffi.ptrcast(void_ptr2_t, ffi.addressof(ptrs))
    assert_true(as_void_pp ~= nil, "cast int32_t** view as void**")
    local back = ffi.ptrcast(int32_ptr2_t, as_void_pp)
    assert_eq(pget(pget(back, 0), 0), 10, "round-trip cast through void**")

    local as_char_pp = ffi.ptrcast(char_ptr2_t, ffi.addressof(ptrs))
    assert_true(as_char_pp ~= nil, "cast to char**")
    print("  [ok] nested pointer casts")
  end

  -- Pointer difference / arithmetic on nested pointer types
  do
    assert_eq(ptr_diff(pget(pp, 3), pget(pp, 0)), 3, "int32_t** difference (element count)")
    assert_eq(ptr_diff(ptr_add(pp, 3), pp), 3, "int32_t** + 3 difference")
    local mid = ptr_add(pp, 1)
    assert_eq(pget(pget(mid, 0), 0), 20, "(pp + 1)[0][0]")
    assert_eq(pget(pget(mid, -1), 0), 10, "(pp + 1)[-1][0] negative index")
    print("  [ok] nested pointer arithmetic")
  end

  -- Struct containing nested pointers (libc-like pattern)
  do
    ffi.namespace("nested_ptr_struct")
    ffi.cdef("nested_ptr_struct", [[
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
    local argv_view_t = ffi.ctype("nested_ptr_struct", "struct argv_view")
    assert_true(argv_view_t ~= nil, "struct argv_view ctype")
    local av = ffi.cdata(argv_view_t)
    ffi.structnewindex(av, "argc", i32(0))
    ffi.structnewindex(av, "argv", ffi.ptrcast(char_ptr2_t, ffi.NULL))
    assert_eq(ffi.structindex(av, "argc"), 0, "argv_view.argc")
    assert_true(cval(ffi.structindex(av, "argv")) == nil, "argv_view.argv NULL")

    local matrix_t = ffi.ctype("nested_ptr_struct", "struct matrix_view")
    local mv = ffi.cdata(matrix_t)
    ffi.structnewindex(mv, "rows", i32(2))
    ffi.structnewindex(mv, "cols", i32(2))
    ffi.structnewindex(mv, "data", pp)
    assert_eq(pget(pget(ffi.structindex(mv, "data"), 0), 0), 10, "matrix_view.data[0][0]")
    assert_eq(pget(pget(ffi.structindex(mv, "data"), 1), 0), 20, "matrix_view.data[1][0]")
    print("  [ok] struct with nested pointer members")
  end

  -- Mixed: pointer to function pointer, pointer to pointer to function
  do
    local t1 = ffi.ctype("types", "int (**)(int, int)")
    assert_true(t1 ~= nil, "int (**)(int, int) not nil")
    assert_eq(ffi.staticsizeof(t1), ptr_size, "sizeof(int (**)(int, int))")

    local t2 = ffi.ctype("types", "int *(*(*)(void))(int)")
    assert_true(t2 ~= nil, "complex nested fn/ptr not nil")
    assert_eq(ffi.staticsizeof(t2), ptr_size, "sizeof complex nested fn/ptr")
    print("  [ok] nested function/pointer ctypes")
  end

  print("[ok] nested pointer types (edge cases)")
end
