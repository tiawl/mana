dofile("../common.lua")

function build:testSuite()
  -- 1. ctype: pointer-to-const / const-pointer / volatile forms
  local ct_const_char_p = ffi.ctype("libc", "const char *")
  assert_true(ct_const_char_p ~= nil, "ctype(const char *)")
  assert_true(ffi.staticsizeof(ct_const_char_p) == 4 or ffi.staticsizeof(ct_const_char_p) == 8, "sizeof(const char *) is pointer-sized")

  local ct_char_const_p = ffi.ctype("libc", "char * const")
  assert_true(ct_char_const_p ~= nil, "ctype(char * const)")

  local ct_const_char_const_p = ffi.ctype("libc", "const char * const")
  assert_true(ct_const_char_const_p ~= nil, "ctype(const char * const)")

  local ct_vol_int_p = ffi.ctype("types", "volatile int *")
  assert_true(ct_vol_int_p ~= nil, "ctype(volatile int *)")

  local ct_int_vol_p = ffi.ctype("types", "int * volatile")
  assert_true(ct_int_vol_p ~= nil, "ctype(int * volatile)")

  local ct_cv_int_p = ffi.ctype("types", "const volatile int *")
  assert_true(ct_cv_int_p ~= nil, "ctype(const volatile int *)")

  local ct_vol_void_p = ffi.ctype("types", "volatile void *")
  assert_true(ct_vol_void_p ~= nil, "ctype(volatile void *)")

  -- nested: pointer to const pointer to volatile int
  local ct_nested = ffi.ctype("types", "volatile int * const *")
  assert_true(ct_nested ~= nil, "ctype(volatile int * const *)")
  assert_true(ffi.staticsizeof(ct_nested) == 4 or ffi.staticsizeof(ct_nested) == 8, "sizeof(volatile int * const *) is pointer-sized")

  print("  [ok] ctype of const/volatile pointer forms")

  -- 2. cdecl of functions whose parameters carry CV qualifiers
  ffi.namespace("cvqual")
  ffi.cdef("cvqual", [[
    typedef unsigned long size_t;

    size_t cv_strlen(const char *s);
    int    cv_strcmp(const char *a, const char *b);

    void   cv_takes_const_ptr(char * const p);

    void   cv_store_vol(volatile int *dst, int v);
    int    cv_load_vol(const volatile int *src);

    void   cv_touch_cv(const volatile void *p, size_t n);

    typedef int (*cv_compar_t)(const void *a, const void *b);
    void   cv_qsort(void *base, size_t nmemb, size_t size, cv_compar_t cmp);

    int    cv_sum4(const int arr[4]);
  ]])
  print("  [ok] cdef of functions with const/volatile parameters")

  -- 3. Call real libc entry points that are declared with const
  --    (already present in the libc namespace) to prove the
  --    qualifier does not break argument marshalling.
  local s = "const-volatile-test"
  assert_eq(cval(ffi.call(ffi.C.libc.strlen, cstr(s))), #s, "strlen(const char*) via string")

  local buf = ffi.cdata(ffi.ctype("libc", "char[64]"))
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr(s))
  assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf))), #s, "strlen through addressof(char[])")

  -- memcmp / memcpy with const void *
  local a = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
  local b = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
  for i = 0, 7 do ffi.arrnewindex(a, i, i32(i)); ffi.arrnewindex(b, i, i32(i)) end
  assert_eq(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(8))), 0, "memcmp(const void*, const void*)")
  ffi.arrnewindex(b, 3, i32(99))
  assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(8))) ~= 0, "memcmp detects difference")

  -- strcpy / strncpy source is const char *
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("hello"))
  assert_eq(ffi.stringfromarr(buf), "hello", "strcpy(dest, const char*)")
  ffi.call(ffi.C.libc.strncpy, ffi.addressof(buf), cstr("worldXXXX"), sz(5))
  ffi.arrnewindex(buf, 5, i32(0))
  assert_eq(ffi.stringfromarr(buf), "world", "strncpy(dest, const char*, n)")

  print("  [ok] libc calls with const parameters")

  -- 4. cdata / cast with const- and volatile-qualified types
  -- const char * from a C string buffer (ptrcast is pointer-to-pointer only;
  -- use cstr/addressof for aggregates, not a bare Lua string)
  local p_const = ffi.ptrcast(ct_const_char_p, cstr("readonly"))
  assert_true(p_const ~= nil, "cast string -> const char *")
  assert_eq(ffi.stringfromptr(p_const), "readonly", "string through const char *")

  -- volatile int * : allocate, store, load
  local vol_cell = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
  ffi.arrnewindex(vol_cell, 0, i32(0))
  local p_vol = ffi.ptrcast(ct_vol_int_p, ffi.addressof(vol_cell))
  assert_true(p_vol ~= nil, "cast -> volatile int *")
  -- write through the volatile pointer view
  pset(p_vol, 0, i32(42))
  assert_eq(ffi.arrindex(vol_cell, 0), 42, "store via volatile int *")
  ffi.arrnewindex(vol_cell, 0, i32(7))
  assert_eq(pget(p_vol, 0), 7, "load via volatile int *")

  -- const volatile int *
  local p_cv = ffi.ptrcast(ct_cv_int_p, ffi.addressof(vol_cell))
  assert_true(p_cv ~= nil, "cast -> const volatile int *")
  assert_eq(pget(p_cv, 0), 7, "load via const volatile int *")

  -- NULL of a const-qualified pointer type
  local null_const = ffi.ptrcast(ct_const_char_p, ffi.NULL)
  assert_true(cval(null_const) == nil, "cast(ffi.NULL, const char *) is NULL")

  print("  [ok] cdata/cast with const/volatile types")

  -- 5. sizeof / typeof stability under CV qualifiers
  assert_eq(ffi.staticsizeof(int32_ptr_t), ffi.staticsizeof(ct_vol_int_p), "sizeof(volatile int *) == sizeof(int *)")
  assert_eq(ffi.staticsizeof(int32_ptr_t), ffi.staticsizeof(ct_cv_int_p), "sizeof(const volatile int *) == sizeof(int *)")

  -- typeof on a value obtained through a const view still yields a CType
  local cd = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
  ffi.arrnewindex(cd, 0, i32(123))
  local p = ffi.ptrcast(ffi.ctype("types", "const int32_t *"), ffi.addressof(cd))
  local t = ffi.typeof(p)
  assert_true(t ~= nil, "typeof(const int32_t *) cdata")
  assert_eq(ffi.staticsizeof(t), ffi.staticsizeof(int32_ptr_t), "typeof preserves pointer size")

  print("  [ok] sizeof/typeof with CV qualifiers")

  -- 6. struct / union fields that are const or volatile pointers
  ffi.namespace("cvfields")
  ffi.cdef("cvfields", [[
    struct cv_holder {
      const char *name;
      volatile int *counter;
      const volatile void *token;
    };
  ]])
  local holder_t = ffi.ctype("cvfields", "struct cv_holder")
  assert_true(holder_t ~= nil, "ctype(struct with CV pointer fields)")
  local h = ffi.cdata(holder_t)
  ffi.structnewindex(h, "name", cstr("cv-field"))
  assert_eq(ffi.stringfromptr(ffi.structindex(h, "name")), "cv-field", "read const char * field")
  local counter = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
  ffi.arrnewindex(counter, 0, i32(99))
  ffi.structnewindex(h, "counter", ffi.addressof(counter))
  assert_eq(pget(ffi.structindex(h, "counter"), 0), 99, "read through volatile int * field")
  pset(ffi.structindex(h, "counter"), 0, i32(100))
  assert_eq(ffi.arrindex(counter, 0), 100, "write through volatile int * field")
  ffi.structnewindex(h, "token", ffi.NULL)
  assert_true(cval(ffi.structindex(h, "token")) == nil, "const volatile void * field accepts NULL")

  print("  [ok] struct fields with const/volatile pointer types")

  -- 7. function-pointer type whose signature contains const params
  local compar_t = ffi.ctype("cvqual", "cv_compar_t")
  assert_true(compar_t ~= nil, "ctype of function pointer with const params")
  -- sizeof a function pointer is pointer-sized
  assert_true(ffi.staticsizeof(compar_t) == 4 or ffi.staticsizeof(compar_t) == 8, "sizeof(cv_compar_t) is pointer-sized")

  print("  [ok] function-pointer type with const parameters")

  print("[ok] const / volatile qualifiers")
end
