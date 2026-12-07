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

  -- tablefromstruct
  do
    local p = ffi.structfromtable(point2_t, { x = 7, y = 8 })
    local t = ffi.tablefromstruct(p)
    assert_eq(t.x, 7, "tablefromstruct .x")
    assert_eq(t.y, 8, "tablefromstruct .y")
    assert_true(type(t) == "table", "tablefromstruct returns table")

    local r = ffi.structfromtable(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    local tr = ffi.tablefromstruct(r)
    assert_eq(tr.width, 30, "tablefromstruct nested width")
    assert_eq(tr.height, 40, "tablefromstruct nested height")
    assert_true(type(tr.origin) == "table", "tablefromstruct nested origin is table")
    assert_eq(tr.origin.x, 1, "tablefromstruct nested origin.x")
    assert_eq(tr.origin.y, 2, "tablefromstruct nested origin.y")

    local empty = ffi.cdata(point2_t)
    local te = ffi.tablefromstruct(empty)
    assert_eq(te.x, 0, "tablefromstruct zeroed x")
    assert_eq(te.y, 0, "tablefromstruct zeroed y")
    print("[ok] tablefromstruct positive")
  end

  -- tablefromunion
  do
    local un = ffi.unionfromtable(i32f32_t, { i = 123 })
    local t = ffi.tablefromunion(un)
    assert_true(type(t) == "table", "tablefromunion returns table")
    -- union table exposes the first / active member representation
    assert_true(t.i ~= nil or t.f ~= nil, "tablefromunion has a member")
    if t.i ~= nil then
      assert_eq(t.i, 123, "tablefromunion .i")
    end
    print("[ok] tablefromunion positive")
  end

  -- tablefromarr
  do
    local a = ffi.arrfromtable(int4_t, { 1, 2, 3, 4 })
    local ta = ffi.tablefromarr(a)
    assert_true(type(ta) == "table", "tablefromarr returns table")
    assert_eq(ta[0], 1, "tablefromarr[0]")
    assert_eq(ta[1], 2, "tablefromarr[1]")
    assert_eq(ta[2], 3, "tablefromarr[2]")
    assert_eq(ta[3], 4, "tablefromarr[3]")

    local zero = ffi.cdata(int4_t)
    local tz = ffi.tablefromarr(zero)
    assert_eq(tz[0], 0, "tablefromarr zeroed[0]")
    assert_eq(tz[3], 0, "tablefromarr zeroed[3]")

    local arr = ffi.arrfromtable(
      ffi.ctype("types", "struct point2[2]"),
      { { x = 1, y = 2 }, { x = 3, y = 4 } }
    )
    local ts = ffi.tablefromarr(arr)
    assert_true(type(ts[0]) == "table", "tablefromarr of structs[0] is table")
    assert_eq(ts[0].x, 1, "tablefromarr of structs[0].x")
    assert_eq(ts[1].y, 4, "tablefromarr of structs[1].y")
    print("[ok] tablefromarr positive")
  end

  -- tablefromvec
  do
    local v = ffi.vecfromtable(v4si_t, { 10, 20, 30, 40 })
    local t = ffi.tablefromvec(v)
    assert_true(type(t) == "table", "tablefromvec returns table")
    assert_eq(t[0], 10, "tablefromvec[0]")
    assert_eq(t[1], 20, "tablefromvec[1]")
    assert_eq(t[2], 30, "tablefromvec[2]")
    assert_eq(t[3], 40, "tablefromvec[3]")

    local vf = ffi.vecfromtable(v4sf_t, { 1.5, -2.0, 0.0, 3.25 })
    local tf = ffi.tablefromvec(vf)
    assert_near(tf[0], 1.5, 1e-6, "tablefromvec float[0]")
    assert_near(tf[1], -2.0, 1e-6, "tablefromvec float[1]")
    print("[ok] tablefromvec positive")
  end

  -- Round-trip edges
  do
    local p = ffi.structfromtable(point2_t, { x = -1, y = 0 })
    local t = ffi.tablefromstruct(p)
    local p2 = ffi.structfromtable(point2_t, t)
    assert_eq(ffi.structindex(p2, "x"), -1, "round-trip struct x")
    assert_eq(ffi.structindex(p2, "y"), 0, "round-trip struct y")

    local a = ffi.arrfromtable(int4_t, { 9, 8, 7, 6 })
    local ta = ffi.tablefromarr(a)
    local a2 = ffi.arrfromtable(int4_t, ta)
    assert_eq(ffi.arrindex(a2, 0), 9, "round-trip arr[0]")
    assert_eq(ffi.arrindex(a2, 3), 6, "round-trip arr[3]")

    local v = ffi.vecfromtable(v4si_t, { 1, 0, -1, 2 })
    local tv = ffi.tablefromvec(v)
    local v2 = ffi.vecfromtable(v4si_t, tv)
    assert_eq(ffi.vecindex(v2, 0), 1, "round-trip vec[0]")
    assert_eq(ffi.vecindex(v2, 2), -1, "round-trip vec[2]")
    print("[ok] tablefrom* round-trip edges")
  end

  -- Errors
  do
    local p = ffi.cdata(point2_t)
    local a = ffi.cdata(int4_t)
    local u = ffi.cdata(i32f32_t)
    local v = ffi.cdata(v4si_t)

    assert_fails("FfiTableFromStructMissingArg", ffi.tablefromstruct)
    assert_fails("FfiTableFromStructBadArg", ffi.tablefromstruct, 1)
    assert_fails("FfiTableFromStructNotStruct", ffi.tablefromstruct, a)
    assert_fails("FfiTableFromStructNotStruct", ffi.tablefromstruct, u)

    assert_fails("FfiTableFromUnionMissingArg", ffi.tablefromunion)
    assert_fails("FfiTableFromUnionBadArg", ffi.tablefromunion, "u")
    assert_fails("FfiTableFromUnionNotUnion", ffi.tablefromunion, p)

    assert_fails("FfiTableFromArrayMissingArg", ffi.tablefromarr)
    assert_fails("FfiTableFromArrayBadArg", ffi.tablefromarr, {})
    assert_fails("FfiTableFromArrayNotArray", ffi.tablefromarr, p)
    assert_fails("FfiTableFromArrayNotArray", ffi.tablefromarr, v)

    assert_fails("FfiTableFromVecMissingArg", ffi.tablefromvec)
    assert_fails("FfiTableFromVecBadArg", ffi.tablefromvec, true)
    assert_fails("FfiTableFromVecNotVector", ffi.tablefromvec, a)
    print("[ok] tablefrom* error cases")
  end

  print("[ok] tablefromstruct / tablefromunion / tablefromarr / tablefromvec")
end
