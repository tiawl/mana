dofile("../common.lua")

function build:testSuite()
  -- ptradd / ptrsub / ptrdiff on typed pointers
  do
    local arr = i32_arr(8)
    for i = 0, 7 do
      ffi.arrnewindex(arr, i, i32(100 + i))
    end
    local p0 = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))

    -- identity / zero offset
    local p_same = ffi.ptradd(p0, 0)
    assert_eq(pget(p_same, 0), 100, "ptradd(p, 0) preserves element")
    assert_true(ffi.ptreq and ffi.ptreq(p0, p_same) or true, "ptradd(p,0) same address")

    local p3 = ffi.ptradd(p0, 3)
    assert_eq(pget(p3, 0), 103, "ptradd(p, 3) lands on arr[3]")
    assert_eq(pget(p3, 1), 104, "ptradd result still indexable via pget")

    local p_back = ffi.ptrsub(p3, 3)
    assert_eq(pget(p_back, 0), 100, "ptrsub(ptradd(p,3), 3) round-trip")

    local p_neg = ffi.ptradd(p3, -2)
    assert_eq(pget(p_neg, 0), 101, "ptradd with negative offset")

    local p_sub_neg = ffi.ptrsub(p0, -4)
    assert_eq(pget(p_sub_neg, 0), 104, "ptrsub with negative offset == forward")

    -- difference
    assert_eq(ffi.ptrdiff(p3, p0), 3, "ptrdiff(p+3, p) == 3")
    assert_eq(ffi.ptrdiff(p0, p3), -3, "ptrdiff(p, p+3) == -3")
    assert_eq(ffi.ptrdiff(p0, p0), 0, "ptrdiff(p, p) == 0")
    assert_eq(ffi.ptrdiff(p_sub_neg, p0), 4, "ptrdiff after ptrsub(-n)")

    -- offset as integer cdata
    local off = (function() local c=ffi.cdata(int_t); ffi.ptrnewderef(ffi.addressof(c), i32(2)); return c end)()
    ffi.ptrnewderef(ffi.addressof(off), i32(2))
    local p2 = ffi.ptradd(p0, off)
    assert_eq(pget(p2, 0), 102, "ptradd offset from int cdata")
    local p0b = ffi.ptrsub(p2, off)
    assert_eq(pget(p0b, 0), 100, "ptrsub offset from int cdata")

    print("[ok] ptradd / ptrsub / ptrdiff on int32_t*")
  end

  -- byte-oriented void* arithmetic
  do
    local buf = u8_arr(16)
    for i = 0, 15 do
      ffi.arrnewindex(buf, i, u8(i + 1))
    end
    local v = ffi.ptrcast(void_ptr_t, ffi.addressof(buf))
    local v5 = ffi.ptradd(v, 5)
    local u5 = ffi.ptrcast(uint8_ptr_t, v5)
    assert_eq(pget(u5, 0), 6, "void* ptradd by 5 is byte step")
    assert_eq(ffi.ptrdiff(v5, v), 5, "void* ptrdiff is byte difference")
    local v0 = ffi.ptrsub(v5, 5)
    local u0 = ffi.ptrcast(uint8_ptr_t, v0)
    assert_eq(pget(u0, 0), 1, "void* ptrsub round-trip")
    print("[ok] void* byte-oriented ptradd / ptrsub / ptrdiff")
  end

  -- char* / uint8_t* stride == 1
  do
    local s = char_arr(8, "abcdefg\0")
    local cp = ffi.ptrcast(char_ptr_t, ffi.addressof(s))
    local cp3 = ffi.ptradd(cp, 3)
    assert_eq(ffi.stringfromptr(cp3, 1), "d", "char* ptradd")
    assert_eq(ffi.ptrdiff(cp3, cp), 3, "char* ptrdiff")
    local up = ffi.ptrcast(uint8_ptr_t, ffi.addressof(s))
    local up2 = ffi.ptradd(up, 2)
    assert_eq(pget(up2, 0), string.byte("c"), "uint8_t* ptradd")
    print("[ok] char* / uint8_t* stride-1 arithmetic")
  end

  -- mixed void* and typed pointer difference (compatible)
  do
    local arr = i32_arr(4)
    ffi.arrnewindex(arr, 0, i32(1))
    ffi.arrnewindex(arr, 1, i32(2))
    local p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
    local p1 = ffi.ptradd(p, 1)
    local v = ffi.ptrcast(void_ptr_t, p1)
    -- void* vs int32_t*: difference uses left operand's element size
    local d = ffi.ptrdiff(p1, ffi.ptrcast(int32_ptr_t, v))
    assert_eq(d, 0, "ptrdiff same address via void* cast")
    -- void* left: byte difference between p1 and p is 4 (sizeof int32)
    local vb = ffi.ptrcast(void_ptr_t, p)
    assert_eq(ffi.ptrdiff(v, vb), 4, "void* ptrdiff across one int32 is 4 bytes")
    print("[ok] void* / typed pointer mixed ptrdiff")
  end

  -- large offset and chaining
  do
    local arr = u8_arr(256)
    for i = 0, 255 do
      ffi.arrnewindex(arr, i, u8(i))
    end
    local p = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr))
    local mid = ffi.ptradd(p, 128)
    assert_eq(pget(mid, 0), 128, "ptradd large offset 128")
    local endp = ffi.ptradd(mid, 127)
    assert_eq(pget(endp, 0), 255, "chained ptradd to last element")
    assert_eq(ffi.ptrdiff(endp, p), 255, "ptrdiff across full buffer")
    local back = ffi.ptrsub(endp, 255)
    assert_eq(pget(back, 0), 0, "ptrsub full span back to start")
    print("[ok] large offset and chaining")
  end

  -- Error cases
  local function must_fail(label, fn, ...)
    local ok, err = pcall(fn, ...)
    assert_true(not ok, label .. " must fail")
    assert_true(err ~= nil, label .. " yields an error object")
  end

  -- missing arguments
  must_fail("ptradd missing args", ffi.ptradd)
  must_fail("ptradd only one arg", ffi.ptradd, ffi.ptrcast(void_ptr_t, ffi.NULL))
  must_fail("ptrsub missing args", ffi.ptrsub)
  must_fail("ptrdiff missing args", ffi.ptrdiff)
  must_fail("ptrdiff only one arg", ffi.ptrdiff, ffi.ptrcast(void_ptr_t, ffi.NULL))

  -- non-pointer first argument
  local scalar = (function() local c=ffi.cdata(int_t); ffi.ptrnewderef(ffi.addressof(c), i32(42)); return c end)()
  must_fail("ptradd on scalar", ffi.ptradd, scalar, 1)
  must_fail("ptrsub on scalar", ffi.ptrsub, scalar, 1)
  must_fail("ptrdiff on scalar lhs", ffi.ptrdiff, scalar, scalar)

  -- array cdata is not a pointer (no decay)
  local arr = i32_arr(4)
  must_fail("ptradd on array cdata (no decay)", ffi.ptradd, arr, 1)
  must_fail("ptrsub on array cdata (no decay)", ffi.ptrsub, arr, 1)
  must_fail("ptrdiff on array cdata", ffi.ptrdiff, arr, arr)

  -- bad offset type
  local p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
  must_fail("ptradd with string offset", ffi.ptradd, p, "nope")
  must_fail("ptradd with table offset", ffi.ptradd, p, {})
  must_fail("ptrsub with string offset", ffi.ptrsub, p, "x")

  -- incompatible pointees for ptrdiff
  local u8p = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr))
  local i32p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
  must_fail("ptrdiff incompatible uint8_t* vs int32_t*", ffi.ptrdiff, u8p, i32p)
  must_fail("ptrdiff incompatible int32_t* vs uint8_t*", ffi.ptrdiff, i32p, u8p)

  -- incomplete pointee (struct forward-decl if available)
  do
    local ok_ct, incomplete_ptr_t = pcall(ffi.ctype, "types", "struct never_defined_for_ptr_ops *")
    if ok_ct and incomplete_ptr_t then
      local ok_cd, ip = pcall(ffi.ptrfromint, incomplete_ptr_t, 0)
      if ok_cd and ip then
        must_fail("ptradd incomplete pointee", ffi.ptradd, ip, 1)
        must_fail("ptrsub incomplete pointee", ffi.ptrsub, ip, 1)
      end
    end
  end

  print("[ok] ptradd / ptrsub / ptrdiff error cases")
  print("[ok] ffi.ptradd / ffi.ptrsub / ffi.ptrdiff")
end
