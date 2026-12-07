dofile("../common.lua")

function build:testSuite()
  local red = ffi.enumfromint(color_t, 1)
  assert_true(ffi.iscdata(red), "enumfromint yields cdata")
  assert_eq(ffi.unwrap(ffi.intfromenum(red)), 1, "intfromenum(COLOR_RED) == 1")

  local green = ffi.enumfromint(color_t, 2)
  assert_eq(ffi.unwrap(ffi.intfromenum(green)), 2, "intfromenum(COLOR_GREEN) == 2")

  local blue = ffi.enumfromint(color_t, 4)
  assert_eq(ffi.unwrap(ffi.intfromenum(blue)), 4, "intfromenum(COLOR_BLUE) == 4")

  local alpha = ffi.enumfromint(color_t, 8)
  assert_eq(ffi.unwrap(ffi.intfromenum(alpha)), 8, "intfromenum(COLOR_ALPHA) == 8")

  -- out-of-range / arbitrary integer still constructs an enum cdata
  local weird = ffi.enumfromint(color_t, 0)
  assert_eq(ffi.unwrap(ffi.intfromenum(weird)), 0, "enumfromint(0) round-trip")
  local big = ffi.enumfromint(color_t, 99)
  assert_eq(ffi.unwrap(ffi.intfromenum(big)), 99, "enumfromint(99) round-trip")
  local neg = ffi.enumfromint(color_t, -1)
  assert_eq(ffi.unwrap(ffi.intfromenum(neg)), -1, "enumfromint(-1) round-trip")

  -- enumfromint from integer cdata
  local from_cd = ffi.enumfromint(color_t, ffi.intcast(int32_t, 2))
  assert_eq(ffi.unwrap(ffi.intfromenum(from_cd)), 2, "enumfromint from int cdata")

  -- intfromenum result is integer-typed cdata usable with intcast
  local tag = ffi.intfromenum(red)
  assert_true(ffi.iscdata(tag), "intfromenum yields cdata")
  local tag_as_i8 = ffi.intcast(int8_t, tag)
  assert_eq(ffi.unwrap(tag_as_i8), 1, "intfromenum then intcast")

  print("[ok] ffi.enumfromint / ffi.intfromenum edge cases")
end
