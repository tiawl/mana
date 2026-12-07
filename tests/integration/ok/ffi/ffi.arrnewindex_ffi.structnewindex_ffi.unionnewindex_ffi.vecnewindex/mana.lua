dofile("../common.lua")

local function assert_fails(err_id, fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then
    error("expected failure " .. tostring(err_id) .. " but call succeeded")
  end
  local got = tostring(err)
  if got ~= err_id and not got:find(err_id, 1, true) then
    error("expected failure with " .. err_id .. " but got " .. got)
  end
  print(string.format("  [ok] fails with %s", err_id))
end

function build:testSuite()
  local int4_t = ffi.ctype("types", "int32_t[4]")
  local point2_2_t = ffi.ctype("types", "struct point2[2]")

  -- arrnewindex
  do
    local a = ffi.cdata(int4_t)
    ffi.arrnewindex(a, 0, i32(10))
    ffi.arrnewindex(a, 1, i32(20))
    ffi.arrnewindex(a, 2, i32(30))
    ffi.arrnewindex(a, 3, i32(40))
    assert_eq(ffi.arrindex(a, 0), 10, "arrnewindex[0]")
    assert_eq(ffi.arrindex(a, 1), 20, "arrnewindex[1]")
    assert_eq(ffi.arrindex(a, 2), 30, "arrnewindex[2]")
    assert_eq(ffi.arrindex(a, 3), 40, "arrnewindex[3]")

    ffi.arrnewindex(a, 0, i32(1))
    ffi.arrnewindex(a, 1, i32(2))
    assert_eq(ffi.arrindex(a, 0), 1, "arrnewindex overwrite[0]")
    assert_eq(ffi.arrindex(a, 1), 2, "arrnewindex overwrite[1]")
    assert_eq(ffi.arrindex(a, 2), 30, "arrnewindex leaves[2]")
    assert_eq(ffi.arrindex(a, 3), 40, "arrnewindex leaves[3]")

    -- nested: array member of struct
    local w = ffi.cdata(with_array_t)
    ffi.structnewindex(w, "len", i32(4))
    ffi.arrnewindex(ffi.structindex(w, "data"), 0, i32(10))
    ffi.arrnewindex(ffi.structindex(w, "data"), 3, i32(40))
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 0), 10, "arrnewindex on struct member[0]")
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 3), 40, "arrnewindex on struct member[3]")

    -- CData aggregate into array-of-struct element (tables no longer accepted as value)
    local arr = ffi.cdata(point2_2_t)
    ffi.arrnewindex(arr, 0, ffi.structfromtable(point2_t, { x = 1, y = 2 }))
    ffi.arrnewindex(arr, 1, ffi.structfromtable(point2_t, { x = 3, y = 4 }))
    assert_eq(ffi.structindex(ffi.arrindex(arr, 0), "x"), 1, "arrnewindex cdata elem[0].x")
    assert_eq(ffi.structindex(ffi.arrindex(arr, 1), "y"), 4, "arrnewindex cdata elem[1].y")
    print("[ok] arrnewindex positive")
  end

  -- structnewindex
  do
    local p = ffi.cdata(point2_t)
    ffi.structnewindex(p, "x", i32(10))
    ffi.structnewindex(p, "y", i32(-20))
    assert_eq(ffi.structindex(p, "x"), 10, "structnewindex x")
    assert_eq(ffi.structindex(p, "y"), -20, "structnewindex y")

    ffi.structnewindex(p, "x", i32(99))
    assert_eq(ffi.structindex(p, "x"), 99, "structnewindex partial x")
    assert_eq(ffi.structindex(p, "y"), -20, "structnewindex partial y unchanged")

    -- nested
    local r = ffi.cdata(rect_t)
    ffi.structnewindex(ffi.structindex(r, "origin"), "x", i32(1))
    ffi.structnewindex(ffi.structindex(r, "origin"), "y", i32(2))
    ffi.structnewindex(r, "width", i32(30))
    ffi.structnewindex(r, "height", i32(40))
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(ffi.structindex(r, "width"), 30, "nested width")

    -- CData aggregate for nested field (tables no longer accepted as value)
    ffi.structnewindex(r, "origin", ffi.structfromtable(point2_t, { x = 7, y = 8 }))
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "x"), 7, "structnewindex cdata origin.x")
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "y"), 8, "structnewindex cdata origin.y")

    -- deep nest
    local nest = ffi.cdata(nested_t)
    ffi.structnewindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "x", i32(5))
    ffi.structnewindex(nest, "tag", i32(99))
    assert_eq(ffi.structindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "x"), 5, "deep nest x")
    assert_eq(ffi.structindex(nest, "tag"), 99, "deep nest tag")
    print("[ok] structnewindex positive")
  end

  -- unionnewindex
  do
    local _u = ffi.cdata(i32f32_t)
    ffi.unionnewindex(_u, "i", i32(0x3F800000))
    assert_eq(ffi.unionindex(_u, "i"), 0x3F800000, "unionnewindex i")
    assert_near(ffi.unionindex(_u, "f"), 1.0, 1e-6, "union.f reinterpret after .i write")

    ffi.unionnewindex(_u, "f", f32(2.0))
    assert_near(ffi.unionindex(_u, "f"), 2.0, 1e-6, "unionnewindex f")
    assert_eq(ffi.unionindex(_u, "i"), 0x40000000, "union.i reinterpret after .f write")

    local sv = ffi.cdata(sigval_t)
    ffi.unionnewindex(sv, "sival_int", i(99))
    assert_eq(ffi.unionindex(sv, "sival_int"), 99, "unionnewindex sigval.sival_int")
    ffi.unionnewindex(sv, "sival_ptr", ffi.NULL)
    assert_true(ffi.unwrap(ffi.unionindex(sv, "sival_ptr")) == nil, "unionnewindex sigval.sival_ptr NULL")
    print("[ok] unionnewindex positive")
  end

  -- vecnewindex
  do
    local v = ffi.cdata(v4si_t)
    ffi.vecnewindex(v, 0, i32(1))
    ffi.vecnewindex(v, 1, i32(2))
    ffi.vecnewindex(v, 2, i32(3))
    ffi.vecnewindex(v, 3, i32(4))
    assert_eq(ffi.vecindex(v, 0), 1, "vecnewindex[0]")
    assert_eq(ffi.vecindex(v, 1), 2, "vecnewindex[1]")
    assert_eq(ffi.vecindex(v, 2), 3, "vecnewindex[2]")
    assert_eq(ffi.vecindex(v, 3), 4, "vecnewindex[3]")

    ffi.vecnewindex(v, 1, i32(99))
    assert_eq(ffi.vecindex(v, 1), 99, "vecnewindex overwrite")
    assert_eq(ffi.vecindex(v, 0), 1, "vecnewindex leaves[0]")
    print("[ok] vecnewindex positive")
  end

  -- Edge cases
  do
    local bytes = u8_arr(4)
    ffi.arrnewindex(bytes, 1, u8(255))
    ffi.arrnewindex(bytes, 2, u8(0xAB))
    ffi.arrnewindex(bytes, 3, u8(0))
    assert_eq(ffi.arrindex(bytes, 1), 255, "arrnewindex uint8 255")
    assert_eq(ffi.arrindex(bytes, 2), 0xAB, "arrnewindex uint8 0xAB")

    -- write cdata scalar into field
    local p = ffi.cdata(point2_t)
    ffi.structnewindex(p, "x", ffi.intcast(int32_t, 42))
    assert_eq(ffi.structindex(p, "x"), 42, "structnewindex from intcast cdata")

    -- zero indices / zero values
    local a = ffi.cdata(int4_t)
    ffi.arrnewindex(a, 0, i32(0))
    assert_eq(ffi.arrindex(a, 0), 0, "arrnewindex zero value")
    print("[ok] newindex edge cases")
  end

  -- Errors
  do
    local a = ffi.cdata(int4_t)
    local p = ffi.cdata(point2_t)
    local u = ffi.cdata(i32f32_t)
    local v = ffi.cdata(v4si_t)
    local one = i32(1)

    -- missing args
    assert_fails("FfiArrnewindexMissingArgs", ffi.arrnewindex, a)
    assert_fails("FfiArrnewindexMissingArgs", ffi.arrnewindex, a, 0)
    assert_fails("FfiStructnewindexMissingArgs", ffi.structnewindex, p)
    assert_fails("FfiStructnewindexMissingArgs", ffi.structnewindex, p, "x")
    assert_fails("FfiUnionnewindexMissingArgs", ffi.unionnewindex, u)
    assert_fails("FfiUnionnewindexMissingArgs", ffi.unionnewindex, u, "i")
    assert_fails("FfiVecnewindexMissingArgs", ffi.vecnewindex, v)
    assert_fails("FfiVecnewindexMissingArgs", ffi.vecnewindex, v, 0)

    -- value must be CData
    assert_fails("FfiArrnewindexValueExpectedCData", ffi.arrnewindex, a, 0, 1)
    assert_fails("FfiArrnewindexValueExpectedCData", ffi.arrnewindex, a, 0, "x")
    assert_fails("FfiArrnewindexValueExpectedCData", ffi.arrnewindex, a, 0, {})
    assert_fails("FfiStructnewindexValueExpectedCData", ffi.structnewindex, p, "x", 1)
    assert_fails("FfiStructnewindexValueExpectedCData", ffi.structnewindex, p, "x", {})
    assert_fails("FfiUnionnewindexValueExpectedCData", ffi.unionnewindex, u, "i", 1)
    assert_fails("FfiVecnewindexValueExpectedCData", ffi.vecnewindex, v, 0, 1)

    -- wrong cdata kind (value is valid CData so kind check runs)
    assert_fails("FfiArrnewindexNotArray", ffi.arrnewindex, p, 0, one)
    assert_fails("FfiStructnewindexNotStruct", ffi.structnewindex, a, "x", one)
    assert_fails("FfiUnionnewindexNotUnion", ffi.unionnewindex, p, "i", one)
    assert_fails("FfiVecnewindexNotVector", ffi.vecnewindex, a, 0, one)

    -- bad key types
    assert_fails("FfiArrnewindexKeyExpectedNumber", ffi.arrnewindex, a, "0", one)
    assert_fails("FfiStructnewindexKeyExpectedString", ffi.structnewindex, p, 0, one)
    assert_fails("FfiUnionnewindexKeyExpectedString", ffi.unionnewindex, u, 0, one)
    assert_fails("FfiVecnewindexKeyExpectedNumber", ffi.vecnewindex, v, "0", one)

    -- unknown field
    assert_fails("FfiStructnewindexFieldNotFound", ffi.structnewindex, p, "nope", one)
    assert_fails("FfiUnionnewindexFieldNotFound", ffi.unionnewindex, u, "nope", one)

    -- first arg not cdata
    assert_fails("FfiArrnewindexCdataExpectedCData", ffi.arrnewindex, {}, 0, one)
    assert_fails("FfiStructNewindexCdataExpectedCData", ffi.structnewindex, 1, "x", one)
    print("[ok] newindex error cases")
  end

  print("[ok] arrnewindex / structnewindex / unionnewindex / vecnewindex")
end
