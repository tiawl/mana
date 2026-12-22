dofile("../common.lua")

function build:testSuite()
  -- NULL
  local null_p = mana.ffi.ptr_from_int(void_ptr_t, i32(0))
  assert_true(cval(null_p) == nil, "ptr_from_int(0) is NULL")
  local null_addr = mana.ffi.int_from_ptr(size_t, null_p)
  assert_eq(mana.ffi.number_from_int(null_addr), 0, "int_from_ptr(NULL) == 0")
  local null_from_nil = mana.ffi.int_from_ptr(size_t, nil)
  assert_eq(mana.ffi.number_from_int(null_from_nil), 0, "int_from_ptr(nil) == 0")

  -- round-trip through a real allocation
  local buf = mana.ffi.call(mana.ffi.C.libc.malloc, sz(32))
  assert_true(buf ~= nil, "malloc for ptr_from_int test")
  local addr_cd = mana.ffi.int_from_ptr(size_t, buf)
  local addr = mana.ffi.number_from_int(addr_cd)
  assert_true(type(addr) == "number" and addr ~= 0, "int_from_ptr(malloc) non-zero")
  local restored = mana.ffi.ptr_from_int(void_ptr_t, addr_cd)
  -- write/read through restored pointer
  local u8p = mana.ffi.ptr_cast(uint8_ptr_t, restored)
  pset(u8p, 0, i32(0xAB))
  assert_eq(pget(u8p, 0), 0xAB, "write via ptr_from_int-restored pointer")
  -- also from integer cdata
  local restored2 = mana.ffi.ptr_from_int(void_ptr_t, addr_cd)
  local u8p2 = mana.ffi.ptr_cast(uint8_ptr_t, restored2)
  assert_eq(pget(u8p2, 0), 0xAB, "ptr_from_int from int cdata sees same memory")
  mana.ffi.call(mana.ffi.C.libc.free, buf)

  -- int_from_ptr of a scalar's address
  -- Use a value that fits in signed int32 so unwrap matches the Lua number
  -- (0xDEADBEEF is negative as int32: -559038737).
  local cell = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(cell), i32(0x12345678))
  local cell_p = mana.ffi.address_of(cell)
  local cell_addr = mana.ffi.int_from_ptr(size_t, cell_p)
  assert_true(mana.ffi.number_from_int(cell_addr) ~= 0, "int_from_ptr(address_of scalar) non-zero")
  local cell_p2 = mana.ffi.ptr_from_int(int32_ptr_t, cell_addr)
  assert_eq(pget(cell_p2, 0), 0x12345678, "ptr_from_int round-trip scalar address")

  -- High-bit pattern: signed int32 presents 0xDEADBEEF as negative
  local cell_hi = mana.ffi.cdata(int32_t)
  mana.ffi.ptr_new_deref(mana.ffi.address_of(cell_hi), i32(0xDEADBEEF))
  local cell_hi_p = mana.ffi.ptr_from_int(int32_ptr_t, mana.ffi.int_from_ptr(size_t, mana.ffi.address_of(cell_hi)))
  assert_eq(pget(cell_hi_p, 0), -559038737, "ptr_from_int round-trip signed high-bit pattern")

  -- different integer destination widths for int_from_ptr
  local a32 = mana.ffi.int_from_ptr(int32_t, null_p)
  assert_eq(mana.ffi.number_from_int(a32), 0, "int_from_ptr to int32 NULL")
  local a64 = mana.ffi.int_from_ptr(int64_t, null_p)
  assert_eq(mana.ffi.number_from_int(a64), 0, "int_from_ptr to int64 NULL")

  io.stderr:write("[ok] mana.ffi.ptr_from_int / mana.ffi.int_from_ptr edge cases\n")

  do
    assert_fails("FfiPtrfromintMissingArgs", mana.ffi.ptr_from_int)
    assert_fails("FfiPtrfromintMissingArgs", mana.ffi.ptr_from_int, void_ptr_t)
    assert_fails("FfiPtrfromintCtypeExpectedCType", mana.ffi.ptr_from_int, 42, 0)
    assert_fails("FfiPtrfromintCtypeExpectedCType", mana.ffi.ptr_from_int, "void *", 0)
    assert_fails("FfiPtrfromintNotPointerType", mana.ffi.ptr_from_int, int32_t, 0)
    assert_fails("FfiPtrfromintNotPointerType", mana.ffi.ptr_from_int, float32_t, 0)
    assert_fails("FfiPtrfromintNotPointerType", mana.ffi.ptr_from_int, color_t, 0)
    assert_fails("FfiPtrfromintNotPointerType", mana.ffi.ptr_from_int, point2_t, 0)
    -- source must be integer cdata or Lua number
    assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, "x")
    assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, {})
    assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, true)
    assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, function() end)
    do
      local fc = (function()
        return f32(1.0)
      end)()
      assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, fc)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, pc)
    end
    do
      local pp = mana.ffi.cdata(int32_ptr_t)
      assert_fails("FfiPtrfromintExpectedInteger", mana.ffi.ptr_from_int, void_ptr_t, pp)
    end

    assert_fails("FfiIntfromptrMissingArgs", mana.ffi.int_from_ptr)
    assert_fails("FfiIntfromptrMissingArgs", mana.ffi.int_from_ptr, int32_t)
    assert_fails("FfiIntfromptrCtypeExpectedCType", mana.ffi.int_from_ptr, 42, nil)
    assert_fails("FfiIntfromptrCtypeExpectedCType", mana.ffi.int_from_ptr, "size_t", nil)
    assert_fails("FfiIntfromptrNotIntegerType", mana.ffi.int_from_ptr, float32_t, nil)
    assert_fails("FfiIntfromptrNotIntegerType", mana.ffi.int_from_ptr, float64_t, nil)
    assert_fails("FfiIntfromptrNotIntegerType", mana.ffi.int_from_ptr, int32_ptr_t, nil)
    assert_fails("FfiIntfromptrNotIntegerType", mana.ffi.int_from_ptr, point2_t, nil)
    assert_fails("FfiIntfromptrNotIntegerType", mana.ffi.int_from_ptr, color_t, nil)
    -- source must be pointer/null/func cdata, nil, or lightuserdata
    assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, 0)
    assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, "x")
    assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, {})
    assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, true)
    assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, function() end)
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, ic)
    end
    do
      local fc = (function()
        return f32(0.0)
      end)()
      assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, fc)
    end
    do
      local pc = mana.ffi.cdata(point2_t)
      assert_fails("FfiIntfromptrExpectedPointer", mana.ffi.int_from_ptr, int32_t, pc)
    end
  end
  -- Zero-size / void pointer edge
  do
    local null_v = mana.ffi.ptr_from_int(void_ptr_t, i32(0))
    assert_true(null_v ~= nil, "ptr_from_int(void*, 0) yields cdata")
    local addr = mana.ffi.int_from_ptr(size_t, null_v)
    assert_eq(mana.ffi.number_from_int(addr), 0, "int_from_ptr of NULL is 0")
    -- round-trip non-null
    local arr = i32_arr(1)
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local n = mana.ffi.int_from_ptr(size_t, p)
    local p2 = mana.ffi.ptr_from_int(int32_ptr_t, n)
    assert_true(mana.ffi.ptr_eq(p, p2), "ptr <-> int round-trip")
    io.stderr:write("[ok] ptr/int zero and round-trip\n")
  end

  io.stderr:write("[ok] mana.ffi.ptr_from_int / mana.ffi.int_from_ptr error cases\n")
end
