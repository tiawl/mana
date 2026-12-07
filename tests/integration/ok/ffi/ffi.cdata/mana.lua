dofile("../common.lua")

-- ffi.cdata(ct [, nelem]) allocates zero-filled storage.
--   - Fixed types: no second argument (initialisers are rejected).
--   - Incomplete array T[] and VLS (flexible-array struct): second argument is
--     the non-negative element count.
-- Initialisation from Lua values uses the dedicated helpers:
--   structfromtable / unionfromtable / arrfromtable / vecfromtable
--   intcast / floatcast / string / arrnewindex / structnewindex / ...

local function expected_failure(err_id, func, ...)
  local ok, err = pcall(func, ...)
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
  local uint8_8_t = ffi.ctype("types", "uint8_t[8]")
  local char16_t = ffi.ctype("libc", "char[16]")
  local char4_t = ffi.ctype("libc", "char[4]")
  local point2_2_t = ffi.ctype("types", "struct point2[2]")

  -- 1. Pure allocation: zero-filled, no initializer
  do
    local z = ffi.cdata(int32_t)
    assert_eq(ffi.unwrap(z), 0, "cdata(scalar) zero-initialized")

    local zarr = ffi.cdata(int4_t)
    for i = 0, 3 do
      assert_eq(ffi.arrindex(zarr, i), 0, "cdata(array) zero-init[" .. i .. "]")
    end

    local one_t = ffi.ctype("types", "int32_t[1]")
    local one = ffi.cdata(one_t)
    assert_eq(ffi.arrindex(one, 0), 0, "cdata(T[1]) zeroed")
    ffi.arrnewindex(one, 0, i32(123))
    assert_eq(ffi.arrindex(one, 0), 123, "cdata(T[1]) writable via arrnewindex")

    local big_t = ffi.ctype("types", "uint8_t[256]")
    local big = ffi.cdata(big_t)
    for i = 0, 255 do ffi.arrnewindex(big, i, u8(i % 256)) end
    assert_eq(ffi.arrindex(big, 0), 0, "cdata large array[0]")
    assert_eq(ffi.arrindex(big, 255), 255, "cdata large array[255]")

    local st = ffi.cdata(point2_t)
    assert_eq(ffi.structindex(st, "x"), 0, "cdata(struct) .x zeroed")
    assert_eq(ffi.structindex(st, "y"), 0, "cdata(struct) .y zeroed")

    local un = ffi.cdata(i32f32_t)
    assert_eq(ffi.unionindex(un, "i"), 0, "cdata(union) zeroed")

    print("[ok] ffi.cdata pure allocation / zero-fill")
  end

  -- 2. Initialisers on fixed types are rejected
  do
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int32_t, 42)
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, point2_t, { x = 1, y = 2 })
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int4_t, { 1, 2, 3, 4 })
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, i32f32_t, { i = 1 })
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int32_t, 1, 2) -- more than one extra
    print("[ok] ffi.cdata rejects initialisers on fixed types")
  end

  -- 3. Scalars: box with intcast / floatcast (not cdata+init)
  do
    local si = ffi.intcast(int32_t, 42)
    assert_eq(ffi.unwrap(si), 42, "intcast scalar int")

    local neg = ffi.intcast(int32_t, -7)
    assert_eq(ffi.unwrap(neg), -7, "intcast negative int")

    local _f = ffi.floatcast(float32_t, 3.5)
    assert_near(ffi.unwrap(_f), 3.5, 1e-6, "floatcast scalar float")

    local e = ffi.enumfromint(color_t, 4) -- COLOR_BLUE
    assert_eq(ffi.unwrap(e), 4, "intcast enum")
    print("[ok] scalar / enum via intcast / floatcast")
  end

  -- 4. Structs via structfromtable
  do
    local p = ffi.structfromtable(point2_t, { x = 10, y = -20 })
    assert_eq(ffi.structindex(p, "x"), 10, "structfromtable named x")
    assert_eq(ffi.structindex(p, "y"), -20, "structfromtable named y")

    local partial = ffi.structfromtable(point2_t, { x = 99 })
    assert_eq(ffi.structindex(partial, "x"), 99, "structfromtable partial x")
    assert_eq(ffi.structindex(partial, "y"), 0, "structfromtable partial y stays 0")

    local ignore = ffi.structfromtable(point2_t, { x = 1, y = 2, z = 999, junk = true })
    assert_eq(ffi.structindex(ignore, "x"), 1, "structfromtable ignores unknown keys (x)")
    assert_eq(ffi.structindex(ignore, "y"), 2, "structfromtable ignores unknown keys (y)")

    -- positional (1-based and 0-based)
    local p1 = ffi.structfromtable(point2_t, { 11, 22 })
    assert_eq(ffi.structindex(p1, "x"), 11, "structfromtable 1-based [1] -> x")
    assert_eq(ffi.structindex(p1, "y"), 22, "structfromtable 1-based [2] -> y")

    local p0 = ffi.structfromtable(point2_t, { [0] = 33, [1] = 44 })
    assert_eq(ffi.structindex(p0, "x"), 33, "structfromtable 0-based [0] -> x")
    assert_eq(ffi.structindex(p0, "y"), 44, "structfromtable 0-based [1] -> y")

    local p_stop = ffi.structfromtable(point2_t, { 55 })
    assert_eq(ffi.structindex(p_stop, "x"), 55, "structfromtable positional stops at nil (x)")
    assert_eq(ffi.structindex(p_stop, "y"), 0, "structfromtable positional stops at nil (y=0)")

    local empty = ffi.structfromtable(point2_t, {})
    assert_eq(ffi.structindex(empty, "x"), 0, "structfromtable {} x zero")
    assert_eq(ffi.structindex(empty, "y"), 0, "structfromtable {} y zero")
    print("[ok] structfromtable")
  end

  -- 5. Nested structs
  do
    local r = ffi.structfromtable(rect_t, {
      origin = { x = 1, y = 2 },
      width = 30,
      height = 40,
    })
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "x"), 1, "nested origin.x")
    assert_eq(ffi.structindex(ffi.structindex(r, "origin"), "y"), 2, "nested origin.y")
    assert_eq(ffi.structindex(r, "width"), 30, "nested width")
    assert_eq(ffi.structindex(r, "height"), 40, "nested height")

    local n = ffi.structfromtable(nested_t, {
      r = { origin = { x = 5, y = 6 }, width = 7, height = 8 },
      tag = 99,
    })
    assert_eq(ffi.structindex(ffi.structindex(ffi.structindex(n, "r"), "origin"), "x"), 5, "deep nested origin.x")
    assert_eq(ffi.structindex(n, "tag"), 99, "deep nested tag")
    print("[ok] nested structfromtable")
  end

  -- 6. Arrays via arrfromtable / arrnewindex
  do
    local a1 = ffi.arrfromtable(int4_t, { 10, 20, 30, 40 })
    assert_eq(ffi.arrindex(a1, 0), 10, "arrfromtable 1-based [0]")
    assert_eq(ffi.arrindex(a1, 3), 40, "arrfromtable 1-based [3]")

    local a0 = ffi.arrfromtable(int4_t, { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
    assert_eq(ffi.arrindex(a0, 0), 1, "arrfromtable 0-based [0]")
    assert_eq(ffi.arrindex(a0, 3), 4, "arrfromtable 0-based [3]")

    -- Partial: remaining stay zero
    local part = ffi.arrfromtable(int4_t, { 1, 2 })
    assert_eq(ffi.arrindex(part, 0), 1, "arrfromtable partial[0]")
    assert_eq(ffi.arrindex(part, 1), 2, "arrfromtable partial[1]")
    assert_eq(ffi.arrindex(part, 2), 0, "arrfromtable partial[2] zero")
    assert_eq(ffi.arrindex(part, 3), 0, "arrfromtable partial[3] zero")

    local empty = ffi.arrfromtable(int4_t, {})
    assert_eq(ffi.arrindex(empty, 0), 0, "arrfromtable {} stays zero")

    -- Scalar fill via arrnewindex loop (no more cdata(ct, scalar) repeat)
    local a = ffi.cdata(int4_t)
    for i = 0, 3 do ffi.arrnewindex(a, i, i32(7)) end
    assert_eq(ffi.arrindex(a, 0), 7, "arrnewindex fill[0]")
    assert_eq(ffi.arrindex(a, 3), 7, "arrnewindex fill[3]")
    print("[ok] arrfromtable / arrnewindex")
  end

  -- 7. Array of structs
  do
    local arr = ffi.arrfromtable(point2_2_t, { { x = 1, y = 2 }, { x = 3, y = 4 } })
    assert_eq(ffi.structindex(ffi.arrindex(arr, 0), "x"), 1, "array-of-struct[0].x")
    assert_eq(ffi.structindex(ffi.arrindex(arr, 0), "y"), 2, "array-of-struct[0].y")
    assert_eq(ffi.structindex(ffi.arrindex(arr, 1), "x"), 3, "array-of-struct[1].x")
    assert_eq(ffi.structindex(ffi.arrindex(arr, 1), "y"), 4, "array-of-struct[1].y")
    print("[ok] arrfromtable of structs")
  end

  -- 8. Char / byte arrays: allocate then fill (no string init on cdata)
  do
    local function fill_bytes(arr, n, s)
      local lim = math.min(#s, n)
      for i = 1, lim do
        ffi.arrnewindex(arr, i - 1, ch(string.byte(s, i)))
      end
      if lim < n then ffi.arrnewindex(arr, lim, i32(0)) end
      return arr
    end

    local s = fill_bytes(ffi.cdata(char16_t), 16, "hello")
    assert_eq(ffi.stringfromarr(s), "hello", "char[] filled from string")

    local short = fill_bytes(ffi.cdata(char4_t), 4, "ab")
    assert_eq(ffi.stringfromarr(short), "ab", "char[4] short string")

    local trunc = fill_bytes(ffi.cdata(char4_t), 4, "abcdef")
    assert_eq(ffi.arrindex(trunc, 0), string.byte("a"), "char[4] trunc[0]")
    assert_eq(ffi.arrindex(trunc, 3), string.byte("d"), "char[4] trunc[3]")

    local b = ffi.arrfromtable(uint8_8_t, { 0, 1, 2, 255, 128, 0, 0, 0 })
    assert_eq(ffi.arrindex(b, 0), 0, "uint8 table[0]")
    assert_eq(ffi.arrindex(b, 3), 255, "uint8 table[3]")
    assert_eq(ffi.arrindex(b, 4), 128, "uint8 table[4]")
    print("[ok] char/byte arrays via arrnewindex / arrfromtable")
  end

  -- 9. Unions via unionfromtable
  do
    local un = ffi.unionfromtable(i32f32_t, { i = 123 })
    assert_eq(ffi.unionindex(un, "i"), 123, "unionfromtable named i")

    local uf = ffi.unionfromtable(i32f32_t, { f = 1.0 })
    assert_near(ffi.unionindex(uf, "f"), 1.0, 1e-6, "unionfromtable named f")

    -- scalar into first field: allocate + write through addressof
    local _u = ffi.cdata(i32f32_t)
    ffi.unionnewindex(_u, "i", i32(0x3F800000))
    assert_eq(ffi.unionindex(_u, "i"), 0x3F800000, "union first-field write via ptrnewderef")
    print("[ok] unionfromtable / union first-field write")
  end

  -- 10. Struct containing fixed array member
  do
    local w = ffi.structfromtable(with_array_t, { len = 4, data = { 10, 20, 30, 40 } })
    assert_eq(ffi.structindex(w, "len"), 4, "with_array.len")
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 0), 10, "with_array.data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(w, "data"), 3), 40, "with_array.data[3]")

    local w2 = ffi.structfromtable(with_array_t, { len = 2, data = { 5 } })
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 0), 5, "with_array.data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 1), 5, "with_array.data[1] (single-element repeat)")
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 2), 5, "with_array.data[2] (single-element repeat)")
    assert_eq(ffi.arrindex(ffi.structindex(w2, "data"), 3), 5, "with_array.data[3] (single-element repeat)")
    print("[ok] structfromtable with array member")
  end

  -- 11. Runtime-sized fixed array ctype (string form "T[n]")
  do
    local n = 4
    local dyn_t = ffi.ctype("types", "int32_t[" .. tostring(n) .. "]")
    local a = ffi.arrfromtable(dyn_t, { 1, 2, 3, 4 })
    assert_eq(ffi.arrindex(a, 0), 1, "runtime int[n][0]")
    assert_eq(ffi.arrindex(a, 3), 4, "runtime int[n][3]")
    assert_eq(ffi.runtimesizeof(a), 4 * n, "runtime int[n] sizeof")
    print("[ok] runtime-sized fixed array ctype")
  end

  -- 12. Aggregate copy via ptrnewderef(addressof(dst), src)
  do
    local src = ffi.structfromtable(point2_t, { x = 50, y = 60 })
    local dst = ffi.cdata(point2_t)
    ffi.ptrnewderef(ffi.addressof(dst), src)
    assert_eq(ffi.structindex(dst, "x"), 50, "aggregate copy x")
    assert_eq(ffi.structindex(dst, "y"), 60, "aggregate copy y")
    ffi.structnewindex(dst, "x", i32(1))
    assert_eq(ffi.structindex(src, "x"), 50, "aggregate copy is independent")
    print("[ok] aggregate copy via ptrnewderef(addressof)")
  end

  -- 13. tablefrom* reverse path
  do
    local p = ffi.structfromtable(point2_t, { x = 7, y = 8 })
    local t = ffi.tablefromstruct(p)
    assert_eq(t.x, 7, "tablefromstruct .x")
    assert_eq(t.y, 8, "tablefromstruct .y")

    local a = ffi.arrfromtable(int4_t, { 1, 2, 3, 4 })
    local ta = ffi.tablefromarr(a)
    assert_eq(ta[0], 1, "tablefromarr[0]")
    assert_eq(ta[3], 4, "tablefromarr[3]")
    print("[ok] tablefromstruct / tablefromarr")
  end

  -- 14. VLA: incomplete array T[] requires nelem
  do
    ffi.namespace("cdata_vla")
    ffi.cdef("cdata_vla", [[
      typedef int int32_t;
      typedef int32_t int_array[];
    ]])
    local vla_t = ffi.ctype("cdata_vla", "int_array")
    assert_eq(ffi.staticsizeof(vla_t), 0, "sizeof(VLA) == 0")

    expected_failure("FfiCdataVlaNeedsLen", ffi.cdata, vla_t)
    expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, "4")
    expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, vla_t, -1)

    local a0 = ffi.cdata(vla_t, 0)
    assert_true(a0 ~= nil, "cdata(VLA, 0) allocates")

    local n = 5
    local a = ffi.cdata(vla_t, n)
    assert_true(a ~= nil, "cdata(VLA, n) allocates")
    for i = 0, n - 1 do
      assert_eq(ffi.arrindex(a, i), 0, "VLA zero-init[" .. i .. "]")
      ffi.arrnewindex(a, i, i32((i + 1) * 10))
    end
    assert_eq(ffi.arrindex(a, 0), 10, "VLA[0] after write")
    assert_eq(ffi.arrindex(a, 4), 50, "VLA[4] after write")
    print("[ok] VLA ffi.cdata(ct, nelem)")
  end

  -- 15. VLS: flexible-array struct requires nelem
  do
    ffi.namespace("cdata_vls")
    ffi.cdef("cdata_vls", [[
      typedef int int32_t;
      struct flex {
        int32_t len;
        int32_t data[];
      };
    ]])
    local flex_t = ffi.ctype("cdata_vls", "struct flex")
    assert_eq(ffi.staticsizeof(flex_t), 4, "sizeof(struct flex) == prefix")

    expected_failure("FfiCdataVlaNeedsLen", ffi.cdata, flex_t)
    expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, flex_t, -2)

    local s0 = ffi.cdata(flex_t, 0)
    assert_true(s0 ~= nil, "cdata(VLS, 0)")
    ffi.structnewindex(s0, "len", i32(0))
    assert_eq(ffi.structindex(s0, "len"), 0, "VLS len field")

    local n = 4
    local s = ffi.cdata(flex_t, n)
    ffi.structnewindex(s, "len", i32(n))
    for i = 0, n - 1 do
      ffi.arrnewindex(ffi.structindex(s, "data"), i, i32(i * 3))
    end
    assert_eq(ffi.structindex(s, "len"), n, "VLS len")
    assert_eq(ffi.arrindex(ffi.structindex(s, "data"), 0), 0, "VLS data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(s, "data"), 3), 9, "VLS data[3]")
    print("[ok] VLS ffi.cdata(ct, nelem)")
  end

  print("[ok] ffi.cdata (allocate-only + VLA/VLS + fromtable helpers)")
end
