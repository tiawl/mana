dofile("../common.lua")

function build:testSuite()
  -- ffi.ptrcast: ffi.NULL -> NULL pointer of various pointer types
  -- (Lua nil is rejected; use the explicit ffi.NULL sentinel.)
  local p_void = ffi.ptrcast(void_ptr_t, ffi.NULL)
  assert_true(cval(p_void) == nil, "cast(ffi.NULL, void*) is NULL")
  local p_char = ffi.ptrcast(char_ptr_t, ffi.NULL)
  assert_true(cval(p_char) == nil, "cast(ffi.NULL, char*) is NULL")
  local p_u8 = ffi.ptrcast(uint8_ptr_t, ffi.NULL)
  assert_true(cval(p_u8) == nil, "cast(ffi.NULL, uint8_t*) is NULL")

  -- Number -> integer cdata of various widths
  local i8 = ffi.intcast(int8_t, 0x7F)
  assert_eq(ffi.unwrap(i8), 127, "cast number -> int8_t max")
  local i8n = ffi.intcast(int8_t, -1)
  assert_eq(ffi.unwrap(i8n), -1, "cast number -> int8_t -1")
  local i8_wrap = ffi.intcast(int8_t, 0x180)  -- 384 -> low 8 bits = 0x80 = -128 as signed
  local i8_val = ffi.unwrap(i8_wrap)
  assert_true(i8_val == -128 or i8_val == 128, "cast number truncates to int8_t")

  local i32c = ffi.intcast(int32_t, 0x11223344)
  assert_eq(ffi.unwrap(i32c), 0x11223344, "cast number -> int32_t")
  local i32neg = ffi.intcast(int32_t, -42)
  assert_eq(ffi.unwrap(i32neg), -42, "cast number -> int32_t negative")

  local u64c = ffi.intcast(uint64_t, 0)
  assert_eq(ffi.unwrap(u64c), 0, "cast 0 -> uint64_t")
  local i64c = ffi.intcast(int64_t, -1)
  assert_eq(ffi.unwrap(i64c), -1, "cast -1 -> int64_t")

  -- Array cdata -> pointer (address of first element)
  local arr = u8_arr(4)
  ffi.arrnewindex(arr, 0, i32(10))
  ffi.arrnewindex(arr, 1, i32(20))
  ffi.arrnewindex(arr, 2, i32(30))
  ffi.arrnewindex(arr, 3, i32(40))
  local arr_p = ffi.ptrcast(uint8_ptr_t, ffi.addressof(arr))
  assert_eq(pget(arr_p, 0), 10, "cast(array)[0]")
  assert_eq(pget(arr_p, 3), 40, "cast(array)[3]")
  pset(arr_p, 1, i32(99))
  assert_eq(ffi.arrindex(arr, 1), 99, "cast(array) shares storage with original")

  -- Pointer -> pointer of different element type (reinterpret)
  local as_i32p = ffi.ptrcast(int32_ptr_t, ffi.addressof(arr))
  assert_true(as_i32p ~= nil, "cast uint8 array view as int32_t*")

  -- Integer cdata -> byte view (endian-dependent content, just check round-trip size)
  local word = i32_arr(1)
  ffi.arrnewindex(word, 0, i32(0x0A0B0C0D))
  local bytes = ffi.ptrcast(uint8_ptr_t, ffi.addressof(word))
  local sum = cval(pget(bytes, 0)) + cval(pget(bytes, 1)) + cval(pget(bytes, 2)) + cval(pget(bytes, 3))
  assert_eq(sum, 0x0A + 0x0B + 0x0C + 0x0D, "cast int32 view as bytes (sum)")

  -- Struct -> pointer to first member / void*
  local pt = ffi.cdata(point2_t)
  ffi.structnewindex(pt, "x", i32(5))
  ffi.structnewindex(pt, "y", i32(9))
  local pt_bytes = ffi.ptrcast(uint8_ptr_t, ffi.addressof(pt))
  assert_true(pt_bytes ~= nil, "cast struct -> uint8_t*")
  local pt_void = ffi.ptrcast(void_ptr_t, ffi.addressof(pt))
  assert_true(pt_void ~= nil, "cast struct -> void*")
  -- round-trip: void* back to struct pointer and read fields via byte copy
  local pt2 = ffi.cdata(point2_t)
  ffi.call(ffi.C.libc.memcpy, ffi.addressof(pt2), pt_void, sz(ffi.staticsizeof(point2_t)))
  assert_eq(ffi.structindex(pt2, "x"), 5, "cast struct->void*->memcpy preserves .x")
  assert_eq(ffi.structindex(pt2, "y"), 9, "cast struct->void*->memcpy preserves .y")

  -- Same-size reinterpret: int32 <-> float bits
  local fbits = i32_arr(1)
  ffi.arrnewindex(fbits, 0, i32(0x3F800000))  -- 1.0f
  local as_float_p = ffi.ptrcast(float32_ptr_t, ffi.addressof(fbits))
  assert_near(pget(as_float_p, 0), 1.0, 1e-6, "cast int32 bits -> float 1.0")

  -- Cast pointer obtained from malloc / free path
  local raw = ffi.call(ffi.C.libc.malloc, sz(16))
  assert_true(raw ~= nil, "malloc for cast test")
  local raw_u8 = ffi.ptrcast(uint8_ptr_t, raw)
  for i = 0, 15 do pset(raw_u8, i, u8(i)) end
  assert_eq(pget(raw_u8, 15), 15, "cast(malloc) write/read")
  ffi.call(ffi.C.libc.free, raw)

  -- Cast of scalar cdata (non-array) to pointer yields address of the scalar
  local scalar = ffi.intcast(int32_t, 0x55AA55AA)
  local scalar_p = ffi.ptrcast(int32_ptr_t, ffi.addressof(scalar))
  assert_eq(pget(scalar_p, 0), 0x55AA55AA, "cast(scalar cdata) -> pointer to it")
  pset(scalar_p, 0, i32(7))
  assert_eq(ffi.unwrap(scalar), 7, "write through casted scalar pointer")

  -- Identity-ish: cast pointer to same pointer type
  local id_buf = char_arr(16)
  ffi.call(ffi.C.libc.strcpy, ffi.addressof(id_buf), cstr("identity"))
  local p1 = ffi.ptrcast(char_ptr_t, ffi.addressof(id_buf))
  local p2 = ffi.ptrcast(char_ptr_t, p1)
  assert_eq(ffi.stringfromptr(p2), ffi.stringfromptr(p1), "cast pointer -> same pointer type")
  assert_eq(ffi.stringfromptr(p2), "identity", "cast pointer identity content")

  -- Zero integer cast
  local z = ffi.intcast(int32_t, 0)
  assert_eq(ffi.unwrap(z), 0, "cast 0 -> int32")

  print("[ok] ffi.ptrcast edge cases")
end
