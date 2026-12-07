dofile("../common.lua")

local function assert_fails(err_id, fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then
    error("expected failure " .. tostring(err_id) .. " but call succeeded")
  end
  local got = tostring(err)
  if got ~= err_id and not got:find(err_id, 1, true) then
    error("expected failure with " .. err_id .. " but got " .. got)
  end
  print(string.format("  [ok] fails with %s", err_id))
end

-- Build a v4si from four Lua integers.
local function make_v4si(a, b, c, d)
  local v = ffi.cdata(v4si_t)
  ffi.vecnewindex(v, 0, i32(a))
  ffi.vecnewindex(v, 1, i32(b))
  ffi.vecnewindex(v, 2, i32(c))
  ffi.vecnewindex(v, 3, i32(d))
  return v
end

-- Build a v4sf from four Lua numbers.
local function make_v4sf(a, b, c, d)
  local v = ffi.cdata(v4sf_t)
  ffi.vecnewindex(v, 0, f32(a))
  ffi.vecnewindex(v, 1, f32(b))
  ffi.vecnewindex(v, 2, f32(c))
  ffi.vecnewindex(v, 3, f32(d))
  return v
end

-- Assert all four int lanes of a v4si.
local function assert_v4si(v, a, b, c, d, msg)
  assert_eq(ffi.vecindex(v, 0), a, (msg or "v4si") .. "[0]")
  assert_eq(ffi.vecindex(v, 1), b, (msg or "v4si") .. "[1]")
  assert_eq(ffi.vecindex(v, 2), c, (msg or "v4si") .. "[2]")
  assert_eq(ffi.vecindex(v, 3), d, (msg or "v4si") .. "[3]")
end

-- Assert all four float lanes of a v4sf (eps default 1e-5).
local function assert_v4sf(v, a, b, c, d, msg, eps)
  eps = eps or 1e-5
  assert_near(ffi.vecindex(v, 0), a, eps, (msg or "v4sf") .. "[0]")
  assert_near(ffi.vecindex(v, 1), b, eps, (msg or "v4sf") .. "[1]")
  assert_near(ffi.vecindex(v, 2), c, eps, (msg or "v4sf") .. "[2]")
  assert_near(ffi.vecindex(v, 3), d, eps, (msg or "v4sf") .. "[3]")
end

function build:testSuite()
  -- Existing: sizeof / alignment
  assert_eq(ffi.staticsizeof(v4si_t), 16, "sizeof(v4si) == 16")
  assert_eq(ffi.staticsizeof(v4sf_t), 16, "sizeof(v4sf) == 16")
  assert_eq(ffi.staticsizeof(v8si_t), 32, "sizeof(v8si) == 32")

  -- Existing: element-wise construction & indexing
  local v = make_v4si(10, 20, 30, 40)
  assert_v4si(v, 10, 20, 30, 40, "v4si construct")

  local _f = make_v4sf(1.5, 2.5, 3.5, 4.5)
  assert_near(ffi.vecindex(_f, 0), 1.5, 1e-6, "v4sf[0]")
  assert_near(ffi.vecindex(_f, 3), 4.5, 1e-6, "v4sf[3]")

  -- larger vector
  local w = ffi.cdata(v8si_t)
  for i = 0, 7 do ffi.vecnewindex(w, i, i32(i * 11)) end
  assert_eq(ffi.vecindex(w, 0), 0, "v8si[0]")
  assert_eq(ffi.vecindex(w, 7), 77, "v8si[7]")

  -- vector requires addressof when passed to a void*/typed-pointer parameter
  local buf = char_arr(16)
  ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(v), sz(16))
  local p = ffi.ptrcast(int32_ptr_t, ffi.addressof(buf))
  assert_eq(pget(p, 0), 10, "vector addressof + memcpy round-trip [0]")
  assert_eq(pget(p, 3), 40, "vector addressof + memcpy round-trip [3]")

  assert_eq(ffi.runtimesizeof(v), 16, "sizeof(cdata(v4si))")
  assert_eq(ffi.runtimesizeof(w), 32, "sizeof(cdata(v8si))")

  v = ffi.vecsplat(v4si_t, i32(0))

  -- Native vector arithmetic: positive cases (integer)
  assert_true(type(ffi.vecadd) == "function", "ffi.vecadd is present")
  assert_true(type(ffi.vecsub) == "function", "ffi.vecsub is present")
  assert_true(type(ffi.vecmul) == "function", "ffi.vecmul is present")
  assert_true(type(ffi.vecdiv) == "function", "ffi.vecdiv is present")
  assert_true(type(ffi.vecmod) == "function", "ffi.vecmod is present")
  assert_true(type(ffi.vecunm) == "function", "ffi.vecunm is present")
  assert_true(type(ffi.vecpow) == "function", "ffi.vecpow is present")
  assert_true(type(ffi.vecband) == "function", "ffi.vecband is present")
  assert_true(type(ffi.vecbor) == "function", "ffi.vecbor is present")
  assert_true(type(ffi.vecbxor) == "function", "ffi.vecbxor is present")
  assert_true(type(ffi.vecbnot) == "function", "ffi.vecbnot is present")
  assert_true(type(ffi.vecshl) == "function", "ffi.vecshl is present")
  assert_true(type(ffi.vecshr) == "function", "ffi.vecshr is present")

  local a = make_v4si(10, 20, 30, 40)
  local b = make_v4si(1, 2, 3, 4)

  -- vector + vector
  assert_v4si(ffi.vecadd(a, b), 11, 22, 33, 44, "vecadd v+v")
  assert_v4si(ffi.vecsub(a, b), 9, 18, 27, 36, "vecsub v-v")
  assert_v4si(ffi.vecmul(a, b), 10, 40, 90, 160, "vecmul v*v")
  assert_v4si(ffi.vecdiv(a, b), 10, 10, 10, 10, "vecdiv v/v")
  assert_v4si(ffi.vecmod(a, b), 0, 0, 0, 0, "vecmod v%v")

  -- vector + splatted
  assert_v4si(ffi.vecadd(a, ffi.vecsplat(v4si_t, i32(5))), 15, 25, 35, 45, "vecadd v+scalar")
  assert_v4si(ffi.vecsub(a, ffi.vecsplat(v4si_t, i32(3))), 7, 17, 27, 37, "vecsub v-scalar")
  assert_v4si(ffi.vecmul(a, ffi.vecsplat(v4si_t, i32(2))), 20, 40, 60, 80, "vecmul v*scalar")
  assert_v4si(ffi.vecdiv(a, ffi.vecsplat(v4si_t, i32(10))), 1, 2, 3, 4, "vecdiv v/scalar")
  assert_v4si(ffi.vecmod(a, ffi.vecsplat(v4si_t, i32(7))), 3, 6, 2, 5, "vecmod v%scalar")

  -- unary
  assert_v4si(ffi.vecunm(a), -10, -20, -30, -40, "vecunm")
  assert_v4si(ffi.vecunm(ffi.vecunm(a)), 10, 20, 30, 40, "vecunm twice")

  -- power
  assert_v4si(ffi.vecpow(make_v4si(2, 3, 4, 5), ffi.vecsplat(v4si_t, i32(2))), 4, 9, 16, 25, "vecpow v^scalar")
  assert_v4si(ffi.vecpow(make_v4si(2, 2, 2, 2), make_v4si(0, 1, 2, 3)), 1, 2, 4, 8, "vecpow v^v")
  assert_v4si(ffi.vecpow(make_v4si(7, 7, 7, 7), ffi.vecsplat(v4si_t, i32(0))), 1, 1, 1, 1, "vecpow x^0")
  assert_v4si(ffi.vecpow(make_v4si(0, 0, 0, 0), ffi.vecsplat(v4si_t, i32(5))), 0, 0, 0, 0, "vecpow 0^n")

  -- bitwise
  local x = make_v4si(0x0f, 0xf0, 0xff, 0x00)
  local y = make_v4si(0x33, 0x0f, 0xaa, 0xff)
  assert_v4si(ffi.vecband(x, y), 0x03, 0x00, 0xaa, 0x00, "vecband")
  assert_v4si(ffi.vecbor(x, y), 0x3f, 0xff, 0xff, 0xff, "vecbor")
  assert_v4si(ffi.vecbxor(x, y), 0x3c, 0xff, 0x55, 0xff, "vecbxor")
  -- bnot on int32: ~0 = -1, ~(-1) = 0, ~1 = -2, ~(0x7fffffff) = 0x80000000 as signed
  assert_v4si(ffi.vecbnot(make_v4si(0, -1, 1, 0x7fffffff)), -1, 0, -2, -0x80000000, "vecbnot")

  -- shifts
  assert_v4si(ffi.vecshl(make_v4si(1, 2, 3, 4), ffi.vecsplat(v4si_t, i32(1))), 2, 4, 6, 8, "vecshl by 1")
  assert_v4si(ffi.vecshl(make_v4si(1, 1, 1, 1), make_v4si(0, 1, 2, 3)), 1, 2, 4, 8, "vecshl by vector")
  assert_v4si(ffi.vecshr(make_v4si(8, 16, 32, 64), ffi.vecsplat(v4si_t, i32(1))), 4, 8, 16, 32, "vecshr by 1")
  -- arithmetic right shift of negative values
  assert_v4si(ffi.vecshr(make_v4si(-8, -16, -1, -2), ffi.vecsplat(v4si_t, i32(1))), -4, -8, -1, -1, "vecshr arithmetic")

  -- integer wraparound edge
  local max_i32 = 0x7fffffff
  local min_i32 = -0x80000000
  assert_v4si(ffi.vecadd(make_v4si(max_i32, max_i32, min_i32, min_i32), make_v4si(1, 2, -1, 1)), min_i32, min_i32 + 1, max_i32, min_i32 + 1, "vecadd wraparound")
  assert_v4si(ffi.vecmul(make_v4si(0x10000, 0x10000, -1, 0), make_v4si(0x10000, 2, -1, 99)), 0, 0x20000, 1, 0, "vecmul wraparound / zero")

  -- div/mod edge cases that are defined (toward-zero)
  assert_v4si(ffi.vecdiv(make_v4si(7, -7, 7, -7), make_v4si(3, 3, -3, -3)), 2, -2, -2, 2, "vecdiv toward-zero")
  assert_v4si(ffi.vecmod(make_v4si(7, -7, 7, -7), make_v4si(3, 3, -3, -3)), 1, -1, 1, -1, "vecmod sign-of-dividend")

  -- v8si path (longer vector)
  local w1 = ffi.cdata(v8si_t)
  local w2 = ffi.cdata(v8si_t)
  for i = 0, 7 do
    ffi.vecnewindex(w1, i, i32(i + 1))
    ffi.vecnewindex(w2, i, i32(2))
  end
  local wsum = ffi.vecadd(w1, w2)
  for i = 0, 7 do
    assert_eq(ffi.vecindex(wsum, i), i + 3, "v8si vecadd[" .. i .. "]")
  end
  local wprod = ffi.vecmul(w1, ffi.vecsplat(v8si_t, i32(10)))
  for i = 0, 7 do
    assert_eq(ffi.vecindex(wprod, i), (i + 1) * 10, "v8si vecmul scalar[" .. i .. "]")
  end

  -- Native vector arithmetic: positive cases (float)
  local fa = make_v4sf(1.0, 2.0, 3.0, 4.0)
  local fb = make_v4sf(0.5, 1.0, 1.5, 2.0)

  assert_v4sf(ffi.vecadd(fa, fb), 1.5, 3.0, 4.5, 6.0, "vecadd float v+v")
  assert_v4sf(ffi.vecsub(fa, fb), 0.5, 1.0, 1.5, 2.0, "vecsub float v-v")
  assert_v4sf(ffi.vecmul(fa, fb), 0.5, 2.0, 4.5, 8.0, "vecmul float v*v")
  assert_v4sf(ffi.vecdiv(fa, fb), 2.0, 2.0, 2.0, 2.0, "vecdiv float v/v")
  assert_v4sf(ffi.vecadd(fa, ffi.vecsplat(v4sf_t, f32(1.25))), 2.25, 3.25, 4.25, 5.25, "vecadd float scalar")
  assert_v4sf(ffi.vecmul(fa, ffi.vecsplat(v4sf_t, f32(0.5))), 0.5, 1.0, 1.5, 2.0, "vecmul float scalar")
  assert_v4sf(ffi.vecunm(fa), -1.0, -2.0, -3.0, -4.0, "vecunm float")
  assert_v4sf(ffi.vecpow(make_v4sf(2.0, 3.0, 4.0, 5.0), ffi.vecsplat(v4sf_t, f32(2.0))),
    4.0, 9.0, 16.0, 25.0, "vecpow float")

  -- float mod
  assert_v4sf(ffi.vecmod(make_v4sf(7.5, -7.5, 7.5, -7.5), ffi.vecsplat(v4sf_t, f32(3.0))), 1.5, -1.5, 1.5, -1.5, "vecmod float")

  -- typeinfo on vectors
  local ti = ffi.statictypeinfo(v4si_t)
  assert_eq(ti.kind, "vector", "typeinfo(v4si).kind")
  assert_eq(ti.length, 4, "typeinfo(v4si).length")
  assert_eq(ti.element_size, 4, "typeinfo(v4si).element_size")
  assert_true(ti.element ~= nil, "typeinfo(v4si).element present")

  local ti_sf = ffi.statictypeinfo(v4sf_t)
  assert_eq(ti_sf.kind, "vector", "typeinfo(v4sf).kind")
  assert_eq(ti_sf.length, 4, "typeinfo(v4sf).length")

  local ti_w = ffi.runtimetypeinfo(w1)
  assert_eq(ti_w.kind, "vector", "typeinfo(v8si cdata).kind")
  assert_eq(ti_w.length, 8, "typeinfo(v8si cdata).length")

  -- Original operands must not be mutated by arithmetic
  local src = make_v4si(1, 2, 3, 4)
  local _ = ffi.vecadd(src, ffi.vecsplat(v4si_t, i32(10)))
  assert_v4si(src, 1, 2, 3, 4, "vecadd does not mutate lhs")
  _ = ffi.vecmul(src, src)
  assert_v4si(src, 1, 2, 3, 4, "vecmul does not mutate lhs")
  _ = ffi.vecunm(src)
  assert_v4si(src, 1, 2, 3, 4, "vecunm does not mutate operand")

  print("[ok] C vector types + native vec* arithmetic (positive)")

  -- Error cases

  -- Missing arguments
  assert_fails("FfiVecMissingArgs", ffi.vecadd, a)
  assert_fails("FfiVecMissingArgs", ffi.vecsub)
  assert_fails("FfiVecMissingArgs", ffi.vecunm)
  assert_fails("FfiVecMissingArgs", ffi.vecbnot)

  -- Non-vector left operand
  assert_fails("FfiVecExpectedVector", ffi.vecadd, 1, 2)
  assert_fails("FfiVecExpectedVector", ffi.vecadd, i(1), a)
  assert_fails("FfiVecExpectedVector", ffi.vecunm, i(1))
  assert_fails("FfiVecExpectedVector", ffi.vecmul, "nope", a)

  -- Length mismatch (v4si vs v8si)
  assert_fails("FfiVecLengthMismatch", ffi.vecadd, a, w1)
  assert_fails("FfiVecLengthMismatch", ffi.vecsub, w1, a)

  -- Division / modulo by zero (integer)
  assert_fails("FfiVecDivByZero", ffi.vecdiv, a, ffi.vecsplat(v4si_t, i32(0)))
  assert_fails("FfiVecDivByZero", ffi.vecdiv, a, make_v4si(1, 0, 1, 1))
  assert_fails("FfiVecDivByZero", ffi.vecmod, a, ffi.vecsplat(v4si_t, i32(0)))
  assert_fails("FfiVecDivByZero", ffi.vecmod, a, make_v4si(0, 1, 1, 1))

  -- Division by zero (float)
  assert_fails("FfiVecDivByZero", ffi.vecdiv, fa, ffi.vecsplat(v4sf_t, f32(0.0)))
  assert_fails("FfiVecDivByZero", ffi.vecdiv, fa, make_v4sf(1.0, 0.0, 1.0, 1.0))
  assert_fails("FfiVecDivByZero", ffi.vecmod, fa, ffi.vecsplat(v4sf_t, f32(0.0)))

  -- Negative exponent for integer pow
  assert_fails("FfiVecNegativeExponent", ffi.vecpow, a, ffi.vecsplat(v4si_t, i32(-1)))
  assert_fails("FfiVecNegativeExponent", ffi.vecpow, a, make_v4si(2, -1, 2, 2))

  -- Bitwise / shift ops on float vectors
  assert_fails("FfiVecUnsupportedOp", ffi.vecband, fa, fb)
  assert_fails("FfiVecUnsupportedOp", ffi.vecbor, fa, ffi.vecsplat(v4sf_t, f32(1.0)))
  assert_fails("FfiVecUnsupportedOp", ffi.vecbxor, fa, fa)
  assert_fails("FfiVecUnsupportedOp", ffi.vecbnot, fa)
  assert_fails("FfiVecUnsupportedOp", ffi.vecshl, fa, ffi.vecsplat(v4si_t, i32(1)))
  assert_fails("FfiVecUnsupportedOp", ffi.vecshr, fa, ffi.vecsplat(v4si_t, i32(1)))

  -- Bad scalar operand types
  assert_fails("FfiVecExpectedVector", ffi.vecadd, a, "string")
  assert_fails("FfiVecExpectedVector", ffi.vecadd, a, {})
  assert_fails("FfiVecExpectedVector", ffi.vecmul, a, true)

  -- vecindex errors still hold
  assert_fails("FfiVecindex", ffi.vecindex, i(1), 0)
  assert_fails("FfiVecindex", ffi.vecindex, a, "nope")
  assert_fails("FfiVecindexMissingArgs", ffi.vecindex, a)

  assert_fails("FfiUnwrapUnsupportedFfiType", ffi.unwrap, v)

  print("[ok] C vector types (vector_size / ext_vector_type) + vec* arithmetic")
end
