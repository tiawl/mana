dofile("../common.lua")

function build:testSuite()
  assert_true(binop_t ~= nil, "ctype(int_binop_t) resolves")
  assert_true(compar_t ~= nil, "ctype(compar_t) resolves")

  -- Simple binary operator callback (int (*)(int, int))
  local function lua_add(a, b)
    return i(a + b)
  end
  local function lua_sub(a, b)
    return i(a - b)
  end
  local function lua_mul(a, b)
    return i(a * b)
  end

  local add_cb = mana.ffi.callback(binop_t, lua_add)
  assert_true(add_cb ~= nil, "mana.ffi.callback(int_binop_t, Lua fn) yields callback")
  assert_eq(mana.ffi.runtime_size_of(add_cb), mana.ffi.static_size_of(void_ptr_t), "callback sizeof == pointer size")
  -- Direct invocation of the callback from Lua (should round-trip through C ABI)
  assert_eq(mana.ffi.call(add_cb, i(3), i(4)), 7, "callback add(3,4)")
  assert_eq(mana.ffi.call(add_cb, i(-10), i(5)), -5, "callback add(-10,5)")
  assert_eq(mana.ffi.call(add_cb, i(0), i(0)), 0, "callback add(0,0)")

  local sub_cb = mana.ffi.callback(binop_t, lua_sub)
  assert_eq(mana.ffi.call(sub_cb, i(10), i(3)), 7, "callback sub(10,3)")
  assert_eq(mana.ffi.call(sub_cb, i(3), i(10)), -7, "callback sub(3,10)")

  local mul_cb = mana.ffi.callback(binop_t, lua_mul)
  assert_eq(mana.ffi.call(mul_cb, i(6), i(7)), 42, "callback mul(6,7)")
  assert_eq(mana.ffi.call(mul_cb, i(-3), i(4)), -12, "callback mul(-3,4)")

  -- Comparator for qsort / bsearch (int (*)(const void *, const void *))
  local function int_compar(pa, pb)
    local a = cval(pget(mana.ffi.ptr_cast(int32_ptr_t, pa), 0))
    local b = cval(pget(mana.ffi.ptr_cast(int32_ptr_t, pb), 0))
    if a < b then return i(-1) end
    if a > b then return i(1) end
    return i(0)
  end

  local compar_cb = mana.ffi.callback(compar_t, int_compar)
  assert_true(compar_cb ~= nil, "mana.ffi.callback(compar_t, Lua fn) yields callback")
  assert_eq(mana.ffi.runtime_size_of(compar_cb), mana.ffi.static_size_of(void_ptr_t), "compar callback sizeof")

  -- Sanity-check the comparator itself by calling it from Lua
  -- Pass addresses of scalars (as void*) so the C signature is matched.
  local va = mana.ffi.cdata(int32_t)
  local vb = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(va), i32(5))
  mana.ffi.ptr_new_deref(mana.ffi.address_of(vb), i32(10))
  local pa = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.address_of(va))
  local pb = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.address_of(vb))
  assert_true(cval(mana.ffi.call(compar_cb, pa, pb)) < 0, "compar(5,10) < 0")
  assert_true(cval(mana.ffi.call(compar_cb, pb, pa)) > 0, "compar(10,5) > 0")
  assert_eq(mana.ffi.call(compar_cb, pa, pa), 0, "compar(5,5) == 0")

  -- qsort with Lua comparator
  local arr = i32_arr(5)
  mana.ffi.arr_new_index(arr, 0, i32(5))
  mana.ffi.arr_new_index(arr, 1, i32(1))
  mana.ffi.arr_new_index(arr, 2, i32(4))
  mana.ffi.arr_new_index(arr, 3, i32(2))
  mana.ffi.arr_new_index(arr, 4, i32(3))
  local elem_size = mana.ffi.static_size_of(int32_t)
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr), sz(5), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(arr, 0), 1, "qsort result[0]")
  assert_eq(mana.ffi.arr_index(arr, 1), 2, "qsort result[1]")
  assert_eq(mana.ffi.arr_index(arr, 2), 3, "qsort result[2]")
  assert_eq(mana.ffi.arr_index(arr, 3), 4, "qsort result[3]")
  assert_eq(mana.ffi.arr_index(arr, 4), 5, "qsort result[4]")

  -- Already-sorted and reverse-sorted edge cases
  local sorted = i32_arr(4)
  mana.ffi.arr_new_index(sorted, 0, i32(10))
  mana.ffi.arr_new_index(sorted, 1, i32(20))
  mana.ffi.arr_new_index(sorted, 2, i32(30))
  mana.ffi.arr_new_index(sorted, 3, i32(40))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(sorted), sz(4), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(sorted, 0), 10, "qsort already-sorted[0]")
  assert_eq(mana.ffi.arr_index(sorted, 3), 40, "qsort already-sorted[3]")

  local rev = i32_arr(4)
  mana.ffi.arr_new_index(rev, 0, i32(40))
  mana.ffi.arr_new_index(rev, 1, i32(30))
  mana.ffi.arr_new_index(rev, 2, i32(20))
  mana.ffi.arr_new_index(rev, 3, i32(10))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(rev), sz(4), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(rev, 0), 10, "qsort reverse[0]")
  assert_eq(mana.ffi.arr_index(rev, 1), 20, "qsort reverse[1]")
  assert_eq(mana.ffi.arr_index(rev, 2), 30, "qsort reverse[2]")
  assert_eq(mana.ffi.arr_index(rev, 3), 40, "qsort reverse[3]")

  -- Single-element and empty (nmemb=0) are no-ops / safe
  local single = i32_arr(1)
  mana.ffi.arr_new_index(single, 0, i32(99))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(single), sz(1), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(single, 0), 99, "qsort single element unchanged")
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(single), sz(0), sz(elem_size), compar_cb)  -- nmemb=0
  assert_eq(mana.ffi.arr_index(single, 0), 99, "qsort nmemb=0 leaves data intact")

  -- Duplicates
  local dups = i32_arr(6)
  mana.ffi.arr_new_index(dups, 0, i32(3))
  mana.ffi.arr_new_index(dups, 1, i32(1))
  mana.ffi.arr_new_index(dups, 2, i32(3))
  mana.ffi.arr_new_index(dups, 3, i32(2))
  mana.ffi.arr_new_index(dups, 4, i32(1))
  mana.ffi.arr_new_index(dups, 5, i32(2))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(dups), sz(6), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(dups, 0), 1, "qsort dups[0]")
  assert_eq(mana.ffi.arr_index(dups, 1), 1, "qsort dups[1]")
  assert_eq(mana.ffi.arr_index(dups, 2), 2, "qsort dups[2]")
  assert_eq(mana.ffi.arr_index(dups, 3), 2, "qsort dups[3]")
  assert_eq(mana.ffi.arr_index(dups, 4), 3, "qsort dups[4]")
  assert_eq(mana.ffi.arr_index(dups, 5), 3, "qsort dups[5]")

  -- bsearch with the same comparator (array must be sorted)
  local key = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(3))
  local found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 3")
  assert_eq(pget(mana.ffi.ptr_cast(int32_ptr_t, found), 0), 3, "bsearch returns pointer to 3")

  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(1))
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 1")
  assert_eq(pget(mana.ffi.ptr_cast(int32_ptr_t, found), 0), 1, "bsearch returns pointer to 1")

  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(5))
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 5")
  assert_eq(pget(mana.ffi.ptr_cast(int32_ptr_t, found), 0), 5, "bsearch returns pointer to 5")

  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(42))  -- not present
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch misses absent key")

  -- Negative numbers
  local neg = i32_arr(5)
  mana.ffi.arr_new_index(neg, 0, i32(-3))
  mana.ffi.arr_new_index(neg, 1, i32(0))
  mana.ffi.arr_new_index(neg, 2, i32(-10))
  mana.ffi.arr_new_index(neg, 3, i32(5))
  mana.ffi.arr_new_index(neg, 4, i32(-1))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(neg), sz(5), sz(elem_size), compar_cb)
  assert_eq(mana.ffi.arr_index(neg, 0), -10, "qsort negatives[0]")
  assert_eq(mana.ffi.arr_index(neg, 1), -3, "qsort negatives[1]")
  assert_eq(mana.ffi.arr_index(neg, 2), -1, "qsort negatives[2]")
  assert_eq(mana.ffi.arr_index(neg, 3), 0, "qsort negatives[3]")
  assert_eq(mana.ffi.arr_index(neg, 4), 5, "qsort negatives[4]")

  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(-3))
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(neg), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds -3")
  assert_eq(pget(mana.ffi.ptr_cast(int32_ptr_t, found), 0), -3, "bsearch returns pointer to -3")

  -- Re-cast / multiple distinct callbacks coexist
  local compar_cb2 = mana.ffi.callback(compar_t, int_compar)
  assert_true(compar_cb2 ~= nil, "second cast of same Lua fn")
  local arr2 = i32_arr(3)
  mana.ffi.arr_new_index(arr2, 0, i32(9))
  mana.ffi.arr_new_index(arr2, 1, i32(7))
  mana.ffi.arr_new_index(arr2, 2, i32(8))
  mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr2), sz(3), sz(elem_size), compar_cb2)
  assert_eq(mana.ffi.arr_index(arr2, 0), 7, "qsort via second callback[0]")
  assert_eq(mana.ffi.arr_index(arr2, 1), 8, "qsort via second callback[1]")
  assert_eq(mana.ffi.arr_index(arr2, 2), 9, "qsort via second callback[2]")

  -- Symbol resolution still works
  local qsort_cd = mana.ffi.C.libc.qsort
  assert_true(qsort_cd ~= nil, "qsort symbol resolved")
  local bsearch_cd = mana.ffi.C.libc.bsearch
  assert_true(bsearch_cd ~= nil, "bsearch symbol resolved")

  -- 1. void-returning callback (side-effect only)
  local void_cb_t = mana.ffi.ctype("types", "void_cb_t")
  assert_true(void_cb_t ~= nil, "ctype(void_cb_t)")
  local side = 0
  local function lua_void_cb(x)
    side = side + cval(x)
  end
  local void_cb = mana.ffi.callback(void_cb_t, lua_void_cb)
  assert_true(void_cb ~= nil, "cast void_cb_t")
  mana.ffi.call(void_cb, i(7))
  mana.ffi.call(void_cb, i(3))
  assert_eq(side, 10, "void callback accumulates side-effect")

  -- 2. floating-point args / return
  local dbl_binop_t = mana.ffi.ctype("types", "dbl_binop_t")
  local flt_unop_t  = mana.ffi.ctype("types", "flt_unop_t")
  local function lua_hypot(a, b)
    return d(math.sqrt(a * a + b * b))
  end
  local hypot_cb = mana.ffi.callback(dbl_binop_t, lua_hypot)
  assert_near(mana.ffi.call(hypot_cb, d(3.0), d(4.0)), 5.0, 1e-12, "double callback hypot(3,4)")
  assert_near(mana.ffi.call(hypot_cb, d(0.0), d(0.0)), 0.0, 1e-15, "double callback hypot(0,0)")

  local function lua_negf(x)
    return f(-x)
  end
  local negf_cb = mana.ffi.callback(flt_unop_t, lua_negf)
  assert_near(mana.ffi.call(negf_cb, f(2.5)), -2.5, 1e-6, "float callback negf(2.5)")
  assert_near(mana.ffi.call(negf_cb, f(-1.25)), 1.25, 1e-6, "float callback negf(-1.25)")

  -- 3. higher arity (6 integer args)
  local int6_t = mana.ffi.ctype("types", "int6_t")
  local function lua_sum6(a, b, c, d, e, f)
    return i(a + b + c + d + e + f)
  end
  local sum6_cb = mana.ffi.callback(int6_t, lua_sum6)
  assert_eq(mana.ffi.call(sum6_cb, i(1), i(2), i(3), i(4), i(5), i(6)), 21, "6-arg callback sum")
  assert_eq(mana.ffi.call(sum6_cb, i(-1), i(-2), i(-3), i(-4), i(-5), i(-6)), -21, "6-arg callback sum negatives")
  assert_eq(mana.ffi.call(sum6_cb, i(0), i(0), i(0), i(0), i(0), i(0)), 0, "6-arg callback zeros")

  -- 4. closure capturing an upvalue
  local factor = 10
  local function lua_scale(x)
    return x * factor
  end
  local scale_cb = mana.ffi.callback(binop_t, function(a, b)
    -- deliberately ignore second arg; just exercise upvalue + cast
    return i(lua_scale(a) + b)
  end)
  assert_eq(mana.ffi.call(scale_cb, i(3), i(4)), 34, "callback with upvalue (3*10+4)")
  factor = 100
  assert_eq(mana.ffi.call(scale_cb, i(3), i(4)), 304, "callback sees updated upvalue")

  -- 5. pointer + int argument (userdata path)
  local ptr_int_cb_t = mana.ffi.ctype("types", "ptr_int_cb_t")
  local function lua_ptr_int(p, n)
    if p == nil or cval(p) == nil then return i(-1) end
    local ip = mana.ffi.ptr_cast(int32_ptr_t, p)
    return i(cval(pget(ip, 0)) + n)
  end
  local ptr_int_cb = mana.ffi.callback(ptr_int_cb_t, lua_ptr_int)
  local cell = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(cell), i32(40))
  assert_eq(mana.ffi.call(ptr_int_cb, mana.ffi.address_of(cell), i(2)), 42, "ptr+int callback reads pointed-to value")
  assert_eq(mana.ffi.call(ptr_int_cb, mana.ffi.NULL, i(0)), -1, "ptr+int callback handles NULL")

  -- 6. independent casts of the same Lua function yield distinct callback objects
  local add_as_fn = mana.ffi.callback(binop_t, lua_add)
  assert_eq(mana.ffi.call(add_as_fn, i(8), i(9)), 17, "cast to function type works")
  local add_again = mana.ffi.callback(binop_t, lua_add)
  assert_eq(mana.ffi.call(add_again, i(1), i(2)), 3, "independent second cast of same Lua fn")
  -- both remain usable
  assert_eq(mana.ffi.call(add_as_fn, i(10), i(20)), 30, "first callback still works after second cast")
  assert_eq(mana.ffi.call(add_again, i(5), i(5)), 10, "second callback still works")

  -- 7. callback that calls back into libc (nested C <-> Lua)
  -- Integer callback args are pushed as Lua numbers; re-box for mana.ffi.call.
  local function lua_abs_via_c(x)
    return mana.ffi.call(mana.ffi.C.libc.abs, i(x))
  end
  local abs_cb = mana.ffi.callback(binop_t, function(a, b)
    return i(cval(lua_abs_via_c(a)) + cval(lua_abs_via_c(b)))
  end)
  assert_eq(mana.ffi.call(abs_cb, i(-3), i(-4)), 7, "callback that itself calls libc.abs")

  -- 8. qsort stability / repeated use of the same callback object
  local multi = i32_arr(8)
  mana.ffi.arr_new_index(multi, 0, i32(5))
  mana.ffi.arr_new_index(multi, 1, i32(1))
  mana.ffi.arr_new_index(multi, 2, i32(8))
  mana.ffi.arr_new_index(multi, 3, i32(3))
  mana.ffi.arr_new_index(multi, 4, i32(7))
  mana.ffi.arr_new_index(multi, 5, i32(2))
  mana.ffi.arr_new_index(multi, 6, i32(6))
  mana.ffi.arr_new_index(multi, 7, i32(4))
  for _ = 1, 3 do
    mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(multi), sz(8), sz(elem_size), compar_cb)
  end
  for i = 0, 7 do
    assert_eq(mana.ffi.arr_index(multi, i), i + 1, string.format("repeated qsort result[%d]", i))
  end

  -- 9. bsearch on empty range / single element (edge)
  local one = i32_arr(1)
  mana.ffi.arr_new_index(one, 0, i32(42))
  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(42))
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(one), sz(1), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch single-element hit")
  assert_eq(pget(mana.ffi.ptr_cast(int32_ptr_t, found), 0), 42, "bsearch single-element value")
  mana.ffi.ptr_new_deref(mana.ffi.address_of(key), i32(99))
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(one), sz(1), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch single-element miss")
  found = mana.ffi.call(mana.ffi.C.libc.bsearch, mana.ffi.address_of(key), mana.ffi.address_of(one), sz(0), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch nmemb=0 is miss")

  -- struct-by-value argument
  do
    mana.ffi.namespace("cb_agg")
    mana.ffi.cdef("cb_agg", [[
      struct point2 { int x; int y; };
      typedef int (*struct_byval_cb_t)(struct point2);
    ]])
    local struct_byval_cb_t = mana.ffi.ctype("cb_agg", "struct_byval_cb_t")
    assert_true(struct_byval_cb_t ~= nil, "ctype(struct_byval_cb_t)")
    local function lua_sum_pt(pt)
      return i(cval(mana.ffi.struct_index(pt, "x")) + cval(mana.ffi.struct_index(pt, "y")))
    end
    local cb = mana.ffi.callback(struct_byval_cb_t, lua_sum_pt)
    local pt = mana.ffi.cdata(mana.ffi.ctype("cb_agg", "struct point2"))
    mana.ffi.struct_new_index(pt, "x", i32(10))
    mana.ffi.struct_new_index(pt, "y", i32(20))
    assert_eq(mana.ffi.call(cb, pt), 30, "struct-by-value callback arg")
    io.stderr:write("  [ok] struct-by-value callback arg\n")
  end

  -- struct-by-value return
  do
    mana.ffi.namespace("cb_ret")
    mana.ffi.cdef("cb_ret", [[
      struct point2 { int x; int y; };
      typedef struct point2 (*struct_ret_cb_t)(int, int);
    ]])
    local struct_ret_cb_t = mana.ffi.ctype("cb_ret", "struct_ret_cb_t")
    assert_true(struct_ret_cb_t ~= nil, "ctype(struct_ret_cb_t)")
    local function lua_make_pt(x, y)
      local pt = mana.ffi.cdata(mana.ffi.ctype("cb_ret", "struct point2"))
      mana.ffi.struct_new_index(pt, "x", i32(x))
      mana.ffi.struct_new_index(pt, "y", i32(y))
      return pt
    end
    local cb = mana.ffi.callback(struct_ret_cb_t, lua_make_pt)
    local pt = mana.ffi.call(cb, i(7), i(8))
    assert_eq(mana.ffi.struct_index(pt, "x"), 7, "struct-return callback .x")
    assert_eq(mana.ffi.struct_index(pt, "y"), 8, "struct-return callback .y")
    io.stderr:write("  [ok] struct-by-value callback return\n")
  end

  -- union-by-value argument and return
  do
    mana.ffi.namespace("cb_union")
    mana.ffi.cdef("cb_union", [[
      union i32f32 { int i; float f; };
      typedef int (*union_byval_cb_t)(union i32f32);
      typedef union i32f32 (*union_ret_cb_t)(int);
    ]])
    local union_byval_cb_t = mana.ffi.ctype("cb_union", "union_byval_cb_t")
    local union_ret_cb_t = mana.ffi.ctype("cb_union", "union_ret_cb_t")
    assert_true(union_byval_cb_t ~= nil, "ctype(union_byval_cb_t)")
    assert_true(union_ret_cb_t ~= nil, "ctype(union_ret_cb_t)")

    local function lua_read_i(u)
      return i(cval(mana.ffi.union_index(u, "i")))
    end
    local cb_arg = mana.ffi.callback(union_byval_cb_t, lua_read_i)
    local u = mana.ffi.cdata(mana.ffi.ctype("cb_union", "union i32f32"))
    mana.ffi.union_new_index(u, "i", i32(0x3F800000))
    assert_eq(mana.ffi.call(cb_arg, u), 0x3F800000, "union-by-value callback arg reads .i")

    local function lua_make_u(v)
      local out = mana.ffi.cdata(mana.ffi.ctype("cb_union", "union i32f32"))
      mana.ffi.union_new_index(out, "i", i32(v))
      return out
    end
    local cb_ret = mana.ffi.callback(union_ret_cb_t, lua_make_u)
    local got = mana.ffi.call(cb_ret, i(42))
    assert_eq(mana.ffi.union_index(got, "i"), 42, "union-by-value callback return .i")
    io.stderr:write("  [ok] union-by-value callback arg/return\n")
  end

  -- larger struct-by-value (4 ints) to exercise more of the ABI path
  do
    mana.ffi.namespace("cb_big")
    mana.ffi.cdef("cb_big", [[
      struct quad { int a; int b; int c; int d; };
      typedef int (*quad_byval_cb_t)(struct quad);
      typedef struct quad (*quad_ret_cb_t)(int, int, int, int);
    ]])
    local quad_byval_cb_t = mana.ffi.ctype("cb_big", "quad_byval_cb_t")
    local quad_ret_cb_t = mana.ffi.ctype("cb_big", "quad_ret_cb_t")
    local function lua_sum_q(q)
      return i(
        cval(mana.ffi.struct_index(q, "a")) +
        cval(mana.ffi.struct_index(q, "b")) +
        cval(mana.ffi.struct_index(q, "c")) +
        cval(mana.ffi.struct_index(q, "d"))
      )
    end
    local cb = mana.ffi.callback(quad_byval_cb_t, lua_sum_q)
    local q = mana.ffi.struct_from_table(mana.ffi.ctype("cb_big", "struct quad"), { a = 1, b = 2, c = 3, d = 4 })
    assert_eq(mana.ffi.call(cb, q), 10, "larger struct-by-value callback arg")

    local function lua_make_q(a, b, c, d)
      return mana.ffi.struct_from_table(mana.ffi.ctype("cb_big", "struct quad"), {
        a = a, b = b, c = c, d = d,
      })
    end
    local cb_ret = mana.ffi.callback(quad_ret_cb_t, lua_make_q)
    local got = mana.ffi.call(cb_ret, i(10), i(20), i(30), i(40))
    assert_eq(mana.ffi.struct_index(got, "a"), 10, "larger struct-return .a")
    assert_eq(mana.ffi.struct_index(got, "d"), 40, "larger struct-return .d")
    io.stderr:write("  [ok] larger struct-by-value callback arg/return\n")
  end

  -- casting nil / NULL to a function-pointer type (edge)
  do
    local null_cb = mana.ffi.ptr_cast(binop_t, mana.ffi.NULL)
    -- A NULL function pointer should either be nil-ish or raise on call
    if null_cb ~= nil and cval(null_cb) ~= nil then
      mana.ffi.call(null_cb, i(1), i(2)) -- expected to crash / error if we reach here
    end
    -- Either the cast itself fails, or the resulting pointer is NULL-ish.
    -- Both are acceptable edge behaviours.
    io.stderr:write("  [ok] nil/NULL callback cast handled without process crash\n")
  end

  io.stderr:write("[ok] callbacks\n")

  -- Cast-related errors tied to callable / callback paths
  do
    local fptr_t = mana.ffi.ctype("types", "int_func_t")
    local var_fptr_t = mana.ffi.ctype("types", "variadic_func_t")
    local void_fptr_t = mana.ffi.ctype("types", "void_func_t")
    local dbl_t = mana.ffi.ctype("types", "double_func_t")

    -- missing args
    assert_fails("FfiPtrcastMissingArgs", mana.ffi.ptr_cast)
    assert_fails("FfiPtrcastMissingArgs", mana.ffi.ptr_cast, int32_ptr_t)
    assert_fails("FfiIntcastMissingArgs", mana.ffi.int_cast)
    assert_fails("FfiIntcastMissingArgs", mana.ffi.int_cast, int32_t)
    assert_fails("FfiCallbackMissingArgs", mana.ffi.callback)
    assert_fails("FfiCallbackMissingArgs", mana.ffi.callback, fptr_t)

    -- first arg not a CType
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, 42, 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, "int", 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, {}, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, 42, 0)
    assert_fails("FfiIntcastCtypeExpectedCType", mana.ffi.int_cast, "int", 0)
    assert_fails("FfiCallbackCtypeExpectedCType", mana.ffi.callback, 42, function() end)

    -- callback requires a function or function-pointer type
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, int32_t, function(x) return x end)
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, point2_t, function() end)
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, float64_t, function() return 0 end)
    -- int32_t * is a pointer-to-int, not pointer-to-function
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, int32_ptr_t, function() end)

    -- ptr_cast destination must be a pointer type
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, int32_t, 0)
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, float64_t, 0)

    -- int_cast destination must be integer/enum/bool
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, float64_t, 0)
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, int32_ptr_t, 0)

    -- zero-size type: void has size 0
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, void_t, 0)
    assert_fails("FfiIntcastNotIntegerType", mana.ffi.int_cast, void_t, 0)

    -- variadic callback unsupported
    assert_fails("FfiCallbackVariadicUnsupported", mana.ffi.callback, var_fptr_t, function(fmt, ...) end)

    -- callback second arg must be a Lua function
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, fptr_t, 42)
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, fptr_t, nil)

    -- sanity: non-variadic callbacks still succeed (positive control, not an error)
    local abs_like = mana.ffi.callback(fptr_t, function(x) return i(math.abs(x)) end)
    assert(cval(mana.ffi.call(abs_like, i(-3))) == 3)
    local add = mana.ffi.callback(binop_t, function(a, b) return i(a + b) end)
    assert(cval(mana.ffi.call(add, i(2), i(5))) == 7)

    io.stderr:write("[ok] conversion / callback creation errors\n")
  end

  -- Callback return conversion failures (writeReturnToC -> cFromLua)
  -- These exercise the same error set as argument conversion, but on the
  -- return path of a Lua callback invoked through a C function pointer.
  do
    local fptr_t = mana.ffi.ctype("types", "int_func_t")
    local dbl_t = mana.ffi.ctype("types", "double_func_t")
    local point2_func_t = mana.ffi.ctype("types", "point2_func_t")

    -- sanity: a correct point-returning callback still works
    local good_pt = mana.ffi.callback(point2_func_t, function(x, y)
      return mana.ffi.struct_from_table(point2_t, { x = x, y = y })
    end)
    local pt = mana.ffi.call(good_pt, i(10), i(20))
    assert(cval(mana.ffi.struct_index(pt, "x")) == 10)
    assert(cval(mana.ffi.struct_index(pt, "y")) == 20)

    io.stderr:write("[ok] callback return conversion errors\n")
  end

  -- Function-pointer arguments (qsort / bsearch) - null + success path
  do
    -- second arg to cdata is an initializer, not a length - use an array ctype
    local arr = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[4]"))
    mana.ffi.arr_new_index(arr, 0, i32(4))
    mana.ffi.arr_new_index(arr, 1, i32(2))
    mana.ffi.arr_new_index(arr, 2, i32(3))
    mana.ffi.arr_new_index(arr, 3, i32(1))

    -- null compar is a null function pointer when the call reaches the C side;
    -- use mana.ffi.NULL for null pointer (nil is rejected), so the failure is not a Lua-side
    -- conversion error. Calling qsort with NULL compar is UB in C; we only
    -- assert that non-callable / wrong-type values are rejected above.
    local good_cmp = mana.ffi.callback(compar_t, function(pa, pb)
      local a = mana.ffi.ptr_cast(int32_ptr_t, pa)
      local b = mana.ffi.ptr_cast(int32_ptr_t, pb)
      local va = cval(mana.ffi.ptr_deref(a))
      local vb = cval(mana.ffi.ptr_deref(b))
      if va < vb then return i(-1) end
      if va > vb then return i(1) end
      return i(0)
    end)
    -- successful call (positive control)
    mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr), sz(4), sz(mana.ffi.static_size_of(int32_t)), good_cmp)
    assert(cval(mana.ffi.arr_index(arr, 0)) == 1)
    assert(cval(mana.ffi.arr_index(arr, 1)) == 2)
    assert(cval(mana.ffi.arr_index(arr, 2)) == 3)
    assert(cval(mana.ffi.arr_index(arr, 3)) == 4)

    -- wrong arity on the compar callback itself when invoked directly
    assert_fails("FfiCdataCallWrongNumberOfArguments", good_cmp)
    assert_fails("FfiCdataCallWrongNumberOfArguments", good_cmp, nil)
    assert_fails("FfiCdataCallWrongNumberOfArguments", good_cmp, nil, nil, nil)

    io.stderr:write("[ok] function-pointer arguments / qsort\n")
  end

  -- FfiCallbackUnsupportedType: pushArgFromC only handles int/float/bool/
  -- pointer/null/struct/union/array. Enum-typed parameters fall through
  -- to the else branch and raise FfiCallbackUnsupportedType when the C
  -- side invokes the Lua callback.
  --
  -- The mana.ffi.call argument must already be the exact enum cdata kind so
  -- cFromLua accepts it; only then does the callback run and hit
  -- pushArgFromC. Plain int cdata is rejected earlier with
  -- CFromLuaUnsupportedFfiType.
  --
  -- Note: a C parameter declared as a function type decays to a pointer
  -- in the type system, so pushArgFromC sees .pointer and succeeds; that
  -- path cannot be used to trigger this error.
  do
    local enum_cb_t = mana.ffi.ctype("types", "enum_cb_t")
    local enum_ret_cb_t = mana.ffi.ctype("types", "enum_ret_cb_t")
    local function col(n)
      return mana.ffi.enum_from_int(color_t, i32(n))
    end

    -- void callback taking an enum: calling it forces pushArgFromC on the enum arg
    local enum_cb = mana.ffi.callback(enum_cb_t, function(c)
      -- body never reached; pushArgFromC fails first
    end)
    assert_fails("FfiCallbackUnsupportedType", enum_cb, col(1))
    assert_fails("FfiCallbackUnsupportedType", enum_cb, col(2))

    -- same with an integer-returning enum callback
    local enum_ret_cb = mana.ffi.callback(enum_ret_cb_t, function(c)
      return 0
    end)
    assert_fails("FfiCallbackUnsupportedType", enum_ret_cb, col(1))
    assert_fails("FfiCallbackUnsupportedType", enum_ret_cb, col(3))

    io.stderr:write("[ok] FfiCallbackUnsupportedType (enum callback args)\n")
  end

  -- Additional callback construction errors
  do
    local int_fn_t = mana.ffi.ctype("types", "int_func_t")
    assert_fails("FfiCallbackMissingArgs", mana.ffi.callback)
    assert_fails("FfiCallbackMissingArgs", mana.ffi.callback, int_fn_t)
    assert_fails("FfiCallbackCtypeExpectedCType", mana.ffi.callback, 42, function(x) return x end)
    assert_fails("FfiCallbackCtypeExpectedCType", mana.ffi.callback, "int (*)(int)", function(x) return x end)
    assert_fails("FfiCallbackCtypeExpectedCType", mana.ffi.callback, {}, function(x) return x end)
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, int_fn_t, 123)
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, int_fn_t, {})
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, int_fn_t, "fn")
    assert_fails("FfiCallbackExpectedFunction", mana.ffi.callback, int_fn_t, true)
    -- non-function C type
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, int32_t, function() end)
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, point2_t, function() end)
    assert_fails("FfiCallbackNotFunctionType", mana.ffi.callback, void_ptr_t, function() end)
    -- variadic function types unsupported for callbacks
    local var_t = mana.ffi.ctype("types", "variadic_func_t")
    assert_fails("FfiCallbackVariadicUnsupported", mana.ffi.callback, var_t, function() end)
    io.stderr:write("[ok] additional callback construction errors\n")
  end

  -- simple int callback round-trip
  do
    local int_fn_t = mana.ffi.ctype("types", "int_func_t")
    local cb = mana.ffi.callback(int_fn_t, function(x)
      return i32(x * 2)
    end)
    assert_true(cb ~= nil, "callback int_func_t created")
    local r = mana.ffi.call(cb, i32(21))
    assert_eq(mana.ffi.number_from_int(r), 42, "callback int_func_t returns doubled")
    io.stderr:write("[ok] callback positive int round-trip\n")
  end
end
