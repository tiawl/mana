dofile("../common.lua")

function build:testSuite()
  -- Compose a metatype __index: methods table first, then type-specific index for fields/elements.
  local function make_index(methods)
    methods = methods or {}
    return function(obj, k)
      local m = methods[k]
      local ki = mana.ffi.static_type_info(mana.ffi.type_of(obj)).kind
      if m ~= nil then return m end
      if ki == "array" then
        return mana.ffi.arr_index(obj, k)
      elseif ki == "vector" then
        return mana.ffi.vec_index(obj, k)
      elseif ki == "struct" then
        return mana.ffi.struct_index(obj, k)
      else
        return mana.ffi.union_index(obj, k)
      end
    end
  end

  -- Metatype __newindex: write through dedicated *newindex helpers (fields and elements).
  -- Box plain Lua numbers so *newindex helpers (CData-only values) accept them.
  local function box_value(v)
    if type(v) == "number" then
      if v ~= v or v == math.huge or v == -math.huge or math.floor(v) ~= v then
        return f32(v)
      end
      return i32(v)
    end
    return v
  end

  local function make_newindex()
    return function(obj, k, v)
      v = box_value(v)
      local ki = mana.ffi.static_type_info(mana.ffi.type_of(obj)).kind
      if ki == "array" then
        mana.ffi.arr_new_index(obj, k, v)
      elseif ki == "vector" then
        mana.ffi.vec_new_index(obj, k, v)
      elseif ki == "struct" then
        mana.ffi.struct_new_index(obj, k, v)
      else
        mana.ffi.union_new_index(obj, k, v)
      end
    end
  end

  -- 1. Struct: field sugar (p.x), methods, __tostring, __eq, __add
  do
    local Point = mana.ffi.metatype(point2_t, {
      __index = make_index({
        length = function(p)
          local x = cval(p.x)
          local y = cval(p.y)
          return math.sqrt(x * x + y * y)
        end,
        scale = function(p, k)
          p.x = cval(p.x) * k
          p.y = cval(p.y) * k
          return p
        end,
      }),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("Point(%d,%d)", cval(p.x), cval(p.y))
      end,
      __eq = function(a, b)
        return cval(a.x) == cval(b.x) and cval(a.y) == cval(b.y)
      end,
      __add = function(a, b)
        local out = mana.ffi.cdata(point2_t)
        out.x = cval(a.x) + cval(b.x)
        out.y = cval(a.y) + cval(b.y)
        return out
      end,
    })

    assert_true(Point ~= nil, "metatype returns ctype")
    assert_eq(mana.ffi.static_size_of(Point), mana.ffi.static_size_of(point2_t), "sizeof after metatype")

    local p = mana.ffi.cdata(Point)
    p.x = 3
    p.y = 4
    assert_eq(p.x, 3, "struct field sugar p.x write/read")
    assert_eq(p.y, 4, "struct field sugar p.y write/read")
    assert_near(p:length(), 5.0, 1e-9, "Point:length() == 5")
    p:scale(2)
    assert_eq(p.x, 6, "Point:scale(2) x")
    assert_eq(p.y, 8, "Point:scale(2) y")
    assert_eq(tostring(p), "Point(6,8)", "tostring(Point)")

    local p2 = mana.ffi.cdata(Point)
    p2.x = 6
    p2.y = 8
    assert_true(p == p2, "Point __eq equal")
    p2.y = 9
    assert_true(not (p == p2), "Point __eq unequal")

    local p3 = mana.ffi.cdata(Point)
    p3.x = 1
    p3.y = 2
    local s = p3 + p2  -- (1,2) + (6,9)
    assert_eq(s.x, 7, "Point __add x")
    assert_eq(s.y, 11, "Point __add y")

    io.stderr:write("  [ok] struct metatype (p.x sugar, methods, __tostring, __eq, __add)\n")
  end

  -- Empty metatable still associates; no __index => no field sugar
  do
    local E = mana.ffi.metatype(pad_only_char_t, {})
    assert_true(E ~= nil, "metatype with empty table returns ctype")
    local e = mana.ffi.cdata(E)
    mana.ffi.struct_new_index(e, "a", i32(65))
    assert_eq(mana.ffi.struct_index(e, "a"), 65, "empty metatable: fields via struct_index/set")
    local se = tostring(e)
    assert_true(type(se) == "string" and se:find("cdata<", 1, true) == 1,
      "empty metatable uses default tostring")
    io.stderr:write("  [ok] empty metatable\n")
  end

  -- 1b. Exact metatype is mutable: replace and clear with nil
  do
    mana.ffi.namespace("metatype_mutable")
    mana.ffi.cdef("metatype_mutable", [[
      struct mut_point { int x; int y; };
    ]])
    local mut_t = mana.ffi.ctype("metatype_mutable", "struct mut_point")

    local function make_index(methods)
      methods = methods or {}
      return function(obj, k)
        local m = methods[k]
        if m ~= nil then return m end
        local ki = mana.ffi.static_type_info(mana.ffi.type_of(obj)).kind
        if ki == "array" then
          return mana.ffi.arr_index(obj, k)
        elseif ki == "vector" then
          return mana.ffi.vec_index(obj, k)
        elseif ki == "struct" then
          return mana.ffi.struct_index(obj, k)
        else
          return mana.ffi.union_index(obj, k)
        end
      end
    end
    local function make_newindex()
      return function(obj, k, v)
        v = box_value(v)
        local ki = mana.ffi.static_type_info(mana.ffi.type_of(obj)).kind
        if ki == "array" then
          mana.ffi.arr_new_index(obj, k, v)
        elseif ki == "vector" then
          mana.ffi.vec_new_index(obj, k, v)
        elseif ki == "struct" then
          mana.ffi.struct_new_index(obj, k, v)
        else
          mana.ffi.union_new_index(obj, k, v)
        end
      end
    end

    mana.ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V1(%d,%d)", cval(p.x), cval(p.y))
      end,
    })

    local p = mana.ffi.cdata(mut_t)
    p.x = 1
    p.y = 2
    assert_eq(tostring(p), "V1(1,2)", "mutable metatype initial tostring")

    -- Replace
    mana.ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V2(%d,%d)", cval(p.x), cval(p.y))
      end,
    })
    assert_eq(tostring(p), "V2(1,2)", "mutable metatype replace updates existing cdata")

    -- Clear: fall back to default tostring
    mana.ffi.clear_metatype(mut_t)
    local cleared = tostring(p)
    assert_true(type(cleared) == "string" and cleared:find("cdata<", 1, true) == 1,
      "mutable metatype clear restores default tostring")

    -- Set again after clear
    mana.ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V3(%d,%d)", cval(p.x), cval(p.y))
      end,
    })
    assert_eq(tostring(p), "V3(1,2)", "mutable metatype set after clear")
    io.stderr:write("  [ok] exact metatype mutable (replace and clear)\n")
  end

  -- 2. Union: field sugar (u.i / u.f) + methods
  do
    local U = mana.ffi.metatype(i32f32_t, {
      __index = make_index({
        as_int = function(u) return cval(u.i) end,
        as_float = function(u) return cval(u.f) end,
      }),
      __newindex = make_newindex(),
      __tostring = function(u)
        return string.format("i32f32{i=%d}", cval(u.i))
      end,
    })

    local _u = mana.ffi.cdata(U)
    _u.i = 0x3f800000
    assert_eq(_u.i, 0x3f800000, "union field sugar u.i")
    assert_eq(_u:as_int(), 0x3f800000, "union metatype as_int")
    assert_near(_u:as_float(), 1.0, 1e-6, "union metatype as_float")
    assert_near(_u.f, 1.0, 1e-6, "union field sugar u.f")
    assert_eq(tostring(_u), "i32f32{i=" .. tostring(0x3f800000) .. "}", "union metatype tostring")
    io.stderr:write("  [ok] union metatype (u.i / u.f sugar, methods)\n")
  end

  -- 3. Array: number indexing sugar arr[i]
  do
    mana.ffi.namespace("metatype_arr")
    mana.ffi.cdef("metatype_arr", [[
      typedef unsigned char uint8_t;
      typedef uint8_t u8x4[4];
    ]])
    local u8x4_t = mana.ffi.ctype("metatype_arr", "u8x4")
    local A = mana.ffi.metatype(u8x4_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(arr)
        return string.format("u8x4{%d,%d,%d,%d}",
          cval(arr[0]), cval(arr[1]), cval(arr[2]), cval(arr[3]))
      end,
    })

    local buf = mana.ffi.cdata(A)
    buf[0] = 10
    buf[1] = 20
    buf[2] = 30
    buf[3] = 40
    assert_eq(buf[0], 10, "array index sugar buf[0]")
    assert_eq(buf[1], 20, "array index sugar buf[1]")
    assert_eq(buf[2], 30, "array index sugar buf[2]")
    assert_eq(buf[3], 40, "array index sugar buf[3]")
    assert_eq(tostring(buf), "u8x4{10,20,30,40}", "array __tostring")
    io.stderr:write("  [ok] array number indexing sugar arr[i]\n")
  end

  -- 4. Struct with array member: a.len, a.data[i] sugar + methods
  do
    -- Metatype the nested int32_t[4] field type so a.data[i] works.
    local data_ct = mana.ffi.type_of(mana.ffi.struct_index(mana.ffi.cdata(with_array_t), "data"))
    mana.ffi.metatype(data_ct, {
      __index = make_index(),
      __newindex = make_newindex(),
    })

    local Arr = mana.ffi.metatype(with_array_t, {
      __index = make_index({
        sum = function(a)
          local s = 0
          local n = cval(a.len)
          for i = 0, n - 1 do
            s = s + cval(a.data[i])
          end
          return s
        end,
      }),
      __newindex = make_newindex(),
    })

    local a = mana.ffi.cdata(Arr)
    a.len = 4
    assert_eq(a.len, 4, "with_array field sugar a.len")
    a.data[0] = 1
    a.data[1] = 2
    a.data[2] = 3
    a.data[3] = 4
    assert_eq(a.data[0], 1, "with_array nested array sugar a.data[0]")
    assert_eq(a.data[3], 4, "with_array nested array sugar a.data[3]")
    assert_eq(a:sum(), 10, "with_array:sum via metatype")
    io.stderr:write("  [ok] with_array metatype (a.len, a.data[i] sugar, methods)\n")
  end

  -- 5. Vector: number indexing sugar v[i] + __add / __tostring
  do
    local V = mana.ffi.metatype(v4si_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __add = function(a, b)
        local out = mana.ffi.cdata(v4si_t)
        for i = 0, 3 do
          out[i] = cval(a[i]) + cval(b[i])
        end
        return out
      end,
      __tostring = function(v)
        return string.format("v4si(%d,%d,%d,%d)",
          cval(v[0]), cval(v[1]), cval(v[2]), cval(v[3]))
      end,
    })

    local _u = mana.ffi.cdata(V)
    local w = mana.ffi.cdata(V)
    _u[0] = 1; _u[1] = 2; _u[2] = 3; _u[3] = 4
    w[0] = 10; w[1] = 20; w[2] = 30; w[3] = 40
    assert_eq(_u[0], 1, "vector index sugar u[0]")
    assert_eq(_u[3], 4, "vector index sugar u[3]")
    local s = _u + w
    assert_eq(s[0], 11, "vector __add [0]")
    assert_eq(s[3], 44, "vector __add [3]")
    assert_eq(tostring(s), "v4si(11,22,33,44)", "vector __tostring after add")
    io.stderr:write("  [ok] vector number indexing sugar + __add\n")
  end

  -- 6. Scalar C number arithmetic via metatype
  do
    -- Keep the metatable as a local so mixed-type __eq can be invoked
    -- explicitly: standard Lua only dispatches __eq when both operands are
    -- tables or full userdata sharing the same metamethod, so `cdata == number`
    -- never calls __eq (unlike __add/__mul, which try the left operand).
    local num_mt = {
      __add = function(a, b)
        local va = cval(a)
        local vb = type(b) == "number" and b or cval(b)
        local out = mana.ffi.cdata(int32_t)
        mana.ffi.ptr_new_deref(mana.ffi.address_of(out), i32(va + vb))
        return out
      end,
      __mul = function(a, b)
        local va = cval(a)
        local vb = type(b) == "number" and b or cval(b)
        local out = mana.ffi.cdata(int32_t)
        mana.ffi.ptr_new_deref(mana.ffi.address_of(out), i32(va * vb))
        return out
      end,
      __unm = function(a)
        local out = mana.ffi.cdata(int32_t)
        mana.ffi.ptr_new_deref(mana.ffi.address_of(out), i32(-cval(a)))
        return out
      end,
      __eq = function(a, b)
        local vb = type(b) == "number" and b or cval(b)
        return cval(a) == vb
      end,
      __tostring = function(a)
        return tostring(cval(a)) .. "i32"
      end,
    }
    local Num = mana.ffi.metatype(int32_t, num_mt)

    local x = mana.ffi.cdata(Num)
    local y = mana.ffi.cdata(Num)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(x), i32(7))
    mana.ffi.ptr_new_deref(mana.ffi.address_of(y), i32(3))

    local s = x + y
    assert_eq(cval(s), 10, "scalar cdata __add")
    assert_eq(tostring(s), "10i32", "scalar cdata __tostring")

    local m = x * 4
    assert_eq(cval(m), 28, "scalar cdata __mul by number")

    local n = -x
    assert_eq(cval(n), -7, "scalar cdata __unm")

    -- Mixed-type equality: call metatype __eq directly (see comment above).
    assert_true(num_mt.__eq(x, 7), "scalar cdata __eq with number")
    assert_true(x == x, "scalar cdata __eq with self")
    assert_true(not (x == y), "scalar cdata __eq different")
    io.stderr:write("  [ok] scalar C number arithmetic via metatype\n")
  end

  -- 7. Nested struct field sugar (rect.origin.x) + __index function
  do
    -- Nested struct types are distinct CType instances from a top-level
    -- mana.ffi.ctype("struct point2"), so section 1's Point metatype does not
    -- apply to rect.origin. Attach field sugar on the nested type explicitly
    -- (same pattern as with_array.data above).
    local origin_ct = mana.ffi.type_of(mana.ffi.struct_index(mana.ffi.cdata(rect_t), "origin"))
    mana.ffi.metatype(origin_ct, {
      __index = make_index(),
      __newindex = make_newindex(),
    })

    local hits = {}
    local Rect = mana.ffi.metatype(rect_t, {
      __index = function(r, k)
        hits[#hits + 1] = k
        if k == "area" then
          return cval(mana.ffi.struct_index(r, "width")) * cval(mana.ffi.struct_index(r, "height"))
        end
        -- field access
        return mana.ffi.struct_index(r, k)
      end,
      __newindex = make_newindex(),
      __tostring = function(r)
        return string.format("Rect %dx%d",
          cval(mana.ffi.struct_index(r, "width")), cval(mana.ffi.struct_index(r, "height")))
      end,
    })

    local r = mana.ffi.cdata(Rect)
    r.origin.x = 10
    r.origin.y = 20
    r.width = 5
    r.height = 7
    assert_eq(r.origin.x, 10, "nested field sugar r.origin.x")
    assert_eq(r.origin.y, 20, "nested field sugar r.origin.y")
    assert_eq(r.width, 5, "rect field sugar r.width")
    assert_eq(r.height, 7, "rect field sugar r.height")
    assert_eq(r.area, 35, "__index function: area")
    assert_eq(tostring(r), "Rect 5x7", "tostring(Rect)")
    assert_true(#hits >= 1, "__index function was called")
    io.stderr:write("  [ok] nested struct field sugar + __index function\n")
  end

  -- Predicate form (mana.ffi.metakind(function(ct) -> boolean, mt))
  --
  -- Documented behaviour from DOC.md:
  --   * registration order; first matching predicate that defines the
  --     field wins
  --   * exact CType metatable is checked first; missing fields fall through
  --   * raising predicate is treated as non-match
  --   * returns the predicate function
  do
    -- Fresh types so earlier exact metatypes do not interfere with isolation.
    mana.ffi.namespace("metatype_pred")
    mana.ffi.cdef("metatype_pred", [[
      typedef int pred_int;
      typedef float pred_float;
      struct pred_pair { int a; int b; };
      typedef struct pred_pair pred_pair_t;
    ]])

    local pred_int_t   = mana.ffi.ctype("metatype_pred", "pred_int")
    local pred_float_t = mana.ffi.ctype("metatype_pred", "pred_float")
    local pred_pair_t  = mana.ffi.ctype("metatype_pred", "pred_pair_t")

    -- 8a. Return value of the predicate form is the predicate itself.
    do
      local pred = function(ct) return true end
      local ret = mana.ffi.metakind(pred, {
        -- Deliberately empty: only testing return identity here.
        -- A later more-specific predicate will supply real behaviour.
      })
      assert_true(ret == pred, "predicate form returns the predicate function")
      io.stderr:write("  [ok] predicate form returns predicate\n")
    end

    -- 8b. Kind-based predicate scoped to this namespace's integer typedefs.
    -- Uses typeinfo.kind so the test exercises the documented kind-based
    -- pattern, while restricting the match to pred_int_t so later sections
    -- that also use integer types are not shadowed.
    do
      local int_hits = 0
      mana.ffi.metakind(function(ct)
        if ct ~= pred_int_t then return false end
        local info = mana.ffi.static_type_info(ct)
        return info and info.kind == "int"
      end, {
        __tostring = function(cd)
          int_hits = int_hits + 1
          return "INT:" .. tostring(cval(cd))
        end,
      })

      local _i = mana.ffi.cdata(pred_int_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(_i), i32(42))
      assert_eq(tostring(_i), "INT:42", "kind==int predicate __tostring")
      assert_true(int_hits >= 1, "kind==int predicate was invoked")

      -- Float must not match the int predicate; falls through to default.
      local _f = mana.ffi.cdata(pred_float_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(_f), f32(1.5))
      local fs = tostring(_f)
      assert_true(type(fs) == "string" and fs:find("cdata<", 1, true) == 1,
        "float cdata uses default tostring (int predicate does not match)")

      -- A pure kind-based predicate (no ct identity check) for floats in
      -- this namespace only - demonstrates the DOC.md pattern.
      mana.ffi.metakind(function(ct)
        local info = mana.ffi.static_type_info(ct)
        return info and info.kind == "float" and ct == pred_float_t
      end, {
        __tostring = function(cd)
          return "FLOAT:" .. tostring(cval(cd))
        end,
      })
      assert_eq(tostring(_f), "FLOAT:1.5", "kind==float predicate __tostring")
      io.stderr:write("  [ok] kind-based predicate (int / float)\n")
    end

    -- 8c. Exact-type predicate via ct == SomeType.
    do
      local pair_hits = 0
      mana.ffi.metakind(function(ct)
        return ct == pred_pair_t
      end, {
        __index = make_index({
          sum = function(p)
            pair_hits = pair_hits + 1
            return cval(mana.ffi.struct_index(p, "a")) + cval(mana.ffi.struct_index(p, "b"))
          end,
        }),
        __newindex = make_newindex(),
        __tostring = function(p)
          return string.format("pair(%d,%d)",
            cval(mana.ffi.struct_index(p, "a")), cval(mana.ffi.struct_index(p, "b")))
        end,
      })

      local p = mana.ffi.cdata(pred_pair_t)
      p.a = 10
      p.b = 20
      assert_eq(p.a, 10, "exact-predicate pair field sugar a")
      assert_eq(p.b, 20, "exact-predicate pair field sugar b")
      assert_eq(p:sum(), 30, "exact-predicate pair:sum")
      assert_eq(tostring(p), "pair(10,20)", "exact-predicate pair tostring")
      assert_true(pair_hits >= 1, "exact-predicate method was invoked")

      -- A different type is not affected by this predicate's methods.
      local _i = mana.ffi.cdata(pred_int_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(_i), i32(1))
      -- int still gets the kind==int __tostring from 8b, not pair's.
      assert_eq(tostring(_i), "INT:1", "other type not affected by exact predicate")
      io.stderr:write("  [ok] exact-type predicate (ct == T)\n")
    end

    -- 8d. Registration order: first matching predicate that defines the field.
    -- Register a broader predicate first, then a more specific one; the first
    -- one that both matches *and* defines __tostring must win.
    do
      mana.ffi.namespace("metatype_order")
      mana.ffi.cdef("metatype_order", [[
        typedef int order_a;
        typedef int order_b;
      ]])
      local order_a_t = mana.ffi.ctype("metatype_order", "order_a")
      local order_b_t = mana.ffi.ctype("metatype_order", "order_b")

      -- First: matches every int, defines __tostring as "FIRST".
      mana.ffi.metakind(function(ct)
        local info = mana.ffi.static_type_info(ct)
        return info and info.kind == "int"
          and (ct == order_a_t or ct == order_b_t)
      end, {
        __tostring = function(cd) return "FIRST:" .. tostring(cval(cd)) end,
      })

      -- Second: also matches order_a, would say "SECOND" - must NOT win.
      mana.ffi.metakind(function(ct)
        return ct == order_a_t
      end, {
        __tostring = function(cd) return "SECOND:" .. tostring(cval(cd)) end,
      })

      local a = mana.ffi.cdata(order_a_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(a), i32(5))
      assert_eq(tostring(a), "FIRST:5",
        "first matching predicate wins (registration order)")

      local b = mana.ffi.cdata(order_b_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(b), i32(9))
      assert_eq(tostring(b), "FIRST:9",
        "first predicate also covers order_b")
      io.stderr:write("  [ok] registration order: first match wins\n")
    end

    -- 8e. Exact CType metatable takes priority over predicates for fields
    -- it defines; missing fields fall through to predicates.
    do
      mana.ffi.namespace("metatype_priority")
      mana.ffi.cdef("metatype_priority", [[
        struct prio { int x; int y; };
      ]])
      local prio_t = mana.ffi.ctype("metatype_priority", "struct prio")

      -- Predicate: supplies both __tostring and __add for this type.
      mana.ffi.metakind(function(ct) return ct == prio_t end, {
        __tostring = function(p)
          return "PRED:" .. tostring(cval(mana.ffi.struct_index(p, "x")))
        end,
        __add = function(a, b)
          local out = mana.ffi.cdata(prio_t)
          mana.ffi.struct_new_index(out, "x", i32(cval(mana.ffi.struct_index(a, "x")) + cval(mana.ffi.struct_index(b, "x"))))
          mana.ffi.struct_new_index(out, "y", i32(cval(mana.ffi.struct_index(a, "y")) + cval(mana.ffi.struct_index(b, "y"))))
          return out
        end,
      })

      -- Exact metatype: only __tostring (overrides predicate for that field).
      -- Does NOT define __add -> must fall through to the predicate.
      mana.ffi.metatype(prio_t, {
        __index = make_index(),
        __newindex = make_newindex(),
        __tostring = function(p)
          return string.format("EXACT(%d,%d)",
            cval(p.x), cval(p.y))
        end,
      })

      local _u = mana.ffi.cdata(prio_t)
      local v = mana.ffi.cdata(prio_t)
      _u.x = 1; _u.y = 2
      v.x = 3; v.y = 4

      assert_eq(tostring(_u), "EXACT(1,2)", "exact mt __tostring overrides predicate")

      local s = _u + v
      assert_eq(s.x, 4, "predicate __add used when exact mt lacks __add (x)")
      assert_eq(s.y, 6, "predicate __add used when exact mt lacks __add (y)")
      io.stderr:write("  [ok] exact mt priority + fallthrough to predicate\n")
    end

    -- 8f. Raising predicate is treated as non-match.
    do
      mana.ffi.namespace("metatype_raise")
      mana.ffi.cdef("metatype_raise", [[ typedef int raise_int; ]])
      local raise_t = mana.ffi.ctype("metatype_raise", "raise_int")

      local raised = false
      mana.ffi.metakind(function(ct)
        if ct == raise_t then
          raised = true
          error("predicate boom")
        end
        return false
      end, {
        __tostring = function() return "SHOULD_NOT_SEE" end,
      })

      -- A later, well-behaved predicate that matches the same type.
      mana.ffi.metakind(function(ct) return ct == raise_t end, {
        __tostring = function(cd) return "SAFE:" .. tostring(cval(cd)) end,
      })

      local r = mana.ffi.cdata(raise_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(r), i32(7))
      assert_eq(tostring(r), "SAFE:7",
        "raising predicate skipped; next matching predicate used")
      assert_true(raised, "raising predicate was evaluated")
      io.stderr:write("  [ok] raising predicate treated as non-match\n")
    end

    -- 8g. Pointer kind predicate
    do
      mana.ffi.metakind(function(ct)
        local info = mana.ffi.static_type_info(ct)
        return info and info.kind == "pointer"
      end, {
        __tostring = function(cd)
          return "PTR"
        end,
      })

      -- Allocate an int and take its address to get a pointer cdata.
      local storage = mana.ffi.cdata(pred_int_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(storage), i32(99))
      local ptr = mana.ffi.address_of(storage)
      assert_eq(tostring(ptr), "PTR", "pointer-kind predicate __tostring")
      io.stderr:write("  [ok] pointer kind via predicate\n")
    end

    -- 8h. Global predicate (function() return true end) applies to a
    -- brand-new type that has no exact metatype and no more-specific predicate.
    do
      mana.ffi.namespace("metatype_global")
      mana.ffi.cdef("metatype_global", [[ typedef unsigned char global_byte; ]])
      local global_byte_t = mana.ffi.ctype("metatype_global", "global_byte")

      -- Note: a global `return true` predicate was already registered in 8a
      -- with an empty metatable. Register another that defines __len so we
      -- can observe fallthrough for a field no earlier predicate defined.
      mana.ffi.metakind(function() return true end, {
        __len = function(cd)
          local info = mana.ffi.static_type_info(mana.ffi.type_of(cd))
          if info and info.size then return info.size end
          return 0
        end,
      })

      local b = mana.ffi.cdata(global_byte_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(b), i32(255))
      assert_eq(#b, 1, "global predicate __len on new type")
      io.stderr:write("  [ok] global predicate applies to new types\n")
    end

    io.stderr:write("  [ok] predicate form (global, kind, exact, order, priority, pointer)\n")
  end

  -- 9. Metatype __gc (type-level finalizer; see also mana.ffi.gc section)
  do
    mana.ffi.namespace("metatype_gc")
    mana.ffi.cdef("metatype_gc", [[
      struct gc_box { int id; };
      typedef int gc_int;
    ]])
    local box_t = mana.ffi.ctype("metatype_gc", "struct gc_box")
    local gint_t = mana.ffi.ctype("metatype_gc", "gc_int")

    -- 9a. Exact metatype __gc runs when the last reference is gone.
    do
      local hits = 0
      local last_id = nil
      mana.ffi.metatype(box_t, {
        __index = function(obj, k) return mana.ffi.struct_index(obj, k) end,
        __newindex = function(obj, k, v) mana.ffi.struct_new_index(obj, k, box_value(v)) end,
        __gc = function(cd)
          hits = hits + 1
          last_id = cval(mana.ffi.struct_index(cd, "id"))
        end,
      })

      do
        local b = mana.ffi.cdata(box_t)
        b.id = 123
        b = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_true(hits >= 1, "exact metatype __gc ran")
      assert_eq(last_id, 123, "exact metatype __gc received cdata with id")
      io.stderr:write("  [ok] exact metatype __gc\n")
    end

    -- 9b. Predicate metatype __gc for a matching type.
    do
      local hits = 0
      mana.ffi.metakind(function(ct) return ct == gint_t end, {
        __gc = function(cd)
          hits = hits + 1
          assert_true(cd ~= nil, "predicate __gc receives cdata")
        end,
      })

      do
        local x = mana.ffi.cdata(gint_t)
        mana.ffi.ptr_new_deref(mana.ffi.address_of(x), i32(7))
        x = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_true(hits >= 1, "predicate metatype __gc ran")
      io.stderr:write("  [ok] predicate metatype __gc\n")
    end

    -- 9c. Per-object mana.ffi.gc takes precedence over metatype __gc.
    --
    -- mana.ffi.gc only accepts C function / function-pointer CData finalizers (Lua
    -- functions must be turned into C callbacks via mana.ffi.callback first).  The
    -- C finalizer is exercised for association/callability; the assertion is
    -- that the type-level __gc does *not* run when a per-object finalizer is set.
    do
      mana.ffi.namespace("metatype_gc_prio")
      mana.ffi.cdef("metatype_gc_prio", [[ struct gc_prio { int n; }; ]])
      local prio_t = mana.ffi.ctype("metatype_gc_prio", "struct gc_prio")

      local mt_hits = 0
      mana.ffi.metatype(prio_t, {
        __gc = function(cd)
          mt_hits = mt_hits + 1
        end,
      })

      do
        local o = mana.ffi.cdata(prio_t)
        -- Use a real C finalizer (no-op free-like function).  free is only valid
        -- on malloc memory, so use a trampoline callback with a matching
        -- signature void(struct gc_prio) so argument marshalling succeeds.
        local fin_t = mana.ffi.ctype("metatype_gc_prio", "void (*)(struct gc_prio)")
        local cb = mana.ffi.callback(fin_t, function(cd)
          -- Intentionally empty: we only need a live per-object finalizer so
          -- that metatype __gc is skipped.
        end)
        o = mana.ffi.gc(o, cb)
        o = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_eq(mt_hits, 0, "metatype __gc skipped when mana.ffi.gc is set")
      io.stderr:write("  [ok] mana.ffi.gc precedence over metatype __gc\n")
    end

    -- 9d. After clearing exact metatype, __gc no longer runs from the type.
    do
      mana.ffi.namespace("metatype_gc_clear")
      mana.ffi.cdef("metatype_gc_clear", [[ struct gc_clear { int n; }; ]])
      local clear_t = mana.ffi.ctype("metatype_gc_clear", "struct gc_clear")

      local hits = 0
      mana.ffi.metatype(clear_t, {
        __gc = function() hits = hits + 1 end,
      })
      mana.ffi.clear_metatype(clear_t)  -- clear

      do
        local c = mana.ffi.cdata(clear_t)
        c = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_eq(hits, 0, "cleared metatype __gc is not called")
      io.stderr:write("  [ok] cleared exact metatype has no __gc\n")
    end

    io.stderr:write("  [ok] metatype __gc\n")
  end

  io.stderr:write("[ok] mana.ffi.metatype / mana.ffi.metakind / mana.ffi.clear_metatype\n")

  -- cdata arithmetic / __len / bitwise metamethods are not implemented;
  -- indexing and fields go through arr_index/struct_index only.

  -- mana.ffi.metatype / mana.ffi.metakind / mana.ffi.clear_metatype error / rejection cases
  -- (Successful exact / predicate paths live in the allowed suite.)
  do
    -- pointer type rejected by the exact form (use metakind for pointers)
    assert_fails("FfiMetatypeInvalidType", function() mana.ffi.metatype(int32_ptr_t, {}) end)

    -- missing metatable argument (exact form)
    assert_fails("FfiMetatypeMissingArgs", function() mana.ffi.metatype(point2_t) end)

    -- missing metatable argument (predicate form)
    assert_fails("FfiMetakindMissingArgs", function()
      mana.ffi.metakind(function() return true end)
    end)

    -- non-table metatable
    assert_fails("FfiMetatypeMtExpectedTable", function() mana.ffi.metatype(point2_t, "not a table") end)
    assert_fails("FfiMetakindMtExpectedTable", function()
      mana.ffi.metakind(function() return true end, "not a table")
    end)

    -- metatype first argument must be a CType
    assert_fails("FfiMetatypeCtExpectedCType", function() mana.ffi.metatype("struct point", {}) end)
    assert_fails("FfiMetatypeCtExpectedCType", function() mana.ffi.metatype(nil, {}) end)
    assert_fails("FfiMetatypeCtExpectedCType", function() mana.ffi.metatype(42, {}) end)
    assert_fails("FfiMetatypeCtExpectedCType", function() mana.ffi.metatype({}, {}) end)

    -- metakind first argument must be a function
    assert_fails("FfiMetakindExpectedFunction", function() mana.ffi.metakind("struct point", {}) end)
    assert_fails("FfiMetakindExpectedFunction", function() mana.ffi.metakind(point2_t, {}) end)
    assert_fails("FfiMetakindExpectedFunction", function() mana.ffi.metakind(42, {}) end)

    -- clear_metatype
    assert_fails("FfiClearMetatypeMissingArg", function() mana.ffi.clear_metatype() end)
    assert_fails("FfiClearMetatypeExpectedCType", function() mana.ffi.clear_metatype(42) end)
    assert_fails("FfiClearMetatypeExpectedCType", function() mana.ffi.clear_metatype("x") end)

    -- Exact association is mutable: replace and clear succeed (no AlreadySet).
    -- Invalid clear/replace targets are still rejected (e.g. pointer types).
    do
      mana.ffi.namespace("metatype_mutable_err")
      mana.ffi.cdef("metatype_mutable_err", [[ struct mut_err { int x; }; ]])
      local mut_err_t = mana.ffi.ctype("metatype_mutable_err", "struct mut_err")
      mana.ffi.metatype(mut_err_t, { __tostring = function() return "a" end })
      -- replace
      mana.ffi.metatype(mut_err_t, { __tostring = function() return "b" end })
      -- clear
      mana.ffi.clear_metatype(mut_err_t)
      -- set again after clear
      mana.ffi.metatype(mut_err_t, { __tostring = function() return "c" end })
      -- bad second arg after a valid association still rejected
      assert_fails("FfiMetatypeMtExpectedTable", function()
        mana.ffi.metatype(mut_err_t, "not a table")
      end)
    end

    io.stderr:write("[ok] metatype error / rejection cases\n")
  end

  -- clear_metatype / metakind missing / bad args
  do
    assert_fails("FfiClearMetatypeMissingArg", mana.ffi.clear_metatype)
    assert_fails("FfiClearMetatypeExpectedCType", mana.ffi.clear_metatype, 123)
    assert_fails("FfiClearMetatypeExpectedCType", mana.ffi.clear_metatype, {})
    assert_fails("FfiClearMetatypeExpectedCType", mana.ffi.clear_metatype, "int")
    -- metakind on non-ctype
    local ok, err = pcall(mana.ffi.metakind, 42)
    if not ok then
      local s = tostring(err)
      assert_true(contains(s, "Metakind") or contains(s, "CType") or contains(s, "Expected"), "metakind bad arg, got " .. s)
    end
    io.stderr:write("[ok] clear_metatype / metakind extra errors\n")
  end

  -- metatype __tostring and clear then re-set
  do
    local t = mana.ffi.ctype("types", "struct point2")
    mana.ffi.clear_metatype(t)
    mana.ffi.metatype(t, {
      __tostring = function(cd)
        return string.format("point(%s,%s)", tostring(mana.ffi.struct_index(cd, "x")), tostring(mana.ffi.struct_index(cd, "y")))
      end,
    })
    local p = mana.ffi.struct_from_table(t, { x = 3, y = 4 })
    local s = tostring(p)
    assert_true(type(s) == "string" and s:find("point") ~= nil, "metatype __tostring applied: " .. tostring(s))
    mana.ffi.clear_metatype(t)
    io.stderr:write("[ok] metatype __tostring positive\n")
  end
end
