dofile("../common.lua")

function build:testSuite()
  local is32 = mana.ffi.abi("32bit")
  local is64 = mana.ffi.abi("64bit")
  assert_true(type(is32) == "boolean", "abi 32bit is boolean")
  assert_true(type(is64) == "boolean", "abi 64bit is boolean")
  -- exactly one of 32bit / 64bit should be true on normal hosts
  assert_true(is32 ~= is64, "abi 32bit xor 64bit")
  assert_true((is32 and mana.ffi.static_size_of(void_ptr_t) == 4) or (is64 and mana.ffi.static_size_of(void_ptr_t) == 8),
    "abi bitness matches pointer size")

  local is_le = mana.ffi.abi("le")
  local is_be = mana.ffi.abi("be")
  assert_true(type(is_le) == "boolean", "abi le is boolean")
  assert_true(type(is_be) == "boolean", "abi be is boolean")
  assert_true(is_le ~= is_be, "abi le xor be")

  -- fpu / softfp / hardfp / eabi / win are booleans (values target-dependent)
  assert_true(type(mana.ffi.abi("fpu")) == "boolean", "abi fpu boolean")
  assert_true(type(mana.ffi.abi("softfp")) == "boolean", "abi softfp boolean")
  assert_true(type(mana.ffi.abi("hardfp")) == "boolean", "abi hardfp boolean")
  assert_true(type(mana.ffi.abi("eabi")) == "boolean", "abi eabi boolean")
  assert_true(type(mana.ffi.abi("win")) == "boolean", "abi win boolean")

  -- unknown param -> false
  assert_eq(mana.ffi.abi("not-a-real-abi-flag"), false, "abi unknown -> false")
  assert_eq(mana.ffi.abi(""), false, "abi empty string -> false")

  -- consistency: softfp and hardfp should be opposites on typical targets
  -- (not strictly required by the API, but document observed relationship)
  local soft = mana.ffi.abi("softfp")
  local hard = mana.ffi.abi("hardfp")
  assert_true(type(soft) == "boolean" and type(hard) == "boolean", "soft/hard are bools")

  -- fpu should track the same soft/hard distinction on common desktops
  local has_fpu = mana.ffi.abi("fpu")
  assert_true(type(has_fpu) == "boolean", "abi fpu is boolean")
  -- on soft-float targets fpu is false; on hard-float it is true
  if soft then
    assert_eq(has_fpu, false, "softfp target reports fpu=false")
    assert_eq(hard, false, "softfp target reports hardfp=false")
  else
    assert_eq(has_fpu, true, "hardfp target reports fpu=true")
    assert_eq(hard, true, "hardfp target reports hardfp=true")
  end

  -- case sensitivity: LuaJIT/mana treat param as exact match
  assert_eq(mana.ffi.abi("LE"), false, "abi LE (wrong case) -> false")
  assert_eq(mana.ffi.abi("32Bit"), false, "abi 32Bit (wrong case) -> false")
  assert_eq(mana.ffi.abi("Win"), false, "abi Win (wrong case) -> false")

  -- whitespace / near-misses are not accepted
  assert_eq(mana.ffi.abi(" 32bit"), false, "abi leading space -> false")
  assert_eq(mana.ffi.abi("32bit "), false, "abi trailing space -> false")
  assert_eq(mana.ffi.abi("64-bit"), false, "abi hyphenated 64-bit -> false")

  -- win is false on non-Windows (mana is Linux-only today)
  assert_eq(mana.ffi.abi("win"), false, "abi win is false on Linux")

  -- repeated queries are stable
  assert_eq(mana.ffi.abi("64bit"), is64, "abi 64bit stable")
  assert_eq(mana.ffi.abi("le"), is_le, "abi le stable")

  io.stderr:write("[ok] mana.ffi.abi edge cases\n")

  do
    assert_fails("FfiAbiMissingArg", mana.ffi.abi)
    -- non-string argument
    assert_fails("FfiAbiBadArg", mana.ffi.abi, 42)
    assert_fails("FfiAbiBadArg", mana.ffi.abi, 0)
    assert_fails("FfiAbiBadArg", mana.ffi.abi, true)
    assert_fails("FfiAbiBadArg", mana.ffi.abi, false)
    assert_fails("FfiAbiBadArg", mana.ffi.abi, {})
    assert_fails("FfiAbiBadArg", mana.ffi.abi, function() end)
    assert_fails("FfiAbiBadArg", mana.ffi.abi, nil)
    -- cdata / ctype as param
    assert_fails("FfiAbiBadArg", mana.ffi.abi, int32_t)
    do
      local ic = (function()
        return i32(0)
      end)()
      assert_fails("FfiAbiBadArg", mana.ffi.abi, ic)
    end
  end
  io.stderr:write("[ok] mana.ffi.abi error cases\n")
end
