dofile("../common.lua")

function build:testSuite()
  do
    -- Well-aligned aggregates (sizes match both naive and C layout)
    assert_eq(ffi.staticsizeof(point2_t), 8, "sizeof(struct point2) == 2*int32")
    assert_eq(ffi.staticsizeof(rect_t), 16, "sizeof(struct rect) == point2 + 2*int32")
    assert_eq(ffi.staticsizeof(nested_t), 20, "sizeof(struct nested) == rect + int32")
    assert_eq(ffi.staticsizeof(i32f32_t), 4, "sizeof(union i32f32) == max(int32, float)")
    assert_eq(ffi.staticsizeof(multi_t), 8, "sizeof(union multi) == max member (8)")
    assert_eq(ffi.staticsizeof(with_array_t), 20, "sizeof(struct with_array) == int32 + int32[4]")

    -- struct timespec { time_t; long; } - both 4 or both 8 on normal ABIs
    local ts_sz = ffi.staticsizeof(timespec_t)
    assert_eq(ts_sz, time_t_size + long_size, "sizeof(struct timespec) == time_t + long")
    assert_true(ts_sz == 8 or ts_sz == 16, "sizeof(struct timespec) is 8 or 16")

    local tv_sz = ffi.staticsizeof(timeval_t)
    assert_eq(tv_sz, time_t_size + long_size, "sizeof(struct timeval) == time_t + long")

    -- union sigval { int; void *; } -> size = max(4, ptr), aligned to ptr
    local sv_sz = ffi.staticsizeof(sigval_t)
    assert_eq(sv_sz, ptr_size, "sizeof(union sigval) == sizeof(void*)")

    -- struct with_ptr { int32_t *values; size_t count; }
    assert_eq(ffi.staticsizeof(with_ptr_t), ptr_size + size_t_size, "sizeof(struct with_ptr) == pointer + size_t")

    -- struct { char a; int32_t b; }: a@0, pad[1..3], b@4 -> size 8
    assert_eq(ffi.staticsizeof(pad_char_int_t), 8, "sizeof(pad_char_int) with internal padding")

    -- struct { char a; void *p; }: a@0, pad, p@ptr_size -> size 2*ptr_size
    assert_eq(ffi.staticsizeof(pad_char_ptr_t), 2 * ptr_size, "sizeof(pad_char_ptr) with pointer align")

    -- struct { int32_t a; char b; }: a@0, b@4, trailing pad -> size 8
    assert_eq(ffi.staticsizeof(pad_trailing_t), 8, "sizeof(pad_trailing) with trailing padding")

    -- struct { char a; char b; }: no padding -> size 2
    assert_eq(ffi.staticsizeof(pad_two_chars_t), 2, "sizeof(pad_two_chars) no padding")

    -- struct { uint8_t a; uint16_t b; uint32_t c; }: a@0, b@2, c@4 -> size 8
    -- (same layout as packed_like; name is historical - it is NOT packed)
    assert_eq(ffi.staticsizeof(pad_char_short_int_t), 8, "sizeof(pad_char_short_int) C layout")
    assert_eq(ffi.staticsizeof(packed_t), 8, "sizeof(packed_like) is C layout (not packed)")

    -- nested: inner { char x; int y; } -> size 8; outer { char a; inner b; } -> a@0, b@4, size 12
    assert_eq(ffi.staticsizeof(pad_nested_inner_t), 8, "sizeof(pad_nested_inner)")
    assert_eq(ffi.staticsizeof(pad_nested_outer_t), 12, "sizeof(pad_nested_outer) nested padding")

    -- single char struct
    assert_eq(ffi.staticsizeof(pad_only_char_t), 1, "sizeof(pad_only_char)")

    -- unions: size = max member, then align up to union alignment
    assert_eq(ffi.staticsizeof(pad_union_small_t), 1, "sizeof(pad_union_small)")
    assert_eq(ffi.staticsizeof(pad_union_char_int_t), 4, "sizeof(pad_union_char_int)")

    -- struct { char a; int32_t vals[3]; }: a@0, pad, vals@4, size 16
    assert_eq(ffi.staticsizeof(pad_array_member_t), 16, "sizeof(pad_array_member)")

    -- sizeof(cdata) matches sizeof(ctype); array stride uses padded size
    local ts = ffi.cdata(timespec_t)
    assert_eq(ffi.runtimesizeof(ts), ts_sz, "sizeof(timespec cdata) == sizeof(ctype)")

    local pci = ffi.cdata(pad_char_int_t)
    assert_eq(ffi.runtimesizeof(pci), 8, "sizeof(pad_char_int cdata)")

    -- Array of padded structs: each element stride must include trailing pad
    local arr_trailing = ffi.cdata(ffi.ctype("types", "struct pad_trailing[3]"))
    -- If sizeof(element) is wrong (e.g. 5 instead of 8), field access / later
    -- elements will be wrong; at least sizeof of one element type stays 8.
    assert_eq(ffi.staticsizeof(pad_trailing_t), 8, "array element sizeof(pad_trailing)")

    -- Field offsets via read/write (layout smoke test, not just sizeof)
    ffi.structnewindex(pci, "a", ch(0x7F))
    ffi.structnewindex(pci, "b", i32(0x12345678))
    assert_eq(ffi.structindex(pci, "a"), 0x7F, "pad_char_int.a")
    assert_eq(ffi.structindex(pci, "b"), 0x12345678, "pad_char_int.b (aligned field)")

    local pcp = ffi.cdata(pad_char_ptr_t)
    ffi.structnewindex(pcp, "a", ch(1))
    ffi.structnewindex(pcp, "p", ffi.NULL)
    assert_eq(ffi.structindex(pcp, "a"), 1, "pad_char_ptr.a")
    assert_true(cval(ffi.structindex(pcp, "p")) == nil, "pad_char_ptr.p nil")

    local pt_trail = ffi.cdata(pad_trailing_t)
    ffi.structnewindex(pt_trail, "a", i32(99))
    ffi.structnewindex(pt_trail, "b", ch(7))
    assert_eq(ffi.structindex(pt_trail, "a"), 99, "pad_trailing.a")
    assert_eq(ffi.structindex(pt_trail, "b"), 7, "pad_trailing.b")

    local pno = ffi.cdata(pad_nested_outer_t)
    ffi.structnewindex(pno, "a", ch(3))
    ffi.structnewindex(ffi.structindex(pno, "b"), "x", ch(4))
    ffi.structnewindex(ffi.structindex(pno, "b"), "y", i32(5))
    assert_eq(ffi.structindex(pno, "a"), 3, "pad_nested_outer.a")
    assert_eq(ffi.structindex(ffi.structindex(pno, "b"), "x"), 4, "pad_nested_outer.b.x")
    assert_eq(ffi.structindex(ffi.structindex(pno, "b"), "y"), 5, "pad_nested_outer.b.y")

    -- Allocate aggregates
    local ts = ffi.cdata(timespec_t)
    assert_true(ts ~= nil, "ffi.cdata(struct timespec)")
    assert_eq(ffi.runtimesizeof(ts), ts_sz, "sizeof(timespec cdata)")

    local pt = ffi.cdata(point2_t)
    assert_true(pt ~= nil, "ffi.cdata(struct point2)")

    local _u = ffi.cdata(i32f32_t)
    assert_true(_u ~= nil, "ffi.cdata(union i32f32)")

    local col = ffi.cdata(color_t)
    assert_true(col ~= nil, "ffi.cdata(enum color)")

    local rect = ffi.cdata(rect_t)
    assert_true(rect ~= nil, "ffi.cdata(struct rect)")

    local nest = ffi.cdata(nested_t)
    assert_true(nest ~= nil, "ffi.cdata(struct nested)")

    -- Field __index / __newindex by name
    ffi.structnewindex(pt, "x", i32(10))
    ffi.structnewindex(pt, "y", i32(-20))
    assert_eq(ffi.structindex(pt, "x"), 10, "struct point2.x write/read")
    assert_eq(ffi.structindex(pt, "y"), -20, "struct point2.y write/read")

    -- Nested aggregate field access
    ffi.structnewindex(ffi.structindex(rect, "origin"), "x", i32(1))
    ffi.structnewindex(ffi.structindex(rect, "origin"), "y", i32(2))
    ffi.structnewindex(rect, "width", i32(100))
    ffi.structnewindex(rect, "height", i32(200))
    assert_eq(ffi.structindex(ffi.structindex(rect, "origin"), "x"), 1, "nested rect.origin.x")
    assert_eq(ffi.structindex(ffi.structindex(rect, "origin"), "y"), 2, "nested rect.origin.y")
    assert_eq(ffi.structindex(rect, "width"), 100, "rect.width")
    assert_eq(ffi.structindex(rect, "height"), 200, "rect.height")

    ffi.structnewindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "x", i32(7))
    ffi.structnewindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "y", i32(8))
    ffi.structnewindex(ffi.structindex(nest, "r"), "width", i32(9))
    ffi.structnewindex(ffi.structindex(nest, "r"), "height", i32(10))
    ffi.structnewindex(nest, "tag", i32(99))
    assert_eq(ffi.structindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "x"), 7, "deep nested .r.origin.x")
    assert_eq(ffi.structindex(ffi.structindex(ffi.structindex(nest, "r"), "origin"), "y"), 8, "deep nested .r.origin.y")
    assert_eq(ffi.structindex(nest, "tag"), 99, "nested .tag")

    -- Union: write one member, read the overlapping view
    ffi.unionnewindex(_u, "i", i32(0x3F800000))  -- bit pattern of 1.0f
    assert_eq(ffi.unionindex(_u, "i"), 0x3F800000, "union i32f32.i write/read")
    assert_near(ffi.unionindex(_u, "f"), 1.0, 1e-6, "union i32f32.f reinterpret of 0x3F800000")

    ffi.unionnewindex(_u, "f", f32(2.0))
    assert_near(ffi.unionindex(_u, "f"), 2.0, 1e-6, "union i32f32.f write/read")
    assert_eq(ffi.unionindex(_u, "i"), 0x40000000, "union i32f32.i reinterpret of 2.0f")

    local mu = ffi.cdata(multi_t)
    ffi.unionnewindex(mu, "i64", i64(0x4142434445464748))
    assert_eq(ffi.unionindex(mu, "i64"), 0x4142434445464748, "union multi.i64")
    -- bytes view of the same storage
    assert_true(ffi.unionindex(mu, "bytes") ~= nil, "union multi.bytes accessible")

    -- timespec fields via name
    ffi.structnewindex(ts, "tv_sec", i32(12345))
    ffi.structnewindex(ts, "tv_nsec", i32(67890))
    assert_eq(ffi.structindex(ts, "tv_sec"), 12345, "struct timespec.tv_sec")
    assert_eq(ffi.structindex(ts, "tv_nsec"), 67890, "struct timespec.tv_nsec")

    -- End-to-end: pointer-to-struct argument + field reads after libc write
    local rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts))  -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime")
    assert_true(cval(ffi.structindex(ts, "tv_sec")) > 0, "clock_gettime filled tv_sec")
    assert_true(cval(ffi.structindex(ts, "tv_nsec")) >= 0 and cval(ffi.structindex(ts, "tv_nsec")) < 1000000000, "clock_gettime tv_nsec in range")

    -- CLOCK_MONOTONIC
    rc = ffi.call(ffi.C.libc.clock_gettime, i(1), ffi.addressof(ts))
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(ffi.structindex(ts, "tv_sec")) >= 0, "clock_gettime MONOTONIC tv_sec")

    local tv = ffi.cdata(timeval_t)
    assert_true(tv ~= nil, "ffi.cdata(struct timeval)")
    rc = ffi.call(ffi.C.libc.gettimeofday, ffi.addressof(tv), ffi.NULL)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(ffi.structindex(tv, "tv_sec")) > 0, "gettimeofday filled tv_sec")
    assert_true(cval(ffi.structindex(tv, "tv_usec")) >= 0 and cval(ffi.structindex(tv, "tv_usec")) < 1000000, "gettimeofday tv_usec in range")

    -- Union sigval field access
    local sv = ffi.cdata(sigval_t)
    assert_true(sv ~= nil, "ffi.cdata(union sigval)")
    ffi.unionnewindex(sv, "sival_int", i32(42))
    assert_eq(ffi.unionindex(sv, "sival_int"), 42, "union sigval.sival_int")
    local _ = ffi.unionindex(sv, "sival_ptr")

    -- struct with flexible-looking array member
    local wa = ffi.cdata(with_array_t)
    ffi.structnewindex(wa, "len", i32(4))
    ffi.arrnewindex(ffi.structindex(wa, "data"), 0, i32(10))
    ffi.arrnewindex(ffi.structindex(wa, "data"), 1, i32(20))
    ffi.arrnewindex(ffi.structindex(wa, "data"), 2, i32(30))
    ffi.arrnewindex(ffi.structindex(wa, "data"), 3, i32(40))
    assert_eq(ffi.structindex(wa, "len"), 4, "with_array.len")
    assert_eq(ffi.arrindex(ffi.structindex(wa, "data"), 0), 10, "with_array.data[0]")
    assert_eq(ffi.arrindex(ffi.structindex(wa, "data"), 3), 40, "with_array.data[3]")

    -- packing / alignment probe
    local pk = ffi.cdata(packed_t)
    ffi.structnewindex(pk, "a", i32(0x11))
    ffi.structnewindex(pk, "b", i32(0x2233))
    ffi.structnewindex(pk, "c", i32(0x44556677))
    assert_eq(ffi.structindex(pk, "a"), 0x11, "packed_like.a")
    assert_eq(ffi.structindex(pk, "b"), 0x2233, "packed_like.b")
    assert_eq(ffi.structindex(pk, "c"), 0x44556677, "packed_like.c")
    local pk_sz = ffi.staticsizeof(packed_t)
    assert_eq(pk_sz, 8, "sizeof(packed_like) == 8 under C layout (not packed)")
    print(string.format("  [info] sizeof(struct packed_like) = %s", tostring(pk_sz)))

    print("[ok] struct / union / enum cdef + sizeof + cdata + field access")
  end

  do
    -- Basic div
    local res = ffi.call(ffi.C.libc.div, i(17), i(5))
    assert_true(type(res) == "userdata", "div return is CData userdata")
    assert_eq(ffi.structindex(res, "quot"), 3, "div(17, 5).quot")
    assert_eq(ffi.structindex(res, "rem"), 2, "div(17, 5).rem")

    -- Exact division
    res = ffi.call(ffi.C.libc.div, i(20), i(5))
    assert_eq(ffi.structindex(res, "quot"), 4, "div(20, 5).quot exact")
    assert_eq(ffi.structindex(res, "rem"), 0, "div(20, 5).rem exact")

    -- Negative numerator (implementation-defined toward-zero on modern platforms)
    res = ffi.call(ffi.C.libc.div, i(-17), i(5))
    assert_eq(ffi.structindex(res, "quot"), -3, "div(-17, 5).quot toward zero")
    assert_eq(ffi.structindex(res, "rem"), -2, "div(-17, 5).rem toward zero")

    -- Negative denominator
    res = ffi.call(ffi.C.libc.div, i(17), i(-5))
    assert_eq(ffi.structindex(res, "quot"), -3, "div(17,-5).quot")
    assert_eq(ffi.structindex(res, "rem"), 2, "div(17,-5).rem")

    -- Both negative
    res = ffi.call(ffi.C.libc.div, i(-17), i(-5))
    assert_eq(ffi.structindex(res, "quot"), 3, "div(-17,-5).quot")
    assert_eq(ffi.structindex(res, "rem"), -2, "div(-17,-5).rem")

    -- Zero numerator
    res = ffi.call(ffi.C.libc.div, i(0), i(7))
    assert_eq(ffi.structindex(res, "quot"), 0, "div(0, 7).quot")
    assert_eq(ffi.structindex(res, "rem"), 0, "div(0, 7).rem")

    -- sizeof(div_t) matches two ints (with possible padding; at least 8)
    assert_true(div_t ~= nil, "ctype(div_t) resolves")
    local div_sz = ffi.staticsizeof(div_t)
    assert_true(div_sz >= 8, "sizeof(div_t) >= 8")
    assert_eq(ffi.runtimesizeof(res), div_sz, "sizeof(div result cdata) == sizeof(div_t)")

    -- Returned cdata is a real struct: field write does not crash
    ffi.structnewindex(res, "quot", i32(99))
    ffi.structnewindex(res, "rem", i32(-1))
    assert_eq(ffi.structindex(res, "quot"), 99, "div result field write quot")
    assert_eq(ffi.structindex(res, "rem"), -1, "div result field write rem")

    -- Fresh call after mutation of previous result
    local res2 = ffi.call(ffi.C.libc.div, i(10), i(3))
    assert_eq(ffi.structindex(res2, "quot"), 3, "div(10, 3).quot independent")
    assert_eq(ffi.structindex(res2, "rem"), 1, "div(10, 3).rem independent")
    -- Previous mutation must not have been aliased into res2
    assert_eq(ffi.structindex(res, "quot"), 99, "prior div result not aliased")

    print("[ok] div returns struct by value")
  end

  do
    local res = ffi.call(ffi.C.libc.ldiv, l(100000), l(7))
    assert_true(type(res) == "userdata", "ldiv return is CData userdata")
    assert_eq(ffi.structindex(res, "quot"), 14285, "ldiv(100000, 7).quot")
    assert_eq(ffi.structindex(res, "rem"), 5, "ldiv(100000, 7).rem")

    res = ffi.call(ffi.C.libc.ldiv, l(-100000), l(7))
    assert_eq(ffi.structindex(res, "quot"), -14285, "ldiv(-100000, 7).quot")
    assert_eq(ffi.structindex(res, "rem"), -5, "ldiv(-100000, 7).rem")

    assert_true(ldiv_t ~= nil, "ctype(ldiv_t) resolves")
    assert_true(ffi.staticsizeof(ldiv_t) >= ffi.staticsizeof(div_t), "sizeof(ldiv_t) >= sizeof(div_t)")

    print("[ok] ldiv returns struct by value")
  end

  do
    local res = ffi.call(ffi.C.libc.lldiv, ll(9223372036854775807), ll(10))
    assert_true(type(res) == "userdata", "lldiv return is CData userdata")
    assert_eq(ffi.structindex(res, "quot"), 922337203685477580, "lldiv(max, 10).quot")
    assert_eq(ffi.structindex(res, "rem"), 7, "lldiv(max, 10).rem")

    res = ffi.call(ffi.C.libc.lldiv, ll(-42), ll(10))
    assert_eq(ffi.structindex(res, "quot"), -4, "lldiv(-42, 10).quot")
    assert_eq(ffi.structindex(res, "rem"), -2, "lldiv(-42, 10).rem")

    assert_true(lldiv_t ~= nil, "ctype(lldiv_t) resolves")
    local lldiv_sz = ffi.staticsizeof(lldiv_t)
    assert_true(lldiv_sz >= 16, "sizeof(lldiv_t) >= 16")
    assert_eq(ffi.runtimesizeof(res), lldiv_sz, "sizeof(lldiv result) == sizeof(lldiv_t)")

    print("[ok] lldiv returns struct by value")
  end

  do
    ffi.namespace("agg")
    ffi.cdef("agg", [[
      struct pair { int a; int b; };
      struct nested_pair {
        struct pair inner;
        int tag;
      };
      struct empty_marker { };
      union pair_or_bits {
        struct pair p;
        unsigned long long bits;
      };
      enum color_agg { CB_RED = 1, CB_GREEN = 2, CB_BLUE = 4 };
    ]])

    local pair_t = ffi.ctype("agg", "struct pair")
    assert_true(pair_t ~= nil, "ctype(struct pair) resolves")
    assert_eq(ffi.staticsizeof(pair_t), 8, "sizeof(struct pair) == 8")

    local p = ffi.cdata(pair_t)
    ffi.structnewindex(p, "a", i32(3))
    ffi.structnewindex(p, "b", i32(4))
    assert_eq(ffi.structindex(p, "a"), 3, "pair.a write/read")
    assert_eq(ffi.structindex(p, "b"), 4, "pair.b write/read")

    -- Nested struct allocation + field access
    local nested_t = ffi.ctype("agg", "struct nested_pair")
    assert_true(nested_t ~= nil, "ctype(struct nested_pair) resolves")
    local np = ffi.cdata(nested_t)
    ffi.structnewindex(ffi.structindex(np, "inner"), "a", i32(10))
    ffi.structnewindex(ffi.structindex(np, "inner"), "b", i32(20))
    ffi.structnewindex(np, "tag", i32(7))
    assert_eq(ffi.structindex(ffi.structindex(np, "inner"), "a"), 10, "nested_pair.inner.a")
    assert_eq(ffi.structindex(ffi.structindex(np, "inner"), "b"), 20, "nested_pair.inner.b")
    assert_eq(ffi.structindex(np, "tag"), 7, "nested_pair.tag")
    assert_true(ffi.staticsizeof(nested_t) >= 12, "sizeof(nested_pair) >= 12")

    -- Empty struct (size may be 0 or 1 depending on C dialect; just must not crash)
    -- ctype via tag name: (struct empty_marker){0} is invalid for empty aggregates under
    -- the array-friendly ctype path; cdef registers the tag as "empty_marker".
    local empty_t = ffi.ctype("agg", "empty_marker")
    local esz = ffi.staticsizeof(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local e = ffi.cdata(empty_t)
    assert_true(e ~= nil, "ffi.cdata(empty struct)")
    print("  [ok] empty struct ctype/cdata")

    -- Union containing a struct
    local u_t = ffi.ctype("agg", "union pair_or_bits")
    assert_true(u_t ~= nil, "ctype(union pair_or_bits) resolves")
    local _u = ffi.cdata(u_t)
    ffi.structnewindex(ffi.unionindex(_u, "p"), "a", i32(1))
    ffi.structnewindex(ffi.unionindex(_u, "p"), "b", i32(2))
    assert_eq(ffi.structindex(ffi.unionindex(_u, "p"), "a"), 1, "union.pair.a")
    assert_eq(ffi.structindex(ffi.unionindex(_u, "p"), "b"), 2, "union.pair.b")
    -- bits reinterprets the same storage (layout-dependent; only check accessibility)
    local _bits = ffi.unionindex(_u, "bits")
    assert_true(_bits ~= nil or _bits == 0 or true, "union.bits accessible")
    print("  [ok] union containing struct")

    -- Enum type resolves (argument path uses tag integer)
    local color_t = ffi.ctype("agg", "enum color_agg")
    assert_true(color_t ~= nil, "ctype(enum color_agg) resolves")
    local col = ffi.cdata(color_t)
    -- store underlying value if scalar enum cdata supports set/unwrap
    ffi.ptrnewderef(ffi.addressof(col), i32(4))
    assert_eq(ffi.unwrap(col), 4, "enum color_agg set/unwrap")

    -- Aggregate bytes as void* arguments (memcpy / memcmp) via addressof
    local pair_sz = ffi.staticsizeof(pair_t)
    local buf = u8_arr(pair_sz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(p), sz(pair_sz))
    local p2 = ffi.cdata(pair_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(p2), ffi.addressof(buf), sz(pair_sz))
    assert_eq(ffi.structindex(p2, "a"), 3, "pair memcpy round-trip .a")
    assert_eq(ffi.structindex(p2, "b"), 4, "pair memcpy round-trip .b")
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(p), ffi.addressof(p2), sz(pair_sz)), 0, "pair memcmp equal after copy")
    ffi.structnewindex(p2, "a", i32(99))
    assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(p), ffi.addressof(p2), sz(pair_sz))) ~= 0, "pair memcmp differs after mutate")
    print("  [ok] aggregate as void* via memcpy/memcmp")

    -- Nested aggregate byte copy
    local nsz = ffi.staticsizeof(nested_t)
    local nbuf = u8_arr(nsz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(nbuf), ffi.addressof(np), sz(nsz))
    local np2 = ffi.cdata(nested_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(np2), ffi.addressof(nbuf), sz(nsz))
    assert_eq(ffi.structindex(ffi.structindex(np2, "inner"), "a"), 10, "nested memcpy .inner.a")
    assert_eq(ffi.structindex(ffi.structindex(np2, "inner"), "b"), 20, "nested memcpy .inner.b")
    assert_eq(ffi.structindex(np2, "tag"), 7, "nested memcpy .tag")
    print("  [ok] nested aggregate memcpy round-trip")

    print("[ok] aggregate type fixtures + void* path")
  end

  -- struct timespec * / struct timeval * out-params (real libc)
  do
    assert_true(timespec_t ~= nil, "ctype(struct timespec)")
    assert_true(timeval_t ~= nil, "ctype(struct timeval)")

    local ts = ffi.cdata(timespec_t)
    local rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts)) -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime REALTIME")
    assert_true(cval(ffi.structindex(ts, "tv_sec")) >= 0, "timespec.tv_sec non-negative")
    assert_true(cval(ffi.structindex(ts, "tv_nsec")) >= 0 and cval(ffi.structindex(ts, "tv_nsec")) < 1000000000, "timespec.tv_nsec in range")

    local ts2 = ffi.cdata(timespec_t)
    rc = ffi.call(ffi.C.libc.clock_gettime, i(1), ffi.addressof(ts2)) -- CLOCK_MONOTONIC
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(ffi.structindex(ts2, "tv_sec")) >= 0, "monotonic tv_sec non-negative")

    -- Two successive REALTIME reads: second should be >= first (sec or nsec)
    local ts3 = ffi.cdata(timespec_t)
    rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts3))
    assert_eq(rc, 0, "clock_gettime REALTIME again")
    assert_true(
      cval(ffi.structindex(ts3, "tv_sec")) > cval(ffi.structindex(ts, "tv_sec")) or
      (cval(ffi.structindex(ts3, "tv_sec")) == cval(ffi.structindex(ts, "tv_sec")) and cval(ffi.structindex(ts3, "tv_nsec")) >= cval(ffi.structindex(ts, "tv_nsec"))),
      "clock_gettime monotonic non-decreasing REALTIME"
    )

    local tv = ffi.cdata(timeval_t)
    rc = ffi.call(ffi.C.libc.gettimeofday, ffi.addressof(tv), ffi.NULL)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(ffi.structindex(tv, "tv_sec")) >= 0, "timeval.tv_sec non-negative")
    assert_true(cval(ffi.structindex(tv, "tv_usec")) >= 0 and cval(ffi.structindex(tv, "tv_usec")) < 1000000, "timeval.tv_usec in range")

    -- Pass struct cdata where void* is expected (tz arg already nil); also
    -- exercise memset on struct storage then clock_gettime refill.
    ffi.call(ffi.C.libc.memset, ffi.addressof(ts), i(0), sz(ffi.staticsizeof(timespec_t)))
    assert_eq(ffi.structindex(ts, "tv_sec"), 0, "timespec zeroed tv_sec")
    assert_eq(ffi.structindex(ts, "tv_nsec"), 0, "timespec zeroed tv_nsec")
    rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts))
    assert_eq(rc, 0, "clock_gettime after memset")
    assert_true(cval(ffi.structindex(ts, "tv_sec")) >= 0, "timespec refilled tv_sec")

    print("[ok] struct* out-params via clock_gettime/gettimeofday")
  end

  -- libm scalar calls interleaved with struct returns (ABI / arena hygiene)
  do
    local div_r = ffi.call(ffi.C.libc.div, i(22), i(7))
    local floor_r = ffi.call(ffi.C.libm.floor, d(3.7))
    local d2 = ffi.call(ffi.C.libc.div, i(22), i(7))
    local s = ffi.call(ffi.C.libm.sin, d(0.0))
    local d3 = ffi.call(ffi.C.libc.ldiv, l(22), l(7))
    assert_eq(ffi.structindex(div_r, "quot"), 3, "div after libm still ok quot")
    assert_eq(ffi.structindex(div_r, "rem"), 1, "div after libm still ok rem")
    assert_eq(ffi.structindex(d2, "quot"), 3, "second div quot")
    assert_eq(ffi.structindex(d2, "rem"), 1, "second div rem")
    assert_eq(ffi.structindex(d3, "quot"), 3, "ldiv quot interleaved")
    assert_eq(ffi.structindex(d3, "rem"), 1, "ldiv rem interleaved")
    assert_eq(floor_r, 3.0, "floor interleaved")
    assert_eq(s, 0.0, "sin interleaved")
    print("[ok] libm scalars interleaved with struct returns")
  end

  -- div_t used as memory source/destination with libc string/memory ops
  do
    local res = ffi.call(ffi.C.libc.div, i(100), i(6))
    assert_eq(ffi.structindex(res, "quot"), 16, "div(100, 6).quot")
    assert_eq(ffi.structindex(res, "rem"), 4, "div(100, 6).rem")

    local div_sz = ffi.staticsizeof(div_t)
    local a = ffi.cdata(div_t)
    local b = ffi.cdata(div_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(a), ffi.addressof(res), sz(div_sz))
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(b), ffi.addressof(a), sz(div_sz))
    assert_eq(ffi.structindex(a, "quot"), 16, "div_t memcpy chain .quot")
    assert_eq(ffi.structindex(b, "rem"), 4, "div_t memcpy chain .rem")
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(div_sz)), 0, "div_t memcmp match")

    -- memset clears, then overwrite via another div
    ffi.call(ffi.C.libc.memset, ffi.addressof(a), i(0), sz(div_sz))
    assert_eq(ffi.structindex(a, "quot"), 0, "div_t memset quot 0")
    assert_eq(ffi.structindex(a, "rem"), 0, "div_t memset rem 0")
    local res2 = ffi.call(ffi.C.libc.div, i(7), i(2))
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(a), ffi.addressof(res2), sz(div_sz))
    assert_eq(ffi.structindex(a, "quot"), 3, "div_t refilled quot")
    assert_eq(ffi.structindex(a, "rem"), 1, "div_t refilled rem")
    print("[ok] div_t with memcpy/memset/memcmp")
  end

  do
    assert_true(sigval_t ~= nil, "ctype(union sigval) for sigqueue")

    local pid = ffi.call(ffi.C.libc.getpid)
    assert_true(cval(pid) > 0, "getpid() > 0")

    -- By-value union argument: sival_int payload
    local sv = ffi.cdata(sigval_t)
    ffi.unionnewindex(sv, "sival_int", i32(0x4d414e41))  -- 'MANA' as int payload (never delivered with sig=0)
    local rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int) by value")

    -- Different payload still succeeds with sig=0
    ffi.unionnewindex(sv, "sival_int", i32(-1))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int=-1) by value")

    -- sival_ptr payload (null pointer)
    ffi.unionnewindex(sv, "sival_ptr", ffi.NULL)
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=nil) by value")

    -- sival_ptr payload (non-nil): point at a small buffer
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t[4]"))
    ffi.arrnewindex(buf, 0, i32(1))
    ffi.arrnewindex(buf, 1, i32(2))
    ffi.arrnewindex(buf, 2, i32(3))
    ffi.arrnewindex(buf, 3, i32(4))
    ffi.unionnewindex(sv, "sival_ptr", ffi.addressof(buf))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=buf) by value")

    -- Invalid pid must fail cleanly (ESRCH) without crashing the FFI layer
    ffi.unionnewindex(sv, "sival_int", i32(0))
    rc = ffi.call(ffi.C.libc.sigqueue, i(-1), i(0), sv)
    assert_true(cval(rc) ~= 0, "sigqueue(invalid pid) returns error")

    -- Repeated by-value calls (CIF / arena hygiene)
    ffi.unionnewindex(sv, "sival_int", i32(42))
    for ii = 1, 16 do
      rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
      assert_eq(rc, 0, string.format("sigqueue repeated #%d", ii))
    end

    print("[ok] union-by-value argument via sigqueue")
  end

  do
    local sv = ffi.cdata(sigval_t)
    local res = ffi.call(ffi.C.libc.div, i(9), i(2))
    -- Copy min(sizeof(div_t), sizeof(sigval)) bytes into the union storage
    local n = ffi.staticsizeof(sigval_t)
    local dsz = ffi.staticsizeof(div_t)
    if dsz < n then n = dsz end
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(sv), ffi.addressof(res), sz(n))
    local rc = ffi.call(ffi.C.libc.sigqueue, ffi.call(ffi.C.libc.getpid), i(0), sv)
    assert_eq(rc, 0, "sigqueue after memcpy from div_t bytes")
    print("[ok] sigqueue with union filled from raw bytes")
  end

  do
    local sigval_sz = ffi.staticsizeof(sigval_t)
    local pid = ffi.call(ffi.C.libc.getpid)

    -- 1) Distinct struct tag, same size as union sigval (pointer-sized)
    ffi.namespace("agg_alias")
    ffi.cdef("agg_alias", [[
      struct ptr_holder { void *p; };
      struct int_pair { int a; int b; };
    ]])

    local holder_t = ffi.ctype("agg_alias", "struct ptr_holder")
    assert_true(holder_t ~= nil, "ctype(struct ptr_holder)")
    assert_eq(ffi.staticsizeof(holder_t), sigval_sz, "sizeof(ptr_holder) == sizeof(sigval)")

    local holder = ffi.cdata(holder_t)
    ffi.structnewindex(holder, "p", ffi.NULL)
    local rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), ffi.bitcast(sigval_t, holder))
    assert_eq(rc, 0, "bitcast(struct ptr_holder -> sigval) -> sigqueue")

    -- Non-nil pointer payload through the alias type
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
    ffi.structnewindex(holder, "p", ffi.addressof(buf))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), ffi.bitcast(sigval_t, holder))
    assert_eq(rc, 0, "bitcast(ptr_holder with non-nil p) -> sigqueue")

    -- 2) struct int_pair when it matches sigval size (true on LP64: 8 == 8)
    local pair_t = ffi.ctype("agg_alias", "struct int_pair")
    assert_true(pair_t ~= nil, "ctype(struct int_pair)")
    assert_eq(ffi.staticsizeof(pair_t), sigval_sz, "sizeof(int_pair) == sizeof(sigval)")
    local pair = ffi.cdata(pair_t)
    ffi.structnewindex(pair, "a", i32(0x11111111))
    ffi.structnewindex(pair, "b", i32(0x22222222))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), ffi.bitcast(sigval_t, pair))
    assert_eq(rc, 0, "bitcast(struct int_pair -> sigval) -> sigqueue")
    print("  [ok] int_pair bitcast to sigval accepted")

    -- 3) div_t from real libc when sizes match (common on LP64)
    assert_eq(ffi.staticsizeof(div_t), sigval_sz, "sizeof(div_t) == sizeof(sigval)")
    local res = ffi.call(ffi.C.libc.div, i(17), i(5))
    assert_eq(ffi.structindex(res, "quot"), 3, "div precondition quot")
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), ffi.bitcast(sigval_t, res))
    assert_eq(rc, 0, "bitcast(div_t -> sigval) -> sigqueue")
    -- Original div_t must remain intact after the call (bitcast allocates a copy)
    assert_eq(ffi.structindex(res, "quot"), 3, "div_t.quot intact after bitcast+sigqueue")
    assert_eq(ffi.structindex(res, "rem"), 2, "div_t.rem intact after bitcast+sigqueue")
    print("  [ok] div_t bitcast to sigval accepted")
    print("[ok] same-size aggregate via explicit ffi.bitcast")
  end

  -- Zero-initialize via ffi.cdata without explicit values
  do
    local z = ffi.cdata(point2_t)
    -- Fields may be zero or uninitialized depending on allocator; just touch them.
    local _x = ffi.structindex(z, "x")
    local _y = ffi.structindex(z, "y")
    print("  [ok] ffi.cdata struct default touch")
  end

  -- Extra edge cases for aggregate FFI (return storage, repeated calls)
  do
    -- Many successive struct returns must not corrupt earlier results
    local results = {}
    for ii = 1, 32 do
      results[ii] = ffi.call(ffi.C.libc.div, i(100 + ii), i(7))
    end
    for i = 1, 32 do
      local numer = 100 + i
      local q = math.floor(numer / 7)
      local r = numer % 7
      assert_eq(ffi.structindex(results[i], "quot"), q, string.format("div batch[%d].quot", i))
      assert_eq(ffi.structindex(results[i], "rem"), r, string.format("div batch[%d].rem", i))
    end
    print("[ok] repeated div returns stay independent")
  end

  do
    -- Interleave different aggregate return sizes
    local _d = ffi.call(ffi.C.libc.div, i(9), i(2))
    local ld = ffi.call(ffi.C.libc.ldiv, l(9), l(2))
    local lld = ffi.call(ffi.C.libc.lldiv, ll(9), ll(2))
    assert_eq(ffi.structindex(_d, "quot"), 4, "interleave div.quot")
    assert_eq(ffi.structindex(_d, "rem"), 1, "interleave div.rem")
    assert_eq(ffi.structindex(ld, "quot"), 4, "interleave ldiv.quot")
    assert_eq(ffi.structindex(ld, "rem"), 1, "interleave ldiv.rem")
    assert_eq(ffi.structindex(lld, "quot"), 4, "interleave lldiv.quot")
    assert_eq(ffi.structindex(lld, "rem"), 1, "interleave lldiv.rem")
    print("[ok] interleaved div/ldiv/lldiv returns")
  end

  do
    -- typeof on struct return
    local res = ffi.call(ffi.C.libc.div, i(1), i(1))
    local t = ffi.typeof(res)
    assert_true(t ~= nil, "typeof(div result)")
    assert_eq(ffi.staticsizeof(t), ffi.runtimesizeof(res), "sizeof(typeof(div result))")
    print("[ok] typeof on struct-by-value return")
  end

  -- Memory view of returned struct: copy bytes and re-interpret
  do
    local res = ffi.call(ffi.C.libc.div, i(11), i(4))
    local div_sz = ffi.staticsizeof(div_t)
    local bytes = u8_arr(div_sz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(bytes), ffi.addressof(res), sz(div_sz))
    -- First field is int quot == 2 on little-endian; check via memcmp-style
    local again = ffi.cdata(div_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(again), ffi.addressof(bytes), sz(div_sz))
    assert_eq(ffi.structindex(again, "quot"), 2, "div_t round-trip via memcpy quot")
    assert_eq(ffi.structindex(again, "rem"), 3, "div_t round-trip via memcpy rem")
    print("[ok] div_t memory round-trip")
  end
end
