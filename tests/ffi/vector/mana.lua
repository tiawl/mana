dofile("../common.lua")

-- Build a v4si from four Lua integers.
local function make_v4si(a, b, c, d)
  local v = mana.ffi.cdata(v4si_t)
  mana.ffi.vec_new_index(v, 0, i32(a))
  mana.ffi.vec_new_index(v, 1, i32(b))
  mana.ffi.vec_new_index(v, 2, i32(c))
  mana.ffi.vec_new_index(v, 3, i32(d))
  return v
end

-- Build a v4sf from four Lua numbers.
local function make_v4sf(a, b, c, d)
  local v = mana.ffi.cdata(v4sf_t)
  mana.ffi.vec_new_index(v, 0, f32(a))
  mana.ffi.vec_new_index(v, 1, f32(b))
  mana.ffi.vec_new_index(v, 2, f32(c))
  mana.ffi.vec_new_index(v, 3, f32(d))
  return v
end

function build:testSuite()
  -- Existing: sizeof / alignment
  assert_eq(mana.ffi.static_size_of(v4si_t), 16, "sizeof(v4si) == 16")
  assert_eq(mana.ffi.static_size_of(v4sf_t), 16, "sizeof(v4sf) == 16")
  assert_eq(mana.ffi.static_size_of(v8si_t), 32, "sizeof(v8si) == 32")

  -- Existing: element-wise construction & indexing
  local v = make_v4si(10, 20, 30, 40)
  assert_v4si(v, 10, 20, 30, 40, "v4si construct")

  local _f = make_v4sf(1.5, 2.5, 3.5, 4.5)
  assert_near(mana.ffi.vec_index(_f, 0), 1.5, 1e-6, "v4sf[0]")
  assert_near(mana.ffi.vec_index(_f, 3), 4.5, 1e-6, "v4sf[3]")

  -- larger vector
  local w = mana.ffi.cdata(v8si_t)
  for i = 0, 7 do mana.ffi.vec_new_index(w, i, i32(i * 11)) end
  assert_eq(mana.ffi.vec_index(w, 0), 0, "v8si[0]")
  assert_eq(mana.ffi.vec_index(w, 7), 77, "v8si[7]")

  -- vector requires address_of when passed to a void*/typed-pointer parameter
  local buf = char_arr(16)
  mana.ffi.call(mana.ffi.C.libc.memcpy, mana.ffi.address_of(buf), mana.ffi.address_of(v), sz(16))
  local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(buf))
  assert_eq(pget(p, 0), 10, "vector address_of + memcpy round-trip [0]")
  assert_eq(pget(p, 3), 40, "vector address_of + memcpy round-trip [3]")

  assert_eq(mana.ffi.runtime_size_of(v), 16, "sizeof(cdata(v4si))")
  assert_eq(mana.ffi.runtime_size_of(w), 32, "sizeof(cdata(v8si))")

  v = mana.ffi.vec_splat(v4si_t, i32(0))

  -- Native vector arithmetic: positive cases (integer)
  assert_true(type(mana.ffi.vec_add) == "function", "mana.ffi.vec_add is present")
  assert_true(type(mana.ffi.vec_sub) == "function", "mana.ffi.vec_sub is present")
  assert_true(type(mana.ffi.vec_mul) == "function", "mana.ffi.vec_mul is present")
  assert_true(type(mana.ffi.vec_div) == "function", "mana.ffi.vec_div is present")
  assert_true(type(mana.ffi.vec_mod) == "function", "mana.ffi.vec_mod is present")
  assert_true(type(mana.ffi.vec_unm) == "function", "mana.ffi.vec_unm is present")
  assert_true(type(mana.ffi.vec_pow) == "function", "mana.ffi.vec_pow is present")
  assert_true(type(mana.ffi.vec_band) == "function", "mana.ffi.vec_band is present")
  assert_true(type(mana.ffi.vec_bor) == "function", "mana.ffi.vec_bor is present")
  assert_true(type(mana.ffi.vec_bxor) == "function", "mana.ffi.vec_bxor is present")
  assert_true(type(mana.ffi.vec_bnot) == "function", "mana.ffi.vec_bnot is present")
  assert_true(type(mana.ffi.vec_shl) == "function", "mana.ffi.vec_shl is present")
  assert_true(type(mana.ffi.vec_shr) == "function", "mana.ffi.vec_shr is present")

  local a = make_v4si(10, 20, 30, 40)
  local b = make_v4si(1, 2, 3, 4)

  -- vector + vector
  assert_v4si(mana.ffi.vec_add(a, b), 11, 22, 33, 44, "vec_add v+v")
  assert_v4si(mana.ffi.vec_sub(a, b), 9, 18, 27, 36, "vec_sub v-v")
  assert_v4si(mana.ffi.vec_mul(a, b), 10, 40, 90, 160, "vec_mul v*v")
  assert_v4si(mana.ffi.vec_div(a, b), 10, 10, 10, 10, "vec_div v/v")
  assert_v4si(mana.ffi.vec_mod(a, b), 0, 0, 0, 0, "vec_mod v%v")

  -- vector + splatted
  assert_v4si(mana.ffi.vec_add(a, mana.ffi.vec_splat(v4si_t, i32(5))), 15, 25, 35, 45, "vec_add v+scalar")
  assert_v4si(mana.ffi.vec_sub(a, mana.ffi.vec_splat(v4si_t, i32(3))), 7, 17, 27, 37, "vec_sub v-scalar")
  assert_v4si(mana.ffi.vec_mul(a, mana.ffi.vec_splat(v4si_t, i32(2))), 20, 40, 60, 80, "vec_mul v*scalar")
  assert_v4si(mana.ffi.vec_div(a, mana.ffi.vec_splat(v4si_t, i32(10))), 1, 2, 3, 4, "vec_div v/scalar")
  assert_v4si(mana.ffi.vec_mod(a, mana.ffi.vec_splat(v4si_t, i32(7))), 3, 6, 2, 5, "vec_mod v%scalar")

  -- unary
  assert_v4si(mana.ffi.vec_unm(a), -10, -20, -30, -40, "vec_unm")
  assert_v4si(mana.ffi.vec_unm(mana.ffi.vec_unm(a)), 10, 20, 30, 40, "vec_unm twice")

  -- power
  assert_v4si(mana.ffi.vec_pow(make_v4si(2, 3, 4, 5), mana.ffi.vec_splat(v4si_t, i32(2))), 4, 9, 16, 25, "vec_pow v^scalar")
  assert_v4si(mana.ffi.vec_pow(make_v4si(2, 2, 2, 2), make_v4si(0, 1, 2, 3)), 1, 2, 4, 8, "vec_pow v^v")
  assert_v4si(mana.ffi.vec_pow(make_v4si(7, 7, 7, 7), mana.ffi.vec_splat(v4si_t, i32(0))), 1, 1, 1, 1, "vec_pow x^0")
  assert_v4si(mana.ffi.vec_pow(make_v4si(0, 0, 0, 0), mana.ffi.vec_splat(v4si_t, i32(5))), 0, 0, 0, 0, "vec_pow 0^n")

  -- bitwise
  local x = make_v4si(0x0f, 0xf0, 0xff, 0x00)
  local y = make_v4si(0x33, 0x0f, 0xaa, 0xff)
  assert_v4si(mana.ffi.vec_band(x, y), 0x03, 0x00, 0xaa, 0x00, "vec_band")
  assert_v4si(mana.ffi.vec_bor(x, y), 0x3f, 0xff, 0xff, 0xff, "vec_bor")
  assert_v4si(mana.ffi.vec_bxor(x, y), 0x3c, 0xff, 0x55, 0xff, "vec_bxor")
  -- bnot on int32: ~0 = -1, ~(-1) = 0, ~1 = -2, ~(0x7fffffff) = 0x80000000 as signed
  assert_v4si(mana.ffi.vec_bnot(make_v4si(0, -1, 1, 0x7fffffff)), -1, 0, -2, -0x80000000, "vec_bnot")

  -- shifts
  assert_v4si(mana.ffi.vec_shl(make_v4si(1, 2, 3, 4), mana.ffi.vec_splat(v4si_t, i32(1))), 2, 4, 6, 8, "vec_shl by 1")
  assert_v4si(mana.ffi.vec_shl(make_v4si(1, 1, 1, 1), make_v4si(0, 1, 2, 3)), 1, 2, 4, 8, "vec_shl by vector")
  assert_v4si(mana.ffi.vec_shr(make_v4si(8, 16, 32, 64), mana.ffi.vec_splat(v4si_t, i32(1))), 4, 8, 16, 32, "vec_shr by 1")
  -- arithmetic right shift of negative values
  assert_v4si(mana.ffi.vec_shr(make_v4si(-8, -16, -1, -2), mana.ffi.vec_splat(v4si_t, i32(1))), -4, -8, -1, -1, "vec_shr arithmetic")

  -- integer wraparound edge
  local max_i32 = 0x7fffffff
  local min_i32 = -0x80000000
  assert_v4si(mana.ffi.vec_add(make_v4si(max_i32, max_i32, min_i32, min_i32), make_v4si(1, 2, -1, 1)), min_i32, min_i32 + 1, max_i32, min_i32 + 1, "vec_add wraparound")
  assert_v4si(mana.ffi.vec_mul(make_v4si(0x10000, 0x10000, -1, 0), make_v4si(0x10000, 2, -1, 99)), 0, 0x20000, 1, 0, "vec_mul wraparound / zero")

  -- div/mod edge cases that are defined (toward-zero)
  assert_v4si(mana.ffi.vec_div(make_v4si(7, -7, 7, -7), make_v4si(3, 3, -3, -3)), 2, -2, -2, 2, "vec_div toward-zero")
  assert_v4si(mana.ffi.vec_mod(make_v4si(7, -7, 7, -7), make_v4si(3, 3, -3, -3)), 1, -1, 1, -1, "vec_mod sign-of-dividend")

  -- v8si path (longer vector)
  local w1 = mana.ffi.cdata(v8si_t)
  local w2 = mana.ffi.cdata(v8si_t)
  for i = 0, 7 do
    mana.ffi.vec_new_index(w1, i, i32(i + 1))
    mana.ffi.vec_new_index(w2, i, i32(2))
  end
  local wsum = mana.ffi.vec_add(w1, w2)
  for i = 0, 7 do
    assert_eq(mana.ffi.vec_index(wsum, i), i + 3, "v8si vec_add[" .. i .. "]")
  end
  local wprod = mana.ffi.vec_mul(w1, mana.ffi.vec_splat(v8si_t, i32(10)))
  for i = 0, 7 do
    assert_eq(mana.ffi.vec_index(wprod, i), (i + 1) * 10, "v8si vec_mul scalar[" .. i .. "]")
  end

  -- Native vector arithmetic: positive cases (float)
  local fa = make_v4sf(1.0, 2.0, 3.0, 4.0)
  local fb = make_v4sf(0.5, 1.0, 1.5, 2.0)

  assert_v4sf(mana.ffi.vec_add(fa, fb), 1.5, 3.0, 4.5, 6.0, "vec_add float v+v")
  assert_v4sf(mana.ffi.vec_sub(fa, fb), 0.5, 1.0, 1.5, 2.0, "vec_sub float v-v")
  assert_v4sf(mana.ffi.vec_mul(fa, fb), 0.5, 2.0, 4.5, 8.0, "vec_mul float v*v")
  assert_v4sf(mana.ffi.vec_div(fa, fb), 2.0, 2.0, 2.0, 2.0, "vec_div float v/v")
  assert_v4sf(mana.ffi.vec_add(fa, mana.ffi.vec_splat(v4sf_t, f32(1.25))), 2.25, 3.25, 4.25, 5.25, "vec_add float scalar")
  assert_v4sf(mana.ffi.vec_mul(fa, mana.ffi.vec_splat(v4sf_t, f32(0.5))), 0.5, 1.0, 1.5, 2.0, "vec_mul float scalar")
  assert_v4sf(mana.ffi.vec_unm(fa), -1.0, -2.0, -3.0, -4.0, "vec_unm float")
  assert_v4sf(mana.ffi.vec_pow(make_v4sf(2.0, 3.0, 4.0, 5.0), mana.ffi.vec_splat(v4sf_t, f32(2.0))),
    4.0, 9.0, 16.0, 25.0, "vec_pow float")

  -- float mod
  assert_v4sf(mana.ffi.vec_mod(make_v4sf(7.5, -7.5, 7.5, -7.5), mana.ffi.vec_splat(v4sf_t, f32(3.0))), 1.5, -1.5, 1.5, -1.5, "vec_mod float")

  -- typeinfo on vectors
  local ti = mana.ffi.static_type_info(v4si_t)
  assert_eq(ti.kind, "vector", "typeinfo(v4si).kind")
  assert_eq(ti.length, 4, "typeinfo(v4si).length")
  assert_eq(ti.element_size, 4, "typeinfo(v4si).element_size")
  assert_true(ti.element ~= nil, "typeinfo(v4si).element present")

  local ti_sf = mana.ffi.static_type_info(v4sf_t)
  assert_eq(ti_sf.kind, "vector", "typeinfo(v4sf).kind")
  assert_eq(ti_sf.length, 4, "typeinfo(v4sf).length")

  local ti_w = mana.ffi.runtime_type_info(w1)
  assert_eq(ti_w.kind, "vector", "typeinfo(v8si cdata).kind")
  assert_eq(ti_w.length, 8, "typeinfo(v8si cdata).length")

  -- Original operands must not be mutated by arithmetic
  local src = make_v4si(1, 2, 3, 4)
  local _ = mana.ffi.vec_add(src, mana.ffi.vec_splat(v4si_t, i32(10)))
  assert_v4si(src, 1, 2, 3, 4, "vec_add does not mutate lhs")
  _ = mana.ffi.vec_mul(src, src)
  assert_v4si(src, 1, 2, 3, 4, "vec_mul does not mutate lhs")
  _ = mana.ffi.vec_unm(src)
  assert_v4si(src, 1, 2, 3, 4, "vec_unm does not mutate operand")

  io.stderr:write("[ok] C vector types + native vec* arithmetic (positive)\n")

  -- Error cases

  -- Missing arguments
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_add, a)
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_sub)
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_unm)
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_bnot)

  -- Non-vector left operand
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_add, 1, 2)
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_add, i(1), a)
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_unm, i(1))
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_mul, "nope", a)

  -- Length mismatch (v4si vs v8si)
  assert_fails("FfiVecLengthMismatch", mana.ffi.vec_add, a, w1)
  assert_fails("FfiVecLengthMismatch", mana.ffi.vec_sub, w1, a)

  -- Division / modulo by zero (integer)
  assert_fails("FfiVecDivByZero", mana.ffi.vec_div, a, mana.ffi.vec_splat(v4si_t, i32(0)))
  assert_fails("FfiVecDivByZero", mana.ffi.vec_div, a, make_v4si(1, 0, 1, 1))
  assert_fails("FfiVecDivByZero", mana.ffi.vec_mod, a, mana.ffi.vec_splat(v4si_t, i32(0)))
  assert_fails("FfiVecDivByZero", mana.ffi.vec_mod, a, make_v4si(0, 1, 1, 1))

  -- Division by zero (float)
  assert_fails("FfiVecDivByZero", mana.ffi.vec_div, fa, mana.ffi.vec_splat(v4sf_t, f32(0.0)))
  assert_fails("FfiVecDivByZero", mana.ffi.vec_div, fa, make_v4sf(1.0, 0.0, 1.0, 1.0))
  assert_fails("FfiVecDivByZero", mana.ffi.vec_mod, fa, mana.ffi.vec_splat(v4sf_t, f32(0.0)))

  -- Negative exponent for integer pow
  assert_fails("FfiVecNegativeExponent", mana.ffi.vec_pow, a, mana.ffi.vec_splat(v4si_t, i32(-1)))
  assert_fails("FfiVecNegativeExponent", mana.ffi.vec_pow, a, make_v4si(2, -1, 2, 2))

  -- Bitwise / shift ops on float vectors

  -- splat + lane write/read
  do
    local v = mana.ffi.vec_splat(v4si_t, i32(9))
    assert_v4si(v, 9, 9, 9, 9, "vec_splat 9")
    mana.ffi.vec_new_index(v, 1, i32(3))
    mana.ffi.vec_new_index(v, 3, i32(7))
    assert_v4si(v, 9, 3, 9, 7, "vec lane writes")
    io.stderr:write("[ok] vec splat + lane write positive\n")
  end

  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_band, fa, fb)
  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_bor, fa, mana.ffi.vec_splat(v4sf_t, f32(1.0)))
  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_bxor, fa, fa)
  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_bnot, fa)
  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_shl, fa, mana.ffi.vec_splat(v4si_t, i32(1)))
  assert_fails("FfiVecUnsupportedOp", mana.ffi.vec_shr, fa, mana.ffi.vec_splat(v4si_t, i32(1)))

  -- Bad scalar operand types
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_add, a, "string")
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_add, a, {})
  assert_fails("FfiVecExpectedVector", mana.ffi.vec_mul, a, true)

  -- vec_index errors still hold
  assert_fails("FfiVecindexNotVector", mana.ffi.vec_index, i(1), 0)
  assert_fails("FfiVecindexKeyExpectedNumber", mana.ffi.vec_index, a, "nope")
  assert_fails("FfiVecindexMissingArgs", mana.ffi.vec_index, a)

  assert_fails("FfiNumberFromIntBadType", mana.ffi.number_from_int, v)

  -- additional vector error ids
  assert_fails("FfiVecindexCdataExpectedCData", mana.ffi.vec_index, {}, 0)
  assert_fails("FfiVecindexCdataExpectedCData", mana.ffi.vec_index, 1, 0)
  assert_fails("FfiVecnewindexCdataExpectedCData", mana.ffi.vec_new_index, {}, 0, i32(1))
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_add)
  assert_fails("FfiVecMissingArgs", mana.ffi.vec_add, a)
  assert_fails("FfiVecLengthMismatch", function()
    local v8 = mana.ffi.cdata(v8si_t)
    return mana.ffi.vec_add(a, v8)
  end)


  io.stderr:write("[ok] C vector types (vector_size / ext_vector_type) + vec* arithmetic\n")
end
