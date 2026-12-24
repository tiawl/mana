dofile("../common.lua")

function build:testSuite()
  local int4_t = mana.ffi.ctype("types", "int32_t[4]")
  local point2_2_t = mana.ffi.ctype("types", "struct point2[2]")

  -- arr_new_index
  do
    local a = mana.ffi.cdata(int4_t)
    mana.ffi.arr_new_index(a, 0, i32(10))
    mana.ffi.arr_new_index(a, 1, i32(20))
    mana.ffi.arr_new_index(a, 2, i32(30))
    mana.ffi.arr_new_index(a, 3, i32(40))
    assert_eq(mana.ffi.arr_index(a, 0), 10, "arr_new_index[0]")
    assert_eq(mana.ffi.arr_index(a, 1), 20, "arr_new_index[1]")
    assert_eq(mana.ffi.arr_index(a, 2), 30, "arr_new_index[2]")
    assert_eq(mana.ffi.arr_index(a, 3), 40, "arr_new_index[3]")

    mana.ffi.arr_new_index(a, 0, i32(1))
    mana.ffi.arr_new_index(a, 1, i32(2))
    assert_eq(mana.ffi.arr_index(a, 0), 1, "arr_new_index overwrite[0]")
    assert_eq(mana.ffi.arr_index(a, 1), 2, "arr_new_index overwrite[1]")
    assert_eq(mana.ffi.arr_index(a, 2), 30, "arr_new_index leaves[2]")
    assert_eq(mana.ffi.arr_index(a, 3), 40, "arr_new_index leaves[3]")

    -- nested: array member of struct
    local w = mana.ffi.cdata(with_array_t)
    mana.ffi.struct_new_index(w, "len", i32(4))
    mana.ffi.arr_new_index(mana.ffi.struct_index(w, "data"), 0, i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(w, "data"), 3, i32(40))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 0), 10, "arr_new_index on struct member[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(w, "data"), 3), 40, "arr_new_index on struct member[3]")

    -- CData aggregate into array-of-struct element (tables no longer accepted as value)
    local arr = mana.ffi.cdata(point2_2_t)
    mana.ffi.arr_new_index(arr, 0, mana.ffi.struct_from_table(point2_t, { x = 1, y = 2 }))
    mana.ffi.arr_new_index(arr, 1, mana.ffi.struct_from_table(point2_t, { x = 3, y = 4 }))
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "x"), 1, "arr_new_index cdata elem[0].x")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "y"), 4, "arr_new_index cdata elem[1].y")
    io.stderr:write("[ok] arr_new_index positive\n")
  end

  -- struct_new_index
  do
    local p = mana.ffi.cdata(point2_t)
    mana.ffi.struct_new_index(p, "x", i32(10))
    mana.ffi.struct_new_index(p, "y", i32(-20))
    assert_eq(mana.ffi.struct_index(p, "x"), 10, "struct_new_index x")
    assert_eq(mana.ffi.struct_index(p, "y"), -20, "struct_new_index y")

    mana.ffi.struct_new_index(p, "x", i32(99))
    assert_eq(mana.ffi.struct_index(p, "x"), 99, "struct_new_index partial x")
    assert_eq(mana.ffi.struct_index(p, "y"), -20, "struct_new_index partial y unchanged")

    -- nested
    local r = mana.ffi.cdata(rect_t)
    mana.ffi.struct_new_index(mana.ffi.struct_index(r, "origin"), "x", i32(1))
    mana.ffi.struct_new_index(mana.ffi.struct_index(r, "origin"), "y", i32(2))
    mana.ffi.struct_new_index(r, "width", i32(30))
    mana.ffi.struct_new_index(r, "height", i32(40))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(mana.ffi.struct_index(r, "width"), 30, "nested width")

    -- CData aggregate for nested field (tables no longer accepted as value)
    mana.ffi.struct_new_index(r, "origin", mana.ffi.struct_from_table(point2_t, { x = 7, y = 8 }))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "x"), 7, "struct_new_index cdata origin.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(r, "origin"), "y"), 8, "struct_new_index cdata origin.y")

    -- deep nest
    local nest = mana.ffi.cdata(nested_t)
    mana.ffi.struct_new_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "x", i32(5))
    mana.ffi.struct_new_index(nest, "tag", i32(99))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "x"), 5, "deep nest x")
    assert_eq(mana.ffi.struct_index(nest, "tag"), 99, "deep nest tag")
    io.stderr:write("[ok] struct_new_index positive\n")
  end

  -- union_new_index
  do
    local _u = mana.ffi.cdata(i32f32_t)
    mana.ffi.union_new_index(_u, "i", i32(0x3F800000))
    assert_eq(mana.ffi.union_index(_u, "i"), 0x3F800000, "union_new_index i")
    assert_near(mana.ffi.union_index(_u, "f"), 1.0, 1e-6, "union.f reinterpret after .i write")

    mana.ffi.union_new_index(_u, "f", f32(2.0))
    assert_near(mana.ffi.union_index(_u, "f"), 2.0, 1e-6, "union_new_index f")
    assert_eq(mana.ffi.union_index(_u, "i"), 0x40000000, "union.i reinterpret after .f write")

    local sv = mana.ffi.cdata(sigval_t)
    mana.ffi.union_new_index(sv, "sival_int", i(99))
    assert_eq(mana.ffi.union_index(sv, "sival_int"), 99, "union_new_index sigval.sival_int")
    mana.ffi.union_new_index(sv, "sival_ptr", mana.ffi.NULL)
    assert_true(mana.ffi.nil_from_nullptr(mana.ffi.union_index(sv, "sival_ptr")) == nil, "union_new_index sigval.sival_ptr NULL")
    io.stderr:write("[ok] union_new_index positive\n")
  end

  -- vec_new_index
  do
    local v = mana.ffi.cdata(v4si_t)
    mana.ffi.vec_new_index(v, 0, i32(1))
    mana.ffi.vec_new_index(v, 1, i32(2))
    mana.ffi.vec_new_index(v, 2, i32(3))
    mana.ffi.vec_new_index(v, 3, i32(4))
    assert_eq(mana.ffi.vec_index(v, 0), 1, "vec_new_index[0]")
    assert_eq(mana.ffi.vec_index(v, 1), 2, "vec_new_index[1]")
    assert_eq(mana.ffi.vec_index(v, 2), 3, "vec_new_index[2]")
    assert_eq(mana.ffi.vec_index(v, 3), 4, "vec_new_index[3]")

    mana.ffi.vec_new_index(v, 1, i32(99))
    assert_eq(mana.ffi.vec_index(v, 1), 99, "vec_new_index overwrite")
    assert_eq(mana.ffi.vec_index(v, 0), 1, "vec_new_index leaves[0]")
    io.stderr:write("[ok] vec_new_index positive\n")
  end

  -- Edge cases
  do
    local bytes = u8_arr(4)
    mana.ffi.arr_new_index(bytes, 1, u8(255))
    mana.ffi.arr_new_index(bytes, 2, u8(0xAB))
    mana.ffi.arr_new_index(bytes, 3, u8(0))
    assert_eq(mana.ffi.arr_index(bytes, 1), 255, "arr_new_index uint8 255")
    assert_eq(mana.ffi.arr_index(bytes, 2), 0xAB, "arr_new_index uint8 0xAB")

    -- write cdata scalar into field
    local p = mana.ffi.cdata(point2_t)
    mana.ffi.struct_new_index(p, "x", i32(42))
    assert_eq(mana.ffi.struct_index(p, "x"), 42, "struct_new_index from int_cast cdata")

    -- zero indices / zero values
    local a = mana.ffi.cdata(int4_t)
    mana.ffi.arr_new_index(a, 0, i32(0))
    assert_eq(mana.ffi.arr_index(a, 0), 0, "arr_new_index zero value")
    io.stderr:write("[ok] newindex edge cases\n")
  end

  -- Errors
  do
    local a = mana.ffi.cdata(int4_t)
    local p = mana.ffi.cdata(point2_t)
    local u = mana.ffi.cdata(i32f32_t)
    local v = mana.ffi.cdata(v4si_t)
    local one = i32(1)

    -- missing args
    assert_fails("FfiArrnewindexMissingArgs", mana.ffi.arr_new_index, a)
    assert_fails("FfiArrnewindexMissingArgs", mana.ffi.arr_new_index, a, 0)
    assert_fails("FfiStructnewindexMissingArgs", mana.ffi.struct_new_index, p)
    assert_fails("FfiStructnewindexMissingArgs", mana.ffi.struct_new_index, p, "x")
    assert_fails("FfiUnionnewindexMissingArgs", mana.ffi.union_new_index, u)
    assert_fails("FfiUnionnewindexMissingArgs", mana.ffi.union_new_index, u, "i")
    assert_fails("FfiVecnewindexMissingArgs", mana.ffi.vec_new_index, v)
    assert_fails("FfiVecnewindexMissingArgs", mana.ffi.vec_new_index, v, 0)

    -- value must be CData
    assert_fails("FfiArrnewindexValueExpectedCData", mana.ffi.arr_new_index, a, 0, 1)
    assert_fails("FfiArrnewindexValueExpectedCData", mana.ffi.arr_new_index, a, 0, "x")
    assert_fails("FfiArrnewindexValueExpectedCData", mana.ffi.arr_new_index, a, 0, {})
    assert_fails("FfiStructnewindexValueExpectedCData", mana.ffi.struct_new_index, p, "x", 1)
    assert_fails("FfiStructnewindexValueExpectedCData", mana.ffi.struct_new_index, p, "x", {})
    assert_fails("FfiUnionnewindexValueExpectedCData", mana.ffi.union_new_index, u, "i", 1)
    assert_fails("FfiVecnewindexValueExpectedCData", mana.ffi.vec_new_index, v, 0, 1)

    -- wrong cdata kind (value is valid CData so kind check runs)
    assert_fails("FfiArrnewindexNotArray", mana.ffi.arr_new_index, p, 0, one)
    assert_fails("FfiStructnewindexNotStruct", mana.ffi.struct_new_index, a, "x", one)
    assert_fails("FfiUnionnewindexNotUnion", mana.ffi.union_new_index, p, "i", one)
    assert_fails("FfiVecnewindexNotVector", mana.ffi.vec_new_index, a, 0, one)

    -- bad key types
    assert_fails("FfiArrnewindexKeyExpectedNumber", mana.ffi.arr_new_index, a, "0", one)
    assert_fails("FfiStructnewindexKeyExpectedString", mana.ffi.struct_new_index, p, 0, one)
    assert_fails("FfiUnionnewindexKeyExpectedString", mana.ffi.union_new_index, u, 0, one)
    assert_fails("FfiVecnewindexKeyExpectedNumber", mana.ffi.vec_new_index, v, "0", one)

    -- unknown field
    assert_fails("FfiStructnewindexFieldNotFound", mana.ffi.struct_new_index, p, "nope", one)
    assert_fails("FfiUnionnewindexFieldNotFound", mana.ffi.union_new_index, u, "nope", one)

    -- first arg not cdata
    assert_fails("FfiArrnewindexCdataExpectedCData", mana.ffi.arr_new_index, {}, 0, one)
    assert_fails("FfiStructNewindexCdataExpectedCData", mana.ffi.struct_new_index, 1, "x", one)
    assert_fails("FfiUnionnewindexCdataExpectedCData", mana.ffi.union_new_index, true, "i", one)
    assert_fails("FfiVecnewindexCdataExpectedCData", mana.ffi.vec_new_index, "v", 0, one)

    -- value must be cdata
    assert_fails("FfiArrnewindexValueExpectedCData", mana.ffi.arr_new_index, a, 0, 42)
    assert_fails("FfiArrnewindexValueExpectedCData", mana.ffi.arr_new_index, a, 0, {})
    assert_fails("FfiStructnewindexValueExpectedCData", mana.ffi.struct_new_index, p, "x", 99)
    assert_fails("FfiUnionnewindexValueExpectedCData", mana.ffi.union_new_index, u, "i", false)
    assert_fails("FfiVecnewindexValueExpectedCData", mana.ffi.vec_new_index, v, 0, "lane")

    -- missing args
    assert_fails("FfiArrnewindexMissingArgs", mana.ffi.arr_new_index)
    assert_fails("FfiArrnewindexMissingArgs", mana.ffi.arr_new_index, a)
    assert_fails("FfiArrnewindexMissingArgs", mana.ffi.arr_new_index, a, 0)
    assert_fails("FfiStructnewindexMissingArgs", mana.ffi.struct_new_index)
    assert_fails("FfiStructnewindexMissingArgs", mana.ffi.struct_new_index, p)
    assert_fails("FfiStructnewindexMissingArgs", mana.ffi.struct_new_index, p, "x")
    assert_fails("FfiUnionnewindexMissingArgs", mana.ffi.union_new_index)
    assert_fails("FfiUnionnewindexMissingArgs", mana.ffi.union_new_index, u)
    assert_fails("FfiVecnewindexMissingArgs", mana.ffi.vec_new_index)
    assert_fails("FfiVecnewindexMissingArgs", mana.ffi.vec_new_index, v)
    assert_fails("FfiVecnewindexMissingArgs", mana.ffi.vec_new_index, v, 0)

    io.stderr:write("[ok] newindex error cases\n")
  end

  -- index helpers missing-arg / expected-cdata errors (read side)
  do
    local a = i32_arr(4, {1,2,3,4})
    local p = mana.ffi.struct_from_table(point2_t, { x = 1, y = 2 })
    local u = mana.ffi.cdata(i32f32_t)
    mana.ffi.union_new_index(u, "i", i32(7))
    local v = mana.ffi.cdata(v4si_t)

    -- positive reads already covered elsewhere; add exact error ids for index
    assert_fails("FfiArrindexMissingArgs", mana.ffi.arr_index)
    assert_fails("FfiArrindexMissingArgs", mana.ffi.arr_index, a)
    assert_fails("FfiArrindexCdataExpectedCData", mana.ffi.arr_index, {}, 0)
    assert_fails("FfiArrindexCdataExpectedCData", mana.ffi.arr_index, 1, 0)
    assert_fails("FfiArrindexKeyExpectedNumber", mana.ffi.arr_index, a, "0")
    assert_fails("FfiArrindexNotArray", mana.ffi.arr_index, p, 0)

    -- Fixed array out-of-bounds
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(a, 4) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(a, -1) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(a, 4, i32(0)) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(a, -1, i32(0)) end)

    assert_fails("FfiStructindexMissingArgs", mana.ffi.struct_index)
    assert_fails("FfiStructindexMissingArgs", mana.ffi.struct_index, p)
    assert_fails("FfiStructindexCdataExpectedCData", mana.ffi.struct_index, {}, "x")
    assert_fails("FfiStructindexKeyExpectedString", mana.ffi.struct_index, p, 0)
    assert_fails("FfiStructindexFieldNotFound", mana.ffi.struct_index, p, "nope")
    assert_fails("FfiStructindexNotStruct", mana.ffi.struct_index, a, "x")

    assert_fails("FfiUnionindexMissingArgs", mana.ffi.union_index)
    assert_fails("FfiUnionindexMissingArgs", mana.ffi.union_index, u)
    assert_fails("FfiUnionindexCdataExpectedCData", mana.ffi.union_index, true, "i")
    assert_fails("FfiUnionindexKeyExpectedString", mana.ffi.union_index, u, 0)
    assert_fails("FfiUnionindexFieldNotFound", mana.ffi.union_index, u, "nope")
    assert_fails("FfiUnionindexNotUnion", mana.ffi.union_index, a, "i")

    assert_fails("FfiVecindexMissingArgs", mana.ffi.vec_index)
    assert_fails("FfiVecindexMissingArgs", mana.ffi.vec_index, v)
    assert_fails("FfiVecindexCdataExpectedCData", mana.ffi.vec_index, {}, 0)
    assert_fails("FfiVecindexKeyExpectedNumber", mana.ffi.vec_index, v, "0")
    assert_fails("FfiVecindexNotVector", mana.ffi.vec_index, a, 0)

    io.stderr:write("[ok] index error cases (exact ids)\n")
  end

  io.stderr:write("[ok] arr_new_index / struct_new_index / union_new_index / vec_new_index\n")
end
