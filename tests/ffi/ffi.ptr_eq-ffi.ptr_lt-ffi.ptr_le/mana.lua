dofile("../common.lua")

function build:testSuite()
  -- equality
  do
    local arr = i32_arr(4)
    local p0 = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local p0b = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local p1 = mana.ffi.ptr_add(p0, 1)
    local null_a = mana.ffi.ptr_from_int(void_ptr_t, i32(0))
    local null_b = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.NULL)

    assert_true(mana.ffi.ptr_eq(p0, p0), "ptr_eq same object")
    assert_true(mana.ffi.ptr_eq(p0, p0b), "ptr_eq same address different cdata")
    assert_true(not mana.ffi.ptr_eq(p0, p1), "ptr_eq distinct addresses")
    assert_true(mana.ffi.ptr_eq(null_a, null_b), "ptr_eq NULL void* and NULL int32_t*")
    assert_true(mana.ffi.ptr_eq(null_a, mana.ffi.ptr_from_int(char_ptr_t, i32(0))), "ptr_eq NULL across types")
    assert_true(not mana.ffi.ptr_eq(p0, null_a), "ptr_eq non-null vs NULL")

    io.stderr:write("[ok] ptr_eq\n")
  end

  -- ordering (ptr_lt / ptr_le)
  do
    local arr = u8_arr(8)
    local p0 = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
    local p2 = mana.ffi.ptr_add(p0, 2)
    local p5 = mana.ffi.ptr_add(p0, 5)
    local p0_again = mana.ffi.ptr_sub(p2, 2)

    assert_true(mana.ffi.ptr_lt(p0, p2), "ptr_lt p0 < p2")
    assert_true(mana.ffi.ptr_lt(p2, p5), "ptr_lt p2 < p5")
    assert_true(not mana.ffi.ptr_lt(p5, p0), "ptr_lt not p5 < p0")
    assert_true(not mana.ffi.ptr_lt(p0, p0), "ptr_lt not p0 < p0")

    assert_true(mana.ffi.ptr_le(p0, p2), "ptr_le p0 <= p2")
    assert_true(mana.ffi.ptr_le(p0, p0), "ptr_le p0 <= p0")
    assert_true(mana.ffi.ptr_le(p0_again, p0), "ptr_le equal addresses")
    assert_true(not mana.ffi.ptr_le(p5, p2), "ptr_le not p5 <= p2")

    -- void* ordering (byte addresses)
    local v0 = mana.ffi.ptr_cast(void_ptr_t, p0)
    local v2 = mana.ffi.ptr_cast(void_ptr_t, p2)
    assert_true(mana.ffi.ptr_lt(v0, v2), "ptr_lt void*")
    assert_true(mana.ffi.ptr_le(v2, v2), "ptr_le void* equal")

    -- mixed void* / typed is compatible for ordering
    assert_true(mana.ffi.ptr_lt(v0, p2), "ptr_lt void* vs uint8_t*")
    assert_true(mana.ffi.ptr_le(p0, v2), "ptr_le uint8_t* vs void*")

    io.stderr:write("[ok] ptr_lt / ptr_le\n")
  end

  -- ordering matches ptr_diff sign
  do
    local arr = i32_arr(4)
    local a = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local b = mana.ffi.ptr_add(a, 3)
    assert_true(mana.ffi.ptr_diff(b, a) > 0, "ptr_diff positive")
    assert_true(mana.ffi.ptr_lt(a, b), "ptr_lt matches positive ptr_diff")
    assert_true(mana.ffi.ptr_le(a, b) and not mana.ffi.ptr_eq(a, b), "ptr_le strict case")
    assert_true(mana.ffi.ptr_diff(a, b) < 0, "ptr_diff negative")
    assert_true(not mana.ffi.ptr_lt(b, a) and mana.ffi.ptr_le(a, a), "ordering consistent")
    io.stderr:write("[ok] ordering consistent with ptr_diff\n")
  end

  -- NULL ordering and self-equality edge cases
  do
    local null_v = mana.ffi.ptr_from_int(void_ptr_t, i32(0))
    local null_i = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.NULL)
    assert_true(mana.ffi.ptr_eq(null_v, null_i), "NULL eq across types")
    assert_true(mana.ffi.ptr_le(null_v, null_i), "NULL le across types")
    assert_true(not mana.ffi.ptr_lt(null_v, null_i), "NULL not lt itself")
    local arr = u8_arr(4)
    local p = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
    assert_true(mana.ffi.ptr_lt(null_v, p) or mana.ffi.ptr_lt(p, null_v) or mana.ffi.ptr_eq(null_v, p),
      "NULL vs live pointer is ordered or equal")
    io.stderr:write("[ok] NULL ordering edges\n")
  end

  -- Error cases (exact error ids)
  assert_fails("FfiPtreqMissingArgs", mana.ffi.ptr_eq)
  assert_fails("FfiPtreqMissingArgs", mana.ffi.ptr_eq, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrltMissingArgs", mana.ffi.ptr_lt)
  assert_fails("FfiPtrltMissingArgs", mana.ffi.ptr_lt, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrleMissingArgs", mana.ffi.ptr_le)
  assert_fails("FfiPtrleMissingArgs", mana.ffi.ptr_le, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))

  local scalar = (function() local c=mana.ffi.cdata(int_t); mana.ffi.ptr_new_deref(mana.ffi.address_of(c), i32(1)); return c end)()
  assert_fails("FfiPtreqNotPointer", mana.ffi.ptr_eq, scalar, scalar)
  assert_fails("FfiPtrltNotPointer", mana.ffi.ptr_lt, scalar, scalar)
  assert_fails("FfiPtrleNotPointer", mana.ffi.ptr_le, scalar, scalar)
  assert_fails("FfiPtreqExpectedCData", mana.ffi.ptr_eq, 1, 2)
  assert_fails("FfiPtreqExpectedCData", mana.ffi.ptr_eq, {}, mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_fails("FfiPtrltExpectedCData", mana.ffi.ptr_lt, true, false)
  assert_fails("FfiPtrleExpectedCData", mana.ffi.ptr_le, "a", "b")

  -- no array decay
  local arr = i32_arr(2)
  assert_fails("FfiPtrltNotPointer", mana.ffi.ptr_lt, arr, arr)
  assert_fails("FfiPtrleNotPointer", mana.ffi.ptr_le, arr, arr)
  assert_fails("FfiPtreqNotPointer", mana.ffi.ptr_eq, arr, arr)

  -- incompatible pointees for ordering (not for ptr_eq)
  local u8p = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
  local i32p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
  assert_fails("FfiPtrltIncompatibleTypes", mana.ffi.ptr_lt, u8p, i32p)
  assert_fails("FfiPtrleIncompatibleTypes", mana.ffi.ptr_le, i32p, u8p)
  -- equality across different pointer types at same address is allowed
  assert_true(mana.ffi.ptr_eq(u8p, i32p), "ptr_eq allows different pointer types at same address")

  io.stderr:write("[ok] ptr_eq / ptr_lt / ptr_le error cases\n")
  io.stderr:write("[ok] mana.ffi.ptr_eq / mana.ffi.ptr_lt / mana.ffi.ptr_le\n")
end
