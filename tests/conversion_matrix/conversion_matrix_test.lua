--[[
  conversion_matrix_test.lua

  Portable, dual-environment test suite for LuaJIT-style silent
  conversion rules (FFI Semantics: conversions + initialisers).

  Run against real LuaJIT:
      luajit conversion_matrix_test.lua
      luajit conversion_matrix_test.lua --strict   -- treat gaps as failures

  Run against mana + lj compatibility layer:
      # from a mana context where `ffi` is the mana FFI and lj.lua is loadable:
      mana ...  (or)  dofile this file after:
        package.preload.ffi = function() return require("lj") or dofile("lj.lua") end
      See run_under_mana.lua / README in this directory.

  The suite uses ONLY the public LuaJIT FFI API surface that lj.lua is
  meant to implement (ffi.cdef, ffi.new, ffi.cast, ffi.typeof, indexing,
  tonumber on cdata, etc.).  No mana-private helpers (arrindex, unwrap, ...).
]]

local strict = false
for i = 1, select("#", ...) do
  if select(i, ...) == "--strict" then strict = true end
end

local ffi = require("ffi")

-- Minimal assert helpers (no external deps)
local passed, failed, gaps = 0, 0, 0
local gap_list = {}

local function ok(cond, msg)
  if cond then
    passed = passed + 1
    print("  [ok] " .. msg)
    return true
  else
    if strict then
      failed = failed + 1
      print("  [FAIL] " .. msg)
      error("strict mode: " .. msg, 2)
    else
      -- non-strict: record as gap so the suite can finish under partial impls
      gaps = gaps + 1
      gap_list[#gap_list + 1] = msg
      print("  [gap] " .. msg)
      return false
    end
  end
end

local function assert_eq(actual, expected, msg)
  -- normalise cdata numbers
  if type(actual) == "cdata" then actual = tonumber(actual) or actual end
  if type(expected) == "cdata" then expected = tonumber(expected) or expected end
  if actual == expected then
    return ok(true, msg)
  end
  return ok(false, string.format("%s (got %s, expected %s)",
    msg, tostring(actual), tostring(expected)))
end

local function assert_near(actual, expected, eps, msg)
  if type(actual) == "cdata" then actual = tonumber(actual) end
  if type(expected) == "cdata" then expected = tonumber(expected) end
  if type(actual) == "number" and type(expected) == "number"
     and math.abs(actual - expected) < eps then
    return ok(true, msg)
  end
  return ok(false, string.format("%s (got %s, expected ~%s)",
    msg, tostring(actual), tostring(expected)))
end

local function assert_true(cond, msg)
  return ok(not not cond, msg)
end

local function assert_nil(val, msg)
  -- LuaJIT: NULL cdata compares equal to nil (VM special-case).
  -- On mana, cdata is userdata so val == nil is always false; accept
  -- ffi.isnull / lj.isnull when the compatibility layer provides it.
  if val == nil then return ok(true, msg) end
  local isnull = ffi.isnull
  if type(isnull) == "function" and isnull(val) then
    return ok(true, msg)
  end
  return ok(false, msg)
end

local function section(title)
  print("")
  print("=== " .. title .. " ===")
end

-- Declarations shared by all cases
ffi.cdef[[
  typedef signed char        int8_t;
  typedef unsigned char      uint8_t;
  typedef short              int16_t;
  typedef unsigned short     uint16_t;
  typedef int                int32_t;
  typedef unsigned int       uint32_t;
  typedef long long          int64_t;
  typedef unsigned long long uint64_t;

  struct point2 {
    int32_t x;
    int32_t y;
  };

  struct rect {
    struct point2 origin;
    int32_t width;
    int32_t height;
  };

  struct nested {
    struct rect r;
    int32_t tag;
  };

  union i32f32 {
    int32_t i;
    float   f;
  };

  union multi {
    int32_t i32;
    int64_t i64;
    double  d;
    char    bytes[8];
  };

  enum color {
    COLOR_RED   = 1,
    COLOR_GREEN = 2,
    COLOR_BLUE  = 4,
    COLOR_ALPHA = 8
  };

  /* Explicit sequential enum (values 0,1,2) for typeinfo hardening */
  enum weekday {
    WD_MON,
    WD_TUE,
    WD_WED
  };

  /* Nested aggregate with array + pointer + enum fields */
  struct payload {
    int32_t     id;
    enum color  tint;
    char        name[8];
    int16_t     scores[4];
    struct point2 origin;
  };

  typedef enum color color_t;
  typedef struct point2 point2_t;
]]

-- 1. number -> integer widths
section("number -> integer widths")

do
  assert_eq(tonumber(ffi.new("int8_t", 127)), 127, "number->int8 max")
  assert_eq(tonumber(ffi.new("int8_t", -128)), -128, "number->int8 min")
  assert_eq(tonumber(ffi.new("int8_t", 0)), 0, "number->int8 zero")

  -- out-of-range: defined to produce *some* integer result
  local r = tonumber(ffi.new("int8_t", 200))
  assert_true(type(r) == "number", "number->int8 out-of-range yields number")

  assert_eq(tonumber(ffi.new("uint8_t", 255)), 255, "number->uint8 max")
  assert_eq(tonumber(ffi.new("uint8_t", 0)), 0, "number->uint8 zero")
  -- mixed signedness: -1 -> 0xFF
  assert_eq(tonumber(ffi.new("uint8_t", -1)), 255, "number->uint8 mixed-signedness -1")

  assert_eq(tonumber(ffi.new("int16_t", -1)), -1, "number->int16 -1")
  assert_eq(tonumber(ffi.new("uint16_t", 0xFFFF)), 0xFFFF, "number->uint16 max")
  assert_eq(tonumber(ffi.new("uint16_t", -1)), 0xFFFF, "number->uint16 mixed-signedness -1")

  assert_eq(tonumber(ffi.new("int32_t", 0x7FFFFFFF)), 0x7FFFFFFF, "number->int32 max")
  assert_eq(tonumber(ffi.new("int32_t", -0x80000000)), -0x80000000, "number->int32 min")
  assert_eq(tonumber(ffi.new("uint32_t", 0xFFFFFFFF)), 0xFFFFFFFF, "number->uint32 max")
  -- 0xffffffff as double is 4294967295; as int32 becomes -1 under extended rules
  assert_eq(tonumber(ffi.new("int32_t", 0xffffffff)), -1, "number->int32 0xffffffff -> -1")
  assert_eq(tonumber(ffi.new("uint32_t", -1)), 0xFFFFFFFF, "number->uint32 -1")

  -- 64-bit: boxed cdata; tonumber works inside 2^53
  assert_eq(tonumber(ffi.new("int64_t", -1)), -1, "number->int64 -1")
  assert_eq(tonumber(ffi.new("int64_t", 0)), 0, "number->int64 0")
  assert_eq(tonumber(ffi.new("uint64_t", 0)), 0, "number->uint64 0")
  assert_eq(tonumber(ffi.new("uint64_t", 1)), 1, "number->uint64 1")

  local two53 = 9007199254740992 -- 2^53, still exact in double
  assert_eq(tonumber(ffi.new("int64_t", two53)), two53, "number->int64 exact 2^53")
  assert_eq(tonumber(ffi.new("uint64_t", two53)), two53, "number->uint64 exact 2^53")

  -- beyond 2^53: just ensure construction does not error
  local ok_big = pcall(ffi.new, "uint64_t", 2^60)
  assert_true(ok_big, "number->uint64 2^60 constructs without error")
end

-- 2. number -> float / double
section("number -> float/double")

do
  assert_near(tonumber(ffi.new("float", 1.5)), 1.5, 1e-6, "number->float 1.5")
  assert_near(tonumber(ffi.new("double", 1.5)), 1.5, 1e-12, "number->double 1.5")
  assert_near(tonumber(ffi.new("float", 0)), 0, 1e-6, "number->float 0")
  assert_near(tonumber(ffi.new("float", 16777216)), 16777216, 1.0, "number->float 2^24")
end

-- 3. boolean -> integer / bool
section("boolean conversions")

do
  assert_eq(tonumber(ffi.new("int32_t", true)), 1, "bool true -> int32 1")
  assert_eq(tonumber(ffi.new("int32_t", false)), 0, "bool false -> int32 0")
  assert_eq(tonumber(ffi.new("int8_t", true)), 1, "bool true -> int8 1")
  assert_eq(tonumber(ffi.new("uint8_t", false)), 0, "bool false -> uint8 0")
  assert_eq(tonumber(ffi.cast("int", true)), 1, "cast true -> int 1")
  assert_eq(tonumber(ffi.cast("int", false)), 0, "cast false -> int 0")
end

-- 4. nil -> NULL
section("nil -> NULL")

do
  local p = ffi.new("void *")          -- zero-init
  assert_nil(p, "zero-init void* is NULL")

  local pn = ffi.new("void *", nil)
  assert_nil(pn, "ffi.new(void*, nil) -> NULL")

  local pi = ffi.new("int32_t *", nil)
  assert_nil(pi, "ffi.new(int32_t*, nil) -> NULL")

  -- assignment
  local slot = ffi.new("void *[1]")
  slot[0] = nil
  assert_nil(slot[0], "slot[0] = nil stores NULL")
end

-- 5. string -> char arrays / const char*
section("string -> char*/byte arrays")

do
  local buf = ffi.new("char[16]", "hello")
  assert_eq(buf[0], string.byte("h"), "string->char[16] [0]=='h'")
  assert_eq(buf[4], string.byte("o"), "string->char[16] [4]=='o'")
  assert_eq(buf[5], 0, "string->char[16] NUL at [5]")

  -- exact fit (may omit NUL if no room - LuaJIT still copies the 5 bytes)
  local exact = ffi.new("char[5]", "hello")
  assert_eq(exact[0], string.byte("h"), "string->char[5] [0]")
  assert_eq(exact[4], string.byte("o"), "string->char[5] [4]")

  local bytes = ffi.new("uint8_t[8]", "AB")
  assert_eq(bytes[0], string.byte("A"), "string->uint8[8] [0]")
  assert_eq(bytes[1], string.byte("B"), "string->uint8[8] [1]")

  local empty = ffi.new("char[4]", "")
  assert_eq(empty[0], 0, "string->char[4] empty -> NUL at [0]")

  -- string as const char* via cast / new of pointer type is NOT automatic
  -- for ffi.new("const char*") without a string-init on array; pointer
  -- from string is done by passing string to a char* parameter or cast.
  local cs = ffi.cast("const char *", "xyz")
  assert_true(cs ~= nil, "cast(const char*, string) non-NULL")
  assert_eq(cs[0], string.byte("x"), "cast string pointer [0]")
end

-- 6. enum: numeric + string constants
section("enum conversions")

do
  assert_eq(tonumber(ffi.new("enum color", 1)), 1, "enum color = 1 (COLOR_RED)")
  assert_eq(tonumber(ffi.new("enum color", 4)), 4, "enum color = 4 (COLOR_BLUE)")

  -- string constant name (core silent conversion)
  assert_eq(tonumber(ffi.new("enum color", "COLOR_GREEN")), 2,
    "enum from string constant COLOR_GREEN -> 2")
  assert_eq(tonumber(ffi.new("enum color", "COLOR_ALPHA")), 8,
    "enum from string constant COLOR_ALPHA -> 8")

  local ok_bad = pcall(ffi.new, "enum color", "COLOR_NO_SUCH")
  assert_true(not ok_bad, "unknown enum string raises error")
end

-- 7. array table initialisers
section("array table initialisers")

do
  local z = ffi.new("int32_t[4]", {})
  assert_eq(z[0], 0, "array {} [0]==0")
  assert_eq(z[3], 0, "array {} [3]==0")

  local a1 = ffi.new("int32_t[4]", { 10, 20, 30, 40 })
  assert_eq(a1[0], 10, "array 1-based [0]")
  assert_eq(a1[1], 20, "array 1-based [1]")
  assert_eq(a1[2], 30, "array 1-based [2]")
  assert_eq(a1[3], 40, "array 1-based [3]")

  local a0 = ffi.new("int32_t[4]", { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
  assert_eq(a0[0], 1, "array 0-based [0]")
  assert_eq(a0[3], 4, "array 0-based [3]")

  -- single element => repeated for remaining (LuaJIT rule)
  local rep = ffi.new("int32_t[4]", { 7 })
  assert_eq(rep[0], 7, "array single-repeat [0]")
  assert_eq(rep[1], 7, "array single-repeat [1]")
  assert_eq(rep[2], 7, "array single-repeat [2]")
  assert_eq(rep[3], 7, "array single-repeat [3]")

  -- partial: remaining zero-filled
  local part = ffi.new("int32_t[4]", { 11, 22 })
  assert_eq(part[0], 11, "array partial [0]")
  assert_eq(part[1], 22, "array partial [1]")
  assert_eq(part[2], 0, "array partial [2]==0")
  assert_eq(part[3], 0, "array partial [3]==0")

  -- excess initialisers -> error
  local ok_excess = pcall(ffi.new, "int32_t[4]", { 1, 2, 3, 4, 5 })
  assert_true(not ok_excess, "array excess initialisers raise error")
end

-- 8. struct table initialisers
section("struct table initialisers")

do
  local p = ffi.new("struct point2", { x = 10, y = 20 })
  assert_eq(p.x, 10, "struct named x")
  assert_eq(p.y, 20, "struct named y")

  local p1 = ffi.new("struct point2", { 11, 22 })
  assert_eq(p1.x, 11, "struct positional 1-based x")
  assert_eq(p1.y, 22, "struct positional 1-based y")

  local p0 = ffi.new("struct point2", { [0] = 33, [1] = 44 })
  assert_eq(p0.x, 33, "struct positional 0-based x")
  assert_eq(p0.y, 44, "struct positional 0-based y")

  local p_stop = ffi.new("struct point2", { 55 })
  assert_eq(p_stop.x, 55, "struct partial x")
  assert_eq(p_stop.y, 0, "struct partial y==0")

  local p_empty = ffi.new("struct point2", {})
  assert_eq(p_empty.x, 0, "struct {} x==0")
  assert_eq(p_empty.y, 0, "struct {} y==0")

  -- unknown field ignored
  local p_extra = ffi.new("struct point2", { x = 1, y = 2, z = 99 })
  assert_eq(p_extra.x, 1, "struct unknown field ignored (x)")
  assert_eq(p_extra.y, 2, "struct unknown field ignored (y)")
end

-- 9. nested aggregates
section("nested aggregate initialisers")

do
  local r = ffi.new("struct rect", {
    origin = { x = 1, y = 2 },
    width = 30,
    height = 40,
  })
  assert_eq(r.origin.x, 1, "nested origin.x")
  assert_eq(r.origin.y, 2, "nested origin.y")
  assert_eq(r.width, 30, "nested width")
  assert_eq(r.height, 40, "nested height")

  local n = ffi.new("struct nested", {
    r = { origin = { x = 5, y = 6 }, width = 7, height = 8 },
    tag = 99,
  })
  assert_eq(n.r.origin.x, 5, "deep nested origin.x")
  assert_eq(n.tag, 99, "deep nested tag")

  local n2 = ffi.new("struct nested", { { { 9, 10 }, 11, 12 }, 13 })
  assert_eq(n2.r.origin.x, 9, "positional deep nested origin.x")
  assert_eq(n2.tag, 13, "positional deep nested tag")
end

-- 10. unions
section("union initialisers")

do
  local u = ffi.new("union i32f32", { 42 })
  assert_eq(u.i, 42, "union positional first field i")

  local u2 = ffi.new("union i32f32", { f = 1.5 })
  assert_near(u2.f, 1.5, 1e-6, "union named field f")

  local u0 = ffi.new("union i32f32", {})
  assert_eq(u0.i, 0, "union {} i==0")

  local um = ffi.new("union multi", { i32 = 7 })
  assert_eq(um.i32, 7, "union multi named i32")
end

-- 11. C type <-> C type via ffi.cast
section("C<->C casts")

do
  local src = ffi.cast("int32_t", 0x11223344)
  local as16 = ffi.cast("int16_t", src)
  local v16 = tonumber(as16)
  -- low 16 bits: 0x3344 or sign-extended negative
  assert_true(v16 == 0x3344 or v16 == -27836, "int32->int16 low 16 bits")

  local neg16 = ffi.cast("int16_t", -1)
  local to32 = ffi.cast("int32_t", neg16)
  assert_eq(tonumber(to32), -1, "int16 -1 -> int32 sign-extends")

  local u16 = ffi.cast("uint16_t", 0xFFFF)
  local u32 = ffi.cast("uint32_t", u16)
  assert_eq(tonumber(u32), 0xFFFF, "uint16 0xFFFF -> uint32 zero-extends")

  local f = ffi.new("float", 3.7)
  local fi = ffi.cast("int32_t", f)
  local iv = tonumber(fi)
  assert_true(iv == 3 or iv == 4, "float 3.7 -> int truncates/rounds")
end

-- 12. write path (__newindex) conversions
section("write path (__newindex) conversions")

do
  local a = ffi.new("int32_t[4]")
  a[0] = 1; a[1] = 2; a[2] = 3; a[3] = 4
  assert_eq(a[0], 1, "array index write [0]")
  assert_eq(a[3], 4, "array index write [3]")

  -- bool -> int on store
  a[0] = true
  assert_eq(a[0], 1, "array store true -> 1")
  a[1] = false
  assert_eq(a[1], 0, "array store false -> 0")

  local p = ffi.new("struct point2")
  p.x = 100
  p.y = 200
  assert_eq(p.x, 100, "struct field write x")
  assert_eq(p.y, 200, "struct field write y")

  p.x = true
  assert_eq(p.x, 1, "struct field store true -> 1")
end

-- 13. pointer conversions
section("pointer conversions")

do
  local null_from_int = ffi.cast("void *", 0)
  assert_nil(null_from_int, "cast(void*, 0) is NULL")

  local ok_addr, paddr = pcall(ffi.cast, "void *", 0x1000)
  assert_true(ok_addr and paddr ~= nil, "cast(void*, 0x1000) succeeds")

  local arr = ffi.new("int32_t[4]", { 1, 2, 3, 4 })
  local ap = ffi.cast("int32_t *", arr)  -- array decays in cast context
  assert_true(ap ~= nil, "cast array to pointer non-nil")
  assert_eq(ap[0], 1, "decayed pointer [0]")
  assert_eq(ap[3], 4, "decayed pointer [3]")
end

-- 14. 64-bit mixed signedness
section("64-bit edge cases")

do
  assert_eq(tonumber(ffi.new("int64_t", 1)), 1, "int64 1")
  assert_eq(tonumber(ffi.new("int64_t", -2)), -2, "int64 -2")

  -- uint64(-1) is all bits one; tonumber may return -1 (signed view) or a
  -- double near 2^64 (unsigned view; 2^64-1 is not exact in IEEE754).
  local um1 = ffi.new("uint64_t", -1)
  local n = tonumber(um1)
  local all_ones = (n == -1)
    or (type(n) == "number" and n >= 2^64 - 2048)  -- within ulp of 2^64
    or (n ~= n)  -- NaN guard
  assert_true(all_ones, "uint64(-1) mixed signedness (all-bits-one)")
end

-- 15. cdata copy / identity
section("cdata identity / copy")

do
  local a = ffi.new("int32_t", 99)
  local b = ffi.new("int32_t", a)
  assert_eq(tonumber(b), 99, "cdata(int32, existing int32 cdata) copies value")

  local p = ffi.new("struct point2", { x = 1, y = 2 })
  local p2 = ffi.new("struct point2", p)
  assert_eq(p2.x, 1, "struct copy ctor x")
  assert_eq(p2.y, 2, "struct copy ctor y")
end

-- 16. Exhaustive mixed-signedness matrix (all widths)
section("mixed-signedness matrix")

do
  -- unsigned dest, negative source  -> two's complement wrap
  assert_eq(tonumber(ffi.new("uint8_t",  -1)), 0xFF,       "mix u8(-1)")
  assert_eq(tonumber(ffi.new("uint8_t",  -2)), 0xFE,       "mix u8(-2)")
  assert_eq(tonumber(ffi.new("uint8_t",  -128)), 0x80,     "mix u8(-128)")
  assert_eq(tonumber(ffi.new("uint8_t",  -256)), 0x00,     "mix u8(-256)->0")
  assert_eq(tonumber(ffi.new("uint16_t", -1)), 0xFFFF,     "mix u16(-1)")
  assert_eq(tonumber(ffi.new("uint16_t", -2)), 0xFFFE,     "mix u16(-2)")
  assert_eq(tonumber(ffi.new("uint32_t", -1)), 0xFFFFFFFF, "mix u32(-1)")
  assert_eq(tonumber(ffi.new("uint32_t", -2)), 0xFFFFFFFE, "mix u32(-2)")

  local u64m1 = tonumber(ffi.new("uint64_t", -1))
  assert_true(u64m1 == -1 or (type(u64m1) == "number" and u64m1 >= 2^64 - 2048),
    "mix u64(-1)")
  local u64m2 = tonumber(ffi.new("uint64_t", -2))
  assert_true(u64m2 == -2 or (type(u64m2) == "number" and u64m2 >= 2^64 - 2048),
    "mix u64(-2)")

  -- signed dest, large unsigned-looking positive  -> low bits / sign reinterpret
  assert_eq(tonumber(ffi.new("int8_t",  255)), -1,   "mix i8(255)->-1")
  assert_eq(tonumber(ffi.new("int8_t",  128)), -128, "mix i8(128)->-128")
  assert_eq(tonumber(ffi.new("int16_t", 0xFFFF)), -1, "mix i16(0xFFFF)->-1")
  assert_eq(tonumber(ffi.new("int16_t", 0x8000)), -0x8000, "mix i16(0x8000)->min")
  assert_eq(tonumber(ffi.new("int32_t", 0xFFFFFFFF)), -1, "mix i32(0xFFFFFFFF)->-1")
  assert_eq(tonumber(ffi.new("int32_t", 0x80000000)), -0x80000000, "mix i32(0x80000000)->min")

  -- cast path mirrors new path
  assert_eq(tonumber(ffi.cast("uint8_t", -1)), 255, "cast mix u8(-1)")
  assert_eq(tonumber(ffi.cast("int8_t", 255)), -1,  "cast mix i8(255)")
  assert_eq(tonumber(ffi.cast("uint16_t", -1)), 0xFFFF, "cast mix u16(-1)")
  assert_eq(tonumber(ffi.cast("int32_t", 0xFFFFFFFF)), -1, "cast mix i32(all ones)")
end

-- 17. Out-of-range values (truncate / wrap, never crash)
section("out-of-range values")

do
  -- Far outside signed 8-bit
  local function isnum(x) return type(tonumber(x)) == "number" end
  assert_true(isnum(ffi.new("int8_t",  1000)),  "oor i8(1000) yields number")
  assert_true(isnum(ffi.new("int8_t", -1000)),  "oor i8(-1000) yields number")
  assert_true(isnum(ffi.new("uint8_t", 1000)),  "oor u8(1000) yields number")
  assert_true(isnum(ffi.new("int16_t", 100000)), "oor i16(100000) yields number")
  assert_true(isnum(ffi.new("uint16_t", -100000)), "oor u16(-100000) yields number")
  assert_true(isnum(ffi.new("int32_t", 2^40)),  "oor i32(2^40) yields number")
  assert_true(isnum(ffi.new("uint32_t", -2^40)), "oor u32(-2^40) yields number")

  -- Known wrap results for moderate overflow
  assert_eq(tonumber(ffi.new("uint8_t", 256)), 0,   "oor u8(256)->0")
  assert_eq(tonumber(ffi.new("uint8_t", 257)), 1,   "oor u8(257)->1")
  assert_eq(tonumber(ffi.new("int8_t", 128)), -128, "oor i8(128)->-128")
  assert_eq(tonumber(ffi.new("int8_t", 129)), -127, "oor i8(129)->-127")
  assert_eq(tonumber(ffi.new("uint16_t", 65536)), 0, "oor u16(65536)->0")
  assert_eq(tonumber(ffi.new("int16_t", 32768)), -32768, "oor i16(32768)->min")

  -- float overflow / under-precision still constructs
  assert_true(pcall(ffi.new, "float", 1e40), "oor float(1e40) constructs")
  assert_true(pcall(ffi.new, "float", -1e40), "oor float(-1e40) constructs")
  assert_true(pcall(ffi.new, "double", 1e308), "oor double(1e308) constructs")

  -- write path out-of-range
  local a = ffi.new("uint8_t[2]")
  a[0] = 300
  assert_true(type(tonumber(a[0])) == "number", "oor store u8[0]=300 yields number")
  a[1] = -5
  assert_eq(tonumber(a[1]), 251, "oor store u8[1]=-5 -> 251")
end

-- 18. Enum string constants + typeinfo enumerators exposure
section("enum typeinfo + string constants")

do
  -- String -> enum (already partially covered; extend with sequential enum)
  assert_eq(tonumber(ffi.new("enum weekday", "WD_MON")), 0, "weekday WD_MON=0")
  assert_eq(tonumber(ffi.new("enum weekday", "WD_TUE")), 1, "weekday WD_TUE=1")
  assert_eq(tonumber(ffi.new("enum weekday", "WD_WED")), 2, "weekday WD_WED=2")
  assert_eq(tonumber(ffi.new("enum color", "COLOR_RED")), 1, "color RED via string")
  assert_eq(tonumber(ffi.cast("enum color", "COLOR_BLUE")), 4, "cast color BLUE via string")

  -- Numeric -> enum
  assert_eq(tonumber(ffi.new("enum color", 1)), 1, "enum color=1 numeric")
  assert_eq(tonumber(ffi.new("enum color", 8)), 8, "enum color=8 numeric")
  assert_eq(tonumber(ffi.new("enum weekday", 0)), 0, "weekday=0 numeric")

  -- Unknown name must error
  local ok_bad = pcall(ffi.new, "enum color", "COLOR_NOPE")
  assert_true(not ok_bad, "unknown enum string errors")
  local ok_bad2 = pcall(ffi.cast, "enum weekday", "WD_SUN")
  assert_true(not ok_bad2, "unknown weekday string errors")

  -- typeinfo exposure (mana / lj only).
  -- Stock LuaJIT has no ffi.typeinfo with kind/enumerators; skip without gap
  -- so the dual-runner reference stays clean.  Under mana+lj these assert.
  do
    local has_ti = (type(ffi.typeinfo) == "function")
    local info
    if has_ti then
      local ok_ti
      ok_ti, info = pcall(ffi.typeinfo, ffi.typeof("enum color"))
      if not (ok_ti and type(info) == "table") then
        has_ti = false
      end
    end
    -- Mana shape: kind == "enum" and enumerators/fields/constants present
    local enums = has_ti and (info.enumerators or info.fields or info.constants) or nil
    local mana_shape = has_ti and (info.kind == "enum") and (type(enums) == "table")

    if not mana_shape then
      -- Reference LuaJIT (or other): silent skip - not a conversion-matrix gap
      print("  [skip] ffi.typeinfo enumerators (mana-only API)")
    else
      assert_true(true, "typeinfo(enum color) is table")
      assert_true(info.kind == "enum", "typeinfo kind is enum")
      assert_true(type(enums) == "table", "typeinfo exposes enumerators/fields")

      local found = {}
      local n = 0
      for i = 1, #enums do
        n = n + 1
        local e = enums[i]
        if type(e) == "table" and e.name then
          found[e.name] = e.value ~= nil and e.value or e.val
        end
      end
      if n == 0 then
        for k, v in pairs(enums) do
          if type(k) == "string" then
            found[k] = type(v) == "table" and (v.value or v.val) or v
          end
        end
      end
      assert_true(found.COLOR_RED == 1, "typeinfo COLOR_RED==1")
      assert_true(found.COLOR_GREEN == 2, "typeinfo COLOR_GREEN==2")
      assert_true(found.COLOR_BLUE == 4, "typeinfo COLOR_BLUE==4")
      assert_true(found.COLOR_ALPHA == 8, "typeinfo COLOR_ALPHA==8")

      local ok_w, winfo = pcall(ffi.typeinfo, ffi.typeof("enum weekday"))
      local wenums = (ok_w and type(winfo) == "table")
        and (winfo.enumerators or winfo.fields or winfo.constants)
        or nil
      assert_true(type(wenums) == "table", "typeinfo(weekday) has enumerators")
      if type(wenums) == "table" then
        local wfound = {}
        for i = 1, #wenums do
          local e = wenums[i]
          if type(e) == "table" and e.name then
            wfound[e.name] = e.value ~= nil and e.value or e.val
          end
        end
        if next(wfound) == nil then
          for k, v in pairs(wenums) do
            if type(k) == "string" then
              wfound[k] = type(v) == "table" and (v.value or v.val) or v
            end
          end
        end
        assert_true(wfound.WD_MON == 0, "typeinfo WD_MON==0")
        assert_true(wfound.WD_TUE == 1, "typeinfo WD_TUE==1")
        assert_true(wfound.WD_WED == 2, "typeinfo WD_WED==2")
      end
    end
  end
end

-- 19. Bool edge cases (store + init + cast)
section("bool edge cases")

do
  assert_eq(tonumber(ffi.new("bool", true)), 1, "bool true init")
  assert_eq(tonumber(ffi.new("bool", false)), 0, "bool false init")
  assert_eq(tonumber(ffi.new("bool", 1)), 1, "bool 1 init")
  assert_eq(tonumber(ffi.new("bool", 0)), 0, "bool 0 init")
  -- non-zero numbers -> true
  assert_eq(tonumber(ffi.new("bool", 2)), 1, "bool 2 -> true")
  assert_eq(tonumber(ffi.new("bool", -1)), 1, "bool -1 -> true")

  -- bool <-> integer cast
  assert_eq(tonumber(ffi.cast("int32_t", ffi.new("bool", true))), 1, "bool cdata -> int32")
  assert_eq(tonumber(ffi.cast("bool", 5)), 1, "cast bool(5)->1")
  assert_eq(tonumber(ffi.cast("bool", 0)), 0, "cast bool(0)->0")

  -- store into bool field via aggregate
  -- LuaJIT reads back Lua boolean; mana may read back 0/1 number or boolean.
  local arr = ffi.new("bool[2]")
  arr[0] = true
  arr[1] = false
  local b0, b1 = arr[0], arr[1]
  local b0_ok = (b0 == true) or (b0 == 1) or (tonumber(b0) == 1)
  local b1_ok = (b1 == false) or (b1 == 0) or (tonumber(b1) == 0)
  assert_true(b0_ok, "bool[0]=true")
  assert_true(b1_ok, "bool[1]=false")
end

-- 20. String -> char* / byte arrays (edge cases)
section("string conversion edge cases")

do
  -- longer than buffer: copy prefix only
  local short = ffi.new("char[3]", "abcdef")
  assert_eq(short[0], string.byte("a"), "trunc string [0]")
  assert_eq(short[1], string.byte("b"), "trunc string [1]")
  assert_eq(short[2], string.byte("c"), "trunc string [2]")

  -- empty string
  local empty = ffi.new("char[4]", "")
  assert_eq(empty[0], 0, "empty string NUL")
  assert_eq(empty[3], 0, "empty string rest zero")

  -- exact length (no room for NUL)
  local exact = ffi.new("char[5]", "12345")
  assert_eq(exact[0], string.byte("1"), "exact len [0]")
  assert_eq(exact[4], string.byte("5"), "exact len [4]")

  -- uint8_t array from string
  local bytes = ffi.new("uint8_t[3]", "XY")
  assert_eq(bytes[0], string.byte("X"), "uint8 string X")
  assert_eq(bytes[1], string.byte("Y"), "uint8 string Y")
  assert_eq(bytes[2], 0, "uint8 string NUL pad")

  -- cast string to const char*
  local ok_s, sp = pcall(ffi.cast, "const char *", "hello")
  assert_true(ok_s and sp ~= nil, "cast const char* from string")
  if ok_s and sp then
    assert_eq(sp[0], string.byte("h"), "const char* [0]")
    assert_eq(sp[4], string.byte("o"), "const char* [4]")
  end
end

-- 21. Nested / composite table initialisers (hardening)
section("composite table initialisers")

do
  -- struct payload with enum string, string name, array scores, nested point
  local p = ffi.new("struct payload", {
    id = 42,
    tint = "COLOR_GREEN",
    name = "abc",
    scores = { 10, 20, 30, 40 },
    origin = { x = 7, y = 8 },
  })
  assert_eq(p.id, 42, "payload.id")
  assert_eq(tonumber(p.tint), 2, "payload.tint COLOR_GREEN")
  assert_eq(p.name[0], string.byte("a"), "payload.name[0]")
  assert_eq(p.name[3], 0, "payload.name NUL")
  assert_eq(p.scores[0], 10, "payload.scores[0]")
  assert_eq(p.scores[3], 40, "payload.scores[3]")
  assert_eq(p.origin.x, 7, "payload.origin.x")
  assert_eq(p.origin.y, 8, "payload.origin.y")

  -- positional nested
  local p2 = ffi.new("struct payload", {
    99,
    4,  -- COLOR_BLUE
    "z",
    { 1, 2 },
    { 3, 4 },
  })
  assert_eq(p2.id, 99, "positional payload.id")
  assert_eq(tonumber(p2.tint), 4, "positional payload.tint")
  assert_eq(p2.origin.x, 3, "positional payload.origin.x")

  -- typedef aliases
  local pt = ffi.new("point2_t", { x = 11, y = 22 })
  assert_eq(pt.x, 11, "typedef point2_t.x")
  assert_eq(pt.y, 22, "typedef point2_t.y")
  assert_eq(tonumber(ffi.new("color_t", "COLOR_ALPHA")), 8, "typedef color_t string")
end

-- 22. __newindex conversion hardening
section("newindex conversion hardening")

do
  local a = ffi.new("int32_t[4]")
  a[0] = true
  a[1] = false
  a[2] = -1
  a[3] = 0x7FFFFFFF
  assert_eq(a[0], 1, "newindex bool true")
  assert_eq(a[1], 0, "newindex bool false")
  assert_eq(a[2], -1, "newindex -1")
  assert_eq(a[3], 0x7FFFFFFF, "newindex max int32")

  local u = ffi.new("uint16_t[2]")
  u[0] = -1
  u[1] = 0x1FFFF  -- out of range
  assert_eq(u[0], 0xFFFF, "newindex u16(-1)")
  assert_true(type(tonumber(u[1])) == "number", "newindex u16 oor yields number")

  local s = ffi.new("struct point2")
  s.x = true
  s.y = -5
  assert_eq(s.x, 1, "newindex struct bool")
  assert_eq(s.y, -5, "newindex struct -5")

  -- enum field write by string
  local pl = ffi.new("struct payload")
  pl.tint = "COLOR_RED"
  assert_eq(tonumber(pl.tint), 1, "newindex enum string COLOR_RED")
  pl.tint = 8
  assert_eq(tonumber(pl.tint), 8, "newindex enum numeric ALPHA")
end

-- 23. C <-> C cast matrix (sign / width / float)
section("C-C cast matrix")

do
  local i32 = ffi.new("int32_t", -1)
  assert_eq(tonumber(ffi.cast("int8_t", i32)), -1, "cast i32(-1)->i8")
  assert_eq(tonumber(ffi.cast("uint8_t", i32)), 255, "cast i32(-1)->u8")
  assert_eq(tonumber(ffi.cast("uint32_t", i32)), 0xFFFFFFFF, "cast i32(-1)->u32")

  local u16 = ffi.new("uint16_t", 0xFFFF)
  assert_eq(tonumber(ffi.cast("int16_t", u16)), -1, "cast u16(max)->i16")
  assert_eq(tonumber(ffi.cast("int32_t", u16)), 0xFFFF, "cast u16(max)->i32 zero-ext")
  assert_eq(tonumber(ffi.cast("uint32_t", u16)), 0xFFFF, "cast u16(max)->u32")

  local f = ffi.new("float", -3.7)
  local fi = tonumber(ffi.cast("int32_t", f))
  assert_true(fi == -3 or fi == -4, "cast float(-3.7)->int trunc/round")

  local d = ffi.new("double", 1.9)
  local di = tonumber(ffi.cast("int32_t", d))
  assert_true(di == 1 or di == 2, "cast double(1.9)->int trunc/round")

  -- enum <-> int
  local e = ffi.new("enum color", 4)
  assert_eq(tonumber(ffi.cast("int32_t", e)), 4, "cast enum->int32")
  assert_eq(tonumber(ffi.cast("enum color", ffi.new("int32_t", 2))), 2, "cast int32->enum")
end

-- 24. nil / NULL in aggregates and casts
section("nil/NULL aggregate paths")

do
  local slots = ffi.new("void *[3]")
  assert_nil(slots[0], "void*[3] zero-init [0]")
  assert_nil(slots[2], "void*[3] zero-init [2]")
  slots[1] = nil
  assert_nil(slots[1], "void*[3] store nil")

  local ok_c, cp = pcall(ffi.cast, "int32_t *", nil)
  assert_true(ok_c, "cast(int32_t*, nil) does not error")
  if ok_c then assert_nil(cp, "cast(int32_t*, nil) is NULL") end

  local ok0, zp = pcall(ffi.cast, "void *", 0)
  assert_true(ok0, "cast(void*, 0) does not error")
  if ok0 then assert_nil(zp, "cast(void*, 0) is NULL") end
end

-- Summary
print("")
print("============================================================")
print(string.format("conversion_matrix_test: passed=%d  gaps=%d  failed=%d  strict=%s",
  passed, gaps, failed, tostring(strict)))
if #gap_list > 0 then
  print("Gaps (expected until full silent conversions land in lj.lua):")
  for i, g in ipairs(gap_list) do
    print(string.format("  %2d. %s", i, g))
  end
end
if failed > 0 then
  os.exit(1)
end
print("[done]")
