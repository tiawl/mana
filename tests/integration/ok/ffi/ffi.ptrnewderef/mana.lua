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
  -- write through pointer
  do
    local cell = ffi.cdata(int32_t)
    local p = ffi.addressof(cell)
    ffi.ptrnewderef(p, i32(42))
    assert_eq(ffi.unwrap(cell), 42, "ptrnewderef writes through pointer")
    assert_eq(ffi.unwrap(ffi.ptrderef(p)), 42, "ptrderef reads back")

    ffi.ptrnewderef(p, i32(-99))
    assert_eq(ffi.unwrap(cell), -99, "ptrnewderef overwrite")
    print("[ok] ptrnewderef through addressof(scalar)")
  end

  -- scalar / float / pointer values
  do
    local si = ffi.cdata(int32_t)
    ffi.ptrnewderef(ffi.addressof(si), i32(-12345))
    assert_eq(ffi.unwrap(si), -12345, "ptrnewderef int32")

    local sf = ffi.cdata(float32_t)
    ffi.ptrnewderef(ffi.addressof(sf), f32(3.5))
    assert_near(ffi.unwrap(sf), 3.5, 1e-6, "ptrnewderef float32")

    local su = ffi.cdata(uint64_t)
    ffi.ptrnewderef(ffi.addressof(su), u64(0xFFFFFFFFFFFFFFFF))
    local got_u = ffi.unwrap(su)
    assert_true(got_u == 0xFFFFFFFFFFFFFFFF or tonumber(got_u) == 18446744073709551615,
      "ptrnewderef uint64 max")

    local vp = ffi.cdata(void_ptr_t)
    ffi.ptrnewderef(ffi.addressof(vp), ffi.NULL)
    assert_true(ffi.unwrap(vp) == nil, "ptrnewderef pointer NULL")

    local buf = u8_arr(4)
    ffi.arrnewindex(buf, 0, u8(0xAB))
    ffi.ptrnewderef(ffi.addressof(vp), ffi.addressof(buf))
    assert_true(cval(vp) ~= nil, "ptrnewderef pointer non-nil")
    print("[ok] ptrnewderef scalar / float / pointer values")
  end

  -- aggregate byte copy via addressof
  do
    local src = ffi.cdata(point2_t)
    ffi.structnewindex(src, "x", i32(11))
    ffi.structnewindex(src, "y", i32(22))
    local dst = ffi.cdata(point2_t)
    ffi.ptrnewderef(ffi.addressof(dst), src)
    assert_eq(ffi.structindex(dst, "x"), 11, "aggregate copy x")
    assert_eq(ffi.structindex(dst, "y"), 22, "aggregate copy y")
    ffi.structnewindex(src, "x", i32(99))
    assert_eq(ffi.structindex(dst, "x"), 11, "aggregate copy is independent")
    print("[ok] ptrnewderef aggregate copy")
  end

  -- element view write (arrindex returns child CData)
  do
    local arr = i32_arr(8)
    for i = 0, 7 do ffi.arrnewindex(arr, i, i32(i)) end
    local elem = ffi.arrindex(arr, 5)
    ffi.ptrnewderef(ffi.addressof(elem), i32(23))
    assert_eq(ffi.arrindex(arr, 5), 23, "ptrnewderef on element view mutates parent")
    assert_eq(ffi.arrindex(arr, 4), 4, "sibling element unchanged")
    print("[ok] ptrnewderef on array element view")
  end

  -- pset helper (common.lua) uses ptrnewderef
  do
    local arr = i32_arr(4)
    local p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
    pset(p, 0, i32(100))
    pset(p, 2, i32(200))
    assert_eq(pget(p, 0), 100, "pset[0]")
    assert_eq(pget(p, 2), 200, "pset[2]")
    assert_eq(ffi.arrindex(arr, 0), 100, "pset mutates backing[0]")
    assert_eq(ffi.arrindex(arr, 2), 200, "pset mutates backing[2]")
    print("[ok] pset via ptrnewderef")
  end

  -- Edge cases
  do
    local sc = ffi.cdata(int32_t)
    ffi.ptrnewderef(ffi.addressof(sc), i32(0))
    assert_eq(ffi.unwrap(sc), 0, "write 0")
    ffi.ptrnewderef(ffi.addressof(sc), i32(-1))
    assert_eq(ffi.unwrap(sc), -1, "write -1")
    ffi.ptrnewderef(ffi.addressof(sc), i32(0x7FFFFFFF))
    assert_eq(ffi.unwrap(sc), 0x7FFFFFFF, "write INT_MAX")

    local u8s = ffi.cdata(uint8_t)
    ffi.ptrnewderef(ffi.addressof(u8s), u8(255))
    assert_eq(ffi.unwrap(u8s), 255, "write uint8 255")

    local _f = ffi.cdata(float32_t)
    ffi.ptrnewderef(ffi.addressof(_f), f32(-0.0))
    local fv = ffi.unwrap(_f)
    assert_true(fv == 0.0 or fv == -0.0, "write -0.0 float")
    print("[ok] ptrnewderef edge cases")
  end

  -- Errors
  do
    local cell = ffi.cdata(int32_t)
    local p = ffi.addressof(cell)
    local one = i32(1)

    assert_fails("FfiPtrnewderefMissingArgs", ffi.ptrnewderef)
    assert_fails("FfiPtrnewderefMissingArgs", ffi.ptrnewderef, p)

    -- value must be CData
    assert_fails("FfiPtrnewderefValueExpectedCData", ffi.ptrnewderef, p, 1)
    assert_fails("FfiPtrnewderefValueExpectedCData", ffi.ptrnewderef, p, "x")
    assert_fails("FfiPtrnewderefValueExpectedCData", ffi.ptrnewderef, p, {})

    -- non-pointer cdata
    assert_fails("FfiPtrnewindexNotPointer", ffi.ptrnewderef, cell, one)
    assert_fails("FfiPtrnewindexNotPointer", ffi.ptrnewderef, ffi.cdata(point2_t), one)

    -- not cdata
    assert_fails("FfiPtrnewderefCdataExpectedCData", ffi.ptrnewderef, {}, one)
    assert_fails("FfiPtrnewderefCdataExpectedCData", ffi.ptrnewderef, 42, one)
    print("[ok] ptrnewderef error cases")
  end

  print("[ok] ffi.ptrnewderef")
end
