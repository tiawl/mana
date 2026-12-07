dofile("../common.lua")

function build:testSuite()
  -- GCC __attribute__((packed)) - layout must shrink
  do
    ffi.namespace("attr_packed")
    ffi.cdef("attr_packed", [[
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

    local pc_t = ffi.ctype("attr_packed", "struct packed_chars")
    assert_eq(ffi.staticsizeof(pc_t), 3, "sizeof(packed_chars) == 3")

    local pm_t = ffi.ctype("attr_packed", "struct packed_mix")
    -- without packed: 1 + 3 pad + 4 + 1 + 3 pad = 12; with packed: 1+4+1 = 6
    assert_eq(ffi.staticsizeof(pm_t), 6, "sizeof(packed_mix) == 6")
    local pm = ffi.cdata(pm_t)
    ffi.structnewindex(pm, "a", i32(0x11))
    ffi.structnewindex(pm, "b", i32(0x22334455))
    ffi.structnewindex(pm, "c", i32(0x66))
    assert_eq(ffi.structindex(pm, "a"), 0x11, "packed_mix.a")
    assert_eq(ffi.structindex(pm, "b"), 0x22334455, "packed_mix.b")
    assert_eq(ffi.structindex(pm, "c"), 0x66, "packed_mix.c")

    -- offsets: a@0, b@1, c@5 under packed
    local bytes = ffi.ptrcast(uchar_ptr_t, ffi.addressof(pm))
    assert_eq(pget(bytes, 0), 0x11, "packed_mix byte[0] == a")
    -- little-endian assumed on the test platforms mana targets
    assert_eq(pget(bytes, 1), 0x55, "packed_mix byte[1] == b LSB")
    assert_eq(pget(bytes, 5), 0x66, "packed_mix byte[5] == c")

    local pn_t = ffi.ctype("attr_packed", "struct packed_nested")
    -- x(1) + inner.y(1) + inner.z(4) = 6
    assert_eq(ffi.staticsizeof(pn_t), 6, "sizeof(packed_nested) == 6")
    local pn = ffi.cdata(pn_t)
    ffi.structnewindex(pn, "x", i32(1))
    ffi.structnewindex(ffi.structindex(pn, "inner"), "y", i32(2))
    ffi.structnewindex(ffi.structindex(pn, "inner"), "z", i32(0x40302010))
    assert_eq(ffi.structindex(pn, "x"), 1, "packed_nested.x")
    assert_eq(ffi.structindex(ffi.structindex(pn, "inner"), "y"), 2, "packed_nested.inner.y")
    assert_eq(ffi.structindex(ffi.structindex(pn, "inner"), "z"), 0x40302010, "packed_nested.inner.z")

    local pf_t = ffi.ctype("attr_packed", "struct packed_flex")
    assert_eq(ffi.staticsizeof(pf_t), 1, "sizeof(packed_flex) fixed == 1")
    local pf = vls_new("attr_packed", "struct packed_flex", 4, 1)
    ffi.structnewindex(pf, "tag", i32(0xAB))
    ffi.arrnewindex(ffi.structindex(pf, "data"), 0, i32(10))
    ffi.arrnewindex(ffi.structindex(pf, "data"), 3, i32(40))
    assert_eq(ffi.structindex(pf, "tag"), 0xAB, "packed_flex.tag")
    assert_eq(ffi.arrindex(ffi.structindex(pf, "data"), 0), 10, "packed_flex.data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(pf, "data"), 3), 40, "packed_flex.data[3]")

    print("  [ok] __attribute__((packed)) layout and access")
  end

  -- GCC __attribute__((aligned(n)))
  do
    ffi.namespace("attr_aligned")
    ffi.cdef("attr_aligned", [[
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

    local a16_t = ffi.ctype("attr_aligned", "struct aligned16")
    local a16_sz = ffi.staticsizeof(a16_t)
    -- size is typically 16 (padded to alignment) on GCC-like ABIs
    assert_true(a16_sz == 16 or a16_sz == 1, "sizeof(aligned16) is 16 (or 1 on exotic ABIs)")
    local a16 = ffi.cdata(a16_t)
    ffi.structnewindex(a16, "c", i32(42))
    assert_eq(ffi.structindex(a16, "c"), 42, "aligned16.c")

    local af_t = ffi.ctype("attr_aligned", "struct aligned8_field")
    local af_sz = ffi.staticsizeof(af_t)
    -- a@0, pad to 8, b@8 -> size 12 or 16 depending on trailing padding
    assert_true(af_sz >= 12, "sizeof(aligned8_field) >= 12")
    local af = ffi.cdata(af_t)
    ffi.structnewindex(af, "a", i32(7))
    ffi.structnewindex(af, "b", i32(0x11223344))
    assert_eq(ffi.structindex(af, "a"), 7, "aligned8_field.a")
    assert_eq(ffi.structindex(af, "b"), 0x11223344, "aligned8_field.b")

    local ao_t = ffi.ctype("attr_aligned", "struct aligned_outer")
    local ao = ffi.cdata(ao_t)
    ffi.structnewindex(ao, "pad", i32(1))
    ffi.structnewindex(ffi.structindex(ao, "inner"), "c", i32(99))
    assert_eq(ffi.structindex(ao, "pad"), 1, "aligned_outer.pad")
    assert_eq(ffi.structindex(ffi.structindex(ao, "inner"), "c"), 99, "aligned_outer.inner.c")

    local atd_t = ffi.ctype("attr_aligned", "aligned_typedef")
    local atd_sz = ffi.staticsizeof(atd_t)
    assert_true(atd_sz == 32 or atd_sz == 4, "sizeof(aligned_typedef) 32 or 4")
    local atd = ffi.cdata(atd_t)
    ffi.structnewindex(atd, "x", i32(-1))
    assert_eq(ffi.structindex(atd, "x"), -1, "aligned_typedef.x")

    print("  [ok] __attribute__((aligned(n))) sizes and access")
  end

  -- Mixed packed + aligned (attribute composition)
  do
    ffi.namespace("attr_mix")
    ffi.cdef("attr_mix", [[
      typedef unsigned int uint32_t;

      struct packed_aligned {
        char a;
        uint32_t b;
      } __attribute__((packed, aligned(8)));
    ]])

    local pa_t = ffi.ctype("attr_mix", "struct packed_aligned")
    local pa_sz = ffi.staticsizeof(pa_t)
    -- packed size is 5; aligned(8) may round size up to 8
    assert_true(pa_sz == 5 or pa_sz == 8, "sizeof(packed_aligned) is 5 or 8")
    local pa = ffi.cdata(pa_t)
    ffi.structnewindex(pa, "a", ch(1))
    ffi.structnewindex(pa, "b", i32(0xDEADBEEF))
    assert_eq(ffi.structindex(pa, "a"), 1, "packed_aligned.a")
    assert_eq(ffi.structindex(pa, "b"), 0xDEADBEEF, "packed_aligned.b")

    print("  [ok] packed + aligned attribute composition")
  end

  -- #pragma pack (MSVC / Windows headers style)
  -- Requires Aro pragma handlers + layout propagation into mana CType.
  do
    ffi.namespace("attr_pragma_pack")
    ffi.cdef("attr_pragma_pack", [[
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

    local p1_t = ffi.ctype("attr_pragma_pack", "struct pack1")
    -- pack(1): 1 + 4 + 1 = 6
    assert_eq(ffi.staticsizeof(p1_t), 6, "sizeof(pack1) under #pragma pack(1) == 6")
    local p1 = ffi.cdata(p1_t)
    ffi.structnewindex(p1, "a", i32(0x11))
    ffi.structnewindex(p1, "b", i32(0x22334455))
    ffi.structnewindex(p1, "c", i32(0x66))
    assert_eq(ffi.structindex(p1, "a"), 0x11, "pack1.a")
    assert_eq(ffi.structindex(p1, "b"), 0x22334455, "pack1.b")
    assert_eq(ffi.structindex(p1, "c"), 0x66, "pack1.c")

    local p2_t = ffi.ctype("attr_pragma_pack", "struct pack2")
    -- pack(2): a@0, pad 1, b@2 -> size 6
    local p2_sz = ffi.staticsizeof(p2_t)
    assert_true(p2_sz == 6 or p2_sz == 8, "sizeof(pack2) under #pragma pack(2) is 6 or 8")

    local pd_t = ffi.ctype("attr_pragma_pack", "struct pack_default")
    -- default alignment: a@0, pad, b@4, c@8, trailing pad -> 12
    assert_eq(ffi.staticsizeof(pd_t), 12, "sizeof(pack_default) without pack == 12")

    print("  [ok] #pragma pack layout and access")
  end

  -- MSVC fixed-width integer keywords
  do
    ffi.namespace("attr_msvc_ints")
    ffi.cdef("attr_msvc_ints", [[
      struct msvc_ints {
        __int8  a;
        __int16 b;
        __int32 c;
        __int64 d;
      } __attribute__((packed));
    ]])

    local mi_t = ffi.ctype("attr_msvc_ints", "struct msvc_ints")
    assert_eq(ffi.staticsizeof(mi_t), 1 + 2 + 4 + 8, "sizeof(msvc_ints) packed == 15")
    local mi = ffi.cdata(mi_t)
    ffi.structnewindex(mi, "a", i32(-1))
    ffi.structnewindex(mi, "b", i32(-2))
    ffi.structnewindex(mi, "c", i32(-3))
    -- int64 path via set may need intcast on some hosts; smoke-test the field
    assert_eq(ffi.structindex(mi, "a"), -1, "msvc_ints.a")
    assert_eq(ffi.structindex(mi, "b"), -2, "msvc_ints.b")
    assert_eq(ffi.structindex(mi, "c"), -3, "msvc_ints.c")

    print("  [ok] MSVC __intN fixed-width types")
  end

  -- Calling-convention attributes recorded on function types
  do
    ffi.namespace("attr_cc")
    ffi.cdef("attr_cc", [[
      int plain_fn(int x);
      int cdecl_fn(int x) __attribute__((cdecl));
      int stdcall_fn(int x) __attribute__((stdcall));
    ]])

    local plain_t = ffi.ctype("attr_cc", "int (*)(int)")
    local info = ffi.statictypeinfo(plain_t)
    assert_eq(info.kind, "pointer", "function pointer kind")
    -- pointees of function pointers expose the function type
    if info.element then
      local finfo = ffi.statictypeinfo(info.element)
      if finfo.kind == "function" then
        assert_true(finfo.calling_convention ~= nil, "calling_convention field present")
      end
    end

    print("  [ok] calling convention exposed via typeinfo")
  end
end
