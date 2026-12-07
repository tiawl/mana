dofile("../common.lua")

function build:testSuite()
  -- number_from_int on every integer / bool width
  do
    assert_eq(ffi.number_from_int(i8(-128)), -128, "number_from_int int8 min")
    assert_eq(ffi.number_from_int(i8(127)), 127, "number_from_int int8 max")
    assert_eq(ffi.number_from_int(i16(-32768)), -32768, "number_from_int int16 min")
    assert_eq(ffi.number_from_int(i16(32767)), 32767, "number_from_int int16 max")
    assert_eq(ffi.number_from_int(i32(-2147483648)), -2147483648, "number_from_int int32 min")
    assert_eq(ffi.number_from_int(i32(2147483647)), 2147483647, "number_from_int int32 max")
    assert_eq(ffi.number_from_int(i(0)), 0, "number_from_int zero")
    assert_eq(ffi.number_from_int(i(-1)), -1, "number_from_int -1")
    assert_eq(ffi.number_from_int(u8(255)), 255, "number_from_int uint8 max")
    assert_eq(ffi.number_from_int(u8(0)), 0, "number_from_int uint8 zero")
    assert_eq(ffi.number_from_int(u32(0xFFFFFFFF)), 4294967295, "number_from_int uint32 max")
    -- bool as integer
    local b1 = ffi.int_cast(bool_t, 1)
    local b0 = ffi.int_cast(bool_t, 0)
    assert_eq(ffi.number_from_int(b1), 1, "number_from_int bool true")
    assert_eq(ffi.number_from_int(b0), 0, "number_from_int bool false")
    -- char (may be signed or unsigned depending on platform)
    local c_a = ch(string.byte("A"))
    assert_eq(ffi.number_from_int(c_a), string.byte("A"), "number_from_int char 'A'")
    io.stderr:write("[ok] number_from_int positive edge cases\n")
  end

  -- number_from_float on float / double
  do
    assert_near(ffi.number_from_float(f32(0.0)), 0.0, 1e-7, "number_from_float 0.0f")
    assert_near(ffi.number_from_float(f32(1.0)), 1.0, 1e-7, "number_from_float 1.0f")
    assert_near(ffi.number_from_float(f32(-3.5)), -3.5, 1e-6, "number_from_float -3.5f")
    assert_near(ffi.number_from_float(f32(1.0e-30)), 1.0e-30, 1e-36, "number_from_float tiny float")
    assert_near(ffi.number_from_float(d(0.0)), 0.0, 1e-15, "number_from_float 0.0")
    assert_near(ffi.number_from_float(d(3.141592653589793)), 3.141592653589793, 1e-12, "number_from_float pi")
    assert_near(ffi.number_from_float(d(-2.5e10)), -2.5e10, 1e-3, "number_from_float large negative")
    -- NaN / Inf: just ensure conversion does not crash and yields a number
    local nan_cd = d(0.0 / 0.0)
    local inf_cd = d(1.0 / 0.0)
    local nval = ffi.number_from_float(nan_cd)
    local ival = ffi.number_from_float(inf_cd)
    assert_true(type(nval) == "number", "number_from_float NaN is number")
    assert_true(nval ~= nval, "number_from_float NaN is NaN")
    assert_true(type(ival) == "number" and ival == math.huge, "number_from_float +Inf")
    io.stderr:write("[ok] number_from_float positive edge cases\n")
  end

  -- bool_from_int (exactly 0 / 1)
  do
    assert_eq(ffi.bool_from_int(i32(0)), false, "bool_from_int 0 -> false")
    assert_eq(ffi.bool_from_int(i32(1)), true, "bool_from_int 1 -> true")
    assert_eq(ffi.bool_from_int(i(0)), false, "bool_from_int int 0")
    assert_eq(ffi.bool_from_int(i(1)), true, "bool_from_int int 1")
    assert_eq(ffi.bool_from_int(u8(0)), false, "bool_from_int uint8 0")
    assert_eq(ffi.bool_from_int(u8(1)), true, "bool_from_int uint8 1")
    local b1 = ffi.int_cast(bool_t, 1)
    local b0 = ffi.int_cast(bool_t, 0)
    assert_eq(ffi.bool_from_int(b1), true, "bool_from_int bool true")
    assert_eq(ffi.bool_from_int(b0), false, "bool_from_int bool false")
    io.stderr:write("[ok] bool_from_int positive edge cases\n")
  end

  -- bool_from_float (exactly 0.0 / 1.0)
  do
    assert_eq(ffi.bool_from_float(f32(0.0)), false, "bool_from_float 0.0f")
    assert_eq(ffi.bool_from_float(f32(1.0)), true, "bool_from_float 1.0f")
    assert_eq(ffi.bool_from_float(d(0.0)), false, "bool_from_float 0.0")
    assert_eq(ffi.bool_from_float(d(1.0)), true, "bool_from_float 1.0")
    -- -0.0 is still zero
    assert_eq(ffi.bool_from_float(f32(-0.0)), false, "bool_from_float -0.0f")
    assert_eq(ffi.bool_from_float(d(-0.0)), false, "bool_from_float -0.0")
    io.stderr:write("[ok] bool_from_float positive edge cases\n")
  end

  -- nil_from_nullptr
  do
    assert_eq(ffi.nil_from_nullptr(ffi.NULL), nil, "nil_from_nullptr NULL")
    local null_void = ffi.ptr_cast(void_ptr_t, ffi.NULL)
    assert_eq(ffi.nil_from_nullptr(null_void), nil, "nil_from_nullptr typed null void*")
    local null_int = ffi.ptr_cast(int32_ptr_t, ffi.NULL)
    assert_eq(ffi.nil_from_nullptr(null_int), nil, "nil_from_nullptr typed null int*")
  end

  io.stderr:write("[ok] ffi.bool_from_float/int ffi.nil_from_nullptr ffi.number_from_float/int edge cases\n")

  do
    assert_fails("FfiNumberFromIntMissingArg", ffi.number_from_int)
    assert_fails("FfiNumberFromIntBadArg", ffi.number_from_int, 123)
    assert_fails("FfiNumberFromIntBadArg", ffi.number_from_int, int32_t)
    assert_fails("FfiNumberFromIntBadArg", ffi.number_from_int, "x")
    assert_fails("FfiNumberFromIntBadArg", ffi.number_from_int, true)
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, ffi.C.libc.abs)
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, ffi.C.libc.strlen)

    assert_fails("FfiNumberFromFloatMissingArg", ffi.number_from_float)
    assert_fails("FfiNumberFromFloatBadArg", ffi.number_from_float, 123)
    assert_fails("FfiNumberFromFloatBadType", ffi.number_from_float, i32(1))

    assert_fails("FfiBoolFromIntMissingArg", ffi.bool_from_int)
    assert_fails("FfiBoolFromIntBadArg", ffi.bool_from_int, 123)
    assert_fails("FfiBoolFromIntBadType", ffi.bool_from_int, ffi.C.libc.abs)

    assert_fails("FfiBoolFromFloatMissingArg", ffi.bool_from_float)
    assert_fails("FfiBoolFromFloatBadArg", ffi.bool_from_float, 123)

    assert_fails("FfiNilFromNullptrMissingArg", ffi.nil_from_nullptr)
    assert_fails("FfiNilFromNullptrBadArg", ffi.nil_from_nullptr, 123)
    assert_fails("FfiNilFromNullptrBadType", ffi.nil_from_nullptr, i32(1))

    io.stderr:write("[ok] ffi.bool_from_float/int ffi.nil_from_nullptr ffi.number_from_float/int error cases\n")
  end

  -- Additional bool_from_float / bool_from_int edge errors
  do
    -- values that are not exactly 0 or 1
    local f2 = f32(2.0)
    local f05 = f32(0.5)
    local fm1 = f32(-1.0)
    assert_fails("FfiBoolFromFloatNotZeroOne", ffi.bool_from_float, f2)
    assert_fails("FfiBoolFromFloatNotZeroOne", ffi.bool_from_float, f05)
    assert_fails("FfiBoolFromFloatNotZeroOne", ffi.bool_from_float, fm1)
    local i2 = i32(2)
    local im1 = i32(-1)
    local i99 = i32(99)
    assert_fails("FfiBoolFromIntNotZeroOne", ffi.bool_from_int, i2)
    assert_fails("FfiBoolFromIntNotZeroOne", ffi.bool_from_int, im1)
    assert_fails("FfiBoolFromIntNotZeroOne", ffi.bool_from_int, i99)
    -- wrong type for bool_from_float
    assert_fails("FfiBoolFromFloatBadType", ffi.bool_from_float, i32(1))
    assert_fails("FfiBoolFromFloatBadType", ffi.bool_from_float, ffi.cdata(point2_t))
    -- unsupported float kind if long double path exists
    local okld, ldv = pcall(function() return ld(1.0) end)
    if okld and ldv then
      local ok2, err = pcall(ffi.bool_from_float, ldv)
      if not ok2 then
        local s = tostring(err)
        assert_true(s == "FfiBoolFromFloatUnsupported" or s == "FfiBoolFromFloatBadType" or s == "FfiBoolFromFloatNotZeroOne",
          "long double bool_from_float error, got " .. s)
      end
    end
    -- number_from_int rejects float / pointer / aggregate
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, f32(1.0))
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, d(1.0))
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, ffi.NULL)
    assert_fails("FfiNumberFromIntBadType", ffi.number_from_int, ffi.cdata(point2_t))
    -- number_from_float rejects integer / pointer / aggregate
    assert_fails("FfiNumberFromFloatBadType", ffi.number_from_float, i32(1))
    assert_fails("FfiNumberFromFloatBadType", ffi.number_from_float, ffi.NULL)
    assert_fails("FfiNumberFromFloatBadType", ffi.number_from_float, ffi.cdata(point2_t))
    -- nil_from_nullptr rejects non-pointer
    assert_fails("FfiNilFromNullptrBadType", ffi.nil_from_nullptr, f32(0.0))
    assert_fails("FfiNilFromNullptrBadType", ffi.nil_from_nullptr, ffi.cdata(point2_t))
    assert_fails("FfiNilFromNullptrBadType", ffi.nil_from_nullptr, ffi.C.libc.abs)
    -- nil_from_nullptr rejects non-null pointer
    local cell = i32(5)
    local p = ffi.address_of(cell)
    assert_fails("LuaFromCDataUnsupportedFfiType", ffi.nil_from_nullptr, p)

    io.stderr:write("[ok] nil_from_nullptr positive edge cases\n")
    io.stderr:write("[ok] bool_from not-zero-one / bad-type\n")
  end

end
