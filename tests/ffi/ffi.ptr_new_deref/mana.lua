dofile("../common.lua")

function build:testSuite()
  -- write through pointer
  do
    local cell = mana.ffi.cdata(int32_t)
    local p = mana.ffi.address_of(cell)
    mana.ffi.ptr_new_deref(p, i32(42))
    assert_eq(mana.ffi.number_from_int(cell), 42, "ptr_new_deref writes through pointer")
    assert_eq(mana.ffi.number_from_int(mana.ffi.ptr_deref(p)), 42, "ptr_deref reads back")

    mana.ffi.ptr_new_deref(p, i32(-99))
    assert_eq(mana.ffi.number_from_int(cell), -99, "ptr_new_deref overwrite")
    io.stderr:write("[ok] ptr_new_deref through address_of(scalar)\n")
  end

  -- scalar / float / pointer values
  do
    local si = mana.ffi.cdata(int32_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(si), i32(-12345))
    assert_eq(mana.ffi.number_from_int(si), -12345, "ptr_new_deref int32")

    local sf = mana.ffi.cdata(float32_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(sf), f32(3.5))
    assert_near(mana.ffi.number_from_float(sf), 3.5, 1e-6, "ptr_new_deref float32")

    local su = mana.ffi.cdata(uint64_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(su), u64(0xFFFFFFFFFFFFFFFF))
    local got_u = mana.ffi.number_from_int(su)
    assert_true(got_u == 0xFFFFFFFFFFFFFFFF or tonumber(got_u) == 18446744073709551615,
      "ptr_new_deref uint64 max")

    local vp = mana.ffi.cdata(void_ptr_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(vp), mana.ffi.NULL)
    assert_true(mana.ffi.nil_from_nullptr(vp) == nil, "ptr_new_deref pointer NULL")

    local buf = u8_arr(4)
    mana.ffi.arr_new_index(buf, 0, u8(0xAB))
    mana.ffi.ptr_new_deref(mana.ffi.address_of(vp), mana.ffi.address_of(buf))
    assert_true(cval(vp) ~= nil, "ptr_new_deref pointer non-nil")
    io.stderr:write("[ok] ptr_new_deref scalar / float / pointer values\n")
  end

  -- aggregate byte copy via address_of
  do
    local src = mana.ffi.cdata(point2_t)
    mana.ffi.struct_new_index(src, "x", i32(11))
    mana.ffi.struct_new_index(src, "y", i32(22))
    local dst = mana.ffi.cdata(point2_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(dst), src)
    assert_eq(mana.ffi.struct_index(dst, "x"), 11, "aggregate copy x")
    assert_eq(mana.ffi.struct_index(dst, "y"), 22, "aggregate copy y")
    mana.ffi.struct_new_index(src, "x", i32(99))
    assert_eq(mana.ffi.struct_index(dst, "x"), 11, "aggregate copy is independent")
    io.stderr:write("[ok] ptr_new_deref aggregate copy\n")
  end

  -- element view write (arr_index returns child CData)
  do
    local arr = i32_arr(8)
    for i = 0, 7 do mana.ffi.arr_new_index(arr, i, i32(i)) end
    local elem = mana.ffi.arr_index(arr, 5)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(elem), i32(23))
    assert_eq(mana.ffi.arr_index(arr, 5), 23, "ptr_new_deref on element view mutates parent")
    assert_eq(mana.ffi.arr_index(arr, 4), 4, "sibling element unchanged")
    io.stderr:write("[ok] ptr_new_deref on array element view\n")
  end

  -- pset helper (common.lua) uses ptr_new_deref
  do
    local arr = i32_arr(4)
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    pset(p, 0, i32(100))
    pset(p, 2, i32(200))
    assert_eq(pget(p, 0), 100, "pset[0]")
    assert_eq(pget(p, 2), 200, "pset[2]")
    assert_eq(mana.ffi.arr_index(arr, 0), 100, "pset mutates backing[0]")
    assert_eq(mana.ffi.arr_index(arr, 2), 200, "pset mutates backing[2]")
    io.stderr:write("[ok] pset via ptr_new_deref\n")
  end

  -- Edge cases
  do
    local sc = mana.ffi.cdata(int32_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(sc), i32(0))
    assert_eq(mana.ffi.number_from_int(sc), 0, "write 0")
    mana.ffi.ptr_new_deref(mana.ffi.address_of(sc), i32(-1))
    assert_eq(mana.ffi.number_from_int(sc), -1, "write -1")
    mana.ffi.ptr_new_deref(mana.ffi.address_of(sc), i32(0x7FFFFFFF))
    assert_eq(mana.ffi.number_from_int(sc), 0x7FFFFFFF, "write INT_MAX")

    local u8s = mana.ffi.cdata(uint8_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(u8s), u8(255))
    assert_eq(mana.ffi.number_from_int(u8s), 255, "write uint8 255")

    local _f = mana.ffi.cdata(float32_t)
    mana.ffi.ptr_new_deref(mana.ffi.address_of(_f), f32(-0.0))
    local fv = mana.ffi.number_from_float(_f)
    assert_true(fv == 0.0 or fv == -0.0, "write -0.0 float")
    io.stderr:write("[ok] ptr_new_deref edge cases\n")
  end

  -- Errors
  do
    local cell = mana.ffi.cdata(int32_t)
    local p = mana.ffi.address_of(cell)
    local one = i32(1)

    assert_fails("FfiPtrnewderefMissingArgs", mana.ffi.ptr_new_deref)
    assert_fails("FfiPtrnewderefMissingArgs", mana.ffi.ptr_new_deref, p)

    -- value must be CData
    assert_fails("FfiPtrnewderefValueExpectedCData", mana.ffi.ptr_new_deref, p, 1)
    assert_fails("FfiPtrnewderefValueExpectedCData", mana.ffi.ptr_new_deref, p, "x")
    assert_fails("FfiPtrnewderefValueExpectedCData", mana.ffi.ptr_new_deref, p, {})

    -- non-pointer cdata
    assert_fails("FfiPtrnewindexNotPointer", mana.ffi.ptr_new_deref, cell, one)
    assert_fails("FfiPtrnewindexNotPointer", mana.ffi.ptr_new_deref, mana.ffi.cdata(point2_t), one)

    -- not cdata
    assert_fails("FfiPtrnewderefCdataExpectedCData", mana.ffi.ptr_new_deref, {}, one)
    assert_fails("FfiPtrnewderefCdataExpectedCData", mana.ffi.ptr_new_deref, 42, one)

    -- NULL pointer store / load
    local null_p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.NULL)
    assert_fails("FfiCdataItemNullPointer", function() return mana.ffi.ptr_deref(null_p) end)
    assert_fails("FfiCdataItemNullPointer", function() mana.ffi.ptr_new_deref(null_p, i32(1)) end)
    io.stderr:write("[ok] ptr_new_deref error cases\n")
  end

  io.stderr:write("[ok] mana.ffi.ptr_new_deref\n")
end
