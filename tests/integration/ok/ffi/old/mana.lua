dofile("../common.lua")

function build:testSuite()
  do
    -- ffi.cdata with count 0 / 1
    local a0 = u8_arr(1)
    assert_true(a0 ~= nil, "ffi.cdata count=1")
    ffi.arrnewindex(a0, 0, i32(0xFF))
    assert_eq(ffi.arrindex(a0, 0), 0xFF, "write single element")

    local big = u8_arr(4096)
    assert_true(big ~= nil, "ffi.cdata 4k buffer")
    ffi.call(ffi.C.libc.memset, ffi.addressof(big), i(0x5A), sz(4096))
    assert_eq(ffi.arrindex(big, 0), 0x5A, "big[0]")
    assert_eq(ffi.arrindex(big, 4095), 0x5A, "big[4095]")

    -- pointer past end arithmetic (don't dereference)
    local past = ptr_add(big, 4096)
    assert_true(past ~= nil, "pointer one-past-end")
    print("[ok] allocation edge cases")
  end

  do
    -- Combined cast + string + typeof smoke
    local buf = char_arr(16)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("combo"))
    local p = ffi.ptrcast(char_ptr_t, ffi.addressof(buf))
    assert_eq(ffi.stringfromptr(p), "combo", "combo cast+string")
    local tp = ffi.typeof(p)
    assert_true(tp ~= nil, "typeof(cast pointer)")
    assert_true(ffi.staticsizeof(tp) == 4 or ffi.staticsizeof(tp) == 8, "sizeof(typeof pointer)")

    -- cast number to pointer (integer address 0 == NULL)
    local null_from_int = ffi.ptrfromint(void_ptr_t, 0)
    assert_true(cval(null_from_int) == nil, "cast(0, void*) is NULL")

    print("[ok] combined cast/string/typeof smoke")
  end
end
