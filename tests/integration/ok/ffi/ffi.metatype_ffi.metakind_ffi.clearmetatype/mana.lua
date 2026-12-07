dofile("../common.lua")

function build:testSuite()
  -- Compose a metatype __index: methods table first, then type-specific index for fields/elements.
  local function make_index(methods)
    methods = methods or {}
    return function(obj, k)
      local m = methods[k]
      local ki = ffi.statictypeinfo(ffi.typeof(obj)).kind
      if m ~= nil then return m end
      if ki == "array" then
        return ffi.arrindex(obj, k)
      elseif ki == "vector" then
        return ffi.vecindex(obj, k)
      elseif ki == "struct" then
        return ffi.structindex(obj, k)
      else
        return ffi.unionindex(obj, k)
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
      local ki = ffi.statictypeinfo(ffi.typeof(obj)).kind
      if ki == "array" then
        ffi.arrnewindex(obj, k, v)
      elseif ki == "vector" then
        ffi.vecnewindex(obj, k, v)
      elseif ki == "struct" then
        ffi.structnewindex(obj, k, v)
      else
        ffi.unionnewindex(obj, k, v)
      end
    end
  end

  -- 1. Struct: field sugar (p.x), methods, __tostring, __eq, __add
  do
    local Point = ffi.metatype(point2_t, {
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
        local out = ffi.cdata(point2_t)
        out.x = cval(a.x) + cval(b.x)
        out.y = cval(a.y) + cval(b.y)
        return out
      end,
    })

    assert_true(Point ~= nil, "metatype returns ctype")
    assert_eq(ffi.staticsizeof(Point), ffi.staticsizeof(point2_t), "sizeof after metatype")

    local p = ffi.cdata(Point)
    p.x = 3
    p.y = 4
    assert_eq(p.x, 3, "struct field sugar p.x write/read")
    assert_eq(p.y, 4, "struct field sugar p.y write/read")
    assert_near(p:length(), 5.0, 1e-9, "Point:length() == 5")
    p:scale(2)
    assert_eq(p.x, 6, "Point:scale(2) x")
    assert_eq(p.y, 8, "Point:scale(2) y")
    assert_eq(tostring(p), "Point(6,8)", "tostring(Point)")

    local p2 = ffi.cdata(Point)
    p2.x = 6
    p2.y = 8
    assert_true(p == p2, "Point __eq equal")
    p2.y = 9
    assert_true(not (p == p2), "Point __eq unequal")

    local p3 = ffi.cdata(Point)
    p3.x = 1
    p3.y = 2
    local s = p3 + p2  -- (1,2) + (6,9)
    assert_eq(s.x, 7, "Point __add x")
    assert_eq(s.y, 11, "Point __add y")

    print("  [ok] struct metatype (p.x sugar, methods, __tostring, __eq, __add)")
  end

  -- Empty metatable still associates; no __index => no field sugar
  do
    local E = ffi.metatype(pad_only_char_t, {})
    assert_true(E ~= nil, "metatype with empty table returns ctype")
    local e = ffi.cdata(E)
    ffi.structnewindex(e, "a", i32(65))
    assert_eq(ffi.structindex(e, "a"), 65, "empty metatable: fields via structindex/set")
    local se = tostring(e)
    assert_true(type(se) == "string" and se:find("cdata<", 1, true) == 1,
      "empty metatable uses default tostring")
    print("  [ok] empty metatable")
  end

  -- 1b. Exact metatype is mutable: replace and clear with nil
  do
    ffi.namespace("metatype_mutable")
    ffi.cdef("metatype_mutable", [[
      struct mut_point { int x; int y; };
    ]])
    local mut_t = ffi.ctype("metatype_mutable", "struct mut_point")

    local function make_index(methods)
      methods = methods or {}
      return function(obj, k)
        local m = methods[k]
        if m ~= nil then return m end
        local ki = ffi.statictypeinfo(ffi.typeof(obj)).kind
        if ki == "array" then
          return ffi.arrindex(obj, k)
        elseif ki == "vector" then
          return ffi.vecindex(obj, k)
        elseif ki == "struct" then
          return ffi.structindex(obj, k)
        else
          return ffi.unionindex(obj, k)
        end
      end
    end
    local function make_newindex()
      return function(obj, k, v)
        v = box_value(v)
        local ki = ffi.statictypeinfo(ffi.typeof(obj)).kind
        if ki == "array" then
          ffi.arrnewindex(obj, k, v)
        elseif ki == "vector" then
          ffi.vecnewindex(obj, k, v)
        elseif ki == "struct" then
          ffi.structnewindex(obj, k, v)
        else
          ffi.unionnewindex(obj, k, v)
        end
      end
    end

    ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V1(%d,%d)", cval(p.x), cval(p.y))
      end,
    })

    local p = ffi.cdata(mut_t)
    p.x = 1
    p.y = 2
    assert_eq(tostring(p), "V1(1,2)", "mutable metatype initial tostring")

    -- Replace
    ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V2(%d,%d)", cval(p.x), cval(p.y))
      end,
    })
    assert_eq(tostring(p), "V2(1,2)", "mutable metatype replace updates existing cdata")

    -- Clear: fall back to default tostring
    ffi.clearmetatype(mut_t)
    local cleared = tostring(p)
    assert_true(type(cleared) == "string" and cleared:find("cdata<", 1, true) == 1,
      "mutable metatype clear restores default tostring")

    -- Set again after clear
    ffi.metatype(mut_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(p)
        return string.format("V3(%d,%d)", cval(p.x), cval(p.y))
      end,
    })
    assert_eq(tostring(p), "V3(1,2)", "mutable metatype set after clear")
    print("  [ok] exact metatype mutable (replace and clear)")
  end

  -- 2. Union: field sugar (u.i / u.f) + methods
  do
    local U = ffi.metatype(i32f32_t, {
      __index = make_index({
        as_int = function(u) return cval(u.i) end,
        as_float = function(u) return cval(u.f) end,
      }),
      __newindex = make_newindex(),
      __tostring = function(u)
        return string.format("i32f32{i=%d}", cval(u.i))
      end,
    })

    local _u = ffi.cdata(U)
    _u.i = 0x3f800000
    assert_eq(_u.i, 0x3f800000, "union field sugar u.i")
    assert_eq(_u:as_int(), 0x3f800000, "union metatype as_int")
    assert_near(_u:as_float(), 1.0, 1e-6, "union metatype as_float")
    assert_near(_u.f, 1.0, 1e-6, "union field sugar u.f")
    assert_eq(tostring(_u), "i32f32{i=" .. tostring(0x3f800000) .. "}", "union metatype tostring")
    print("  [ok] union metatype (u.i / u.f sugar, methods)")
  end

  -- 3. Array: number indexing sugar arr[i]
  do
    ffi.namespace("metatype_arr")
    ffi.cdef("metatype_arr", [[
      typedef unsigned char uint8_t;
      typedef uint8_t u8x4[4];
    ]])
    local u8x4_t = ffi.ctype("metatype_arr", "u8x4")
    local A = ffi.metatype(u8x4_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __tostring = function(arr)
        return string.format("u8x4{%d,%d,%d,%d}",
          cval(arr[0]), cval(arr[1]), cval(arr[2]), cval(arr[3]))
      end,
    })

    local buf = ffi.cdata(A)
    buf[0] = 10
    buf[1] = 20
    buf[2] = 30
    buf[3] = 40
    assert_eq(buf[0], 10, "array index sugar buf[0]")
    assert_eq(buf[1], 20, "array index sugar buf[1]")
    assert_eq(buf[2], 30, "array index sugar buf[2]")
    assert_eq(buf[3], 40, "array index sugar buf[3]")
    assert_eq(tostring(buf), "u8x4{10,20,30,40}", "array __tostring")
    print("  [ok] array number indexing sugar arr[i]")
  end

  -- 4. Struct with array member: a.len, a.data[i] sugar + methods
  do
    -- Metatype the nested int32_t[4] field type so a.data[i] works.
    local data_ct = ffi.typeof(ffi.structindex(ffi.cdata(with_array_t), "data"))
    ffi.metatype(data_ct, {
      __index = make_index(),
      __newindex = make_newindex(),
    })

    local Arr = ffi.metatype(with_array_t, {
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

    local a = ffi.cdata(Arr)
    a.len = 4
    assert_eq(a.len, 4, "with_array field sugar a.len")
    a.data[0] = 1
    a.data[1] = 2
    a.data[2] = 3
    a.data[3] = 4
    assert_eq(a.data[0], 1, "with_array nested array sugar a.data[0]")
    assert_eq(a.data[3], 4, "with_array nested array sugar a.data[3]")
    assert_eq(a:sum(), 10, "with_array:sum via metatype")
    print("  [ok] with_array metatype (a.len, a.data[i] sugar, methods)")
  end

  -- 5. Vector: number indexing sugar v[i] + __add / __tostring
  do
    local V = ffi.metatype(v4si_t, {
      __index = make_index(),
      __newindex = make_newindex(),
      __add = function(a, b)
        local out = ffi.cdata(v4si_t)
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

    local _u = ffi.cdata(V)
    local w = ffi.cdata(V)
    _u[0] = 1; _u[1] = 2; _u[2] = 3; _u[3] = 4
    w[0] = 10; w[1] = 20; w[2] = 30; w[3] = 40
    assert_eq(_u[0], 1, "vector index sugar u[0]")
    assert_eq(_u[3], 4, "vector index sugar u[3]")
    local s = _u + w
    assert_eq(s[0], 11, "vector __add [0]")
    assert_eq(s[3], 44, "vector __add [3]")
    assert_eq(tostring(s), "v4si(11,22,33,44)", "vector __tostring after add")
    print("  [ok] vector number indexing sugar + __add")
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
        local out = ffi.cdata(int32_t)
        ffi.ptrnewderef(ffi.addressof(out), i32(va + vb))
        return out
      end,
      __mul = function(a, b)
        local va = cval(a)
        local vb = type(b) == "number" and b or cval(b)
        local out = ffi.cdata(int32_t)
        ffi.ptrnewderef(ffi.addressof(out), i32(va * vb))
        return out
      end,
      __unm = function(a)
        local out = ffi.cdata(int32_t)
        ffi.ptrnewderef(ffi.addressof(out), i32(-cval(a)))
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
    local Num = ffi.metatype(int32_t, num_mt)

    local x = ffi.cdata(Num)
    local y = ffi.cdata(Num)
    ffi.ptrnewderef(ffi.addressof(x), i32(7))
    ffi.ptrnewderef(ffi.addressof(y), i32(3))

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
    print("  [ok] scalar C number arithmetic via metatype")
  end

  -- 7. Nested struct field sugar (rect.origin.x) + __index function
  do
    -- Nested struct types are distinct CType instances from a top-level
    -- ffi.ctype("struct point2"), so section 1's Point metatype does not
    -- apply to rect.origin. Attach field sugar on the nested type explicitly
    -- (same pattern as with_array.data above).
    local origin_ct = ffi.typeof(ffi.structindex(ffi.cdata(rect_t), "origin"))
    ffi.metatype(origin_ct, {
      __index = make_index(),
      __newindex = make_newindex(),
    })

    local hits = {}
    local Rect = ffi.metatype(rect_t, {
      __index = function(r, k)
        hits[#hits + 1] = k
        if k == "area" then
          return cval(ffi.structindex(r, "width")) * cval(ffi.structindex(r, "height"))
        end
        -- field access
        return ffi.structindex(r, k)
      end,
      __newindex = make_newindex(),
      __tostring = function(r)
        return string.format("Rect %dx%d",
          cval(ffi.structindex(r, "width")), cval(ffi.structindex(r, "height")))
      end,
    })

    local r = ffi.cdata(Rect)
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
    print("  [ok] nested struct field sugar + __index function")
  end

  -- Predicate form (ffi.metakind(function(ct) -> boolean, mt))
  --
  -- Documented behaviour from DOC.md:
  --   * registration order; first matching predicate that defines the
  --     field wins
  --   * exact CType metatable is checked first; missing fields fall through
  --   * raising predicate is treated as non-match
  --   * returns the predicate function
  do
    -- Fresh types so earlier exact metatypes do not interfere with isolation.
    ffi.namespace("metatype_pred")
    ffi.cdef("metatype_pred", [[
      typedef int pred_int;
      typedef float pred_float;
      struct pred_pair { int a; int b; };
      typedef struct pred_pair pred_pair_t;
    ]])

    local pred_int_t   = ffi.ctype("metatype_pred", "pred_int")
    local pred_float_t = ffi.ctype("metatype_pred", "pred_float")
    local pred_pair_t  = ffi.ctype("metatype_pred", "pred_pair_t")

    -- 8a. Return value of the predicate form is the predicate itself.
    do
      local pred = function(ct) return true end
      local ret = ffi.metakind(pred, {
        -- Deliberately empty: only testing return identity here.
        -- A later more-specific predicate will supply real behaviour.
      })
      assert_true(ret == pred, "predicate form returns the predicate function")
      print("  [ok] predicate form returns predicate")
    end

    -- 8b. Kind-based predicate scoped to this namespace's integer typedefs.
    -- Uses typeinfo.kind so the test exercises the documented kind-based
    -- pattern, while restricting the match to pred_int_t so later sections
    -- that also use integer types are not shadowed.
    do
      local int_hits = 0
      ffi.metakind(function(ct)
        if ct ~= pred_int_t then return false end
        local info = ffi.statictypeinfo(ct)
        return info and info.kind == "int"
      end, {
        __tostring = function(cd)
          int_hits = int_hits + 1
          return "INT:" .. tostring(cval(cd))
        end,
      })

      local _i = ffi.cdata(pred_int_t)
      ffi.ptrnewderef(ffi.addressof(_i), i32(42))
      assert_eq(tostring(_i), "INT:42", "kind==int predicate __tostring")
      assert_true(int_hits >= 1, "kind==int predicate was invoked")

      -- Float must not match the int predicate; falls through to default.
      local _f = ffi.cdata(pred_float_t)
      ffi.ptrnewderef(ffi.addressof(_f), f32(1.5))
      local fs = tostring(_f)
      assert_true(type(fs) == "string" and fs:find("cdata<", 1, true) == 1,
        "float cdata uses default tostring (int predicate does not match)")

      -- A pure kind-based predicate (no ct identity check) for floats in
      -- this namespace only - demonstrates the DOC.md pattern.
      ffi.metakind(function(ct)
        local info = ffi.statictypeinfo(ct)
        return info and info.kind == "float" and ct == pred_float_t
      end, {
        __tostring = function(cd)
          return "FLOAT:" .. tostring(cval(cd))
        end,
      })
      assert_eq(tostring(_f), "FLOAT:1.5", "kind==float predicate __tostring")
      print("  [ok] kind-based predicate (int / float)")
    end

    -- 8c. Exact-type predicate via ct == SomeType.
    do
      local pair_hits = 0
      ffi.metakind(function(ct)
        return ct == pred_pair_t
      end, {
        __index = make_index({
          sum = function(p)
            pair_hits = pair_hits + 1
            return cval(ffi.structindex(p, "a")) + cval(ffi.structindex(p, "b"))
          end,
        }),
        __newindex = make_newindex(),
        __tostring = function(p)
          return string.format("pair(%d,%d)",
            cval(ffi.structindex(p, "a")), cval(ffi.structindex(p, "b")))
        end,
      })

      local p = ffi.cdata(pred_pair_t)
      p.a = 10
      p.b = 20
      assert_eq(p.a, 10, "exact-predicate pair field sugar a")
      assert_eq(p.b, 20, "exact-predicate pair field sugar b")
      assert_eq(p:sum(), 30, "exact-predicate pair:sum")
      assert_eq(tostring(p), "pair(10,20)", "exact-predicate pair tostring")
      assert_true(pair_hits >= 1, "exact-predicate method was invoked")

      -- A different type is not affected by this predicate's methods.
      local _i = ffi.cdata(pred_int_t)
      ffi.ptrnewderef(ffi.addressof(_i), i32(1))
      -- int still gets the kind==int __tostring from 8b, not pair's.
      assert_eq(tostring(_i), "INT:1", "other type not affected by exact predicate")
      print("  [ok] exact-type predicate (ct == T)")
    end

    -- 8d. Registration order: first matching predicate that defines the field.
    -- Register a broader predicate first, then a more specific one; the first
    -- one that both matches *and* defines __tostring must win.
    do
      ffi.namespace("metatype_order")
      ffi.cdef("metatype_order", [[
        typedef int order_a;
        typedef int order_b;
      ]])
      local order_a_t = ffi.ctype("metatype_order", "order_a")
      local order_b_t = ffi.ctype("metatype_order", "order_b")

      -- First: matches every int, defines __tostring as "FIRST".
      ffi.metakind(function(ct)
        local info = ffi.statictypeinfo(ct)
        return info and info.kind == "int"
          and (ct == order_a_t or ct == order_b_t)
      end, {
        __tostring = function(cd) return "FIRST:" .. tostring(cval(cd)) end,
      })

      -- Second: also matches order_a, would say "SECOND" - must NOT win.
      ffi.metakind(function(ct)
        return ct == order_a_t
      end, {
        __tostring = function(cd) return "SECOND:" .. tostring(cval(cd)) end,
      })

      local a = ffi.cdata(order_a_t)
      ffi.ptrnewderef(ffi.addressof(a), i32(5))
      assert_eq(tostring(a), "FIRST:5",
        "first matching predicate wins (registration order)")

      local b = ffi.cdata(order_b_t)
      ffi.ptrnewderef(ffi.addressof(b), i32(9))
      assert_eq(tostring(b), "FIRST:9",
        "first predicate also covers order_b")
      print("  [ok] registration order: first match wins")
    end

    -- 8e. Exact CType metatable takes priority over predicates for fields
    -- it defines; missing fields fall through to predicates.
    do
      ffi.namespace("metatype_priority")
      ffi.cdef("metatype_priority", [[
        struct prio { int x; int y; };
      ]])
      local prio_t = ffi.ctype("metatype_priority", "struct prio")

      -- Predicate: supplies both __tostring and __add for this type.
      ffi.metakind(function(ct) return ct == prio_t end, {
        __tostring = function(p)
          return "PRED:" .. tostring(cval(ffi.structindex(p, "x")))
        end,
        __add = function(a, b)
          local out = ffi.cdata(prio_t)
          ffi.structnewindex(out, "x", i32(cval(ffi.structindex(a, "x")) + cval(ffi.structindex(b, "x"))))
          ffi.structnewindex(out, "y", i32(cval(ffi.structindex(a, "y")) + cval(ffi.structindex(b, "y"))))
          return out
        end,
      })

      -- Exact metatype: only __tostring (overrides predicate for that field).
      -- Does NOT define __add -> must fall through to the predicate.
      ffi.metatype(prio_t, {
        __index = make_index(),
        __newindex = make_newindex(),
        __tostring = function(p)
          return string.format("EXACT(%d,%d)",
            cval(p.x), cval(p.y))
        end,
      })

      local _u = ffi.cdata(prio_t)
      local v = ffi.cdata(prio_t)
      _u.x = 1; _u.y = 2
      v.x = 3; v.y = 4

      assert_eq(tostring(_u), "EXACT(1,2)", "exact mt __tostring overrides predicate")

      local s = _u + v
      assert_eq(s.x, 4, "predicate __add used when exact mt lacks __add (x)")
      assert_eq(s.y, 6, "predicate __add used when exact mt lacks __add (y)")
      print("  [ok] exact mt priority + fallthrough to predicate")
    end

    -- 8f. Raising predicate is treated as non-match.
    do
      ffi.namespace("metatype_raise")
      ffi.cdef("metatype_raise", [[ typedef int raise_int; ]])
      local raise_t = ffi.ctype("metatype_raise", "raise_int")

      local raised = false
      ffi.metakind(function(ct)
        if ct == raise_t then
          raised = true
          error("predicate boom")
        end
        return false
      end, {
        __tostring = function() return "SHOULD_NOT_SEE" end,
      })

      -- A later, well-behaved predicate that matches the same type.
      ffi.metakind(function(ct) return ct == raise_t end, {
        __tostring = function(cd) return "SAFE:" .. tostring(cval(cd)) end,
      })

      local r = ffi.cdata(raise_t)
      ffi.ptrnewderef(ffi.addressof(r), i32(7))
      assert_eq(tostring(r), "SAFE:7",
        "raising predicate skipped; next matching predicate used")
      assert_true(raised, "raising predicate was evaluated")
      print("  [ok] raising predicate treated as non-match")
    end

    -- 8g. Pointer kind predicate (exact form rejection is covered in the
    -- pcallable suite; here we only exercise the successful predicate path).
    do
      ffi.metakind(function(ct)
        local info = ffi.statictypeinfo(ct)
        return info and info.kind == "pointer"
      end, {
        __tostring = function(cd)
          return "PTR"
        end,
      })

      -- Allocate an int and take its address to get a pointer cdata.
      local storage = ffi.cdata(pred_int_t)
      ffi.ptrnewderef(ffi.addressof(storage), i32(99))
      local ptr = ffi.addressof(storage)
      assert_eq(tostring(ptr), "PTR", "pointer-kind predicate __tostring")
      print("  [ok] pointer kind via predicate")
    end

    -- 8h. Global predicate (function() return true end) applies to a
    -- brand-new type that has no exact metatype and no more-specific predicate.
    do
      ffi.namespace("metatype_global")
      ffi.cdef("metatype_global", [[ typedef unsigned char global_byte; ]])
      local global_byte_t = ffi.ctype("metatype_global", "global_byte")

      -- Note: a global `return true` predicate was already registered in 8a
      -- with an empty metatable. Register another that defines __len so we
      -- can observe fallthrough for a field no earlier predicate defined.
      ffi.metakind(function() return true end, {
        __len = function(cd)
          local info = ffi.statictypeinfo(ffi.typeof(cd))
          if info and info.size then return info.size end
          return 0
        end,
      })

      local b = ffi.cdata(global_byte_t)
      ffi.ptrnewderef(ffi.addressof(b), i32(255))
      assert_eq(#b, 1, "global predicate __len on new type")
      print("  [ok] global predicate applies to new types")
    end

    print("  [ok] predicate form (global, kind, exact, order, priority, pointer)")
  end

  -- 9. Metatype __gc (type-level finalizer; see also ffi.gc section)
  do
    ffi.namespace("metatype_gc")
    ffi.cdef("metatype_gc", [[
      struct gc_box { int id; };
      typedef int gc_int;
    ]])
    local box_t = ffi.ctype("metatype_gc", "struct gc_box")
    local gint_t = ffi.ctype("metatype_gc", "gc_int")

    -- 9a. Exact metatype __gc runs when the last reference is gone.
    do
      local hits = 0
      local last_id = nil
      ffi.metatype(box_t, {
        __index = function(obj, k) return ffi.structindex(obj, k) end,
        __newindex = function(obj, k, v) ffi.structnewindex(obj, k, box_value(v)) end,
        __gc = function(cd)
          hits = hits + 1
          last_id = cval(ffi.structindex(cd, "id"))
        end,
      })

      do
        local b = ffi.cdata(box_t)
        b.id = 123
        b = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_true(hits >= 1, "exact metatype __gc ran")
      assert_eq(last_id, 123, "exact metatype __gc received cdata with id")
      print("  [ok] exact metatype __gc")
    end

    -- 9b. Predicate metatype __gc for a matching type.
    do
      local hits = 0
      ffi.metakind(function(ct) return ct == gint_t end, {
        __gc = function(cd)
          hits = hits + 1
          assert_true(cd ~= nil, "predicate __gc receives cdata")
        end,
      })

      do
        local x = ffi.cdata(gint_t)
        ffi.ptrnewderef(ffi.addressof(x), i32(7))
        x = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_true(hits >= 1, "predicate metatype __gc ran")
      print("  [ok] predicate metatype __gc")
    end

    -- 9c. Per-object ffi.gc takes precedence over metatype __gc.
    --
    -- ffi.gc only accepts C function / function-pointer CData finalizers (Lua
    -- functions must be turned into C callbacks via ffi.callback first).  The
    -- C finalizer is exercised for association/callability; the assertion is
    -- that the type-level __gc does *not* run when a per-object finalizer is set.
    do
      ffi.namespace("metatype_gc_prio")
      ffi.cdef("metatype_gc_prio", [[ struct gc_prio { int n; }; ]])
      local prio_t = ffi.ctype("metatype_gc_prio", "struct gc_prio")

      local mt_hits = 0
      ffi.metatype(prio_t, {
        __gc = function(cd)
          mt_hits = mt_hits + 1
        end,
      })

      do
        local o = ffi.cdata(prio_t)
        -- Use a real C finalizer (no-op free-like function).  free is only valid
        -- on malloc memory, so use a trampoline callback with a matching
        -- signature void(struct gc_prio) so argument marshalling succeeds.
        local fin_t = ffi.ctype("metatype_gc_prio", "void (*)(struct gc_prio)")
        local cb = ffi.callback(fin_t, function(cd)
          -- Intentionally empty: we only need a live per-object finalizer so
          -- that metatype __gc is skipped.
        end)
        o = ffi.gc(o, cb)
        o = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_eq(mt_hits, 0, "metatype __gc skipped when ffi.gc is set")
      print("  [ok] ffi.gc precedence over metatype __gc")
    end

    -- 9d. After clearing exact metatype, __gc no longer runs from the type.
    do
      ffi.namespace("metatype_gc_clear")
      ffi.cdef("metatype_gc_clear", [[ struct gc_clear { int n; }; ]])
      local clear_t = ffi.ctype("metatype_gc_clear", "struct gc_clear")

      local hits = 0
      ffi.metatype(clear_t, {
        __gc = function() hits = hits + 1 end,
      })
      ffi.clearmetatype(clear_t)  -- clear

      do
        local c = ffi.cdata(clear_t)
        c = nil
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert_eq(hits, 0, "cleared metatype __gc is not called")
      print("  [ok] cleared exact metatype has no __gc")
    end

    print("  [ok] metatype __gc")
  end

  print("[ok] ffi.metatype / ffi.metakind / ffi.clearmetatype")
end
