dofile("../common.lua")

function build:testSuite()
  -- array: element-wise splat from scalar CData of the element type
  local arr = i32_arr(4)
  arr = ffi.arrsplat(ffi.typeof(arr), i32(0))
  assert_eq(ffi.arrindex(arr, 0), 0, "arrsplat zeros [0]")
  assert_eq(ffi.arrindex(arr, 3), 0, "arrsplat zeros [3]")
  arr = ffi.arrsplat(ffi.typeof(arr), i32(0x11))
  assert_eq(ffi.arrindex(arr, 0), 0x11, "arrsplat element 0x11")
  assert_eq(ffi.arrindex(arr, 2), 0x11, "arrsplat element 0x11 mid")

  -- struct: byte-fill
  local s = ffi.cdata(point2_t)
  s = ffi.structsplat(point2_t, 0)
  assert_eq(ffi.structindex(s, "x"), 0, "structsplat zero x")
  assert_eq(ffi.structindex(s, "y"), 0, "structsplat zero y")
  s = ffi.structsplat(point2_t, 0xFF)
  assert_eq(ffi.structindex(s, "x"), -1, "structsplat 0xFF -> all bits 1")
  assert_eq(ffi.structindex(s, "y"), -1, "structsplat 0xFF y")

  -- union: byte-fill
  local un = ffi.cdata(i32f32_t)
  un = ffi.unionsplat(i32f32_t, 0)
  assert_eq(ffi.unionindex(un, "i"), 0, "unionsplat zero")
  un = ffi.unionsplat(i32f32_t, 0x00)
  assert_eq(ffi.unionindex(un, "i"), 0, "unionsplat 0x00")

  -- byte array filled with scalar CData of element type
  local bytes = u8_arr(8)
  bytes = ffi.arrsplat(ffi.typeof(bytes), u8(0x5A))
  for bi = 0, 7 do
    assert_eq(ffi.arrindex(bytes, bi), 0x5A, "arrsplat u8_arr byte " .. tostring(bi))
  end
  bytes = ffi.arrsplat(ffi.typeof(bytes), u8(0))
  for bi = 0, 7 do
    assert_eq(ffi.arrindex(bytes, bi), 0, "arrsplat u8_arr cleared " .. tostring(bi))
  end

  -- value that truncates when stored in u8
  bytes = ffi.arrsplat(ffi.typeof(bytes), u8(0x1FF))
  assert_eq(ffi.arrindex(bytes, 0), 0xFF, "arrsplat u8 truncates to low byte")

  -- negative -> low 8 bits via intcast/u8 path
  bytes = ffi.arrsplat(ffi.typeof(bytes), u8(-1))
  assert_eq(ffi.arrindex(bytes, 0), 0xFF, "arrsplat u8 -1 -> 0xFF")
  assert_eq(ffi.arrindex(bytes, 7), 0xFF, "arrsplat u8 -1 last byte")
  bytes = ffi.arrsplat(ffi.typeof(bytes), u8(-2))
  assert_eq(ffi.arrindex(bytes, 0), 0xFE, "arrsplat u8 -2 -> 0xFE")

  -- nested / larger aggregate: struct with array member (byte-fill)
  local wa = ffi.cdata(with_array_t)
  wa = ffi.structsplat(with_array_t, 0)
  assert_eq(ffi.structindex(wa, "len"), 0, "structsplat with_array len zero")
  for wi = 0, 3 do
    assert_eq(ffi.arrindex(ffi.structindex(wa, "data"), wi), 0, "structsplat with_array data[" .. wi .. "]")
  end
  wa = ffi.structsplat(with_array_t, 0x22)
  assert_eq(ffi.structindex(wa, "len"), 0x22222222, "structsplat with_array len pattern")
  for wi = 0, 3 do
    assert_eq(ffi.arrindex(ffi.structindex(wa, "data"), wi), 0x22222222, "structsplat with_array data pattern " .. wi)
  end

  -- multi-member union: splat fills the whole storage
  local mu = ffi.cdata(multi_t)
  mu = ffi.unionsplat(multi_t, 0)
  assert_eq(ffi.unionindex(mu, "i32"), 0, "unionsplat multi zero i32")
  assert_eq(ffi.unionindex(mu, "i64"), 0, "unionsplat multi zero i64")
  mu = ffi.unionsplat(multi_t, 0xAA)
  -- i32 view of 0xAAAAAAAA
  assert_eq(ffi.unionindex(mu, "i32"), -1431655766, "unionsplat multi 0xAA as signed i32")

  -- single-element array
  local one = i32_arr(1)
  one = ffi.arrsplat(ffi.typeof(one), i32(0x7F))
  assert_eq(ffi.arrindex(one, 0), 0x7F, "arrsplat single-element array")

  -- re-structsplat after partial field write still overwrites everything
  local s2 = ffi.cdata(point2_t)
  ffi.structnewindex(s2, "x", i32(42))
  ffi.structnewindex(s2, "y", i32(99))
  s2 = ffi.structsplat(point2_t, 0)
  assert_eq(ffi.structindex(s2, "x"), 0, "re-structsplat clears prior field writes x")
  assert_eq(ffi.structindex(s2, "y"), 0, "re-structsplat clears prior field writes y")

  -- 1-byte struct
  local only_char = ffi.cdata(pad_only_char_t)
  only_char = ffi.structsplat(pad_only_char_t, 0x41)
  assert_eq(ffi.structindex(only_char, "a"), 0x41, "structsplat 1-byte struct")

  -- vector splat (element-wise from scalar CData)
  local v = ffi.vecsplat(v4si_t, i32(7))
  assert_eq(ffi.vecindex(v, 0), 7, "vecsplat [0]")
  assert_eq(ffi.vecindex(v, 3), 7, "vecsplat [3]")

  print("[ok] ffi.arrsplat / vecsplat / structsplat / unionsplat edge cases")
end
