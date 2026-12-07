dofile("../common.lua")

function build:testSuite()
  -- equality
  do
    local arr = i32_arr(4)
    local p0 = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
    local p0b = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
    local p1 = ffi.ptradd(p0, 1)
    local null_a = ffi.ptrfromint(void_ptr_t, 0)
    local null_b = ffi.ptrcast(int32_ptr_t, ffi.NULL)

    assert_true(ffi.ptreq(p0, p0), "ptreq same object")
    assert_true(ffi.ptreq(p0, p0b), "ptreq same address different cdata")
    assert_true(not ffi.ptreq(p0, p1), "ptreq distinct addresses")
    assert_true(ffi.ptreq(null_a, null_b), "ptreq NULL void* and NULL int32_t*")
    assert_true(ffi.ptreq(null_a, ffi.ptrfromint(char_ptr_t, 0)), "ptreq NULL across types")
    assert_true(not ffi.ptreq(p0, null_a), "ptreq non-null vs NULL")

    print("[ok] ptreq")
  end

  -- ordering (ptrlt / ptrle)
  do
    local arr = u8_arr(8)
    local p0 = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr))
    local p2 = ffi.ptradd(p0, 2)
    local p5 = ffi.ptradd(p0, 5)
    local p0_again = ffi.ptrsub(p2, 2)

    assert_true(ffi.ptrlt(p0, p2), "ptrlt p0 < p2")
    assert_true(ffi.ptrlt(p2, p5), "ptrlt p2 < p5")
    assert_true(not ffi.ptrlt(p5, p0), "ptrlt not p5 < p0")
    assert_true(not ffi.ptrlt(p0, p0), "ptrlt not p0 < p0")

    assert_true(ffi.ptrle(p0, p2), "ptrle p0 <= p2")
    assert_true(ffi.ptrle(p0, p0), "ptrle p0 <= p0")
    assert_true(ffi.ptrle(p0_again, p0), "ptrle equal addresses")
    assert_true(not ffi.ptrle(p5, p2), "ptrle not p5 <= p2")

    -- void* ordering (byte addresses)
    local v0 = ffi.ptrcast(void_ptr_t, p0)
    local v2 = ffi.ptrcast(void_ptr_t, p2)
    assert_true(ffi.ptrlt(v0, v2), "ptrlt void*")
    assert_true(ffi.ptrle(v2, v2), "ptrle void* equal")

    -- mixed void* / typed is compatible for ordering
    assert_true(ffi.ptrlt(v0, p2), "ptrlt void* vs uint8_t*")
    assert_true(ffi.ptrle(p0, v2), "ptrle uint8_t* vs void*")

    print("[ok] ptrlt / ptrle")
  end

  -- ordering matches ptrdiff sign
  do
    local arr = i32_arr(4)
    local a = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
    local b = ffi.ptradd(a, 3)
    assert_true(ffi.ptrdiff(b, a) > 0, "ptrdiff positive")
    assert_true(ffi.ptrlt(a, b), "ptrlt matches positive ptrdiff")
    assert_true(ffi.ptrle(a, b) and not ffi.ptreq(a, b), "ptrle strict case")
    assert_true(ffi.ptrdiff(a, b) < 0, "ptrdiff negative")
    assert_true(not ffi.ptrlt(b, a) and ffi.ptrle(a, a), "ordering consistent")
    print("[ok] ordering consistent with ptrdiff")
  end

  -- Error cases
  local function must_fail(label, fn, ...)
    local ok, err = pcall(fn, ...)
    assert_true(not ok, label .. " must fail")
    assert_true(err ~= nil, label .. " yields an error object")
  end

  must_fail("ptreq missing args", ffi.ptreq)
  must_fail("ptreq one arg", ffi.ptreq, ffi.ptrcast(void_ptr_t, ffi.NULL))
  must_fail("ptrlt missing args", ffi.ptrlt)
  must_fail("ptrle missing args", ffi.ptrle)

  local scalar = (function() local c=ffi.cdata(int_t); ffi.ptrnewderef(ffi.addressof(c), i32(1)); return c end)()
  must_fail("ptreq on scalar", ffi.ptreq, scalar, scalar)
  must_fail("ptrlt on scalar", ffi.ptrlt, scalar, scalar)
  must_fail("ptrle on scalar", ffi.ptrle, scalar, scalar)

  -- no array decay
  local arr = i32_arr(2)
  must_fail("ptrlt on array cdata", ffi.ptrlt, arr, arr)
  must_fail("ptrle on array cdata", ffi.ptrle, arr, arr)

  -- incompatible pointees for ordering (not for ptreq)
  local u8p = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr))
  local i32p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
  must_fail("ptrlt incompatible types", ffi.ptrlt, u8p, i32p)
  must_fail("ptrle incompatible types", ffi.ptrle, i32p, u8p)
  -- equality across different pointer types at same address is allowed
  assert_true(ffi.ptreq(u8p, i32p), "ptreq allows different pointer types at same address")

  print("[ok] ptreq / ptrlt / ptrle error cases")
  print("[ok] ffi.ptreq / ffi.ptrlt / ffi.ptrle")
end
