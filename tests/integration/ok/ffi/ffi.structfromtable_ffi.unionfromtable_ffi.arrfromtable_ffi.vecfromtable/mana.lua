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
  local uint8_8_t = ffi.ctype("types", "uint8_t[8]")

  -- structfromtable
  do
    local p = ffi.structfromtable(point2_t, { x = 10, y = -20 })
    assert_eq(ffi.structindex(p, "x"), 10, "structfromtable named x")
    assert_eq(ffi.structindex(p, "y"), -20, "structfromtable named y")

    local partial = ffi.structfromtable(point2_t, { x = 99 })
    assert_eq(ffi.structindex(partial, "x"), 99, "partial x")
    assert_eq(ffi.structindex(partial, "y"), 0, "partial y stays 0")

    local ignore = ffi.structfromtable(point2_t, { x = 1, y = 2, z = 999, junk = true })
    assert_eq(ffi.structindex(ignore, "x"), 1, "ignores unknown keys x")
    assert_eq(ffi.structindex(ignore, "y"), 2, "ignores unknown keys y")

    local p1 = ffi.structfromtable(point2_t, { 11, 22 })
    assert_eq(ffi.structindex(p1, "x"), 11, "positional 1-based x")
    assert_eq(ffi.structindex(p1, "y"), 22, "positional 1-based y")

    local p0 = ffi.structfromtable(point2_t, { [0] = 33, [1] = 44 })
    assert_eq(ffi.structindex(p0, "x"), 33, "positional 0-based x")
    assert_eq(ffi.structindex(p0, "y"), 44, "positional 0-based y")

    local p_stop = ffi.structfromtable(point2_t, { 55 })
    assert_eq(ffi.structindex(p_stop, "x"), 55, "stops at nil x")
    assert_eq(ffi.structindex(p_stop, "y"), 0, "stops at nil y")

    local empty = ffi.structfromtable(point2_t, {})
    assert_eq(ffi.structindex(empty, "x"), 0, "empty table x")
    assert_eq(ffi.structindex(empty, "y"), 0, "empty table y")

    local r = ffi.structfromtable(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(ffi.structindex(r, "width"), 30, "nested width")

    local w = ffi.structfromtable(with_array_t, { len = 4, data = { 10, 20, 30, 40 } })
    assert_eq(ffi.structindex(w, "len"), 4, "with_array.len")
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 0), 10, "with_array.data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 3), 40, "with_array.data[3]")

    -- single-element array field is repeated
    local w2 = ffi.structfromtable(with_array_t, { len = 2, data = { 5 } })
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 0), 5, "repeat data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 3), 5, "repeat data[3]")
    print("[ok] structfromtable positive")
  end

  -- unionfromtable
  do
    local un = ffi.unionfromtable(i32f32_t, { i = 123 })
    assert_eq(ffi.unionindex(un, "i"), 123, "unionfromtable i")

    local uf = ffi.unionfromtable(i32f32_t, { f = 1.0 })
    assert_near(ffi.unionindex(uf, "f"), 1.0, 1e-6, "unionfromtable f")

    local sv = ffi.unionfromtable(sigval_t, { sival_int = 42 })
    assert_eq(ffi.unionindex(sv, "sival_int"), 42, "unionfromtable sigval")
    print("[ok] unionfromtable positive")
  end

  -- arrfromtable
  do
    local a1 = ffi.arrfromtable(int4_t, { 10, 20, 30, 40 })
    assert_eq(ffi.arrindex(a1, 0), 10, "arrfromtable 1-based[0]")
    assert_eq(ffi.arrindex(a1, 3), 40, "arrfromtable 1-based[3]")

    local a0 = ffi.arrfromtable(int4_t, { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
    assert_eq(ffi.arrindex(a0, 0), 1, "arrfromtable 0-based[0]")
    assert_eq(ffi.arrindex(a0, 3), 4, "arrfromtable 0-based[3]")

    local part = ffi.arrfromtable(int4_t, { 1, 2 })
    assert_eq(ffi.arrindex(part, 0), 1, "partial[0]")
    assert_eq(ffi.arrindex(part, 1), 2, "partial[1]")
    assert_eq(ffi.arrindex(part, 2), 0, "partial[2] zero")
    assert_eq(ffi.arrindex(part, 3), 0, "partial[3] zero")

    local empty = ffi.arrfromtable(int4_t, {})
    assert_eq(ffi.arrindex(empty, 0), 0, "empty stays zero")

    -- single element repeated
    local rep = ffi.arrfromtable(int4_t, { 5 })
    assert_eq(ffi.arrindex(rep, 0), 5, "repeat[0]")
    assert_eq(ffi.arrindex(rep, 3), 5, "repeat[3]")

    local arr = ffi.arrfromtable(point2_2_t, { { x = 1, y = 2 }, { x = 3, y = 4 } })
    assert_eq(ffi.structindex(ffi.arrindex(arr, 0), "x"), 1, "array-of-struct[0].x")
    assert_eq(ffi.structindex(ffi.arrindex(arr, 1), "y"), 4, "array-of-struct[1].y")

    local b = ffi.arrfromtable(uint8_8_t, { 0, 1, 2, 255, 128, 0, 0, 0 })
    assert_eq(ffi.arrindex(b, 3), 255, "uint8[3]")
    assert_eq(ffi.arrindex(b, 4), 128, "uint8[4]")
    print("[ok] arrfromtable positive")
  end

  -- vecfromtable
  do
    local v = ffi.vecfromtable(v4si_t, { 1, 2, 3, 4 })
    assert_eq(ffi.vecindex(v, 0), 1, "vecfromtable[0]")
    assert_eq(ffi.vecindex(v, 1), 2, "vecfromtable[1]")
    assert_eq(ffi.vecindex(v, 2), 3, "vecfromtable[2]")
    assert_eq(ffi.vecindex(v, 3), 4, "vecfromtable[3]")

    local v0 = ffi.vecfromtable(v4si_t, { [0] = 10, [1] = 20, [2] = 30, [3] = 40 })
    assert_eq(ffi.vecindex(v0, 0), 10, "vecfromtable 0-based[0]")
    assert_eq(ffi.vecindex(v0, 3), 40, "vecfromtable 0-based[3]")

    local vf = ffi.vecfromtable(v4sf_t, { 1.0, 2.5, -3.0, 0.0 })
    assert_near(ffi.vecindex(vf, 0), 1.0, 1e-6, "vecfromtable float[0]")
    assert_near(ffi.vecindex(vf, 1), 2.5, 1e-6, "vecfromtable float[1]")
    assert_near(ffi.vecindex(vf, 2), -3.0, 1e-6, "vecfromtable float[2]")
    print("[ok] vecfromtable positive")
  end

  -- Edge: VLA via arrfromtable (length from table)
  do
    ffi.namespace("fromtable_vla")
    ffi.cdef("fromtable_vla", [[
      typedef int int32_t;
      typedef int32_t int_array[];
    ]])
    local vla_t = ffi.ctype("fromtable_vla", "int_array")
    local a = ffi.arrfromtable(vla_t, { 1, 2, 3 })
    assert_eq(ffi.arrindex(a, 0), 1, "VLA arrfromtable[0]")
    assert_eq(ffi.arrindex(a, 2), 3, "VLA arrfromtable[2]")
    print("[ok] arrfromtable VLA edge")
  end

  -- Errors
  do
    assert_fails("FfiStructFromTableMissingArgs", ffi.structfromtable)
    assert_fails("FfiStructFromTableMissingArgs", ffi.structfromtable, point2_t)
    assert_fails("FfiStructFromTableBadCtype", ffi.structfromtable, 1, {})
    assert_fails("FfiStructFromTableBadTable", ffi.structfromtable, point2_t, 1)
    assert_fails("FfiStructFromTableNotStruct", ffi.structfromtable, int32_t, {})
    assert_fails("FfiStructFromTableNotStruct", ffi.structfromtable, int4_t, {})

    assert_fails("FfiUnionFromTableMissingArgs", ffi.unionfromtable)
    assert_fails("FfiUnionFromTableBadCtype", ffi.unionfromtable, "u", {})
    assert_fails("FfiUnionFromTableBadTable", ffi.unionfromtable, i32f32_t, 0)
    assert_fails("FfiUnionFromTableNotUnion", ffi.unionfromtable, point2_t, {})

    assert_fails("FfiArrayFromTableMissingArgs", ffi.arrfromtable)
    assert_fails("FfiArrayFromTableBadCtype", ffi.arrfromtable, 1, {})
    assert_fails("FfiArrayFromTableBadTable", ffi.arrfromtable, int4_t, "x")
    assert_fails("FfiArrayFromTableNotArray", ffi.arrfromtable, point2_t, {})

    assert_fails("FfiVecFromTableMissingArgs", ffi.vecfromtable)
    assert_fails("FfiVecFromTableBadCtype", ffi.vecfromtable, true, {})
    assert_fails("FfiVecFromTableBadTable", ffi.vecfromtable, v4si_t, 1)
    assert_fails("FfiVecFromTableNotVector", ffi.vecfromtable, int4_t, {})
    print("[ok] fromtable error cases")
  end

  print("[ok] structfromtable / unionfromtable / arrfromtable / vecfromtable")
end
