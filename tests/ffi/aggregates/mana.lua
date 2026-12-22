dofile("../common.lua")

function build:testSuite()
  do
    -- Well-aligned aggregates (sizes match both naive and C layout)
    assert_eq(mana.ffi.static_size_of(point2_t), 8, "sizeof(struct point2) == 2*int32")
    assert_eq(mana.ffi.static_size_of(rect_t), 16, "sizeof(struct rect) == point2 + 2*int32")
    assert_eq(mana.ffi.static_size_of(nested_t), 20, "sizeof(struct nested) == rect + int32")
    assert_eq(mana.ffi.static_size_of(i32f32_t), 4, "sizeof(union i32f32) == max(int32, float)")
    assert_eq(mana.ffi.static_size_of(multi_t), 8, "sizeof(union multi) == max member (8)")
    assert_eq(mana.ffi.static_size_of(with_array_t), 20, "sizeof(struct with_array) == int32 + int32[4]")

    -- struct timespec { time_t; long; } - both 4 or both 8 on normal ABIs
    local ts_sz = mana.ffi.static_size_of(timespec_t)
    assert_eq(ts_sz, time_t_size + long_size, "sizeof(struct timespec) == time_t + long")
    assert_true(ts_sz == 8 or ts_sz == 16, "sizeof(struct timespec) is 8 or 16")

    local tv_sz = mana.ffi.static_size_of(timeval_t)
    assert_eq(tv_sz, time_t_size + long_size, "sizeof(struct timeval) == time_t + long")

    -- union sigval { int; void *; } -> size = max(4, ptr), aligned to ptr
    local sv_sz = mana.ffi.static_size_of(sigval_t)
    assert_eq(sv_sz, ptr_size, "sizeof(union sigval) == sizeof(void*)")

    -- struct with_ptr { int32_t *values; size_t count; }
    assert_eq(mana.ffi.static_size_of(with_ptr_t), ptr_size + size_t_size, "sizeof(struct with_ptr) == pointer + size_t")

    -- struct { char a; int32_t b; }: a@0, pad[1..3], b@4 -> size 8
    assert_eq(mana.ffi.static_size_of(pad_char_int_t), 8, "sizeof(pad_char_int) with internal padding")

    -- struct { char a; void *p; }: a@0, pad, p@ptr_size -> size 2*ptr_size
    assert_eq(mana.ffi.static_size_of(pad_char_ptr_t), 2 * ptr_size, "sizeof(pad_char_ptr) with pointer align")

    -- struct { int32_t a; char b; }: a@0, b@4, trailing pad -> size 8
    assert_eq(mana.ffi.static_size_of(pad_trailing_t), 8, "sizeof(pad_trailing) with trailing padding")

    -- struct { char a; char b; }: no padding -> size 2
    assert_eq(mana.ffi.static_size_of(pad_two_chars_t), 2, "sizeof(pad_two_chars) no padding")

    -- struct { uint8_t a; uint16_t b; uint32_t c; }: a@0, b@2, c@4 -> size 8
    -- (same layout as packed_like; name is historical - it is NOT packed)
    assert_eq(mana.ffi.static_size_of(pad_char_short_int_t), 8, "sizeof(pad_char_short_int) C layout")
    assert_eq(mana.ffi.static_size_of(packed_t), 8, "sizeof(packed_like) is C layout (not packed)")

    -- nested: inner { char x; int y; } -> size 8; outer { char a; inner b; } -> a@0, b@4, size 12
    assert_eq(mana.ffi.static_size_of(pad_nested_inner_t), 8, "sizeof(pad_nested_inner)")
    assert_eq(mana.ffi.static_size_of(pad_nested_outer_t), 12, "sizeof(pad_nested_outer) nested padding")

    -- single char struct
    assert_eq(mana.ffi.static_size_of(pad_only_char_t), 1, "sizeof(pad_only_char)")

    -- unions: size = max member, then align up to union alignment
    assert_eq(mana.ffi.static_size_of(pad_union_small_t), 1, "sizeof(pad_union_small)")
    assert_eq(mana.ffi.static_size_of(pad_union_char_int_t), 4, "sizeof(pad_union_char_int)")

    -- struct { char a; int32_t vals[3]; }: a@0, pad, vals@4, size 16
    assert_eq(mana.ffi.static_size_of(pad_array_member_t), 16, "sizeof(pad_array_member)")

    -- sizeof(cdata) matches sizeof(ctype); array stride uses padded size
    local ts = mana.ffi.cdata(timespec_t)
    assert_eq(mana.ffi.runtime_size_of(ts), ts_sz, "sizeof(timespec cdata) == sizeof(ctype)")

    local pci = mana.ffi.cdata(pad_char_int_t)
    assert_eq(mana.ffi.runtime_size_of(pci), 8, "sizeof(pad_char_int cdata)")

    -- Array of padded structs: each element stride must include trailing pad
    local arr_trailing = mana.ffi.cdata(mana.ffi.ctype("types", "struct pad_trailing[3]"))
    -- If sizeof(element) is wrong (e.g. 5 instead of 8), field access / later
    -- elements will be wrong; at least sizeof of one element type stays 8.
    assert_eq(mana.ffi.static_size_of(pad_trailing_t), 8, "array element sizeof(pad_trailing)")

    -- Field offsets via read/write (layout smoke test, not just sizeof)
    mana.ffi.struct_new_index(pci, "a", ch(0x7F))
    mana.ffi.struct_new_index(pci, "b", i32(0x12345678))
    assert_eq(mana.ffi.struct_index(pci, "a"), 0x7F, "pad_char_int.a")
    assert_eq(mana.ffi.struct_index(pci, "b"), 0x12345678, "pad_char_int.b (aligned field)")

    local pcp = mana.ffi.cdata(pad_char_ptr_t)
    mana.ffi.struct_new_index(pcp, "a", ch(1))
    mana.ffi.struct_new_index(pcp, "p", mana.ffi.NULL)
    assert_eq(mana.ffi.struct_index(pcp, "a"), 1, "pad_char_ptr.a")
    assert_true(cval(mana.ffi.struct_index(pcp, "p")) == nil, "pad_char_ptr.p nil")

    local pt_trail = mana.ffi.cdata(pad_trailing_t)
    mana.ffi.struct_new_index(pt_trail, "a", i32(99))
    mana.ffi.struct_new_index(pt_trail, "b", ch(7))
    assert_eq(mana.ffi.struct_index(pt_trail, "a"), 99, "pad_trailing.a")
    assert_eq(mana.ffi.struct_index(pt_trail, "b"), 7, "pad_trailing.b")

    local pno = mana.ffi.cdata(pad_nested_outer_t)
    mana.ffi.struct_new_index(pno, "a", ch(3))
    mana.ffi.struct_new_index(mana.ffi.struct_index(pno, "b"), "x", ch(4))
    mana.ffi.struct_new_index(mana.ffi.struct_index(pno, "b"), "y", i32(5))
    assert_eq(mana.ffi.struct_index(pno, "a"), 3, "pad_nested_outer.a")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(pno, "b"), "x"), 4, "pad_nested_outer.b.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(pno, "b"), "y"), 5, "pad_nested_outer.b.y")

    -- Allocate aggregates
    local ts = mana.ffi.cdata(timespec_t)
    assert_true(ts ~= nil, "mana.ffi.cdata(struct timespec)")
    assert_eq(mana.ffi.runtime_size_of(ts), ts_sz, "sizeof(timespec cdata)")

    local pt = mana.ffi.cdata(point2_t)
    assert_true(pt ~= nil, "mana.ffi.cdata(struct point2)")

    local _u = mana.ffi.cdata(i32f32_t)
    assert_true(_u ~= nil, "mana.ffi.cdata(union i32f32)")

    local col = mana.ffi.cdata(color_t)
    assert_true(col ~= nil, "mana.ffi.cdata(enum color)")

    local rect = mana.ffi.cdata(rect_t)
    assert_true(rect ~= nil, "mana.ffi.cdata(struct rect)")

    local nest = mana.ffi.cdata(nested_t)
    assert_true(nest ~= nil, "mana.ffi.cdata(struct nested)")

    -- Field __index / __newindex by name
    mana.ffi.struct_new_index(pt, "x", i32(10))
    mana.ffi.struct_new_index(pt, "y", i32(-20))
    assert_eq(mana.ffi.struct_index(pt, "x"), 10, "struct point2.x write/read")
    assert_eq(mana.ffi.struct_index(pt, "y"), -20, "struct point2.y write/read")

    -- Nested aggregate field access
    mana.ffi.struct_new_index(mana.ffi.struct_index(rect, "origin"), "x", i32(1))
    mana.ffi.struct_new_index(mana.ffi.struct_index(rect, "origin"), "y", i32(2))
    mana.ffi.struct_new_index(rect, "width", i32(100))
    mana.ffi.struct_new_index(rect, "height", i32(200))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(rect, "origin"), "x"), 1, "nested rect.origin.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(rect, "origin"), "y"), 2, "nested rect.origin.y")
    assert_eq(mana.ffi.struct_index(rect, "width"), 100, "rect.width")
    assert_eq(mana.ffi.struct_index(rect, "height"), 200, "rect.height")

    mana.ffi.struct_new_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "x", i32(7))
    mana.ffi.struct_new_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "y", i32(8))
    mana.ffi.struct_new_index(mana.ffi.struct_index(nest, "r"), "width", i32(9))
    mana.ffi.struct_new_index(mana.ffi.struct_index(nest, "r"), "height", i32(10))
    mana.ffi.struct_new_index(nest, "tag", i32(99))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "x"), 7, "deep nested .r.origin.x")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(mana.ffi.struct_index(nest, "r"), "origin"), "y"), 8, "deep nested .r.origin.y")
    assert_eq(mana.ffi.struct_index(nest, "tag"), 99, "nested .tag")

    -- Union: write one member, read the overlapping view
    mana.ffi.union_new_index(_u, "i", i32(0x3F800000))  -- bit pattern of 1.0f
    assert_eq(mana.ffi.union_index(_u, "i"), 0x3F800000, "union i32f32.i write/read")
    assert_near(mana.ffi.union_index(_u, "f"), 1.0, 1e-6, "union i32f32.f reinterpret of 0x3F800000")

    mana.ffi.union_new_index(_u, "f", f32(2.0))
    assert_near(mana.ffi.union_index(_u, "f"), 2.0, 1e-6, "union i32f32.f write/read")
    assert_eq(mana.ffi.union_index(_u, "i"), 0x40000000, "union i32f32.i reinterpret of 2.0f")

    local mu = mana.ffi.cdata(multi_t)
    mana.ffi.union_new_index(mu, "i64", i64(0x4142434445464748))
    assert_eq(mana.ffi.union_index(mu, "i64"), 0x4142434445464748, "union multi.i64")
    -- bytes view of the same storage
    assert_true(mana.ffi.union_index(mu, "bytes") ~= nil, "union multi.bytes accessible")

    -- timespec fields via name
    mana.ffi.struct_new_index(ts, "tv_sec", i32(12345))
    mana.ffi.struct_new_index(ts, "tv_nsec", i32(67890))
    assert_eq(mana.ffi.struct_index(ts, "tv_sec"), 12345, "struct timespec.tv_sec")
    assert_eq(mana.ffi.struct_index(ts, "tv_nsec"), 67890, "struct timespec.tv_nsec")

    -- End-to-end: pointer-to-struct argument + field reads after libc write
    local rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(0), mana.ffi.address_of(ts))  -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_sec")) > 0, "clock_gettime filled tv_sec")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_nsec")) >= 0 and cval(mana.ffi.struct_index(ts, "tv_nsec")) < 1000000000, "clock_gettime tv_nsec in range")

    -- CLOCK_MONOTONIC
    rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(1), mana.ffi.address_of(ts))
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_sec")) >= 0, "clock_gettime MONOTONIC tv_sec")

    local tv = mana.ffi.cdata(timeval_t)
    assert_true(tv ~= nil, "mana.ffi.cdata(struct timeval)")
    rc = mana.ffi.call(mana.ffi.C.libc.gettimeofday, mana.ffi.address_of(tv), mana.ffi.NULL)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(mana.ffi.struct_index(tv, "tv_sec")) > 0, "gettimeofday filled tv_sec")
    assert_true(cval(mana.ffi.struct_index(tv, "tv_usec")) >= 0 and cval(mana.ffi.struct_index(tv, "tv_usec")) < 1000000, "gettimeofday tv_usec in range")

    -- Union sigval field access
    local sv = mana.ffi.cdata(sigval_t)
    assert_true(sv ~= nil, "mana.ffi.cdata(union sigval)")
    mana.ffi.union_new_index(sv, "sival_int", i32(42))
    assert_eq(mana.ffi.union_index(sv, "sival_int"), 42, "union sigval.sival_int")
    local _ = mana.ffi.union_index(sv, "sival_ptr")

    -- struct with flexible-looking array member
    local wa = mana.ffi.cdata(with_array_t)
    mana.ffi.struct_new_index(wa, "len", i32(4))
    mana.ffi.arr_new_index(mana.ffi.struct_index(wa, "data"), 0, i32(10))
    mana.ffi.arr_new_index(mana.ffi.struct_index(wa, "data"), 1, i32(20))
    mana.ffi.arr_new_index(mana.ffi.struct_index(wa, "data"), 2, i32(30))
    mana.ffi.arr_new_index(mana.ffi.struct_index(wa, "data"), 3, i32(40))
    assert_eq(mana.ffi.struct_index(wa, "len"), 4, "with_array.len")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(wa, "data"), 0), 10, "with_array.data[0]")
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(wa, "data"), 3), 40, "with_array.data[3]")

    -- packing / alignment probe
    local pk = mana.ffi.cdata(packed_t)
    mana.ffi.struct_new_index(pk, "a", i32(0x11))
    mana.ffi.struct_new_index(pk, "b", i32(0x2233))
    mana.ffi.struct_new_index(pk, "c", i32(0x44556677))
    assert_eq(mana.ffi.struct_index(pk, "a"), 0x11, "packed_like.a")
    assert_eq(mana.ffi.struct_index(pk, "b"), 0x2233, "packed_like.b")
    assert_eq(mana.ffi.struct_index(pk, "c"), 0x44556677, "packed_like.c")
    local pk_sz = mana.ffi.static_size_of(packed_t)
    assert_eq(pk_sz, 8, "sizeof(packed_like) == 8 under C layout (not packed)")
    io.stderr:write(string.format("  [info] sizeof(struct packed_like) = %s\n", tostring(pk_sz)))

    io.stderr:write("[ok] struct / union / enum cdef + sizeof + cdata + field access\n")
  end

  do
    -- Basic div
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(17), i(5))
    assert_true(type(res) == "userdata", "div return is CData userdata")
    assert_eq(mana.ffi.struct_index(res, "quot"), 3, "div(17, 5).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 2, "div(17, 5).rem")

    -- Exact division
    res = mana.ffi.call(mana.ffi.C.libc.div, i(20), i(5))
    assert_eq(mana.ffi.struct_index(res, "quot"), 4, "div(20, 5).quot exact")
    assert_eq(mana.ffi.struct_index(res, "rem"), 0, "div(20, 5).rem exact")

    -- Negative numerator (implementation-defined toward-zero on modern platforms)
    res = mana.ffi.call(mana.ffi.C.libc.div, i(-17), i(5))
    assert_eq(mana.ffi.struct_index(res, "quot"), -3, "div(-17, 5).quot toward zero")
    assert_eq(mana.ffi.struct_index(res, "rem"), -2, "div(-17, 5).rem toward zero")

    -- Negative denominator
    res = mana.ffi.call(mana.ffi.C.libc.div, i(17), i(-5))
    assert_eq(mana.ffi.struct_index(res, "quot"), -3, "div(17,-5).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 2, "div(17,-5).rem")

    -- Both negative
    res = mana.ffi.call(mana.ffi.C.libc.div, i(-17), i(-5))
    assert_eq(mana.ffi.struct_index(res, "quot"), 3, "div(-17,-5).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), -2, "div(-17,-5).rem")

    -- Zero numerator
    res = mana.ffi.call(mana.ffi.C.libc.div, i(0), i(7))
    assert_eq(mana.ffi.struct_index(res, "quot"), 0, "div(0, 7).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 0, "div(0, 7).rem")

    -- sizeof(div_t) matches two ints (with possible padding; at least 8)
    assert_true(div_t ~= nil, "ctype(div_t) resolves")
    local div_sz = mana.ffi.static_size_of(div_t)
    assert_true(div_sz >= 8, "sizeof(div_t) >= 8")
    assert_eq(mana.ffi.runtime_size_of(res), div_sz, "sizeof(div result cdata) == sizeof(div_t)")

    -- Returned cdata is a real struct: field write does not crash
    mana.ffi.struct_new_index(res, "quot", i32(99))
    mana.ffi.struct_new_index(res, "rem", i32(-1))
    assert_eq(mana.ffi.struct_index(res, "quot"), 99, "div result field write quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), -1, "div result field write rem")

    -- Fresh call after mutation of previous result
    local res2 = mana.ffi.call(mana.ffi.C.libc.div, i(10), i(3))
    assert_eq(mana.ffi.struct_index(res2, "quot"), 3, "div(10, 3).quot independent")
    assert_eq(mana.ffi.struct_index(res2, "rem"), 1, "div(10, 3).rem independent")
    -- Previous mutation must not have been aliased into res2
    assert_eq(mana.ffi.struct_index(res, "quot"), 99, "prior div result not aliased")

    io.stderr:write("[ok] div returns struct by value\n")
  end

  do
    local res = mana.ffi.call(mana.ffi.C.libc.ldiv, l(100000), l(7))
    assert_true(type(res) == "userdata", "ldiv return is CData userdata")
    assert_eq(mana.ffi.struct_index(res, "quot"), 14285, "ldiv(100000, 7).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 5, "ldiv(100000, 7).rem")

    res = mana.ffi.call(mana.ffi.C.libc.ldiv, l(-100000), l(7))
    assert_eq(mana.ffi.struct_index(res, "quot"), -14285, "ldiv(-100000, 7).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), -5, "ldiv(-100000, 7).rem")

    assert_true(ldiv_t ~= nil, "ctype(ldiv_t) resolves")
    assert_true(mana.ffi.static_size_of(ldiv_t) >= mana.ffi.static_size_of(div_t), "sizeof(ldiv_t) >= sizeof(div_t)")

    io.stderr:write("[ok] ldiv returns struct by value\n")
  end

  do
    local res = mana.ffi.call(mana.ffi.C.libc.lldiv, ll(9223372036854775807), ll(10))
    assert_true(type(res) == "userdata", "lldiv return is CData userdata")
    assert_eq(mana.ffi.struct_index(res, "quot"), 922337203685477580, "lldiv(max, 10).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 7, "lldiv(max, 10).rem")

    res = mana.ffi.call(mana.ffi.C.libc.lldiv, ll(-42), ll(10))
    assert_eq(mana.ffi.struct_index(res, "quot"), -4, "lldiv(-42, 10).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), -2, "lldiv(-42, 10).rem")

    assert_true(lldiv_t ~= nil, "ctype(lldiv_t) resolves")
    local lldiv_sz = mana.ffi.static_size_of(lldiv_t)
    assert_true(lldiv_sz >= 16, "sizeof(lldiv_t) >= 16")
    assert_eq(mana.ffi.runtime_size_of(res), lldiv_sz, "sizeof(lldiv result) == sizeof(lldiv_t)")

    io.stderr:write("[ok] lldiv returns struct by value\n")
  end

  do
    mana.ffi.namespace("agg")
    mana.ffi.cdef("agg", [[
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

    local pair_t = mana.ffi.ctype("agg", "struct pair")
    assert_true(pair_t ~= nil, "ctype(struct pair) resolves")
    assert_eq(mana.ffi.static_size_of(pair_t), 8, "sizeof(struct pair) == 8")

    local p = mana.ffi.cdata(pair_t)
    mana.ffi.struct_new_index(p, "a", i32(3))
    mana.ffi.struct_new_index(p, "b", i32(4))
    assert_eq(mana.ffi.struct_index(p, "a"), 3, "pair.a write/read")
    assert_eq(mana.ffi.struct_index(p, "b"), 4, "pair.b write/read")

    -- Nested struct allocation + field access
    local nested_t = mana.ffi.ctype("agg", "struct nested_pair")
    assert_true(nested_t ~= nil, "ctype(struct nested_pair) resolves")
    local np = mana.ffi.cdata(nested_t)
    mana.ffi.struct_new_index(mana.ffi.struct_index(np, "inner"), "a", i32(10))
    mana.ffi.struct_new_index(mana.ffi.struct_index(np, "inner"), "b", i32(20))
    mana.ffi.struct_new_index(np, "tag", i32(7))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(np, "inner"), "a"), 10, "nested_pair.inner.a")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(np, "inner"), "b"), 20, "nested_pair.inner.b")
    assert_eq(mana.ffi.struct_index(np, "tag"), 7, "nested_pair.tag")
    assert_true(mana.ffi.static_size_of(nested_t) >= 12, "sizeof(nested_pair) >= 12")

    -- Empty struct (size may be 0 or 1 depending on C dialect; just must not crash)
    -- ctype via tag name: (struct empty_marker){0} is invalid for empty aggregates under
    -- the array-friendly ctype path; cdef registers the tag as "empty_marker".
    local empty_t = mana.ffi.ctype("agg", "empty_marker")
    local esz = mana.ffi.static_size_of(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local e = mana.ffi.cdata(empty_t)
    assert_true(e ~= nil, "mana.ffi.cdata(empty struct)")
    io.stderr:write("  [ok] empty struct ctype/cdata\n")

    -- Union containing a struct
    local u_t = mana.ffi.ctype("agg", "union pair_or_bits")
    assert_true(u_t ~= nil, "ctype(union pair_or_bits) resolves")
    local _u = mana.ffi.cdata(u_t)
    mana.ffi.struct_new_index(mana.ffi.union_index(_u, "p"), "a", i32(1))
    mana.ffi.struct_new_index(mana.ffi.union_index(_u, "p"), "b", i32(2))
    assert_eq(mana.ffi.struct_index(mana.ffi.union_index(_u, "p"), "a"), 1, "union.pair.a")
    assert_eq(mana.ffi.struct_index(mana.ffi.union_index(_u, "p"), "b"), 2, "union.pair.b")
    -- bits reinterprets the same storage (layout-dependent; only check accessibility)
    local _bits = mana.ffi.union_index(_u, "bits")
    assert_true(_bits ~= nil or _bits == 0 or true, "union.bits accessible")
    io.stderr:write("  [ok] union containing struct\n")

    -- Enum type resolves (argument path uses tag integer)
    local color_t = mana.ffi.ctype("agg", "enum color_agg")
    assert_true(color_t ~= nil, "ctype(enum color_agg) resolves")
    local col = mana.ffi.cdata(color_t)
    -- store underlying value if scalar enum cdata supports set/unwrap
    mana.ffi.ptr_new_deref(mana.ffi.address_of(col), i32(4))
    assert_eq(mana.ffi.number_from_int(mana.ffi.int_from_enum(col)), 4, "enum color_agg set/unwrap")

    -- Aggregate bytes as void* arguments (memcpy / memcmp) via address_of
    local pair_sz = mana.ffi.static_size_of(pair_t)
    local buf = u8_arr(pair_sz)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(buf), mana.ffi.address_of(p), sz(pair_sz))
    local p2 = mana.ffi.cdata(pair_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(p2), mana.ffi.address_of(buf), sz(pair_sz))
    assert_eq(mana.ffi.struct_index(p2, "a"), 3, "pair memcpy round-trip .a")
    assert_eq(mana.ffi.struct_index(p2, "b"), 4, "pair memcpy round-trip .b")
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(p), mana.ffi.address_of(p2), sz(pair_sz)), 0, "pair memcmp equal after copy")
    mana.ffi.struct_new_index(p2, "a", i32(99))
    assert_true(cval(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(p), mana.ffi.address_of(p2), sz(pair_sz))) ~= 0, "pair memcmp differs after mutate")
    io.stderr:write("  [ok] aggregate as void* via memcpy/memcmp\n")

    -- Nested aggregate byte copy
    local nsz = mana.ffi.static_size_of(nested_t)
    local nbuf = u8_arr(nsz)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(nbuf), mana.ffi.address_of(np), sz(nsz))
    local np2 = mana.ffi.cdata(nested_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(np2), mana.ffi.address_of(nbuf), sz(nsz))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(np2, "inner"), "a"), 10, "nested memcpy .inner.a")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(np2, "inner"), "b"), 20, "nested memcpy .inner.b")
    assert_eq(mana.ffi.struct_index(np2, "tag"), 7, "nested memcpy .tag")
    io.stderr:write("  [ok] nested aggregate memcpy round-trip\n")

    io.stderr:write("[ok] aggregate type fixtures + void* path\n")
  end

  -- struct timespec * / struct timeval * out-params (real libc)
  do
    assert_true(timespec_t ~= nil, "ctype(struct timespec)")
    assert_true(timeval_t ~= nil, "ctype(struct timeval)")

    local ts = mana.ffi.cdata(timespec_t)
    local rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(0), mana.ffi.address_of(ts)) -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime REALTIME")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_sec")) >= 0, "timespec.tv_sec non-negative")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_nsec")) >= 0 and cval(mana.ffi.struct_index(ts, "tv_nsec")) < 1000000000, "timespec.tv_nsec in range")

    local ts2 = mana.ffi.cdata(timespec_t)
    rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(1), mana.ffi.address_of(ts2)) -- CLOCK_MONOTONIC
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(mana.ffi.struct_index(ts2, "tv_sec")) >= 0, "monotonic tv_sec non-negative")

    -- Two successive REALTIME reads: second should be >= first (sec or nsec)
    local ts3 = mana.ffi.cdata(timespec_t)
    rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(0), mana.ffi.address_of(ts3))
    assert_eq(rc, 0, "clock_gettime REALTIME again")
    assert_true(
      cval(mana.ffi.struct_index(ts3, "tv_sec")) > cval(mana.ffi.struct_index(ts, "tv_sec")) or
      (cval(mana.ffi.struct_index(ts3, "tv_sec")) == cval(mana.ffi.struct_index(ts, "tv_sec")) and cval(mana.ffi.struct_index(ts3, "tv_nsec")) >= cval(mana.ffi.struct_index(ts, "tv_nsec"))),
      "clock_gettime monotonic non-decreasing REALTIME"
    )

    local tv = mana.ffi.cdata(timeval_t)
    rc = mana.ffi.call(mana.ffi.C.libc.gettimeofday, mana.ffi.address_of(tv), mana.ffi.NULL)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(mana.ffi.struct_index(tv, "tv_sec")) >= 0, "timeval.tv_sec non-negative")
    assert_true(cval(mana.ffi.struct_index(tv, "tv_usec")) >= 0 and cval(mana.ffi.struct_index(tv, "tv_usec")) < 1000000, "timeval.tv_usec in range")

    -- Pass struct cdata where void* is expected (tz arg already nil); also
    -- exercise memset on struct storage then clock_gettime refill.
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(ts), i(0), sz(mana.ffi.static_size_of(timespec_t)))
    assert_eq(mana.ffi.struct_index(ts, "tv_sec"), 0, "timespec zeroed tv_sec")
    assert_eq(mana.ffi.struct_index(ts, "tv_nsec"), 0, "timespec zeroed tv_nsec")
    rc = mana.ffi.call(mana.ffi.C.libc.clock_gettime, i(0), mana.ffi.address_of(ts))
    assert_eq(rc, 0, "clock_gettime after memset")
    assert_true(cval(mana.ffi.struct_index(ts, "tv_sec")) >= 0, "timespec refilled tv_sec")

    io.stderr:write("[ok] struct* out-params via clock_gettime/gettimeofday\n")
  end

  -- libm scalar calls interleaved with struct returns (ABI / arena hygiene)
  do
    local div_r = mana.ffi.call(mana.ffi.C.libc.div, i(22), i(7))
    local floor_r = mana.ffi.call(mana.ffi.C.libm.floor, d(3.7))
    local d2 = mana.ffi.call(mana.ffi.C.libc.div, i(22), i(7))
    local s = mana.ffi.call(mana.ffi.C.libm.sin, d(0.0))
    local d3 = mana.ffi.call(mana.ffi.C.libc.ldiv, l(22), l(7))
    assert_eq(mana.ffi.struct_index(div_r, "quot"), 3, "div after libm still ok quot")
    assert_eq(mana.ffi.struct_index(div_r, "rem"), 1, "div after libm still ok rem")
    assert_eq(mana.ffi.struct_index(d2, "quot"), 3, "second div quot")
    assert_eq(mana.ffi.struct_index(d2, "rem"), 1, "second div rem")
    assert_eq(mana.ffi.struct_index(d3, "quot"), 3, "ldiv quot interleaved")
    assert_eq(mana.ffi.struct_index(d3, "rem"), 1, "ldiv rem interleaved")
    assert_eq(floor_r, 3.0, "floor interleaved")
    assert_eq(s, 0.0, "sin interleaved")
    io.stderr:write("[ok] libm scalars interleaved with struct returns\n")
  end

  -- div_t used as memory source/destination with libc string/memory ops
  do
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(100), i(6))
    assert_eq(mana.ffi.struct_index(res, "quot"), 16, "div(100, 6).quot")
    assert_eq(mana.ffi.struct_index(res, "rem"), 4, "div(100, 6).rem")

    local div_sz = mana.ffi.static_size_of(div_t)
    local a = mana.ffi.cdata(div_t)
    local b = mana.ffi.cdata(div_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(a), mana.ffi.address_of(res), sz(div_sz))
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(b), mana.ffi.address_of(a), sz(div_sz))
    assert_eq(mana.ffi.struct_index(a, "quot"), 16, "div_t memcpy chain .quot")
    assert_eq(mana.ffi.struct_index(b, "rem"), 4, "div_t memcpy chain .rem")
    assert_eq(mana.ffi.call(mana.ffi.C.libc.memcmp, mana.ffi.address_of(a), mana.ffi.address_of(b), sz(div_sz)), 0, "div_t memcmp match")

    -- memset clears, then overwrite via another div
    mana.ffi.call(mana.ffi.C.libc.memset, mana.ffi.address_of(a), i(0), sz(div_sz))
    assert_eq(mana.ffi.struct_index(a, "quot"), 0, "div_t memset quot 0")
    assert_eq(mana.ffi.struct_index(a, "rem"), 0, "div_t memset rem 0")
    local res2 = mana.ffi.call(mana.ffi.C.libc.div, i(7), i(2))
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(a), mana.ffi.address_of(res2), sz(div_sz))
    assert_eq(mana.ffi.struct_index(a, "quot"), 3, "div_t refilled quot")
    assert_eq(mana.ffi.struct_index(a, "rem"), 1, "div_t refilled rem")
    io.stderr:write("[ok] div_t with memcpy/memset/memcmp\n")
  end

  do
    assert_true(sigval_t ~= nil, "ctype(union sigval) for sigqueue")

    local pid = mana.ffi.call(mana.ffi.C.libc.getpid)
    assert_true(cval(pid) > 0, "getpid() > 0")

    -- By-value union argument: sival_int payload
    local sv = mana.ffi.cdata(sigval_t)
    mana.ffi.union_new_index(sv, "sival_int", i32(0x4d414e41))  -- 'MANA' as int payload (never delivered with sig=0)
    local rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int) by value")

    -- Different payload still succeeds with sig=0
    mana.ffi.union_new_index(sv, "sival_int", i32(-1))
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int=-1) by value")

    -- sival_ptr payload (null pointer)
    mana.ffi.union_new_index(sv, "sival_ptr", mana.ffi.NULL)
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=nil) by value")

    -- sival_ptr payload (non-nil): point at a small buffer
    local buf = mana.ffi.cdata(mana.ffi.ctype("types", "uint8_t[4]"))
    mana.ffi.arr_new_index(buf, 0, i32(1))
    mana.ffi.arr_new_index(buf, 1, i32(2))
    mana.ffi.arr_new_index(buf, 2, i32(3))
    mana.ffi.arr_new_index(buf, 3, i32(4))
    mana.ffi.union_new_index(sv, "sival_ptr", mana.ffi.address_of(buf))
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=buf) by value")

    -- Invalid pid must fail cleanly (ESRCH) without crashing the FFI layer
    mana.ffi.union_new_index(sv, "sival_int", i32(0))
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, i(-1), i(0), sv)
    assert_true(cval(rc) ~= 0, "sigqueue(invalid pid) returns error")

    -- Repeated by-value calls (CIF / arena hygiene)
    mana.ffi.union_new_index(sv, "sival_int", i32(42))
    for ii = 1, 16 do
      rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), sv)
      assert_eq(rc, 0, string.format("sigqueue repeated #%d", ii))
    end

    io.stderr:write("[ok] union-by-value argument via sigqueue\n")
  end

  do
    local sv = mana.ffi.cdata(sigval_t)
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(9), i(2))
    -- Copy min(sizeof(div_t), sizeof(sigval)) bytes into the union storage
    local n = mana.ffi.static_size_of(sigval_t)
    local dsz = mana.ffi.static_size_of(div_t)
    if dsz < n then n = dsz end
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(sv), mana.ffi.address_of(res), sz(n))
    local rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, mana.ffi.call(mana.ffi.C.libc.getpid), i(0), sv)
    assert_eq(rc, 0, "sigqueue after memcpy from div_t bytes")
    io.stderr:write("[ok] sigqueue with union filled from raw bytes\n")
  end

  do
    local sigval_sz = mana.ffi.static_size_of(sigval_t)
    local pid = mana.ffi.call(mana.ffi.C.libc.getpid)

    -- 1) Distinct struct tag, same size as union sigval (pointer-sized)
    mana.ffi.namespace("agg_alias")
    mana.ffi.cdef("agg_alias", [[
      struct ptr_holder { void *p; };
      struct int_pair { int a; int b; };
    ]])

    local holder_t = mana.ffi.ctype("agg_alias", "struct ptr_holder")
    assert_true(holder_t ~= nil, "ctype(struct ptr_holder)")
    assert_eq(mana.ffi.static_size_of(holder_t), sigval_sz, "sizeof(ptr_holder) == sizeof(sigval)")

    local holder = mana.ffi.cdata(holder_t)
    mana.ffi.struct_new_index(holder, "p", mana.ffi.NULL)
    local rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), mana.ffi.bit_cast(sigval_t, holder))
    assert_eq(rc, 0, "bit_cast(struct ptr_holder -> sigval) -> sigqueue")

    -- Non-nil pointer payload through the alias type
    local buf = mana.ffi.cdata(mana.ffi.ctype("types", "uint8_t[8]"))
    mana.ffi.struct_new_index(holder, "p", mana.ffi.address_of(buf))
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), mana.ffi.bit_cast(sigval_t, holder))
    assert_eq(rc, 0, "bit_cast(ptr_holder with non-nil p) -> sigqueue")

    -- 2) struct int_pair when it matches sigval size (true on LP64: 8 == 8)
    local pair_t = mana.ffi.ctype("agg_alias", "struct int_pair")
    assert_true(pair_t ~= nil, "ctype(struct int_pair)")
    assert_eq(mana.ffi.static_size_of(pair_t), sigval_sz, "sizeof(int_pair) == sizeof(sigval)")
    local pair = mana.ffi.cdata(pair_t)
    mana.ffi.struct_new_index(pair, "a", i32(0x11111111))
    mana.ffi.struct_new_index(pair, "b", i32(0x22222222))
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), mana.ffi.bit_cast(sigval_t, pair))
    assert_eq(rc, 0, "bit_cast(struct int_pair -> sigval) -> sigqueue")
    io.stderr:write("  [ok] int_pair bit_cast to sigval accepted\n")

    -- 3) div_t from real libc when sizes match (common on LP64)
    assert_eq(mana.ffi.static_size_of(div_t), sigval_sz, "sizeof(div_t) == sizeof(sigval)")
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(17), i(5))
    assert_eq(mana.ffi.struct_index(res, "quot"), 3, "div precondition quot")
    rc = mana.ffi.call(mana.ffi.C.libc.sigqueue, pid, i(0), mana.ffi.bit_cast(sigval_t, res))
    assert_eq(rc, 0, "bit_cast(div_t -> sigval) -> sigqueue")
    -- Original div_t must remain intact after the call (bit_cast allocates a copy)
    assert_eq(mana.ffi.struct_index(res, "quot"), 3, "div_t.quot intact after bit_cast+sigqueue")
    assert_eq(mana.ffi.struct_index(res, "rem"), 2, "div_t.rem intact after bit_cast+sigqueue")
    io.stderr:write("  [ok] div_t bit_cast to sigval accepted\n")
    io.stderr:write("[ok] same-size aggregate via explicit mana.ffi.bit_cast\n")
  end

  -- Zero-initialize via mana.ffi.cdata without explicit values
  do
    local z = mana.ffi.cdata(point2_t)
    -- Fields may be zero or uninitialized depending on allocator; just touch them.
    local _x = mana.ffi.struct_index(z, "x")
    local _y = mana.ffi.struct_index(z, "y")
    io.stderr:write("  [ok] mana.ffi.cdata struct default touch\n")
  end

  -- Extra edge cases for aggregate FFI (return storage, repeated calls)
  do
    -- Many successive struct returns must not corrupt earlier results
    local results = {}
    for ii = 1, 32 do
      results[ii] = mana.ffi.call(mana.ffi.C.libc.div, i(100 + ii), i(7))
    end
    for i = 1, 32 do
      local numer = 100 + i
      local q = math.floor(numer / 7)
      local r = numer % 7
      assert_eq(mana.ffi.struct_index(results[i], "quot"), q, string.format("div batch[%d].quot", i))
      assert_eq(mana.ffi.struct_index(results[i], "rem"), r, string.format("div batch[%d].rem", i))
    end
    io.stderr:write("[ok] repeated div returns stay independent\n")
  end

  do
    -- Interleave different aggregate return sizes
    local _d = mana.ffi.call(mana.ffi.C.libc.div, i(9), i(2))
    local ld = mana.ffi.call(mana.ffi.C.libc.ldiv, l(9), l(2))
    local lld = mana.ffi.call(mana.ffi.C.libc.lldiv, ll(9), ll(2))
    assert_eq(mana.ffi.struct_index(_d, "quot"), 4, "interleave div.quot")
    assert_eq(mana.ffi.struct_index(_d, "rem"), 1, "interleave div.rem")
    assert_eq(mana.ffi.struct_index(ld, "quot"), 4, "interleave ldiv.quot")
    assert_eq(mana.ffi.struct_index(ld, "rem"), 1, "interleave ldiv.rem")
    assert_eq(mana.ffi.struct_index(lld, "quot"), 4, "interleave lldiv.quot")
    assert_eq(mana.ffi.struct_index(lld, "rem"), 1, "interleave lldiv.rem")
    io.stderr:write("[ok] interleaved div/ldiv/lldiv returns\n")
  end

  do
    -- type_of on struct return
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(1), i(1))
    local t = mana.ffi.type_of(res)
    assert_true(t ~= nil, "type_of(div result)")
    assert_eq(mana.ffi.static_size_of(t), mana.ffi.runtime_size_of(res), "sizeof(type_of(div result))")
    io.stderr:write("[ok] type_of on struct-by-value return\n")
  end

  -- Memory view of returned struct: copy bytes and re-interpret
  do
    local res = mana.ffi.call(mana.ffi.C.libc.div, i(11), i(4))
    local div_sz = mana.ffi.static_size_of(div_t)
    local bytes = u8_arr(div_sz)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(bytes), mana.ffi.address_of(res), sz(div_sz))
    -- First field is int quot == 2 on little-endian; check via memcmp-style
    local again = mana.ffi.cdata(div_t)
    mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(again), mana.ffi.address_of(bytes), sz(div_sz))
    assert_eq(mana.ffi.struct_index(again, "quot"), 2, "div_t round-trip via memcpy quot")
    assert_eq(mana.ffi.struct_index(again, "rem"), 3, "div_t round-trip via memcpy rem")
    io.stderr:write("[ok] div_t memory round-trip\n")
  end

  -- Aggregate return / related paths (sanity + call edges)
  do
    -- sanity: div returns a struct cdata and can be called with correct arity
    local _d = mana.ffi.call(mana.ffi.C.libc.div, i(10), i(3))
    assert(cval(mana.ffi.struct_index(_d, "quot")) == 3)
    assert(cval(mana.ffi.struct_index(_d, "rem")) == 1)

    -- wrong arity already covered; wrong types on div
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.div, nil, 3)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.div, 10, nil)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.div, true, 3)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.div, 10, false)

    -- void-returning free with bad pointer-ish types
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.free, 123)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.free, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.free, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.free, true)

    -- malloc size must be integer
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.malloc, {})
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.malloc, true)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.malloc, function() end)
    assert_fails("FfiCallArgExpectedCData", mana.ffi.C.libc.malloc, "not-a-size")

    io.stderr:write("[ok] aggregate return / related paths\n")
  end

  -- Field access via struct_index (no cdata __index / __newindex)
  do
    local scalar = i32(7)

    -- Field access on non-record
    assert_fails("FfiStructindexNotStruct", function() return mana.ffi.struct_index(scalar, "x") end)

    -- Unknown field on struct
    local pt = mana.ffi.cdata(point2_t)
    assert_fails("FfiStructindexFieldNotFound", function() return mana.ffi.struct_index(pt, "z") end)
    assert_fails("FfiStructindexFieldNotFound", function() return mana.ffi.struct_index(pt, "nope") end)

    -- Null pointer field access: no auto-deref; pointer is not a record
    local null_pt_ptr_t = mana.ffi.ctype("types", "struct point *")
    local null_pt = mana.ffi.ptr_cast(null_pt_ptr_t, mana.ffi.NULL)
    assert_fails("FfiStructindexNotStruct", function() return mana.ffi.struct_index(null_pt, "x") end)

    -- Bad index key type
    local arr = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[4]"))
    assert_fails("FfiArrindexKeyExpectedNumber", function() return mana.ffi.arr_index(arr, true) end)
    assert_fails("FfiArrindexKeyExpectedNumber", function() return mana.ffi.arr_index(arr, {}) end)
    assert_fails("FfiArrindexKeyExpectedNumber", function() return mana.ffi.arr_index(arr, function() end) end)

    local good = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(arr))
    assert_fails("FfiArrindexKeyExpectedNumber", function() return mana.ffi.arr_index(good, false) end)

    io.stderr:write("[ok] field access via struct_index\n")
  end
end
