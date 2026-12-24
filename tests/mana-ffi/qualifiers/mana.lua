dofile("../common.lua")

function build:testSuite()
  -- 1. ctype: pointer-to-const / const-pointer / volatile forms
  local ct_const_char_p = mana.ffi.ctype("libc", "const char *")
  assert_true(ct_const_char_p ~= nil, "ctype(const char *)")
  assert_true(mana.ffi.static_size_of(ct_const_char_p) == 4 or mana.ffi.static_size_of(ct_const_char_p) == 8, "sizeof(const char *) is pointer-sized")

  local ct_char_const_p = mana.ffi.ctype("libc", "char * const")
  assert_true(ct_char_const_p ~= nil, "ctype(char * const)")

  local ct_const_char_const_p = mana.ffi.ctype("libc", "const char * const")
  assert_true(ct_const_char_const_p ~= nil, "ctype(const char * const)")

  local ct_vol_int_p = mana.ffi.ctype("types", "volatile int *")
  assert_true(ct_vol_int_p ~= nil, "ctype(volatile int *)")

  local ct_int_vol_p = mana.ffi.ctype("types", "int * volatile")
  assert_true(ct_int_vol_p ~= nil, "ctype(int * volatile)")

  local ct_cv_int_p = mana.ffi.ctype("types", "const volatile int *")
  assert_true(ct_cv_int_p ~= nil, "ctype(const volatile int *)")

  local ct_vol_void_p = mana.ffi.ctype("types", "volatile void *")
  assert_true(ct_vol_void_p ~= nil, "ctype(volatile void *)")

  -- nested: pointer to const pointer to volatile int
  local ct_nested = mana.ffi.ctype("types", "volatile int * const *")
  assert_true(ct_nested ~= nil, "ctype(volatile int * const *)")
  assert_true(mana.ffi.static_size_of(ct_nested) == 4 or mana.ffi.static_size_of(ct_nested) == 8, "sizeof(volatile int * const *) is pointer-sized")

  io.stderr:write("  [ok] ctype of const/volatile pointer forms\n")

  -- 2. cdecl of functions whose parameters carry CV qualifiers
  mana.ffi.namespace("cvqual")
  mana.ffi.cdef("cvqual", [[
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
  io.stderr:write("  [ok] cdef of functions with const/volatile parameters\n")

  -- 3. Call real libc entry points that are declared with const
  --    (already present in the libc namespace) to prove the
  --    qualifier does not break argument marshalling.
  local s = "const-volatile-test"
  assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.strlen, cstr(s))), #s, "strlen(const char*) via string")

  local buf = mana.ffi.cdata(mana.ffi.ctype("libc", "char[64]"))
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr(s))
  assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.strlen, mana.ffi.address_of(buf))), #s, "strlen through address_of(char[])")

  -- memcmp / memcpy with const void *
  local a = mana.ffi.cdata(mana.ffi.ctype("types", "uint8_t[8]"))
  local b = mana.ffi.cdata(mana.ffi.ctype("types", "uint8_t[8]"))
  for i = 0, 7 do mana.ffi.arr_new_index(a, i, i32(i)); mana.ffi.arr_new_index(b, i, i32(i)) end
  assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(a), mana.ffi.address_of(b), sz(8))), 0, "memcmp(const void*, const void*)")
  mana.ffi.arr_new_index(b, 3, i32(99))
  assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(a), mana.ffi.address_of(b), sz(8))) ~= 0, "memcmp detects difference")

  -- strcpy / strncpy source is const char *
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("hello"))
  assert_eq(mana.ffi.string_from_arr(buf), "hello", "strcpy(dest, const char*)")
  mana.ffi.call(mana.ffi.C.libc.strncpy, mana.ffi.address_of(buf), cstr("worldXXXX"), sz(5))
  mana.ffi.arr_new_index(buf, 5, i32(0))
  assert_eq(mana.ffi.string_from_arr(buf), "world", "strncpy(dest, const char*, n)")

  io.stderr:write("  [ok] libc calls with const parameters\n")

  -- 4. cdata / cast with const- and volatile-qualified types
  -- const char * from a C string buffer (ptr_cast is pointer-to-pointer only;
  -- use cstr/address_of for aggregates, not a bare Lua string)
  local p_const = mana.ffi.ptr_cast(ct_const_char_p, cstr("readonly"))
  assert_true(p_const ~= nil, "cast string -> const char *")
  assert_eq(mana.ffi.string_from_ptr(p_const), "readonly", "string through const char *")

  -- volatile int * : allocate, store, load
  local vol_cell = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[1]"))
  mana.ffi.arr_new_index(vol_cell, 0, i32(0))
  local p_vol = mana.ffi.ptr_cast(ct_vol_int_p, mana.ffi.address_of(vol_cell))
  assert_true(p_vol ~= nil, "cast -> volatile int *")
  -- write through the volatile pointer view
  pset(p_vol, 0, i32(42))
  assert_eq(mana.ffi.arr_index(vol_cell, 0), 42, "store via volatile int *")
  mana.ffi.arr_new_index(vol_cell, 0, i32(7))
  assert_eq(pget(p_vol, 0), 7, "load via volatile int *")

  -- const volatile int *
  local p_cv = mana.ffi.ptr_cast(ct_cv_int_p, mana.ffi.address_of(vol_cell))
  assert_true(p_cv ~= nil, "cast -> const volatile int *")
  assert_eq(pget(p_cv, 0), 7, "load via const volatile int *")

  -- NULL of a const-qualified pointer type
  local null_const = mana.ffi.ptr_cast(ct_const_char_p, mana.ffi.NULL)
  assert_true(cval(null_const) == nil, "cast(mana.ffi.NULL, const char *) is NULL")

  io.stderr:write("  [ok] cdata/cast with const/volatile types\n")

  -- 5. sizeof / type_of stability under CV qualifiers
  assert_eq(mana.ffi.static_size_of(int32_ptr_t), mana.ffi.static_size_of(ct_vol_int_p), "sizeof(volatile int *) == sizeof(int *)")
  assert_eq(mana.ffi.static_size_of(int32_ptr_t), mana.ffi.static_size_of(ct_cv_int_p), "sizeof(const volatile int *) == sizeof(int *)")

  -- type_of on a value obtained through a const view still yields a CType
  local cd = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[1]"))
  mana.ffi.arr_new_index(cd, 0, i32(123))
  local p = mana.ffi.ptr_cast(mana.ffi.ctype("types", "const int32_t *"), mana.ffi.address_of(cd))
  local t = mana.ffi.type_of(p)
  assert_true(t ~= nil, "type_of(const int32_t *) cdata")
  assert_eq(mana.ffi.static_size_of(t), mana.ffi.static_size_of(int32_ptr_t), "type_of preserves pointer size")

  io.stderr:write("  [ok] sizeof/type_of with CV qualifiers\n")

  -- 6. struct / union fields that are const or volatile pointers
  mana.ffi.namespace("cvfields")
  mana.ffi.cdef("cvfields", [[
    struct cv_holder {
      const char *name;
      volatile int *counter;
      const volatile void *token;
    };
  ]])
  local holder_t = mana.ffi.ctype("cvfields", "struct cv_holder")
  assert_true(holder_t ~= nil, "ctype(struct with CV pointer fields)")
  local h = mana.ffi.cdata(holder_t)
  mana.ffi.struct_new_index(h, "name", cstr("cv-field"))
  assert_eq(mana.ffi.string_from_ptr(mana.ffi.struct_index(h, "name")), "cv-field", "read const char * field")
  local counter = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[1]"))
  mana.ffi.arr_new_index(counter, 0, i32(99))
  mana.ffi.struct_new_index(h, "counter", mana.ffi.address_of(counter))
  assert_eq(pget(mana.ffi.struct_index(h, "counter"), 0), 99, "read through volatile int * field")
  pset(mana.ffi.struct_index(h, "counter"), 0, i32(100))
  assert_eq(mana.ffi.arr_index(counter, 0), 100, "write through volatile int * field")
  mana.ffi.struct_new_index(h, "token", mana.ffi.NULL)
  assert_true(cval(mana.ffi.struct_index(h, "token")) == nil, "const volatile void * field accepts NULL")

  io.stderr:write("  [ok] struct fields with const/volatile pointer types\n")

  -- 7. function-pointer type whose signature contains const params
  local compar_t = mana.ffi.ctype("cvqual", "cv_compar_t")
  assert_true(compar_t ~= nil, "ctype of function pointer with const params")
  -- sizeof a function pointer is pointer-sized
  assert_true(mana.ffi.static_size_of(compar_t) == 4 or mana.ffi.static_size_of(compar_t) == 8, "sizeof(cv_compar_t) is pointer-sized")

  io.stderr:write("  [ok] function-pointer type with const parameters\n")

  -- 8. const-qualified aggregate fields: allocation and read remain valid;
  --    writes through a const-qualified view may be rejected or permitted
  --    depending on how deeply qualifiers are tracked. Record the policy.
  do
    mana.ffi.namespace("cvwrite")
    mana.ffi.cdef("cvwrite", [[
      struct with_const {
        const int frozen;
        int mutable_field;
      };
      typedef const int const_int_t;
    ]])
    local with_const_t = mana.ffi.ctype("cvwrite", "struct with_const")
    local s = mana.ffi.cdata(with_const_t)
    -- mutable field always writable
    mana.ffi.struct_new_index(s, "mutable_field", i32(7))
    assert_eq(mana.ffi.struct_index(s, "mutable_field"), 7, "mutable field write/read")
    -- const field: attempt write; accept either success (qualifier ignored on storage)
    -- or a structured error.
    local ok, err = pcall(mana.ffi.struct_new_index, s, "frozen", i32(1))
    if ok then
      assert_eq(mana.ffi.struct_index(s, "frozen"), 1, "const field write permitted (no deep const tracking)")
    else
      local msg = tostring(err)
      assert_true(
        contains(msg, "const") or contains(msg, "Const") or contains(msg, "readonly") or
        contains(msg, "Ffi") or contains(msg, "Unsupported") or contains(msg, "Expected"),
        "const field write rejected with structured error, got " .. msg)
    end
    -- const-qualified scalar ctype still allocates zeroed storage
    local ci_t = mana.ffi.ctype("cvwrite", "const_int_t")
    local ci = mana.ffi.cdata(ci_t)
    assert_eq(mana.ffi.number_from_int(ci), 0, "const int cdata zero-init")
    io.stderr:write("  [ok] const-qualified field / scalar write policy\n")
  end

  io.stderr:write("[ok] const / volatile qualifiers\n")
end
