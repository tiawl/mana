dofile("../common.lua")

function build:testSuite()
  -- mana.ffi.ptr_cast: mana.ffi.NULL -> NULL pointer of various pointer types
  -- (Lua nil is rejected; use the explicit mana.ffi.NULL sentinel.)
  local p_void = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL)
  assert_true(cval(p_void) == nil, "cast(mana.ffi.NULL, void*) is NULL")
  local p_char = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.NULL)
  assert_true(cval(p_char) == nil, "cast(mana.ffi.NULL, char*) is NULL")
  local p_u8 = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.NULL)
  assert_true(cval(p_u8) == nil, "cast(mana.ffi.NULL, uint8_t*) is NULL")

  -- Number -> integer cdata of various widths
  local _i8 = i8(0x7F)
  assert_eq(mana.ffi.number_from_int(_i8), 127, "cast number -> int8_t max")
  local i8n = i8(-1)
  assert_eq(mana.ffi.number_from_int(i8n), -1, "cast number -> int8_t -1")
  local i8_wrap = i8(0x180)  -- 384 -> low 8 bits = 0x80 = -128 as signed
  local i8_val = mana.ffi.number_from_int(i8_wrap)
  assert_true(i8_val == -128 or i8_val == 128, "cast number truncates to int8_t")

  local i32c = i32(0x11223344)
  assert_eq(mana.ffi.number_from_int(i32c), 0x11223344, "cast number -> int32_t")
  local i32neg = i32(-42)
  assert_eq(mana.ffi.number_from_int(i32neg), -42, "cast number -> int32_t negative")

  local u64c = u64(0)
  assert_eq(mana.ffi.number_from_int(u64c), 0, "cast 0 -> uint64_t")
  local i64c = i64(-1)
  assert_eq(mana.ffi.number_from_int(i64c), -1, "cast -1 -> int64_t")

  -- Array cdata -> pointer (address of first element)
  local arr = u8_arr(4)
  mana.ffi.arr_new_index(arr, 0, i32(10))
  mana.ffi.arr_new_index(arr, 1, i32(20))
  mana.ffi.arr_new_index(arr, 2, i32(30))
  mana.ffi.arr_new_index(arr, 3, i32(40))
  local arr_p = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(arr))
  assert_eq(pget(arr_p, 0), 10, "cast(array)[0]")
  assert_eq(pget(arr_p, 3), 40, "cast(array)[3]")
  pset(arr_p, 1, i32(99))
  assert_eq(mana.ffi.arr_index(arr, 1), 99, "cast(array) shares storage with original")

  -- Pointer -> pointer of different element type (reinterpret)
  local as_i32p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
  assert_true(as_i32p ~= nil, "cast uint8 array view as int32_t*")

  -- Integer cdata -> byte view (endian-dependent content, just check round-trip size)
  local word = i32_arr(1)
  mana.ffi.arr_new_index(word, 0, i32(0x0A0B0C0D))
  local bytes = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(word))
  local sum = cval(pget(bytes, 0)) + cval(pget(bytes, 1)) + cval(pget(bytes, 2)) + cval(pget(bytes, 3))
  assert_eq(sum, 0x0A + 0x0B + 0x0C + 0x0D, "cast int32 view as bytes (sum)")

  -- Struct -> pointer to first member / void*
  local pt = mana.ffi.cdata(point2_t)
  mana.ffi.struct_new_index(pt, "x", i32(5))
  mana.ffi.struct_new_index(pt, "y", i32(9))
  local pt_bytes = mana.ffi.ptr_cast(uint8_ptr_t, mana.ffi.address_of(pt))
  assert_true(pt_bytes ~= nil, "cast struct -> uint8_t*")
  local pt_void = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.address_of(pt))
  assert_true(pt_void ~= nil, "cast struct -> void*")
  -- round-trip: void* back to struct pointer and read fields via byte copy
  local pt2 = mana.ffi.cdata(point2_t)
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(pt2), pt_void, sz(mana.ffi.static_size_of(point2_t)))
  assert_eq(mana.ffi.struct_index(pt2, "x"), 5, "cast struct->void*->memcpy preserves .x")
  assert_eq(mana.ffi.struct_index(pt2, "y"), 9, "cast struct->void*->memcpy preserves .y")

  -- Same-size reinterpret: int32 <-> float bits
  local fbits = i32_arr(1)
  mana.ffi.arr_new_index(fbits, 0, i32(0x3F800000))  -- 1.0f
  local as_float_p = mana.ffi.ptr_cast(float32_ptr_t, mana.ffi.address_of(fbits))
  assert_near(pget(as_float_p, 0), 1.0, 1e-6, "cast int32 bits -> float 1.0")

  -- Cast pointer obtained from malloc / free path
  local raw = mana.ffi.call(mana.ffi.C.libc.malloc, sz(16))
  assert_true(raw ~= nil, "malloc for cast test")
  local raw_u8 = mana.ffi.ptr_cast(uint8_ptr_t, raw)
  for i = 0, 15 do pset(raw_u8, i, u8(i)) end
  assert_eq(pget(raw_u8, 15), 15, "cast(malloc) write/read")
  mana.ffi.call(mana.ffi.C.libc.free, raw)

  -- Cast of scalar cdata (non-array) to pointer yields address of the scalar
  local scalar = i32(0x55AA55AA)
  local scalar_p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(scalar))
  assert_eq(pget(scalar_p, 0), 0x55AA55AA, "cast(scalar cdata) -> pointer to it")
  pset(scalar_p, 0, i32(7))
  assert_eq(mana.ffi.number_from_int(scalar), 7, "write through casted scalar pointer")

  -- Identity-ish: cast pointer to same pointer type
  local id_buf = char_arr(16)
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(id_buf), cstr("identity"))
  local p1 = mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(id_buf))
  local p2 = mana.ffi.ptr_cast(char_ptr_t, p1)
  assert_eq(mana.ffi.string_from_ptr(p2), mana.ffi.string_from_ptr(p1), "cast pointer -> same pointer type")
  assert_eq(mana.ffi.string_from_ptr(p2), "identity", "cast pointer identity content")

  -- Zero integer cast
  local z = i32(0)
  assert_eq(mana.ffi.number_from_int(z), 0, "cast 0 -> int32")

  io.stderr:write("[ok] mana.ffi.ptr_cast edge cases\n")

  -- Calls via real / cast function pointers (arity + type errors)
  do
    local fptr_t = mana.ffi.ctype("types", "int_func_t")

    -- obtain a real function pointer from libc.abs and call it correctly (sanity)
    local abs_ptr = mana.ffi.address_of(mana.ffi.C.libc.abs)
    assert(cval(mana.ffi.call(abs_ptr, i(-7))) == 7)

    -- wrong arity through the pointer
    assert_fails("FfiCdataCallWrongNumberOfArguments", abs_ptr)
    assert_fails("FfiCdataCallWrongNumberOfArguments", abs_ptr, 1, 2)

    -- bad argument type through the pointer (mismatched cdata)
    local big = i64(42)
    -- plain Lua values rejected; integer kind must match exactly
    assert_fails("FfiCallArgExpectedCData", abs_ptr, "seven")
    assert_fails("FfiCallArgExpectedCData", abs_ptr, {})
    assert_fails("FfiCallArgExpectedCData", abs_ptr, true)
    assert_fails("CFromLuaUnsupportedFfiType", abs_ptr, big)

    -- Lua callback invoked as C function: arity + type errors
    local cb = mana.ffi.callback(fptr_t, function(x) return i(x * 2) end)
    assert(cval(mana.ffi.call(cb, i(21))) == 42)
    assert_fails("FfiCdataCallWrongNumberOfArguments", cb)
    assert_fails("FfiCdataCallWrongNumberOfArguments", cb, 1, 2)
    assert_fails("FfiCallArgExpectedCData", cb, "x")
    assert_fails("FfiCallArgExpectedCData", cb, {})
    assert_fails("FfiCallArgExpectedCData", cb, true)
    -- int64 cdata is not accepted where int is required
    assert_fails("CFromLuaUnsupportedFfiType", cb, big)

    local add_cb = mana.ffi.callback(binop_t, function(a, b) return a + b end)
    assert_fails("FfiCdataCallWrongNumberOfArguments", add_cb)
    assert_fails("FfiCdataCallWrongNumberOfArguments", add_cb, 1)
    assert_fails("FfiCdataCallWrongNumberOfArguments", add_cb, 1, 2, 3)
    assert_fails("FfiCallArgExpectedCData", add_cb, {}, 2)
    assert_fails("FfiCallArgExpectedCData", add_cb, 1, {})
    assert_fails("FfiCallArgExpectedCData", add_cb, true, 2)
    assert_fails("FfiCallArgExpectedCData", add_cb, 1, false)

    -- double callback path
    local dbl_t = mana.ffi.ctype("types", "double_func_t")
    local fabs_cb = mana.ffi.callback(dbl_t, function(x) return d(math.abs(x)) end)
    assert(math.abs(cval(mana.ffi.call(fabs_cb, d(-2.5))) - 2.5) < 1e-9)
    assert_fails("FfiCdataCallWrongNumberOfArguments", fabs_cb)
    assert_fails("FfiCdataCallWrongNumberOfArguments", fabs_cb, 1.0, 2.0)
    assert_fails("FfiCallArgExpectedCData", fabs_cb, "not-a-float")
    assert_fails("FfiCallArgExpectedCData", fabs_cb, {})
    assert_fails("FfiCallArgExpectedCData", fabs_cb, true)
    assert_fails("FfiCallArgExpectedCData", fabs_cb, function() end)

    io.stderr:write("[ok] calls via cast function pointers\n")
  end

  do
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, color_t, nil)
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, point2_t, nil)
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, int32_t, nil)
    assert_fails("FfiPtrcastNotPointerType", mana.ffi.ptr_cast, float32_t, nil)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, nil, 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, true, 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, false, 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, "int *", 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, 42, 0)
    assert_fails("FfiPtrcastCtypeExpectedCType", mana.ffi.ptr_cast, {}, nil)

    -- unsupported source / zero size
    do
      local scalar = i32(42)
      assert_fails("FfiPtrcastUnsupportedSource", mana.ffi.ptr_cast, int32_ptr_t, scalar)
    end
    do
      local f = f32(1.0)
      assert_fails("FfiPtrcastUnsupportedSource", mana.ffi.ptr_cast, void_ptr_t, f)
    end
    do
      local arr = i32_arr(2)
      -- array is not a pointer; cast may reject
      local ok, err = pcall(mana.ffi.ptr_cast, int32_ptr_t, arr)
      if not ok then
        local s = tostring(err)
        assert_true(
          s == "FfiPtrcastUnsupportedSource" or s == "FfiPtrcastNotPointerType" or contains(s, "Expected") or contains(s, "CData") or contains(s, "Pointer"),
          "ptr_cast array source error, got " .. s)
      end
    end

    io.stderr:write("[ok] mana.ffi.ptr_cast error cases\n")
  end

  -- cast chain NULL and typed
  do
    local null_v = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL)
    local null_i = mana.ffi.ptr_cast(int32_ptr_t, null_v)
    assert_true(mana.ffi.ptr_eq(null_v, null_i), "NULL ptr_cast chain remains NULL")
    local arr = i32_arr(2, {7, 8})
    local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    local as_void = mana.ffi.ptr_cast(void_ptr_t, p)
    local back = mana.ffi.ptr_cast(int32_ptr_t, as_void)
    assert_eq(pget(back, 0), 7, "ptr_cast void* round-trip preserves pointee")
    io.stderr:write("[ok] ptr_cast positive chain\n")
  end
end
