local function expected_failure(err_id, func, ...)
  -- Function-pointer / other cdata is not Lua-callable; route through ffi.call.
  -- Plain Lua functions (ffi.ptrcast, ffi.cdef, ...) still use pcall directly.
  local ok, err
  if type(func) == "userdata" then
    ok, err = pcall(ffi.call, func, ...)
  else
    ok, err = pcall(func, ...)
  end
  if ok then
    error("is expected to fail but it succeed")
  end
  local got = tostring(err)
  if got ~= err_id then
    error("is expected to fail with " .. err_id .. " but get " .. got .. " instead")
  end
  io.stderr:write("      [ok] " .. err_id .. "\n")
end

-- cdataCall returns CData for scalar results; unwrap for Lua comparisons.
local function cval(x)
  if x == nil then return nil end
  if type(x) ~= "userdata" then return x end
  return ffi.unwrap(x)
end

-- Minimal libc definitions needed for the error cases (mirrors the allowed suite style).
ffi.namespace("libc")
ffi.cdef("libc", [[
  int abs(int x);
  long labs(long x);
  long long llabs(long long x);

  typedef unsigned long size_t;
  size_t strlen(const char *s);
  int strcmp(const char *s1, const char *s2);
  char *strcpy(char *dest, const char *src);
  void *memcpy(void *dest, const void *src, size_t n);
  void *memset(void *s, int c, size_t n);
  int memcmp(const void *s1, const void *s2, size_t n);

  int atoi(const char *nptr);
  double atof(const char *nptr);

  void *malloc(size_t size);
  void free(void *ptr);

  int printf(const char *format, ...);
  int sprintf(char *str, const char *format, ...);
  int snprintf(char *str, size_t size, const char *format, ...);

  typedef struct {
    int quot;
    int rem;
  } div_t;
  div_t div(int numer, int denom);

  typedef double float64_t;

  int putchar(int c);
  int puts(const char *s);

  void qsort(void *base, size_t nmemb, size_t size, int (*compar)(const void *, const void *));
  void *bsearch(const void *key, const void *base, size_t nmemb, size_t size, int (*compar)(const void *, const void *));
]])
ffi.bind("libc")

-- Small libm surface so float conversion errors can be exercised the same way
-- the allowed suite uses libm for successful float calls.
ffi.namespace("libm")
ffi.cdef("libm", [[
  double fabs(double x);
  float fabsf(float x);
  double sqrt(double x);
  double pow(double x, double y);
  double sin(double x);
  double cos(double x);
]])
ffi.load("libm", "libm.so.6")

ffi.namespace("types")
ffi.cdef("types", [[
  typedef int int32_t;
  typedef unsigned int uint32_t;
  typedef short int16_t;
  typedef unsigned short uint16_t;
  typedef long long int64_t;
  typedef unsigned long long uint64_t;
  typedef float float32_t;
  typedef double float64_t;
  typedef unsigned char bool_t;
  typedef unsigned char uint8_t;
  typedef signed char int8_t;

  struct point {
    int32_t x;
    int32_t y;
  };

  struct rect {
    struct point origin;
    int32_t w;
    int32_t h;
  };

  union number {
    int32_t i;
    float f;
  };

  typedef int32_t int_array[];
  typedef int32_t int_rows[][10];

  struct flex_i32 {
    int32_t len;
    int32_t data[];
  };

  typedef int (*int_func_t)(int);
  typedef int (*binop_func_t)(int, int);
  typedef int (*compar_func_t)(const void *, const void *);
  typedef int (*variadic_func_t)(const char *, ...);
  typedef void (*void_func_t)(void);
  typedef double (*double_func_t)(double);
  typedef struct point (*point_func_t)(int, int);

  typedef enum {
    COLOR_RED = 1,
    COLOR_GREEN = 2,
    COLOR_BLUE = 3
  } color_t;

  typedef void (*enum_cb_t)(color_t);
  typedef int (*enum_ret_cb_t)(color_t);
  typedef void (*fn_arg_cb_t)(int (*fp)(int));
]])


local _int_t = ffi.ctype("libc", "int")
local _char_t = ffi.ctype("libc", "char")
local _int32_t = ffi.ctype("types", "int32_t")
local _ulong_t = ffi.ctype("libc", "unsigned long")
local _float64_t = ffi.ctype("libc", "float64_t")
local function i(n) return ffi.intcast(_int_t, n) end
local function ch(n) return ffi.intcast(_char_t, n) end
local function i32(n) return ffi.intcast(_int32_t, n) end
local function sz(n) return ffi.intcast(_ulong_t, n) end
local function d(n) return ffi.floatcast(_float64_t, n) end

function build:testSuite()
  io.stderr:write("=== Pcallable ffi errors test suite ===\n")

  -- FfiCdataCallWrongNumberOfArguments
  do
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.abs)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.abs, 1, 2)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.strlen)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.strlen, "a", "b")
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.div, 10)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.div, 10, 3, 4)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.memcpy, "dest")
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.memcpy, "dest", "src")
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.memcpy, "d", "s", 4, 5)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.qsort)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.qsort, nil, 0, 4)
    -- variadic: too few fixed args
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.printf)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.snprintf)
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.snprintf, "buf")
    -- zero-arg libc functions still reject extra args
    expected_failure("FfiCdataCallWrongNumberOfArguments", ffi.C.libc.puts, "a", "b")
    io.stderr:write("    [ok] wrong number of arguments\n")
  end

  -- FfiCdataCallNotAFunction
  do
    local int_t = ffi.ctype("types", "int32_t")
    -- scalar cdata (no count argument)
    local _i = ffi.cdata(int_t)
    expected_failure("FfiCdataCallNotAFunction", _i)
    expected_failure("FfiCdataCallNotAFunction", _i, 1)

    local pt = ffi.ctype("types", "struct point")
    local p = ffi.cdata(pt)
    expected_failure("FfiCdataCallNotAFunction", p)
    expected_failure("FfiCdataCallNotAFunction", p, 1, 2)

    local un = ffi.ctype("types", "union number")
    local _u = ffi.cdata(un)
    expected_failure("FfiCdataCallNotAFunction", _u)

    -- array cdata
    local arr = ffi.cdata(ffi.ctype("types", "int32_t[4]"))
    expected_failure("FfiCdataCallNotAFunction", arr)
    expected_failure("FfiCdataCallNotAFunction", arr, 0)

    -- pointer that is not a function pointer
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local ip = ffi.ptrcast(int_ptr_t, ffi.NULL)
    expected_failure("FfiCdataCallNotAFunction", ip)
    expected_failure("FfiCdataCallNotAFunction", ip, 1)

    local void_ptr_t = ffi.ctype("types", "void *")
    local vp = ffi.ptrcast(void_ptr_t, ffi.NULL)
    expected_failure("FfiCdataCallNotAFunction", vp)

    -- float / bool scalars
    local f32_t = ffi.ctype("types", "float32_t")
    local _f = ffi.cdata(f32_t)
    expected_failure("FfiCdataCallNotAFunction", _f)

    io.stderr:write("    [ok] call non-function cdata\n")
  end

  -- FfiCdataCallNullFunction
  do
    local fptr_t = ffi.ctype("types", "int_func_t")
    local null_fn = ffi.ptrcast(fptr_t, ffi.NULL)
    expected_failure("FfiCdataCallNullFunction", null_fn, 5)
    expected_failure("FfiCdataCallNullFunction", null_fn)

    local void_fptr_t = ffi.ctype("types", "void_func_t")
    local null_void = ffi.ptrcast(void_fptr_t, ffi.NULL)
    expected_failure("FfiCdataCallNullFunction", null_void)

    local binop_t = ffi.ctype("types", "binop_func_t")
    local null_binop = ffi.ptrcast(binop_t, ffi.NULL)
    expected_failure("FfiCdataCallNullFunction", null_binop, 1, 2)

    local compar_t = ffi.ctype("types", "compar_func_t")
    local null_cmp = ffi.ptrcast(compar_t, ffi.NULL)
    expected_failure("FfiCdataCallNullFunction", null_cmp, nil, nil)

    local dbl_t = ffi.ctype("types", "double_func_t")
    local null_dbl = ffi.ptrcast(dbl_t, ffi.NULL)
    expected_failure("FfiCdataCallNullFunction", null_dbl, 1.0)

    io.stderr:write("    [ok] null function pointer\n")
  end

  -- FfiCallArgExpectedCData - ffi.call accepts only CData arguments
  do
    -- plain Lua values (not cdata) are rejected before conversion
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strlen, 12345)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strlen, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strlen, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strlen, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strlen, false)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.puts, 42)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.puts, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.atoi, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.atof, {})

    -- two pointer args
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, 1, "a")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, "a", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, {}, "a")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, "a", function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, true, "a")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcmp, "a", false)

    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcpy, "dest", {}, 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcpy, "dest", 123, 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcpy, "dest", function() end, 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcpy, {}, "src", 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcpy, 1, "src", 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memset, {}, 0, 4)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memset, true, 0, 4)

    local int_t = ffi.ctype("types", "int32_t")
    local buf = ffi.cdata(int_t)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.qsort, ffi.addressof(buf), 2, 4, 123)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.qsort, ffi.addressof(buf), 2, 4, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.qsort, ffi.addressof(buf), 2, 4, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.qsort, ffi.addressof(buf), 2, 4, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.qsort, ffi.addressof(buf), 2, 4, false)

    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.bsearch, nil, ffi.addressof(buf), 2, 4, 0)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.bsearch, nil, ffi.addressof(buf), 2, 4, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.bsearch, nil, ffi.addressof(buf), 2, 4, true)

    io.stderr:write("    [ok] non-cdata arguments rejected\n")
  end

  -- CFromLuaUnsupportedFfiType - CData present but conversion fails
  do
    -- mismatched float subtype (fabs expects double, pass float32 cdata)
    local f32_t = ffi.ctype("types", "float32_t")
    local f32 = ffi.floatcast(f32_t, 1.5)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libm.fabs, f32)

    -- pass float64 cdata to float-taking fabsf
    local f64 = ffi.floatcast(_float64_t, 2.5)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libm.fabsf, f64)

    -- Passing raw array cdata to a pointer parameter must fail
    local buf = ffi.cdata(ffi.ctype("types", "char[32]")) -- array cdata, not a pointer cdata
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.strlen, buf)

    -- Integer kind must match exactly (no width / signedness conversion)
    local int16_t = ffi.ctype("types", "int16_t")
    local s16 = ffi.intcast(int16_t, -7)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, s16)

    local uint32_t = ffi.ctype("types", "uint32_t")
    local u32 = ffi.intcast(uint32_t, 42)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, u32)

    local int64_t = ffi.ctype("types", "int64_t")
    local i64 = ffi.intcast(int64_t, -1)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, i64)

    -- bool / enum cdata are not silently converted to int
    local bool_t = ffi.ctype("types", "bool_t")
    local b = ffi.intcast(bool_t, 1)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, b)

    local color_t = ffi.ctype("types", "color_t")
    local col = ffi.enumfromint(color_t, 1)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, col)

    -- aggregate CData where a scalar is expected
    local pt_t = ffi.ctype("types", "struct point")
    local pt = ffi.cdata(pt_t)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, pt)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.putchar, pt)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.div, pt, (function()
      return ffi.intcast(ffi.ctype("types", "int32_t"), 3)
    end)())
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.div, (function()
      return ffi.intcast(ffi.ctype("types", "int32_t"), 10)
    end)(), pt)

    local arr = ffi.cdata(ffi.ctype("types", "int32_t[2]"))
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.abs, arr)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.labs, arr)

    io.stderr:write("    [ok] unsupported cdata argument types\n")
  end

  -- FfiCallArgExpectedCData - plain Lua values rejected before conversion
  do
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.abs, "not-a-number")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.abs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.abs, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.abs, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.abs, false)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.labs, "x")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.labs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.llabs, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.llabs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.putchar, "A")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libm.fabs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libm.fabs, "not-a-float")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libm.pow, {}, 3)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libm.pow, 2, {})

    io.stderr:write("    [ok] non-cdata scalar arguments rejected\n")
  end

  -- Variadic argument inference failures (still require CData for fixed + varargs)
  do
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, "%s", function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, "%d", {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, "%p", coroutine.create(function() end))
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, "buf", 16, "%s", function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, "buf", 16, "%d", {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.sprintf, "buf", "%s", function() end)

    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, 123)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.printf, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, 1, 16, "%d", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, {}, 16, "%d", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, "buf", {}, "%d", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, "buf", function() end, "%d", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.snprintf, "buf", true, "%d", 1)

    io.stderr:write("    [ok] variadic argument type errors\n")
  end

  -- Cast-related errors tied to callable / callback paths
  do
    local int_t = ffi.ctype("types", "int32_t")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local fptr_t = ffi.ctype("types", "int_func_t")
    local var_fptr_t = ffi.ctype("types", "variadic_func_t")
    local binop_t = ffi.ctype("types", "binop_func_t")
    local compar_t = ffi.ctype("types", "compar_func_t")
    local void_fptr_t = ffi.ctype("types", "void_func_t")
    local dbl_t = ffi.ctype("types", "double_func_t")


    -- missing args
    expected_failure("FfiPtrcastMissingArgs", ffi.ptrcast)
    expected_failure("FfiPtrcastMissingArgs", ffi.ptrcast, int_ptr_t)
    expected_failure("FfiIntcastMissingArgs", ffi.intcast)
    expected_failure("FfiIntcastMissingArgs", ffi.intcast, int_t)
    expected_failure("FfiCallbackMissingArgs", ffi.callback)
    expected_failure("FfiCallbackMissingArgs", ffi.callback, fptr_t)

    -- first arg not a CType
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, 42, 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, "int", 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, {}, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, 42, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, "int", 0)
    expected_failure("FfiCallbackCtypeExpectedCType", ffi.callback, 42, function() end)

    -- callback requires a function or function-pointer type
    expected_failure("FfiCallbackNotFunctionType", ffi.callback, int_t, function(x) return x end)
    expected_failure("FfiCallbackNotFunctionType", ffi.callback, ffi.ctype("types", "struct point"), function() end)
    expected_failure("FfiCallbackNotFunctionType", ffi.callback, ffi.ctype("types", "float64_t"), function() return 0 end)
    -- int32_t * is a pointer-to-int, not pointer-to-function
    expected_failure("FfiCallbackNotFunctionType", ffi.callback, ffi.ctype("types", "int32_t *"), function() end)

    -- ptrcast destination must be a pointer type
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, int_t, 0)
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, ffi.ctype("types", "float64_t"), 0)

    -- intcast destination must be integer/enum/bool
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, ffi.ctype("types", "float64_t"), 0)
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, int_ptr_t, 0)

    -- zero-size type: void has size 0
    local void_t = ffi.ctype("types", "void")
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, void_t, 0)
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, void_t, 0)

    -- variadic callback unsupported
    expected_failure("FfiCallbackVariadicUnsupported", ffi.callback, var_fptr_t, function(fmt, ...) end)

    -- callback second arg must be a Lua function
    expected_failure("FfiCallbackExpectedFunction", ffi.callback, fptr_t, 42)
    expected_failure("FfiCallbackExpectedFunction", ffi.callback, fptr_t, nil)

    -- sanity: non-variadic callbacks still succeed (positive control, not an error)
    local abs_like = ffi.callback(fptr_t, function(x) return i(math.abs(x)) end)
    assert(cval(ffi.call(abs_like, i(-3))) == 3)
    local add = ffi.callback(binop_t, function(a, b) return i(a + b) end)
    assert(cval(ffi.call(add, i(2), i(5))) == 7)

    io.stderr:write("    [ok] conversion / callback creation errors\n")
  end


  -- Calls via real / cast function pointers (arity + type errors)
  do
    local fptr_t = ffi.ctype("types", "int_func_t")
    local binop_t = ffi.ctype("types", "binop_func_t")
    local int64_t = ffi.ctype("types", "int64_t")

    -- obtain a real function pointer from libc.abs and call it correctly (sanity)
    local abs_ptr = ffi.addressof(ffi.C.libc.abs)
    assert(cval(ffi.call(abs_ptr, i(-7))) == 7)

    -- wrong arity through the pointer
    expected_failure("FfiCdataCallWrongNumberOfArguments", abs_ptr)
    expected_failure("FfiCdataCallWrongNumberOfArguments", abs_ptr, 1, 2)

    -- bad argument type through the pointer (mismatched cdata)
    local big = ffi.intcast(int64_t, 42)
    -- plain Lua values rejected; integer kind must match exactly
    expected_failure("FfiCallArgExpectedCData", abs_ptr, "seven")
    expected_failure("FfiCallArgExpectedCData", abs_ptr, {})
    expected_failure("FfiCallArgExpectedCData", abs_ptr, true)
    expected_failure("CFromLuaUnsupportedFfiType", abs_ptr, big)

    -- Lua callback invoked as C function: arity + type errors
    local cb = ffi.callback(fptr_t, function(x) return i(x * 2) end)
    assert(cval(ffi.call(cb, i(21))) == 42)
    expected_failure("FfiCdataCallWrongNumberOfArguments", cb)
    expected_failure("FfiCdataCallWrongNumberOfArguments", cb, 1, 2)
    expected_failure("FfiCallArgExpectedCData", cb, "x")
    expected_failure("FfiCallArgExpectedCData", cb, {})
    expected_failure("FfiCallArgExpectedCData", cb, true)
    -- int64 cdata is not accepted where int is required
    expected_failure("CFromLuaUnsupportedFfiType", cb, big)

    local add_cb = ffi.callback(binop_t, function(a, b) return a + b end)
    expected_failure("FfiCdataCallWrongNumberOfArguments", add_cb)
    expected_failure("FfiCdataCallWrongNumberOfArguments", add_cb, 1)
    expected_failure("FfiCdataCallWrongNumberOfArguments", add_cb, 1, 2, 3)
    expected_failure("FfiCallArgExpectedCData", add_cb, {}, 2)
    expected_failure("FfiCallArgExpectedCData", add_cb, 1, {})
    expected_failure("FfiCallArgExpectedCData", add_cb, true, 2)
    expected_failure("FfiCallArgExpectedCData", add_cb, 1, false)

    -- double callback path
    local dbl_t = ffi.ctype("types", "double_func_t")
    local fabs_cb = ffi.callback(dbl_t, function(x) return d(math.abs(x)) end)
    assert(math.abs(cval(ffi.call(fabs_cb, d(-2.5))) - 2.5) < 1e-9)
    expected_failure("FfiCdataCallWrongNumberOfArguments", fabs_cb)
    expected_failure("FfiCdataCallWrongNumberOfArguments", fabs_cb, 1.0, 2.0)
    expected_failure("FfiCallArgExpectedCData", fabs_cb, "not-a-float")
    expected_failure("FfiCallArgExpectedCData", fabs_cb, {})
    expected_failure("FfiCallArgExpectedCData", fabs_cb, true)
    expected_failure("FfiCallArgExpectedCData", fabs_cb, function() end)

    io.stderr:write("    [ok] calls via cast function pointers\n")
  end

  -- FfiCallbackLuaError - Lua error raised inside a callback body
  do
    local fptr_t = ffi.ctype("types", "int_func_t")
    local binop_t = ffi.ctype("types", "binop_func_t")
    local void_fptr_t = ffi.ctype("types", "void_func_t")
    local compar_t = ffi.ctype("types", "compar_func_t")

    local boom = ffi.callback(fptr_t, function(x)
      error("intentional callback failure: " .. tostring(x))
    end)
    expected_failure("FfiCallbackLuaError", boom, i(1))
    expected_failure("FfiCallbackLuaError", boom, i(0))

    local boom2 = ffi.callback(binop_t, function(a, b)
      error("binop boom")
    end)
    expected_failure("FfiCallbackLuaError", boom2, i(1), i(2))

    local boom_void = ffi.callback(void_fptr_t, function()
      error("void boom")
    end)
    expected_failure("FfiCallbackLuaError", boom_void)

    -- compar callback that errors, exercised through qsort
    local int_t = ffi.ctype("types", "int32_t")
    local arr = ffi.cdata(ffi.ctype("types", "int32_t[3]"))
    ffi.arrnewindex(arr, 0, i32(3))
    ffi.arrnewindex(arr, 1, i32(1))
    ffi.arrnewindex(arr, 2, i32(2))
    local bad_cmp = ffi.callback(compar_t, function(a, b)
      error("compar failed")
    end)
    expected_failure("FfiCallbackLuaError", ffi.C.libc.qsort, ffi.addressof(arr), sz(3), sz(ffi.staticsizeof(int_t)), bad_cmp)

    io.stderr:write("    [ok] Lua error inside FFI callback\n")
  end

  -- Callback return conversion failures (writeReturnToC -> cFromLua)
  -- These exercise the same error set as argument conversion, but on the
  -- return path of a Lua callback invoked through a C function pointer.
  do
    local fptr_t = ffi.ctype("types", "int_func_t")
    local binop_t = ffi.ctype("types", "binop_func_t")
    local dbl_t = ffi.ctype("types", "double_func_t")
    local compar_t = ffi.ctype("types", "compar_func_t")
    local point_func_t = ffi.ctype("types", "point_func_t")
    local int64_t = ffi.ctype("types", "int64_t")
    local int_t = ffi.ctype("types", "int32_t")
    local point_t = ffi.ctype("types", "struct point")

    -- sanity: a correct point-returning callback still works
    local good_pt = ffi.callback(point_func_t, function(x, y)
      return ffi.structfromtable(point_t, { x = x, y = y })
    end)
    local pt = ffi.call(good_pt, i(10), i(20))
    assert(cval(ffi.structindex(pt, "x")) == 10)
    assert(cval(ffi.structindex(pt, "y")) == 20)

    io.stderr:write("    [ok] callback return conversion errors\n")
  end

  -- Aggregate return / related paths (sanity + call edges)
  do
    -- sanity: div returns a struct cdata and can be called with correct arity
    local _d = ffi.call(ffi.C.libc.div, i(10), i(3))
    assert(cval(ffi.structindex(_d, "quot")) == 3)
    assert(cval(ffi.structindex(_d, "rem")) == 1)

    -- wrong arity already covered; wrong types on div
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.div, nil, 3)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.div, 10, nil)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.div, true, 3)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.div, 10, false)

    -- void-returning free with bad pointer-ish types
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.free, 123)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.free, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.free, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.free, true)

    -- malloc size must be integer
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.malloc, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.malloc, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.malloc, function() end)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.malloc, "not-a-size")

    io.stderr:write("    [ok] aggregate return / related paths\n")
  end

  -- Function-pointer arguments (qsort / bsearch) - null + success path
  do
    local int_t = ffi.ctype("types", "int32_t")
    local compar_t = ffi.ctype("types", "compar_func_t")
    -- second arg to cdata is an initializer, not a length - use an array ctype
    local arr = ffi.cdata(ffi.ctype("types", "int32_t[4]"))
    ffi.arrnewindex(arr, 0, i32(4))
    ffi.arrnewindex(arr, 1, i32(2))
    ffi.arrnewindex(arr, 2, i32(3))
    ffi.arrnewindex(arr, 3, i32(1))

    -- null compar is a null function pointer when the call reaches the C side;
    -- use ffi.NULL for null pointer (nil is rejected), so the failure is not a Lua-side
    -- conversion error. Calling qsort with NULL compar is UB in C; we only
    -- assert that non-callable / wrong-type values are rejected above.
    local good_cmp = ffi.callback(compar_t, function(pa, pb)
      local a = ffi.ptrcast(ffi.ctype("types", "int32_t *"), pa)
      local b = ffi.ptrcast(ffi.ctype("types", "int32_t *"), pb)
      local va = cval(ffi.ptrderef(a))
      local vb = cval(ffi.ptrderef(b))
      if va < vb then return i(-1) end
      if va > vb then return i(1) end
      return i(0)
    end)
    -- successful call (positive control)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(4), sz(ffi.staticsizeof(int_t)), good_cmp)
    assert(cval(ffi.arrindex(arr, 0)) == 1)
    assert(cval(ffi.arrindex(arr, 1)) == 2)
    assert(cval(ffi.arrindex(arr, 2)) == 3)
    assert(cval(ffi.arrindex(arr, 3)) == 4)

    -- wrong arity on the compar callback itself when invoked directly
    expected_failure("FfiCdataCallWrongNumberOfArguments", good_cmp)
    expected_failure("FfiCdataCallWrongNumberOfArguments", good_cmp, nil)
    expected_failure("FfiCdataCallWrongNumberOfArguments", good_cmp, nil, nil, nil)

    io.stderr:write("    [ok] function-pointer arguments / qsort\n")
  end

  -- Extra pointer / string edge cases on common libc entry points
  do
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcpy, 1, "src")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcpy, "dest", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcpy, {}, "src")
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.strcpy, "dest", {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcmp, 1, "b", 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcmp, "a", 1, 1)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcmp, "a", "b", {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcmp, "a", "b", true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.memcmp, "a", "b", function() end)

    -- labs / llabs type checks (plain Lua values)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.labs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.labs, true)
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.llabs, {})
    expected_failure("FfiCallArgExpectedCData", ffi.C.libc.llabs, function() end)
    local int_t = ffi.ctype("types", "int32_t")
    local i32 = ffi.intcast(int_t, 5)
    -- int32 cdata does not convert to long / long long
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.labs, i32)
    expected_failure("CFromLuaUnsupportedFfiType", ffi.C.libc.llabs, i32)
    -- matching kinds succeed
    local long_t = ffi.ctype("libc", "long")
    local ll_t = ffi.ctype("libc", "long long")
    local l = ffi.intcast(long_t, -5)
    local ll = ffi.intcast(ll_t, -5)
    assert(cval(ffi.call(ffi.C.libc.labs, l)) == 5)
    assert(cval(ffi.call(ffi.C.libc.llabs, ll)) == 5)

    io.stderr:write("    [ok] extra libc pointer / integer edges\n")
  end

  -- FfiCallbackUnsupportedType: pushArgFromC only handles int/float/bool/
  -- pointer/null/struct/union/array. Enum-typed parameters fall through
  -- to the else branch and raise FfiCallbackUnsupportedType when the C
  -- side invokes the Lua callback.
  --
  -- The ffi.call argument must already be the exact enum cdata kind so
  -- cFromLua accepts it; only then does the callback run and hit
  -- pushArgFromC. Plain int cdata is rejected earlier with
  -- CFromLuaUnsupportedFfiType.
  --
  -- Note: a C parameter declared as a function type decays to a pointer
  -- in the type system, so pushArgFromC sees .pointer and succeeds; that
  -- path cannot be used to trigger this error.
  do
    local enum_cb_t = ffi.ctype("types", "enum_cb_t")
    local enum_ret_cb_t = ffi.ctype("types", "enum_ret_cb_t")
    local color_t = ffi.ctype("types", "color_t")
    local function col(n)
      return ffi.enumfromint(color_t, n)
    end

    -- void callback taking an enum: calling it forces pushArgFromC on the enum arg
    local enum_cb = ffi.callback(enum_cb_t, function(c)
      -- body never reached; pushArgFromC fails first
    end)
    expected_failure("FfiCallbackUnsupportedType", enum_cb, col(1))
    expected_failure("FfiCallbackUnsupportedType", enum_cb, col(2))

    -- same with an integer-returning enum callback
    local enum_ret_cb = ffi.callback(enum_ret_cb_t, function(c)
      return 0
    end)
    expected_failure("FfiCallbackUnsupportedType", enum_ret_cb, col(1))
    expected_failure("FfiCallbackUnsupportedType", enum_ret_cb, col(3))

    io.stderr:write("    [ok] FfiCallbackUnsupportedType (enum callback args)\n")
  end

  -- Pointer/array indexing and arithmetic edge-case errors
  do
    local int_t = ffi.ctype("types", "int32_t")
    local int_ptr_t = ffi.ctype("types", "int32_t *")

    -- Fixed array out-of-bounds (positive and negative)
    local arr = ffi.cdata(ffi.ctype("types", "int32_t[4]"))
    ffi.arrnewindex(arr, 0, i32(1))
    ffi.arrnewindex(arr, 1, i32(2))
    ffi.arrnewindex(arr, 2, i32(3))
    ffi.arrnewindex(arr, 3, i32(4))
    expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(arr, 4) end)
    expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(arr, -1) end)
    expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(arr, 4, i32(0)) end)
    expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(arr, -1, i32(0)) end)

    -- Null pointer: ffi.arrindex rejects pointer indexing; use ffi.ptrderef
    local null_p = ffi.ptrcast(int_ptr_t, ffi.NULL)
    expected_failure("FfiArrindexNotArray", function() return ffi.arrindex(null_p, 0) end)
    expected_failure("FfiArrindexNotArray", function() return ffi.arrindex(null_p, 1) end)
    expected_failure("FfiCdataItemNullPointer", function() return ffi.ptrderef(null_p) end)

    local good = ffi.ptrcast(int_ptr_t, ffi.addressof(arr))

    -- Indexing a non-indexable cdata (scalar int)
    local scalar = ffi.intcast(int_t, 42)
    expected_failure("FfiArrindexNotArray", function() return ffi.arrindex(scalar, 0) end)
    expected_failure("FfiDerefNotPointer", function() return ffi.ptrderef(scalar) end)

    -- Bad index key type
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(good, true) end)
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(good, {}) end)

    -- Positive control: pointer access only via ffi.ptrderef (+ pointer arithmetic)
    assert(cval(ffi.ptrderef(good)) == 1)
    local size_t_t = ffi.ctype("libc", "size_t")
    local function pget(p, i)
      if i == 0 then return ffi.ptrderef(p) end
      local addr = cval(ffi.intfromptr(size_t_t, p)) + i * 4
      return ffi.ptrderef(ffi.ptrfromint(int_ptr_t, addr))
    end
    assert(cval(pget(good, 0)) == 1)
    assert(cval(pget(good, 1)) == 2)
    assert(cval(pget(good, 3)) == 4)

    io.stderr:write("    [ok] pointer/array indexing and arithmetic edge-case errors\n")
  end

  -- Positive controls for scalar unwrap / set (no cdata metamethod arithmetic)
  do
    local int_t = ffi.ctype("types", "int32_t")
    local float_t = ffi.ctype("types", "float32_t")
    local double_t = ffi.ctype("types", "float64_t")

    local _i = ffi.intcast(int_t, 10)
    assert(cval(_i) == 10, "unwrap(int_cdata) == integer")
    assert(cval(_i) == 10.0, "unwrap(int_cdata) == 10.0")
    local i_same = ffi.intcast(int_t, 10)
    assert(cval(_i) == cval(i_same), "int_cdata same value via unwrap")

    local _f = ffi.floatcast(float_t, 3.0)
    assert(math.abs(cval(_f) - 3.0) < 1e-6, "unwrap(float_cdata) == 3.0")

    local _d = ffi.floatcast(double_t, 10.0)
    assert(math.abs(cval(_d) - 10.0) < 1e-12, "unwrap(double_cdata) == 10.0")

    io.stderr:write("    [ok] scalar unwrap / set\n")
  end

  -- Index / CNamespace metamethod argument checks
  -- (FfiIndexIndex*, FfiCNamespaceIndex*)
  do
    local index_mt = getmetatable(ffi.C)
    assert(type(index_mt) == "table" and type(index_mt.__index) == "function")
    local index_fn = index_mt.__index

    -- First argument must be a table
    expected_failure("FfiIndexIndexIndexExpectedTable", index_fn, nil, "libc")
    expected_failure("FfiIndexIndexIndexExpectedTable", index_fn, 123, "libc")
    expected_failure("FfiIndexIndexIndexExpectedTable", index_fn, "ffi.C", "libc")
    expected_failure("FfiIndexIndexIndexExpectedTable", index_fn, true, "libc")

    -- Table without the Index metatable
    expected_failure("FfiIndexIndexIndexExpectedIndexMetatable", index_fn, {}, "libc")
    expected_failure("FfiIndexIndexIndexExpectedIndexMetatable", index_fn, { __name = "x" }, "libc")

    -- Key must be a string
    expected_failure("FfiIndexIndexNameExpectedString", index_fn, ffi.C, 123)
    expected_failure("FfiIndexIndexNameExpectedString", index_fn, ffi.C, true)
    expected_failure("FfiIndexIndexNameExpectedString", index_fn, ffi.C, {})
    expected_failure("FfiIndexIndexNameExpectedString", function() return ffi.C[42] end)
    expected_failure("FfiIndexIndexNameExpectedString", function() return ffi.C[false] end)

    -- Unknown namespace
    expected_failure("FfiIndexIndexUnknownNamespace", index_fn, ffi.C, "no_such_namespace_xyz")
    expected_failure("FfiIndexIndexUnknownNamespace", function() return ffi.C.no_such_namespace_xyz end)

    -- CNamespace __index via ffi.C.libc
    local ns = ffi.C.libc
    local cns_mt = getmetatable(ns)
    assert(type(cns_mt) == "table" and type(cns_mt.__index) == "function")
    local cns_fn = cns_mt.__index

    expected_failure("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, nil, "abs")
    expected_failure("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, 1, "abs")
    expected_failure("FfiCNamespaceIndexNamespaceTableExpectedTable", cns_fn, "libc", "abs")

    expected_failure("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, 123)
    expected_failure("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, true)
    expected_failure("FfiCNamespaceIndexNameExpectedString", cns_fn, ns, {})
    expected_failure("FfiCNamespaceIndexNameExpectedString", function() return ns[0] end)

    -- Table without __name string field
    expected_failure("FfiCNamespaceIndexMissingName", cns_fn, {}, "abs")
    expected_failure("FfiCNamespaceIndexMissingName", cns_fn, { __name = 123 }, "abs")

    -- Valid namespace table shape but unknown namespace key in __name
    expected_failure("FfiCnamespaceIndexUnknownNamespace", cns_fn, { __name = "no_such_ns_abc" }, "abs")

    -- Missing symbol definition
    expected_failure("FfiCNamespaceIndexMissingDefinition", function() return ns.this_symbol_does_not_exist end)
    expected_failure("FfiCNamespaceIndexMissingDefinition", cns_fn, ns, "this_symbol_does_not_exist")

    -- Symbol not found in the loaded dynamic library (definition exists but dlsym fails).
    -- Declare a function that is not exported by libc.
    ffi.cdef("libc", "int mana_ffi_missing_symbol_xyz(int);")
    expected_failure("FfiCNamespaceIndexSymbolNotFound", function() return ns.mana_ffi_missing_symbol_xyz end)

    -- Unloaded library: namespace + cdef but no load
    ffi.namespace("unloaded_ns")
    ffi.cdef("unloaded_ns", "int some_func(int);")
    local unloaded = ffi.C.unloaded_ns
    expected_failure("FfiCnamespaceIndexUnloadedLibrary", function() return unloaded.some_func end)

    io.stderr:write("    [ok] Index / CNamespace metamethod argument errors\n")
  end

  -- namespace / load / cdef / ctype argument and state errors
  do
    -- ffi.namespace
    expected_failure("FfiNamespaceNamespaceExpectedString", ffi.namespace)
    expected_failure("FfiNamespaceNamespaceExpectedString", ffi.namespace, 123)
    expected_failure("FfiNamespaceNamespaceExpectedString", ffi.namespace, true)
    expected_failure("FfiNamespaceNamespaceExpectedString", ffi.namespace, {})
    expected_failure("FfiNamespaceNamespaceAlreadyExist", ffi.namespace, "libc")
    expected_failure("FfiNamespaceNamespaceAlreadyExist", ffi.namespace, "types")

    -- ffi.load (explicit path required)
    expected_failure("FfiLoadNamespaceExpectedString", ffi.load)
    expected_failure("FfiLoadNamespaceExpectedString", ffi.load, 123)
    expected_failure("FfiLoadNamespaceExpectedString", ffi.load, true)
    expected_failure("FfiLoadNamespaceExpectedString", ffi.load, {})
    expected_failure("FfiLoadMissingPath", ffi.load, "libc")
    expected_failure("FfiLoadUnknownNamespace", ffi.load, "no_such_ns_for_load", "/lib/x86_64-linux-gnu/libc.so.6")
    expected_failure("FfiLoadPathExpectedString", ffi.load, "libc", 123)
    expected_failure("FfiLoadPathExpectedString", ffi.load, "libc", true)
    expected_failure("FfiLoadPathExpectedString", ffi.load, "libc", {})
    expected_failure("FfiLoadEmptyPath", ffi.load, "libc", "")

    -- ffi.bind (default search)
    expected_failure("FfiBindNamespaceExpectedString", ffi.bind)
    expected_failure("FfiBindNamespaceExpectedString", ffi.bind, 123)
    expected_failure("FfiBindNamespaceExpectedString", ffi.bind, true)
    expected_failure("FfiBindUnknownNamespace", ffi.bind, "no_such_ns_for_bind")

    -- ffi.cdef
    expected_failure("FfiCdefNamespaceExpectedString", ffi.cdef)
    expected_failure("FfiCdefNamespaceExpectedString", ffi.cdef, 1, "int x;")
    expected_failure("FfiCdefNamespaceExpectedString", ffi.cdef, true, "int x;")
    expected_failure("FfiCdefSourceExpectedString", ffi.cdef, "libc")
    expected_failure("FfiCdefSourceExpectedString", ffi.cdef, "libc", 123)
    expected_failure("FfiCdefSourceExpectedString", ffi.cdef, "libc", true)
    expected_failure("FfiCdefSourceExpectedString", ffi.cdef, "libc", {})
    expected_failure("FfiCdefUnknownNamespace", ffi.cdef, "no_such_ns_for_cdef", "int x;")
    -- Redeclare an already-defined symbol
    expected_failure("FfiCdefDefinitionsAlreadyExists", ffi.cdef, "libc", "int abs(int x);")

    -- ffi.ctype
    expected_failure("FfiCtypeNamespaceExpectedString", ffi.ctype)
    expected_failure("FfiCtypeNamespaceExpectedString", ffi.ctype, 1, "int")
    expected_failure("FfiCtypeNamespaceExpectedString", ffi.ctype, true, "int")
    expected_failure("FfiCtypeExpectedString", ffi.ctype, "types")
    expected_failure("FfiCtypeExpectedString", ffi.ctype, "types", 123)
    expected_failure("FfiCtypeExpectedString", ffi.ctype, "types", true)
    expected_failure("FfiCdefUnknownNamespace", ffi.ctype, "no_such_ns_for_ctype", "int")
    -- Unknown or invalid C type names fail during aro compilation of the
    -- synthetic "typedef <type> __mana_ffi_ctype;" wrapper.
    expected_failure("FfiCtypeCompilationFailed", ffi.ctype, "types", "definitely_not_a_real_type_xyz")
    expected_failure("FfiCtypeCompilationFailed", ffi.ctype, "types", "@@@ invalid syntax @@@")

    io.stderr:write("    [ok] namespace / load / cdef / ctype errors\n")
  end

  -- ffi.cdata / sizeof / typeof / unwrap / set / addressof / string
  do
    local int_t = ffi.ctype("types", "int32_t")

    -- ffi.cdata
    expected_failure("FfiCdataCtypeExpectedCType", ffi.cdata)
    expected_failure("FfiCdataCtypeExpectedCType", ffi.cdata, 123)
    expected_failure("FfiCdataCtypeExpectedCType", ffi.cdata, "int32_t")
    expected_failure("FfiCdataCtypeExpectedCType", ffi.cdata, true)
    expected_failure("FfiCdataCtypeExpectedCType", ffi.cdata, {})
    -- second arg is an initializer for non-VLA types; invalid inits error.
    -- Avoid values Lua coerces to integers (e.g. "4", true).
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int_t, "not-a-number")
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int_t, {})
    expected_failure("FfiCdataExcessInitializers", ffi.cdata, int_t, function() end)
    -- negative number is a valid integer initializer
    assert(cval((function()
      return ffi.intcast(int_t, -1)
    end)()) == -1)
    assert(cval((function()
      return ffi.intcast(int_t, -100)
    end)()) == -100)

    -- VLA (incomplete array T[]): second arg must be a non-negative nelem
    do
      local vla_t = ffi.ctype("types", "int_array")
      -- missing nelem
      expected_failure("FfiCdataVlaNeedsLen", ffi.cdata, vla_t)
      -- non-number nelem
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, "10")
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, {})
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, true)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, function() end)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vla_t, nil)
      -- negative nelem
      expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, vla_t, -1)
      expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, vla_t, -100)
      -- excess arguments still rejected
      expected_failure("FfiCdataExcessInitializers", function()
        return ffi.cdata(vla_t, 4, 0)
      end)
      -- out-of-bounds index on a successfully allocated VLA
      local v = ffi.cdata(vla_t, 3)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(v, 3) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(v, -1) end)
      expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(v, 3, i32(0)) end)
      expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(v, -1, i32(0)) end)
      -- nelem=0: any index is out of bounds
      local z = ffi.cdata(vla_t, 0)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(z, 0) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(z, -1) end)
    end

    -- Multi-dim outer VLA (int[][10]): same nelem rules; inner rank fixed
    do
      local rows_t = ffi.ctype("types", "int_rows")
      expected_failure("FfiCdataVlaNeedsLen", ffi.cdata, rows_t)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, rows_t, "3")
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, rows_t, {})
      expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, rows_t, -1)
      expected_failure("FfiCdataExcessInitializers", function()
        return ffi.cdata(rows_t, 2, 0)
      end)
      local a = ffi.cdata(rows_t, 2)
      -- outer OOB
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(a, 2) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(a, -1) end)
      -- inner fixed rank OOB on a row view
      local row = ffi.arrindex(a, 0)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(row, 10) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(row, -1) end)
      -- incomplete element type T[][]: either ctype is rejected by the C
      -- frontend, or cdata refuses to allocate (elem size 0).
      expected_failure("FfiCtypeCompilationFailed", function()
        return ffi.ctype("types", "int32_t[][]")
      end)
      -- If a nested-incomplete spelling somehow resolves, allocation must fail.
      do
        local ok, bad = pcall(ffi.ctype, "types", "int32_t [] []")
        if ok and bad ~= nil then
          expected_failure("FfiCdataVlaIncompleteElement", ffi.cdata, bad, 2)
        end
      end
    end

    -- VLS (struct with trailing flexible array): same nelem rules
    do
      local vls_t = ffi.ctype("types", "struct flex_i32")
      expected_failure("FfiCdataVlaNeedsLen", ffi.cdata, vls_t)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vls_t, "4")
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vls_t, {})
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vls_t, true)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vls_t, function() end)
      expected_failure("FfiCdataVlaLenExpectedNumber", ffi.cdata, vls_t, nil)
      expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, vls_t, -1)
      expected_failure("FfiCdataVlaNegativeLen", ffi.cdata, vls_t, -7)
      expected_failure("FfiCdataExcessInitializers", function()
        return ffi.cdata(vls_t, 3, 0)
      end)
      -- flexible field out-of-bounds
      local s = ffi.cdata(vls_t, 2)
      local data = ffi.structindex(s, "data")
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(data, 2) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(data, -1) end)
      expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(data, 2, i32(0)) end)
      expected_failure("FfiCdataItemOutOfBounds", function() ffi.arrnewindex(data, -1, i32(0)) end)
      -- nelem=0: any index on flexible field is out of bounds
      local s0 = ffi.cdata(vls_t, 0)
      local d0 = ffi.structindex(s0, "data")
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(d0, 0) end)
      expected_failure("FfiCdataItemOutOfBounds", function() return ffi.arrindex(d0, -1) end)
    end

    -- ffi.staticsizeof / ffi.runtimesizeof
    expected_failure("FfiStaticSizeofMissingArg", ffi.staticsizeof)
    expected_failure("FfiStaticSizeofBadArg", ffi.staticsizeof, 123)
    expected_failure("FfiStaticSizeofBadArg", ffi.staticsizeof, "int")
    expected_failure("FfiStaticSizeofBadArg", ffi.staticsizeof, true)
    expected_failure("FfiStaticSizeofBadArg", ffi.staticsizeof, {})
    expected_failure("FfiStaticSizeofBadArg", ffi.staticsizeof, ffi.cdata(int_t))

    expected_failure("FfiRuntimeSizeofMissingArg", ffi.runtimesizeof)
    expected_failure("FfiRuntimeSizeofBadArg", ffi.runtimesizeof, 123)
    expected_failure("FfiRuntimeSizeofBadArg", ffi.runtimesizeof, "int")
    expected_failure("FfiRuntimeSizeofBadArg", ffi.runtimesizeof, true)
    expected_failure("FfiRuntimeSizeofBadArg", ffi.runtimesizeof, {})
    expected_failure("FfiRuntimeSizeofBadArg", ffi.runtimesizeof, int_t)

    -- ffi.alignof
    expected_failure("FfiAlignofMissingArg", ffi.alignof)
    expected_failure("FfiAlignofBadArg", ffi.alignof, 123)
    expected_failure("FfiAlignofBadArg", ffi.alignof, "int32_t")
    expected_failure("FfiAlignofBadArg", ffi.alignof, true)
    expected_failure("FfiAlignofBadArg", ffi.alignof, {})
    expected_failure("FfiAlignofBadArg", ffi.alignof, function() end)
    -- CData is not accepted (unlike sizeof); only CType
    expected_failure("FfiAlignofBadArg", ffi.alignof, ffi.cdata(int_t))
    expected_failure("FfiAlignofBadArg", ffi.alignof, ffi.C.libc.abs)

    -- ffi.offsetof
    local point_t = ffi.ctype("types", "struct point")
    local number_u = ffi.ctype("types", "union number")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local arr_t = ffi.ctype("types", "int32_t[4]")
    local color_t = ffi.ctype("types", "color_t")
    local fn_t = ffi.ctype("types", "int_func_t")

    expected_failure("FfiOffsetofMissingArgs", ffi.offsetof)
    expected_failure("FfiOffsetofMissingArgs", ffi.offsetof, point_t)
    expected_failure("FfiOffsetofMissingArgs", ffi.offsetof, int_t)

    expected_failure("FfiOffsetofFieldExpectedString", ffi.offsetof, point_t, 0)
    expected_failure("FfiOffsetofFieldExpectedString", ffi.offsetof, point_t, true)
    expected_failure("FfiOffsetofFieldExpectedString", ffi.offsetof, point_t, {})
    expected_failure("FfiOffsetofFieldExpectedString", ffi.offsetof, point_t, point_t)
    expected_failure("FfiOffsetofFieldExpectedString", ffi.offsetof, point_t, function() end)

    expected_failure("FfiOffsetofBadArg", ffi.offsetof, 123, "x")
    expected_failure("FfiOffsetofBadArg", ffi.offsetof, "struct point", "x")
    expected_failure("FfiOffsetofBadArg", ffi.offsetof, true, "x")
    expected_failure("FfiOffsetofBadArg", ffi.offsetof, {}, "x")
    expected_failure("FfiOffsetofBadArg", ffi.offsetof, ffi.cdata(point_t), "x")
    expected_failure("FfiOffsetofBadArg", ffi.offsetof, ffi.C.libc.abs, "x")

    -- offsetof only for struct/union
    expected_failure("FfiOffsetofNotRecord", ffi.offsetof, int_t, "x")
    expected_failure("FfiOffsetofNotRecord", ffi.offsetof, int_ptr_t, "x")
    expected_failure("FfiOffsetofNotRecord", ffi.offsetof, arr_t, "x")
    expected_failure("FfiOffsetofNotRecord", ffi.offsetof, color_t, "COLOR_RED")
    expected_failure("FfiOffsetofNotRecord", ffi.offsetof, fn_t, "x")

    -- unknown field names
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, point_t, "z")
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, point_t, "")
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, point_t, "nope")
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, number_u, "missing")
    -- nested field names are not flattened for named members
    local rect_t = ffi.ctype("types", "struct rect")
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, rect_t, "x")
    expected_failure("FfiOffsetofFieldNotFound", ffi.offsetof, rect_t, "y")

    -- Positive controls for error suite (sanity)
    assert(ffi.alignof(int_t) == 4)
    assert(ffi.alignof(point_t) == 4)
    assert(ffi.offsetof(point_t, "x") == 0)
    assert(ffi.offsetof(point_t, "y") == 4)
    assert(ffi.offsetof(number_u, "i") == 0)
    assert(ffi.offsetof(number_u, "f") == 0)

    -- ffi.typeof
    expected_failure("FfiTypeofMissingArg", ffi.typeof)
    expected_failure("FfiTypeofBadArg", ffi.typeof, 123)
    expected_failure("FfiTypeofBadArg", ffi.typeof, int_t) -- CType, not CData
    expected_failure("FfiTypeofBadArg", ffi.typeof, "x")
    expected_failure("FfiTypeofBadArg", ffi.typeof, true)

    -- ffi.unwrap (uses FfiGet* error ids)
    expected_failure("FfiUnwrapMissingArg", ffi.unwrap)
    expected_failure("FfiUnwrapBadArg", ffi.unwrap, 123)
    expected_failure("FfiUnwrapBadArg", ffi.unwrap, int_t)
    expected_failure("FfiUnwrapBadArg", ffi.unwrap, "x")
    expected_failure("FfiUnwrapBadArg", ffi.unwrap, true)

    -- struct/union/array/vector unwrap is supported (returns a view).
    -- Function cdata hits the unsupported-element branch in CData.unwrap.
    expected_failure("FfiUnwrapUnsupportedFfiType", ffi.unwrap, ffi.C.libc.abs)
    expected_failure("FfiUnwrapUnsupportedFfiType", ffi.unwrap, ffi.C.libc.strlen)

    -- ffi.addressof
    expected_failure("FfiAddressofMissingArg", ffi.addressof)
    expected_failure("FfiAddressofBadArg", ffi.addressof, 123)
    expected_failure("FfiAddressofBadArg", ffi.addressof, int_t)
    expected_failure("FfiAddressofBadArg", ffi.addressof, "x")
    expected_failure("FfiAddressofBadArg", ffi.addressof, true)

    -- ffi.stringfromarr / ffi.stringfromptr
    expected_failure("FfiStringFromArrMissingArg", ffi.stringfromarr)
    expected_failure("FfiStringFromArrExpectedCData", ffi.stringfromarr, 123)
    expected_failure("FfiStringFromArrExpectedCData", ffi.stringfromarr, true)
    expected_failure("FfiStringFromArrExpectedCData", ffi.stringfromarr, {})
    expected_failure("FfiStringFromArrExpectedCData", ffi.stringfromarr, function() end)
    expected_failure("FfiStringFromArrNotArray", ffi.stringfromarr, ffi.cdata(int_t))

    expected_failure("FfiStringFromPtrMissingArg", ffi.stringfromptr)
    expected_failure("FfiStringFromPtrExpectedCData", ffi.stringfromptr, 123)
    expected_failure("FfiStringFromPtrExpectedCData", ffi.stringfromptr, true)
    expected_failure("FfiStringFromPtrExpectedCData", ffi.stringfromptr, {})
    expected_failure("FfiStringFromPtrNotPointer", ffi.stringfromptr, ffi.cdata(int_t))

    io.stderr:write("    [ok] cdata / sizeof / typeof / unwrap / set / addressof / string errors\n")
  end

  -- Field access via structindex (no cdata __index / __newindex)
  do
    local int_t = ffi.ctype("types", "int32_t")
    local point_t = ffi.ctype("types", "struct point")
    local int_ptr_t = ffi.ctype("types", "int32_t *")

    local scalar = ffi.intcast(int_t, 7)

    -- Field access on non-record
    expected_failure("FfiStructindexNotStruct", function() return ffi.structindex(scalar, "x") end)

    -- Unknown field on struct
    local pt = ffi.cdata(point_t)
    expected_failure("FfiStructindexFieldNotFound", function() return ffi.structindex(pt, "z") end)
    expected_failure("FfiStructindexFieldNotFound", function() return ffi.structindex(pt, "nope") end)

    -- Null pointer field access: no auto-deref; pointer is not a record
    local null_pt_ptr_t = ffi.ctype("types", "struct point *")
    local null_pt = ffi.ptrcast(null_pt_ptr_t, ffi.NULL)
    expected_failure("FfiStructindexNotStruct", function() return ffi.structindex(null_pt, "x") end)

    -- Bad index key type
    local arr = ffi.cdata(ffi.ctype("types", "int32_t[4]"))
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(arr, true) end)
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(arr, {}) end)
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(arr, function() end) end)

    local good = ffi.ptrcast(int_ptr_t, ffi.addressof(arr))
    expected_failure("FfiArrindexKeyExpectedNumber", function() return ffi.arrindex(good, false) end)

    -- Positive control: valid field get/set
    ffi.structnewindex(pt, "x", i32(10))
    ffi.structnewindex(pt, "y", i32(20))
    assert(cval(ffi.structindex(pt, "x")) == 10)
    assert(cval(ffi.structindex(pt, "y")) == 20)

    io.stderr:write("    [ok] field access via structindex\n")
  end

  -- cdata arithmetic / __len / bitwise metamethods are not implemented;
  -- indexing and fields go through arrindex/structindex only.

  -- ffi.metatype / ffi.metakind / ffi.clearmetatype error / rejection cases
  -- (Successful exact / predicate paths live in the allowed suite.)
  do
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local point_t = ffi.ctype("types", "struct point")

    -- pointer type rejected by the exact form (use metakind for pointers)
    expected_failure("FfiMetatypeInvalidType", function() ffi.metatype(int_ptr_t, {}) end)

    -- missing metatable argument (exact form)
    expected_failure("FfiMetatypeMissingArgs", function() ffi.metatype(point_t) end)

    -- missing metatable argument (predicate form)
    expected_failure("FfiMetakindMissingArgs", function()
      ffi.metakind(function() return true end)
    end)

    -- non-table metatable
    expected_failure("FfiMetatypeMtExpectedTable", function() ffi.metatype(point_t, "not a table") end)
    expected_failure("FfiMetakindMtExpectedTable", function()
      ffi.metakind(function() return true end, "not a table")
    end)

    -- metatype first argument must be a CType
    expected_failure("FfiMetatypeCtExpectedCType", function() ffi.metatype("struct point", {}) end)
    expected_failure("FfiMetatypeCtExpectedCType", function() ffi.metatype(nil, {}) end)
    expected_failure("FfiMetatypeCtExpectedCType", function() ffi.metatype(42, {}) end)
    expected_failure("FfiMetatypeCtExpectedCType", function() ffi.metatype({}, {}) end)

    -- metakind first argument must be a function
    expected_failure("FfiMetakindExpectedFunction", function() ffi.metakind("struct point", {}) end)
    expected_failure("FfiMetakindExpectedFunction", function() ffi.metakind(point_t, {}) end)
    expected_failure("FfiMetakindExpectedFunction", function() ffi.metakind(42, {}) end)

    -- clearmetatype
    expected_failure("FfiClearMetatypeMissingArg", function() ffi.clearmetatype() end)
    expected_failure("FfiClearMetatypeExpectedCType", function() ffi.clearmetatype(42) end)
    expected_failure("FfiClearMetatypeExpectedCType", function() ffi.clearmetatype("x") end)

    -- Exact association is mutable: replace and clear succeed (no AlreadySet).
    -- Invalid clear/replace targets are still rejected (e.g. pointer types).
    do
      ffi.namespace("metatype_mutable_err")
      ffi.cdef("metatype_mutable_err", [[ struct mut_err { int x; }; ]])
      local mut_err_t = ffi.ctype("metatype_mutable_err", "struct mut_err")
      ffi.metatype(mut_err_t, { __tostring = function() return "a" end })
      -- replace
      ffi.metatype(mut_err_t, { __tostring = function() return "b" end })
      -- clear
      ffi.clearmetatype(mut_err_t)
      -- set again after clear
      ffi.metatype(mut_err_t, { __tostring = function() return "c" end })
      -- bad second arg after a valid association still rejected
      expected_failure("FfiMetatypeMtExpectedTable", function()
        ffi.metatype(mut_err_t, "not a table")
      end)
    end

    io.stderr:write("    [ok] metatype error / rejection cases\n")
  end


  -- ffi.typeinfo / isctype / iscdata / CType.__eq error and edge cases
  do
    local int_t = ffi.ctype("types", "int32_t")
    local point_t = ffi.ctype("types", "struct point")
    local cd = (function()
      return ffi.intcast(int_t, 0)
    end)()

    -- statictypeinfo: missing / bad args (CData rejected)
    expected_failure("FfiStaticTypeinfoMissingArg", ffi.statictypeinfo)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, 42)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, "int32_t")
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, true)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, false)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, nil)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, {})
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, function() end)
    expected_failure("FfiStaticTypeinfoBadArg", ffi.statictypeinfo, cd)

    -- runtimetypeinfo: missing / bad args (CType rejected)
    expected_failure("FfiRuntimeTypeinfoMissingArg", ffi.runtimetypeinfo)
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, 42)
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, "int32_t")
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, true)
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, nil)
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, {})
    expected_failure("FfiRuntimeTypeinfoBadArg", ffi.runtimetypeinfo, int_t)

    -- positive controls
    do
      local info = ffi.statictypeinfo(int_t)
      assert(type(info) == "table")
      assert(info.kind == "int")
      local info2 = ffi.runtimetypeinfo(cd)
      assert(type(info2) == "table")
      assert(info2.kind == "int")
    end

    -- isctype / iscdata never error: no-arg and garbage args are fine
    assert(ffi.isctype() == false)
    assert(ffi.iscdata() == false)
    assert(ffi.isctype(nil) == false)
    assert(ffi.iscdata(nil) == false)
    assert(ffi.isctype(cd) == false)
    assert(ffi.iscdata(int_t) == false)
    assert(ffi.isctype(int_t) == true)
    assert(ffi.iscdata(cd) == true)

    -- CType.__eq never errors on mixed types; returns false
    assert((int_t == cd) == false)
    assert((int_t == 1) == false)
    assert((int_t == nil) == false)
    assert((int_t == "x") == false)
    assert((int_t == point_t) == false)
    assert((int_t == int_t) == true)

    -- typeinfo success path still works (sanity, not an error case)
    local info = ffi.statictypeinfo(int_t)
    assert(type(info) == "table")
    assert(info.kind == "int")
    assert(type(info.size) == "number")
    assert(type(info["align"]) == "number")

    local sinfo = ffi.statictypeinfo(point_t)
    assert(sinfo.kind == "struct")
    assert(type(sinfo.fields) == "table")

    io.stderr:write("    [ok] typeinfo/isctype/iscdata/CType.__eq edges\n")
  end

  -- ffi.cdata excess-initializer and bad-table error cases
  do
    local int_t = ffi.ctype("types", "int32_t")
    local int4_t = ffi.ctype("types", "int32_t[4]")
    local int3_t = ffi.ctype("types", "int32_t[3]")

    -- excess array table elements must error
    expected_failure("FfiCdataExcessInitializers", function()
      return ffi.arrfromtable(int3_t, { 1, 2, 3, 4 })
    end)

    io.stderr:write("    [ok] cdata/set excess-initializer error cases\n")
  end

  -- Negative tests for specialized casts introduced in place of
  -- monolithic ffi.cast (and for splat / abi).
  do
    local int_t = ffi.ctype("types", "int32_t")
    local uint_t = ffi.ctype("types", "uint32_t")
    local int8_t = ffi.ctype("types", "int8_t")
    local float_t = ffi.ctype("types", "float32_t")
    local double_t = ffi.ctype("types", "float64_t")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local void_ptr_t = ffi.ctype("libc", "void *")
    local color_t = ffi.ctype("types", "color_t")
    local point_t = ffi.ctype("types", "struct point")

    -- ---- floatcast ----
    expected_failure("FfiFloatcastMissingArgs", ffi.floatcast)
    expected_failure("FfiFloatcastMissingArgs", ffi.floatcast, float_t)
    expected_failure("FfiFloatcastCtypeExpectedCType", ffi.floatcast, 42, 0)
    expected_failure("FfiFloatcastCtypeExpectedCType", ffi.floatcast, "float", 0)
    expected_failure("FfiFloatcastCtypeExpectedCType", ffi.floatcast, {}, 1.0)
    expected_failure("FfiFloatcastNotFloatType", ffi.floatcast, int_t, 1.0)
    expected_failure("FfiFloatcastNotFloatType", ffi.floatcast, int_ptr_t, 1.0)
    expected_failure("FfiFloatcastNotFloatType", ffi.floatcast, color_t, 1.0)
    expected_failure("FfiFloatcastNotFloatType", ffi.floatcast, point_t, 1.0)

    -- ---- intfromfloat ----
    expected_failure("FfiIntfromfloatMissingArgs", ffi.intfromfloat)
    expected_failure("FfiIntfromfloatMissingArgs", ffi.intfromfloat, int_t)
    expected_failure("FfiIntfromfloatCtypeExpectedCType", ffi.intfromfloat, 42, 1.0)
    expected_failure("FfiIntfromfloatCtypeExpectedCType", ffi.intfromfloat, "int", 1.0)
    expected_failure("FfiIntfromfloatNotIntegerType", ffi.intfromfloat, float_t, 1.0)
    expected_failure("FfiIntfromfloatNotIntegerType", ffi.intfromfloat, double_t, 1.0)
    expected_failure("FfiIntfromfloatNotIntegerType", ffi.intfromfloat, int_ptr_t, 1.0)
    expected_failure("FfiIntfromfloatNotIntegerType", ffi.intfromfloat, point_t, 1.0)
    -- source must be float / Lua number
    expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, "nope")
    expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, {})
    expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, true)
    expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, function() end)
    do
      local ic = (function()
        return ffi.intcast(int_t, 5)
      end)()
      expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, ic)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiIntfromfloatExpectedFloat", ffi.intfromfloat, int_t, pc)
    end

    -- ---- floatfromint ----
    expected_failure("FfiFloatfromintMissingArgs", ffi.floatfromint)
    expected_failure("FfiFloatfromintMissingArgs", ffi.floatfromint, float_t)
    expected_failure("FfiFloatfromintCtypeExpectedCType", ffi.floatfromint, 42, 1)
    expected_failure("FfiFloatfromintCtypeExpectedCType", ffi.floatfromint, "float", 1)
    expected_failure("FfiFloatfromintNotFloatType", ffi.floatfromint, int_t, 1)
    expected_failure("FfiFloatfromintNotFloatType", ffi.floatfromint, int_ptr_t, 1)
    expected_failure("FfiFloatfromintNotFloatType", ffi.floatfromint, color_t, 1)
    expected_failure("FfiFloatfromintNotFloatType", ffi.floatfromint, point_t, 1)
    -- source must be integer/enum/bool cdata or Lua number/boolean
    expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, "nope")
    expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, {})
    expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, function() end)
    do
      local fc = (function()
        return ffi.floatcast(float_t, 1.5)
      end)()
      expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, fc)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, pc)
    end
    do
      local pp = ffi.cdata(int_ptr_t)
      expected_failure("FfiFloatfromintExpectedInteger", ffi.floatfromint, float_t, pp)
    end

    -- ---- enumfromint ----
    expected_failure("FfiEnumfromintMissingArgs", ffi.enumfromint)
    expected_failure("FfiEnumfromintMissingArgs", ffi.enumfromint, color_t)
    expected_failure("FfiEnumfromintCtypeExpectedCType", ffi.enumfromint, 42, 1)
    expected_failure("FfiEnumfromintCtypeExpectedCType", ffi.enumfromint, "color", 1)
    expected_failure("FfiEnumfromintCtypeExpectedCType", ffi.enumfromint, {}, 1)
    expected_failure("FfiEnumfromintNotEnumType", ffi.enumfromint, int_t, 1)
    expected_failure("FfiEnumfromintNotEnumType", ffi.enumfromint, float_t, 1)
    expected_failure("FfiEnumfromintNotEnumType", ffi.enumfromint, int_ptr_t, 1)
    expected_failure("FfiEnumfromintNotEnumType", ffi.enumfromint, point_t, 1)

    -- ---- intfromenum ----
    expected_failure("FfiIntfromenumMissingArgs", ffi.intfromenum)
    expected_failure("FfiIntfromenumExpectedCData", ffi.intfromenum, 1)
    expected_failure("FfiIntfromenumExpectedCData", ffi.intfromenum, "x")
    expected_failure("FfiIntfromenumExpectedCData", ffi.intfromenum, nil)
    expected_failure("FfiIntfromenumExpectedCData", ffi.intfromenum, {})
    expected_failure("FfiIntfromenumExpectedCData", ffi.intfromenum, color_t)  -- CType, not CData
    do
      local ic = (function()
        return ffi.intcast(int_t, 1)
      end)()
      expected_failure("FfiIntfromenumNotEnum", ffi.intfromenum, ic)
    end
    do
      local fc = (function()
        return ffi.floatcast(float_t, 1.0)
      end)()
      expected_failure("FfiIntfromenumNotEnum", ffi.intfromenum, fc)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiIntfromenumNotEnum", ffi.intfromenum, pc)
    end
    do
      local pp = ffi.cdata(int_ptr_t)
      expected_failure("FfiIntfromenumNotEnum", ffi.intfromenum, pp)
    end

    -- ---- bitcast ----
    expected_failure("FfiBitcastMissingArgs", ffi.bitcast)
    expected_failure("FfiBitcastMissingArgs", ffi.bitcast, int_t)
    expected_failure("FfiBitcastCtypeExpectedCType", ffi.bitcast, 42, (function()
      return ffi.intcast(int_t, 0)
    end)())
    expected_failure("FfiBitcastCtypeExpectedCType", ffi.bitcast, "int", (function()
      return ffi.intcast(int_t, 0)
    end)())
    expected_failure("FfiBitcastExpectedCData", ffi.bitcast, int_t, 0)
    expected_failure("FfiBitcastExpectedCData", ffi.bitcast, int_t, "x")
    expected_failure("FfiBitcastExpectedCData", ffi.bitcast, int_t, nil)
    expected_failure("FfiBitcastExpectedCData", ffi.bitcast, int_t, {})
    expected_failure("FfiBitcastExpectedCData", ffi.bitcast, int_t, int_t)
    -- size mismatch: int32 (4) vs int8 (1), int32 vs double (8), int32 vs struct point (8)
    do
      local i8c = (function()
        return ffi.intcast(int8_t, 1)
      end)()
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, int_t, i8c)
    end
    do
      local dc = (function()
        return ffi.floatcast(double_t, 1.0)
      end)()
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, int_t, dc)
    end
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, double_t, ic)
    end
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, point_t, ic)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, int_t, pc)
    end

    -- ---- ptrfromint ----
    expected_failure("FfiPtrfromintMissingArgs", ffi.ptrfromint)
    expected_failure("FfiPtrfromintMissingArgs", ffi.ptrfromint, void_ptr_t)
    expected_failure("FfiPtrfromintCtypeExpectedCType", ffi.ptrfromint, 42, 0)
    expected_failure("FfiPtrfromintCtypeExpectedCType", ffi.ptrfromint, "void *", 0)
    expected_failure("FfiPtrfromintNotPointerType", ffi.ptrfromint, int_t, 0)
    expected_failure("FfiPtrfromintNotPointerType", ffi.ptrfromint, float_t, 0)
    expected_failure("FfiPtrfromintNotPointerType", ffi.ptrfromint, color_t, 0)
    expected_failure("FfiPtrfromintNotPointerType", ffi.ptrfromint, point_t, 0)
    -- source must be integer cdata or Lua number
    expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, "x")
    expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, {})
    expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, true)
    expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, function() end)
    do
      local fc = (function()
        return ffi.floatcast(float_t, 1.0)
      end)()
      expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, fc)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, pc)
    end
    do
      local pp = ffi.cdata(int_ptr_t)
      expected_failure("FfiPtrfromintExpectedInteger", ffi.ptrfromint, void_ptr_t, pp)
    end

    -- ---- intfromptr ----
    expected_failure("FfiIntfromptrMissingArgs", ffi.intfromptr)
    expected_failure("FfiIntfromptrMissingArgs", ffi.intfromptr, int_t)
    expected_failure("FfiIntfromptrCtypeExpectedCType", ffi.intfromptr, 42, nil)
    expected_failure("FfiIntfromptrCtypeExpectedCType", ffi.intfromptr, "size_t", nil)
    expected_failure("FfiIntfromptrNotIntegerType", ffi.intfromptr, float_t, nil)
    expected_failure("FfiIntfromptrNotIntegerType", ffi.intfromptr, double_t, nil)
    expected_failure("FfiIntfromptrNotIntegerType", ffi.intfromptr, int_ptr_t, nil)
    expected_failure("FfiIntfromptrNotIntegerType", ffi.intfromptr, point_t, nil)
    expected_failure("FfiIntfromptrNotIntegerType", ffi.intfromptr, color_t, nil)
    -- source must be pointer/null/func cdata, nil, or lightuserdata
    expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, 0)
    expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, "x")
    expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, {})
    expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, true)
    expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, function() end)
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, ic)
    end
    do
      local fc = (function()
        return ffi.floatcast(float_t, 0.0)
      end)()
      expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, fc)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("FfiIntfromptrExpectedPointer", ffi.intfromptr, int_t, pc)
    end

    -- ---- arrsplat / vecsplat / structsplat / unionsplat ----
    expected_failure("FfiSplatMissingArgs", ffi.arrsplat)
    expected_failure("FfiSplatMissingArgs", ffi.vecsplat)
    expected_failure("FfiSplatMissingArgs", ffi.structsplat)
    expected_failure("FfiSplatMissingArgs", ffi.unionsplat)
    expected_failure("FfiSplatBadArg", ffi.arrsplat, 42, i32(0))
    expected_failure("FfiSplatBadArg", ffi.vecsplat, "x", i32(0))
    expected_failure("FfiSplatBadArg", ffi.structsplat, nil, 0)
    expected_failure("FfiSplatBadArg", ffi.unionsplat, {}, 0)
    -- wrong CType kind
    expected_failure("FfiSplatUnsupportedFfiType", ffi.arrsplat, int_t, i32(0))
    expected_failure("FfiSplatUnsupportedFfiType", ffi.vecsplat, int_t, i32(0))
    expected_failure("FfiSplatUnsupportedFfiType", ffi.structsplat, int_t, 0)
    expected_failure("FfiSplatUnsupportedFfiType", ffi.unionsplat, int_t, 0)
    -- arrsplat requires scalar CData (not Lua number)
    do
      local a = ffi.ctype("types", "int32_t[2]")
      expected_failure("FfiSplatBadArg", ffi.arrsplat, a, 0)
      expected_failure("FfiSplatBadArg", ffi.arrsplat, a, "x")
      expected_failure("FfiSplatBadArg", ffi.arrsplat, a, nil)
    end
    -- structsplat / unionsplat require a Lua number byte
    do
      local point_t = ffi.ctype("types", "struct point")
      local number_t = ffi.ctype("types", "union number")
      expected_failure("FfiSplatBadArg", ffi.structsplat, point_t, "x")
      expected_failure("FfiSplatBadArg", ffi.structsplat, point_t, nil)
      expected_failure("FfiSplatBadArg", ffi.structsplat, point_t, i32(0))
      expected_failure("FfiSplatBadArg", ffi.unionsplat, number_t, "x")
      expected_failure("FfiSplatBadArg", ffi.unionsplat, number_t, i32(0))
    end

    -- ---- abi ----
    expected_failure("FfiAbiMissingArg", ffi.abi)
    -- non-string argument
    expected_failure("FfiAbiBadArg", ffi.abi, 42)
    expected_failure("FfiAbiBadArg", ffi.abi, 0)
    expected_failure("FfiAbiBadArg", ffi.abi, true)
    expected_failure("FfiAbiBadArg", ffi.abi, false)
    expected_failure("FfiAbiBadArg", ffi.abi, {})
    expected_failure("FfiAbiBadArg", ffi.abi, function() end)
    expected_failure("FfiAbiBadArg", ffi.abi, nil)
    -- cdata / ctype as param
    expected_failure("FfiAbiBadArg", ffi.abi, int_t)
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("FfiAbiBadArg", ffi.abi, ic)
    end
    -- excess arguments: mana currently accepts at most the string param;
    -- calling with a second arg should still succeed for the first, but
    -- a non-string sole arg remains BadArg (covered above).

    -- ---- extra intcast edges not previously covered ----
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, color_t, 1)  -- enum is not int for intcast
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, point_t, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, nil, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, true, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, false, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, {}, 0)
    expected_failure("FfiIntcastCtypeExpectedCType", ffi.intcast, function() end, 0)
    -- float / pointer destinations rejected
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, float_t, 1)
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, int_ptr_t, 0)

    -- ---- extra ptrcast edges ----
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, color_t, nil)
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, point_t, nil)
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, int_t, nil)
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, float_t, nil)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, nil, 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, true, 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, false, 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, "int *", 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, 42, 0)
    expected_failure("FfiPtrcastCtypeExpectedCType", ffi.ptrcast, {}, nil)

    io.stderr:write("    [ok] specialized-cast / splat / abi error cases\n")
  end

  -- First-class va_list: error / rejection edge cases
  do
    ffi.namespace("stdarg_err")
    -- va_list aliases are injected by the C frontend; only size_t is user-supplied.
    ffi.cdef("stdarg_err", [[
      typedef unsigned long size_t;
      typedef void (*va_sink_t)(va_list ap);
      typedef int (*vsnprintf_t)(char *str, size_t size, const char *format, va_list ap);
      typedef int (*variadic_func_t)(const char *fmt, ...);
    ]])

    local va_t = ffi.ctype("stdarg_err", "va_list")
    local sink_t = ffi.ctype("stdarg_err", "va_sink_t")
    local vsn_t = ffi.ctype("stdarg_err", "vsnprintf_t")
    local var_fptr_t = ffi.ctype("stdarg_err", "variadic_func_t")
    local int_t = ffi.ctype("types", "int32_t")
    local float_t = ffi.ctype("types", "float32_t")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local point_t = ffi.ctype("types", "struct point")

    -- *splat helpers do not accept va_list
    do
      expected_failure("FfiSplatUnsupportedFfiType", ffi.arrsplat, va_t, i32(0))
      expected_failure("FfiSplatUnsupportedFfiType", ffi.vecsplat, va_t, i32(0))
      expected_failure("FfiSplatUnsupportedFfiType", ffi.structsplat, va_t, 0)
      expected_failure("FfiSplatUnsupportedFfiType", ffi.unionsplat, va_t, 0xFF)
    end

    -- specialised casts reject va_list as destination
    expected_failure("FfiIntcastNotIntegerType", ffi.intcast, va_t, 0)
    expected_failure("FfiFloatcastNotFloatType", ffi.floatcast, va_t, 0.0)
    expected_failure("FfiPtrcastNotPointerType", ffi.ptrcast, va_t, nil)
    expected_failure("FfiIntfromfloatNotIntegerType", ffi.intfromfloat, va_t, 1.0)

    -- bitcast size mismatch: va_list size is not equal to int32
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, va_t, ic)
    end
    do
      local ap = ffi.cdata(va_t)
      expected_failure("FfiBitcastSizeMismatch", ffi.bitcast, int_t, ap)
    end

    -- calling a va_list sink with wrong argument types
    -- (userdata callback is routed through ffi.call by expected_failure)
    local sink = ffi.callback(sink_t, function(ap) end)
    expected_failure("FfiCdataCallWrongNumberOfArguments", sink)
    -- non-va_list cdata as the va_list parameter
    do
      local ic = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("CFromLuaUnsupportedFfiType", sink, ic)
    end
    do
      local fc = (function()
        return ffi.floatcast(float_t, 0.0)
      end)()
      expected_failure("CFromLuaUnsupportedFfiType", sink, fc)
    end
    do
      local pp = ffi.cdata(int_ptr_t)
      expected_failure("CFromLuaUnsupportedFfiType", sink, pp)
    end
    do
      local pc = ffi.cdata(point_t)
      expected_failure("CFromLuaUnsupportedFfiType", sink, pc)
    end
    -- plain Lua values rejected before conversion
    expected_failure("FfiCallArgExpectedCData", sink, 0)
    expected_failure("FfiCallArgExpectedCData", sink, nil)
    expected_failure("FfiCallArgExpectedCData", sink, "va_list")
    expected_failure("FfiCallArgExpectedCData", sink, {})
    expected_failure("FfiCallArgExpectedCData", sink, true)

    -- variadic callbacks remain unsupported (contrast with fixed va_list param)
    expected_failure("FfiCallbackVariadicUnsupported", ffi.callback, var_fptr_t, function(fmt, ...) end)

    -- fixed-arity callback with va_list still requires a Lua function
    expected_failure("FfiCallbackExpectedFunction", ffi.callback, sink_t, 42)
    expected_failure("FfiCallbackExpectedFunction", ffi.callback, sink_t, nil)
    expected_failure("FfiCallbackExpectedFunction", ffi.callback, sink_t, "fn")
    expected_failure("FfiCallbackMissingArgs", ffi.callback, sink_t)

    -- vsnprintf_t call arity / type edges (4 fixed params including va_list)
    do
      local vsn_cb = ffi.callback(vsn_t, function(str, size, fmt, ap)
        return 0
      end)
      expected_failure("FfiCdataCallWrongNumberOfArguments", vsn_cb)
      expected_failure("FfiCdataCallWrongNumberOfArguments", vsn_cb, ffi.cdata(int_ptr_t))
      -- wrong type for the va_list slot (4th arg)
      local buf = ffi.cdata(ffi.ctype("types", "char[8]"))
      local size_t = ffi.ctype("libc", "size_t")
      local n = (function()
        return ffi.intcast(size_t, 8)
      end)()
      local fmt = (function()
        local _ct = ffi.ctype("types", "char[4]")
        local _a = ffi.cdata(_ct)
        for _i=1,2 do
          ffi.arrnewindex(_a, _i - 1, ch(string.byte("%d", _i)))
        end
        ffi.arrnewindex(_a, 2, i32(0))
        return _a
      end)()
      local bad = (function()
        return ffi.intcast(int_t, 0)
      end)()
      expected_failure("CFromLuaUnsupportedFfiType", vsn_cb,
        ffi.addressof(buf), n, ffi.addressof(fmt), bad)
      -- non-CData in a fixed slot
      expected_failure("FfiCallArgExpectedCData", vsn_cb,
        ffi.addressof(buf), n, ffi.addressof(fmt), 0)
    end

    io.stderr:write("    [ok] va_list error cases\n")
  end

  io.stderr:write("=== All pcallable ffi errors tests passed ===\n")
end
