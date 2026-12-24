dofile("../common.lua")

function build:testSuite()
  -- Scalar alignments
  assert_eq(mana.ffi.align_of(int8_t), 1, "align_of(int8_t)")
  assert_eq(mana.ffi.align_of(uint8_t), 1, "align_of(uint8_t)")
  assert_eq(mana.ffi.align_of(char_t), 1, "align_of(char)")
  assert_eq(mana.ffi.align_of(int16_t), 2, "align_of(int16_t)")
  assert_eq(mana.ffi.align_of(uint16_t), 2, "align_of(uint16_t)")
  assert_eq(mana.ffi.align_of(int32_t), 4, "align_of(int32_t)")
  assert_eq(mana.ffi.align_of(uint32_t), 4, "align_of(uint32_t)")
  assert_eq(mana.ffi.align_of(int64_t), 8, "align_of(int64_t)")
  assert_eq(mana.ffi.align_of(uint64_t), 8, "align_of(uint64_t)")
  assert_eq(mana.ffi.align_of(float32_t), 4, "align_of(float32_t)")
  assert_eq(mana.ffi.align_of(float64_t), 8, "align_of(float64_t)")
  assert_eq(mana.ffi.align_of(color_t), 4, "align_of(enum color)")

  -- Pointer / size_t alignment is platform-dependent (4 or 8)
  local ptr_align = mana.ffi.align_of(void_ptr_t)
  assert_true(ptr_align == 4 or ptr_align == 8, "align_of(void*) is 4 or 8")
  assert_eq(mana.ffi.align_of(size_t), ptr_align, "align_of(size_t) matches pointer align on this ABI")
  assert_eq(mana.ffi.align_of(void_ptr_t), mana.ffi.static_size_of(void_ptr_t), "align_of(void*) == sizeof(void*)")

  -- Array alignment equals element alignment
  local arr4_t = mana.ffi.ctype("types", "int32_t[4]")
  local arr8_t = mana.ffi.ctype("types", "int8_t[8]")
  local arr_pt_t = mana.ffi.ctype("types", "struct point2[2]")
  assert_eq(mana.ffi.align_of(arr4_t), 4, "align_of(int32_t[4]) == align_of(int32_t)")
  assert_eq(mana.ffi.align_of(arr8_t), 1, "align_of(int8_t[8]) == align_of(int8_t)")
  assert_eq(mana.ffi.align_of(arr_pt_t), mana.ffi.align_of(point2_t), "align_of(struct point2[2]) == align_of(struct point2)")

  -- Struct / union alignments (max of members under C layout)
  assert_eq(mana.ffi.align_of(point2_t), 4, "align_of(struct point2)")
  assert_eq(mana.ffi.align_of(rect_t), 4, "align_of(struct rect)")
  assert_eq(mana.ffi.align_of(nested_t), 4, "align_of(struct nested)")
  assert_eq(mana.ffi.align_of(i32f32_t), 4, "align_of(union i32f32)")
  assert_eq(mana.ffi.align_of(multi_t), 8, "align_of(union multi)")
  assert_eq(mana.ffi.align_of(packed_t), 4, "align_of(struct packed_like)")
  assert_eq(mana.ffi.align_of(with_array_t), 4, "align_of(struct with_array)")
  assert_eq(mana.ffi.align_of(pad_char_int_t), 4, "align_of(struct pad_char_int)")
  assert_eq(mana.ffi.align_of(pad_char_ptr_t), ptr_align, "align_of(struct pad_char_ptr)")
  assert_eq(mana.ffi.align_of(pad_trailing_t), 4, "align_of(struct pad_trailing)")
  assert_eq(mana.ffi.align_of(pad_two_chars_t), 1, "align_of(struct pad_two_chars)")
  assert_eq(mana.ffi.align_of(pad_char_short_int_t), 4, "align_of(struct pad_char_short_int)")
  assert_eq(mana.ffi.align_of(pad_nested_inner_t), 4, "align_of(struct pad_nested_inner)")
  assert_eq(mana.ffi.align_of(pad_nested_outer_t), 4, "align_of(struct pad_nested_outer)")
  assert_eq(mana.ffi.align_of(pad_only_char_t), 1, "align_of(struct pad_only_char)")
  assert_eq(mana.ffi.align_of(pad_union_small_t), 1, "align_of(union pad_union_small)")
  assert_eq(mana.ffi.align_of(pad_union_char_int_t), 4, "align_of(union pad_union_char_int)")
  assert_eq(mana.ffi.align_of(pad_array_member_t), 4, "align_of(struct pad_array_member)")
  assert_eq(mana.ffi.align_of(sigval_t), ptr_align, "align_of(union sigval)")
  assert_true(mana.ffi.align_of(timespec_t) >= 4, "align_of(struct timespec) >= 4")
  assert_eq(mana.ffi.align_of(with_ptr_t), ptr_align, "align_of(struct with_ptr)")

  -- offset_of: basic struct fields
  assert_eq(mana.ffi.offset_of(point2_t, "x"), 0, "offset_of(point2, x)")
  assert_eq(mana.ffi.offset_of(point2_t, "y"), 4, "offset_of(point2, y)")

  -- offset_of with internal padding
  assert_eq(mana.ffi.offset_of(pad_char_int_t, "a"), 0, "offset_of(pad_char_int, a)")
  assert_eq(mana.ffi.offset_of(pad_char_int_t, "b"), 4, "offset_of(pad_char_int, b)")

  assert_eq(mana.ffi.offset_of(pad_char_short_int_t, "a"), 0, "offset_of(pad_char_short_int, a)")
  assert_eq(mana.ffi.offset_of(pad_char_short_int_t, "b"), 2, "offset_of(pad_char_short_int, b)")
  assert_eq(mana.ffi.offset_of(pad_char_short_int_t, "c"), 4, "offset_of(pad_char_short_int, c)")

  -- packed_like under standard C layout (not packed): a@0, b@2, c@4
  assert_eq(mana.ffi.offset_of(packed_t, "a"), 0, "offset_of(packed_like, a)")
  assert_eq(mana.ffi.offset_of(packed_t, "b"), 2, "offset_of(packed_like, b)")
  assert_eq(mana.ffi.offset_of(packed_t, "c"), 4, "offset_of(packed_like, c)")

  -- Nested struct member (named nested field is not flattened)
  assert_eq(mana.ffi.offset_of(rect_t, "origin"), 0, "offset_of(rect, origin)")
  assert_eq(mana.ffi.offset_of(rect_t, "width"), 8, "offset_of(rect, width)")
  assert_eq(mana.ffi.offset_of(rect_t, "height"), 12, "offset_of(rect, height)")
  assert_eq(mana.ffi.offset_of(nested_t, "r"), 0, "offset_of(nested, r)")
  assert_eq(mana.ffi.offset_of(nested_t, "tag"), 16, "offset_of(nested, tag)")

  -- Nested pad structs
  assert_eq(mana.ffi.offset_of(pad_nested_inner_t, "x"), 0, "offset_of(pad_nested_inner, x)")
  assert_eq(mana.ffi.offset_of(pad_nested_inner_t, "y"), 4, "offset_of(pad_nested_inner, y)")
  assert_eq(mana.ffi.offset_of(pad_nested_outer_t, "a"), 0, "offset_of(pad_nested_outer, a)")
  assert_eq(mana.ffi.offset_of(pad_nested_outer_t, "b"), 4, "offset_of(pad_nested_outer, b)")

  -- Trailing padding: field offsets still correct
  assert_eq(mana.ffi.offset_of(pad_trailing_t, "a"), 0, "offset_of(pad_trailing, a)")
  assert_eq(mana.ffi.offset_of(pad_trailing_t, "b"), 4, "offset_of(pad_trailing, b)")
  assert_eq(mana.ffi.offset_of(pad_two_chars_t, "a"), 0, "offset_of(pad_two_chars, a)")
  assert_eq(mana.ffi.offset_of(pad_two_chars_t, "b"), 1, "offset_of(pad_two_chars, b)")
  assert_eq(mana.ffi.offset_of(pad_only_char_t, "a"), 0, "offset_of(pad_only_char, a)")

  -- Array member
  assert_eq(mana.ffi.offset_of(with_array_t, "len"), 0, "offset_of(with_array, len)")
  assert_eq(mana.ffi.offset_of(with_array_t, "data"), 4, "offset_of(with_array, data)")
  assert_eq(mana.ffi.offset_of(pad_array_member_t, "a"), 0, "offset_of(pad_array_member, a)")
  assert_eq(mana.ffi.offset_of(pad_array_member_t, "vals"), 4, "offset_of(pad_array_member, vals)")

  -- Pointer field offset depends on pointer size
  assert_eq(mana.ffi.offset_of(pad_char_ptr_t, "a"), 0, "offset_of(pad_char_ptr, a)")
  assert_eq(mana.ffi.offset_of(pad_char_ptr_t, "p"), ptr_align, "offset_of(pad_char_ptr, p)")
  assert_eq(mana.ffi.offset_of(with_ptr_t, "values"), 0, "offset_of(with_ptr, values)")
  assert_eq(mana.ffi.offset_of(with_ptr_t, "count"), ptr_align, "offset_of(with_ptr, count)")

  -- Union members all start at offset 0
  assert_eq(mana.ffi.offset_of(i32f32_t, "i"), 0, "offset_of(union i32f32, i)")
  assert_eq(mana.ffi.offset_of(i32f32_t, "f"), 0, "offset_of(union i32f32, f)")
  assert_eq(mana.ffi.offset_of(multi_t, "i32"), 0, "offset_of(union multi, i32)")
  assert_eq(mana.ffi.offset_of(multi_t, "i64"), 0, "offset_of(union multi, i64)")
  assert_eq(mana.ffi.offset_of(multi_t, "d"), 0, "offset_of(union multi, d)")
  assert_eq(mana.ffi.offset_of(multi_t, "bytes"), 0, "offset_of(union multi, bytes)")
  assert_eq(mana.ffi.offset_of(pad_union_char_int_t, "c"), 0, "offset_of(union pad_union_char_int, c)")
  assert_eq(mana.ffi.offset_of(pad_union_char_int_t, "i"), 0, "offset_of(union pad_union_char_int, i)")
  assert_eq(mana.ffi.offset_of(sigval_t, "sival_int"), 0, "offset_of(union sigval, sival_int)")
  assert_eq(mana.ffi.offset_of(sigval_t, "sival_ptr"), 0, "offset_of(union sigval, sival_ptr)")

  -- timespec layout: tv_sec at 0, tv_nsec after time_t
  assert_eq(mana.ffi.offset_of(timespec_t, "tv_sec"), 0, "offset_of(timespec, tv_sec)")
  assert_eq(mana.ffi.offset_of(timespec_t, "tv_nsec"), time_t_size, "offset_of(timespec, tv_nsec)")

  -- Consistency checks: offset_of is within sizeof, and padded fields remain usable
  do
    assert_true(mana.ffi.offset_of(point2_t, "y") + 4 <= mana.ffi.static_size_of(point2_t), "offset_of(y)+sizeof(int) <= sizeof(point2)")
    assert_true(mana.ffi.offset_of(pad_char_int_t, "b") + 4 <= mana.ffi.static_size_of(pad_char_int_t), "offset_of(b)+sizeof(int) <= sizeof(pad_char_int)")
    assert_true(mana.ffi.offset_of(nested_t, "tag") + 4 <= mana.ffi.static_size_of(nested_t), "offset_of(tag)+sizeof(int) <= sizeof(nested)")
    assert_eq(mana.ffi.offset_of(point2_t, "y") % mana.ffi.align_of(int32_t), 0, "field y is naturally aligned")
    assert_eq(mana.ffi.offset_of(pad_char_int_t, "b") % mana.ffi.align_of(int32_t), 0, "padded int field is naturally aligned")
  end

  do
    local pci = mana.ffi.cdata(pad_char_int_t)
    mana.ffi.struct_new_index(pci, "a", i32(0x7f))
    mana.ffi.struct_new_index(pci, "b", i32(0x12345678))
    assert_eq(mana.ffi.offset_of(pad_char_int_t, "b"), 4, "padding puts int at offset 4")
    assert_eq(mana.ffi.struct_index(pci, "b"), 0x12345678, "pad_char_int.b still readable")
  end

  do
    assert_fails("FfiAlignofMissingArg", mana.ffi.align_of)
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, 123)
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, "int32_t")
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, true)
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, {})
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, function() end)
    -- CData is not accepted (unlike sizeof); only CType
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, mana.ffi.cdata(int32_t))
    assert_fails("FfiAlignofBadArg", mana.ffi.align_of, mana.ffi.C.libc.abs)

    -- mana.ffi.offset_of
    local arr_t = mana.ffi.ctype("types", "int32_t[4]")
    local fn_t = mana.ffi.ctype("types", "int_func_t")

    assert_fails("FfiOffsetofMissingArgs", mana.ffi.offset_of)
    assert_fails("FfiOffsetofMissingArgs", mana.ffi.offset_of, point2_t)
    assert_fails("FfiOffsetofMissingArgs", mana.ffi.offset_of, int32_t)

    assert_fails("FfiOffsetofFieldExpectedString", mana.ffi.offset_of, point2_t, 0)
    assert_fails("FfiOffsetofFieldExpectedString", mana.ffi.offset_of, point2_t, true)
    assert_fails("FfiOffsetofFieldExpectedString", mana.ffi.offset_of, point2_t, {})
    assert_fails("FfiOffsetofFieldExpectedString", mana.ffi.offset_of, point2_t, point2_t)
    assert_fails("FfiOffsetofFieldExpectedString", mana.ffi.offset_of, point2_t, function() end)

    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, 123, "x")
    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, "struct point", "x")
    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, true, "x")
    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, {}, "x")
    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, mana.ffi.cdata(point2_t), "x")
    assert_fails("FfiOffsetofBadArg", mana.ffi.offset_of, mana.ffi.C.libc.abs, "x")

    -- offset_of only for struct/union
    assert_fails("FfiOffsetofNotRecord", mana.ffi.offset_of, int32_t, "x")
    assert_fails("FfiOffsetofNotRecord", mana.ffi.offset_of, int32_ptr_t, "x")
    assert_fails("FfiOffsetofNotRecord", mana.ffi.offset_of, arr_t, "x")
    assert_fails("FfiOffsetofNotRecord", mana.ffi.offset_of, color_t, "COLOR_RED")
    assert_fails("FfiOffsetofNotRecord", mana.ffi.offset_of, fn_t, "x")

    -- unknown field names
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, point2_t, "z")
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, point2_t, "")
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, point2_t, "nope")
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, i32f32_t, "missing")
    -- nested field names are not flattened for named members
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, rect_t, "x")
    assert_fails("FfiOffsetofFieldNotFound", mana.ffi.offset_of, rect_t, "y")
  end

  io.stderr:write("[ok] align_of / offset_of (scalars, structs, unions, padding, nested)\n")
end
