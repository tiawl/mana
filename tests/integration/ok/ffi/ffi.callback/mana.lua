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

  local add_cb = ffi.callback(binop_t, lua_add)
  assert_true(add_cb ~= nil, "ffi.callback(int_binop_t, Lua fn) yields callback")
  assert_eq(ffi.runtimesizeof(add_cb), ffi.staticsizeof(void_ptr_t), "callback sizeof == pointer size")
  -- Direct invocation of the callback from Lua (should round-trip through C ABI)
  assert_eq(ffi.call(add_cb, i(3), i(4)), 7, "callback add(3,4)")
  assert_eq(ffi.call(add_cb, i(-10), i(5)), -5, "callback add(-10,5)")
  assert_eq(ffi.call(add_cb, i(0), i(0)), 0, "callback add(0,0)")

  local sub_cb = ffi.callback(binop_t, lua_sub)
  assert_eq(ffi.call(sub_cb, i(10), i(3)), 7, "callback sub(10,3)")
  assert_eq(ffi.call(sub_cb, i(3), i(10)), -7, "callback sub(3,10)")

  local mul_cb = ffi.callback(binop_t, lua_mul)
  assert_eq(ffi.call(mul_cb, i(6), i(7)), 42, "callback mul(6,7)")
  assert_eq(ffi.call(mul_cb, i(-3), i(4)), -12, "callback mul(-3,4)")

  -- Comparator for qsort / bsearch (int (*)(const void *, const void *))
  local function int_compar(pa, pb)
    local a = cval(pget(ffi.ptrcast(int32_ptr_t, pa), 0))
    local b = cval(pget(ffi.ptrcast(int32_ptr_t, pb), 0))
    if a < b then return i(-1) end
    if a > b then return i(1) end
    return i(0)
  end

  local compar_cb = ffi.callback(compar_t, int_compar)
  assert_true(compar_cb ~= nil, "ffi.callback(compar_t, Lua fn) yields callback")
  assert_eq(ffi.runtimesizeof(compar_cb), ffi.staticsizeof(void_ptr_t), "compar callback sizeof")

  -- Sanity-check the comparator itself by calling it from Lua
  -- Pass addresses of scalars (as void*) so the C signature is matched.
  local va = ffi.cdata(int32_t)
  local vb = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(va), i32(5))
  ffi.ptrnewderef(ffi.addressof(vb), i32(10))
  local pa = ffi.ptrcast(void_ptr_t, ffi.addressof(va))
  local pb = ffi.ptrcast(void_ptr_t, ffi.addressof(vb))
  assert_true(cval(ffi.call(compar_cb, pa, pb)) < 0, "compar(5,10) < 0")
  assert_true(cval(ffi.call(compar_cb, pb, pa)) > 0, "compar(10,5) > 0")
  assert_eq(ffi.call(compar_cb, pa, pa), 0, "compar(5,5) == 0")

  -- qsort with Lua comparator
  local arr = i32_arr(5)
  ffi.arrnewindex(arr, 0, i32(5))
  ffi.arrnewindex(arr, 1, i32(1))
  ffi.arrnewindex(arr, 2, i32(4))
  ffi.arrnewindex(arr, 3, i32(2))
  ffi.arrnewindex(arr, 4, i32(3))
  local elem_size = ffi.staticsizeof(int32_t)
  ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(arr, 0), 1, "qsort result[0]")
  assert_eq(ffi.arrindex(arr, 1), 2, "qsort result[1]")
  assert_eq(ffi.arrindex(arr, 2), 3, "qsort result[2]")
  assert_eq(ffi.arrindex(arr, 3), 4, "qsort result[3]")
  assert_eq(ffi.arrindex(arr, 4), 5, "qsort result[4]")

  -- Already-sorted and reverse-sorted edge cases
  local sorted = i32_arr(4)
  ffi.arrnewindex(sorted, 0, i32(10))
  ffi.arrnewindex(sorted, 1, i32(20))
  ffi.arrnewindex(sorted, 2, i32(30))
  ffi.arrnewindex(sorted, 3, i32(40))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(sorted), sz(4), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(sorted, 0), 10, "qsort already-sorted[0]")
  assert_eq(ffi.arrindex(sorted, 3), 40, "qsort already-sorted[3]")

  local rev = i32_arr(4)
  ffi.arrnewindex(rev, 0, i32(40))
  ffi.arrnewindex(rev, 1, i32(30))
  ffi.arrnewindex(rev, 2, i32(20))
  ffi.arrnewindex(rev, 3, i32(10))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(rev), sz(4), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(rev, 0), 10, "qsort reverse[0]")
  assert_eq(ffi.arrindex(rev, 1), 20, "qsort reverse[1]")
  assert_eq(ffi.arrindex(rev, 2), 30, "qsort reverse[2]")
  assert_eq(ffi.arrindex(rev, 3), 40, "qsort reverse[3]")

  -- Single-element and empty (nmemb=0) are no-ops / safe
  local single = i32_arr(1)
  ffi.arrnewindex(single, 0, i32(99))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(single), sz(1), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(single, 0), 99, "qsort single element unchanged")
  ffi.call(ffi.C.libc.qsort, ffi.addressof(single), sz(0), sz(elem_size), compar_cb)  -- nmemb=0
  assert_eq(ffi.arrindex(single, 0), 99, "qsort nmemb=0 leaves data intact")

  -- Duplicates
  local dups = i32_arr(6)
  ffi.arrnewindex(dups, 0, i32(3))
  ffi.arrnewindex(dups, 1, i32(1))
  ffi.arrnewindex(dups, 2, i32(3))
  ffi.arrnewindex(dups, 3, i32(2))
  ffi.arrnewindex(dups, 4, i32(1))
  ffi.arrnewindex(dups, 5, i32(2))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(dups), sz(6), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(dups, 0), 1, "qsort dups[0]")
  assert_eq(ffi.arrindex(dups, 1), 1, "qsort dups[1]")
  assert_eq(ffi.arrindex(dups, 2), 2, "qsort dups[2]")
  assert_eq(ffi.arrindex(dups, 3), 2, "qsort dups[3]")
  assert_eq(ffi.arrindex(dups, 4), 3, "qsort dups[4]")
  assert_eq(ffi.arrindex(dups, 5), 3, "qsort dups[5]")

  -- bsearch with the same comparator (array must be sorted)
  local key = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(key), i32(3))
  local found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 3")
  assert_eq(pget(ffi.ptrcast(int32_ptr_t, found), 0), 3, "bsearch returns pointer to 3")

  ffi.ptrnewderef(ffi.addressof(key), i32(1))
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 1")
  assert_eq(pget(ffi.ptrcast(int32_ptr_t, found), 0), 1, "bsearch returns pointer to 1")

  ffi.ptrnewderef(ffi.addressof(key), i32(5))
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds 5")
  assert_eq(pget(ffi.ptrcast(int32_ptr_t, found), 0), 5, "bsearch returns pointer to 5")

  ffi.ptrnewderef(ffi.addressof(key), i32(42))  -- not present
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch misses absent key")

  -- Negative numbers
  local neg = i32_arr(5)
  ffi.arrnewindex(neg, 0, i32(-3))
  ffi.arrnewindex(neg, 1, i32(0))
  ffi.arrnewindex(neg, 2, i32(-10))
  ffi.arrnewindex(neg, 3, i32(5))
  ffi.arrnewindex(neg, 4, i32(-1))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(neg), sz(5), sz(elem_size), compar_cb)
  assert_eq(ffi.arrindex(neg, 0), -10, "qsort negatives[0]")
  assert_eq(ffi.arrindex(neg, 1), -3, "qsort negatives[1]")
  assert_eq(ffi.arrindex(neg, 2), -1, "qsort negatives[2]")
  assert_eq(ffi.arrindex(neg, 3), 0, "qsort negatives[3]")
  assert_eq(ffi.arrindex(neg, 4), 5, "qsort negatives[4]")

  ffi.ptrnewderef(ffi.addressof(key), i32(-3))
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(neg), sz(5), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch finds -3")
  assert_eq(pget(ffi.ptrcast(int32_ptr_t, found), 0), -3, "bsearch returns pointer to -3")

  -- Re-cast / multiple distinct callbacks coexist
  local compar_cb2 = ffi.callback(compar_t, int_compar)
  assert_true(compar_cb2 ~= nil, "second cast of same Lua fn")
  local arr2 = i32_arr(3)
  ffi.arrnewindex(arr2, 0, i32(9))
  ffi.arrnewindex(arr2, 1, i32(7))
  ffi.arrnewindex(arr2, 2, i32(8))
  ffi.call(ffi.C.libc.qsort, ffi.addressof(arr2), sz(3), sz(elem_size), compar_cb2)
  assert_eq(ffi.arrindex(arr2, 0), 7, "qsort via second callback[0]")
  assert_eq(ffi.arrindex(arr2, 1), 8, "qsort via second callback[1]")
  assert_eq(ffi.arrindex(arr2, 2), 9, "qsort via second callback[2]")

  -- Symbol resolution still works
  local qsort_cd = ffi.C.libc.qsort
  assert_true(qsort_cd ~= nil, "qsort symbol resolved")
  local bsearch_cd = ffi.C.libc.bsearch
  assert_true(bsearch_cd ~= nil, "bsearch symbol resolved")

  -- 1. void-returning callback (side-effect only)
  local void_cb_t = ffi.ctype("types", "void_cb_t")
  assert_true(void_cb_t ~= nil, "ctype(void_cb_t)")
  local side = 0
  local function lua_void_cb(x)
    side = side + cval(x)
  end
  local void_cb = ffi.callback(void_cb_t, lua_void_cb)
  assert_true(void_cb ~= nil, "cast void_cb_t")
  ffi.call(void_cb, i(7))
  ffi.call(void_cb, i(3))
  assert_eq(side, 10, "void callback accumulates side-effect")

  -- 2. floating-point args / return
  local dbl_binop_t = ffi.ctype("types", "dbl_binop_t")
  local flt_unop_t  = ffi.ctype("types", "flt_unop_t")
  local function lua_hypot(a, b)
    return d(math.sqrt(a * a + b * b))
  end
  local hypot_cb = ffi.callback(dbl_binop_t, lua_hypot)
  assert_near(ffi.call(hypot_cb, d(3.0), d(4.0)), 5.0, 1e-12, "double callback hypot(3,4)")
  assert_near(ffi.call(hypot_cb, d(0.0), d(0.0)), 0.0, 1e-15, "double callback hypot(0,0)")

  local function lua_negf(x)
    return f(-x)
  end
  local negf_cb = ffi.callback(flt_unop_t, lua_negf)
  assert_near(ffi.call(negf_cb, f(2.5)), -2.5, 1e-6, "float callback negf(2.5)")
  assert_near(ffi.call(negf_cb, f(-1.25)), 1.25, 1e-6, "float callback negf(-1.25)")

  -- 3. higher arity (6 integer args)
  local int6_t = ffi.ctype("types", "int6_t")
  local function lua_sum6(a, b, c, d, e, f)
    return i(a + b + c + d + e + f)
  end
  local sum6_cb = ffi.callback(int6_t, lua_sum6)
  assert_eq(ffi.call(sum6_cb, i(1), i(2), i(3), i(4), i(5), i(6)), 21, "6-arg callback sum")
  assert_eq(ffi.call(sum6_cb, i(-1), i(-2), i(-3), i(-4), i(-5), i(-6)), -21, "6-arg callback sum negatives")
  assert_eq(ffi.call(sum6_cb, i(0), i(0), i(0), i(0), i(0), i(0)), 0, "6-arg callback zeros")

  -- 4. closure capturing an upvalue
  local factor = 10
  local function lua_scale(x)
    return x * factor
  end
  local scale_cb = ffi.callback(binop_t, function(a, b)
    -- deliberately ignore second arg; just exercise upvalue + cast
    return i(lua_scale(a) + b)
  end)
  assert_eq(ffi.call(scale_cb, i(3), i(4)), 34, "callback with upvalue (3*10+4)")
  factor = 100
  assert_eq(ffi.call(scale_cb, i(3), i(4)), 304, "callback sees updated upvalue")

  -- 5. pointer + int argument (userdata path)
  local ptr_int_cb_t = ffi.ctype("types", "ptr_int_cb_t")
  local function lua_ptr_int(p, n)
    if p == nil or cval(p) == nil then return i(-1) end
    local ip = ffi.ptrcast(int32_ptr_t, p)
    return i(cval(pget(ip, 0)) + n)
  end
  local ptr_int_cb = ffi.callback(ptr_int_cb_t, lua_ptr_int)
  local cell = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(cell), i32(40))
  assert_eq(ffi.call(ptr_int_cb, ffi.addressof(cell), i(2)), 42, "ptr+int callback reads pointed-to value")
  assert_eq(ffi.call(ptr_int_cb, ffi.NULL, i(0)), -1, "ptr+int callback handles NULL")

  -- 6. independent casts of the same Lua function yield distinct callback objects
  local add_as_fn = ffi.callback(binop_t, lua_add)
  assert_eq(ffi.call(add_as_fn, i(8), i(9)), 17, "cast to function type works")
  local add_again = ffi.callback(binop_t, lua_add)
  assert_eq(ffi.call(add_again, i(1), i(2)), 3, "independent second cast of same Lua fn")
  -- both remain usable
  assert_eq(ffi.call(add_as_fn, i(10), i(20)), 30, "first callback still works after second cast")
  assert_eq(ffi.call(add_again, i(5), i(5)), 10, "second callback still works")

  -- 7. callback that calls back into libc (nested C <-> Lua)
  -- Integer callback args are pushed as Lua numbers; re-box for ffi.call.
  local function lua_abs_via_c(x)
    return ffi.call(ffi.C.libc.abs, i(x))
  end
  local abs_cb = ffi.callback(binop_t, function(a, b)
    return i(cval(lua_abs_via_c(a)) + cval(lua_abs_via_c(b)))
  end)
  assert_eq(ffi.call(abs_cb, i(-3), i(-4)), 7, "callback that itself calls libc.abs")

  -- 8. qsort stability / repeated use of the same callback object
  local multi = i32_arr(8)
  ffi.arrnewindex(multi, 0, i32(5))
  ffi.arrnewindex(multi, 1, i32(1))
  ffi.arrnewindex(multi, 2, i32(8))
  ffi.arrnewindex(multi, 3, i32(3))
  ffi.arrnewindex(multi, 4, i32(7))
  ffi.arrnewindex(multi, 5, i32(2))
  ffi.arrnewindex(multi, 6, i32(6))
  ffi.arrnewindex(multi, 7, i32(4))
  for _ = 1, 3 do
    ffi.call(ffi.C.libc.qsort, ffi.addressof(multi), sz(8), sz(elem_size), compar_cb)
  end
  for i = 0, 7 do
    assert_eq(ffi.arrindex(multi, i), i + 1, string.format("repeated qsort result[%d]", i))
  end

  -- 9. bsearch on empty range / single element (edge)
  local one = i32_arr(1)
  ffi.arrnewindex(one, 0, i32(42))
  ffi.ptrnewderef(ffi.addressof(key), i32(42))
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(1), sz(elem_size), compar_cb)
  assert_true(found ~= nil, "bsearch single-element hit")
  assert_eq(pget(ffi.ptrcast(int32_ptr_t, found), 0), 42, "bsearch single-element value")
  ffi.ptrnewderef(ffi.addressof(key), i32(99))
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(1), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch single-element miss")
  found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(0), sz(elem_size), compar_cb)
  assert_true(found == nil or cval(found) == nil, "bsearch nmemb=0 is miss")

  -- struct-by-value argument
  do
    ffi.namespace("cb_agg")
    ffi.cdef("cb_agg", [[
      struct point2 { int x; int y; };
      typedef int (*struct_byval_cb_t)(struct point2);
    ]])
    local struct_byval_cb_t = ffi.ctype("cb_agg", "struct_byval_cb_t")
    assert_true(struct_byval_cb_t ~= nil, "ctype(struct_byval_cb_t)")
    local function lua_sum_pt(pt)
      return i(cval(ffi.structindex(pt, "x")) + cval(ffi.structindex(pt, "y")))
    end
    local cb = ffi.callback(struct_byval_cb_t, lua_sum_pt)
    local pt = ffi.cdata(ffi.ctype("cb_agg", "struct point2"))
    ffi.structnewindex(pt, "x", i32(10))
    ffi.structnewindex(pt, "y", i32(20))
    assert_eq(ffi.call(cb, pt), 30, "struct-by-value callback arg")
    print("  [ok] struct-by-value callback arg")
  end

  -- struct-by-value return
  do
    ffi.namespace("cb_ret")
    ffi.cdef("cb_ret", [[
      struct point2 { int x; int y; };
      typedef struct point2 (*struct_ret_cb_t)(int, int);
    ]])
    local struct_ret_cb_t = ffi.ctype("cb_ret", "struct_ret_cb_t")
    assert_true(struct_ret_cb_t ~= nil, "ctype(struct_ret_cb_t)")
    local function lua_make_pt(x, y)
      local pt = ffi.cdata(ffi.ctype("cb_ret", "struct point2"))
      ffi.structnewindex(pt, "x", i32(x))
      ffi.structnewindex(pt, "y", i32(y))
      return pt
    end
    local cb = ffi.callback(struct_ret_cb_t, lua_make_pt)
    local pt = ffi.call(cb, i(7), i(8))
    assert_eq(ffi.structindex(pt, "x"), 7, "struct-return callback .x")
    assert_eq(ffi.structindex(pt, "y"), 8, "struct-return callback .y")
    print("  [ok] struct-by-value callback return")
  end

  -- casting nil / NULL to a function-pointer type (edge)
  do
    local null_cb = ffi.ptrcast(binop_t, ffi.NULL)
    -- A NULL function pointer should either be nil-ish or raise on call
    if null_cb ~= nil and cval(null_cb) ~= nil then
      ffi.call(null_cb, i(1), i(2)) -- expected to crash / error if we reach here
    end
    -- Either the cast itself fails, or the resulting pointer is NULL-ish.
    -- Both are acceptable edge behaviours.
    print("  [ok] nil/NULL callback cast handled without process crash")
  end

  print("[ok] callbacks")
end
