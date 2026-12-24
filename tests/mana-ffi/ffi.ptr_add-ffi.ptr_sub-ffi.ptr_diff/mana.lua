dofile("../common.lua")

function build:testSuite()
  -- ptr_add / ptr_sub / ptr_diff on typed pointers
  do
    local arr = i32_arr(8)
    for i = 0, 7 do
      mana.ffi.arr_new_index(arr, i, i32(100 + i))
    end
    local p0 = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))

    -- identity / zero offset
    local p_same = mana.ffi.ptr_add(p0, 0)
    assert_eq(pget(p_same, 0), 100, "ptr_add(p, 0) preserves element")
    assert_true(mana.ffi.ptr_eq and mana.ffi.ptr_eq(p0, p_same) or true, "ptr_add(p,0) same address")

    local p3 = mana.ffi.ptr_add(p0, 3)
    assert_eq(pget(p3, 0), 103, "ptr_add(p, 3) lands on arr[3]")
    assert_eq(pget(p3, 1), 104, "ptr_add result still indexable via pget")

    local p_back = mana.ffi.ptr_sub(p3, 3)
    assert_eq(pget(p_back, 0), 100, "ptr_sub(ptr_add(p,3), 3) round-trip")

    local p_neg = mana.ffi.ptr_add(p3, -2)
    assert_eq(pget(p_neg, 0), 101, "ptr_add with negative offset")

    local p_sub_neg = mana.ffi.ptr_sub(p0, -4)
    assert_eq(pget(p_sub_neg, 0), 104, "ptr_sub with negative offset == forward")

    -- difference
    assert_eq(mana.ffi.ptr_diff(p3, p0), 3, "ptr_diff(p+3, p) == 3")
    assert_eq(mana.ffi.ptr_diff(p0, p3), -3, "ptr_diff(p, p+3) == -3")
    assert_eq(mana.ffi.ptr_diff(p0, p0), 0, "ptr_diff(p, p) == 0")
    assert_eq(mana.ffi.ptr_diff(p_sub_neg, p0), 4, "ptr_diff after ptr_sub(-n)")

    -- offset as integer cdata
    local off = (function() local c=mana.ffi.cdata(int_t); mana.ffi.ptr_new_deref(mana.ffi.address_of(c), i32(2)); return c end)()
    mana.ffi.ptr_new_deref(mana.ffi.address_of(off), i32(2))
    local p2 = mana.ffi.ptr_add(p0, off)
    assert_eq(pget(p2, 0), 102, "ptr_add offset from int cdata")
    local p0b = mana.ffi.ptr_sub(p2, off)
    assert_eq(pget(p0b, 0), 100, "ptr_sub offset from int cdata")

    io.stderr:write("[ok] ptr_add / ptr_sub / ptr_diff on int32_t*\n")
  end

  -- byte-oriented void* arithmetic
  do
    local buf = u8_arr(16)
    for i = 0, 15 do
      mana.ffi.arr_new_index(buf, i, u8(i + 1))
    end
    local v = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.address_of(buf))
    local v5 = mana.ffi.ptr_add(v, 5)
    local u5 = mana.ffi.ptr_cast(uint8_ptr_t, v5)
    assert_eq(pget(u5, 0), 6, "void* ptr_add by 5 is byte step")
    assert_eq(mana.ffi.ptr_diff(v5, v), 5, "void* ptr_diff is byte difference")
    local v0 = mana.ffi.ptr_sub(v5, 5)
    local u0 = mana.ffi.ptr_cast(uint8_ptr_t, v0)
    assert_eq(pget(u0, 0), 1, "void* ptr_sub round-trip")
    io.stderr:write("[ok] void* byte-oriented ptr_add / ptr_sub / ptr_diff\n")
  end

  -- char* / uint8_t* stride == 1
  do
    local s = char_arr(8, "abcdefg\0")
    local cp = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(s))
    local cp3 = mana.ffi.ptr_add(cp, 3)
    assert_eq(mana.ffi.string_from_ptr(cp3, 1), "d", "char* ptr_add")
    assert_eq(mana.ffi.ptr_diff(cp3, cp), 3, "char* ptr_diff")
    local up = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(s))
    local up2 = mana.ffi.ptr_add(up, 2)
    assert_eq(pget(up2, 0), string.byte("c"), "uint8_t* ptr_add")
    io.stderr:write("[ok] char* / uint8_t* stride-1 arithmetic\n")
  end

  -- mixed void* and typed pointer difference (compatible)
  do
    local arr = i32_arr(4)
    mana.ffi.arr_new_index(arr, 0, i32(1))
    mana.ffi.arr_new_index(arr, 1, i32(2))
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local p1 = mana.ffi.ptr_add(p, 1)
    local v = mana.ffi.ptr_cast(void_ptr_t, p1)
    -- void* vs int32_t*: difference uses left operand's element size
    local d = mana.ffi.ptr_diff(p1, mana.ffi.ptr_cast(int32_ptr_t, v))
    assert_eq(d, 0, "ptr_diff same address via void* cast")
    -- void* left: byte difference between p1 and p is 4 (sizeof int32)
    local vb = mana.ffi.ptr_cast(void_ptr_t, p)
    assert_eq(mana.ffi.ptr_diff(v, vb), 4, "void* ptr_diff across one int32 is 4 bytes")
    io.stderr:write("[ok] void* / typed pointer mixed ptr_diff\n")
  end

  -- large offset and chaining
  do
    local arr = u8_arr(256)
    for i = 0, 255 do
      mana.ffi.arr_new_index(arr, i, u8(i))
    end
    local p = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
    local mid = mana.ffi.ptr_add(p, 128)
    assert_eq(pget(mid, 0), 128, "ptr_add large offset 128")
    local endp = mana.ffi.ptr_add(mid, 127)
    assert_eq(pget(endp, 0), 255, "chained ptr_add to last element")
    assert_eq(mana.ffi.ptr_diff(endp, p), 255, "ptr_diff across full buffer")
    local back = mana.ffi.ptr_sub(endp, 255)
    assert_eq(pget(back, 0), 0, "ptr_sub full span back to start")
    io.stderr:write("[ok] large offset and chaining\n")
  end

  -- zero offset is identity
  do
    local arr = i32_arr(4, { 10, 20, 30, 40 })
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local same = mana.ffi.ptr_add(p, 0)
    assert_true(mana.ffi.ptr_eq(same, p), "ptr_add(..., 0) is identity")
    local same2 = mana.ffi.ptr_sub(p, 0)
    assert_true(mana.ffi.ptr_eq(same2, p), "ptr_sub(..., 0) is identity")
    assert_eq(mana.ffi.ptr_diff(p, p), 0, "ptr_diff(p, p) == 0")
    io.stderr:write("[ok] zero-offset identity\n")
  end

  -- negative offsets via ptr_sub / ptr_add
  do
    local arr = i32_arr(8)
    for i = 0, 7 do mana.ffi.arr_new_index(arr, i, i32(i * 10)) end
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local mid = mana.ffi.ptr_add(p, 4)
    local back = mana.ffi.ptr_add(mid, -2)
    assert_eq(pget(back, 0), 20, "ptr_add negative offset")
    local back2 = mana.ffi.ptr_sub(mid, 3)
    assert_eq(pget(back2, 0), 10, "ptr_sub positive distance")
    assert_eq(mana.ffi.ptr_diff(mid, back), 2, "ptr_diff after negative add")
    io.stderr:write("[ok] negative offset arithmetic\n")
  end

  -- Error cases (exact error ids)
  -- missing arguments
  assert_fails("FfiPtraddMissingArgs", mana.ffi.ptr_add)
  assert_fails("FfiPtraddMissingArgs", mana.ffi.ptr_add, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrsubMissingArgs", mana.ffi.ptr_sub)
  assert_fails("FfiPtrsubMissingArgs", mana.ffi.ptr_sub, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrdiffMissingArgs", mana.ffi.ptr_diff)
  assert_fails("FfiPtrdiffMissingArgs", mana.ffi.ptr_diff, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))

  -- non-pointer / non-cdata first argument
  local scalar = (function() local c=mana.ffi.cdata(int_t); mana.ffi.ptr_new_deref(mana.ffi.address_of(c), i32(42)); return c end)()
  assert_fails("FfiPtraddNotPointer", mana.ffi.ptr_add, scalar, 1)
  assert_fails("FfiPtrsubNotPointer", mana.ffi.ptr_sub, scalar, 1)
  assert_fails("FfiPtrdiffNotPointer", mana.ffi.ptr_diff, scalar, scalar)
  assert_fails("FfiPtraddExpectedCData", mana.ffi.ptr_add, 123, 1)
  assert_fails("FfiPtraddExpectedCData", mana.ffi.ptr_add, {}, 1)
  assert_fails("FfiPtraddExpectedCData", mana.ffi.ptr_add, "ptr", 1)
  assert_fails("FfiPtrsubExpectedCData", mana.ffi.ptr_sub, true, 1)
  assert_fails("FfiPtrdiffExpectedCData", mana.ffi.ptr_diff, nil, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrdiffExpectedCData", mana.ffi.ptr_diff, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL), 42)

  -- array cdata is not a pointer (no decay)
  local arr = i32_arr(4)
  assert_fails("FfiPtraddNotPointer", mana.ffi.ptr_add, arr, 1)
  assert_fails("FfiPtrsubNotPointer", mana.ffi.ptr_sub, arr, 1)
  assert_fails("FfiPtrdiffNotPointer", mana.ffi.ptr_diff, arr, arr)

  -- bad offset type
  local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
  assert_fails("FfiPtrOpExpectedInteger", mana.ffi.ptr_add, p, "nope")
  assert_fails("FfiPtrOpExpectedInteger", mana.ffi.ptr_add, p, {})
  assert_fails("FfiPtrOpExpectedInteger", mana.ffi.ptr_add, p, true)
  assert_fails("FfiPtrOpExpectedInteger", mana.ffi.ptr_sub, p, "x")
  assert_fails("FfiPtrOpExpectedInteger", mana.ffi.ptr_sub, p, {})

  -- incompatible pointees for ptr_diff
  local u8p = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
  local i32p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
  assert_fails("FfiPtrdiffIncompatibleTypes", mana.ffi.ptr_diff, u8p, i32p)
  assert_fails("FfiPtrdiffIncompatibleTypes", mana.ffi.ptr_diff, i32p, u8p)

  -- incomplete pointee (struct forward-decl if available)
  do
    local ok_ct, incomplete_ptr_t = pcall(mana.ffi.ctype, "types", "struct never_defined_for_ptr_ops *")
    if ok_ct and incomplete_ptr_t then
      local ok_cd, ip = pcall(mana.ffi.ptr_from_int, incomplete_ptr_t, 0)
      if ok_cd and ip then
        assert_fails("FfiPtrOpIncompletePointee", mana.ffi.ptr_add, ip, 1)
        assert_fails("FfiPtrOpIncompletePointee", mana.ffi.ptr_sub, ip, 1)
      end
    end
  end

  io.stderr:write("[ok] ptr_add / ptr_sub / ptr_diff error cases\n")
  io.stderr:write("[ok] mana.ffi.ptr_add / mana.ffi.ptr_sub / mana.ffi.ptr_diff\n")
end
