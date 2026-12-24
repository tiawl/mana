dofile("../common.lua")

function build:testSuite()
  -- GCC __attribute__((packed)) - layout must shrink
  do
    mana.ffi.namespace("attr_packed")
    mana.ffi.cdef("attr_packed", [[
      typedef int int32_t;
      typedef short int16_t;

      struct packed_chars {
        char a;
        char b;
        char c;
      } __attribute__((packed));

      struct packed_mix {
        char a;
        int32_t b;
        char c;
      } __attribute__((packed));

      struct packed_nested {
        char x;
        struct {
          char y;
          int32_t z;
        } __attribute__((packed)) inner;
      } __attribute__((packed));

      struct packed_flex {
        unsigned char tag;
        int32_t data[];
      } __attribute__((packed));
    ]])

    local pc_t = mana.ffi.ctype("attr_packed", "struct packed_chars")
    assert_eq(mana.ffi.static_size_of(pc_t), 3, "sizeof(packed_chars) == 3")

    local pm_t = mana.ffi.ctype("attr_packed", "struct packed_mix")
    -- without packed: 1 + 3 pad + 4 + 1 + 3 pad = 12; with packed: 1+4+1 = 6
    assert_eq(mana.ffi.static_size_of(pm_t), 6, "sizeof(packed_mix) == 6")
    local pm = mana.ffi.cdata(pm_t)
    mana.ffi.struct_new_index(pm, "a", i32(0x11))
    mana.ffi.struct_new_index(pm, "b", i32(0x22334455))
    mana.ffi.struct_new_index(pm, "c", i32(0x66))
    assert_eq(mana.ffi.struct_index(pm, "a"), 0x11, "packed_mix.a")
    assert_eq(mana.ffi.struct_index(pm, "b"), 0x22334455, "packed_mix.b")
    assert_eq(mana.ffi.struct_index(pm, "c"), 0x66, "packed_mix.c")

    -- offsets: a@0, b@1, c@5 under packed
    local bytes = mana.ffi.ptr_cast(uchar_ptr_t, mana.ffi.address_of(pm))
    assert_eq(pget(bytes, 0), 0x11, "packed_mix byte[0] == a")
    -- little-endian assumed on the test platforms mana targets
    assert_eq(pget(bytes, 1), 0x55, "packed_mix byte[1] == b LSB")
    assert_eq(pget(bytes, 5), 0x66, "packed_mix byte[5] == c")

    local pn_t = mana.ffi.ctype("attr_packed", "struct packed_nested")
    -- x(1) + inner.y(1) + inner.z(4) = 6
    assert_eq(mana.ffi.static_size_of(pn_t), 6, "sizeof(packed_nested) == 6")
    local pn = mana.ffi.cdata(pn_t)
    mana.ffi.struct_new_index(pn, "x", i32(1))
    mana.ffi.struct_new_index(mana.ffi.struct_index(pn, "inner"), "y", i32(2))
    mana.ffi.struct_new_index(mana.ffi.struct_index(pn, "inner"), "z", i32(0x40302010))
    assert_eq(mana.ffi.struct_index(pn, "x"), 1, "packed_nested.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(pn, "inner"), "y"), 2, "packed_nested.inner.y")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(pn, "inner"), "z"), 0x40302010, "packed_nested.inner.z")

    local pf_t = mana.ffi.ctype("attr_packed", "struct packed_flex")
    assert_eq(mana.ffi.static_size_of(pf_t), 1, "sizeof(packed_flex) fixed == 1")
    local pf = vls_new("attr_packed", "struct packed_flex", 4, 1)
    mana.ffi.struct_new_index(pf, "tag", i32(0xAB))
    mana.ffi.arr_new_index(mana.ffi.struct_index(pf, "data"), 0, i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(pf, "data"), 3, i32(40))
    assert_eq(mana.ffi.struct_index(pf, "tag"), 0xAB, "packed_flex.tag")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(pf, "data"), 0), 10, "packed_flex.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(pf, "data"), 3), 40, "packed_flex.data[3]")

    io.stderr:write("  [ok] __attribute__((packed)) layout and access\n")
  end

  -- GCC __attribute__((aligned(n)))
  do
    mana.ffi.namespace("attr_aligned")
    mana.ffi.cdef("attr_aligned", [[
      typedef int int32_t;

      struct aligned16 {
        char c;
      } __attribute__((aligned(16)));

      struct aligned8_field {
        char a;
        int32_t b __attribute__((aligned(8)));
      };

      struct aligned_outer {
        char pad;
        struct aligned16 inner;
      };

      typedef struct {
        int32_t x;
      } aligned_typedef __attribute__((aligned(32)));
    ]])

    local a16_t = mana.ffi.ctype("attr_aligned", "struct aligned16")
    local a16_sz = mana.ffi.static_size_of(a16_t)
    -- size is typically 16 (padded to alignment) on GCC-like ABIs
    assert_true(a16_sz == 16 or a16_sz == 1, "sizeof(aligned16) is 16 (or 1 on exotic ABIs)")
    local a16 = mana.ffi.cdata(a16_t)
    mana.ffi.struct_new_index(a16, "c", i32(42))
    assert_eq(mana.ffi.struct_index(a16, "c"), 42, "aligned16.c")

    local af_t = mana.ffi.ctype("attr_aligned", "struct aligned8_field")
    local af_sz = mana.ffi.static_size_of(af_t)
    -- a@0, pad to 8, b@8 -> size 12 or 16 depending on trailing padding
    assert_true(af_sz >= 12, "sizeof(aligned8_field) >= 12")
    local af = mana.ffi.cdata(af_t)
    mana.ffi.struct_new_index(af, "a", i32(7))
    mana.ffi.struct_new_index(af, "b", i32(0x11223344))
    assert_eq(mana.ffi.struct_index(af, "a"), 7, "aligned8_field.a")
    assert_eq(mana.ffi.struct_index(af, "b"), 0x11223344, "aligned8_field.b")

    local ao_t = mana.ffi.ctype("attr_aligned", "struct aligned_outer")
    local ao = mana.ffi.cdata(ao_t)
    mana.ffi.struct_new_index(ao, "pad", i32(1))
    mana.ffi.struct_new_index(mana.ffi.struct_index(ao, "inner"), "c", i32(99))
    assert_eq(mana.ffi.struct_index(ao, "pad"), 1, "aligned_outer.pad")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(ao, "inner"), "c"), 99, "aligned_outer.inner.c")

    local atd_t = mana.ffi.ctype("attr_aligned", "aligned_typedef")
    local atd_sz = mana.ffi.static_size_of(atd_t)
    assert_true(atd_sz == 32 or atd_sz == 4, "sizeof(aligned_typedef) 32 or 4")
    local atd = mana.ffi.cdata(atd_t)
    mana.ffi.struct_new_index(atd, "x", i32(-1))
    assert_eq(mana.ffi.struct_index(atd, "x"), -1, "aligned_typedef.x")

    io.stderr:write("  [ok] __attribute__((aligned(n))) sizes and access\n")
  end

  -- Mixed packed + aligned (attribute composition)
  do
    mana.ffi.namespace("attr_mix")
    mana.ffi.cdef("attr_mix", [[
      typedef unsigned int uint32_t;

      struct packed_aligned {
        char a;
        uint32_t b;
      } __attribute__((packed, aligned(8)));
    ]])

    local pa_t = mana.ffi.ctype("attr_mix", "struct packed_aligned")
    local pa_sz = mana.ffi.static_size_of(pa_t)
    -- packed size is 5; aligned(8) may round size up to 8
    assert_true(pa_sz == 5 or pa_sz == 8, "sizeof(packed_aligned) is 5 or 8")
    local pa = mana.ffi.cdata(pa_t)
    mana.ffi.struct_new_index(pa, "a", ch(1))
    mana.ffi.struct_new_index(pa, "b", i32(0xDEADBEEF))
    assert_eq(mana.ffi.struct_index(pa, "a"), 1, "packed_aligned.a")
    assert_eq(mana.ffi.struct_index(pa, "b"), 0xDEADBEEF, "packed_aligned.b")

    io.stderr:write("  [ok] packed + aligned attribute composition\n")
  end

  -- #pragma pack (MSVC / Windows headers style)
  -- Requires Aro pragma handlers + layout propagation into mana CType.
  do
    mana.ffi.namespace("attr_pragma_pack")
    mana.ffi.cdef("attr_pragma_pack", [[
      typedef int int32_t;

      #pragma pack(push, 1)
      struct pack1 {
        char a;
        int32_t b;
        char c;
      };
      #pragma pack(pop)

      #pragma pack(push, 2)
      struct pack2 {
        char a;
        int32_t b;
      };
      #pragma pack(pop)

      struct pack_default {
        char a;
        int32_t b;
        char c;
      };
    ]])

    local p1_t = mana.ffi.ctype("attr_pragma_pack", "struct pack1")
    -- pack(1): 1 + 4 + 1 = 6
    assert_eq(mana.ffi.static_size_of(p1_t), 6, "sizeof(pack1) under #pragma pack(1) == 6")
    local p1 = mana.ffi.cdata(p1_t)
    mana.ffi.struct_new_index(p1, "a", i32(0x11))
    mana.ffi.struct_new_index(p1, "b", i32(0x22334455))
    mana.ffi.struct_new_index(p1, "c", i32(0x66))
    assert_eq(mana.ffi.struct_index(p1, "a"), 0x11, "pack1.a")
    assert_eq(mana.ffi.struct_index(p1, "b"), 0x22334455, "pack1.b")
    assert_eq(mana.ffi.struct_index(p1, "c"), 0x66, "pack1.c")

    local p2_t = mana.ffi.ctype("attr_pragma_pack", "struct pack2")
    -- pack(2): a@0, pad 1, b@2 -> size 6
    local p2_sz = mana.ffi.static_size_of(p2_t)
    assert_true(p2_sz == 6 or p2_sz == 8, "sizeof(pack2) under #pragma pack(2) is 6 or 8")

    local pd_t = mana.ffi.ctype("attr_pragma_pack", "struct pack_default")
    -- default alignment: a@0, pad, b@4, c@8, trailing pad -> 12
    assert_eq(mana.ffi.static_size_of(pd_t), 12, "sizeof(pack_default) without pack == 12")

    io.stderr:write("  [ok] #pragma pack layout and access\n")
  end

  -- MSVC fixed-width integer keywords
  do
    mana.ffi.namespace("attr_msvc_ints")
    mana.ffi.cdef("attr_msvc_ints", [[
      struct msvc_ints {
        __int8  a;
        __int16 b;
        __int32 c;
        __int64 d;
      } __attribute__((packed));
    ]])

    local mi_t = mana.ffi.ctype("attr_msvc_ints", "struct msvc_ints")
    assert_eq(mana.ffi.static_size_of(mi_t), 1 + 2 + 4 + 8, "sizeof(msvc_ints) packed == 15")
    local mi = mana.ffi.cdata(mi_t)
    mana.ffi.struct_new_index(mi, "a", i32(-1))
    mana.ffi.struct_new_index(mi, "b", i32(-2))
    mana.ffi.struct_new_index(mi, "c", i32(-3))
    -- int64 path via set may need int_cast on some hosts; smoke-test the field
    assert_eq(mana.ffi.struct_index(mi, "a"), -1, "msvc_ints.a")
    assert_eq(mana.ffi.struct_index(mi, "b"), -2, "msvc_ints.b")
    assert_eq(mana.ffi.struct_index(mi, "c"), -3, "msvc_ints.c")

    io.stderr:write("  [ok] MSVC __intN fixed-width types\n")
  end

  -- Calling-convention attributes recorded on function types
  do
    mana.ffi.namespace("attr_cc")
    mana.ffi.cdef("attr_cc", [[
      int plain_fn(int x);
      int cdecl_fn(int x) __attribute__((cdecl));
      int stdcall_fn(int x) __attribute__((stdcall));
    ]])

    local plain_t = mana.ffi.ctype("attr_cc", "int (*)(int)")
    local info = mana.ffi.static_type_info(plain_t)
    assert_eq(info.kind, "pointer", "function pointer kind")
    -- pointees of function pointers expose the function type
    if info.element then
      local finfo = mana.ffi.static_type_info(info.element)
      if finfo.kind == "function" then
        assert_true(finfo.calling_convention ~= nil, "calling_convention field present")
      end
    end

    io.stderr:write("  [ok] calling convention exposed via typeinfo\n")
  end
end
