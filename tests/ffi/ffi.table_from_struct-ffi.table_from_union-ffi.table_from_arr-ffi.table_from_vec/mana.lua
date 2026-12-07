dofile("../common.lua")

function build:testSuite()
  local int4_t = ffi.ctype("types", "int32_t[4]")

  -- table_from_struct
  do
    local p = ffi.struct_from_table(point2_t, { x = 7, y = 8 })
    local t = ffi.table_from_struct(p)
    assert_eq(t.x, 7, "table_from_struct .x")
    assert_eq(t.y, 8, "table_from_struct .y")
    assert_true(type(t) == "table", "table_from_struct returns table")

    local r = ffi.struct_from_table(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    local tr = ffi.table_from_struct(r)
    assert_eq(tr.width, 30, "table_from_struct nested width")
    assert_eq(tr.height, 40, "table_from_struct nested height")
    assert_true(type(tr.origin) == "table", "table_from_struct nested origin is table")
    assert_eq(tr.origin.x, 1, "table_from_struct nested origin.x")
    assert_eq(tr.origin.y, 2, "table_from_struct nested origin.y")

    local empty = ffi.cdata(point2_t)
    local te = ffi.table_from_struct(empty)
    assert_eq(te.x, 0, "table_from_struct zeroed x")
    assert_eq(te.y, 0, "table_from_struct zeroed y")
    io.stderr:write("[ok] table_from_struct positive\n")
  end

  -- table_from_union
  do
    local un = ffi.union_from_table(i32f32_t, { i = 123 })
    local t = ffi.table_from_union(un)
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
    local a = ffi.arr_from_table(int4_t, { 1, 2, 3, 4 })
    local ta = ffi.table_from_arr(a)
    assert_true(type(ta) == "table", "table_from_arr returns table")
    assert_eq(ta[0], 1, "table_from_arr[0]")
    assert_eq(ta[1], 2, "table_from_arr[1]")
    assert_eq(ta[2], 3, "table_from_arr[2]")
    assert_eq(ta[3], 4, "table_from_arr[3]")

    local zero = ffi.cdata(int4_t)
    local tz = ffi.table_from_arr(zero)
    assert_eq(tz[0], 0, "table_from_arr zeroed[0]")
    assert_eq(tz[3], 0, "table_from_arr zeroed[3]")

    local arr = ffi.arr_from_table(
      ffi.ctype("types", "struct point2[2]"),
      { { x = 1, y = 2 }, { x = 3, y = 4 } }
    )
    local ts = ffi.table_from_arr(arr)
    assert_true(type(ts[0]) == "table", "table_from_arr of structs[0] is table")
    assert_eq(ts[0].x, 1, "table_from_arr of structs[0].x")
    assert_eq(ts[1].y, 4, "table_from_arr of structs[1].y")
    io.stderr:write("[ok] table_from_arr positive\n")
  end

  -- table_from_vec
  do
    local v = ffi.vec_from_table(v4si_t, { 10, 20, 30, 40 })
    local t = ffi.table_from_vec(v)
    assert_true(type(t) == "table", "table_from_vec returns table")
    assert_eq(t[0], 10, "table_from_vec[0]")
    assert_eq(t[1], 20, "table_from_vec[1]")
    assert_eq(t[2], 30, "table_from_vec[2]")
    assert_eq(t[3], 40, "table_from_vec[3]")

    local vf = ffi.vec_from_table(v4sf_t, { 1.5, -2.0, 0.0, 3.25 })
    local tf = ffi.table_from_vec(vf)
    assert_near(tf[0], 1.5, 1e-6, "table_from_vec float[0]")
    assert_near(tf[1], -2.0, 1e-6, "table_from_vec float[1]")
    io.stderr:write("[ok] table_from_vec positive\n")
  end

  -- Round-trip edges
  do
    local p = ffi.struct_from_table(point2_t, { x = -1, y = 0 })
    local t = ffi.table_from_struct(p)
    local p2 = ffi.struct_from_table(point2_t, t)
    assert_eq(ffi.struct_index(p2, "x"), -1, "round-trip struct x")
    assert_eq(ffi.struct_index(p2, "y"), 0, "round-trip struct y")

    local a = ffi.arr_from_table(int4_t, { 9, 8, 7, 6 })
    local ta = ffi.table_from_arr(a)
    local a2 = ffi.arr_from_table(int4_t, ta)
    assert_eq(ffi.arr_index(a2, 0), 9, "round-trip arr[0]")
    assert_eq(ffi.arr_index(a2, 3), 6, "round-trip arr[3]")

    local v = ffi.vec_from_table(v4si_t, { 1, 0, -1, 2 })
    local tv = ffi.table_from_vec(v)
    local v2 = ffi.vec_from_table(v4si_t, tv)
    assert_eq(ffi.vec_index(v2, 0), 1, "round-trip vec[0]")
    assert_eq(ffi.vec_index(v2, 2), -1, "round-trip vec[2]")
    io.stderr:write("[ok] tablefrom* round-trip edges\n")
  end

  -- Errors
  do
    local p = ffi.cdata(point2_t)
    local a = ffi.cdata(int4_t)
    local u = ffi.cdata(i32f32_t)
    local v = ffi.cdata(v4si_t)

    assert_fails("FfiTableFromStructMissingArg", ffi.table_from_struct)
    assert_fails("FfiTableFromStructBadArg", ffi.table_from_struct, 1)
    assert_fails("FfiTableFromStructNotStruct", ffi.table_from_struct, a)
    assert_fails("FfiTableFromStructNotStruct", ffi.table_from_struct, u)

    assert_fails("FfiTableFromUnionMissingArg", ffi.table_from_union)
    assert_fails("FfiTableFromUnionBadArg", ffi.table_from_union, "u")
    assert_fails("FfiTableFromUnionNotUnion", ffi.table_from_union, p)

    assert_fails("FfiTableFromArrayMissingArg", ffi.table_from_arr)
    assert_fails("FfiTableFromArrayBadArg", ffi.table_from_arr, {})
    assert_fails("FfiTableFromArrayNotArray", ffi.table_from_arr, p)
    assert_fails("FfiTableFromArrayNotArray", ffi.table_from_arr, v)

    assert_fails("FfiTableFromVecMissingArg", ffi.table_from_vec)
    assert_fails("FfiTableFromVecBadArg", ffi.table_from_vec, true)
    assert_fails("FfiTableFromVecNotVector", ffi.table_from_vec, a)
    io.stderr:write("[ok] tablefrom* error cases\n")
  end

  io.stderr:write("[ok] table_from_struct / table_from_union / table_from_arr / table_from_vec\n")
end
