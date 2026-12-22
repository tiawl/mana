dofile("../common.lua")

function build:testSuite()
  local int4_t = mana.ffi.ctype("types", "int32_t[4]")
  local point2_2_t = mana.ffi.ctype("types", "struct point2[2]")
  local uint8_8_t = mana.ffi.ctype("types", "uint8_t[8]")

  -- struct_from_table
  do
    local p = mana.ffi.struct_from_table(point2_t, { x = 10, y = -20 })
    assert_eq(mana.ffi.struct_index(p, "x"), 10, "struct_from_table named x")
    assert_eq(mana.ffi.struct_index(p, "y"), -20, "struct_from_table named y")

    local partial = mana.ffi.struct_from_table(point2_t, { x = 99 })
    assert_eq(mana.ffi.struct_index(partial, "x"), 99, "partial x")
    assert_eq(mana.ffi.struct_index(partial, "y"), 0, "partial y stays 0")

    local ignore = mana.ffi.struct_from_table(point2_t, { x = 1, y = 2, z = 999, junk = true })
    assert_eq(mana.ffi.struct_index(ignore, "x"), 1, "ignores unknown keys x")
    assert_eq(mana.ffi.struct_index(ignore, "y"), 2, "ignores unknown keys y")

    local p1 = mana.ffi.struct_from_table(point2_t, { 11, 22 })
    assert_eq(mana.ffi.struct_index(p1, "x"), 11, "positional 1-based x")
    assert_eq(mana.ffi.struct_index(p1, "y"), 22, "positional 1-based y")

    local p0 = mana.ffi.struct_from_table(point2_t, { [0] = 33, [1] = 44 })
    assert_eq(mana.ffi.struct_index(p0, "x"), 33, "positional 0-based x")
    assert_eq(mana.ffi.struct_index(p0, "y"), 44, "positional 0-based y")

    local p_stop = mana.ffi.struct_from_table(point2_t, { 55 })
    assert_eq(mana.ffi.struct_index(p_stop, "x"), 55, "stops at nil x")
    assert_eq(mana.ffi.struct_index(p_stop, "y"), 0, "stops at nil y")

    local empty = mana.ffi.struct_from_table(point2_t, {})
    assert_eq(mana.ffi.struct_index(empty, "x"), 0, "empty table x")
    assert_eq(mana.ffi.struct_index(empty, "y"), 0, "empty table y")

    local r = mana.ffi.struct_from_table(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(mana.ffi.struct_index(r, "width"), 30, "nested width")

    local w = mana.ffi.struct_from_table(with_array_t, { len = 4, data = { 10, 20, 30, 40 } })
    assert_eq(mana.ffi.struct_index(w, "len"), 4, "with_array.len")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 0), 10, "with_array.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 3), 40, "with_array.data[3]")

    -- single-element array field is repeated
    local w2 = mana.ffi.struct_from_table(with_array_t, { len = 2, data = { 5 } })
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 0), 5, "repeat data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w2, "data"), 3), 5, "repeat data[3]")
    io.stderr:write("[ok] struct_from_table positive\n")
  end

  -- union_from_table
  do
    local un = mana.ffi.union_from_table(i32f32_t, { i = 123 })
    assert_eq(mana.ffi.union_index(un, "i"), 123, "union_from_table i")

    local uf = mana.ffi.union_from_table(i32f32_t, { f = 1.0 })
    assert_near(mana.ffi.union_index(uf, "f"), 1.0, 1e-6, "union_from_table f")

    local sv = mana.ffi.union_from_table(sigval_t, { sival_int = 42 })
    assert_eq(mana.ffi.union_index(sv, "sival_int"), 42, "union_from_table sigval")
    io.stderr:write("[ok] union_from_table positive\n")
  end

  -- arr_from_table
  do
    local a1 = mana.ffi.arr_from_table(int4_t, { 10, 20, 30, 40 })
    assert_eq(mana.ffi.arr_index(a1, 0), 10, "arr_from_table 1-based[0]")
    assert_eq(mana.ffi.arr_index(a1, 3), 40, "arr_from_table 1-based[3]")

    local a0 = mana.ffi.arr_from_table(int4_t, { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
    assert_eq(mana.ffi.arr_index(a0, 0), 1, "arr_from_table 0-based[0]")
    assert_eq(mana.ffi.arr_index(a0, 3), 4, "arr_from_table 0-based[3]")

    local part = mana.ffi.arr_from_table(int4_t, { 1, 2 })
    assert_eq(mana.ffi.arr_index(part, 0), 1, "partial[0]")
    assert_eq(mana.ffi.arr_index(part, 1), 2, "partial[1]")
    assert_eq(mana.ffi.arr_index(part, 2), 0, "partial[2] zero")
    assert_eq(mana.ffi.arr_index(part, 3), 0, "partial[3] zero")

    local empty = mana.ffi.arr_from_table(int4_t, {})
    assert_eq(mana.ffi.arr_index(empty, 0), 0, "empty stays zero")

    -- single element repeated
    local rep = mana.ffi.arr_from_table(int4_t, { 5 })
    assert_eq(mana.ffi.arr_index(rep, 0), 5, "repeat[0]")
    assert_eq(mana.ffi.arr_index(rep, 3), 5, "repeat[3]")

    local arr = mana.ffi.arr_from_table(point2_2_t, { { x = 1, y = 2 }, { x = 3, y = 4 } })
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "x"), 1, "array-of-struct[0].x")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "y"), 4, "array-of-struct[1].y")

    local b = mana.ffi.arr_from_table(uint8_8_t, { 0, 1, 2, 255, 128, 0, 0, 0 })
    assert_eq(mana.ffi.arr_index(b, 3), 255, "uint8[3]")
    assert_eq(mana.ffi.arr_index(b, 4), 128, "uint8[4]")
    io.stderr:write("[ok] arr_from_table positive\n")
  end

  -- vec_from_table
  do
    local v = mana.ffi.vec_from_table(v4si_t, { 1, 2, 3, 4 })
    assert_eq(mana.ffi.vec_index(v, 0), 1, "vec_from_table[0]")
    assert_eq(mana.ffi.vec_index(v, 1), 2, "vec_from_table[1]")
    assert_eq(mana.ffi.vec_index(v, 2), 3, "vec_from_table[2]")
    assert_eq(mana.ffi.vec_index(v, 3), 4, "vec_from_table[3]")

    local v0 = mana.ffi.vec_from_table(v4si_t, { [0] = 10, [1] = 20, [2] = 30, [3] = 40 })
    assert_eq(mana.ffi.vec_index(v0, 0), 10, "vec_from_table 0-based[0]")
    assert_eq(mana.ffi.vec_index(v0, 3), 40, "vec_from_table 0-based[3]")

    local vf = mana.ffi.vec_from_table(v4sf_t, { 1.0, 2.5, -3.0, 0.0 })
    assert_near(mana.ffi.vec_index(vf, 0), 1.0, 1e-6, "vec_from_table float[0]")
    assert_near(mana.ffi.vec_index(vf, 1), 2.5, 1e-6, "vec_from_table float[1]")
    assert_near(mana.ffi.vec_index(vf, 2), -3.0, 1e-6, "vec_from_table float[2]")
    io.stderr:write("[ok] vec_from_table positive\n")
  end

  -- Edge: VLA via arr_from_table (length from table)
  do
    mana.ffi.namespace("fromtable_vla")
    mana.ffi.cdef("fromtable_vla", [[
      typedef int int32_t;
      typedef int32_t int_array[];
    ]])
    local vla_t = mana.ffi.ctype("fromtable_vla", "int_array")
    local a = mana.ffi.arr_from_table(vla_t, { 1, 2, 3 })
    assert_eq(mana.ffi.arr_index(a, 0), 1, "VLA arr_from_table[0]")
    assert_eq(mana.ffi.arr_index(a, 2), 3, "VLA arr_from_table[2]")
    io.stderr:write("[ok] arr_from_table VLA edge\n")
  end

  -- Deep nesting positive
  do
    local n = mana.ffi.struct_from_table(nested_t, {
      r = {
        origin = { x = 11, y = 22 },
        width = 33,
        height = 44,
      },
      tag = 55,
    })
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(n, "r"), "origin"), "x"), 11, "deep nested origin.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(n, "r"), "origin"), "y"), 22, "deep nested origin.y")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(n, "r"), "width"), 33, "deep nested width")
    assert_eq(mana.ffi.struct_index(n, "tag"), 55, "deep nested tag")
    local t = mana.ffi.table_from_struct(n)
    assert_eq(t.tag, 55, "table_from_struct deep tag")
    assert_eq(t.r.width, 33, "table_from_struct deep width")
    assert_eq(t.r.origin.x, 11, "table_from_struct deep origin.x")
    io.stderr:write("[ok] deep nested struct_from_table / table_from_struct\n")
  end

  -- Errors
  do
    assert_fails("FfiStructFromTableMissingArgs", mana.ffi.struct_from_table)
    assert_fails("FfiStructFromTableMissingArgs", mana.ffi.struct_from_table, point2_t)
    assert_fails("FfiStructFromTableBadCtype", mana.ffi.struct_from_table, 1, {})
    assert_fails("FfiStructFromTableBadTable", mana.ffi.struct_from_table, point2_t, 1)
    assert_fails("FfiStructFromTableNotStruct", mana.ffi.struct_from_table, int32_t, {})
    assert_fails("FfiStructFromTableNotStruct", mana.ffi.struct_from_table, int4_t, {})

    assert_fails("FfiUnionFromTableMissingArgs", mana.ffi.union_from_table)
    assert_fails("FfiUnionFromTableBadCtype", mana.ffi.union_from_table, "u", {})
    assert_fails("FfiUnionFromTableBadTable", mana.ffi.union_from_table, i32f32_t, 0)
    assert_fails("FfiUnionFromTableNotUnion", mana.ffi.union_from_table, point2_t, {})

    assert_fails("FfiArrayFromTableMissingArgs", mana.ffi.arr_from_table)
    assert_fails("FfiArrayFromTableBadCtype", mana.ffi.arr_from_table, 1, {})
    assert_fails("FfiArrayFromTableBadTable", mana.ffi.arr_from_table, int4_t, "x")
    assert_fails("FfiArrayFromTableNotArray", mana.ffi.arr_from_table, point2_t, {})

    assert_fails("FfiVecFromTableMissingArgs", mana.ffi.vec_from_table)
    assert_fails("FfiVecFromTableBadCtype", mana.ffi.vec_from_table, true, {})
    assert_fails("FfiVecFromTableBadTable", mana.ffi.vec_from_table, v4si_t, 1)
    assert_fails("FfiVecFromTableNotVector", mana.ffi.vec_from_table, int4_t, {})

    -- Cyclic table: must not hang; either reject or ignore the cycle safely
    do
      local cyclic = { x = 1 }
      cyclic.y = cyclic  -- self-reference on an unknown key
      local ok, result = pcall(mana.ffi.struct_from_table, point2_t, cyclic)
      if ok then
        assert_eq(mana.ffi.struct_index(result, "x"), 1, "cyclic unknown key ignored; x set")
        assert_eq(mana.ffi.struct_index(result, "y"), 0, "cyclic unknown key ignored; y zero")
      else
        assert_true(type(tostring(result)) == "string" and #tostring(result) > 0,
          "cyclic table rejected with error")
      end
    end
    -- Nested cyclic under a struct-shaped key
    do
      local inner = {}
      inner.origin = inner
      local ok, err = pcall(mana.ffi.struct_from_table, rect_t, { origin = inner, width = 1, height = 2 })
      -- Must not hang; either succeeds (cycle broken) or raises
      if not ok then
        assert_true(type(tostring(err)) == "string", "nested cyclic yields error string")
      end
    end
    io.stderr:write("[ok] fromtable error cases\n")
  end

  io.stderr:write("[ok] struct_from_table / union_from_table / arr_from_table / vec_from_table\n")
end
