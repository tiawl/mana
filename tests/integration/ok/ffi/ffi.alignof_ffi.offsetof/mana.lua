dofile("../common.lua")

function build:testSuite()
  -- Scalar alignments
  assert_eq(ffi.alignof(int8_t), 1, "alignof(int8_t)")
  assert_eq(ffi.alignof(uint8_t), 1, "alignof(uint8_t)")
  assert_eq(ffi.alignof(char_t), 1, "alignof(char)")
  assert_eq(ffi.alignof(int16_t), 2, "alignof(int16_t)")
  assert_eq(ffi.alignof(uint16_t), 2, "alignof(uint16_t)")
  assert_eq(ffi.alignof(int32_t), 4, "alignof(int32_t)")
  assert_eq(ffi.alignof(uint32_t), 4, "alignof(uint32_t)")
  assert_eq(ffi.alignof(int64_t), 8, "alignof(int64_t)")
  assert_eq(ffi.alignof(uint64_t), 8, "alignof(uint64_t)")
  assert_eq(ffi.alignof(float32_t), 4, "alignof(float32_t)")
  assert_eq(ffi.alignof(float64_t), 8, "alignof(float64_t)")
  assert_eq(ffi.alignof(color_t), 4, "alignof(enum color)")

  -- Pointer / size_t alignment is platform-dependent (4 or 8)
  local ptr_align = ffi.alignof(void_ptr_t)
  assert_true(ptr_align == 4 or ptr_align == 8, "alignof(void*) is 4 or 8")
  assert_eq(ffi.alignof(size_t), ptr_align, "alignof(size_t) matches pointer align on this ABI")
  assert_eq(ffi.alignof(void_ptr_t), ffi.staticsizeof(void_ptr_t), "alignof(void*) == sizeof(void*)")

  -- Array alignment equals element alignment
  local arr4_t = ffi.ctype("types", "int32_t[4]")
  local arr8_t = ffi.ctype("types", "int8_t[8]")
  local arr_pt_t = ffi.ctype("types", "struct point2[2]")
  assert_eq(ffi.alignof(arr4_t), 4, "alignof(int32_t[4]) == alignof(int32_t)")
  assert_eq(ffi.alignof(arr8_t), 1, "alignof(int8_t[8]) == alignof(int8_t)")
  assert_eq(ffi.alignof(arr_pt_t), ffi.alignof(point2_t), "alignof(struct point2[2]) == alignof(struct point2)")

  -- Struct / union alignments (max of members under C layout)
  assert_eq(ffi.alignof(point2_t), 4, "alignof(struct point2)")
  assert_eq(ffi.alignof(rect_t), 4, "alignof(struct rect)")
  assert_eq(ffi.alignof(nested_t), 4, "alignof(struct nested)")
  assert_eq(ffi.alignof(i32f32_t), 4, "alignof(union i32f32)")
  assert_eq(ffi.alignof(multi_t), 8, "alignof(union multi)")
  assert_eq(ffi.alignof(packed_t), 4, "alignof(struct packed_like)")
  assert_eq(ffi.alignof(with_array_t), 4, "alignof(struct with_array)")
  assert_eq(ffi.alignof(pad_char_int_t), 4, "alignof(struct pad_char_int)")
  assert_eq(ffi.alignof(pad_char_ptr_t), ptr_align, "alignof(struct pad_char_ptr)")
  assert_eq(ffi.alignof(pad_trailing_t), 4, "alignof(struct pad_trailing)")
  assert_eq(ffi.alignof(pad_two_chars_t), 1, "alignof(struct pad_two_chars)")
  assert_eq(ffi.alignof(pad_char_short_int_t), 4, "alignof(struct pad_char_short_int)")
  assert_eq(ffi.alignof(pad_nested_inner_t), 4, "alignof(struct pad_nested_inner)")
  assert_eq(ffi.alignof(pad_nested_outer_t), 4, "alignof(struct pad_nested_outer)")
  assert_eq(ffi.alignof(pad_only_char_t), 1, "alignof(struct pad_only_char)")
  assert_eq(ffi.alignof(pad_union_small_t), 1, "alignof(union pad_union_small)")
  assert_eq(ffi.alignof(pad_union_char_int_t), 4, "alignof(union pad_union_char_int)")
  assert_eq(ffi.alignof(pad_array_member_t), 4, "alignof(struct pad_array_member)")
  assert_eq(ffi.alignof(sigval_t), ptr_align, "alignof(union sigval)")
  assert_true(ffi.alignof(timespec_t) >= 4, "alignof(struct timespec) >= 4")
  assert_eq(ffi.alignof(with_ptr_t), ptr_align, "alignof(struct with_ptr)")

  -- offsetof: basic struct fields
  assert_eq(ffi.offsetof(point2_t, "x"), 0, "offsetof(point2, x)")
  assert_eq(ffi.offsetof(point2_t, "y"), 4, "offsetof(point2, y)")

  -- offsetof with internal padding
  assert_eq(ffi.offsetof(pad_char_int_t, "a"), 0, "offsetof(pad_char_int, a)")
  assert_eq(ffi.offsetof(pad_char_int_t, "b"), 4, "offsetof(pad_char_int, b)")

  assert_eq(ffi.offsetof(pad_char_short_int_t, "a"), 0, "offsetof(pad_char_short_int, a)")
  assert_eq(ffi.offsetof(pad_char_short_int_t, "b"), 2, "offsetof(pad_char_short_int, b)")
  assert_eq(ffi.offsetof(pad_char_short_int_t, "c"), 4, "offsetof(pad_char_short_int, c)")

  -- packed_like under standard C layout (not packed): a@0, b@2, c@4
  assert_eq(ffi.offsetof(packed_t, "a"), 0, "offsetof(packed_like, a)")
  assert_eq(ffi.offsetof(packed_t, "b"), 2, "offsetof(packed_like, b)")
  assert_eq(ffi.offsetof(packed_t, "c"), 4, "offsetof(packed_like, c)")

  -- Nested struct member (named nested field is not flattened)
  assert_eq(ffi.offsetof(rect_t, "origin"), 0, "offsetof(rect, origin)")
  assert_eq(ffi.offsetof(rect_t, "width"), 8, "offsetof(rect, width)")
  assert_eq(ffi.offsetof(rect_t, "height"), 12, "offsetof(rect, height)")
  assert_eq(ffi.offsetof(nested_t, "r"), 0, "offsetof(nested, r)")
  assert_eq(ffi.offsetof(nested_t, "tag"), 16, "offsetof(nested, tag)")

  -- Nested pad structs
  assert_eq(ffi.offsetof(pad_nested_inner_t, "x"), 0, "offsetof(pad_nested_inner, x)")
  assert_eq(ffi.offsetof(pad_nested_inner_t, "y"), 4, "offsetof(pad_nested_inner, y)")
  assert_eq(ffi.offsetof(pad_nested_outer_t, "a"), 0, "offsetof(pad_nested_outer, a)")
  assert_eq(ffi.offsetof(pad_nested_outer_t, "b"), 4, "offsetof(pad_nested_outer, b)")

  -- Trailing padding: field offsets still correct
  assert_eq(ffi.offsetof(pad_trailing_t, "a"), 0, "offsetof(pad_trailing, a)")
  assert_eq(ffi.offsetof(pad_trailing_t, "b"), 4, "offsetof(pad_trailing, b)")
  assert_eq(ffi.offsetof(pad_two_chars_t, "a"), 0, "offsetof(pad_two_chars, a)")
  assert_eq(ffi.offsetof(pad_two_chars_t, "b"), 1, "offsetof(pad_two_chars, b)")
  assert_eq(ffi.offsetof(pad_only_char_t, "a"), 0, "offsetof(pad_only_char, a)")

  -- Array member
  assert_eq(ffi.offsetof(with_array_t, "len"), 0, "offsetof(with_array, len)")
  assert_eq(ffi.offsetof(with_array_t, "data"), 4, "offsetof(with_array, data)")
  assert_eq(ffi.offsetof(pad_array_member_t, "a"), 0, "offsetof(pad_array_member, a)")
  assert_eq(ffi.offsetof(pad_array_member_t, "vals"), 4, "offsetof(pad_array_member, vals)")

  -- Pointer field offset depends on pointer size
  assert_eq(ffi.offsetof(pad_char_ptr_t, "a"), 0, "offsetof(pad_char_ptr, a)")
  assert_eq(ffi.offsetof(pad_char_ptr_t, "p"), ptr_align, "offsetof(pad_char_ptr, p)")
  assert_eq(ffi.offsetof(with_ptr_t, "values"), 0, "offsetof(with_ptr, values)")
  assert_eq(ffi.offsetof(with_ptr_t, "count"), ptr_align, "offsetof(with_ptr, count)")

  -- Union members all start at offset 0
  assert_eq(ffi.offsetof(i32f32_t, "i"), 0, "offsetof(union i32f32, i)")
  assert_eq(ffi.offsetof(i32f32_t, "f"), 0, "offsetof(union i32f32, f)")
  assert_eq(ffi.offsetof(multi_t, "i32"), 0, "offsetof(union multi, i32)")
  assert_eq(ffi.offsetof(multi_t, "i64"), 0, "offsetof(union multi, i64)")
  assert_eq(ffi.offsetof(multi_t, "d"), 0, "offsetof(union multi, d)")
  assert_eq(ffi.offsetof(multi_t, "bytes"), 0, "offsetof(union multi, bytes)")
  assert_eq(ffi.offsetof(pad_union_char_int_t, "c"), 0, "offsetof(union pad_union_char_int, c)")
  assert_eq(ffi.offsetof(pad_union_char_int_t, "i"), 0, "offsetof(union pad_union_char_int, i)")
  assert_eq(ffi.offsetof(sigval_t, "sival_int"), 0, "offsetof(union sigval, sival_int)")
  assert_eq(ffi.offsetof(sigval_t, "sival_ptr"), 0, "offsetof(union sigval, sival_ptr)")

  -- timespec layout: tv_sec at 0, tv_nsec after time_t
  assert_eq(ffi.offsetof(timespec_t, "tv_sec"), 0, "offsetof(timespec, tv_sec)")
  assert_eq(ffi.offsetof(timespec_t, "tv_nsec"), time_t_size, "offsetof(timespec, tv_nsec)")

  -- Consistency checks: offsetof is within sizeof, and padded fields remain usable
  do
    assert_true(ffi.offsetof(point2_t, "y") + 4 <= ffi.staticsizeof(point2_t), "offsetof(y)+sizeof(int) <= sizeof(point2)")
    assert_true(ffi.offsetof(pad_char_int_t, "b") + 4 <= ffi.staticsizeof(pad_char_int_t), "offsetof(b)+sizeof(int) <= sizeof(pad_char_int)")
    assert_true(ffi.offsetof(nested_t, "tag") + 4 <= ffi.staticsizeof(nested_t), "offsetof(tag)+sizeof(int) <= sizeof(nested)")
    assert_eq(ffi.offsetof(point2_t, "y") % ffi.alignof(int32_t), 0, "field y is naturally aligned")
    assert_eq(ffi.offsetof(pad_char_int_t, "b") % ffi.alignof(int32_t), 0, "padded int field is naturally aligned")
  end

  do
    local pci = ffi.cdata(pad_char_int_t)
    ffi.structnewindex(pci, "a", i32(0x7f))
    ffi.structnewindex(pci, "b", i32(0x12345678))
    assert_eq(ffi.offsetof(pad_char_int_t, "b"), 4, "padding puts int at offset 4")
    assert_eq(ffi.structindex(pci, "b"), 0x12345678, "pad_char_int.b still readable")
  end

  print("[ok] alignof / offsetof (scalars, structs, unions, padding, nested)")
end
