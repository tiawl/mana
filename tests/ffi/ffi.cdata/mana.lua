dofile("../common.lua")

-- mana.ffi.cdata(ct [, nelem]) allocates zero-filled storage.
--   - Fixed types: no second argument (initialisers are rejected).
--   - Incomplete array T[] and VLS (flexible-array struct): second argument is
--     the non-negative element count.
-- Initialisation from Lua values uses the dedicated helpers:
--   struct_from_table / union_from_table / arr_from_table / vec_from_table
--   int_cast / float_cast / string / arr_new_index / struct_new_index / ...

function build:testSuite()
  local int4_t = mana.ffi.ctype("types", "int32_t[4]")
  local uint8_8_t = mana.ffi.ctype("types", "uint8_t[8]")
  local char16_t = mana.ffi.ctype("libc", "char[16]")
  local char4_t = mana.ffi.ctype("libc", "char[4]")
  local point2_2_t = mana.ffi.ctype("types", "struct point2[2]")

  -- 1. Pure allocation: zero-filled, no initializer
  do
    local z = mana.ffi.cdata(int32_t)
    assert_eq(mana.ffi.number_from_int(z), 0, "cdata(scalar) zero-initialized")

    local zarr = mana.ffi.cdata(int4_t)
    for i = 0, 3 do
      assert_eq(mana.ffi.arr_index(zarr, i), 0, "cdata(array) zero-init[" .. i .. "]")
    end

    local one_t = mana.ffi.ctype("types", "int32_t[1]")
    local one = mana.ffi.cdata(one_t)
    assert_eq(mana.ffi.arr_index(one, 0), 0, "cdata(T[1]) zeroed")
    mana.ffi.arr_new_index(one, 0, i32(123))
    assert_eq(mana.ffi.arr_index(one, 0), 123, "cdata(T[1]) writable via arr_new_index")

    local big_t = mana.ffi.ctype("types", "uint8_t[256]")
    local big = mana.ffi.cdata(big_t)
    for i = 0, 255 do mana.ffi.arr_new_index(big, i, u8(i % 256)) end
    assert_eq(mana.ffi.arr_index(big, 0), 0, "cdata large array[0]")
    assert_eq(mana.ffi.arr_index(big, 255), 255, "cdata large array[255]")

    local st = mana.ffi.cdata(point2_t)
    assert_eq(mana.ffi.struct_index(st, "x"), 0, "cdata(struct) .x zeroed")
    assert_eq(mana.ffi.struct_index(st, "y"), 0, "cdata(struct) .y zeroed")

    local un = mana.ffi.cdata(i32f32_t)
    assert_eq(mana.ffi.union_index(un, "i"), 0, "cdata(union) zeroed")

    io.stderr:write("[ok] mana.ffi.cdata pure allocation / zero-fill\n")
  end

  -- 2. Initialisers on fixed types are rejected
  do
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int32_t, 42)
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, point2_t, { x = 1, y = 2 })
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int4_t, { 1, 2, 3, 4 })
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, i32f32_t, { i = 1 })
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int32_t, 1, 2) -- more than one extra
    io.stderr:write("[ok] mana.ffi.cdata rejects initialisers on fixed types\n")
  end

  -- 3. Scalars: box with int_cast / float_cast (not cdata+init)
  do
    local si = i32(42)
    assert_eq(mana.ffi.number_from_int(si), 42, "int_cast scalar int")

    local neg = i32(-7)
    assert_eq(mana.ffi.number_from_int(neg), -7, "int_cast negative int")

    local _f = f32(3.5)
    assert_near(mana.ffi.number_from_float(_f), 3.5, 1e-6, "float_cast scalar float")

    local e = mana.ffi.enum_from_int(color_t, i32(4)) -- COLOR_BLUE
    assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(e)), 4, "int_cast enum")
    io.stderr:write("[ok] scalar / enum via int_cast / float_cast\n")
  end

  -- 4. Structs via struct_from_table
  do
    local p = mana.ffi.struct_from_table(point2_t, { x = 10, y = -20 })
    assert_eq(mana.ffi.struct_index(p, "x"), 10, "struct_from_table named x")
    assert_eq(mana.ffi.struct_index(p, "y"), -20, "struct_from_table named y")

    local partial = mana.ffi.struct_from_table(point2_t, { x = 99 })
    assert_eq(mana.ffi.struct_index(partial, "x"), 99, "struct_from_table partial x")
    assert_eq(mana.ffi.struct_index(partial, "y"), 0, "struct_from_table partial y stays 0")

    local ignore = mana.ffi.struct_from_table(point2_t, { x = 1, y = 2, z = 999, junk = true })
    assert_eq(mana.ffi.struct_index(ignore, "x"), 1, "struct_from_table ignores unknown keys (x)")
    assert_eq(mana.ffi.struct_index(ignore, "y"), 2, "struct_from_table ignores unknown keys (y)")

    -- positional (1-based and 0-based)
    local p1 = mana.ffi.struct_from_table(point2_t, { 11, 22 })
    assert_eq(mana.ffi.struct_index(p1, "x"), 11, "struct_from_table 1-based [1] -> x")
    assert_eq(mana.ffi.struct_index(p1, "y"), 22, "struct_from_table 1-based [2] -> y")

    local p0 = mana.ffi.struct_from_table(point2_t, { [0] = 33, [1] = 44 })
    assert_eq(mana.ffi.struct_index(p0, "x"), 33, "struct_from_table 0-based [0] -> x")
    assert_eq(mana.ffi.struct_index(p0, "y"), 44, "struct_from_table 0-based [1] -> y")

    local p_stop = mana.ffi.struct_from_table(point2_t, { 55 })
    assert_eq(mana.ffi.struct_index(p_stop, "x"), 55, "struct_from_table positional stops at nil (x)")
    assert_eq(mana.ffi.struct_index(p_stop, "y"), 0, "struct_from_table positional stops at nil (y=0)")

    local empty = mana.ffi.struct_from_table(point2_t, {})
    assert_eq(mana.ffi.struct_index(empty, "x"), 0, "struct_from_table {} x zero")
    assert_eq(mana.ffi.struct_index(empty, "y"), 0, "struct_from_table {} y zero")
    io.stderr:write("[ok] struct_from_table\n")
  end

  -- 5. Nested structs
  do
    local r = mana.ffi.struct_from_table(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "y"), 2, "nested origin.y")
    assert_eq(mana.ffi.struct_index(r, "width"), 30, "nested width")
    assert_eq(mana.ffi.struct_index(r, "height"), 40, "nested height")

    local n = mana.ffi.struct_from_table(nested_t, {
      r = { origin = { x = 5, y = 6 }, width = 7, height = 8 },
      tag = 99,
    })
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(n, "r"), "origin"), "x"), 5, "deep nested origin.x")
    assert_eq(mana.ffi.struct_index(n, "tag"), 99, "deep nested tag")
    io.stderr:write("[ok] nested struct_from_table\n")
  end

  -- 6. Arrays via arr_from_table / arr_new_index
  do
    local a1 = mana.ffi.arr_from_table(int4_t, { 10, 20, 30, 40 })
    assert_eq(mana.ffi.arr_index(a1, 0), 10, "arr_from_table 1-based [0]")
    assert_eq(mana.ffi.arr_index(a1, 3), 40, "arr_from_table 1-based [3]")

    local a0 = mana.ffi.arr_from_table(int4_t, { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
    assert_eq(mana.ffi.arr_index(a0, 0), 1, "arr_from_table 0-based [0]")
    assert_eq(mana.ffi.arr_index(a0, 3), 4, "arr_from_table 0-based [3]")

    -- Partial: remaining stay zero
    local part = mana.ffi.arr_from_table(int4_t, { 1, 2 })
    assert_eq(mana.ffi.arr_index(part, 0), 1, "arr_from_table partial[0]")
    assert_eq(mana.ffi.arr_index(part, 1), 2, "arr_from_table partial[1]")
    assert_eq(mana.ffi.arr_index(part, 2), 0, "arr_from_table partial[2] zero")
    assert_eq(mana.ffi.arr_index(part, 3), 0, "arr_from_table partial[3] zero")

    local empty = mana.ffi.arr_from_table(int4_t, {})
    assert_eq(mana.ffi.arr_index(empty, 0), 0, "arr_from_table {} stays zero")

    -- Scalar fill via arr_new_index loop (no more cdata(ct, scalar) repeat)
    local a = mana.ffi.cdata(int4_t)
    for i = 0, 3 do mana.ffi.arr_new_index(a, i, i32(7)) end
    assert_eq(mana.ffi.arr_index(a, 0), 7, "arr_new_index fill[0]")
    assert_eq(mana.ffi.arr_index(a, 3), 7, "arr_new_index fill[3]")
    io.stderr:write("[ok] arr_from_table / arr_new_index\n")
  end

  -- 7. Array of structs
  do
    local arr = mana.ffi.arr_from_table(point2_2_t, { { x = 1, y = 2 }, { x = 3, y = 4 } })
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "x"), 1, "array-of-struct[0].x")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "y"), 2, "array-of-struct[0].y")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "x"), 3, "array-of-struct[1].x")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "y"), 4, "array-of-struct[1].y")
    io.stderr:write("[ok] arr_from_table of structs\n")
  end

  -- 8. Char / byte arrays: allocate then fill (no string init on cdata)
  do
    local function fill_bytes(arr, n, s)
      local lim = math.min(#s, n)
      for i = 1, lim do
        mana.ffi.arr_new_index(arr, i - 1, ch(string.byte(s, i)))
      end
      if lim < n then mana.ffi.arr_new_index(arr, lim, i32(0)) end
      return arr
    end

    local s = fill_bytes(mana.ffi.cdata(char16_t), 16, "hello")
    assert_eq(mana.ffi.string_from_arr(s), "hello", "char[] filled from string")

    local short = fill_bytes(mana.ffi.cdata(char4_t), 4, "ab")
    assert_eq(mana.ffi.string_from_arr(short), "ab", "char[4] short string")

    local trunc = fill_bytes(mana.ffi.cdata(char4_t), 4, "abcdef")
    assert_eq(mana.ffi.arr_index(trunc, 0), string.byte("a"), "char[4] trunc[0]")
    assert_eq(mana.ffi.arr_index(trunc, 3), string.byte("d"), "char[4] trunc[3]")

    local b = mana.ffi.arr_from_table(uint8_8_t, { 0, 1, 2, 255, 128, 0, 0, 0 })
    assert_eq(mana.ffi.arr_index(b, 0), 0, "uint8 table[0]")
    assert_eq(mana.ffi.arr_index(b, 3), 255, "uint8 table[3]")
    assert_eq(mana.ffi.arr_index(b, 4), 128, "uint8 table[4]")
    io.stderr:write("[ok] char/byte arrays via arr_new_index / arr_from_table\n")
  end

  -- 9. Unions via union_from_table
  do
    local un = mana.ffi.union_from_table(i32f32_t, { i = 123 })
    assert_eq(mana.ffi.union_index(un, "i"), 123, "union_from_table named i")

    local uf = mana.ffi.union_from_table(i32f32_t, { f = 1.0 })
    assert_near(mana.ffi.union_index(uf, "f"), 1.0, 1e-6, "union_from_table named f")

    -- scalar into first field: allocate + write through address_of
    local _u = mana.ffi.cdata(i32f32_t)
    mana.ffi.union_new_index(_u, "i", i32(0x3F800000))
    assert_eq(mana.ffi.union_index(_u, "i"), 0x3F800000, "union first-field write via ptr_new_deref")
    io.stderr:write("[ok] union_from_table / union first-field write\n")
  end

  -- 10. Struct containing fixed array member
  do
    local w = mana.ffi.struct_from_table(with_array_t, { len = 4, data = { 10, 20, 30, 40 } })
    assert_eq(mana.ffi.struct_index(w, "len"), 4, "with_array.len")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 0), 10, "with_array.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 3), 40, "with_array.data[3]")

    local w2 = mana.ffi.struct_from_table(with_array_t, { len = 2, data = { 5 } })
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 0), 5, "with_array.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 1), 5, "with_array.data[1] (single-element repeat)")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 2), 5, "with_array.data[2] (single-element repeat)")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 3), 5, "with_array.data[3] (single-element repeat)")
    io.stderr:write("[ok] struct_from_table with array member\n")
  end

  -- 11. Runtime-sized fixed array ctype (string form "T[n]")
  do
    local n = 4
    local dyn_t = mana.ffi.ctype("types", "int32_t[" .. tostring(n) .. "]")
    local a = mana.ffi.arr_from_table(dyn_t, { 1, 2, 3, 4 })
    assert_eq(mana.ffi.arr_index(a, 0), 1, "runtime int[n][0]")
    assert_eq(mana.ffi.arr_index(a, 3), 4, "runtime int[n][3]")
    assert_eq(mana.ffi.runtime_size_of(a), 4 * n, "runtime int[n] sizeof")
    io.stderr:write("[ok] runtime-sized fixed array ctype\n")
  end

  -- 12. Aggregate copy via ptr_new_deref(address_of(dst), src)
  do
    local src = mana.ffi.struct_from_table(point2_t, { x = 50, y = 60 })
    local dst = mana.ffi.cdata(point2_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(dst), src)
    assert_eq(mana.ffi.struct_index(dst, "x"), 50, "aggregate copy x")
    assert_eq(mana.ffi.struct_index(dst, "y"), 60, "aggregate copy y")
    mana.ffi.struct_new_index(dst, "x", i32(1))
    assert_eq(mana.ffi.struct_index(src, "x"), 50, "aggregate copy is independent")
    io.stderr:write("[ok] aggregate copy via ptr_new_deref(address_of)\n")
  end

  -- 13. tablefrom* reverse path
  do
    local p = mana.ffi.struct_from_table(point2_t, { x = 7, y = 8 })
    local t = mana.ffi.table_from_struct(p)
    assert_eq(t.x, 7, "table_from_struct .x")
    assert_eq(t.y, 8, "table_from_struct .y")

    local a = mana.ffi.arr_from_table(int4_t, { 1, 2, 3, 4 })
    local ta = mana.ffi.table_from_arr(a)
    assert_eq(ta[0], 1, "table_from_arr[0]")
    assert_eq(ta[3], 4, "table_from_arr[3]")
    io.stderr:write("[ok] table_from_struct / table_from_arr\n")
  end

  -- 14. VLA: incomplete array T[] requires nelem
  do
    mana.ffi.namespace("cdata_vla")
    mana.ffi.cdef("cdata_vla", [[
      typedef int int32_t;
      typedef int32_t int_array[];
    ]])
    local vla_t = mana.ffi.ctype("cdata_vla", "int_array")
    assert_eq(mana.ffi.static_size_of(vla_t), 0, "sizeof(VLA) == 0")

    assert_fails("FfiCdataVlaNeedsLen", mana.ffi.cdata, vla_t)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, "4")
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, vla_t, -1)

    local a0 = mana.ffi.cdata(vla_t, 0)
    assert_true(a0 ~= nil, "cdata(VLA, 0) allocates")

    local n = 5
    local a = mana.ffi.cdata(vla_t, n)
    assert_true(a ~= nil, "cdata(VLA, n) allocates")
    for i = 0, n - 1 do
      assert_eq(mana.ffi.arr_index(a, i), 0, "VLA zero-init[" .. i .. "]")
      mana.ffi.arr_new_index(a, i, i32((i + 1) * 10))
    end
    assert_eq(mana.ffi.arr_index(a, 0), 10, "VLA[0] after write")
    assert_eq(mana.ffi.arr_index(a, 4), 50, "VLA[4] after write")
    io.stderr:write("[ok] VLA mana.ffi.cdata(ct, nelem)\n")
  end

  -- 15. VLS: flexible-array struct requires nelem
  do
    mana.ffi.namespace("cdata_vls")
    mana.ffi.cdef("cdata_vls", [[
      typedef int int32_t;
      struct flex {
        int32_t len;
        int32_t data[];
      };
    ]])
    local flex_t = mana.ffi.ctype("cdata_vls", "struct flex")
    assert_eq(mana.ffi.static_size_of(flex_t), 4, "sizeof(struct flex) == prefix")

    assert_fails("FfiCdataVlaNeedsLen", mana.ffi.cdata, flex_t)
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, flex_t, -2)

    local s0 = mana.ffi.cdata(flex_t, 0)
    assert_true(s0 ~= nil, "cdata(VLS, 0)")
    mana.ffi.struct_new_index(s0, "len", i32(0))
    assert_eq(mana.ffi.struct_index(s0, "len"), 0, "VLS len field")

    local n = 4
    local s = mana.ffi.cdata(flex_t, n)
    mana.ffi.struct_new_index(s, "len", i32(n))
    for i = 0, n - 1 do
      mana.ffi.arr_new_index(mana.ffi.struct_index(s, "data"), i, i32(i * 3))
    end
    assert_eq(mana.ffi.struct_index(s, "len"), n, "VLS len")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(s, "data"), 0), 0, "VLS data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(s, "data"), 3), 9, "VLS data[3]")
    io.stderr:write("[ok] VLS mana.ffi.cdata(ct, nelem)\n")
  end

  io.stderr:write("[ok] mana.ffi.cdata (allocate-only + VLA/VLS + fromtable helpers)\n")

  -- mana.ffi.cdata excess-initializer and bad-table error cases
  do
    local int4_t = mana.ffi.ctype("types", "int32_t[4]")
    local int3_t = mana.ffi.ctype("types", "int32_t[3]")

    -- excess array table elements must error
    assert_fails("FfiCdataExcessInitializers", function()
      return mana.ffi.arr_from_table(int3_t, { 1, 2, 3, 4 })
    end)

    io.stderr:write("[ok] cdata/set excess-initializer error cases\n")
  end

  -- From former 'old' suite
  do
    -- mana.ffi.cdata with count 0 / 1
    local a0 = u8_arr(1)
    assert_true(a0 ~= nil, "mana.ffi.cdata count=1")
    mana.ffi.arr_new_index(a0, 0, i32(0xFF))
    assert_eq(mana.ffi.arr_index(a0, 0), 0xFF, "write single element")

    local big = u8_arr(4096)
    assert_true(big ~= nil, "mana.ffi.cdata 4k buffer")
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(big), i(0x5A), sz(4096))
    assert_eq(mana.ffi.arr_index(big, 0), 0x5A, "big[0]")
    assert_eq(mana.ffi.arr_index(big, 4095), 0x5A, "big[4095]")

    -- pointer past end arithmetic (don't dereference)
    local past = ptr_add(big, 4096)
    assert_true(past ~= nil, "pointer one-past-end")
    io.stderr:write("[ok] allocation edge cases\n")
  end

  do
    -- Combined cast + string + type_of smoke
    local buf = char_arr(16)
    mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(buf), cstr("combo"))
    local p = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(buf))
    assert_eq(mana.ffi.string_from_ptr(p), "combo", "combo cast+string")
    local tp = mana.ffi.type_of(p)
    assert_true(tp ~= nil, "type_of(cast pointer)")
    assert_true(mana.ffi.static_size_of(tp) == 4 or mana.ffi.static_size_of(tp) == 8, "sizeof(type_of pointer)")

    -- cast number to pointer (integer address 0 == NULL)
    local null_from_int = mana.ffi.ptr_from_int(void_ptr_t, i32(0))
    assert_true(cval(null_from_int) == nil, "cast(0, void*) is NULL")

    io.stderr:write("[ok] combined cast/string/type_of smoke\n")
  end

  do
    assert_fails("FfiCdataCtypeExpectedCType", mana.ffi.cdata)
    assert_fails("FfiCdataCtypeExpectedCType", mana.ffi.cdata, 123)
    assert_fails("FfiCdataCtypeExpectedCType", mana.ffi.cdata, "int32_t")
    assert_fails("FfiCdataCtypeExpectedCType", mana.ffi.cdata, true)
    assert_fails("FfiCdataCtypeExpectedCType", mana.ffi.cdata, {})
    -- second arg is an initializer for non-VLA types; invalid inits error.
    -- Avoid values Lua coerces to integers (e.g. "4", true).
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int32_t, "not-a-number")
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int32_t, {})
    assert_fails("FfiCdataExcessInitializers", mana.ffi.cdata, int32_t, function() end)
  end
end
