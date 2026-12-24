dofile("../common.lua")

function build:testSuite()
  -- array: element-wise splat from scalar CData of the element type
  local arr = i32_arr(4)
  arr = mana.ffi.arr_splat(mana.ffi.type_of(arr), i32(0))
  assert_eq(mana.ffi.arr_index(arr, 0), 0, "arr_splat zeros [0]")
  assert_eq(mana.ffi.arr_index(arr, 3), 0, "arr_splat zeros [3]")
  arr = mana.ffi.arr_splat(mana.ffi.type_of(arr), i32(0x11))
  assert_eq(mana.ffi.arr_index(arr, 0), 0x11, "arr_splat element 0x11")
  assert_eq(mana.ffi.arr_index(arr, 2), 0x11, "arr_splat element 0x11 mid")

  -- struct: byte-fill
  local s = mana.ffi.cdata(point2_t)
  s = mana.ffi.struct_splat(point2_t, 0)
  assert_eq(mana.ffi.struct_index(s, "x"), 0, "struct_splat zero x")
  assert_eq(mana.ffi.struct_index(s, "y"), 0, "struct_splat zero y")
  s = mana.ffi.struct_splat(point2_t, 0xFF)
  assert_eq(mana.ffi.struct_index(s, "x"), -1, "struct_splat 0xFF -> all bits 1")
  assert_eq(mana.ffi.struct_index(s, "y"), -1, "struct_splat 0xFF y")

  -- union: byte-fill
  local un = mana.ffi.cdata(i32f32_t)
  un = mana.ffi.union_splat(i32f32_t, 0)
  assert_eq(mana.ffi.union_index(un, "i"), 0, "union_splat zero")
  un = mana.ffi.union_splat(i32f32_t, 0x00)
  assert_eq(mana.ffi.union_index(un, "i"), 0, "union_splat 0x00")

  -- byte array filled with scalar CData of element type
  local bytes = u8_arr(8)
  bytes = mana.ffi.arr_splat(mana.ffi.type_of(bytes), u8(0x5A))
  for bi = 0, 7 do
    assert_eq(mana.ffi.arr_index(bytes, bi), 0x5A, "arr_splat u8_arr byte " .. tostring(bi))
  end
  bytes = mana.ffi.arr_splat(mana.ffi.type_of(bytes), u8(0))
  for bi = 0, 7 do
    assert_eq(mana.ffi.arr_index(bytes, bi), 0, "arr_splat u8_arr cleared " .. tostring(bi))
  end

  -- value that truncates when stored in u8
  bytes = mana.ffi.arr_splat(mana.ffi.type_of(bytes), u8(0x1FF))
  assert_eq(mana.ffi.arr_index(bytes, 0), 0xFF, "arr_splat u8 truncates to low byte")

  -- negative -> low 8 bits via int_cast/u8 path
  bytes = mana.ffi.arr_splat(mana.ffi.type_of(bytes), u8(-1))
  assert_eq(mana.ffi.arr_index(bytes, 0), 0xFF, "arr_splat u8 -1 -> 0xFF")
  assert_eq(mana.ffi.arr_index(bytes, 7), 0xFF, "arr_splat u8 -1 last byte")
  bytes = mana.ffi.arr_splat(mana.ffi.type_of(bytes), u8(-2))
  assert_eq(mana.ffi.arr_index(bytes, 0), 0xFE, "arr_splat u8 -2 -> 0xFE")

  -- nested / larger aggregate: struct with array member (byte-fill)
  local wa = mana.ffi.cdata(with_array_t)
  wa = mana.ffi.struct_splat(with_array_t, 0)
  assert_eq(mana.ffi.struct_index(wa, "len"), 0, "struct_splat with_array len zero")
  for wi = 0, 3 do
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(wa, "data"), wi), 0, "struct_splat with_array data[" .. wi .. "]")
  end
  wa = mana.ffi.struct_splat(with_array_t, 0x22)
  assert_eq(mana.ffi.struct_index(wa, "len"), 0x22222222, "struct_splat with_array len pattern")
  for wi = 0, 3 do
    assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(wa, "data"), wi), 0x22222222, "struct_splat with_array data pattern " .. wi)
  end

  -- multi-member union: splat fills the whole storage
  local mu = mana.ffi.cdata(multi_t)
  mu = mana.ffi.union_splat(multi_t, 0)
  assert_eq(mana.ffi.union_index(mu, "i32"), 0, "union_splat multi zero i32")
  assert_eq(mana.ffi.union_index(mu, "i64"), 0, "union_splat multi zero i64")
  mu = mana.ffi.union_splat(multi_t, 0xAA)
  -- i32 view of 0xAAAAAAAA
  assert_eq(mana.ffi.union_index(mu, "i32"), -1431655766, "union_splat multi 0xAA as signed i32")

  -- single-element array
  local one = i32_arr(1)
  one = mana.ffi.arr_splat(mana.ffi.type_of(one), i32(0x7F))
  assert_eq(mana.ffi.arr_index(one, 0), 0x7F, "arr_splat single-element array")

  -- re-struct_splat after partial field write still overwrites everything
  local s2 = mana.ffi.cdata(point2_t)
  mana.ffi.struct_new_index(s2, "x", i32(42))
  mana.ffi.struct_new_index(s2, "y", i32(99))
  s2 = mana.ffi.struct_splat(point2_t, 0)
  assert_eq(mana.ffi.struct_index(s2, "x"), 0, "re-struct_splat clears prior field writes x")
  assert_eq(mana.ffi.struct_index(s2, "y"), 0, "re-struct_splat clears prior field writes y")

  -- 1-byte struct
  local only_char = mana.ffi.cdata(pad_only_char_t)
  only_char = mana.ffi.struct_splat(pad_only_char_t, 0x41)
  assert_eq(mana.ffi.struct_index(only_char, "a"), 0x41, "struct_splat 1-byte struct")

  -- vector splat (element-wise from scalar CData)
  local v = mana.ffi.vec_splat(v4si_t, i32(7))
  assert_eq(mana.ffi.vec_index(v, 0), 7, "vec_splat [0]")
  assert_eq(mana.ffi.vec_index(v, 3), 7, "vec_splat [3]")

  io.stderr:write("[ok] mana.ffi.arr_splat / vec_splat / struct_splat / union_splat edge cases\n")

  do
    assert_fails("FfiArrsplatMissingArgs", mana.ffi.arr_splat)
    assert_fails("FfiVecsplatMissingArgs", mana.ffi.vec_splat)
    assert_fails("FfiStructsplatMissingArgs", mana.ffi.struct_splat)
    assert_fails("FfiUnionsplatMissingArgs", mana.ffi.union_splat)
    assert_fails("FfiArrsplatBadArg", mana.ffi.arr_splat, 42, i32(0))
    assert_fails("FfiVecsplatBadArg", mana.ffi.vec_splat, "x", i32(0))
    assert_fails("FfiStructsplatBadArg", mana.ffi.struct_splat, nil, 0)
    assert_fails("FfiUnionsplatBadArg", mana.ffi.union_splat, {}, 0)
    -- wrong CType kind
    assert_fails("FfiArrsplatUnsupportedFfiType", mana.ffi.arr_splat, int32_t, i32(0))
    assert_fails("FfiVecsplatUnsupportedFfiType", mana.ffi.vec_splat, int32_t, i32(0))
    assert_fails("FfiStructsplatUnsupportedFfiType", mana.ffi.struct_splat, int32_t, 0)
    assert_fails("FfiUnionsplatUnsupportedFfiType", mana.ffi.union_splat, int32_t, 0)
    -- arr_splat requires scalar CData (not Lua number)
    do
      local a = mana.ffi.ctype("types", "int32_t[2]")
      assert_fails("FfiArrsplatBadArg", mana.ffi.arr_splat, a, 0)
      assert_fails("FfiArrsplatBadArg", mana.ffi.arr_splat, a, "x")
      assert_fails("FfiArrsplatBadArg", mana.ffi.arr_splat, a, nil)
    end
    -- struct_splat / union_splat require a Lua number byte
    do
      assert_fails("FfiStructsplatBadArg", mana.ffi.struct_splat, point2_t, "x")
      assert_fails("FfiStructsplatBadArg", mana.ffi.struct_splat, point2_t, nil)
      assert_fails("FfiStructsplatBadArg", mana.ffi.struct_splat, point2_t, i32(0))
      assert_fails("FfiUnionsplatBadArg", mana.ffi.union_splat, i32f32_t, "x")
      assert_fails("FfiUnionsplatBadArg", mana.ffi.union_splat, i32f32_t, i32(0))
    end
  end

  io.stderr:write("[ok] mana.ffi.arr_splat / vec_splat / struct_splat / union_splat error cases\n")
end
