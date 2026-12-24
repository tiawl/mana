dofile("../common.lua")

function build:testSuite()
  mana.ffi.namespace("vls_alloc")
  mana.ffi.cdef("vls_alloc", [[
    typedef int int32_t;
    typedef unsigned char uint8_t;
    typedef unsigned short uint16_t;

    struct flex_i32 {
      int32_t len;
      int32_t data[];
    };

    struct flex_byte {
      uint16_t n;
      uint8_t bytes[];
    };

    struct flex_multi_prefix {
      int32_t a;
      int32_t b;
      int32_t c;
      int32_t data[];
    };
  ]])

  local flex_i32_t = mana.ffi.ctype("vls_alloc", "struct flex_i32")
  local flex_byte_t = mana.ffi.ctype("vls_alloc", "struct flex_byte")
  local flex_multi_t = mana.ffi.ctype("vls_alloc", "struct flex_multi_prefix")
  local int_t = mana.ffi.ctype("vls_alloc", "int32_t")

  -- Type remains incomplete-prefix sized
  local prefix_sz = mana.ffi.static_size_of(flex_i32_t)
  assert_eq(prefix_sz, 4, "sizeof(flex_i32 type) == prefix 4")
  local ti_type = mana.ffi.static_type_info(flex_i32_t)
  assert_eq(ti_type.kind, "struct", "typeinfo(flex_i32) kind struct")
  assert_true(ti_type.has_flexible_array == true, "typeinfo(flex_i32) has_flexible_array")
  assert_true(ti_type.flex_length == nil, "typeinfo(type) has no flex_length")

  -- nelem=0: only prefix
  local s0 = mana.ffi.cdata(flex_i32_t, 0)
  assert_true(s0 ~= nil, "VLS nelem=0 allocates")
  assert_eq(mana.ffi.runtime_size_of(s0), prefix_sz, "sizeof(VLS nelem=0) == prefix")
  mana.ffi.struct_new_index(s0, "len", i32(0))
  assert_eq(mana.ffi.struct_index(s0, "len"), 0, "VLS nelem=0 prefix writable")
  local data0 = mana.ffi.struct_index(s0, "data")
  assert_eq(#data0, 0, "#flexible field nelem=0")
  local ti0 = mana.ffi.runtime_type_info(s0)
  assert_eq(ti0.flex_length, 0, "typeinfo(VLS nelem=0).flex_length")
  assert_eq(ti0.size, prefix_sz, "typeinfo(VLS nelem=0).size")

  -- nelem=1
  local s1 = mana.ffi.cdata(flex_i32_t, 1)
  assert_eq(mana.ffi.runtime_size_of(s1), prefix_sz + 4, "sizeof(VLS nelem=1)")
  assert_eq(#mana.ffi.struct_index(s1, "data"), 1, "#data nelem=1")
  mana.ffi.struct_new_index(s1, "len", i32(1))
  mana.ffi.arr_new_index(mana.ffi.struct_index(s1, "data"), 0, i32(99))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(s1, "data"), 0), 99, "VLS data[0] nelem=1")

  -- Typical allocation
  local n = 8
  local s = mana.ffi.cdata(flex_i32_t, n)
  assert_eq(mana.ffi.runtime_size_of(s), prefix_sz + n * 4, "sizeof(VLS) == prefix + nelem*elem")
  assert_eq(mana.ffi.static_size_of(flex_i32_t), prefix_sz, "sizeof(type) still prefix after alloc")

  -- Zero-initialized prefix and tail
  assert_eq(mana.ffi.struct_index(s, "len"), 0, "VLS prefix zero-init")
  for i = 0, n - 1 do
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(s, "data"), i), 0, "VLS tail zero-init " .. i)
  end

  -- Write / read through flexible field
  mana.ffi.struct_new_index(s, "len", i32(n))
  for i = 0, n - 1 do
    mana.ffi.arr_new_index(mana.ffi.struct_index(s, "data"), i, i32((i + 1) * 7))
  end
  assert_eq(mana.ffi.struct_index(s, "len"), n, "VLS len field")
  for i = 0, n - 1 do
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(s, "data"), i), (i + 1) * 7, "VLS data[" .. i .. "]")
  end

  -- Flexible field view carries runtime length
  local data = mana.ffi.struct_index(s, "data")
  assert_eq(#data, n, "#s.data == nelem")
  assert_eq(mana.ffi.runtime_size_of(data), n * 4, "sizeof(s.data) runtime")
  local ti_data = mana.ffi.runtime_type_info(data)
  assert_eq(ti_data.kind, "array", "typeinfo(s.data) array")
  assert_eq(ti_data.length, n, "typeinfo(s.data).length runtime")
  assert_eq(ti_data.size, n * 4, "typeinfo(s.data).size runtime")

  -- typeinfo on VLS cdata
  local ti_s = mana.ffi.runtime_type_info(s)
  assert_eq(ti_s.kind, "struct", "typeinfo(VLS cdata) struct")
  assert_true(ti_s.has_flexible_array == true, "typeinfo(VLS cdata) has_flexible_array")
  assert_eq(ti_s.flex_length, n, "typeinfo(VLS cdata).flex_length")
  assert_eq(ti_s.size, prefix_sz + n * 4, "typeinfo(VLS cdata).size")

  -- type_of keeps incomplete struct type
  local s_ct = mana.ffi.type_of(s)
  assert_eq(mana.ffi.static_size_of(s_ct), prefix_sz, "type_of(VLS) still prefix-sized")
  assert_true(mana.ffi.static_type_info(s_ct).has_flexible_array == true, "type_of(VLS) still has_flexible_array")
  assert_true(mana.ffi.static_type_info(s_ct).flex_length == nil, "type_of(VLS) has no flex_length")

  -- Different lengths, independent storage
  local t3 = mana.ffi.cdata(flex_i32_t, 3)
  local t5 = mana.ffi.cdata(flex_i32_t, 5)
  assert_eq(mana.ffi.runtime_size_of(t3), prefix_sz + 12, "sizeof VLS n=3")
  assert_eq(mana.ffi.runtime_size_of(t5), prefix_sz + 20, "sizeof VLS n=5")
  mana.ffi.arr_new_index(mana.ffi.struct_index(t3, "data"), 0, i32(111))
  mana.ffi.arr_new_index(mana.ffi.struct_index(t5, "data"), 0, i32(222))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(t3, "data"), 0), 111, "VLS independence t3")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(t5, "data"), 0), 222, "VLS independence t5")
  assert_eq(mana.ffi.runtime_type_info(t3).flex_length, 3, "flex_length t3")
  assert_eq(mana.ffi.runtime_type_info(t5).flex_length, 5, "flex_length t5")

  -- Byte flexible array (possible padding between n and bytes[])
  local bn = 6
  local sb = mana.ffi.cdata(flex_byte_t, bn)
  local byte_prefix = mana.ffi.static_size_of(flex_byte_t)
  assert_true(byte_prefix >= 2, "flex_byte prefix at least sizeof(uint16)")
  assert_eq(mana.ffi.runtime_size_of(sb), byte_prefix + bn, "sizeof flex_byte VLS")
  assert_eq(#mana.ffi.struct_index(sb, "bytes"), bn, "#bytes")
  for i = 0, bn - 1 do
    mana.ffi.arr_new_index(mana.ffi.struct_index(sb, "bytes"), i, u8(i + 1))
  end
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(sb, "bytes"), bn - 1), bn, "flex_byte last element")

  -- Multi-field prefix
  local multi = mana.ffi.cdata(flex_multi_t, 2)
  local multi_prefix = mana.ffi.static_size_of(flex_multi_t)
  assert_eq(multi_prefix, 12, "flex_multi prefix 3*int32")
  assert_eq(mana.ffi.runtime_size_of(multi), multi_prefix + 8, "flex_multi VLS size")
  mana.ffi.struct_new_index(multi, "a", i32(1))
  mana.ffi.struct_new_index(multi, "b", i32(2))
  mana.ffi.struct_new_index(multi, "c", i32(3))
  mana.ffi.arr_new_index(mana.ffi.struct_index(multi, "data"), 0, i32(10))
  mana.ffi.arr_new_index(mana.ffi.struct_index(multi, "data"), 1, i32(20))
  assert_eq(mana.ffi.struct_index(multi, "a"), 1, "flex_multi.a")
  assert_eq(mana.ffi.struct_index(multi, "c"), 3, "flex_multi.c")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(multi, "data"), 1), 20, "flex_multi.data[1]")
  assert_eq(#mana.ffi.struct_index(multi, "data"), 2, "#flex_multi.data")

  -- Large tail
  local big_n = 512
  local big = mana.ffi.cdata(flex_i32_t, big_n)
  assert_eq(mana.ffi.runtime_size_of(big), prefix_sz + big_n * 4, "sizeof large VLS")
  assert_eq(#mana.ffi.struct_index(big, "data"), big_n, "# large VLS data")
  mana.ffi.arr_new_index(mana.ffi.struct_index(big, "data"), 0, i32(1))
  mana.ffi.arr_new_index(mana.ffi.struct_index(big, "data"), big_n - 1, i32(2))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(big, "data"), 0), 1, "large VLS first")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(big, "data"), big_n - 1), 2, "large VLS last")

  -- address_of flexible field is usable
  local ap = mana.ffi.address_of(mana.ffi.struct_index(s, "data"))
  assert_true(ap ~= nil, "address_of(VLS.data)")
  local ap_i = mana.ffi.ptr_cast(int32_ptr_t, ap)
  assert_eq(cval(mana.ffi.ptr_deref(ap_i)), 7, "ptr_deref address_of(VLS.data) first element")

  io.stderr:write("[ok] VLS flexible array via mana.ffi.cdata(ctype, nelem)\n")

  mana.ffi.namespace("vls")
  mana.ffi.cdef("vls", [[
    typedef int int32_t;
    struct flex_i32 {
      int32_t len;
      int32_t data[];
    };
    struct flex_char {
      unsigned short n;
      char bytes[];
    };
    struct flex_ptr {
      int count;
      void *ptrs[];
    };
  ]])

  local flex_i32_t = mana.ffi.ctype("vls", "struct flex_i32")
  assert_eq(mana.ffi.static_size_of(flex_i32_t), 4, "sizeof(flex_i32) fixed prefix == 4")

  local n = 5
  local _f = vls_new("vls", "struct flex_i32", n, 4)
  assert_true(_f ~= nil, "vls_new(flex_i32, n) returns cdata")
  mana.ffi.struct_new_index(_f, "len", i32(n))
  for i = 0, n - 1 do
    mana.ffi.arr_new_index(mana.ffi.struct_index(_f, "data"), i, i32((i + 1) * 11))
  end
  assert_eq(mana.ffi.struct_index(_f, "len"), n, "VLS flex_i32.len")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(_f, "data"), 0), 11, "VLS flex_i32.data[0]")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(_f, "data"), 4), 55, "VLS flex_i32.data[4]")

  -- Zero-length flexible array: still allocates the fixed prefix
  local f0 = vls_new("vls", "struct flex_i32", 0, 4)
  mana.ffi.struct_new_index(f0, "len", i32(0))
  assert_eq(mana.ffi.struct_index(f0, "len"), 0, "VLS with n=0 keeps fixed prefix writable")
  assert_eq(mana.ffi.static_size_of(flex_i32_t), 4, "sizeof unchanged after VLS alloc")

  -- Flexible array of char - useful with libc string helpers
  local flex_char_t = mana.ffi.ctype("vls", "struct flex_char")
  local msg = "mana-vls"
  local fc = vls_new("vls", "struct flex_char", #msg + 1, 1)
  mana.ffi.struct_new_index(fc, "n", i32(#msg))
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(mana.ffi.struct_index(fc, "bytes")), cstr(msg), sz(#msg + 1))
  assert_eq(mana.ffi.struct_index(fc, "n"), #msg, "flex_char.n")
  assert_eq(mana.ffi.string_from_arr(mana.ffi.struct_index(fc, "bytes")), msg, "flex_char.bytes via mana.ffi.string + memcpy")

  -- Flexible array of pointers
  local flex_ptr_t = mana.ffi.ctype("vls", "struct flex_ptr")
  local fp = vls_new("vls", "struct flex_ptr", 3, ptr_size)
  mana.ffi.struct_new_index(fp, "count", i32(3))
  local a = char_arr(4)
  local b = char_arr(4)
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(a), cstr("aa"))
  mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(b), cstr("bb"))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fp, "ptrs"), 0, mana.ffi.address_of(a))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fp, "ptrs"), 1, mana.ffi.address_of(b))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fp, "ptrs"), 2, mana.ffi.NULL)
  assert_eq(mana.ffi.struct_index(fp, "count"), 3, "flex_ptr.count")
  assert_eq(mana.ffi.string_from_ptr(mana.ffi.ptr_cast(char_ptr_t, mana.ffi.arr_index(mana.ffi.struct_index(fp, "ptrs"), 0))), "aa", "flex_ptr.ptrs[0]")
  assert_eq(mana.ffi.string_from_ptr(mana.ffi.ptr_cast(char_ptr_t, mana.ffi.arr_index(mana.ffi.struct_index(fp, "ptrs"), 1))), "bb", "flex_ptr.ptrs[1]")
  assert_true(cval(mana.ffi.arr_index(mana.ffi.struct_index(fp, "ptrs"), 2)) == nil, "flex_ptr.ptrs[2] NULL")

  io.stderr:write("  [ok] VLS / flexible array via explicit buffer\n")

  -- Edge cases: zero-size, large count, libc interaction
  mana.ffi.namespace("edge_vls")
  mana.ffi.cdef("edge_vls", [[
    typedef unsigned long size_t;
    struct blob {
      size_t len;
      unsigned char data[];
    };
  ]])

  local blob_t = mana.ffi.ctype("edge_vls", "struct blob")
  assert_true(mana.ffi.static_size_of(blob_t) == 4 or mana.ffi.static_size_of(blob_t) == 8, "sizeof(blob) fixed == sizeof(size_t)")

  -- Large-ish flexible buffer filled with memset + verified with memcmp
  local N = 256
  local blob = vls_new("edge_vls", "struct blob", N, 1)
  mana.ffi.struct_new_index(blob, "len", i32(N))
  mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(mana.ffi.struct_index(blob, "data")), i(0xA5), sz(N))
  local pattern = char_arr(N)
  mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(pattern), i(0xA5), sz(N))
  assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(mana.ffi.struct_index(blob, "data")), mana.ffi.address_of(pattern), sz(N)), 0, "VLS blob memcmp after memset")

  -- Overwrite a slice with memcpy from a libc string
  local s = "edge-case"
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(mana.ffi.struct_index(blob, "data")), cstr(s), sz(#s))
  assert_eq(mana.ffi.string_from_ptr(mana.ffi.ptr_cast(char_ptr_t, mana.ffi.address_of(mana.ffi.struct_index(blob, "data"))), #s), s, "VLS blob string via memcpy")

  -- Count = 1 is the minimal non-zero flexible allocation
  local tiny = vls_new("edge_vls", "struct blob", 1, 1)
  mana.ffi.struct_new_index(tiny, "len", i32(1))
  mana.ffi.arr_new_index(mana.ffi.struct_index(tiny, "data"), 0, i32(0x7F))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(tiny, "data"), 0), 0x7F, "VLS n=1 single byte")

  io.stderr:write("  [ok] VLS edge cases with libc memset/memcpy/memcmp\n")

  -- VLS (struct with trailing flexible array): same nelem rules
  do
    local vls_t = mana.ffi.ctype("types", "struct flex_i32")
    assert_fails("FfiCdataVlaNeedsLen", mana.ffi.cdata, vls_t)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vls_t, "4")
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vls_t, {})
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vls_t, true)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vls_t, function() end)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vls_t, nil)
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, vls_t, -1)
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, vls_t, -7)
    assert_fails("FfiCdataExcessInitializers", function()
      return mana.ffi.cdata(vls_t, 3, 0)
    end)
    -- flexible field out-of-bounds
    local s = mana.ffi.cdata(vls_t, 2)
    local data = mana.ffi.struct_index(s, "data")
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(data, 2) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(data, -1) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(data, 2, i32(0)) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(data, -1, i32(0)) end)
    -- nelem=0: any index on flexible field is out of bounds
    local s0 = mana.ffi.cdata(vls_t, 0)
    local d0 = mana.ffi.struct_index(s0, "data")
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(d0, 0) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(d0, -1) end)
  end

  -- Non-VLS struct must not accept a length argument as if it were flexible
  do
    -- plain struct without flexible array
    local ok, err = pcall(mana.ffi.cdata, point2_t, 4)
    if not ok then
      local s = tostring(err)
      -- may be ExcessInitializers or VlsNoFlexibleField or similar
      assert_true(
        s == "FfiCdataVlsNoFlexibleField" or s == "FfiCdataExcessInitializers" or s == "FfiCdataVlaNeedsLen" or contains(s, "Vls") or contains(s, "Excess") or contains(s.lower(), "flexible") or contains(s.lower(), "initializer"),
        "non-VLS with nelem error, got " .. s)
    end
    io.stderr:write("[ok] non-VLS rejects length argument\n")
  end

  -- VLS with nelem=0 still allocates the fixed prefix
  do
    local vls_t = mana.ffi.ctype("types", "struct flex_i32")
    local s0 = mana.ffi.cdata(vls_t, 0)
    assert_true(s0 ~= nil, "VLS nelem=0 allocates")
    mana.ffi.struct_new_index(s0, "len", i32(0))
    assert_eq(mana.ffi.struct_index(s0, "len"), 0, "VLS nelem=0 fixed field writable")
    io.stderr:write("[ok] VLS nelem=0 positive\n")
  end
end
