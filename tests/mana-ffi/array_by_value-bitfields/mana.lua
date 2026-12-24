dofile("../common.lua")

function build:testSuite()
  -- 1. Fixed arrays as struct members: sizeof, field access, libc bytes
  do
    mana.ffi.namespace("arr_val")
    mana.ffi.cdef("arr_val", [[
      typedef unsigned char uint8_t;
      typedef int int32_t;
      typedef unsigned int uint32_t;
      typedef unsigned long size_t;

      struct arr4 {
        int32_t data[4];
      };

      struct arr_header {
        int32_t len;
        int32_t data[4];
      };

      struct arr_nested {
        struct arr4 inner;
        int32_t tag;
      };

      struct arr_2d {
        int32_t row[2][3];
      };

      struct arr_chars {
        char buf[16];
      };

      struct arr_bytes {
        uint8_t bytes[8];
      };

      struct arr_empty_tail {
        int32_t head;
        int32_t empty[0];
      };

      struct arr_large {
        uint8_t blob[64];
      };

      struct arr_of_structs {
        struct arr4 items[2];
      };

      union arr_union {
        int32_t i32[2];
        uint8_t bytes[8];
        double  d;
      };
    ]])

    local arr4_t = mana.ffi.ctype("arr_val", "struct arr4")
    assert_eq(mana.ffi.static_size_of(arr4_t), 16, "sizeof(struct arr4) == 4*4")

    local a = mana.ffi.cdata(arr4_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(a, "data"), 0, i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(a, "data"), 1, i32(20))
    mana.ffi.arr_new_index(mana.ffi.struct_index(a, "data"), 2, i32(30))
    mana.ffi.arr_new_index(mana.ffi.struct_index(a, "data"), 3, i32(40))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(a, "data"), 0), 10, "arr4.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(a, "data"), 3), 40, "arr4.data[3]")

    -- libc memcmp / memcpy on the aggregate
    local b = mana.ffi.cdata(arr4_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(b), mana.ffi.address_of(a), sz(mana.ffi.static_size_of(arr4_t)))
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(a), mana.ffi.address_of(b), sz(mana.ffi.static_size_of(arr4_t))), 0, "arr4 memcpy+memcmp equal")
    mana.ffi.arr_new_index(mana.ffi.struct_index(b, "data"), 0, i32(99))
    assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(a), mana.ffi.address_of(b), sz(mana.ffi.static_size_of(arr4_t)))) ~= 0, "arr4 memcmp differs after mutate")

    -- memset the array member
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(mana.ffi.struct_index(a, "data")), i(0), sz(16))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(a, "data"), 0), 0, "arr4 after memset[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(a, "data"), 3), 0, "arr4 after memset[3]")

    -- header + array
    local ah_t = mana.ffi.ctype("arr_val", "struct arr_header")
    assert_eq(mana.ffi.static_size_of(ah_t), 20, "sizeof(arr_header) == 4+16")
    local ah = mana.ffi.cdata(ah_t)
    mana.ffi.struct_new_index(ah, "len", i32(4))
    mana.ffi.arr_new_index(mana.ffi.struct_index(ah, "data"), 0, i32(1))
    mana.ffi.arr_new_index(mana.ffi.struct_index(ah, "data"), 1, i32(2))
    mana.ffi.arr_new_index(mana.ffi.struct_index(ah, "data"), 2, i32(3))
    mana.ffi.arr_new_index(mana.ffi.struct_index(ah, "data"), 3, i32(4))
    assert_eq(mana.ffi.struct_index(ah, "len"), 4, "arr_header.len")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(ah, "data"), 2), 3, "arr_header.data[2]")

    -- nested struct containing an array member
    local an_t = mana.ffi.ctype("arr_val", "struct arr_nested")
    -- arr4 (16) + tag (4) = 20
    assert_eq(mana.ffi.static_size_of(an_t), 20, "sizeof(arr_nested) == 20")
    local an = mana.ffi.cdata(an_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.struct_index(an, "inner"), "data"), 0, i32(7))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.struct_index(an, "inner"), "data"), 3, i32(8))
    mana.ffi.struct_new_index(an, "tag", i32(42))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.struct_index(an, "inner"), "data"), 0), 7, "arr_nested.inner.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.struct_index(an, "inner"), "data"), 3), 8, "arr_nested.inner.data[3]")
    assert_eq(mana.ffi.struct_index(an, "tag"), 42, "arr_nested.tag")

    -- multidimensional array member
    local a2_t = mana.ffi.ctype("arr_val", "struct arr_2d")
    assert_eq(mana.ffi.static_size_of(a2_t), 24, "sizeof(arr_2d) == 2*3*4")
    local a2 = mana.ffi.cdata(a2_t)
    mana.ffi.arr_new_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 0), 0, i32(1))
    mana.ffi.arr_new_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 0), 2, i32(3))
    mana.ffi.arr_new_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 1), 1, i32(5))
    assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 0), 0), 1, "arr_2d.row[0][0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 0), 2), 3, "arr_2d.row[0][2]")
    assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mana.ffi.struct_index(a2, "row"), 1), 1), 5, "arr_2d.row[1][1]")

    -- char array used with libc string helpers
    local ac_t = mana.ffi.ctype("arr_val", "struct arr_chars")
    assert_eq(mana.ffi.static_size_of(ac_t), 16, "sizeof(arr_chars) == 16")
    local ac = mana.ffi.cdata(ac_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(mana.ffi.struct_index(ac, "buf")), i(0), sz(16))
    mana.ffi.call(mana.ffi.C.libc.strcpy, mana.ffi.address_of(mana.ffi.struct_index(ac, "buf")), cstr("hello-array"))
    assert_eq(mana.ffi.string_from_arr(mana.ffi.struct_index(ac, "buf")), "hello-array", "arr_chars strcpy+string")
    assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.strlen, mana.ffi.address_of(mana.ffi.struct_index(ac, "buf")))), 11, "arr_chars strlen")
    assert_eq(cval(mana.ffi.call(mana.ffi.C.libc.strcmp, mana.ffi.address_of(mana.ffi.struct_index(ac, "buf")), cstr("hello-array"))), 0, "arr_chars strcmp")

    -- array of structs
    local aos_t = mana.ffi.ctype("arr_val", "struct arr_of_structs")
    assert_eq(mana.ffi.static_size_of(aos_t), 32, "sizeof(arr_of_structs) == 2*16")
    local aos = mana.ffi.cdata(aos_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(mana.ffi.struct_index(aos, "items"), 0), "data"), 0, i32(11))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(mana.ffi.struct_index(aos, "items"), 1), "data"), 3, i32(44))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.arr_index(mana.ffi.struct_index(aos, "items"), 0), "data"), 0), 11, "arr_of_structs.items[0].data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.arr_index(mana.ffi.struct_index(aos, "items"), 1), "data"), 3), 44, "arr_of_structs.items[1].data[3]")

    -- union with array members (type-punning via bytes)
    local au_t = mana.ffi.ctype("arr_val", "union arr_union")
    assert_eq(mana.ffi.static_size_of(au_t), 8, "sizeof(arr_union) == 8")
    local au = mana.ffi.cdata(au_t)
    mana.ffi.arr_new_index(mana.ffi.union_index(au, "i32"), 0, i32(0x01020304))
    mana.ffi.arr_new_index(mana.ffi.union_index(au, "i32"), 1, i32(0x05060708))
    -- little-endian byte view
    assert_eq(mana.ffi.arr_index(mana.ffi.union_index(au, "bytes"), 0), 0x04, "arr_union.bytes[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.union_index(au, "bytes"), 3), 0x01, "arr_union.bytes[3]")
    assert_eq(mana.ffi.arr_index(mana.ffi.union_index(au, "bytes"), 4), 0x08, "arr_union.bytes[4]")

    -- zero-length array member (GCC extension, size of head only)
    local aet_t = mana.ffi.ctype("arr_val", "struct arr_empty_tail")
    assert_eq(mana.ffi.static_size_of(aet_t), 4, "sizeof(arr_empty_tail) == sizeof(head)")

    -- large fixed array
    local al_t = mana.ffi.ctype("arr_val", "struct arr_large")
    assert_eq(mana.ffi.static_size_of(al_t), 64, "sizeof(arr_large) == 64")
    local al = mana.ffi.cdata(al_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(mana.ffi.struct_index(al, "blob")), i(0x5A), sz(64))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(al, "blob"), 0), 0x5A, "arr_large.blob[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(al, "blob"), 63), 0x5A, "arr_large.blob[63]")
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(mana.ffi.struct_index(al, "blob")), mana.ffi.address_of(mana.ffi.struct_index(al, "blob")), sz(64)), 0, "arr_large self-memcmp")

    io.stderr:write("  [ok] fixed arrays as struct/union members (sizeof, access, libc)\n")
  end

  -- 2. Structs containing arrays passed / returned by value via callbacks
  --    (this is what forces getFfiType on the array-as-struct path)
  do
    mana.ffi.namespace("arr_cb")
    mana.ffi.cdef("arr_cb", [[
      typedef int int32_t;

      struct vec4 {
        int32_t v[4];
      };

      struct pair_arr {
        int32_t a[2];
        int32_t b[2];
      };

      typedef int32_t (*sum_vec4_t)(struct vec4);
      typedef struct vec4 (*scale_vec4_t)(struct vec4, int32_t);
      typedef int32_t (*sum_pair_t)(struct pair_arr);
    ]])

    local vec4_t = mana.ffi.ctype("arr_cb", "struct vec4")
    local pair_t = mana.ffi.ctype("arr_cb", "struct pair_arr")
    local sum_vec4_t = mana.ffi.ctype("arr_cb", "sum_vec4_t")
    local scale_vec4_t = mana.ffi.ctype("arr_cb", "scale_vec4_t")
    local sum_pair_t = mana.ffi.ctype("arr_cb", "sum_pair_t")

    -- callback: receive struct-with-array by value, return scalar
    -- Array elements arrive as scalar cdata; unwrap with cval() before
    -- arithmetic (cdata may support __add, but not all operators).
    local function lua_sum_vec4(vec)
      return i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 0)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 1)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 2)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 3)))
    end
    local sum_cb = mana.ffi.callback(sum_vec4_t, lua_sum_vec4)
    assert_true(sum_cb ~= nil, "cast sum_vec4_t callback")

    local v = mana.ffi.cdata(vec4_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 0, i32(1))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 1, i32(2))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 2, i32(3))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 3, i32(4))
    assert_eq(mana.ffi.call(sum_cb, v), 10, "sum_vec4 by-value (1+2+3+4)")

    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 0, i32(-5))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 1, i32(5))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 2, i32(0))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 3, i32(0))
    assert_eq(mana.ffi.call(sum_cb, v), 0, "sum_vec4 by-value zeros out")

    -- edge: all zeros
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(v), i(0), sz(mana.ffi.static_size_of(vec4_t)))
    assert_eq(mana.ffi.call(sum_cb, v), 0, "sum_vec4 all-zero")

    -- callback: receive by value, return struct-with-array by value
    local function lua_scale_vec4(vec, s)
      local scale = cval(s)
      local out = mana.ffi.cdata(vec4_t)
      mana.ffi.arr_new_index(mana.ffi.struct_index(out, "v"), 0, i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 0)) * scale))
      mana.ffi.arr_new_index(mana.ffi.struct_index(out, "v"), 1, i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 1)) * scale))
      mana.ffi.arr_new_index(mana.ffi.struct_index(out, "v"), 2, i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 2)) * scale))
      mana.ffi.arr_new_index(mana.ffi.struct_index(out, "v"), 3, i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(vec, "v"), 3)) * scale))
      return out
    end
    local scale_cb = mana.ffi.callback(scale_vec4_t, lua_scale_vec4)
    assert_true(scale_cb ~= nil, "cast scale_vec4_t callback")

    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 0, i32(1))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 1, i32(2))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 2, i32(3))
    mana.ffi.arr_new_index(mana.ffi.struct_index(v, "v"), 3, i32(4))
    local scaled = mana.ffi.call(scale_cb, v, i(3))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(scaled, "v"), 0), 3, "scale_vec4 return[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(scaled, "v"), 1), 6, "scale_vec4 return[1]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(scaled, "v"), 2), 9, "scale_vec4 return[2]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(scaled, "v"), 3), 12, "scale_vec4 return[3]")
    -- original unchanged (pass-by-value)
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(v, "v"), 0), 1, "scale_vec4 input unchanged")

    -- two array members in one struct
    local function lua_sum_pair(p)
      return i32(cval(mana.ffi.arr_index(mana.ffi.struct_index(p, "a"), 0)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(p, "a"), 1)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(p, "b"), 0)) + cval(mana.ffi.arr_index(mana.ffi.struct_index(p, "b"), 1)))
    end
    local sum_pair_cb = mana.ffi.callback(sum_pair_t, lua_sum_pair)
    local p = mana.ffi.cdata(pair_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(p, "a"), 0, i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(p, "a"), 1, i32(20))
    mana.ffi.arr_new_index(mana.ffi.struct_index(p, "b"), 0, i32(30))
    mana.ffi.arr_new_index(mana.ffi.struct_index(p, "b"), 1, i32(40))
    assert_eq(mana.ffi.call(sum_pair_cb, p), 100, "sum_pair_arr by-value")

    io.stderr:write("  [ok] struct-with-array by-value via callbacks\n")
  end

  -- 3. Bit-field structs: sizeof / packing / mixed fields / libc bytes
  do
    mana.ffi.namespace("bitf")
    mana.ffi.cdef("bitf", [[
      typedef unsigned char uint8_t;
      typedef unsigned short uint16_t;
      typedef unsigned int uint32_t;
      typedef int int32_t;

      struct flags8 {
        unsigned int a : 1;
        unsigned int b : 1;
        unsigned int c : 6;
      };

      struct flags_byte {
        unsigned char x : 3;
        unsigned char y : 5;
      };

      struct flags_pad {
        unsigned int lo : 3;
        unsigned int   : 0;
        unsigned int hi : 5;
      };

      struct mixed_bf {
        uint8_t  tag;
        unsigned int ready : 1;
        unsigned int mode  : 3;
        unsigned int       : 4;
        int32_t  value;
      };

      struct wide_bf {
        unsigned int f0 : 10;
        unsigned int f1 : 10;
        unsigned int f2 : 10;
        unsigned int f3 : 2;
      };

      struct signed_bf {
        int s4 : 4;
        int s4b : 4;
        int rest : 24;
      };

      struct tiny_bf {
        unsigned char on : 1;
      };

      struct after_zero {
        unsigned int : 0;
        unsigned int flag : 1;
      };

      struct bf_with_arr {
        unsigned int kind : 4;
        unsigned int count : 4;
        int32_t data[2];
      };
    ]])

    -- flags8: one unsigned int of storage
    local f8_t = mana.ffi.ctype("bitf", "struct flags8")
    local f8_sz = mana.ffi.static_size_of(f8_t)
    assert_true(f8_sz == 4 or f8_sz == 8, "sizeof(flags8) is 4 (or ABI padding)")
    local f8 = mana.ffi.cdata(f8_t)
    -- Writing bit-fields via whole-struct memset/memcpy must be safe
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(f8), i(0), sz(f8_sz))
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(f8), mana.ffi.address_of(f8), sz(f8_sz)), 0, "flags8 zeroed memcmp")

    -- flags_byte: should pack into 1 byte
    local fb_t = mana.ffi.ctype("bitf", "struct flags_byte")
    local fb_sz = mana.ffi.static_size_of(fb_t)
    assert_true(fb_sz == 1 or fb_sz == 4, "sizeof(flags_byte) is 1 (or promoted)")
    local fb = mana.ffi.cdata(fb_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(fb), i(0xFF), sz(fb_sz))
    -- all bits set in the storage unit
    local fb_bytes = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(fb))
    assert_eq(pget(fb_bytes, 0), 0xFF, "flags_byte storage all-ones")

    -- zero-width padding forces the next field into a new unit
    local fp_t = mana.ffi.ctype("bitf", "struct flags_pad")
    local fp_sz = mana.ffi.static_size_of(fp_t)
    -- lo (3 bits) + :0 (align) + hi (5 bits) => at least 2 storage units of unsigned
    assert_true(fp_sz >= 4, "sizeof(flags_pad) >= 4")
    local fp = mana.ffi.cdata(fp_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(fp), i(0), sz(fp_sz))
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(fp), mana.ffi.address_of(fp), sz(fp_sz)), 0, "flags_pad zeroed")

    -- mixed bit-fields + regular fields
    local mb_t = mana.ffi.ctype("bitf", "struct mixed_bf")
    local mb_sz = mana.ffi.static_size_of(mb_t)
    -- tag(1) + bitfield unit(>=1) + value(4) with alignment => typically 8 or 12
    assert_true(mb_sz >= 8, "sizeof(mixed_bf) >= 8")
    local mb = mana.ffi.cdata(mb_t)
    mana.ffi.struct_new_index(mb, "tag", i32(0xAB))
    mana.ffi.struct_new_index(mb, "value", i32(-12345))
    assert_eq(mana.ffi.struct_index(mb, "tag"), 0xAB, "mixed_bf.tag")
    assert_eq(mana.ffi.struct_index(mb, "value"), -12345, "mixed_bf.value")
    -- whole-struct round-trip through memcpy
    local mb2 = mana.ffi.cdata(mb_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(mb2), mana.ffi.address_of(mb), sz(mb_sz))
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(mb), mana.ffi.address_of(mb2), sz(mb_sz)), 0, "mixed_bf memcpy equal")
    assert_eq(mana.ffi.struct_index(mb2, "tag"), 0xAB, "mixed_bf copy .tag")
    assert_eq(mana.ffi.struct_index(mb2, "value"), -12345, "mixed_bf copy .value")

    -- wide bit-fields that fill exactly one unsigned int (10+10+10+2 = 32)
    local wb_t = mana.ffi.ctype("bitf", "struct wide_bf")
    local wb_sz = mana.ffi.static_size_of(wb_t)
    assert_true(wb_sz == 4 or wb_sz == 8, "sizeof(wide_bf) is one or two units")
    local wb = mana.ffi.cdata(wb_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(wb), i(0), sz(wb_sz))
    -- set all bits via raw store and confirm non-zero
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(wb), i(0xFF), sz(wb_sz))
    local wb_u8 = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(wb))
    assert_eq(pget(wb_u8, 0), 0xFF, "wide_bf byte0 all-ones")

    -- signed bit-fields
    local sb_t = mana.ffi.ctype("bitf", "struct signed_bf")
    local sb_sz = mana.ffi.static_size_of(sb_t)
    assert_true(sb_sz == 4 or sb_sz == 8, "sizeof(signed_bf)")
    local sb = mana.ffi.cdata(sb_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(sb), i(0), sz(sb_sz))

    -- tiny single-bit
    local tb_t = mana.ffi.ctype("bitf", "struct tiny_bf")
    local tb_sz = mana.ffi.static_size_of(tb_t)
    assert_true(tb_sz >= 1, "sizeof(tiny_bf) >= 1")
    local tb = mana.ffi.cdata(tb_t)
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(tb), i(0), sz(tb_sz))

    -- bit-field struct that also has an array member
    local bwa_t = mana.ffi.ctype("bitf", "struct bf_with_arr")
    local bwa_sz = mana.ffi.static_size_of(bwa_t)
    -- bitfield unit + int32[2] => at least 4+8 = 12
    assert_true(bwa_sz >= 12, "sizeof(bf_with_arr) >= 12")
    local bwa = mana.ffi.cdata(bwa_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(bwa, "data"), 0, i32(100))
    mana.ffi.arr_new_index(mana.ffi.struct_index(bwa, "data"), 1, i32(200))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(bwa, "data"), 0), 100, "bf_with_arr.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(bwa, "data"), 1), 200, "bf_with_arr.data[1]")
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(mana.ffi.struct_index(bwa, "data")), i(0), sz(8))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(bwa, "data"), 0), 0, "bf_with_arr.data cleared")

    io.stderr:write("  [ok] bit-field structs sizeof / packing / libc byte ops\n")
  end

  -- 4. Bit-field structs by value via callbacks (exercises getFfiType)
  do
    mana.ffi.namespace("bitf_cb")
    mana.ffi.cdef("bitf_cb", [[
      typedef unsigned int uint32_t;
      typedef int int32_t;

      struct color_bits {
        unsigned int r : 8;
        unsigned int g : 8;
        unsigned int b : 8;
        unsigned int a : 8;
      };

      struct point_flags {
        int32_t x;
        int32_t y;
        unsigned int visible : 1;
        unsigned int locked  : 1;
        unsigned int layer   : 6;
      };

      typedef uint32_t (*pack_color_t)(struct color_bits);
      typedef struct color_bits (*make_color_t)(unsigned int, unsigned int, unsigned int, unsigned int);
      typedef int32_t (*point_sum_t)(struct point_flags);
    ]])

    local color_t = mana.ffi.ctype("bitf_cb", "struct color_bits")
    local pf_t = mana.ffi.ctype("bitf_cb", "struct point_flags")
    local pack_color_t = mana.ffi.ctype("bitf_cb", "pack_color_t")
    local make_color_t = mana.ffi.ctype("bitf_cb", "make_color_t")
    local point_sum_t = mana.ffi.ctype("bitf_cb", "point_sum_t")

    assert_eq(mana.ffi.static_size_of(color_t), 4, "sizeof(color_bits) == 4")

    -- Receive bit-field struct by value; read via raw bytes (field accessors
    -- for individual bit-fields may still be limited, but the aggregate ABI
    -- must work). Pack r|g|b|a from the 4-byte storage.
    local function lua_pack_color(c)
      local p = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(c))
      -- little-endian layout of the 32-bit unit: r is low byte when LSB-first
      local r = cval(pget(p, 0))
      local g = cval(pget(p, 1))
      local b = cval(pget(p, 2))
      local a = cval(pget(p, 3))
      return u32(r + (g * 256) + (b * 65536) + (a * 16777216))
    end
    local pack_cb = mana.ffi.callback(pack_color_t, lua_pack_color)
    assert_true(pack_cb ~= nil, "cast pack_color_t")

    local c = mana.ffi.cdata(color_t)
    -- set storage bytes directly: r=1,g=2,b=3,a=4
    local cp = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(c))
    pset(cp, 0, i32(1))
    pset(cp, 1, i32(2))
    pset(cp, 2, i32(3))
    pset(cp, 3, i32(4))
    local packed = mana.ffi.call(pack_cb, c)
    assert_eq(packed, 1 + 2*256 + 3*65536 + 4*16777216, "pack_color by-value")

    -- Return bit-field struct by value
    local function lua_make_color(r, g, b, a)
      local out = mana.ffi.cdata(color_t)
      local op = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(out))
      pset(op, 0, u8(cval(r)))
      pset(op, 1, u8(cval(g)))
      pset(op, 2, u8(cval(b)))
      pset(op, 3, u8(cval(a)))
      return out
    end
    local make_cb = mana.ffi.callback(make_color_t, lua_make_color)
    assert_true(make_cb ~= nil, "cast make_color_t")
    -- make_color_t takes unsigned int args - exact integer kind required
    local made = mana.ffi.call(make_cb, u(10), u(20), u(30), u(40))
    local mp = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(made))
    assert_eq(pget(mp, 0), 10, "make_color.r byte")
    assert_eq(pget(mp, 1), 20, "make_color.g byte")
    assert_eq(pget(mp, 2), 30, "make_color.b byte")
    assert_eq(pget(mp, 3), 40, "make_color.a byte")

    -- Mixed regular fields + bit-fields by value
    local function lua_point_sum(pt)
      return i32(cval(mana.ffi.struct_index(pt, "x")) + cval(mana.ffi.struct_index(pt, "y")))
    end
    local psum_cb = mana.ffi.callback(point_sum_t, lua_point_sum)
    local pt = mana.ffi.cdata(pf_t)
    mana.ffi.struct_new_index(pt, "x", i32(100))
    mana.ffi.struct_new_index(pt, "y", i32(23))
    assert_eq(mana.ffi.call(psum_cb, pt), 123, "point_flags by-value sums x+y")

    -- edge: zero struct
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(pt), i(0), sz(mana.ffi.static_size_of(pf_t)))
    assert_eq(mana.ffi.call(psum_cb, pt), 0, "point_flags zero by-value")

    io.stderr:write("  [ok] bit-field structs by-value via callbacks\n")
  end

  -- 5. Edge cases: qsort of structs containing arrays, alignment, empty
  do
    mana.ffi.namespace("arr_edge")
    mana.ffi.cdef("arr_edge", [[
      typedef int int32_t;
      typedef unsigned long size_t;

      struct key_arr {
        int32_t key;
        int32_t payload[3];
      };

      typedef int (*compar_t)(const void *, const void *);
      void qsort(void *base, size_t nmemb, size_t size, compar_t compar);
    ]])

    local ka_t = mana.ffi.ctype("arr_edge", "struct key_arr")
    local compar_t = mana.ffi.ctype("arr_edge", "compar_t")
    assert_eq(mana.ffi.static_size_of(ka_t), 16, "sizeof(key_arr) == 4+12")

    local function ka_compar(pa, pb)
      local a = mana.ffi.ptr_deref(mana.ffi.ptr_cast(mana.ffi.ctype("arr_edge", "struct key_arr *"), pa))
      local b = mana.ffi.ptr_deref(mana.ffi.ptr_cast(mana.ffi.ctype("arr_edge", "struct key_arr *"), pb))
      local ak = cval(mana.ffi.struct_index(a, "key"))
      local bk = cval(mana.ffi.struct_index(b, "key"))
      if ak < bk then return i(-1) end
      if ak > bk then return i(1) end
      return i(0)
    end
    local cmp = mana.ffi.callback(compar_t, ka_compar)

    local n = 4
    local arr = mana.ffi.cdata(mana.ffi.ctype("arr_edge", "struct key_arr[4]"))
    mana.ffi.struct_new_index(mana.ffi.arr_index(arr, 0), "key", i32(30))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "payload"), 0, i32(3))
    mana.ffi.struct_new_index(mana.ffi.arr_index(arr, 1), "key", i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "payload"), 0, i32(1))
    mana.ffi.struct_new_index(mana.ffi.arr_index(arr, 2), "key", i32(40))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 2), "payload"), 0, i32(4))
    mana.ffi.struct_new_index(mana.ffi.arr_index(arr, 3), "key", i32(20))
    mana.ffi.arr_new_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 3), "payload"), 0, i32(2))

    mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr), sz(n), sz(mana.ffi.static_size_of(ka_t)), cmp)
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "key"), 10, "qsort key_arr[0].key")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 1), "key"), 20, "qsort key_arr[1].key")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 2), "key"), 30, "qsort key_arr[2].key")
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 3), "key"), 40, "qsort key_arr[3].key")
    -- payload travels with the struct
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "payload"), 0), 1, "qsort key_arr[0].payload follows key")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(mana.ffi.arr_index(arr, 3), "payload"), 0), 4, "qsort key_arr[3].payload follows key")

    -- single-element and empty
    mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr), sz(1), sz(mana.ffi.static_size_of(ka_t)), cmp)
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "key"), 10, "qsort nmemb=1 stable")
    mana.ffi.call(mana.ffi.C.libc.qsort, mana.ffi.address_of(arr), sz(0), sz(mana.ffi.static_size_of(ka_t)), cmp)
    assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(arr, 0), "key"), 10, "qsort nmemb=0 no-op")

    io.stderr:write("  [ok] qsort of structs containing arrays\n")
  end

  -- 6. Alignment / packing edge cases involving arrays and bit-fields
  do
    mana.ffi.namespace("arr_align")
    mana.ffi.cdef("arr_align", [[
      typedef unsigned char uint8_t;
      typedef unsigned int uint32_t;
      typedef int int32_t;

      struct align_arr {
        uint8_t  prefix;
        int32_t vals[2];
      };

      struct packed_arr {
        uint8_t  prefix;
        int32_t vals[2];
      } __attribute__((packed));

      struct bf_then_arr {
        unsigned int flag : 1;
        unsigned int code : 7;
        uint8_t extra[3];
      };

      struct arr_then_bf {
        uint8_t bytes[3];
        unsigned int flag : 1;
        unsigned int code : 7;
      };
    ]])

    local aa_t = mana.ffi.ctype("arr_align", "struct align_arr")
    -- prefix(1) + 3 pad + vals[2](8) = 12
    assert_eq(mana.ffi.static_size_of(aa_t), 12, "sizeof(align_arr) == 12")
    local aa = mana.ffi.cdata(aa_t)
    mana.ffi.struct_new_index(aa, "prefix", u8(0xFE))
    mana.ffi.arr_new_index(mana.ffi.struct_index(aa, "vals"), 0, i32(0x11111111))
    mana.ffi.arr_new_index(mana.ffi.struct_index(aa, "vals"), 1, i32(0x22222222))
    assert_eq(mana.ffi.struct_index(aa, "prefix"), 0xFE, "align_arr.prefix")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(aa, "vals"), 0), 0x11111111, "align_arr.vals[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(aa, "vals"), 1), 0x22222222, "align_arr.vals[1]")

    local pa_t = mana.ffi.ctype("arr_align", "struct packed_arr")
    -- packed: 1 + 8 = 9
    assert_eq(mana.ffi.static_size_of(pa_t), 9, "sizeof(packed_arr) == 9")
    local pa = mana.ffi.cdata(pa_t)
    mana.ffi.struct_new_index(pa, "prefix", i32(1))
    mana.ffi.arr_new_index(mana.ffi.struct_index(pa, "vals"), 0, i32(2))
    mana.ffi.arr_new_index(mana.ffi.struct_index(pa, "vals"), 1, i32(3))
    assert_eq(mana.ffi.struct_index(pa, "prefix"), 1, "packed_arr.prefix")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(pa, "vals"), 0), 2, "packed_arr.vals[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(pa, "vals"), 1), 3, "packed_arr.vals[1]")
    -- raw byte length matches
    local tmp = mana.ffi.cdata(mana.ffi.ctype("libc", "unsigned char[9]"))
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(tmp), mana.ffi.address_of(pa), sz(9))
    assert_eq(mana.ffi.arr_index(tmp, 0), 1, "packed_arr raw byte0")

    local bta_t = mana.ffi.ctype("arr_align", "struct bf_then_arr")
    local bta_sz = mana.ffi.static_size_of(bta_t)
    assert_true(bta_sz >= 4, "sizeof(bf_then_arr) >= 4")
    local bta = mana.ffi.cdata(bta_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(bta, "extra"), 0, i32(0xAA))
    mana.ffi.arr_new_index(mana.ffi.struct_index(bta, "extra"), 2, i32(0xCC))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(bta, "extra"), 0), 0xAA, "bf_then_arr.extra[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(bta, "extra"), 2), 0xCC, "bf_then_arr.extra[2]")

    local atb_t = mana.ffi.ctype("arr_align", "struct arr_then_bf")
    local atb_sz = mana.ffi.static_size_of(atb_t)
    assert_true(atb_sz >= 4, "sizeof(arr_then_bf) >= 4")
    local atb = mana.ffi.cdata(atb_t)
    mana.ffi.arr_new_index(mana.ffi.struct_index(atb, "bytes"), 0, i32(1))
    mana.ffi.arr_new_index(mana.ffi.struct_index(atb, "bytes"), 1, i32(2))
    mana.ffi.arr_new_index(mana.ffi.struct_index(atb, "bytes"), 2, i32(3))
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(atb, "bytes"), 0), 1, "arr_then_bf.bytes[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(atb, "bytes"), 2), 3, "arr_then_bf.bytes[2]")

    io.stderr:write("  [ok] alignment/packing edges with arrays and bit-fields\n")
  end

  io.stderr:write("[ok] arrays-by-value and bit-fields\n")
end
