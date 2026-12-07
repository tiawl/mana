dofile("../common.lua")

function build:testSuite()
  -- NULL
  local null_p = ffi.ptrfromint(void_ptr_t, 0)
  assert_true(cval(null_p) == nil, "ptrfromint(0) is NULL")
  local null_addr = ffi.intfromptr(size_t, null_p)
  assert_eq(ffi.unwrap(null_addr), 0, "intfromptr(NULL) == 0")
  local null_from_nil = ffi.intfromptr(size_t, nil)
  assert_eq(ffi.unwrap(null_from_nil), 0, "intfromptr(nil) == 0")

  -- round-trip through a real allocation
  local buf = ffi.call(ffi.C.libc.malloc, sz(32))
  assert_true(buf ~= nil, "malloc for ptrfromint test")
  local addr_cd = ffi.intfromptr(size_t, buf)
  local addr = ffi.unwrap(addr_cd)
  assert_true(type(addr) == "number" and addr ~= 0, "intfromptr(malloc) non-zero")
  local restored = ffi.ptrfromint(void_ptr_t, addr)
  -- write/read through restored pointer
  local u8p = ffi.ptrcast(uint8_ptr_t, restored)
  pset(u8p, 0, i32(0xAB))
  assert_eq(pget(u8p, 0), 0xAB, "write via ptrfromint-restored pointer")
  -- also from integer cdata
  local restored2 = ffi.ptrfromint(void_ptr_t, addr_cd)
  local u8p2 = ffi.ptrcast(uint8_ptr_t, restored2)
  assert_eq(pget(u8p2, 0), 0xAB, "ptrfromint from int cdata sees same memory")
  ffi.call(ffi.C.libc.free, buf)

  -- intfromptr of a scalar's address
  -- Use a value that fits in signed int32 so unwrap matches the Lua number
  -- (0xDEADBEEF is negative as int32: -559038737).
  local cell = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(cell), i32(0x12345678))
  local cell_p = ffi.addressof(cell)
  local cell_addr = ffi.intfromptr(size_t, cell_p)
  assert_true(ffi.unwrap(cell_addr) ~= 0, "intfromptr(addressof scalar) non-zero")
  local cell_p2 = ffi.ptrfromint(int32_ptr_t, cell_addr)
  assert_eq(pget(cell_p2, 0), 0x12345678, "ptrfromint round-trip scalar address")

  -- High-bit pattern: signed int32 presents 0xDEADBEEF as negative
  local cell_hi = ffi.cdata(int32_t)
  ffi.ptrnewderef(ffi.addressof(cell_hi), i32(0xDEADBEEF))
  local cell_hi_p = ffi.ptrfromint(int32_ptr_t, ffi.intfromptr(size_t, ffi.addressof(cell_hi)))
  assert_eq(pget(cell_hi_p, 0), -559038737, "ptrfromint round-trip signed high-bit pattern")

  -- different integer destination widths for intfromptr
  local a32 = ffi.intfromptr(int32_t, null_p)
  assert_eq(ffi.unwrap(a32), 0, "intfromptr to int32 NULL")
  local a64 = ffi.intfromptr(int64_t, null_p)
  assert_eq(ffi.unwrap(a64), 0, "intfromptr to int64 NULL")

  print("[ok] ffi.ptrfromint / ffi.intfromptr edge cases")
end
