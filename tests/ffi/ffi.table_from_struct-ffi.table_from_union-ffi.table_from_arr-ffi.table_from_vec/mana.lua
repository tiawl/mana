dofile("../common.lua")

function build:testSuite()
  local int4_t = mana.ffi.ctype("types", "int32_t[4]")

  -- table_from_struct
  do
    local p = mana.ffi.struct_from_table(point2_t, { x = 7, y = 8 })
    local t = mana.ffi.table_from_struct(p)
    assert_eq(t.x, 7, "table_from_struct .x")
    assert_eq(t.y, 8, "table_from_struct .y")
    assert_true(type(t) == "table", "table_from_struct returns table")

    local r = mana.ffi.struct_from_table(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    local tr = mana.ffi.table_from_struct(r)
    assert_eq(tr.width, 30, "table_from_struct nested width")
    assert_eq(tr.height, 40, "table_from_struct nested height")
    assert_true(type(tr.origin) == "table", "table_from_struct nested origin is table")
    assert_eq(tr.origin.x, 1, "table_from_struct nested origin.x")
    assert_eq(tr.origin.y, 2, "table_from_struct nested origin.y")

    local empty = mana.ffi.cdata(point2_t)
    local te = mana.ffi.table_from_struct(empty)
    assert_eq(te.x, 0, "table_from_struct zeroed x")
    assert_eq(te.y, 0, "table_from_struct zeroed y")
    io.stderr:write("[ok] table_from_struct positive\n")
  end

  -- table_from_union
  do
    local un = mana.ffi.union_from_table(i32f32_t, { i = 123 })
    local t = mana.ffi.table_from_union(un)
    assert_true(type(t) == "table", "table_from_union returns table")
    -- union table exposes the first / active member representation
    assert_true(t.i ~= nil or t.f ~= nil, "table_from_union has a member")
    if t.i ~= nil then
      assert_eq(t.i, 123, "table_from_union .i")
    end
    io.stderr:write("[ok] table_from_union positive\n")
  end

  -- table_from_arr
  do
    local a = mana.ffi.arr_from_table(int4_t, { 1, 2, 3, 4 })
    local ta = mana.ffi.table_from_arr(a)
    assert_true(type(ta) == "table", "table_from_arr returns table")
    assert_eq(ta[0], 1, "table_from_arr[0]")
    assert_eq(ta[1], 2, "table_from_arr[1]")
    assert_eq(ta[2], 3, "table_from_arr[2]")
    assert_eq(ta[3], 4, "table_from_arr[3]")

    local zero = mana.ffi.cdata(int4_t)
    local tz = mana.ffi.table_from_arr(zero)
    assert_eq(tz[0], 0, "table_from_arr zeroed[0]")
    assert_eq(tz[3], 0, "table_from_arr zeroed[3]")

    local arr = mana.ffi.arr_from_table(
      mana.ffi.ctype("types", "struct point2[2]"),
      { { x = 1, y = 2 }, { x = 3, y = 4 } }
    )
    local ts = mana.ffi.table_from_arr(arr)
    assert_true(type(ts[0]) == "table", "table_from_arr of structs[0] is table")
    assert_eq(ts[0].x, 1, "table_from_arr of structs[0].x")
    assert_eq(ts[1].y, 4, "table_from_arr of structs[1].y")
    io.stderr:write("[ok] table_from_arr positive\n")
  end

  -- table_from_vec
  do
    local v = mana.ffi.vec_from_table(v4si_t, { 10, 20, 30, 40 })
    local t = mana.ffi.table_from_vec(v)
    assert_true(type(t) == "table", "table_from_vec returns table")
    assert_eq(t[0], 10, "table_from_vec[0]")
    assert_eq(t[1], 20, "table_from_vec[1]")
    assert_eq(t[2], 30, "table_from_vec[2]")
    assert_eq(t[3], 40, "table_from_vec[3]")

    local vf = mana.ffi.vec_from_table(v4sf_t, { 1.5, -2.0, 0.0, 3.25 })
    local tf = mana.ffi.table_from_vec(vf)
    assert_near(tf[0], 1.5, 1e-6, "table_from_vec float[0]")
    assert_near(tf[1], -2.0, 1e-6, "table_from_vec float[1]")
    io.stderr:write("[ok] table_from_vec positive\n")
  end

  -- Errors
  do
    local p = mana.ffi.cdata(point2_t)
    local a = mana.ffi.cdata(int4_t)
    local u = mana.ffi.cdata(i32f32_t)
    local v = mana.ffi.cdata(v4si_t)

    assert_fails("FfiTableFromStructMissingArg", mana.ffi.table_from_struct)
    assert_fails("FfiTableFromStructBadArg", mana.ffi.table_from_struct, 1)
    assert_fails("FfiTableFromStructNotStruct", mana.ffi.table_from_struct, a)
    assert_fails("FfiTableFromStructNotStruct", mana.ffi.table_from_struct, u)

    assert_fails("FfiTableFromUnionMissingArg", mana.ffi.table_from_union)
    assert_fails("FfiTableFromUnionBadArg", mana.ffi.table_from_union, "u")
    assert_fails("FfiTableFromUnionNotUnion", mana.ffi.table_from_union, p)

    assert_fails("FfiTableFromArrayMissingArg", mana.ffi.table_from_arr)
    assert_fails("FfiTableFromArrayBadArg", mana.ffi.table_from_arr, {})
    assert_fails("FfiTableFromArrayNotArray", mana.ffi.table_from_arr, p)
    assert_fails("FfiTableFromArrayNotArray", mana.ffi.table_from_arr, v)

    assert_fails("FfiTableFromVecMissingArg", mana.ffi.table_from_vec)
    assert_fails("FfiTableFromVecBadArg", mana.ffi.table_from_vec, true)
    assert_fails("FfiTableFromVecNotVector", mana.ffi.table_from_vec, a)
    io.stderr:write("[ok] tablefrom* error cases\n")
  end

  io.stderr:write("[ok] table_from_struct / table_from_union / table_from_arr / table_from_vec\n")
end
