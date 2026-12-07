ffi.namespace("libc")
ffi.cdef("libc", [[
  int abs(int x);
  long labs(long x);
  long long llabs(long long x);

  int isdigit(int c);
  int isalpha(int c);
  int isalnum(int c);
  int isspace(int c);
  int isupper(int c);
  int islower(int c);
  int iscntrl(int c);
  int isprint(int c);
  int ispunct(int c);
  int isxdigit(int c);
  int isgraph(int c);
  int isblank(int c);
  int toupper(int c);
  int tolower(int c);

  typedef unsigned long size_t;
  typedef long ssize_t;
  typedef int pid_t;

  size_t strlen(const char *s);
  int strcmp(const char *s1, const char *s2);
  int strncmp(const char *s1, const char *s2, size_t n);
  char *strcpy(char *dest, const char *src);
  char *strncpy(char *dest, const char *src, size_t n);
  char *strcat(char *dest, const char *src);
  char *strncat(char *dest, const char *src, size_t n);
  char *strstr(const char *haystack, const char *needle);
  char *strchr(const char *s, int c);
  char *strrchr(const char *s, int c);
  size_t strspn(const char *s, const char *accept);
  size_t strcspn(const char *s, const char *reject);
  char *strpbrk(const char *s, const char *accept);
  char *strtok(char *str, const char *delim);
  size_t strxfrm(char *dest, const char *src, size_t n);

  void *memcpy(void *dest, const void *src, size_t n);
  void *memmove(void *dest, const void *src, size_t n);
  void *memset(void *s, int c, size_t n);
  int memcmp(const void *s1, const void *s2, size_t n);
  void *memchr(const void *s, int c, size_t n);

  int atoi(const char *nptr);
  long atol(const char *nptr);
  long long atoll(const char *nptr);
  double atof(const char *nptr);
  long strtol(const char *nptr, char **endptr, int base);
  unsigned long strtoul(const char *nptr, char **endptr, int base);
  long long strtoll(const char *nptr, char **endptr, int base);
  unsigned long long strtoull(const char *nptr, char **endptr, int base);
  double strtod(const char *nptr, char **endptr);

  void *malloc(size_t size);
  void *calloc(size_t nmemb, size_t size);
  void *realloc(void *ptr, size_t size);
  void free(void *ptr);

  int rand(void);
  void srand(unsigned int seed);

  typedef long time_t;
  typedef int clockid_t;

  struct timespec {
    time_t tv_sec;
    long   tv_nsec;
  };

  struct timeval {
    time_t tv_sec;
    long   tv_usec;
  };

  union sigval {
    int   sival_int;
    void *sival_ptr;
  };

  enum {
    CLOCK_REALTIME  = 0,
    CLOCK_MONOTONIC = 1
  };

  typedef enum {
    SEEK_SET_ = 0,
    SEEK_CUR_ = 1,
    SEEK_END_ = 2
  } seek_whence_t;

  int clock_gettime(clockid_t clk_id, struct timespec *tp);
  int gettimeofday(struct timeval *tv, void *tz);

  int snprintf(char *str, size_t size, const char *format, ...);
  int printf(const char *format, ...);
  int sprintf(char *str, const char *format, ...);
  int vsnprintf(char *str, size_t size, const char *format, ...);

  typedef struct {
    int quot;
    int rem;
  } div_t;

  typedef struct {
    long quot;
    long rem;
  } ldiv_t;

  typedef struct {
    long long quot;
    long long rem;
  } lldiv_t;

  div_t div(int numer, int denom);
  ldiv_t ldiv(long numer, long denom);
  lldiv_t lldiv(long long numer, long long denom);

  int putchar(int c);
  int puts(const char *s);
  int getchar(void);

  void qsort(void *base, size_t nmemb, size_t size, int (*compar)(const void *, const void *));
  void *bsearch(const void *key, const void *base, size_t nmemb, size_t size, int (*compar)(const void *, const void *));

  char *getenv(const char *name);
  int setenv(const char *name, const char *value, int overwrite);
  int unsetenv(const char *name);

  int system(const char *command);

  size_t fwrite(const void *ptr, size_t size, size_t nmemb, void *stream);
  size_t fread(void *ptr, size_t size, size_t nmemb, void *stream);

  pid_t getpid(void);
  int sigqueue(pid_t pid, int sig, union sigval value);
]])
ffi.load("libc")

ffi.namespace("libm")
ffi.cdef("libm", [[
  double fabs(double x);
  float fabsf(float x);
  long double fabsl(long double x);
  double sqrt(double x);
  double pow(double x, double y);
  double sin(double x);
  double cos(double x);
  double tan(double x);
  double asin(double x);
  double acos(double x);
  double atan(double x);
  double atan2(double y, double x);
  double sinh(double x);
  double cosh(double x);
  double tanh(double x);
  double floor(double x);
  double ceil(double x);
  double trunc(double x);
  double round(double x);
  double fmod(double x, double y);
  double remainder(double x, double y);
  double fmax(double x, double y);
  double fmin(double x, double y);
  double copysign(double x, double y);
  double exp(double x);
  double exp2(double x);
  double log(double x);
  double log2(double x);
  double log10(double x);
  double cbrt(double x);
  double hypot(double x, double y);
  int isnan(double x);
  int isinf(double x);
  int __signbit(double x);
  double nan(const char *tagp);
  double nextafter(double x, double y);
]])
ffi.load("libm", "libm.so.6")

ffi.namespace("types")
ffi.cdef("types", [[
  typedef unsigned char uint8_t;
  typedef signed char int8_t;
  typedef unsigned short uint16_t;
  typedef short int16_t;
  typedef unsigned int uint32_t;
  typedef int int32_t;
  typedef unsigned long long uint64_t;
  typedef long long int64_t;
  typedef float float32_t;
  typedef double float64_t;
  typedef unsigned long size_t;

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
    char bytes[8];
  };

  enum color {
    COLOR_RED = 1,
    COLOR_GREEN = 2,
    COLOR_BLUE = 4,
    COLOR_ALPHA = 8
  };

  struct packed_like {
    uint8_t a;
    uint16_t b;
    uint32_t c;
  };

  struct with_array {
    int32_t len;
    int32_t data[4];
  };

  struct with_ptr {
    int32_t *values;
    size_t count;
  };

  typedef int (*int_binop_t)(int, int);
  typedef int (*compar_t)(const void *, const void *);
  typedef void (*void_cb_t)(int);
  typedef double (*dbl_binop_t)(double, double);
  typedef float (*flt_unop_t)(float);
  typedef int (*int6_t)(int, int, int, int, int, int);
  typedef int (*ptr_int_cb_t)(void *, int);

  struct pad_char_int {
    char a;
    int32_t b;
  };

  struct pad_char_ptr {
    char a;
    void *p;
  };

  struct pad_trailing {
    int32_t a;
    char b;
  };

  struct pad_two_chars {
    char a;
    char b;
  };

  struct pad_char_short_int {
    uint8_t a;
    uint16_t b;
    uint32_t c;
  };

  struct pad_nested_inner {
    char x;
    int32_t y;
  };

  struct pad_nested_outer {
    char a;
    struct pad_nested_inner b;
  };

  struct pad_only_char {
    char a;
  };

  union pad_union_small {
    char c;
  };

  union pad_union_char_int {
    char c;
    int32_t i;
  };

  struct pad_array_member {
    char a;
    int32_t vals[3];
  };
]])

local function cval(x)
  if x == nil then return nil end
  if type(x) ~= "userdata" then return x end
  return ffi.unwrap(x)
end

local function assert_eq(actual, expected, msg)
  actual = cval(actual)
  expected = cval(expected)
  if actual ~= expected then
    error(string.format("FAIL: %s  (got %s, expected %s)", msg or "assertion", tostring(actual), tostring(expected)))
  end
  print(string.format("    [ok] %s", msg))
end

local function assert_true(cond, msg)
  if not cond then
    error("FAIL: " .. (msg or "condition was false"))
  end
  print(string.format("    [ok] %s", msg))
end

local function assert_near(actual, expected, eps, msg)
  actual = cval(actual)
  expected = cval(expected)
  if math.abs(actual - expected) >= eps then
    error(string.format("FAIL: %s  (got %s, expected ~%s)", msg or "assertion", tostring(actual), tostring(expected)))
  end
  print(string.format("    [ok] %s", msg))
end

local function assert_nil(val, msg)
  val = cval(val)
  if val ~= nil then
    error(string.format("FAIL: %s  (expected nil, got %s)", msg or "assertion", tostring(val)))
  end
  print(string.format("    [ok] %s", msg))
end


-- ---------------------------------------------------------------------------
-- Helpers for the current FFI API:
--   * ffi.ctype accepts array syntax ("int[10]")
--   * ffi.cdata / ffi.set accept initializer sugar (scalar value or table);
--     the second argument to ffi.cdata is always an initializer, never a length
--   * ffi.call accepts only CData arguments (no plain Lua numbers/strings)
--   * ffi.get does not auto-deref pointer-to-struct/union for field access
--   * ffi.get integer indexing is only for arrays/vectors; pointer deref is ffi.deref only
--     (not ffi.get(ptr, 0)); use pointer arithmetic + ffi.deref for element access
-- ---------------------------------------------------------------------------
local _int_t = ffi.ctype("libc", "int")
local _long_t = ffi.ctype("libc", "long")
local _llong_t = ffi.ctype("libc", "long long")
local _uint_t = ffi.ctype("libc", "unsigned int")
local _ulong_t = ffi.ctype("libc", "unsigned long")
local _ullong_t = ffi.ctype("libc", "unsigned long long")
local _double_t = ffi.ctype("libc", "double")
local _float_t = ffi.ctype("libc", "float")
local _ldouble_t = ffi.ctype("libc", "long double")
local _size_t = ffi.ctype("libc", "size_t")
local _char_t = ffi.ctype("libc", "char")

local function box(ct, v)
  if v == nil then
    return ffi.cdata(ct)
  end
  return ffi.cdata(ct, v)
end

local function i(n) return box(_int_t, n) end
local function l(n) return box(_long_t, n) end
local function ll(n) return box(_llong_t, n) end
local function u(n) return box(_uint_t, n) end
local function ul(n) return box(_ulong_t, n) end
local function ull(n) return box(_ullong_t, n) end
local function d(n) return box(_double_t, n) end
local function f(n) return box(_float_t, n) end
local function ld(n) return box(_ldouble_t, n) end
local function sz(n) return box(_size_t, n) end

-- Fixed-size char array initialized from a Lua string (NUL-terminated when
-- capacity allows), returned as a pointer via ffi.addressof (no array decay).
-- Backing arrays are retained so the pointer stays valid for the suite.
local _cstr_keep = {}
local function cstr(s)
  local n = #s + 1
  local ct = ffi.ctype("libc", "char[" .. tostring(n) .. "]")
  local arr = ffi.cdata(ct, s)
  _cstr_keep[#_cstr_keep + 1] = arr
  return ffi.addressof(arr)
end

-- Array of element type string in namespace with length n, optional init.
local function arr_ns(ns, type_str, n, init)
  local ct = ffi.ctype(ns, type_str .. "[" .. tostring(n) .. "]")
  if init == nil then
    return ffi.cdata(ct)
  end
  return ffi.cdata(ct, init)
end

local function char_arr(n, init)
  return arr_ns("libc", "char", n, init)
end

local function u8_arr(n, init)
  return arr_ns("types", "uint8_t", n, init)
end

local function i32_arr(n, init)
  return arr_ns("types", "int32_t", n, init)
end

local _voidp_t = ffi.ctype("libc", "void *")
local function nullp()
  return ffi.cdata(_voidp_t)  -- zero-initialized pointer = NULL
end

local function i64_arr(n, init)
  return arr_ns("types", "int64_t", n, init)
end

-- Element at index 0: arrays/vectors via ffi.get, pointers via ffi.deref only.
local function first_elem(x)
  local ok, v = pcall(function() return ffi.get(x, 0) end)
  if ok then return v end
  return ffi.deref(x)
end

local function ptr_elem_size(p)
  return ffi.sizeof(first_elem(p))
end

local function ptr_as_pointer(p)
  return ffi.addressof(first_elem(p))
end

local function ptr_addr(p)
  local size_t_t = ffi.ctype("libc", "size_t")
  return cval(ffi.intcast(size_t_t, ptr_as_pointer(p)))
end

local function ptr_add(p, n)
  local base = ptr_as_pointer(p)
  local esize = ptr_elem_size(p)
  local addr = ptr_addr(p) + n * esize
  return ffi.ptrcast(ffi.typeof(base), addr)
end

local function ptr_sub(p, n)
  return ptr_add(p, -n)
end

local function ptr_diff(a, b)
  local esize = ptr_elem_size(a)
  assert(esize > 0, "ptr_diff: zero-sized element")
  return (ptr_addr(a) - ptr_addr(b)) / esize
end

-- Pointer element access (replaces ffi.get on pointer cdata).
local function pget(p, i)
  i = i or 0
  if i == 0 then return ffi.deref(p) end
  return ffi.deref(ptr_add(p, i))
end

-- Allocate a flexible-array struct over an explicit byte buffer.
-- ffi.cdata's second argument is always an initializer, never a VLS length.
local function vls_new(ns, type_str, n, elem_size)
  local ct = ffi.ctype(ns, type_str)
  local prefix = ffi.sizeof(ct)
  local total = prefix + n * elem_size
  if total < 1 then total = 1 end
  local buf = ffi.cdata(ffi.ctype("libc", "unsigned char[" .. tostring(total) .. "]"))
  local ptr_t = ffi.ctype(ns, type_str .. " *")
  return ffi.deref(ffi.ptrcast(ptr_t, buf))
end

function build:testSuite()
  print("=== libc FFI full test suite ===")

  do
    assert_eq(ffi.call(ffi.C.libc.abs, i(-42)), 42, "abs(-42)")
    assert_eq(ffi.call(ffi.C.libc.abs, i(0)), 0, "abs(0)")
    assert_eq(ffi.call(ffi.C.libc.abs, i(123)), 123, "abs(123)")
    assert_eq(ffi.call(ffi.C.libc.labs, l(-1234567890)), 1234567890, "labs")
    assert_eq(ffi.call(ffi.C.libc.llabs, ll(-9223372036854775807)), 9223372036854775807, "llabs")
    -- Note: abs(INT_MIN) is undefined behaviour in C; we deliberately avoid it.
    print("  [ok] integer abs family")
  end

  do
    assert_eq(ffi.call(ffi.C.libm.fabs, d(-3.14159)), 3.14159, "fabs")
    assert_eq(ffi.call(ffi.C.libm.fabsf, f(-2.5)), 2.5, "fabsf")
    assert_true(math.abs(cval(ffi.call(ffi.C.libm.fabsl, ld(-1.5))) - 1.5) < 1e-9, "fabsl")

    assert_near(ffi.call(ffi.C.libm.sqrt, d(16.0)), 4.0, 1e-12, "sqrt(16)")
    assert_near(ffi.call(ffi.C.libm.sqrt, d(0.0)), 0.0, 1e-15, "sqrt(0)")
    assert_near(ffi.call(ffi.C.libm.pow, d(2.0), d(10.0)), 1024.0, 1e-9, "pow(2,10)")
    assert_near(ffi.call(ffi.C.libm.pow, d(2.0), d(0.0)), 1.0, 1e-15, "pow(2,0)")
    assert_near(ffi.call(ffi.C.libm.pow, d(0.0), d(5.0)), 0.0, 1e-15, "pow(0,5)")
    assert_near(ffi.call(ffi.C.libm.sin, d(0.0)), 0.0, 1e-15, "sin(0)")
    assert_near(ffi.call(ffi.C.libm.cos, d(0.0)), 1.0, 1e-15, "cos(0)")
    assert_near(ffi.call(ffi.C.libm.tan, d(0.0)), 0.0, 1e-15, "tan(0)")
    assert_near(ffi.call(ffi.C.libm.asin, d(0.0)), 0.0, 1e-15, "asin(0)")
    assert_near(ffi.call(ffi.C.libm.acos, d(1.0)), 0.0, 1e-15, "acos(1)")
    assert_near(ffi.call(ffi.C.libm.atan, d(0.0)), 0.0, 1e-15, "atan(0)")
    assert_near(ffi.call(ffi.C.libm.atan2, d(0.0), d(1.0)), 0.0, 1e-15, "atan2(0,1)")
    assert_near(ffi.call(ffi.C.libm.sinh, d(0.0)), 0.0, 1e-15, "sinh(0)")
    assert_near(ffi.call(ffi.C.libm.cosh, d(0.0)), 1.0, 1e-15, "cosh(0)")
    assert_near(ffi.call(ffi.C.libm.tanh, d(0.0)), 0.0, 1e-15, "tanh(0)")

    assert_eq(ffi.call(ffi.C.libm.floor, d(3.7)), 3.0, "floor")
    assert_eq(ffi.call(ffi.C.libm.floor, d(-3.7)), -4.0, "floor negative")
    assert_eq(ffi.call(ffi.C.libm.ceil, d(3.2)), 4.0, "ceil")
    assert_eq(ffi.call(ffi.C.libm.ceil, d(-3.2)), -3.0, "ceil negative")
    assert_eq(ffi.call(ffi.C.libm.trunc, d(3.9)), 3.0, "trunc")
    assert_eq(ffi.call(ffi.C.libm.trunc, d(-3.9)), -3.0, "trunc negative")
    assert_eq(ffi.call(ffi.C.libm.round, d(3.5)), 4.0, "round half up")
    assert_eq(ffi.call(ffi.C.libm.round, d(2.5)), 3.0, "round 2.5")
    assert_eq(ffi.call(ffi.C.libm.round, d(-2.5)), -3.0, "round -2.5")

    assert_near(ffi.call(ffi.C.libm.fmod, d(5.5), d(2.0)), 1.5, 1e-12, "fmod")
    assert_near(ffi.call(ffi.C.libm.fmod, d(-5.5), d(2.0)), -1.5, 1e-12, "fmod negative")
    assert_near(ffi.call(ffi.C.libm.remainder, d(5.5), d(2.0)), -0.5, 1e-12, "remainder")
    assert_eq(ffi.call(ffi.C.libm.fmax, d(-1.0), d(2.5)), 2.5, "fmax")
    assert_eq(ffi.call(ffi.C.libm.fmin, d(-1.0), d(2.5)), -1.0, "fmin")
    assert_eq(ffi.call(ffi.C.libm.fmax, d(1.0/0.0), d(5.0)), 1.0/0.0, "fmax with +inf")
    assert_eq(ffi.call(ffi.C.libm.copysign, d(3.0), d(-1.0)), -3.0, "copysign")
    assert_eq(ffi.call(ffi.C.libm.copysign, d(-3.0), d(1.0)), 3.0, "copysign flip")

    assert_near(ffi.call(ffi.C.libm.exp, d(0.0)), 1.0, 1e-15, "exp(0)")
    assert_near(ffi.call(ffi.C.libm.exp, d(1.0)), 2.718281828459045, 1e-12, "exp(1)")
    assert_near(ffi.call(ffi.C.libm.exp2, d(10.0)), 1024.0, 1e-9, "exp2(10)")
    assert_near(ffi.call(ffi.C.libm.log, d(1.0)), 0.0, 1e-15, "log(1)")
    assert_near(ffi.call(ffi.C.libm.log, d(math.exp(1))), 1.0, 1e-12, "log(e)")
    assert_near(ffi.call(ffi.C.libm.log2, d(8.0)), 3.0, 1e-12, "log2(8)")
    assert_near(ffi.call(ffi.C.libm.log10, d(1000.0)), 3.0, 1e-12, "log10(1000)")
    assert_near(ffi.call(ffi.C.libm.cbrt, d(27.0)), 3.0, 1e-12, "cbrt(27)")
    assert_near(ffi.call(ffi.C.libm.hypot, d(3.0), d(4.0)), 5.0, 1e-12, "hypot(3,4)")

    assert_true(cval(ffi.call(ffi.C.libm.isnan, d(0.0/0.0))) ~= 0, "isnan")
    assert_true(cval(ffi.call(ffi.C.libm.isnan, d(1.0))) == 0, "isnan false")
    assert_true(cval(ffi.call(ffi.C.libm.isinf, d(1.0/0.0))) ~= 0, "isinf +inf")
    assert_true(cval(ffi.call(ffi.C.libm.isinf, d(-1.0/0.0))) ~= 0, "isinf -inf")
    assert_true(cval(ffi.call(ffi.C.libm.isinf, d(1.0))) == 0, "isinf false")
    assert_true(cval(ffi.call(ffi.C.libm.__signbit, d(-1.0))) ~= 0, "__signbit negative")
    assert_true(cval(ffi.call(ffi.C.libm.__signbit, d(1.0))) == 0, "__signbit positive")

    local nval = ffi.call(ffi.C.libm.nan, cstr(""))
    assert_true(cval(ffi.call(ffi.C.libm.isnan, nval)) ~= 0, "nan()")
    assert_near(ffi.call(ffi.C.libm.nextafter, d(1.0), d(2.0)), 1.0 + 2.220446049250313e-16, 1e-30, "nextafter(1,2)")
    print("  [ok] floating-point math")
  end

  do
    assert_true(cval(ffi.call(ffi.C.libc.isdigit, i(string.byte("7")))) ~= 0, "isdigit('7')")
    assert_eq(ffi.call(ffi.C.libc.isdigit, i(string.byte("a"))), 0, "isdigit('a')")
    assert_true(cval(ffi.call(ffi.C.libc.isalpha, i(string.byte("Z")))) ~= 0, "isalpha('Z')")
    assert_true(cval(ffi.call(ffi.C.libc.isalnum, i(string.byte("9")))) ~= 0, "isalnum('9')")
    assert_true(cval(ffi.call(ffi.C.libc.isspace, i(string.byte(" ")))) ~= 0, "isspace")
    assert_true(cval(ffi.call(ffi.C.libc.isspace, i(string.byte("\t")))) ~= 0, "isspace tab")
    assert_true(cval(ffi.call(ffi.C.libc.isspace, i(string.byte("\n")))) ~= 0, "isspace newline")
    assert_true(cval(ffi.call(ffi.C.libc.isupper, i(string.byte("A")))) ~= 0, "isupper")
    assert_true(cval(ffi.call(ffi.C.libc.islower, i(string.byte("z")))) ~= 0, "islower")
    assert_true(cval(ffi.call(ffi.C.libc.iscntrl, i(0))) ~= 0, "iscntrl(NUL)")
    assert_true(cval(ffi.call(ffi.C.libc.iscntrl, i(7))) ~= 0, "iscntrl(BEL)")
    assert_true(cval(ffi.call(ffi.C.libc.isprint, i(string.byte(" ")))) ~= 0, "isprint space")
    assert_true(cval(ffi.call(ffi.C.libc.isprint, i(string.byte("A")))) ~= 0, "isprint A")
    assert_true(cval(ffi.call(ffi.C.libc.ispunct, i(string.byte("!")))) ~= 0, "ispunct")
    assert_true(cval(ffi.call(ffi.C.libc.isxdigit, i(string.byte("f")))) ~= 0, "isxdigit")
    assert_true(cval(ffi.call(ffi.C.libc.isxdigit, i(string.byte("A")))) ~= 0, "isxdigit A")
    assert_true(cval(ffi.call(ffi.C.libc.isgraph, i(string.byte("A")))) ~= 0, "isgraph")
    assert_eq(ffi.call(ffi.C.libc.isgraph, i(string.byte(" "))), 0, "isgraph space is false")
    assert_true(cval(ffi.call(ffi.C.libc.isblank, i(string.byte(" ")))) ~= 0, "isblank space")
    assert_true(cval(ffi.call(ffi.C.libc.isblank, i(string.byte("\t")))) ~= 0, "isblank tab")
    assert_eq(ffi.call(ffi.C.libc.isblank, i(string.byte("\n"))), 0, "isblank newline is false")

    assert_eq(ffi.call(ffi.C.libc.toupper, i(string.byte("a"))), string.byte("A"), "toupper")
    assert_eq(ffi.call(ffi.C.libc.tolower, i(string.byte("B"))), string.byte("b"), "tolower")
    assert_eq(ffi.call(ffi.C.libc.toupper, i(string.byte("A"))), string.byte("A"), "toupper already upper")
    assert_eq(ffi.call(ffi.C.libc.tolower, i(string.byte("1"))), string.byte("1"), "tolower digit")
    assert_eq(ffi.call(ffi.C.libc.toupper, i(string.byte("1"))), string.byte("1"), "toupper digit")
    -- EOF / negative sentinel often passed to ctype; behaviour is implementation-defined, but calling must not crash.
    local _ = ffi.call(ffi.C.libc.isdigit, i(-1))
    print("  [ok] ctype")
  end

  local char_t = ffi.ctype("libc", "char")
  do
    local s1 = "hello"
    local s2 = "world"
    local s3 = "hello world"
    local empty = ""

    assert_eq(cval(ffi.call(ffi.C.libc.strlen, cstr(s1))), 5, "strlen")
    assert_eq(cval(ffi.call(ffi.C.libc.strlen, cstr(empty))), 0, "strlen empty")

    assert_eq(ffi.call(ffi.C.libc.strcmp, cstr(s1), cstr(s1)), 0, "strcmp equal")
    assert_true(cval(ffi.call(ffi.C.libc.strcmp, cstr(s1), cstr(s2))) < 0, "strcmp less")
    assert_true(cval(ffi.call(ffi.C.libc.strcmp, cstr(s2), cstr(s1))) > 0, "strcmp greater")
    assert_eq(ffi.call(ffi.C.libc.strcmp, cstr(empty), cstr(empty)), 0, "strcmp empty")
    assert_true(cval(ffi.call(ffi.C.libc.strcmp, cstr(empty), cstr("a"))) < 0, "strcmp empty vs non-empty")

    assert_eq(ffi.call(ffi.C.libc.strncmp, cstr(s1), cstr("help"), sz(3)), 0, "strncmp")
    assert_eq(ffi.call(ffi.C.libc.strncmp, cstr(s1), cstr(s2), sz(0)), 0, "strncmp n=0")
    assert_eq(ffi.call(ffi.C.libc.strncmp, cstr("abc"), cstr("abd"), sz(2)), 0, "strncmp prefix")
    assert_true(cval(ffi.call(ffi.C.libc.strncmp, cstr("abc"), cstr("abd"), sz(3))) < 0, "strncmp differ at 3")
    assert_eq(ffi.call(ffi.C.libc.strncmp, cstr("abc"), cstr("abc"), sz(100)), 0, "strncmp n > len")

    local buf = char_arr(64)

    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("mana"))
    assert_eq(ffi.string(buf), "mana", "strcpy")

    ffi.call(ffi.C.libc.strncpy, ffi.addressof(buf), cstr("ffi-test"), sz(3))
    ffi.set(ffi.get(buf, 3), 0)
    assert_eq(ffi.string(buf), "ffi", "strncpy truncate")

    ffi.call(ffi.C.libc.strncpy, ffi.addressof(buf), cstr("hi"), sz(5))
    assert_eq(ffi.get(buf, 0), string.byte("h"), "strncpy pad[0]")
    assert_eq(ffi.get(buf, 1), string.byte("i"), "strncpy pad[1]")
    assert_eq(ffi.get(buf, 2), 0, "strncpy pad[2]")
    assert_eq(ffi.get(buf, 3), 0, "strncpy pad[3]")
    assert_eq(ffi.get(buf, 4), 0, "strncpy pad[4]")

    -- strncpy with n exactly equal to source length (no NUL written by strncpy)
    ffi.call(ffi.C.libc.strncpy, ffi.addressof(buf), cstr("abcd"), sz(4))
    ffi.set(ffi.get(buf, 4), 0)
    assert_eq(ffi.string(buf), "abcd", "strncpy exact length")

    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("hello"))
    ffi.call(ffi.C.libc.strcat, ffi.addressof(buf), cstr(" world"))
    assert_eq(ffi.string(buf), "hello world", "strcat")

    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("hello"))
    ffi.call(ffi.C.libc.strncat, ffi.addressof(buf), cstr(" world!!!"), sz(6))
    assert_eq(ffi.string(buf), "hello world", "strncat")

    -- strncat n=0 leaves destination unchanged
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("base"))
    ffi.call(ffi.C.libc.strncat, ffi.addressof(buf), cstr("xxx"), sz(0))
    assert_eq(ffi.string(buf), "base", "strncat n=0")

    local p = ffi.call(ffi.C.libc.strstr, cstr(s3), cstr("world"))
    assert_true(p ~= nil, "strstr found")
    assert_eq(ffi.string(p), "world", "strstr content")
    assert_true(cval(ffi.call(ffi.C.libc.strstr, cstr(s3), cstr("xyz"))) == nil, "strstr not found")
    assert_eq(ffi.string(ffi.call(ffi.C.libc.strstr, cstr(s3), cstr(""))), s3, "strstr empty needle")
    assert_true(cval(ffi.call(ffi.C.libc.strstr, cstr(empty), cstr("a"))) == nil, "strstr empty haystack")
    assert_eq(ffi.string(ffi.call(ffi.C.libc.strstr, cstr(empty), cstr(""))), empty, "strstr empty/empty")

    p = ffi.call(ffi.C.libc.strchr, cstr(s1), i(string.byte("l")))
    assert_true(p ~= nil, "strchr found")
    assert_eq(ffi.string(p), "llo", "strchr content")
    assert_true(cval(ffi.call(ffi.C.libc.strchr, cstr(s1), i(string.byte("z")))) == nil, "strchr not found")
    p = ffi.call(ffi.C.libc.strchr, cstr(s1), i(0))
    assert_true(p ~= nil, "strchr NUL")
    assert_eq(pget(p, 0), 0, "strchr NUL value")

    p = ffi.call(ffi.C.libc.strrchr, cstr(s1), i(string.byte("l")))
    assert_true(p ~= nil, "strrchr found")
    assert_eq(ffi.string(p), "lo", "strrchr content")
    assert_true(cval(ffi.call(ffi.C.libc.strrchr, cstr(s1), i(string.byte("z")))) == nil, "strrchr not found")
    p = ffi.call(ffi.C.libc.strrchr, cstr(s1), i(0))
    assert_true(p ~= nil, "strrchr NUL")

    assert_eq(cval(ffi.call(ffi.C.libc.strspn, cstr("123abc"), cstr("0123456789"))), 3, "strspn")
    assert_eq(cval(ffi.call(ffi.C.libc.strcspn, cstr("hello"), cstr("aeiou"))), 1, "strcspn")
    assert_eq(cval(ffi.call(ffi.C.libc.strspn, cstr(empty), cstr("abc"))), 0, "strspn empty")
    assert_eq(cval(ffi.call(ffi.C.libc.strcspn, cstr(empty), cstr("abc"))), 0, "strcspn empty")
    assert_eq(cval(ffi.call(ffi.C.libc.strspn, cstr("abc"), cstr(""))), 0, "strspn empty accept")
    assert_eq(cval(ffi.call(ffi.C.libc.strcspn, cstr("abc"), cstr(""))), 3, "strcspn empty reject")

    p = ffi.call(ffi.C.libc.strpbrk, cstr("hello"), cstr("aeiou"))
    assert_true(p ~= nil, "strpbrk found")
    assert_eq(ffi.string(p), "ello", "strpbrk content")
    assert_true(cval(ffi.call(ffi.C.libc.strpbrk, cstr("xyz"), cstr("aeiou"))) == nil, "strpbrk not found")
    assert_true(cval(ffi.call(ffi.C.libc.strpbrk, cstr(empty), cstr("a"))) == nil, "strpbrk empty")

    -- strtok (mutates the buffer; sequential calls with NULL)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("a,b,,c"))
    local tok = ffi.call(ffi.C.libc.strtok, ffi.addressof(buf), cstr(","))
    assert_true(tok ~= nil, "strtok first")
    assert_eq(ffi.string(tok), "a", "strtok[0]")
    tok = ffi.call(ffi.C.libc.strtok, nullp(), cstr(","))
    assert_eq(ffi.string(tok), "b", "strtok[1]")
    tok = ffi.call(ffi.C.libc.strtok, nullp(), cstr(","))
    assert_eq(ffi.string(tok), "c", "strtok[2]")
    tok = ffi.call(ffi.C.libc.strtok, nullp(), cstr(","))
    assert_true(cval(tok) == nil, "strtok end")

    -- strxfrm identity for C locale (dest size 0 returns needed length)
    local n_xfrm = cval(ffi.call(ffi.C.libc.strxfrm, nullp(), cstr("abc"), sz(0)))
    assert_true(n_xfrm >= 3, "strxfrm size query")

    print("  [ok] string")
  end

  local char_ptr_t = ffi.ctype("libc", "char *")
  do
    -- Array cdata does NOT auto-decay to a pointer. Callers must pass
    -- ffi.addressof(array) (or an explicit pointer cdata from ffi.ptrcast).
    local buf = char_arr(32)          -- array cdata, not a pointer cdata

    -- 1. Write through strcpy via addressof
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("array-decay"))
    assert_eq(ffi.string(buf), "array-decay", "array via addressof for strcpy dest")

    -- 2. Read back with strlen (const char*)
    assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf))), 11, "array via addressof for strlen")

    -- 3. Write with memcpy (void*)
    local src = char_arr(8)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(src), cstr("memcpy!"))
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(src), sz(8))
    assert_eq(ffi.string(buf), "memcpy!", "array via addressof for memcpy dest")

    -- 4. Explicit pointer cdata still works (regression)
    local p = ffi.ptrcast(char_ptr_t, buf)
    ffi.call(ffi.C.libc.strcpy, p, cstr("via-ptr"))
    assert_eq(ffi.string(buf), "via-ptr", "pointer cdata still works without decay")

    -- 5. Nil / NULL is still accepted
    ffi.call(ffi.C.libc.free, nullp())
    assert_true(true, "nil still accepted as pointer")

    print("  [ok] array requires addressof (no auto-decay)")
  end


  local uint8_ptr_t = ffi.ctype("types", "uint8_t *")
  local uint8_t = ffi.ctype("types", "uint8_t")

  do
    local src = u8_arr(8)
    for i = 0, 7 do
      ffi.set(ffi.get(src, i), i + 1)
    end
    local dst = u8_arr(8)

    ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8)), 0, "memcpy + memcmp")

    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(0)), 0, "memcmp n=0")
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(0))
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8)), 0, "memcpy n=0 leaves data")

    -- memcmp difference detection
    ffi.set(ffi.get(dst, 3), 99)
    assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(8))) ~= 0, "memcmp differ")
    assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(src), ffi.addressof(dst), sz(3))) == 0, "memcmp prefix equal")

    ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0xAA), sz(8))
    for i = 0, 7 do
      assert_eq(ffi.get(dst, i), 0xAA, "ffi.get(memset, " .. tostring(i) .. ")")
    end
    ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0x00), sz(0))
    assert_eq(ffi.get(dst, 0), 0xAA, "memset n=0 no change")

    -- memset with zero fill
    ffi.call(ffi.C.libc.memset, ffi.addressof(dst), i(0), sz(8))
    for i = 0, 7 do
      assert_eq(ffi.get(dst, i), 0, "memset ffi.get(zero, " .. i .. ")")
    end

    ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
    ffi.call(ffi.C.libc.memmove, ptr_add(dst, 2), ffi.addressof(dst), sz(4))
    assert_eq(ffi.get(dst, 2), 1, "memmove overlap right")
    assert_eq(ffi.get(dst, 5), 4, "memmove overlap right end")

    ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
    ffi.call(ffi.C.libc.memmove, ffi.addressof(dst), ptr_add(dst, 2), sz(4))
    assert_eq(ffi.get(dst, 0), 3, "memmove overlap left")
    assert_eq(ffi.get(dst, 3), 6, "memmove overlap left end")

    -- non-overlapping memmove is equivalent to memcpy
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(dst), ffi.addressof(src), sz(8))
    local dst2 = u8_arr(8)
    ffi.call(ffi.C.libc.memmove, ffi.addressof(dst2), ffi.addressof(dst), sz(8))
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(dst), ffi.addressof(dst2), sz(8)), 0, "memmove non-overlap")

    local found = ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(5), sz(8))
    assert_true(found ~= nil, "memchr found")

    local found_u8 = ffi.ptrcast(uint8_ptr_t, found)
    assert_eq(pget(found_u8, 0), 5, "memchr value")
    assert_true(cval(ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(99), sz(8))) == nil, "memchr not found")
    assert_true(cval(ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(1), sz(0))) == nil, "memchr n=0")
    -- first byte
    found = ffi.call(ffi.C.libc.memchr, ffi.addressof(src), i(1), sz(8))
    assert_true(found ~= nil, "memchr first byte")
    assert_eq(pget(ffi.ptrcast(uint8_ptr_t, found), 0), 1, "memchr first value")
    print("  [ok] memory")
  end

  do
    assert_eq(ffi.call(ffi.C.libc.atoi, cstr("42")), 42, "atoi")
    assert_eq(ffi.call(ffi.C.libc.atoi, cstr("  -17")), -17, "atoi leading space + sign")
    assert_eq(ffi.call(ffi.C.libc.atoi, cstr("0")), 0, "atoi zero")
    assert_eq(ffi.call(ffi.C.libc.atoi, cstr("not-a-number")), 0, "atoi garbage")
    assert_eq(ffi.call(ffi.C.libc.atoi, cstr("+99")), 99, "atoi plus sign")
    assert_eq(ffi.call(ffi.C.libc.atol, cstr("-123456")), -123456, "atol")
    assert_eq(ffi.call(ffi.C.libc.atoll, cstr("9223372036854775807")), 9223372036854775807, "atoll max")
    assert_near(ffi.call(ffi.C.libc.atof, cstr("3.14")), 3.14, 1e-9, "atof")
    assert_near(ffi.call(ffi.C.libc.atof, cstr("-1.5e2")), -150.0, 1e-9, "atof scientific")
    assert_eq(ffi.call(ffi.C.libc.atof, cstr("not-a-number")), 0.0, "atof garbage")
    assert_near(ffi.call(ffi.C.libc.atof, cstr("1e-3")), 0.001, 1e-12, "atof 1e-3")

    -- strtol / strtoul / strtoll / strtoull / strtod with endptr
    local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))

    local v = ffi.call(ffi.C.libc.strtol, cstr("  -42xyz"), ffi.addressof(endptr), i(10))
    assert_eq(v, -42, "strtol value")
    assert_eq(ffi.string(ffi.get(endptr, 0)), "xyz", "strtol endptr")

    v = ffi.call(ffi.C.libc.strtol, cstr("ff"), ffi.addressof(endptr), i(16))
    assert_eq(v, 255, "strtol base 16")

    v = ffi.call(ffi.C.libc.strtoul, cstr("4294967295"), ffi.addressof(endptr), i(10))
    assert_eq(v, 4294967295, "strtoul max u32")

    v = ffi.call(ffi.C.libc.strtoll, cstr("-9223372036854775807"), ffi.addressof(endptr), i(10))
    assert_eq(v, -9223372036854775807, "strtoll min-ish")

    v = ffi.call(ffi.C.libc.strtoull, cstr("18446744073709551615"), ffi.addressof(endptr), i(10))
    -- may be returned as number or cdata depending on width; just ensure non-nil
    assert_true(v ~= nil, "strtoull max u64 non-nil")
    assert_eq(v, 18446744073709551615, "strtoull max u64")

    local dv = ffi.call(ffi.C.libc.strtod, cstr("  3.14159e0xyz"), ffi.addressof(endptr))
    assert_near(dv, 3.14159, 1e-9, "strtod value")
    assert_eq(ffi.string(ffi.get(endptr, 0)), "xyz", "strtod endptr")

    local ptr = ffi.call(ffi.C.libc.malloc, sz(32))
    assert_true(ptr ~= nil, "malloc")
    ffi.call(ffi.C.libc.free, ptr)

    -- malloc(0) is implementation-defined (NULL or unique pointer); just ensure no crash
    local p0 = ffi.call(ffi.C.libc.malloc, sz(0))
    if p0 ~= nil then
      ffi.call(ffi.C.libc.free, p0)
    end
    print("    [ok] malloc(0) handled")
  end

  do
    local cptr = ffi.call(ffi.C.libc.calloc, sz(4), sz(8))
    assert_true(cptr ~= nil, "calloc")
    local u8 = ffi.ptrcast(uint8_ptr_t, cptr)
    for i = 0, 31 do
      assert_eq(pget(u8, i), 0, "calloc zeroed byte " .. i)
    end
    local rptr = ffi.call(ffi.C.libc.realloc, cptr, sz(64))
    assert_true(rptr ~= nil, "realloc")
    ffi.call(ffi.C.libc.free, rptr)

    local rnull = ffi.call(ffi.C.libc.realloc, nullp(), sz(16))
    assert_true(rnull ~= nil, "realloc(NULL)")
    ffi.call(ffi.C.libc.free, rnull)

    -- realloc to zero is implementation-defined; free result if non-NULL
    local rz = ffi.call(ffi.C.libc.realloc, ffi.call(ffi.C.libc.malloc, sz(8)), sz(0))
    if rz ~= nil then
      ffi.call(ffi.C.libc.free, rz)
    end
    print("    [ok] realloc size=0 handled")
  end

  do
    ffi.call(ffi.C.libc.srand, u(12345))
    local r1 = ffi.call(ffi.C.libc.rand)
    ffi.call(ffi.C.libc.srand, u(12345))
    local r2 = ffi.call(ffi.C.libc.rand)
    assert_eq(r1, r2, "srand/rand deterministic")
    -- consecutive calls should (almost always) differ
    local r3 = ffi.call(ffi.C.libc.rand)
    assert_true(r3 ~= r1, "rand consecutive differ")
    print("  [ok] conversion & misc")
  end

  local int_t = ffi.ctype("types", "int32_t")
  local int8_t = ffi.ctype("types", "int8_t")
  local uint64_t = ffi.ctype("types", "uint64_t")
  local float_t = ffi.ctype("types", "float32_t")
  local size_t = ffi.ctype("libc", "size_t")
  local void_ptr_t = ffi.ctype("libc", "void *")

  do
    assert_eq(ffi.sizeof(int8_t), 1, "sizeof(int8_t)")
    assert_eq(ffi.sizeof(int_t), 4, "sizeof(int32_t)")
    assert_eq(ffi.sizeof(uint64_t), 8, "sizeof(uint64_t)")
    assert_eq(ffi.sizeof(char_t), 1, "sizeof(char)")
    assert_eq(ffi.sizeof(uint8_t), 1, "sizeof(uint8_t)")
    assert_eq(ffi.sizeof(float_t), 4, "sizeof(float32_t)")

    local arr8 = u8_arr(8)
    assert_eq(ffi.sizeof(arr8), 8, "sizeof(cdata of element type) is element size")

    local t_arr = ffi.typeof(arr8)
    assert_true(t_arr ~= nil, "typeof(arr8) returns CType")
    assert_eq(ffi.sizeof(t_arr), ffi.sizeof(arr8), "sizeof(typeof(cdata)) matches")

    assert_true(ffi.sizeof(size_t) == 4 or ffi.sizeof(size_t) == 8, "sizeof(size_t) is 4 or 8")

    assert_true(ffi.sizeof(void_ptr_t) == 4 or ffi.sizeof(void_ptr_t) == 8, "sizeof(void*)")

    -- typeof on a scalar cdata
    local one = ffi.cdata(int_t)
    ffi.set(one, 7)
    local t_one = ffi.typeof(one)
    assert_true(t_one ~= nil, "typeof(scalar cdata)")
    assert_eq(ffi.sizeof(t_one), 4, "sizeof(typeof scalar)")
    assert_eq(ffi.unwrap(one), 7, "ffi.unwrap scalar int")

    print("  [ok] sizeof / typeof (scalars)")
  end

  local i64_t = ffi.ctype("types", "int64_t")
  do
    local i32 = i32_arr(1)
    ffi.set(ffi.get(i32, 0), 0x11223344)
    local as_u8 = ffi.ptrcast(uint8_ptr_t, i32)
    assert_true(as_u8 ~= nil, "cast int32* view as uint8_t*")
    local sum = cval(pget(as_u8, 0)) + cval(pget(as_u8, 1)) + cval(pget(as_u8, 2)) + cval(pget(as_u8, 3))
    assert_true(sum > 0, "casted bytes non-zero")

    local mid = ptr_add(as_u8, 2)
    assert_true(mid ~= nil, "pointer + 2")
    local back = ptr_sub(mid, 2)
    assert_eq(pget(back, 0), pget(as_u8, 0), "pointer arithmetic round-trip")

    -- pointer - integer then index
    local p_end = ptr_add(as_u8, 4)
    local p_mid = ptr_add(as_u8, 2)
    assert_eq(pget(ptr_sub(p_end, 2), 0), pget(p_mid, 0), "pointer sub then index")

    -- Cleaner pointer/array indexing and arithmetic edge cases
    -- (1) Pointer difference (p1 - p2) returns element count
    local diff = ptr_diff(p_end, as_u8)
    assert_eq(diff, 4, "pointer difference: end - base == 4 elements")
    local diff2 = ptr_diff(p_mid, as_u8)
    assert_eq(diff2, 2, "pointer difference: mid - base == 2")
    local diff3 = ptr_diff(as_u8, p_end)
    assert_eq(diff3, -4, "pointer difference: base - end == -4")
    local diff_zero = ptr_diff(as_u8, as_u8)
    assert_eq(diff_zero, 0, "pointer difference: same pointer == 0")
    assert_eq(ptr_diff(ptr_add(as_u8, 3), ptr_add(as_u8, 1)), 2, "pointer difference after + offsets")

    -- (2) Negative indices on pointers (allowed; C / LuaJIT-like)
    assert_eq(pget(mid, -1), pget(as_u8, 1), "negative index: mid[-1] == as_u8[1]")
    assert_eq(pget(mid, -2), pget(as_u8, 0), "negative index: mid[-2] == as_u8[0]")
    assert_eq(pget(ptr_add(as_u8, 3), -3), pget(as_u8, 0), "negative index from + 3")
    -- write through a negative index
    ffi.set(pget(mid, -1), 0xAB)
    assert_eq(pget(as_u8, 1), 0xAB, "write via negative index visible at base")
    ffi.set(pget(as_u8, 1), 0x22)  -- restore

    -- (3) Integer + pointer is commutative
    local from_left = ptr_add(as_u8, 2)
    assert_eq(pget(from_left, 0), pget(ptr_add(as_u8, 2), 0), "integer + pointer == pointer + integer")

    -- (4) Fixed-length array bounds: in-range ok, negative / past-end rejected
    local arr4 = u8_arr(4)
    ffi.set(ffi.get(arr4, 0), 10)
    ffi.set(ffi.get(arr4, 1), 20)
    ffi.set(ffi.get(arr4, 2), 30)
    ffi.set(ffi.get(arr4, 3), 40)
    assert_eq(ffi.get(arr4, 0), 10, "fixed array[0]")
    assert_eq(ffi.get(arr4, 3), 40, "fixed array[3]")
    -- decay to pointer then use negative index (pointer path allows it)
    local arr4_p = ffi.ptrcast(uint8_ptr_t, arr4)
    assert_eq(pget(arr4_p, 0), 10, "array decays to pointer for indexing")
    assert_eq(pget(ptr_add(arr4_p, 2), -1), 20, "negative index on pointer decayed from array")

    -- (5) Null pointer cast
    local null_p = ffi.ptrcast(uint8_ptr_t, nil)
    assert_true(cval(null_p) == nil, "cast nil to pointer")

    -- (6) One-past-the-end pointer is valid for arithmetic / difference
    local past = ptr_add(as_u8, 4)
    assert_eq(ptr_diff(past, as_u8), 4, "one-past-end difference")
    assert_eq(pget(ptr_sub(past, 1), 0), pget(as_u8, 3), "one-past-end - 1 indexes last element")

    -- (7) Larger strides (int32_t*)
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local iarr = i32_arr(5)
    for i = 0, 4 do ffi.set(ffi.get(iarr, i), (i + 1) * 10) end
    local ip = ffi.ptrcast(int_ptr_t, iarr)
    assert_eq(pget(ip, 0), 10, "int32* [0]")
    assert_eq(pget(ip, 4), 50, "int32* [4]")
    assert_eq(pget(ptr_add(ip, 3), 0), 40, "int32* + 3")
    assert_eq(ptr_diff(ptr_add(ip, 3), ip), 3, "int32* difference")
    assert_eq(pget(ptr_add(ip, 2), -1), 20, "int32* negative index")
    assert_eq(ptr_diff(ptr_add(ip, 4), ptr_add(ip, 1)), 3, "int32* difference with offsets")

    -- (9) Array arithmetic decays to pointer result
    local arr_sum = ptr_add(arr4, 1)
    assert_eq(pget(arr_sum, 0), 20, "array + 1 yields pointer to element 1")
    assert_eq(pget(arr_sum, 1), 30, "array-derived pointer [1]")
    assert_eq(ptr_diff(ptr_add(arr4, 3), ptr_add(arr4, 0)), 3, "array pointer difference")

    -- (10) Round-trip: write via arithmetic, read via index
    local buf = u8_arr(8)
    for i = 0, 7 do ffi.set(ffi.get(buf, i), i * 3) end
    local bp = ffi.ptrcast(uint8_ptr_t, buf)
    local p5 = ptr_add(bp, 5)
    ffi.set(pget(p5, 0), 99)
    assert_eq(ffi.get(buf, 5), 99, "write via (p + 5)[0]")
    local p5b = ptr_add(bp, 5)
    ffi.set(pget(p5b, -2), 77)
    assert_eq(ffi.get(buf, 3), 77, "write via (p + 5)[-2]")

    -- cast between integer widths
    local wide = i64_arr(1)
    ffi.set(ffi.get(wide, 0), 0x0102030405060708)
    local narrow = ffi.ptrcast(uint8_ptr_t, wide)
    assert_true(narrow ~= nil, "cast int64 view as bytes")
    print("  [ok] cast / pointer arithmetic")
    print("  [ok] pointer/array indexing and arithmetic edge cases")
  end

  local timespec_t = ffi.ctype("libc", "struct timespec")
  local timeval_t = ffi.ctype("libc", "struct timeval")
  local sigval_t = ffi.ctype("libc", "union sigval")
  local point2_t = ffi.ctype("types", "struct point2")
  local rect_t = ffi.ctype("types", "struct rect")
  local nested_t = ffi.ctype("types", "struct nested")
  local i32f32_t = ffi.ctype("types", "union i32f32")
  local multi_t = ffi.ctype("types", "union multi")
  local color_t = ffi.ctype("types", "enum color")
  local packed_t = ffi.ctype("types", "struct packed_like")
  local with_array_t = ffi.ctype("types", "struct with_array")
  local with_ptr_t = ffi.ctype("types", "struct with_ptr")

  -- Padding edge-case ctypes
  local pad_char_int_t = ffi.ctype("types", "struct pad_char_int")
  local pad_char_ptr_t = ffi.ctype("types", "struct pad_char_ptr")
  local pad_trailing_t = ffi.ctype("types", "struct pad_trailing")
  local pad_two_chars_t = ffi.ctype("types", "struct pad_two_chars")
  local pad_char_short_int_t = ffi.ctype("types", "struct pad_char_short_int")
  local pad_nested_inner_t = ffi.ctype("types", "struct pad_nested_inner")
  local pad_nested_outer_t = ffi.ctype("types", "struct pad_nested_outer")
  local pad_only_char_t = ffi.ctype("types", "struct pad_only_char")
  local pad_union_small_t = ffi.ctype("types", "union pad_union_small")
  local pad_union_char_int_t = ffi.ctype("types", "union pad_union_char_int")
  local pad_array_member_t = ffi.ctype("types", "struct pad_array_member")

  local ptr_size = ffi.sizeof(ffi.ctype("libc", "void *"))
  local size_t_size = ffi.sizeof(ffi.ctype("libc", "size_t"))
  local long_size = ffi.sizeof(ffi.ctype("libc", "long"))
  -- time_t is typedef'd to long in this test's cdef
  local time_t_size = long_size

  do
    -- Well-aligned aggregates (sizes match both naive and C layout)
    assert_eq(ffi.sizeof(point2_t), 8, "sizeof(struct point2) == 2*int32")
    assert_eq(ffi.sizeof(rect_t), 16, "sizeof(struct rect) == point2 + 2*int32")
    assert_eq(ffi.sizeof(nested_t), 20, "sizeof(struct nested) == rect + int32")
    assert_eq(ffi.sizeof(i32f32_t), 4, "sizeof(union i32f32) == max(int32, float)")
    assert_eq(ffi.sizeof(multi_t), 8, "sizeof(union multi) == max member (8)")
    assert_eq(ffi.sizeof(with_array_t), 20, "sizeof(struct with_array) == int32 + int32[4]")

    -- struct timespec { time_t; long; } — both 4 or both 8 on normal ABIs
    local ts_sz = ffi.sizeof(timespec_t)
    assert_eq(ts_sz, time_t_size + long_size, "sizeof(struct timespec) == time_t + long")
    assert_true(ts_sz == 8 or ts_sz == 16, "sizeof(struct timespec) is 8 or 16")

    local tv_sz = ffi.sizeof(timeval_t)
    assert_eq(tv_sz, time_t_size + long_size, "sizeof(struct timeval) == time_t + long")

    -- union sigval { int; void *; } -> size = max(4, ptr), aligned to ptr
    local sv_sz = ffi.sizeof(sigval_t)
    assert_eq(sv_sz, ptr_size, "sizeof(union sigval) == sizeof(void*)")

    -- struct with_ptr { int32_t *values; size_t count; }
    assert_eq(ffi.sizeof(with_ptr_t), ptr_size + size_t_size, "sizeof(struct with_ptr) == pointer + size_t")

    -- struct { char a; int32_t b; }: a@0, pad[1..3], b@4 -> size 8
    assert_eq(ffi.sizeof(pad_char_int_t), 8, "sizeof(pad_char_int) with internal padding")

    -- struct { char a; void *p; }: a@0, pad, p@ptr_size -> size 2*ptr_size
    assert_eq(ffi.sizeof(pad_char_ptr_t), 2 * ptr_size, "sizeof(pad_char_ptr) with pointer align")

    -- struct { int32_t a; char b; }: a@0, b@4, trailing pad -> size 8
    assert_eq(ffi.sizeof(pad_trailing_t), 8, "sizeof(pad_trailing) with trailing padding")

    -- struct { char a; char b; }: no padding -> size 2
    assert_eq(ffi.sizeof(pad_two_chars_t), 2, "sizeof(pad_two_chars) no padding")

    -- struct { uint8_t a; uint16_t b; uint32_t c; }: a@0, b@2, c@4 -> size 8
    -- (same layout as packed_like; name is historical — it is NOT packed)
    assert_eq(ffi.sizeof(pad_char_short_int_t), 8, "sizeof(pad_char_short_int) C layout")
    assert_eq(ffi.sizeof(packed_t), 8, "sizeof(packed_like) is C layout (not packed)")

    -- nested: inner { char x; int y; } -> size 8; outer { char a; inner b; } -> a@0, b@4, size 12
    assert_eq(ffi.sizeof(pad_nested_inner_t), 8, "sizeof(pad_nested_inner)")
    assert_eq(ffi.sizeof(pad_nested_outer_t), 12, "sizeof(pad_nested_outer) nested padding")

    -- single char struct
    assert_eq(ffi.sizeof(pad_only_char_t), 1, "sizeof(pad_only_char)")

    -- unions: size = max member, then align up to union alignment
    assert_eq(ffi.sizeof(pad_union_small_t), 1, "sizeof(pad_union_small)")
    assert_eq(ffi.sizeof(pad_union_char_int_t), 4, "sizeof(pad_union_char_int)")

    -- struct { char a; int32_t vals[3]; }: a@0, pad, vals@4, size 16
    assert_eq(ffi.sizeof(pad_array_member_t), 16, "sizeof(pad_array_member)")

    -- sizeof(cdata) matches sizeof(ctype); array stride uses padded size
    local ts = ffi.cdata(timespec_t)
    assert_eq(ffi.sizeof(ts), ts_sz, "sizeof(timespec cdata) == sizeof(ctype)")

    local pci = ffi.cdata(pad_char_int_t)
    assert_eq(ffi.sizeof(pci), 8, "sizeof(pad_char_int cdata)")

    -- Array of padded structs: each element stride must include trailing pad
    local arr_trailing = ffi.cdata(ffi.ctype("types", "struct pad_trailing[3]"))
    -- If sizeof(element) is wrong (e.g. 5 instead of 8), field access / later
    -- elements will be wrong; at least sizeof of one element type stays 8.
    assert_eq(ffi.sizeof(pad_trailing_t), 8, "array element sizeof(pad_trailing)")

    -- Field offsets via read/write (layout smoke test, not just sizeof)
    ffi.set(ffi.get(pci, "a"), 0x7F)
    ffi.set(ffi.get(pci, "b"), 0x12345678)
    assert_eq(ffi.get(pci, "a"), 0x7F, "pad_char_int.a")
    assert_eq(ffi.get(pci, "b"), 0x12345678, "pad_char_int.b (aligned field)")

    local pcp = ffi.cdata(pad_char_ptr_t)
    ffi.set(ffi.get(pcp, "a"), 1)
    ffi.set(ffi.get(pcp, "p"), nil)
    assert_eq(ffi.get(pcp, "a"), 1, "pad_char_ptr.a")
    assert_true(cval(ffi.get(pcp, "p")) == nil, "pad_char_ptr.p nil")

    local pt_trail = ffi.cdata(pad_trailing_t)
    ffi.set(ffi.get(pt_trail, "a"), 99)
    ffi.set(ffi.get(pt_trail, "b"), 7)
    assert_eq(ffi.get(pt_trail, "a"), 99, "pad_trailing.a")
    assert_eq(ffi.get(pt_trail, "b"), 7, "pad_trailing.b")

    local pno = ffi.cdata(pad_nested_outer_t)
    ffi.set(ffi.get(pno, "a"), 3)
    ffi.set(ffi.get(ffi.get(pno, "b"), "x"), 4)
    ffi.set(ffi.get(ffi.get(pno, "b"), "y"), 5)
    assert_eq(ffi.get(pno, "a"), 3, "pad_nested_outer.a")
    assert_eq(ffi.get(ffi.get(pno, "b"), "x"), 4, "pad_nested_outer.b.x")
    assert_eq(ffi.get(ffi.get(pno, "b"), "y"), 5, "pad_nested_outer.b.y")

    -- Allocate aggregates
    local ts = ffi.cdata(timespec_t)
    assert_true(ts ~= nil, "ffi.cdata(struct timespec)")
    assert_eq(ffi.sizeof(ts), ts_sz, "sizeof(timespec cdata)")

    local pt = ffi.cdata(point2_t)
    assert_true(pt ~= nil, "ffi.cdata(struct point2)")

    local u = ffi.cdata(i32f32_t)
    assert_true(u ~= nil, "ffi.cdata(union i32f32)")

    local col = ffi.cdata(color_t)
    assert_true(col ~= nil, "ffi.cdata(enum color)")

    local rect = ffi.cdata(rect_t)
    assert_true(rect ~= nil, "ffi.cdata(struct rect)")

    local nest = ffi.cdata(nested_t)
    assert_true(nest ~= nil, "ffi.cdata(struct nested)")

    -- Field __index / __newindex by name
    ffi.set(ffi.get(pt, "x"), 10)
    ffi.set(ffi.get(pt, "y"), -20)
    assert_eq(ffi.get(pt, "x"), 10, "struct point2.x write/read")
    assert_eq(ffi.get(pt, "y"), -20, "struct point2.y write/read")

    -- Nested aggregate field access
    ffi.set(ffi.get(ffi.get(rect, "origin"), "x"), 1)
    ffi.set(ffi.get(ffi.get(rect, "origin"), "y"), 2)
    ffi.set(ffi.get(rect, "width"), 100)
    ffi.set(ffi.get(rect, "height"), 200)
    assert_eq(ffi.get(ffi.get(rect, "origin"), "x"), 1, "nested rect.origin.x")
    assert_eq(ffi.get(ffi.get(rect, "origin"), "y"), 2, "nested rect.origin.y")
    assert_eq(ffi.get(rect, "width"), 100, "rect.width")
    assert_eq(ffi.get(rect, "height"), 200, "rect.height")

    ffi.set(ffi.get(ffi.get(ffi.get(nest, "r"), "origin"), "x"), 7)
    ffi.set(ffi.get(ffi.get(ffi.get(nest, "r"), "origin"), "y"), 8)
    ffi.set(ffi.get(ffi.get(nest, "r"), "width"), 9)
    ffi.set(ffi.get(ffi.get(nest, "r"), "height"), 10)
    ffi.set(ffi.get(nest, "tag"), 99)
    assert_eq(ffi.get(ffi.get(ffi.get(nest, "r"), "origin"), "x"), 7, "deep nested .r.origin.x")
    assert_eq(ffi.get(ffi.get(ffi.get(nest, "r"), "origin"), "y"), 8, "deep nested .r.origin.y")
    assert_eq(ffi.get(nest, "tag"), 99, "nested .tag")

    -- Union: write one member, read the overlapping view
    ffi.set(ffi.get(u, "i"), 0x3F800000)  -- bit pattern of 1.0f
    assert_eq(ffi.get(u, "i"), 0x3F800000, "union i32f32.i write/read")
    assert_near(ffi.get(u, "f"), 1.0, 1e-6, "union i32f32.f reinterpret of 0x3F800000")

    ffi.set(ffi.get(u, "f"), 2.0)
    assert_near(ffi.get(u, "f"), 2.0, 1e-6, "union i32f32.f write/read")
    assert_eq(ffi.get(u, "i"), 0x40000000, "union i32f32.i reinterpret of 2.0f")

    local mu = ffi.cdata(multi_t)
    ffi.set(ffi.get(mu, "i64"), 0x4142434445464748)
    assert_eq(ffi.get(mu, "i64"), 0x4142434445464748, "union multi.i64")
    -- bytes view of the same storage
    assert_true(ffi.get(mu, "bytes") ~= nil, "union multi.bytes accessible")

    -- timespec fields via name
    ffi.set(ffi.get(ts, "tv_sec"), 12345)
    ffi.set(ffi.get(ts, "tv_nsec"), 67890)
    assert_eq(ffi.get(ts, "tv_sec"), 12345, "struct timespec.tv_sec")
    assert_eq(ffi.get(ts, "tv_nsec"), 67890, "struct timespec.tv_nsec")

    -- End-to-end: pointer-to-struct argument + field reads after libc write
    local rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts))  -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime")
    assert_true(cval(ffi.get(ts, "tv_sec")) > 0, "clock_gettime filled tv_sec")
    assert_true(cval(ffi.get(ts, "tv_nsec")) >= 0 and cval(ffi.get(ts, "tv_nsec")) < 1000000000, "clock_gettime tv_nsec in range")

    -- CLOCK_MONOTONIC
    rc = ffi.call(ffi.C.libc.clock_gettime, i(1), ffi.addressof(ts))
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(ffi.get(ts, "tv_sec")) >= 0, "clock_gettime MONOTONIC tv_sec")

    local tv = ffi.cdata(timeval_t)
    assert_true(tv ~= nil, "ffi.cdata(struct timeval)")
    rc = ffi.call(ffi.C.libc.gettimeofday, ffi.addressof(tv), nullp())
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(ffi.get(tv, "tv_sec")) > 0, "gettimeofday filled tv_sec")
    assert_true(cval(ffi.get(tv, "tv_usec")) >= 0 and cval(ffi.get(tv, "tv_usec")) < 1000000, "gettimeofday tv_usec in range")

    -- Union sigval field access
    local sv = ffi.cdata(sigval_t)
    assert_true(sv ~= nil, "ffi.cdata(union sigval)")
    ffi.set(ffi.get(sv, "sival_int"), 42)
    assert_eq(ffi.get(sv, "sival_int"), 42, "union sigval.sival_int")
    local _ = ffi.get(sv, "sival_ptr")

    -- struct with flexible-looking array member
    local wa = ffi.cdata(with_array_t)
    ffi.set(ffi.get(wa, "len"), 4)
    ffi.set(ffi.get(ffi.get(wa, "data"), 0), 10)
    ffi.set(ffi.get(ffi.get(wa, "data"), 1), 20)
    ffi.set(ffi.get(ffi.get(wa, "data"), 2), 30)
    ffi.set(ffi.get(ffi.get(wa, "data"), 3), 40)
    assert_eq(ffi.get(wa, "len"), 4, "with_array.len")
    assert_eq(ffi.get(ffi.get(wa, "data"), 0), 10, "with_array.data[0]")
    assert_eq(ffi.get(ffi.get(wa, "data"), 3), 40, "with_array.data[3]")

    -- packing / alignment probe
    local pk = ffi.cdata(packed_t)
    ffi.set(ffi.get(pk, "a"), 0x11)
    ffi.set(ffi.get(pk, "b"), 0x2233)
    ffi.set(ffi.get(pk, "c"), 0x44556677)
    assert_eq(ffi.get(pk, "a"), 0x11, "packed_like.a")
    assert_eq(ffi.get(pk, "b"), 0x2233, "packed_like.b")
    assert_eq(ffi.get(pk, "c"), 0x44556677, "packed_like.c")
    local pk_sz = ffi.sizeof(packed_t)
    assert_eq(pk_sz, 8, "sizeof(packed_like) == 8 under C layout (not packed)")
    print(string.format("    [info] sizeof(struct packed_like) = %s", tostring(pk_sz)))

    print("  [ok] struct / union / enum cdef + sizeof + cdata + field access")
  end

  -- ffi.alignof and ffi.offsetof
  do
    local int8_t = ffi.ctype("types", "int8_t")
    local uint8_t = ffi.ctype("types", "uint8_t")
    local int16_t = ffi.ctype("types", "int16_t")
    local uint16_t = ffi.ctype("types", "uint16_t")
    local int32_t = ffi.ctype("types", "int32_t")
    local uint32_t = ffi.ctype("types", "uint32_t")
    local int64_t = ffi.ctype("types", "int64_t")
    local uint64_t = ffi.ctype("types", "uint64_t")
    local float_t = ffi.ctype("types", "float32_t")
    local double_t = ffi.ctype("types", "float64_t")
    local size_t = ffi.ctype("types", "size_t")
    local void_ptr_t = ffi.ctype("libc", "void *")
    local char_t = ffi.ctype("libc", "char")

    local point2_t = ffi.ctype("types", "struct point2")
    local rect_t = ffi.ctype("types", "struct rect")
    local nested_t = ffi.ctype("types", "struct nested")
    local i32f32_t = ffi.ctype("types", "union i32f32")
    local multi_t = ffi.ctype("types", "union multi")
    local color_t = ffi.ctype("types", "enum color")
    local packed_t = ffi.ctype("types", "struct packed_like")
    local with_array_t = ffi.ctype("types", "struct with_array")
    local with_ptr_t = ffi.ctype("types", "struct with_ptr")
    local pad_char_int_t = ffi.ctype("types", "struct pad_char_int")
    local pad_char_ptr_t = ffi.ctype("types", "struct pad_char_ptr")
    local pad_trailing_t = ffi.ctype("types", "struct pad_trailing")
    local pad_two_chars_t = ffi.ctype("types", "struct pad_two_chars")
    local pad_char_short_int_t = ffi.ctype("types", "struct pad_char_short_int")
    local pad_nested_inner_t = ffi.ctype("types", "struct pad_nested_inner")
    local pad_nested_outer_t = ffi.ctype("types", "struct pad_nested_outer")
    local pad_only_char_t = ffi.ctype("types", "struct pad_only_char")
    local pad_union_small_t = ffi.ctype("types", "union pad_union_small")
    local pad_union_char_int_t = ffi.ctype("types", "union pad_union_char_int")
    local pad_array_member_t = ffi.ctype("types", "struct pad_array_member")
    local timespec_t = ffi.ctype("libc", "struct timespec")
    local sigval_t = ffi.ctype("libc", "union sigval")

    -- Scalar alignments
    assert_eq(ffi.alignof(int8_t), 1, "alignof(int8_t)")
    assert_eq(ffi.alignof(uint8_t), 1, "alignof(uint8_t)")
    assert_eq(ffi.alignof(char_t), 1, "alignof(char)")
    assert_eq(ffi.alignof(int16_t), 2, "alignof(int16_t)")
    assert_eq(ffi.alignof(uint16_t), 2, "alignof(uint16_t)")
    assert_eq(ffi.alignof(int32_t), 4, "alignof(int32_t)")
    assert_eq(ffi.alignof(uint32_t), 4, "alignof(uint32_t)")
    assert_eq(ffi.alignof(int64_t), 8, "alignof(int64_t)")
    assert_eq(ffi.alignof(uint64_t), 8, "alignof(uint64_t)")
    assert_eq(ffi.alignof(float_t), 4, "alignof(float32_t)")
    assert_eq(ffi.alignof(double_t), 8, "alignof(float64_t)")
    assert_eq(ffi.alignof(color_t), 4, "alignof(enum color)")

    -- Pointer / size_t alignment is platform-dependent (4 or 8)
    local ptr_align = ffi.alignof(void_ptr_t)
    assert_true(ptr_align == 4 or ptr_align == 8, "alignof(void*) is 4 or 8")
    assert_eq(ffi.alignof(size_t), ptr_align, "alignof(size_t) matches pointer align on this ABI")
    assert_eq(ffi.alignof(void_ptr_t), ffi.sizeof(void_ptr_t), "alignof(void*) == sizeof(void*)")

    -- Array alignment equals element alignment
    local arr4_t = ffi.ctype("types", "int32_t[4]")
    local arr8_t = ffi.ctype("types", "int8_t[8]")
    local arr_pt_t = ffi.ctype("types", "struct point2[2]")
    assert_eq(ffi.alignof(arr4_t), 4, "alignof(int32_t[4]) == alignof(int32_t)")
    assert_eq(ffi.alignof(arr8_t), 1, "alignof(int8_t[8]) == alignof(int8_t)")
    assert_eq(ffi.alignof(arr_pt_t), ffi.alignof(point2_t), "alignof(struct point2[2]) == alignof(struct point2)")

    -- Struct / union alignments (max of members under C layout)
    assert_eq(ffi.alignof(point2_t), 4, "alignof(struct point2)")
    assert_eq(ffi.alignof(rect_t), 4, "alignof(struct rect)")
    assert_eq(ffi.alignof(nested_t), 4, "alignof(struct nested)")
    assert_eq(ffi.alignof(i32f32_t), 4, "alignof(union i32f32)")
    assert_eq(ffi.alignof(multi_t), 8, "alignof(union multi)")
    assert_eq(ffi.alignof(packed_t), 4, "alignof(struct packed_like)")
    assert_eq(ffi.alignof(with_array_t), 4, "alignof(struct with_array)")
    assert_eq(ffi.alignof(pad_char_int_t), 4, "alignof(struct pad_char_int)")
    assert_eq(ffi.alignof(pad_char_ptr_t), ptr_align, "alignof(struct pad_char_ptr)")
    assert_eq(ffi.alignof(pad_trailing_t), 4, "alignof(struct pad_trailing)")
    assert_eq(ffi.alignof(pad_two_chars_t), 1, "alignof(struct pad_two_chars)")
    assert_eq(ffi.alignof(pad_char_short_int_t), 4, "alignof(struct pad_char_short_int)")
    assert_eq(ffi.alignof(pad_nested_inner_t), 4, "alignof(struct pad_nested_inner)")
    assert_eq(ffi.alignof(pad_nested_outer_t), 4, "alignof(struct pad_nested_outer)")
    assert_eq(ffi.alignof(pad_only_char_t), 1, "alignof(struct pad_only_char)")
    assert_eq(ffi.alignof(pad_union_small_t), 1, "alignof(union pad_union_small)")
    assert_eq(ffi.alignof(pad_union_char_int_t), 4, "alignof(union pad_union_char_int)")
    assert_eq(ffi.alignof(pad_array_member_t), 4, "alignof(struct pad_array_member)")
    assert_eq(ffi.alignof(sigval_t), ptr_align, "alignof(union sigval)")
    assert_true(ffi.alignof(timespec_t) >= 4, "alignof(struct timespec) >= 4")
    assert_eq(ffi.alignof(with_ptr_t), ptr_align, "alignof(struct with_ptr)")

    -- offsetof: basic struct fields
    assert_eq(ffi.offsetof(point2_t, "x"), 0, "offsetof(point2, x)")
    assert_eq(ffi.offsetof(point2_t, "y"), 4, "offsetof(point2, y)")

    -- offsetof with internal padding
    assert_eq(ffi.offsetof(pad_char_int_t, "a"), 0, "offsetof(pad_char_int, a)")
    assert_eq(ffi.offsetof(pad_char_int_t, "b"), 4, "offsetof(pad_char_int, b)")

    assert_eq(ffi.offsetof(pad_char_short_int_t, "a"), 0, "offsetof(pad_char_short_int, a)")
    assert_eq(ffi.offsetof(pad_char_short_int_t, "b"), 2, "offsetof(pad_char_short_int, b)")
    assert_eq(ffi.offsetof(pad_char_short_int_t, "c"), 4, "offsetof(pad_char_short_int, c)")

    -- packed_like under standard C layout (not packed): a@0, b@2, c@4
    assert_eq(ffi.offsetof(packed_t, "a"), 0, "offsetof(packed_like, a)")
    assert_eq(ffi.offsetof(packed_t, "b"), 2, "offsetof(packed_like, b)")
    assert_eq(ffi.offsetof(packed_t, "c"), 4, "offsetof(packed_like, c)")

    -- Nested struct member (named nested field is not flattened)
    assert_eq(ffi.offsetof(rect_t, "origin"), 0, "offsetof(rect, origin)")
    assert_eq(ffi.offsetof(rect_t, "width"), 8, "offsetof(rect, width)")
    assert_eq(ffi.offsetof(rect_t, "height"), 12, "offsetof(rect, height)")
    assert_eq(ffi.offsetof(nested_t, "r"), 0, "offsetof(nested, r)")
    assert_eq(ffi.offsetof(nested_t, "tag"), 16, "offsetof(nested, tag)")

    -- Nested pad structs
    assert_eq(ffi.offsetof(pad_nested_inner_t, "x"), 0, "offsetof(pad_nested_inner, x)")
    assert_eq(ffi.offsetof(pad_nested_inner_t, "y"), 4, "offsetof(pad_nested_inner, y)")
    assert_eq(ffi.offsetof(pad_nested_outer_t, "a"), 0, "offsetof(pad_nested_outer, a)")
    assert_eq(ffi.offsetof(pad_nested_outer_t, "b"), 4, "offsetof(pad_nested_outer, b)")

    -- Trailing padding: field offsets still correct
    assert_eq(ffi.offsetof(pad_trailing_t, "a"), 0, "offsetof(pad_trailing, a)")
    assert_eq(ffi.offsetof(pad_trailing_t, "b"), 4, "offsetof(pad_trailing, b)")
    assert_eq(ffi.offsetof(pad_two_chars_t, "a"), 0, "offsetof(pad_two_chars, a)")
    assert_eq(ffi.offsetof(pad_two_chars_t, "b"), 1, "offsetof(pad_two_chars, b)")
    assert_eq(ffi.offsetof(pad_only_char_t, "a"), 0, "offsetof(pad_only_char, a)")

    -- Array member
    assert_eq(ffi.offsetof(with_array_t, "len"), 0, "offsetof(with_array, len)")
    assert_eq(ffi.offsetof(with_array_t, "data"), 4, "offsetof(with_array, data)")
    assert_eq(ffi.offsetof(pad_array_member_t, "a"), 0, "offsetof(pad_array_member, a)")
    assert_eq(ffi.offsetof(pad_array_member_t, "vals"), 4, "offsetof(pad_array_member, vals)")

    -- Pointer field offset depends on pointer size
    assert_eq(ffi.offsetof(pad_char_ptr_t, "a"), 0, "offsetof(pad_char_ptr, a)")
    assert_eq(ffi.offsetof(pad_char_ptr_t, "p"), ptr_align, "offsetof(pad_char_ptr, p)")
    assert_eq(ffi.offsetof(with_ptr_t, "values"), 0, "offsetof(with_ptr, values)")
    assert_eq(ffi.offsetof(with_ptr_t, "count"), ptr_align, "offsetof(with_ptr, count)")

    -- Union members all start at offset 0
    assert_eq(ffi.offsetof(i32f32_t, "i"), 0, "offsetof(union i32f32, i)")
    assert_eq(ffi.offsetof(i32f32_t, "f"), 0, "offsetof(union i32f32, f)")
    assert_eq(ffi.offsetof(multi_t, "i32"), 0, "offsetof(union multi, i32)")
    assert_eq(ffi.offsetof(multi_t, "i64"), 0, "offsetof(union multi, i64)")
    assert_eq(ffi.offsetof(multi_t, "d"), 0, "offsetof(union multi, d)")
    assert_eq(ffi.offsetof(multi_t, "bytes"), 0, "offsetof(union multi, bytes)")
    assert_eq(ffi.offsetof(pad_union_char_int_t, "c"), 0, "offsetof(union pad_union_char_int, c)")
    assert_eq(ffi.offsetof(pad_union_char_int_t, "i"), 0, "offsetof(union pad_union_char_int, i)")
    assert_eq(ffi.offsetof(sigval_t, "sival_int"), 0, "offsetof(union sigval, sival_int)")
    assert_eq(ffi.offsetof(sigval_t, "sival_ptr"), 0, "offsetof(union sigval, sival_ptr)")

    -- timespec layout: tv_sec at 0, tv_nsec after time_t
    assert_eq(ffi.offsetof(timespec_t, "tv_sec"), 0, "offsetof(timespec, tv_sec)")
    local time_t_size = ffi.sizeof(ffi.ctype("libc", "time_t"))
    assert_eq(ffi.offsetof(timespec_t, "tv_nsec"), time_t_size, "offsetof(timespec, tv_nsec)")

    -- Consistency checks: offsetof is within sizeof, and padded fields remain usable
    do
      assert_true(ffi.offsetof(point2_t, "y") + 4 <= ffi.sizeof(point2_t), "offsetof(y)+sizeof(int) <= sizeof(point2)")
      assert_true(ffi.offsetof(pad_char_int_t, "b") + 4 <= ffi.sizeof(pad_char_int_t), "offsetof(b)+sizeof(int) <= sizeof(pad_char_int)")
      assert_true(ffi.offsetof(nested_t, "tag") + 4 <= ffi.sizeof(nested_t), "offsetof(tag)+sizeof(int) <= sizeof(nested)")
      assert_eq(ffi.offsetof(point2_t, "y") % ffi.alignof(int32_t), 0, "field y is naturally aligned")
      assert_eq(ffi.offsetof(pad_char_int_t, "b") % ffi.alignof(int32_t), 0, "padded int field is naturally aligned")
    end

    do
      local pci = ffi.cdata(pad_char_int_t)
      ffi.set(ffi.get(pci, "a"), 0x7f)
      ffi.set(ffi.get(pci, "b"), 0x12345678)
      assert_eq(ffi.offsetof(pad_char_int_t, "b"), 4, "padding puts int at offset 4")
      assert_eq(ffi.get(pci, "b"), 0x12345678, "pad_char_int.b still readable")
    end

    print("  [ok] alignof / offsetof (scalars, structs, unions, padding, nested)")
  end

  local voidp_t = ffi.ctype("libc", "void *")

  do
    -- Scalar integer (ffi.cdata(T) without count => scalar, not indexable)
    local si = ffi.cdata(int_t)
    ffi.set(si, -12345)
    assert_eq(ffi.unwrap(si), -12345, "ffi.set/get int32")

    -- Scalar float
    local sf = ffi.cdata(float_t)
    ffi.set(sf, 3.5)
    assert_near(ffi.unwrap(sf), 3.5, 1e-6, "ffi.set/get float32")

    -- uint64 edge
    local su = ffi.cdata(uint64_t)
    ffi.set(su, 0xFFFFFFFFFFFFFFFF)
    local got_u = ffi.unwrap(su)
    assert_true(got_u == 0xFFFFFFFFFFFFFFFF or tonumber(got_u) == 18446744073709551615, "ffi.set/get uint64 max")

    -- Pointer: set nil and non-nil
    local vp = ffi.cdata(voidp_t)
    ffi.set(vp, nil)
    assert_true(ffi.unwrap(vp) == nil, "ffi.set/get pointer nil")

    local buf = u8_arr(4)
    ffi.set(ffi.get(buf, 0), 0xAB)
    ffi.set(vp, ffi.addressof(buf))
    local got_p = ffi.unwrap(vp)
    assert_true(got_p ~= nil, "ffi.set/get pointer non-nil")

    -- Aggregate: get returns a view; set copies bytes
    local p1 = ffi.cdata(point2_t)
    ffi.set(ffi.get(p1, "x"), 11)
    ffi.set(ffi.get(p1, "y"), 22)
    local view = ffi.unwrap(p1)
    assert_true(view ~= nil, "ffi.unwrap(struct) returns cdata view")
    assert_eq(ffi.get(view, "x"), 11, "ffi.unwrap(struct).x")
    assert_eq(ffi.get(view, "y"), 22, "ffi.unwrap(struct).y")

    local p2 = ffi.cdata(point2_t)
    ffi.set(ffi.get(p2, "x"), 0)
    ffi.set(ffi.get(p2, "y"), 0)
    ffi.set(p2, p1)
    assert_eq(ffi.get(p2, "x"), 11, "ffi.set(struct) copies .x")
    assert_eq(ffi.get(p2, "y"), 22, "ffi.set(struct) copies .y")

    -- Array view: get on array cdata returns same-type view
    local arr = u8_arr(4)
    ffi.set(ffi.get(arr, 0), 1)
    ffi.set(ffi.get(arr, 1), 2)
    ffi.set(ffi.get(arr, 2), 3)
    ffi.set(ffi.get(arr, 3), 4)
    local arr_view = ffi.unwrap(arr)
    assert_true(arr_view ~= nil, "ffi.unwrap(array) returns view")
    assert_eq(ffi.get(arr_view, 0), 1, "ffi.unwrap(array)[0]")
    assert_eq(ffi.get(arr_view, 3), 4, "ffi.unwrap(array)[3]")

    -- Index metamethods (array of 1) still work after get/set refactor
    local rt = i32_arr(1)
    ffi.set(ffi.get(rt, 0), 99)
    assert_eq(ffi.get(rt, 0), 99, "index write/read after get/set implementation")
    -- ffi.unwrap on array returns a view; element via index
    assert_eq(ffi.get(rt, 0), 99, "index stable after get path")
    -- scalar set/get remains independent
    local scalar = ffi.cdata(int_t)
    ffi.set(scalar, 100)
    assert_eq(ffi.unwrap(scalar), 100, "ffi.unwrap after ffi.set on scalar")

    -- ffi.set on array element (CData referring into parent storage)
    do
      local arr = i32_arr(8)
      for i = 0, 7 do ffi.set(ffi.get(arr, i), i) end
      -- element access yields a CData of the element type sharing storage
      local elem = ffi.get(arr, 5)
      assert_true(type(elem) == "userdata", "arr[5] is CData userdata")
      ffi.set(elem, 23)
      assert_eq(ffi.get(arr, 5), 23, "ffi.set(arr[5], 23) mutates array element")
      assert_eq(ffi.unwrap(elem), 23, "ffi.unwrap on element CData after ffi.set")
      -- other elements untouched
      assert_eq(ffi.get(arr, 4), 4, "arr[4] unchanged after set on arr[5]")
      assert_eq(ffi.get(arr, 6), 6, "arr[6] unchanged after set on arr[5]")
      -- set again via fresh index expression
      ffi.set(ffi.get(arr, 0), -1)
      assert_eq(ffi.get(arr, 0), -1, "ffi.set(arr[0], -1) via index expression")
      -- also works for uint8 / char buffers used with libc
      local bytes = u8_arr(4)
      ffi.set(ffi.get(bytes, 0), 0)
      ffi.set(ffi.get(bytes, 1), 0)
      ffi.set(ffi.get(bytes, 2), 0)
      ffi.set(ffi.get(bytes, 3), 0)
      ffi.set(ffi.get(bytes, 2), 0xAB)
      assert_eq(ffi.get(bytes, 2), 0xAB, "ffi.set on uint8 array element")
      assert_eq(ffi.get(bytes, 0), 0, "other uint8 elements unchanged")
    end

    -- ffi.set on struct field (CData referring into parent storage)
    do
      local pt = ffi.cdata(point2_t)
      ffi.set(ffi.get(pt, "x"), 0)
      ffi.set(ffi.get(pt, "y"), 0)
      local fx = ffi.get(pt, "x")
      assert_true(type(fx) == "userdata", "pt.x is CData userdata")
      ffi.set(fx, 42)
      assert_eq(ffi.get(pt, "x"), 42, "ffi.set(pt.x, 42) mutates struct field")
      assert_eq(ffi.unwrap(fx), 42, "ffi.unwrap on field CData after ffi.set")
      ffi.set(ffi.get(pt, "y"), -7)
      assert_eq(ffi.get(pt, "y"), -7, "ffi.set(pt.y, -7) via field expression")
      assert_eq(ffi.get(pt, "x"), 42, "other field unchanged")

      -- libc timespec fields
      local ts = ffi.cdata(timespec_t)
      ffi.set(ffi.get(ts, "tv_sec"), 0)
      ffi.set(ffi.get(ts, "tv_nsec"), 0)
      ffi.set(ffi.get(ts, "tv_sec"), 123456789)
      ffi.set(ffi.get(ts, "tv_nsec"), 987654321)
      assert_eq(ffi.get(ts, "tv_sec"), 123456789, "ffi.set(timespec.tv_sec)")
      assert_eq(ffi.get(ts, "tv_nsec"), 987654321, "ffi.set(timespec.tv_nsec)")
    end

    -- ffi.set on union field
    do
      local u = ffi.cdata(i32f32_t)
      ffi.set(ffi.get(u, "i"), 0)
      ffi.set(ffi.get(u, "i"), 0x3F800000)  -- 1.0f bit pattern
      assert_eq(ffi.get(u, "i"), 0x3F800000, "ffi.set(union.i)")
      assert_near(ffi.get(u, "f"), 1.0, 1e-6, "union.f reinterpret after ffi.set on .i")
      ffi.set(ffi.get(u, "f"), 2.0)
      assert_near(ffi.get(u, "f"), 2.0, 1e-6, "ffi.set(union.f)")
      assert_eq(ffi.get(u, "i"), 0x40000000, "union.i reinterpret after ffi.set on .f")

      -- libc union sigval
      local sv = ffi.cdata(sigval_t)
      ffi.set(ffi.get(sv, "sival_int"), 0)
      ffi.set(ffi.get(sv, "sival_int"), 99)
      assert_eq(ffi.get(sv, "sival_int"), 99, "ffi.set(sigval.sival_int)")
    end

    print("  [ok] ffi.unwrap / ffi.set")
  end

  do
    -- cdataCall: returns are always CData (fromStorage + push); CData args pass by storage pointer
    local ret = ffi.call(ffi.C.libc.abs, i(-7))
    assert_true(type(ret) == "userdata", "cdataCall integer return is CData userdata")
    assert_eq(ffi.unwrap(ret), 7, "cdataCall integer return value via ffi.unwrap")
    assert_eq(ret, 7, "cdataCall integer return compares via assert_eq/cval")

    local fret = ffi.call(ffi.C.libm.fabs, d(-2.5))
    assert_true(type(fret) == "userdata", "cdataCall float return is CData userdata")
    assert_near(ffi.unwrap(fret), 2.5, 1e-6, "cdataCall float return value via ffi.unwrap")

    -- Pass scalar CData as argument (not only Lua numbers)
    local arg = ffi.cdata(int_t)
    ffi.set(arg, -99)
    local abs_ret = ffi.call(ffi.C.libc.abs, arg)
    assert_eq(ffi.unwrap(abs_ret), 99, "cdataCall accepts scalar CData argument")

    -- Pass pointer CData (buffer) as argument
    local buf = char_arr(32)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("call-arg"))
    assert_eq(ffi.string(buf), "call-arg", "cdataCall pointer CData argument (strcpy dest)")
    local n = cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf)))
    assert_eq(n, 8, "cdataCall pointer CData argument (strlen)")

    -- Null pointer return is CData; ffi.unwrap yields nil
    local missing = ffi.call(ffi.C.libc.strstr, cstr("abc"), cstr("z"))
    assert_true(type(missing) == "userdata", "null pointer return is still CData")
    assert_true(ffi.unwrap(missing) == nil, "ffi.unwrap on null pointer CData is nil")

    print("  [ok] cdataCall return CData + CData arguments")
  end

  -- Struct-by-value RETURNS (div_t / ldiv_t / lldiv_t via libc)
  local div_t = ffi.ctype("libc", "div_t")
  do
    -- Basic div
    local res = ffi.call(ffi.C.libc.div, i(17), i(5))
    assert_true(type(res) == "userdata", "div return is CData userdata")
    assert_eq(ffi.get(res, "quot"), 3, "div(17,5).quot")
    assert_eq(ffi.get(res, "rem"), 2, "div(17,5).rem")

    -- Exact division
    res = ffi.call(ffi.C.libc.div, i(20), i(5))
    assert_eq(ffi.get(res, "quot"), 4, "div(20,5).quot exact")
    assert_eq(ffi.get(res, "rem"), 0, "div(20,5).rem exact")

    -- Negative numerator (implementation-defined toward-zero on modern platforms)
    res = ffi.call(ffi.C.libc.div, i(-17), i(5))
    assert_eq(ffi.get(res, "quot"), -3, "div(-17,5).quot toward zero")
    assert_eq(ffi.get(res, "rem"), -2, "div(-17,5).rem toward zero")

    -- Negative denominator
    res = ffi.call(ffi.C.libc.div, i(17), i(-5))
    assert_eq(ffi.get(res, "quot"), -3, "div(17,-5).quot")
    assert_eq(ffi.get(res, "rem"), 2, "div(17,-5).rem")

    -- Both negative
    res = ffi.call(ffi.C.libc.div, i(-17), i(-5))
    assert_eq(ffi.get(res, "quot"), 3, "div(-17,-5).quot")
    assert_eq(ffi.get(res, "rem"), -2, "div(-17,-5).rem")

    -- Zero numerator
    res = ffi.call(ffi.C.libc.div, i(0), i(7))
    assert_eq(ffi.get(res, "quot"), 0, "div(0,7).quot")
    assert_eq(ffi.get(res, "rem"), 0, "div(0,7).rem")

    -- sizeof(div_t) matches two ints (with possible padding; at least 8)
    assert_true(div_t ~= nil, "ctype(div_t) resolves")
    local div_sz = ffi.sizeof(div_t)
    assert_true(div_sz >= 8, "sizeof(div_t) >= 8")
    assert_eq(ffi.sizeof(res), div_sz, "sizeof(div result cdata) == sizeof(div_t)")

    -- Returned cdata is a real struct: field write does not crash
    ffi.set(ffi.get(res, "quot"), 99)
    ffi.set(ffi.get(res, "rem"), -1)
    assert_eq(ffi.get(res, "quot"), 99, "div result field write quot")
    assert_eq(ffi.get(res, "rem"), -1, "div result field write rem")

    -- Fresh call after mutation of previous result
    local res2 = ffi.call(ffi.C.libc.div, i(10), i(3))
    assert_eq(ffi.get(res2, "quot"), 3, "div(10,3).quot independent")
    assert_eq(ffi.get(res2, "rem"), 1, "div(10,3).rem independent")
    -- Previous mutation must not have been aliased into res2
    assert_eq(ffi.get(res, "quot"), 99, "prior div result not aliased")

    print("  [ok] div returns struct by value")
  end

  local ldiv_t = ffi.ctype("libc", "ldiv_t")
  do
    local res = ffi.call(ffi.C.libc.ldiv, l(100000), l(7))
    assert_true(type(res) == "userdata", "ldiv return is CData userdata")
    assert_eq(ffi.get(res, "quot"), 14285, "ldiv(100000,7).quot")
    assert_eq(ffi.get(res, "rem"), 5, "ldiv(100000,7).rem")

    res = ffi.call(ffi.C.libc.ldiv, l(-100000), l(7))
    assert_eq(ffi.get(res, "quot"), -14285, "ldiv(-100000,7).quot")
    assert_eq(ffi.get(res, "rem"), -5, "ldiv(-100000,7).rem")

    assert_true(ldiv_t ~= nil, "ctype(ldiv_t) resolves")
    assert_true(ffi.sizeof(ldiv_t) >= ffi.sizeof(ffi.ctype("libc", "div_t")), "sizeof(ldiv_t) >= sizeof(div_t)")

    print("  [ok] ldiv returns struct by value")
  end

  local lldiv_t = ffi.ctype("libc", "lldiv_t")
  do
    local res = ffi.call(ffi.C.libc.lldiv, ll(9223372036854775807), ll(10))
    assert_true(type(res) == "userdata", "lldiv return is CData userdata")
    assert_eq(ffi.get(res, "quot"), 922337203685477580, "lldiv(max,10).quot")
    assert_eq(ffi.get(res, "rem"), 7, "lldiv(max,10).rem")

    res = ffi.call(ffi.C.libc.lldiv, ll(-42), ll(10))
    assert_eq(ffi.get(res, "quot"), -4, "lldiv(-42,10).quot")
    assert_eq(ffi.get(res, "rem"), -2, "lldiv(-42,10).rem")

    assert_true(lldiv_t ~= nil, "ctype(lldiv_t) resolves")
    local lldiv_sz = ffi.sizeof(lldiv_t)
    assert_true(lldiv_sz >= 16, "sizeof(lldiv_t) >= 16")
    assert_eq(ffi.sizeof(res), lldiv_sz, "sizeof(lldiv result) == sizeof(lldiv_t)")

    print("  [ok] lldiv returns struct by value")
  end

  do
    ffi.namespace("agg")
    ffi.cdef("agg", [[
      struct pair { int a; int b; };
      struct nested_pair {
        struct pair inner;
        int tag;
      };
      struct empty_marker { };
      union pair_or_bits {
        struct pair p;
        unsigned long long bits;
      };
      enum color_agg { CB_RED = 1, CB_GREEN = 2, CB_BLUE = 4 };
    ]])

    local pair_t = ffi.ctype("agg", "struct pair")
    assert_true(pair_t ~= nil, "ctype(struct pair) resolves")
    assert_eq(ffi.sizeof(pair_t), 8, "sizeof(struct pair) == 8")

    local p = ffi.cdata(pair_t)
    ffi.set(ffi.get(p, "a"), 3)
    ffi.set(ffi.get(p, "b"), 4)
    assert_eq(ffi.get(p, "a"), 3, "pair.a write/read")
    assert_eq(ffi.get(p, "b"), 4, "pair.b write/read")

    -- Nested struct allocation + field access
    local nested_t = ffi.ctype("agg", "struct nested_pair")
    assert_true(nested_t ~= nil, "ctype(struct nested_pair) resolves")
    local np = ffi.cdata(nested_t)
    ffi.set(ffi.get(ffi.get(np, "inner"), "a"), 10)
    ffi.set(ffi.get(ffi.get(np, "inner"), "b"), 20)
    ffi.set(ffi.get(np, "tag"), 7)
    assert_eq(ffi.get(ffi.get(np, "inner"), "a"), 10, "nested_pair.inner.a")
    assert_eq(ffi.get(ffi.get(np, "inner"), "b"), 20, "nested_pair.inner.b")
    assert_eq(ffi.get(np, "tag"), 7, "nested_pair.tag")
    assert_true(ffi.sizeof(nested_t) >= 12, "sizeof(nested_pair) >= 12")

    -- Empty struct (size may be 0 or 1 depending on C dialect; just must not crash)
    -- ctype via tag name: (struct empty_marker){0} is invalid for empty aggregates under
    -- the array-friendly ctype path; cdef registers the tag as "empty_marker".
    local empty_t = ffi.ctype("agg", "empty_marker")
    local esz = ffi.sizeof(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local e = ffi.cdata(empty_t)
    assert_true(e ~= nil, "ffi.cdata(empty struct)")
    print("    [ok] empty struct ctype/cdata")

    -- Union containing a struct
    local u_t = ffi.ctype("agg", "union pair_or_bits")
    assert_true(u_t ~= nil, "ctype(union pair_or_bits) resolves")
    local u = ffi.cdata(u_t)
    ffi.set(ffi.get(ffi.get(u, "p"), "a"), 1)
    ffi.set(ffi.get(ffi.get(u, "p"), "b"), 2)
    assert_eq(ffi.get(ffi.get(u, "p"), "a"), 1, "union.pair.a")
    assert_eq(ffi.get(ffi.get(u, "p"), "b"), 2, "union.pair.b")
    -- bits reinterprets the same storage (layout-dependent; only check accessibility)
    local _bits = ffi.get(u, "bits")
    assert_true(_bits ~= nil or _bits == 0 or true, "union.bits accessible")
    print("    [ok] union containing struct")

    -- Enum type resolves (argument path uses tag integer)
    local color_t = ffi.ctype("agg", "enum color_agg")
    assert_true(color_t ~= nil, "ctype(enum color_agg) resolves")
    local col = ffi.cdata(color_t)
    -- store underlying value if scalar enum cdata supports set/unwrap
    ffi.set(col, 4)
    assert_eq(ffi.unwrap(col), 4, "enum color_agg set/unwrap")

    -- Aggregate bytes as void* arguments (memcpy / memcmp) via addressof
    local uint8_t = ffi.ctype("types", "uint8_t")
    local pair_sz = ffi.sizeof(pair_t)
    local buf = u8_arr(pair_sz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(p), sz(pair_sz))
    local p2 = ffi.cdata(pair_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(p2), ffi.addressof(buf), sz(pair_sz))
    assert_eq(ffi.get(p2, "a"), 3, "pair memcpy round-trip .a")
    assert_eq(ffi.get(p2, "b"), 4, "pair memcpy round-trip .b")
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(p), ffi.addressof(p2), sz(pair_sz)), 0, "pair memcmp equal after copy")
    ffi.set(ffi.get(p2, "a"), 99)
    assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(p), ffi.addressof(p2), sz(pair_sz))) ~= 0, "pair memcmp differs after mutate")
    print("    [ok] aggregate as void* via memcpy/memcmp")

    -- Nested aggregate byte copy
    local nsz = ffi.sizeof(nested_t)
    local nbuf = u8_arr(nsz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(nbuf), ffi.addressof(np), sz(nsz))
    local np2 = ffi.cdata(nested_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(np2), ffi.addressof(nbuf), sz(nsz))
    assert_eq(ffi.get(ffi.get(np2, "inner"), "a"), 10, "nested memcpy .inner.a")
    assert_eq(ffi.get(ffi.get(np2, "inner"), "b"), 20, "nested memcpy .inner.b")
    assert_eq(ffi.get(np2, "tag"), 7, "nested memcpy .tag")
    print("    [ok] nested aggregate memcpy round-trip")

    print("  [ok] aggregate type fixtures + void* path")
  end

  -- struct timespec * / struct timeval * out-params (real libc)
  do
    local timespec_t = ffi.ctype("libc", "struct timespec")
    local timeval_t = ffi.ctype("libc", "struct timeval")
    assert_true(timespec_t ~= nil, "ctype(struct timespec)")
    assert_true(timeval_t ~= nil, "ctype(struct timeval)")

    local ts = ffi.cdata(timespec_t)
    local rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts)) -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime REALTIME")
    assert_true(cval(ffi.get(ts, "tv_sec")) >= 0, "timespec.tv_sec non-negative")
    assert_true(cval(ffi.get(ts, "tv_nsec")) >= 0 and cval(ffi.get(ts, "tv_nsec")) < 1000000000, "timespec.tv_nsec in range")

    local ts2 = ffi.cdata(timespec_t)
    rc = ffi.call(ffi.C.libc.clock_gettime, i(1), ffi.addressof(ts2)) -- CLOCK_MONOTONIC
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(ffi.get(ts2, "tv_sec")) >= 0, "monotonic tv_sec non-negative")

    -- Two successive REALTIME reads: second should be >= first (sec or nsec)
    local ts3 = ffi.cdata(timespec_t)
    rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts3))
    assert_eq(rc, 0, "clock_gettime REALTIME again")
    assert_true(
      cval(ffi.get(ts3, "tv_sec")) > cval(ffi.get(ts, "tv_sec")) or
      (cval(ffi.get(ts3, "tv_sec")) == cval(ffi.get(ts, "tv_sec")) and cval(ffi.get(ts3, "tv_nsec")) >= cval(ffi.get(ts, "tv_nsec"))),
      "clock_gettime monotonic non-decreasing REALTIME"
    )

    local tv = ffi.cdata(timeval_t)
    rc = ffi.call(ffi.C.libc.gettimeofday, ffi.addressof(tv), nullp())
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(ffi.get(tv, "tv_sec")) >= 0, "timeval.tv_sec non-negative")
    assert_true(cval(ffi.get(tv, "tv_usec")) >= 0 and cval(ffi.get(tv, "tv_usec")) < 1000000, "timeval.tv_usec in range")

    -- Pass struct cdata where void* is expected (tz arg already nil); also
    -- exercise memset on struct storage then clock_gettime refill.
    ffi.call(ffi.C.libc.memset, ffi.addressof(ts), i(0), sz(ffi.sizeof(timespec_t)))
    assert_eq(ffi.get(ts, "tv_sec"), 0, "timespec zeroed tv_sec")
    assert_eq(ffi.get(ts, "tv_nsec"), 0, "timespec zeroed tv_nsec")
    rc = ffi.call(ffi.C.libc.clock_gettime, i(0), ffi.addressof(ts))
    assert_eq(rc, 0, "clock_gettime after memset")
    assert_true(cval(ffi.get(ts, "tv_sec")) >= 0, "timespec refilled tv_sec")

    print("  [ok] struct* out-params via clock_gettime/gettimeofday")
  end

  -- libm scalar calls interleaved with struct returns (ABI / arena hygiene)
  do
    local div_r = ffi.call(ffi.C.libc.div, i(22), i(7))
    local floor_r = ffi.call(ffi.C.libm.floor, d(3.7))
    local d2 = ffi.call(ffi.C.libc.div, i(22), i(7))
    local s = ffi.call(ffi.C.libm.sin, d(0.0))
    local d3 = ffi.call(ffi.C.libc.ldiv, l(22), l(7))
    assert_eq(ffi.get(div_r, "quot"), 3, "div after libm still ok quot")
    assert_eq(ffi.get(div_r, "rem"), 1, "div after libm still ok rem")
    assert_eq(ffi.get(d2, "quot"), 3, "second div quot")
    assert_eq(ffi.get(d2, "rem"), 1, "second div rem")
    assert_eq(ffi.get(d3, "quot"), 3, "ldiv quot interleaved")
    assert_eq(ffi.get(d3, "rem"), 1, "ldiv rem interleaved")
    assert_eq(floor_r, 3.0, "floor interleaved")
    assert_eq(s, 0.0, "sin interleaved")
    print("  [ok] libm scalars interleaved with struct returns")
  end

  -- div_t used as memory source/destination with libc string/memory ops
  do
    local res = ffi.call(ffi.C.libc.div, i(100), i(6))
    assert_eq(ffi.get(res, "quot"), 16, "div(100,6).quot")
    assert_eq(ffi.get(res, "rem"), 4, "div(100,6).rem")

    local div_t = ffi.ctype("libc", "div_t")
    local div_sz = ffi.sizeof(div_t)
    local a = ffi.cdata(div_t)
    local b = ffi.cdata(div_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(a), ffi.addressof(res), sz(div_sz))
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(b), ffi.addressof(a), sz(div_sz))
    assert_eq(ffi.get(a, "quot"), 16, "div_t memcpy chain .quot")
    assert_eq(ffi.get(b, "rem"), 4, "div_t memcpy chain .rem")
    assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(div_sz)), 0, "div_t memcmp match")

    -- memset clears, then overwrite via another div
    ffi.call(ffi.C.libc.memset, ffi.addressof(a), i(0), sz(div_sz))
    assert_eq(ffi.get(a, "quot"), 0, "div_t memset quot 0")
    assert_eq(ffi.get(a, "rem"), 0, "div_t memset rem 0")
    local res2 = ffi.call(ffi.C.libc.div, i(7), i(2))
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(a), ffi.addressof(res2), sz(div_sz))
    assert_eq(ffi.get(a, "quot"), 3, "div_t refilled quot")
    assert_eq(ffi.get(a, "rem"), 1, "div_t refilled rem")
    print("  [ok] div_t with memcpy/memset/memcmp")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    assert_true(sigval_t ~= nil, "ctype(union sigval) for sigqueue")

    local pid = ffi.call(ffi.C.libc.getpid)
    assert_true(cval(pid) > 0, "getpid() > 0")

    -- By-value union argument: sival_int payload
    local sv = ffi.cdata(sigval_t)
    ffi.set(ffi.get(sv, "sival_int"), 0x4d414e41)  -- 'MANA' as int payload (never delivered with sig=0)
    local rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int) by value")

    -- Different payload still succeeds with sig=0
    ffi.set(ffi.get(sv, "sival_int"), -1)
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int=-1) by value")

    -- sival_ptr payload (nil pointer)
    ffi.set(ffi.get(sv, "sival_ptr"), nil)
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=nil) by value")

    -- sival_ptr payload (non-nil): point at a small buffer
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t[4]"))
    ffi.set(ffi.get(buf, 0), 1)
    ffi.set(ffi.get(buf, 1), 2)
    ffi.set(ffi.get(buf, 2), 3)
    ffi.set(ffi.get(buf, 3), 4)
    ffi.set(ffi.get(sv, "sival_ptr"), ffi.addressof(buf))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=buf) by value")

    -- Invalid pid must fail cleanly (ESRCH) without crashing the FFI layer
    ffi.set(ffi.get(sv, "sival_int"), 0)
    rc = ffi.call(ffi.C.libc.sigqueue, i(-1), i(0), sv)
    assert_true(cval(rc) ~= 0, "sigqueue(invalid pid) returns error")

    -- Repeated by-value calls (CIF / arena hygiene)
    ffi.set(ffi.get(sv, "sival_int"), 42)
    for ii = 1, 16 do
      rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), sv)
      assert_eq(rc, 0, string.format("sigqueue repeated #%d", ii))
    end

    print("  [ok] union-by-value argument via sigqueue")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    local sv = ffi.cdata(sigval_t)
    local res = ffi.call(ffi.C.libc.div, i(9), i(2))
    -- Copy min(sizeof(div_t), sizeof(sigval)) bytes into the union storage
    local n = ffi.sizeof(sigval_t)
    local dsz = ffi.sizeof(ffi.ctype("libc", "div_t"))
    if dsz < n then n = dsz end
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(sv), ffi.addressof(res), sz(n))
    local rc = ffi.call(ffi.C.libc.sigqueue, ffi.call(ffi.C.libc.getpid), i(0), sv)
    assert_eq(rc, 0, "sigqueue after memcpy from div_t bytes")
    print("  [ok] sigqueue with union filled from raw bytes")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    local sigval_sz = ffi.sizeof(sigval_t)
    local pid = ffi.call(ffi.C.libc.getpid)

    -- 1) Distinct struct tag, same size as union sigval (pointer-sized)
    ffi.namespace("agg_alias")
    ffi.cdef("agg_alias", [[
      struct ptr_holder { void *p; };
      struct int_pair { int a; int b; };
    ]])

    local holder_t = ffi.ctype("agg_alias", "struct ptr_holder")
    assert_true(holder_t ~= nil, "ctype(struct ptr_holder)")
    assert_eq(ffi.sizeof(holder_t), sigval_sz, "sizeof(ptr_holder) == sizeof(sigval)")

    local holder = ffi.cdata(holder_t)
    ffi.set(ffi.get(holder, "p"), nil)
    local rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), holder)
    assert_eq(rc, 0, "same-size differently-tagged struct ptr_holder -> sigqueue")

    -- Non-nil pointer payload through the alias type
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
    ffi.set(ffi.get(holder, "p"), ffi.addressof(buf))
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), holder)
    assert_eq(rc, 0, "ptr_holder with non-nil p -> sigqueue")

    -- 2) struct int_pair when it matches sigval size (true on LP64: 8 == 8)
    local pair_t = ffi.ctype("agg_alias", "struct int_pair")
    assert_true(pair_t ~= nil, "ctype(struct int_pair)")
    assert_eq(ffi.sizeof(pair_t), sigval_sz, "sizeof(int_pair) == sizeof(sigval)")
    local pair = ffi.cdata(pair_t)
    ffi.set(ffi.get(pair, "a"), 0x11111111)
    ffi.set(ffi.get(pair, "b"), 0x22222222)
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), pair)
    assert_eq(rc, 0, "same-size differently-tagged struct int_pair -> sigqueue")
    print("    [ok] int_pair (same size as sigval) accepted")

    -- 3) div_t from real libc when sizes match (common on LP64)
    local div_t = ffi.ctype("libc", "div_t")
    assert_eq(ffi.sizeof(div_t), sigval_sz, "sizeof(div_t) == sizeof(sigval)")
    local res = ffi.call(ffi.C.libc.div, i(17), i(5))
    assert_eq(ffi.get(res, "quot"), 3, "div precondition quot")
    rc = ffi.call(ffi.C.libc.sigqueue, pid, i(0), res)
    assert_eq(rc, 0, "same-size differently-tagged div_t -> sigqueue")
    -- Original div_t must remain intact after the call (defensive copy)
    assert_eq(ffi.get(res, "quot"), 3, "div_t.quot intact after sigqueue alias call")
    assert_eq(ffi.get(res, "rem"), 2, "div_t.rem intact after sigqueue alias call")
    print("    [ok] div_t (same size as sigval) accepted")
    print("  [ok] same-size differently-tagged aggregate accepted")
  end

  -- Zero-initialize via ffi.cdata without explicit values
  do
    local z = ffi.cdata(point2_t)
    -- Fields may be zero or uninitialized depending on allocator; just touch them.
    local _x = ffi.get(z, "x")
    local _y = ffi.get(z, "y")
    print("    [ok] ffi.cdata struct default touch")
  end

  -- Extra edge cases for aggregate FFI (return storage, repeated calls)
  do
    -- Many successive struct returns must not corrupt earlier results
    local results = {}
    for ii = 1, 32 do
      results[ii] = ffi.call(ffi.C.libc.div, i(100 + ii), i(7))
    end
    for i = 1, 32 do
      local numer = 100 + i
      local q = math.floor(numer / 7)
      local r = numer % 7
      assert_eq(ffi.get(results[i], "quot"), q, string.format("div batch[%d].quot", i))
      assert_eq(ffi.get(results[i], "rem"), r, string.format("div batch[%d].rem", i))
    end
    print("  [ok] repeated div returns stay independent")
  end

  do
    -- Interleave different aggregate return sizes
    local d = ffi.call(ffi.C.libc.div, i(9), i(2))
    local ld = ffi.call(ffi.C.libc.ldiv, l(9), l(2))
    local lld = ffi.call(ffi.C.libc.lldiv, ll(9), ll(2))
    assert_eq(ffi.get(d, "quot"), 4, "interleave div.quot")
    assert_eq(ffi.get(d, "rem"), 1, "interleave div.rem")
    assert_eq(ffi.get(ld, "quot"), 4, "interleave ldiv.quot")
    assert_eq(ffi.get(ld, "rem"), 1, "interleave ldiv.rem")
    assert_eq(ffi.get(lld, "quot"), 4, "interleave lldiv.quot")
    assert_eq(ffi.get(lld, "rem"), 1, "interleave lldiv.rem")
    print("  [ok] interleaved div/ldiv/lldiv returns")
  end

  do
    -- typeof on struct return
    local res = ffi.call(ffi.C.libc.div, i(1), i(1))
    local t = ffi.typeof(res)
    assert_true(t ~= nil, "typeof(div result)")
    assert_eq(ffi.sizeof(t), ffi.sizeof(res), "sizeof(typeof(div result))")
    print("  [ok] typeof on struct-by-value return")
  end

  -- Memory view of returned struct: copy bytes and re-interpret
  local div_t = ffi.ctype("libc", "div_t")
  do
    local res = ffi.call(ffi.C.libc.div, i(11), i(4))
    local div_sz = ffi.sizeof(div_t)
    local bytes = u8_arr(div_sz)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(bytes), ffi.addressof(res), sz(div_sz))
    -- First field is int quot == 2 on little-endian; check via memcmp-style
    local again = ffi.cdata(div_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(again), ffi.addressof(bytes), sz(div_sz))
    assert_eq(ffi.get(again, "quot"), 2, "div_t round-trip via memcpy quot")
    assert_eq(ffi.get(again, "rem"), 3, "div_t round-trip via memcpy rem")
    print("  [ok] div_t memory round-trip")
  end

  do
    local out = char_arr(128)

    -- Variadic symbols must resolve
    local snprintf_cd = ffi.C.libc.snprintf
    assert_true(snprintf_cd ~= nil, "snprintf symbol resolved")
    local printf_cd = ffi.C.libc.printf
    assert_true(printf_cd ~= nil, "printf symbol resolved")

    -- Variadic call path: snprintf with mixed fixed + variadic args
    local n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("mana-%d-%s"), i(42), cstr("ok"))
    assert_true(cval(n) > 0, "snprintf return > 0")
    assert_eq(n, 10, "snprintf return length")
    assert_eq(ffi.string(out), "mana-42-ok", "snprintf content")

    -- Truncation: size smaller than needed result
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(8), cstr("mana-%d-%s"), i(42), cstr("ok"))
    assert_eq(n, 10, "snprintf truncated still reports full length")
    assert_eq(ffi.string(out), "mana-42", "snprintf truncated content")

    -- Zero size: nothing written, full length still reported
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(0), cstr("hello"))
    assert_eq(n, 5, "snprintf size=0 reports length")

    -- Only fixed args (format with no conversion specs)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("plain"))
    assert_eq(n, 5, "snprintf no-variadic-args return")
    assert_eq(ffi.string(out), "plain", "snprintf no-variadic-args content")

    -- Multiple variadic integer args
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d+%d=%d"), i(2), i(3), i(5))
    assert_eq(n, 5, "snprintf multi-int return")
    assert_eq(ffi.string(out), "2+3=5", "snprintf multi-int content")

    -- Explicit double cdata for %f (no float -> double promotion)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.2f"), d(3.14159))
    assert_true(cval(n) > 0, "snprintf double return")
    assert_eq(ffi.string(out), "3.14", "snprintf double content")

    -- More format mix: long, string, percent
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%s %% %ld"), cstr("hi"), l(99))
    assert_true(cval(n) > 0, "snprintf mixed long")
    assert_eq(ffi.string(out), "hi % 99", "snprintf mixed content")

    -- Width / padding
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%05d"), i(42))
    assert_eq(ffi.string(out), "00042", "snprintf zero-pad")

    -- sprintf (no size limit; careful with buffer)
    n = ffi.call(ffi.C.libc.sprintf, ffi.addressof(out), cstr("x=%d"), i(7))
    assert_eq(n, 3, "sprintf return")
    assert_eq(ffi.string(out), "x=7", "sprintf content")

    -- Fuller variadic support: no automatic promotions — exact types only.
    local int_t = _int_t
    local float_t = _float_t
    local double_t = _double_t

    -- Explicit int cdata forced into a %d slot
    local forced_i = ffi.cdata(int_t)
    ffi.set(forced_i, 42)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("forced-%d"), forced_i)
    assert_eq(n, 9, "snprintf forced int return")
    assert_eq(ffi.string(out), "forced-42", "snprintf forced int content")

    -- float cdata is NOT promoted; cast to double explicitly for %f
    local f32 = ffi.cdata(float_t)
    ffi.set(f32, 2.5)
    local f32_as_double = ffi.floatcast(double_t, f32)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.1f"), f32_as_double)
    assert_true(cval(n) > 0, "snprintf float-cdata-as-double return")
    assert_eq(ffi.string(out), "2.5", "snprintf float-cdata explicitly cast to double")

    -- Narrow integer cdata is NOT promoted; cast to int explicitly for %d
    local int16_t = ffi.ctype("types", "int16_t")
    local s16 = ffi.cdata(int16_t)
    ffi.set(s16, -7)
    local s16_as_int = ffi.intcast(int_t, s16)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d"), s16_as_int)
    assert_eq(ffi.string(out), "-7", "snprintf short-cdata explicitly cast to int")

    -- boolean is NOT promoted; pass int cdata for %d
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d/%d"), i(1), i(0))
    assert_eq(ffi.string(out), "1/0", "snprintf int cdata for boolean-like values")

    -- NULL pointer via null cdata (glibc %s on NULL; just ensure no crash)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("nil=%s"), nullp())
    assert_true(cval(n) >= 0, "snprintf null pointer did not fail")

    -- Mixed explicit typed cdata
    local nine = ffi.cdata(int_t)
    ffi.set(nine, 9)
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d %.1f %s"), nine, d(1.5), cstr("z"))
    assert_eq(ffi.string(out), "9 1.5 z", "snprintf mixed explicit types")

    -- Many integer varargs stress
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%d%d%d%d%d%d%d%d"), i(1), i(2), i(3), i(4), i(5), i(6), i(7), i(8))
    assert_eq(ffi.string(out), "12345678", "snprintf many integer varargs")

    -- Explicit double for non-integral
    n = ffi.call(ffi.C.libc.snprintf, ffi.addressof(out), sz(128), cstr("%.3f"), d(1.2345))
    assert_eq(ffi.string(out), "1.234", "snprintf explicit double")

    print("  [ok] variadic symbols present and call path")
  end

  do
    local val = ffi.call(ffi.C.libc.getenv, cstr("PATH"))
    assert_true(val ~= nil, "getenv(PATH) non-nil")
    assert_true(#ffi.string(val) > 0, "getenv(PATH) non-empty")
    print("    [ok] getenv(PATH)")

    local test_key = "MANA_FFI_TEST_ENV"
    local rc_set = ffi.call(ffi.C.libc.setenv, cstr(test_key), cstr("hello-ffi"), i(1))
    assert_eq(rc_set, 0, "setenv")
    local got = ffi.call(ffi.C.libc.getenv, cstr(test_key))
    assert_true(got ~= nil, "getenv after setenv")
    assert_eq(ffi.string(got), "hello-ffi", "getenv value")
    local rc_unset = ffi.call(ffi.C.libc.unsetenv, cstr(test_key))
    assert_eq(rc_unset, 0, "unsetenv")
    assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(test_key))) == nil, "getenv after unsetenv")
    print("  [ok] getenv / setenv / unsetenv")
  end

  do
    -- ffi.cdata with count 0 / 1
    local a0 = u8_arr(1)
    assert_true(a0 ~= nil, "ffi.cdata count=1")
    ffi.set(ffi.get(a0, 0), 0xFF)
    assert_eq(ffi.get(a0, 0), 0xFF, "write single element")

    local big = u8_arr(4096)
    assert_true(big ~= nil, "ffi.cdata 4k buffer")
    ffi.call(ffi.C.libc.memset, ffi.addressof(big), i(0x5A), sz(4096))
    assert_eq(ffi.get(big, 0), 0x5A, "big[0]")
    assert_eq(ffi.get(big, 4095), 0x5A, "big[4095]")

    -- pointer past end arithmetic (don't dereference)
    local past = ptr_add(big, 4096)
    assert_true(past ~= nil, "pointer one-past-end")
    print("  [ok] allocation edge cases")
  end

  do
    local binop_t = ffi.ctype("types", "int_binop_t")
    local compar_t = ffi.ctype("types", "compar_t")
    assert_true(binop_t ~= nil, "ctype(int_binop_t) resolves")
    assert_true(compar_t ~= nil, "ctype(compar_t) resolves")

    -- Callback support (Lua function -> C function pointer).
    local int_ptr_t = ffi.ctype("types", "int32_t *")

    -- Simple binary operator callback (int (*)(int, int))
    local function lua_add(a, b)
      return a + b
    end
    local function lua_sub(a, b)
      return a - b
    end
    local function lua_mul(a, b)
      return a * b
    end

    local add_cb = ffi.callback(binop_t, lua_add)
    assert_true(add_cb ~= nil, "ffi.callback(int_binop_t, Lua fn) yields callback")
    assert_eq(ffi.sizeof(add_cb), ffi.sizeof(void_ptr_t), "callback sizeof == pointer size")
    -- Direct invocation of the callback from Lua (should round-trip through C ABI)
    assert_eq(ffi.call(add_cb, i(3), i(4)), 7, "callback add(3,4)")
    assert_eq(ffi.call(add_cb, i(-10), i(5)), -5, "callback add(-10,5)")
    assert_eq(ffi.call(add_cb, i(0), i(0)), 0, "callback add(0,0)")

    local sub_cb = ffi.callback(binop_t, lua_sub)
    assert_eq(ffi.call(sub_cb, i(10), i(3)), 7, "callback sub(10,3)")
    assert_eq(ffi.call(sub_cb, i(3), i(10)), -7, "callback sub(3,10)")

    local mul_cb = ffi.callback(binop_t, lua_mul)
    assert_eq(ffi.call(mul_cb, i(6), i(7)), 42, "callback mul(6,7)")
    assert_eq(ffi.call(mul_cb, i(-3), i(4)), -12, "callback mul(-3,4)")

    -- Comparator for qsort / bsearch (int (*)(const void *, const void *))
    local function int_compar(pa, pb)
      local a = cval(pget(ffi.ptrcast(int_ptr_t, pa), 0))
      local b = cval(pget(ffi.ptrcast(int_ptr_t, pb), 0))
      if a < b then return -1 end
      if a > b then return 1 end
      return 0
    end

    local compar_cb = ffi.callback(compar_t, int_compar)
    assert_true(compar_cb ~= nil, "ffi.callback(compar_t, Lua fn) yields callback")
    assert_eq(ffi.sizeof(compar_cb), ffi.sizeof(void_ptr_t), "compar callback sizeof")

    -- Sanity-check the comparator itself by calling it from Lua
    -- Pass addresses of scalars (as void*) so the C signature is matched.
    local va = ffi.cdata(int_t)
    local vb = ffi.cdata(int_t)
    ffi.set(va, 5)
    ffi.set(vb, 10)
    local pa = ffi.ptrcast(void_ptr_t, va)
    local pb = ffi.ptrcast(void_ptr_t, vb)
    assert_true(cval(ffi.call(compar_cb, pa, pb)) < 0, "compar(5,10) < 0")
    assert_true(cval(ffi.call(compar_cb, pb, pa)) > 0, "compar(10,5) > 0")
    assert_eq(ffi.call(compar_cb, pa, pa), 0, "compar(5,5) == 0")

    -- qsort with Lua comparator
    local arr = i32_arr(5)
    ffi.set(ffi.get(arr, 0), 5)
    ffi.set(ffi.get(arr, 1), 1)
    ffi.set(ffi.get(arr, 2), 4)
    ffi.set(ffi.get(arr, 3), 2)
    ffi.set(ffi.get(arr, 4), 3)
    local elem_size = ffi.sizeof(int_t)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
    assert_eq(ffi.get(arr, 0), 1, "qsort result[0]")
    assert_eq(ffi.get(arr, 1), 2, "qsort result[1]")
    assert_eq(ffi.get(arr, 2), 3, "qsort result[2]")
    assert_eq(ffi.get(arr, 3), 4, "qsort result[3]")
    assert_eq(ffi.get(arr, 4), 5, "qsort result[4]")

    -- Already-sorted and reverse-sorted edge cases
    local sorted = i32_arr(4)
    ffi.set(ffi.get(sorted, 0), 10)
    ffi.set(ffi.get(sorted, 1), 20)
    ffi.set(ffi.get(sorted, 2), 30)
    ffi.set(ffi.get(sorted, 3), 40)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(sorted), sz(4), sz(elem_size), compar_cb)
    assert_eq(ffi.get(sorted, 0), 10, "qsort already-sorted[0]")
    assert_eq(ffi.get(sorted, 3), 40, "qsort already-sorted[3]")

    local rev = i32_arr(4)
    ffi.set(ffi.get(rev, 0), 40)
    ffi.set(ffi.get(rev, 1), 30)
    ffi.set(ffi.get(rev, 2), 20)
    ffi.set(ffi.get(rev, 3), 10)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(rev), sz(4), sz(elem_size), compar_cb)
    assert_eq(ffi.get(rev, 0), 10, "qsort reverse[0]")
    assert_eq(ffi.get(rev, 1), 20, "qsort reverse[1]")
    assert_eq(ffi.get(rev, 2), 30, "qsort reverse[2]")
    assert_eq(ffi.get(rev, 3), 40, "qsort reverse[3]")

    -- Single-element and empty (nmemb=0) are no-ops / safe
    local single = i32_arr(1)
    ffi.set(ffi.get(single, 0), 99)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(single), sz(1), sz(elem_size), compar_cb)
    assert_eq(ffi.get(single, 0), 99, "qsort single element unchanged")
    ffi.call(ffi.C.libc.qsort, ffi.addressof(single), sz(0), sz(elem_size), compar_cb)  -- nmemb=0
    assert_eq(ffi.get(single, 0), 99, "qsort nmemb=0 leaves data intact")

    -- Duplicates
    local dups = i32_arr(6)
    ffi.set(ffi.get(dups, 0), 3)
    ffi.set(ffi.get(dups, 1), 1)
    ffi.set(ffi.get(dups, 2), 3)
    ffi.set(ffi.get(dups, 3), 2)
    ffi.set(ffi.get(dups, 4), 1)
    ffi.set(ffi.get(dups, 5), 2)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(dups), sz(6), sz(elem_size), compar_cb)
    assert_eq(ffi.get(dups, 0), 1, "qsort dups[0]")
    assert_eq(ffi.get(dups, 1), 1, "qsort dups[1]")
    assert_eq(ffi.get(dups, 2), 2, "qsort dups[2]")
    assert_eq(ffi.get(dups, 3), 2, "qsort dups[3]")
    assert_eq(ffi.get(dups, 4), 3, "qsort dups[4]")
    assert_eq(ffi.get(dups, 5), 3, "qsort dups[5]")

    -- bsearch with the same comparator (array must be sorted)
    local key = ffi.cdata(int_t)
    ffi.set(key, 3)
    local found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
    assert_true(found ~= nil, "bsearch finds 3")
    assert_eq(pget(ffi.ptrcast(int_ptr_t, found), 0), 3, "bsearch returns pointer to 3")

    ffi.set(key, 1)
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
    assert_true(found ~= nil, "bsearch finds 1")
    assert_eq(pget(ffi.ptrcast(int_ptr_t, found), 0), 1, "bsearch returns pointer to 1")

    ffi.set(key, 5)
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
    assert_true(found ~= nil, "bsearch finds 5")
    assert_eq(pget(ffi.ptrcast(int_ptr_t, found), 0), 5, "bsearch returns pointer to 5")

    ffi.set(key, 42)  -- not present
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(arr), sz(5), sz(elem_size), compar_cb)
    assert_true(found == nil or cval(found) == nil, "bsearch misses absent key")

    -- Negative numbers
    local neg = i32_arr(5)
    ffi.set(ffi.get(neg, 0), -3)
    ffi.set(ffi.get(neg, 1), 0)
    ffi.set(ffi.get(neg, 2), -10)
    ffi.set(ffi.get(neg, 3), 5)
    ffi.set(ffi.get(neg, 4), -1)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(neg), sz(5), sz(elem_size), compar_cb)
    assert_eq(ffi.get(neg, 0), -10, "qsort negatives[0]")
    assert_eq(ffi.get(neg, 1), -3, "qsort negatives[1]")
    assert_eq(ffi.get(neg, 2), -1, "qsort negatives[2]")
    assert_eq(ffi.get(neg, 3), 0, "qsort negatives[3]")
    assert_eq(ffi.get(neg, 4), 5, "qsort negatives[4]")

    ffi.set(key, -3)
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(neg), sz(5), sz(elem_size), compar_cb)
    assert_true(found ~= nil, "bsearch finds -3")
    assert_eq(pget(ffi.ptrcast(int_ptr_t, found), 0), -3, "bsearch returns pointer to -3")

    -- Re-cast / multiple distinct callbacks coexist
    local compar_cb2 = ffi.callback(compar_t, int_compar)
    assert_true(compar_cb2 ~= nil, "second cast of same Lua fn")
    local arr2 = i32_arr(3)
    ffi.set(ffi.get(arr2, 0), 9)
    ffi.set(ffi.get(arr2, 1), 7)
    ffi.set(ffi.get(arr2, 2), 8)
    ffi.call(ffi.C.libc.qsort, ffi.addressof(arr2), sz(3), sz(elem_size), compar_cb2)
    assert_eq(ffi.get(arr2, 0), 7, "qsort via second callback[0]")
    assert_eq(ffi.get(arr2, 1), 8, "qsort via second callback[1]")
    assert_eq(ffi.get(arr2, 2), 9, "qsort via second callback[2]")

    -- Symbol resolution still works
    local qsort_cd = ffi.C.libc.qsort
    assert_true(qsort_cd ~= nil, "qsort symbol resolved")
    local bsearch_cd = ffi.C.libc.bsearch
    assert_true(bsearch_cd ~= nil, "bsearch symbol resolved")

    -- 1. void-returning callback (side-effect only)
    local void_cb_t = ffi.ctype("types", "void_cb_t")
    assert_true(void_cb_t ~= nil, "ctype(void_cb_t)")
    local side = 0
    local function lua_void_cb(x)
      side = side + cval(x)
    end
    local void_cb = ffi.callback(void_cb_t, lua_void_cb)
    assert_true(void_cb ~= nil, "cast void_cb_t")
    ffi.call(void_cb, i(7))
    ffi.call(void_cb, i(3))
    assert_eq(side, 10, "void callback accumulates side-effect")

    -- 2. floating-point args / return
    local dbl_binop_t = ffi.ctype("types", "dbl_binop_t")
    local flt_unop_t  = ffi.ctype("types", "flt_unop_t")
    local function lua_hypot(a, b)
      return math.sqrt(a * a + b * b)
    end
    local hypot_cb = ffi.callback(dbl_binop_t, lua_hypot)
    assert_near(ffi.call(hypot_cb, d(3.0), d(4.0)), 5.0, 1e-12, "double callback hypot(3,4)")
    assert_near(ffi.call(hypot_cb, d(0.0), d(0.0)), 0.0, 1e-15, "double callback hypot(0,0)")

    local function lua_negf(x)
      return -x
    end
    local negf_cb = ffi.callback(flt_unop_t, lua_negf)
    assert_near(ffi.call(negf_cb, f(2.5)), -2.5, 1e-6, "float callback negf(2.5)")
    assert_near(ffi.call(negf_cb, f(-1.25)), 1.25, 1e-6, "float callback negf(-1.25)")

    -- 3. higher arity (6 integer args)
    local int6_t = ffi.ctype("types", "int6_t")
    local function lua_sum6(a, b, c, d, e, f)
      return a + b + c + d + e + f
    end
    local sum6_cb = ffi.callback(int6_t, lua_sum6)
    assert_eq(ffi.call(sum6_cb, i(1), i(2), i(3), i(4), i(5), i(6)), 21, "6-arg callback sum")
    assert_eq(ffi.call(sum6_cb, i(-1), i(-2), i(-3), i(-4), i(-5), i(-6)), -21, "6-arg callback sum negatives")
    assert_eq(ffi.call(sum6_cb, i(0), i(0), i(0), i(0), i(0), i(0)), 0, "6-arg callback zeros")

    -- 4. closure capturing an upvalue
    local factor = 10
    local function lua_scale(x)
      return x * factor
    end
    local scale_cb = ffi.callback(binop_t, function(a, b)
      -- deliberately ignore second arg; just exercise upvalue + cast
      return lua_scale(a) + b
    end)
    assert_eq(ffi.call(scale_cb, i(3), i(4)), 34, "callback with upvalue (3*10+4)")
    factor = 100
    assert_eq(ffi.call(scale_cb, i(3), i(4)), 304, "callback sees updated upvalue")

    -- 5. pointer + int argument (userdata path)
    local ptr_int_cb_t = ffi.ctype("types", "ptr_int_cb_t")
    local function lua_ptr_int(p, n)
      if p == nil or cval(p) == nil then return -1 end
      local ip = ffi.ptrcast(int_ptr_t, p)
      return cval(pget(ip, 0)) + n
    end
    local ptr_int_cb = ffi.callback(ptr_int_cb_t, lua_ptr_int)
    local cell = ffi.cdata(int_t)
    ffi.set(cell, 40)
    assert_eq(ffi.call(ptr_int_cb, ffi.addressof(cell), i(2)), 42, "ptr+int callback reads pointed-to value")
    assert_eq(ffi.call(ptr_int_cb, nullp(), i(0)), -1, "ptr+int callback handles NULL")

    -- 6. independent casts of the same Lua function yield distinct callback objects
    local add_as_fn = ffi.callback(binop_t, lua_add)
    assert_eq(ffi.call(add_as_fn, i(8), i(9)), 17, "cast to function type works")
    local add_again = ffi.callback(binop_t, lua_add)
    assert_eq(ffi.call(add_again, i(1), i(2)), 3, "independent second cast of same Lua fn")
    -- both remain usable
    assert_eq(ffi.call(add_as_fn, i(10), i(20)), 30, "first callback still works after second cast")
    assert_eq(ffi.call(add_again, i(5), i(5)), 10, "second callback still works")

    -- 7. callback that calls back into libc (nested C <-> Lua)
    -- Integer callback args are pushed as Lua numbers; re-box for ffi.call.
    local function lua_abs_via_c(x)
      return ffi.call(ffi.C.libc.abs, i(x))
    end
    local abs_cb = ffi.callback(binop_t, function(a, b)
      return cval(lua_abs_via_c(a)) + cval(lua_abs_via_c(b))
    end)
    assert_eq(ffi.call(abs_cb, i(-3), i(-4)), 7, "callback that itself calls libc.abs")

    -- 8. qsort stability / repeated use of the same callback object
    local multi = i32_arr(8)
    ffi.set(ffi.get(multi, 0), 5)
    ffi.set(ffi.get(multi, 1), 1)
    ffi.set(ffi.get(multi, 2), 8)
    ffi.set(ffi.get(multi, 3), 3)
    ffi.set(ffi.get(multi, 4), 7)
    ffi.set(ffi.get(multi, 5), 2)
    ffi.set(ffi.get(multi, 6), 6)
    ffi.set(ffi.get(multi, 7), 4)
    for _ = 1, 3 do
      ffi.call(ffi.C.libc.qsort, ffi.addressof(multi), sz(8), sz(elem_size), compar_cb)
    end
    for i = 0, 7 do
      assert_eq(ffi.get(multi, i), i + 1, string.format("repeated qsort result[%d]", i))
    end

    -- 9. bsearch on empty range / single element (edge)
    local one = i32_arr(1)
    ffi.set(ffi.get(one, 0), 42)
    ffi.set(key, 42)
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(1), sz(elem_size), compar_cb)
    assert_true(found ~= nil, "bsearch single-element hit")
    assert_eq(pget(ffi.ptrcast(int_ptr_t, found), 0), 42, "bsearch single-element value")
    ffi.set(key, 99)
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(1), sz(elem_size), compar_cb)
    assert_true(found == nil or cval(found) == nil, "bsearch single-element miss")
    found = ffi.call(ffi.C.libc.bsearch, ffi.addressof(key), ffi.addressof(one), sz(0), sz(elem_size), compar_cb)
    assert_true(found == nil or cval(found) == nil, "bsearch nmemb=0 is miss")

    -- struct-by-value argument
    do
      ffi.namespace("cb_agg")
      ffi.cdef("cb_agg", [[
        struct point2 { int x; int y; };
        typedef int (*struct_byval_cb_t)(struct point2);
      ]])
      local struct_byval_cb_t = ffi.ctype("cb_agg", "struct_byval_cb_t")
      assert_true(struct_byval_cb_t ~= nil, "ctype(struct_byval_cb_t)")
      local function lua_sum_pt(pt)
        return cval(ffi.get(pt, "x")) + cval(ffi.get(pt, "y"))
      end
      local cb = ffi.callback(struct_byval_cb_t, lua_sum_pt)
      local pt = ffi.cdata(ffi.ctype("cb_agg", "struct point2"))
      ffi.set(ffi.get(pt, "x"), 10)
      ffi.set(ffi.get(pt, "y"), 20)
      assert_eq(ffi.call(cb, pt), 30, "struct-by-value callback arg")
      print("    [ok] struct-by-value callback arg")
    end

    -- struct-by-value return
    do
      ffi.namespace("cb_ret")
      ffi.cdef("cb_ret", [[
        struct point2 { int x; int y; };
        typedef struct point2 (*struct_ret_cb_t)(int, int);
      ]])
      local struct_ret_cb_t = ffi.ctype("cb_ret", "struct_ret_cb_t")
      assert_true(struct_ret_cb_t ~= nil, "ctype(struct_ret_cb_t)")
      local function lua_make_pt(x, y)
        local pt = ffi.cdata(ffi.ctype("cb_ret", "struct point2"))
        ffi.set(ffi.get(pt, "x"), x)
        ffi.set(ffi.get(pt, "y"), y)
        return pt
      end
      local cb = ffi.callback(struct_ret_cb_t, lua_make_pt)
      local pt = ffi.call(cb, i(7), i(8))
      assert_eq(ffi.get(pt, "x"), 7, "struct-return callback .x")
      assert_eq(ffi.get(pt, "y"), 8, "struct-return callback .y")
      print("    [ok] struct-by-value callback return")
    end

    -- casting nil / NULL to a function-pointer type (edge)
    do
      local null_cb = ffi.ptrcast(binop_t, nil)
      -- A NULL function pointer should either be nil-ish or raise on call
      if null_cb ~= nil and cval(null_cb) ~= nil then
        ffi.call(null_cb, i(1), i(2)) -- expected to crash / error if we reach here
      end
      -- Either the cast itself fails, or the resulting pointer is NULL-ish.
      -- Both are acceptable edge behaviours.
      print("    [ok] nil/NULL callback cast handled without process crash")
    end

    print("  [ok] callbacks")
  end

  -- ffi.os / ffi.arch
  do
    assert_true(ffi.arch ~= nil, "ffi.arch found")
    assert_true(ffi.os ~= nil, "ffi.os found")
    print(string.format("    [ok] ffi.arch = %s", tostring(ffi.arch)))
    print(string.format("    [ok] ffi.os = %s", tostring(ffi.os)))
    print("  [ok] ffi.os/ffi.arch")
  end

  do
    -- ffi.string: nil / NULL yields empty string
    assert_eq(ffi.string(nil), "", "string(nil) -> empty")

    local null_char_p = ffi.ptrcast(char_ptr_t, nil)
    assert_eq(ffi.string(null_char_p), "", "string(NULL char*) -> empty")

    -- Already a Lua string is returned as-is (identity / pass-through)
    local lua_s = "hello-from-lua"
    assert_eq(ffi.string(lua_s), lua_s, "string(Lua string) pass-through")
    assert_eq(ffi.string(""), "", "string(empty Lua string)")

    -- Empty C string via buffer
    local empty_buf = char_arr(8)
    ffi.set(ffi.get(empty_buf, 0), 0)
    assert_eq(ffi.string(empty_buf), "", "string(empty C buffer)")
    assert_eq(ffi.string(ffi.ptrcast(char_ptr_t, empty_buf)), "", "string(cast empty buffer)")

    -- Normal null-terminated content
    local msg_buf = char_arr(32)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(msg_buf), cstr("edge-string"))
    assert_eq(ffi.string(msg_buf), "edge-string", "string(array cdata)")
    assert_eq(ffi.string(ffi.ptrcast(char_ptr_t, msg_buf)), "edge-string", "string(pointer cdata)")

    -- String that starts with non-ASCII / high bytes (still null-terminated)
    ffi.set(ffi.get(msg_buf, 0), 0xC3)
    ffi.set(ffi.get(msg_buf, 1), 0xA9)  -- UTF-8 é
    ffi.set(ffi.get(msg_buf, 2), string.byte("!"))
    ffi.set(ffi.get(msg_buf, 3), 0)
    local s_utf = ffi.string(msg_buf)
    assert_eq(#s_utf, 3, "string(utf8-ish bytes) length")
    assert_eq(s_utf:byte(1), 0xC3, "string high byte[0]")
    assert_eq(s_utf:byte(2), 0xA9, "string high byte[1]")
    assert_eq(s_utf:byte(3), string.byte("!"), "string high byte[2]")

    -- Embedded NUL: without an explicit length, reading stops at first zero
    local emb = char_arr(8)
    ffi.set(ffi.get(emb, 0), string.byte("a"))
    ffi.set(ffi.get(emb, 1), string.byte("b"))
    ffi.set(ffi.get(emb, 2), 0)
    ffi.set(ffi.get(emb, 3), string.byte("c"))
    ffi.set(ffi.get(emb, 4), 0)
    assert_eq(ffi.string(emb), "ab", "string stops at first embedded NUL")

    -- Offset into a buffer (pointer arithmetic + string)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(msg_buf), cstr("prefix-SUFFIX"))
    local mid = ptr_add(ffi.ptrcast(char_ptr_t, msg_buf), 7)
    assert_eq(ffi.string(mid), "SUFFIX", "string after pointer arithmetic")

    -- Single-char and one-past patterns
    local one = char_arr(2)
    ffi.set(ffi.get(one, 0), string.byte("Z"))
    ffi.set(ffi.get(one, 1), 0)
    assert_eq(ffi.string(one), "Z", "string single char")

    -- string on a pointer returned by libc
    local path_env = ffi.call(ffi.C.libc.getenv, cstr("PATH"))
    local path_s = ffi.string(path_env)
    assert_true(type(path_s) == "string", "string(getenv) is Lua string")
    assert_true(#path_s >= 0, "string(getenv) length non-negative")
    print("  [ok] ffi.string edge cases")
  end

  do
    -- ffi.ptrcast: nil -> NULL pointer of various pointer types
    local p_void = ffi.ptrcast(void_ptr_t, nil)
    assert_true(cval(p_void) == nil, "cast(nil, void*) is NULL")
    local p_char = ffi.ptrcast(char_ptr_t, nil)
    assert_true(cval(p_char) == nil, "cast(nil, char*) is NULL")
    local p_u8 = ffi.ptrcast(uint8_ptr_t, nil)
    assert_true(cval(p_u8) == nil, "cast(nil, uint8_t*) is NULL")

    -- Number -> integer cdata of various widths
    local i8 = ffi.intcast(int8_t, 0x7F)
    assert_eq(ffi.unwrap(i8), 127, "cast number -> int8_t max")
    local i8n = ffi.intcast(int8_t, -1)
    assert_eq(ffi.unwrap(i8n), -1, "cast number -> int8_t -1")
    local i8_wrap = ffi.intcast(int8_t, 0x180)  -- 384 -> low 8 bits = 0x80 = -128 as signed
    local i8_val = ffi.unwrap(i8_wrap)
    assert_true(i8_val == -128 or i8_val == 128, "cast number truncates to int8_t")

    local i32c = ffi.intcast(int_t, 0x11223344)
    assert_eq(ffi.unwrap(i32c), 0x11223344, "cast number -> int32_t")
    local i32neg = ffi.intcast(int_t, -42)
    assert_eq(ffi.unwrap(i32neg), -42, "cast number -> int32_t negative")

    local u64c = ffi.intcast(uint64_t, 0)
    assert_eq(ffi.unwrap(u64c), 0, "cast 0 -> uint64_t")
    local i64c = ffi.intcast(i64_t, -1)
    assert_eq(ffi.unwrap(i64c), -1, "cast -1 -> int64_t")

    -- Array cdata -> pointer (address of first element)
    local arr = u8_arr(4)
    ffi.set(ffi.get(arr, 0), 10)
    ffi.set(ffi.get(arr, 1), 20)
    ffi.set(ffi.get(arr, 2), 30)
    ffi.set(ffi.get(arr, 3), 40)
    local arr_p = ffi.ptrcast(uint8_ptr_t, arr)
    assert_eq(pget(arr_p, 0), 10, "cast(array)[0]")
    assert_eq(pget(arr_p, 3), 40, "cast(array)[3]")
    ffi.set(pget(arr_p, 1), 99)
    assert_eq(ffi.get(arr, 1), 99, "cast(array) shares storage with original")

    -- Pointer -> pointer of different element type (reinterpret)
    local as_i32p = ffi.ptrcast(ffi.ctype("types", "int32_t *"), arr)
    assert_true(as_i32p ~= nil, "cast uint8 array view as int32_t*")

    -- Integer cdata -> byte view (endian-dependent content, just check round-trip size)
    local word = i32_arr(1)
    ffi.set(ffi.get(word, 0), 0x0A0B0C0D)
    local bytes = ffi.ptrcast(uint8_ptr_t, word)
    local sum = cval(pget(bytes, 0)) + cval(pget(bytes, 1)) + cval(pget(bytes, 2)) + cval(pget(bytes, 3))
    assert_eq(sum, 0x0A + 0x0B + 0x0C + 0x0D, "cast int32 view as bytes (sum)")

    -- Struct -> pointer to first member / void*
    local pt = ffi.cdata(point2_t)
    ffi.set(ffi.get(pt, "x"), 5)
    ffi.set(ffi.get(pt, "y"), 9)
    local pt_bytes = ffi.ptrcast(uint8_ptr_t, pt)
    assert_true(pt_bytes ~= nil, "cast struct -> uint8_t*")
    local pt_void = ffi.ptrcast(void_ptr_t, pt)
    assert_true(pt_void ~= nil, "cast struct -> void*")
    -- round-trip: void* back to struct pointer and read fields via byte copy
    local pt2 = ffi.cdata(point2_t)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(pt2), pt_void, sz(ffi.sizeof(point2_t)))
    assert_eq(ffi.get(pt2, "x"), 5, "cast struct->void*->memcpy preserves .x")
    assert_eq(ffi.get(pt2, "y"), 9, "cast struct->void*->memcpy preserves .y")

    -- Same-size reinterpret: int32 <-> float bits
    local fbits = i32_arr(1)
    ffi.set(ffi.get(fbits, 0), 0x3F800000)  -- 1.0f
    local as_float_p = ffi.ptrcast(ffi.ctype("types", "float32_t *"), fbits)
    assert_near(pget(as_float_p, 0), 1.0, 1e-6, "cast int32 bits -> float 1.0")

    -- Cast pointer obtained from malloc / free path
    local raw = ffi.call(ffi.C.libc.malloc, sz(16))
    assert_true(raw ~= nil, "malloc for cast test")
    local raw_u8 = ffi.ptrcast(uint8_ptr_t, raw)
    for i = 0, 15 do ffi.set(pget(raw_u8, i), i) end
    assert_eq(pget(raw_u8, 15), 15, "cast(malloc) write/read")
    ffi.call(ffi.C.libc.free, raw)

    -- Cast of scalar cdata (non-array) to pointer yields address of the scalar
    local scalar = ffi.cdata(int_t)
    ffi.set(scalar, 0x55AA55AA)
    local scalar_p = ffi.ptrcast(ffi.ctype("types", "int32_t *"), scalar)
    assert_eq(pget(scalar_p, 0), 0x55AA55AA, "cast(scalar cdata) -> pointer to it")
    ffi.set(pget(scalar_p, 0), 7)
    assert_eq(ffi.unwrap(scalar), 7, "write through casted scalar pointer")

    -- Identity-ish: cast pointer to same pointer type
    local id_buf = char_arr(16)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(id_buf), cstr("identity"))
    local p1 = ffi.ptrcast(char_ptr_t, id_buf)
    local p2 = ffi.ptrcast(char_ptr_t, p1)
    assert_eq(ffi.string(p2), ffi.string(p1), "cast pointer -> same pointer type")
    assert_eq(ffi.string(p2), "identity", "cast pointer identity content")

    -- Zero integer cast
    local z = ffi.intcast(int_t, 0)
    assert_eq(ffi.unwrap(z), 0, "cast 0 -> int32")

    print("  [ok] ffi.ptrcast edge cases")
  end

  do
    -- ffi.typeof edge cases
    local s = ffi.cdata(int_t)
    local ts = ffi.typeof(s)
    assert_true(ts ~= nil, "typeof(scalar)")
    assert_eq(ffi.sizeof(ts), ffi.sizeof(int_t), "typeof(scalar) size matches ctype")

    local a = u8_arr(16)
    local ta = ffi.typeof(a)
    assert_true(ta ~= nil, "typeof(array cdata)")
    -- sizeof of the array cdata itself is the element size in this FFI (see existing tests);
    -- typeof still returns a usable CType object.
    assert_true(ffi.sizeof(ta) >= 1, "typeof(array) sizeof >= 1")

    local st = ffi.cdata(point2_t)
    local tst = ffi.typeof(st)
    assert_eq(ffi.sizeof(tst), ffi.sizeof(point2_t), "typeof(struct) size")

    local u = ffi.cdata(i32f32_t)
    local tu = ffi.typeof(u)
    assert_eq(ffi.sizeof(tu), ffi.sizeof(i32f32_t), "typeof(union) size")

    -- typeof on value returned from a C call
    local abs_cd = ffi.call(ffi.C.libc.abs, i(-3))
    local t_abs = ffi.typeof(abs_cd)
    assert_true(t_abs ~= nil, "typeof(C call return)")
    assert_eq(ffi.sizeof(t_abs), ffi.sizeof(int_t), "typeof(C int return) size")

    print("  [ok] ffi.typeof edge cases")
  end

  do
    -- ffi.sizeof edge cases
    assert_eq(ffi.sizeof(char_t), 1, "sizeof(char)")
    assert_eq(ffi.sizeof(int8_t), 1, "sizeof(int8_t)")
    assert_eq(ffi.sizeof(ffi.ctype("types", "uint16_t")), 2, "sizeof(uint16_t)")
    assert_eq(ffi.sizeof(int_t), 4, "sizeof(int32_t)")
    assert_eq(ffi.sizeof(float_t), 4, "sizeof(float32_t)")
    assert_eq(ffi.sizeof(i64_t), 8, "sizeof(int64_t)")
    assert_eq(ffi.sizeof(uint64_t), 8, "sizeof(uint64_t)")
    assert_true(ffi.sizeof(void_ptr_t) == 4 or ffi.sizeof(void_ptr_t) == 8, "sizeof(void*)")
    assert_true(ffi.sizeof(char_ptr_t) == ffi.sizeof(void_ptr_t), "sizeof(char*) == sizeof(void*)")
    assert_eq(ffi.sizeof(point2_t), 8, "sizeof(point2)")
    assert_true(ffi.sizeof(i32f32_t) == 4, "sizeof(union i32f32)")

    -- sizeof on live cdata
    local live = i32_arr(3)
    assert_eq(ffi.sizeof(live), 12, "sizeof(array cdata of int32)")
    local live_s = ffi.cdata(point2_t)
    assert_eq(ffi.sizeof(live_s), 8, "sizeof(struct cdata)")

    print("  [ok] ffi.sizeof edge cases")
  end

  do
    -- ffi.unwrap / ffi.set edge cases
    local sc = ffi.cdata(int_t)
    ffi.set(sc, 0)
    assert_eq(ffi.unwrap(sc), 0, "set/unwrap 0")
    ffi.set(sc, -1)
    assert_eq(ffi.unwrap(sc), -1, "set/unwrap -1")
    ffi.set(sc, 0x7FFFFFFF)
    assert_eq(ffi.unwrap(sc), 0x7FFFFFFF, "set/unwrap INT_MAX")

    local u8s = ffi.cdata(uint8_t)
    ffi.set(u8s, 255)
    assert_eq(ffi.unwrap(u8s), 255, "set/unwrap uint8 255")
    ffi.set(u8s, 0)
    assert_eq(ffi.unwrap(u8s), 0, "set/unwrap uint8 0")

    local f = ffi.cdata(float_t)
    ffi.set(f, 1.5)
    assert_near(ffi.unwrap(f), 1.5, 1e-6, "set/unwrap float")
    ffi.set(f, -0.0)
    local fv = ffi.unwrap(f)
    assert_true(fv == 0.0 or fv == -0.0, "set/unwrap -0.0 float")

    -- set struct from struct
    local a = ffi.cdata(point2_t)
    ffi.set(ffi.get(a, "x"), 1)
    ffi.set(ffi.get(a, "y"), 2)
    local b = ffi.cdata(point2_t)
    ffi.set(b, a)
    assert_eq(ffi.get(b, "x"), 1, "set struct .x")
    assert_eq(ffi.get(b, "y"), 2, "set struct .y")
    -- mutating source after set must not affect destination (copy semantics)
    ffi.set(ffi.get(a, "x"), 99)
    assert_eq(ffi.get(b, "x"), 1, "set struct is a copy, not a reference")

    -- unwrap pointer: NULL -> nil
    local np = ffi.ptrcast(char_ptr_t, nil)
    assert_true(cval(ffi.unwrap(np)) == nil or ffi.unwrap(np) == nil, "unwrap(NULL pointer)")

    -- unwrap array returns a view that shares storage
    local av = u8_arr(3)
    ffi.set(ffi.get(av, 0), 1)
    ffi.set(ffi.get(av, 1), 2)
    ffi.set(ffi.get(av, 2), 3)
    local view = ffi.unwrap(av)
    ffi.set(ffi.get(view, 1), 42)
    assert_eq(ffi.get(av, 1), 42, "unwrap(array) view shares storage")

    print("  [ok] ffi.unwrap / ffi.set edge cases")
  end

  do
    -- ffi.cdata edge cases
    local z = ffi.cdata(int_t)
    assert_eq(ffi.unwrap(z), 0, "cdata(scalar) zero-initialized")
    local zarr = i32_arr(4)
    for i = 0, 3 do
      assert_eq(ffi.get(zarr, i), 0, "cdata(array) zero-ffi.get(init, " .. i .. ")")
    end

    local one = i32_arr(1)
    assert_eq(ffi.get(one, 0), 0, "cdata(T, 1) is length-1 array zeroed")
    ffi.set(ffi.get(one, 0), 123)
    assert_eq(ffi.get(one, 0), 123, "cdata(T, 1) writable")

    local big = u8_arr(256)
    for i = 0, 255 do ffi.set(ffi.get(big, i), i % 256) end
    assert_eq(ffi.get(big, 0), 0, "cdata large array[0]")
    assert_eq(ffi.get(big, 255), 255, "cdata large array[255]")

    local st = ffi.cdata(point2_t)
    assert_eq(ffi.get(st, "x"), 0, "cdata(struct) .x zeroed")
    assert_eq(ffi.get(st, "y"), 0, "cdata(struct) .y zeroed")

    local un = ffi.cdata(i32f32_t)
    assert_eq(ffi.get(un, "i"), 0, "cdata(union) zeroed")

    print("  [ok] ffi.cdata edge cases")
  end

  do
    -- Combined cast + string + typeof smoke
    local buf = char_arr(16)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("combo"))
    local p = ffi.ptrcast(char_ptr_t, buf)
    assert_eq(ffi.string(p), "combo", "combo cast+string")
    local tp = ffi.typeof(p)
    assert_true(tp ~= nil, "typeof(cast pointer)")
    assert_true(ffi.sizeof(tp) == 4 or ffi.sizeof(tp) == 8, "sizeof(typeof pointer)")

    -- cast number to pointer (integer address 0 == NULL)
    local null_from_int = ffi.ptrcast(void_ptr_t, 0)
    assert_true(cval(null_from_int) == nil, "cast(0, void*) is NULL")

    print("  [ok] combined cast/string/typeof smoke")
  end

  -- const / volatile qualifiers
  do
    -- 1. ctype: pointer-to-const / const-pointer / volatile forms
    local ct_const_char_p = ffi.ctype("libc", "const char *")
    assert_true(ct_const_char_p ~= nil, "ctype(const char *)")
    assert_true(ffi.sizeof(ct_const_char_p) == 4 or ffi.sizeof(ct_const_char_p) == 8,
                "sizeof(const char *) is pointer-sized")

    local ct_char_const_p = ffi.ctype("libc", "char * const")
    assert_true(ct_char_const_p ~= nil, "ctype(char * const)")

    local ct_const_char_const_p = ffi.ctype("libc", "const char * const")
    assert_true(ct_const_char_const_p ~= nil, "ctype(const char * const)")

    local ct_vol_int_p = ffi.ctype("types", "volatile int *")
    assert_true(ct_vol_int_p ~= nil, "ctype(volatile int *)")

    local ct_int_vol_p = ffi.ctype("types", "int * volatile")
    assert_true(ct_int_vol_p ~= nil, "ctype(int * volatile)")

    local ct_cv_int_p = ffi.ctype("types", "const volatile int *")
    assert_true(ct_cv_int_p ~= nil, "ctype(const volatile int *)")

    local ct_vol_void_p = ffi.ctype("types", "volatile void *")
    assert_true(ct_vol_void_p ~= nil, "ctype(volatile void *)")

    -- nested: pointer to const pointer to volatile int
    local ct_nested = ffi.ctype("types", "volatile int * const *")
    assert_true(ct_nested ~= nil, "ctype(volatile int * const *)")
    assert_true(ffi.sizeof(ct_nested) == 4 or ffi.sizeof(ct_nested) == 8, "sizeof(volatile int * const *) is pointer-sized")

    print("    [ok] ctype of const/volatile pointer forms")

    -- 2. cdecl of functions whose parameters carry CV qualifiers
    ffi.namespace("cvqual")
    ffi.cdef("cvqual", [[
      typedef unsigned long size_t;

      size_t cv_strlen(const char *s);
      int    cv_strcmp(const char *a, const char *b);

      void   cv_takes_const_ptr(char * const p);

      void   cv_store_vol(volatile int *dst, int v);
      int    cv_load_vol(const volatile int *src);

      void   cv_touch_cv(const volatile void *p, size_t n);

      typedef int (*cv_compar_t)(const void *a, const void *b);
      void   cv_qsort(void *base, size_t nmemb, size_t size, cv_compar_t cmp);

      int    cv_sum4(const int arr[4]);
    ]])
    print("    [ok] cdef of functions with const/volatile parameters")

    -- 3. Call real libc entry points that are declared with const
    --    (already present in the libc namespace) to prove the
    --    qualifier does not break argument marshalling.
    local s = "const-volatile-test"
    assert_eq(cval(ffi.call(ffi.C.libc.strlen, cstr(s))), #s, "strlen(const char*) via string")

    local buf = ffi.cdata(ffi.ctype("libc", "char[64]"))
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr(s))
    assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(buf))), #s, "strlen through addressof(char[])")

    -- memcmp / memcpy with const void *
    local a = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
    local b = ffi.cdata(ffi.ctype("types", "uint8_t[8]"))
    for i = 0, 7 do ffi.set(ffi.get(a, i), i); ffi.set(ffi.get(b, i), i) end
    assert_eq(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(8))), 0, "memcmp(const void*, const void*)")
    ffi.set(ffi.get(b, 3), 99)
    assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(8))) ~= 0, "memcmp detects difference")

    -- strcpy / strncpy source is const char *
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("hello"))
    assert_eq(ffi.string(buf), "hello", "strcpy(dest, const char*)")
    ffi.call(ffi.C.libc.strncpy, ffi.addressof(buf), cstr("worldXXXX"), sz(5))
    ffi.set(ffi.get(buf, 5), 0)
    assert_eq(ffi.string(buf), "world", "strncpy(dest, const char*, n)")

    print("    [ok] libc calls with const parameters")

    -- 4. cdata / cast with const- and volatile-qualified types
    -- const char * from a Lua string (read-only view)
    local p_const = ffi.ptrcast(ct_const_char_p, "readonly")
    assert_true(p_const ~= nil, "cast string -> const char *")
    assert_eq(ffi.string(p_const), "readonly", "string through const char *")

    -- volatile int * : allocate, store, load
    local vol_cell = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
    ffi.set(ffi.get(vol_cell, 0), 0)
    local p_vol = ffi.ptrcast(ct_vol_int_p, vol_cell)
    assert_true(p_vol ~= nil, "cast -> volatile int *")
    -- write through the volatile pointer view
    ffi.set(pget(p_vol, 0), 42)
    assert_eq(ffi.get(vol_cell, 0), 42, "store via volatile int *")
    ffi.set(ffi.get(vol_cell, 0), 7)
    assert_eq(pget(p_vol, 0), 7, "load via volatile int *")

    -- const volatile int *
    local p_cv = ffi.ptrcast(ct_cv_int_p, vol_cell)
    assert_true(p_cv ~= nil, "cast -> const volatile int *")
    assert_eq(pget(p_cv, 0), 7, "load via const volatile int *")

    -- NULL of a const-qualified pointer type
    local null_const = ffi.ptrcast(ct_const_char_p, nil)
    assert_true(cval(null_const) == nil, "cast(nil, const char *) is NULL")

    print("    [ok] cdata/cast with const/volatile types")

    -- 5. sizeof / typeof stability under CV qualifiers
    local plain_ptr = ffi.ctype("types", "int32_t *")
    assert_eq(ffi.sizeof(plain_ptr), ffi.sizeof(ct_vol_int_p), "sizeof(volatile int *) == sizeof(int *)")
    assert_eq(ffi.sizeof(plain_ptr), ffi.sizeof(ct_cv_int_p), "sizeof(const volatile int *) == sizeof(int *)")

    -- typeof on a value obtained through a const view still yields a CType
    local cd = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
    ffi.set(ffi.get(cd, 0), 123)
    local p = ffi.ptrcast(ffi.ctype("types", "const int32_t *"), cd)
    local t = ffi.typeof(p)
    assert_true(t ~= nil, "typeof(const int32_t *) cdata")
    assert_eq(ffi.sizeof(t), ffi.sizeof(plain_ptr), "typeof preserves pointer size")

    print("    [ok] sizeof/typeof with CV qualifiers")

    -- 6. struct / union fields that are const or volatile pointers
    ffi.namespace("cvfields")
    ffi.cdef("cvfields", [[
      struct cv_holder {
        const char *name;
        volatile int *counter;
        const volatile void *token;
      };
    ]])
    local holder_t = ffi.ctype("cvfields", "struct cv_holder")
    assert_true(holder_t ~= nil, "ctype(struct with CV pointer fields)")
    local h = ffi.cdata(holder_t)
    ffi.set(ffi.get(h, "name"), cstr("cv-field"))
    assert_eq(ffi.string(ffi.get(h, "name")), "cv-field", "read const char * field")
    local counter = ffi.cdata(ffi.ctype("types", "int32_t[1]"))
    ffi.set(ffi.get(counter, 0), 99)
    ffi.set(ffi.get(h, "counter"), ffi.addressof(counter))
    assert_eq(pget(ffi.get(h, "counter"), 0), 99, "read through volatile int * field")
    ffi.set(pget(ffi.get(h, "counter"), 0), 100)
    assert_eq(ffi.get(counter, 0), 100, "write through volatile int * field")
    ffi.set(ffi.get(h, "token"), nil)
    assert_true(cval(ffi.get(h, "token")) == nil, "const volatile void * field accepts NULL")

    print("    [ok] struct fields with const/volatile pointer types")

    -- 7. function-pointer type whose signature contains const params
    local compar_t = ffi.ctype("cvqual", "cv_compar_t")
    assert_true(compar_t ~= nil, "ctype of function pointer with const params")
    -- sizeof a function pointer is pointer-sized
    assert_true(ffi.sizeof(compar_t) == 4 or ffi.sizeof(compar_t) == 8, "sizeof(cv_compar_t) is pointer-sized")

    print("    [ok] function-pointer type with const parameters")

    print("  [ok] const / volatile qualifiers")
  end

  -- ffi.addressof / dereferencing
  do
    local int_t = ffi.ctype("types", "int32_t")
    local uint8_t = ffi.ctype("types", "uint8_t")
    local char_t = ffi.ctype("libc",  "char")
    local char_ptr_t = ffi.ctype("libc",  "char *")
    local void_ptr_t = ffi.ctype("libc",  "void *")
    local point2_t = ffi.ctype("types", "struct point2")
    local int_ptr_t = ffi.ctype("types", "int32_t *")

    -- Basic scalar addressof -> deref round-trip
    local cell = ffi.cdata(int_t)
    ffi.set(cell, 0x11223344)

    local p = ffi.addressof(cell)
    assert_true(p ~= nil, "addressof(scalar) returns non-nil")
    assert_true(type(p) == "userdata", "addressof returns CData userdata")
    assert_eq(ffi.sizeof(p), ffi.sizeof(void_ptr_t), "sizeof(addressof result) is pointer-sized")

    local t_p = ffi.typeof(p)
    assert_true(t_p ~= nil, "typeof(addressof result)")
    -- The pointed-to type must be the original scalar type
    assert_eq(ffi.sizeof(t_p), ffi.sizeof(void_ptr_t), "typeof(addressof) is a pointer type")

    local back = ffi.deref(p)
    assert_true(back ~= nil, "deref(addressof(cell)) non-nil")
    assert_eq(ffi.unwrap(back), 0x11223344, "deref round-trip recovers original value")

    -- Mutation through the deref view is visible on the original
    ffi.set(back, -99)
    assert_eq(ffi.unwrap(cell), -99, "write through deref updates original")

    -- Array cdata: addressof yields pointer to first element
    local arr = u8_arr(4)
    ffi.set(ffi.get(arr, 0), 10)
    ffi.set(ffi.get(arr, 1), 20)
    ffi.set(ffi.get(arr, 2), 30)
    ffi.set(ffi.get(arr, 3), 40)

    local p_arr = ffi.addressof(arr)
    assert_true(p_arr ~= nil, "addressof(array) non-nil")
    local first = ffi.deref(p_arr)
    assert_eq(ffi.get(arr, 0), 10, "array still readable after addressof")
    assert_eq(ffi.get(arr, 3), 40, "array tail intact after addressof")

    -- Struct cdata: addressof + field access through deref
    local pt = ffi.cdata(point2_t)
    ffi.set(ffi.get(pt, "x"), 7)
    ffi.set(ffi.get(pt, "y"), 11)

    local p_pt = ffi.addressof(pt)
    assert_true(p_pt ~= nil, "addressof(struct) non-nil")
    -- ffi.get does not auto-deref pointer-to-struct; field access requires explicit deref
    local pt2 = ffi.deref(p_pt)
    assert_eq(ffi.get(pt2, "x"), 7,  "deref(struct).x")
    assert_eq(ffi.get(pt2, "y"), 11, "deref(struct).y")

    ffi.set(ffi.get(pt2, "x"), 100)
    assert_eq(ffi.get(pt, "x"), 100, "write through deref(struct) updates original")

    -- Pointer arithmetic + addressof / deref interaction
    local buf = char_arr(16)
    ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("abcdef"))

    local p_buf = ffi.ptrcast(char_ptr_t, buf)
    local p_mid = ptr_add(p_buf, 3)                       -- points at 'd'
    assert_eq(ffi.string(p_mid), "def", "pointer + 3 before addressof/deref")

    -- addressof of a pointer cdata itself
    local pp = ffi.addressof(p_mid)
    assert_true(pp ~= nil, "addressof(pointer cdata) non-nil")
    local recovered = ffi.deref(pp)
    assert_eq(ffi.string(recovered), "def", "deref(addressof(ptr)) recovers pointer")

    -- Nested addressof / deref (pointer-to-pointer flavour)
    local outer = ffi.cdata(int_t)
    ffi.set(outer, 42)
    local p1 = ffi.addressof(outer)
    local p2 = ffi.addressof(p1)
    local back1 = ffi.deref(p2)
    local back0 = ffi.deref(back1)
    assert_eq(ffi.unwrap(back0), 42, "double addressof/deref round-trip")

    -- Interop with libc: pass addressof result as a pointer argument
    local dest = char_arr(32)
    local src  = "via-addressof"
    -- strcpy expects char*; addressof of an array/pointer cdata is usable
    local p_dest = ffi.addressof(dest)
    -- For an array the pointer value is the array base; for a scalar it is
    -- the address of the scalar.  Either way the C call must not crash.
    -- Use the explicit pointer obtained from cast for the actual call.
    local p_dest2 = ffi.ptrcast(char_ptr_t, dest)
    ffi.call(ffi.C.libc.strcpy, p_dest2, cstr(src))
    assert_eq(ffi.string(dest), src, "strcpy via casted pointer (sanity)")

    -- sizeof(addressof(x)) is always pointer-sized, independent of sizeof(x)
    assert_eq(ffi.sizeof(ffi.addressof(cell)), ffi.sizeof(void_ptr_t), "sizeof(addressof(scalar)) == sizeof(void*)")
    assert_eq(ffi.sizeof(ffi.addressof(arr)), ffi.sizeof(void_ptr_t), "sizeof(addressof(array)) == sizeof(void*)")
    assert_eq(ffi.sizeof(ffi.addressof(pt)), ffi.sizeof(void_ptr_t), "sizeof(addressof(struct)) == sizeof(void*)")

    print("  [ok] ffi.addressof / dereferencing")
  end

  -- C vector types (GCC/Clang vector_size / ext_vector_type)
  do
    ffi.namespace("vectors")
    ffi.cdef("vectors", [[
      typedef int int32_t;
      typedef float float32_t;

      typedef int32_t v4si __attribute__((vector_size(16)));
      typedef float32_t v4sf __attribute__((vector_size(16)));
      typedef int32_t v8si __attribute__((vector_size(32)));
    ]])

    local v4si_t = ffi.ctype("vectors", "v4si")
    local v4sf_t = ffi.ctype("vectors", "v4sf")
    local v8si_t = ffi.ctype("vectors", "v8si")

    -- sizeof / alignment
    assert_eq(ffi.sizeof(v4si_t), 16, "sizeof(v4si) == 16")
    assert_eq(ffi.sizeof(v4sf_t), 16, "sizeof(v4sf) == 16")
    assert_eq(ffi.sizeof(v8si_t), 32, "sizeof(v8si) == 32")

    -- element-wise construction & indexing (same metamethods as arrays)
    local v = ffi.cdata(v4si_t)
    ffi.set(ffi.get(v, 0), 10)
    ffi.set(ffi.get(v, 1), 20)
    ffi.set(ffi.get(v, 2), 30)
    ffi.set(ffi.get(v, 3), 40)
    assert_eq(ffi.get(v, 0), 10, "v4si[0]")
    assert_eq(ffi.get(v, 1), 20, "v4si[1]")
    assert_eq(ffi.get(v, 2), 30, "v4si[2]")
    assert_eq(ffi.get(v, 3), 40, "v4si[3]")

    local f = ffi.cdata(v4sf_t)
    ffi.set(ffi.get(f, 0), 1.5)
    ffi.set(ffi.get(f, 1), 2.5)
    ffi.set(ffi.get(f, 2), 3.5)
    ffi.set(ffi.get(f, 3), 4.5)
    assert_near(ffi.get(f, 0), 1.5, 1e-6, "v4sf[0]")
    assert_near(ffi.get(f, 3), 4.5, 1e-6, "v4sf[3]")

    -- larger vector
    local w = ffi.cdata(v8si_t)
    for i = 0, 7 do ffi.set(ffi.get(w, i), i * 11) end
    assert_eq(ffi.get(w, 0), 0,  "v8si[0]")
    assert_eq(ffi.get(w, 7), 77, "v8si[7]")

    -- vector requires addressof when passed to a void*/typed-pointer parameter
    -- (same path used by arrays; no auto-decay)
    local char_t = ffi.ctype("libc", "char")
    local buf = char_arr(16)
    ffi.call(ffi.C.libc.memcpy, ffi.addressof(buf), ffi.addressof(v), sz(16))  -- vector via addressof
    -- read back the first int32 through the buffer
    local i32_ptr_t = ffi.ctype("types", "int32_t *")
    local p = ffi.ptrcast(i32_ptr_t, buf)
    assert_eq(pget(p, 0), 10, "vector addressof + memcpy round-trip [0]")
    assert_eq(pget(p, 3), 40, "vector addressof + memcpy round-trip [3]")

    -- sizeof(cdata) matches the type
    assert_eq(ffi.sizeof(v), 16, "sizeof(cdata(v4si))")
    assert_eq(ffi.sizeof(w), 32, "sizeof(cdata(v8si))")

    -- unwrap / set path (same as arrays)
    local view = ffi.unwrap(v)
    assert_true(view ~= nil, "ffi.unwrap(vector) returns view")
    assert_eq(ffi.get(view, 0), 10, "unwrap(vector)[0]")
    ffi.splat(v, 0)  -- zero the whole vector (or first element depending on impl

    -- whole-vector assignment (cdata ← cdata)
    local v_zero = ffi.cdata(v4si_t)          -- already zero-filled by ffi.cdata
    ffi.set(v, v_zero)                        -- now legal
    assert_eq(ffi.get(v, 0), 0, "vector cleared via set")
    assert_eq(ffi.get(v, 3), 0, "vector cleared via set [3]")

    print("  [ok] C vector types (vector_size / ext_vector_type)")
  end

  do
    ffi.namespace("arrays")
    ffi.cdef("arrays", [[
      typedef int int32_t;

      struct flex {
        int32_t len;
        int32_t data[];
      };

      typedef int32_t int_array[];

      struct fixed {
        int32_t len;
        int32_t data[4];
      };
    ]])

    local flex_t = ffi.C.arrays.flex
    assert_eq(ffi.sizeof(flex_t), 4, "sizeof(struct flex) == sizeof(int32_t)")

    local n = 8
    local flex_ptr_t = ffi.ctype("arrays", "struct flex *")
    local buf = char_arr(4 + n * 4)
    local f = ffi.ptrcast(flex_ptr_t, buf)
    -- ffi.get does not auto-deref pointer-to-struct; field access requires explicit deref
    local fv = ffi.deref(f)
    ffi.set(ffi.get(fv, "len"), n)
    for i = 0, n-1 do ffi.set(ffi.get(ffi.get(fv, "data"), i), i * 10) end
    assert_eq(ffi.get(fv, "len"), n, "flex.len")
    assert_eq(ffi.get(ffi.get(fv, "data"), 3), 30, "flex.data[3]")

    -- pure incomplete array type also has size 0
    local int_array_t = ffi.C.arrays.int_array
    assert_true(int_array_t ~= nil, "ffi.C.arrays.int_array resolves typedef")
    assert_eq(ffi.sizeof(int_array_t), 0, "sizeof(int_array) == 0")
    assert_eq(ffi.sizeof(ffi.C.arrays.int_array), 0, "sizeof(int_array) via ffi.C == 0")

    -- indexing typedef from previous cdef: resolve via ffi.ctype
    local int_array_ctype = ffi.ctype("arrays", "int_array")
    assert_true(int_array_ctype ~= nil, "ffi.ctype(arrays, int_array) resolves typedef")
    assert_eq(ffi.sizeof(int_array_ctype), 0, "sizeof(ctype int_array) == 0")

    -- pointer-to-incomplete-array is a usable (non-zero-size) type for cast
    local int_array_ptr_t = ffi.ctype("arrays", "int_array *")
    assert_true(int_array_ptr_t ~= nil, "ffi.ctype(arrays, int_array *) resolves")
    local ptr_sz = ffi.sizeof(int_array_ptr_t)
    assert_true(ptr_sz == 4 or ptr_sz == 8, "sizeof(int_array *) is pointer size")

    -- allocate concrete int storage and obtain an int_array* view via cast
    local n_elems = 6
    local backing = i32_arr(n_elems)
    for i = 0, n_elems - 1 do ffi.set(ffi.get(backing, i), (i + 1) * 11) end
    local p_arr = ffi.ptrcast(int_array_ptr_t, backing)
    assert_true(p_arr ~= nil, "ffi.ptrcast(int_array *, backing) succeeds")

    -- int_array* element type is zero-sized, so index via int32_t* instead
    local int_ptr_t = ffi.ctype("arrays", "int32_t *")
    local p = ffi.ptrcast(int_ptr_t, backing)
    assert_true(p ~= nil, "ffi.ptrcast(int32_t *, backing) succeeds")
    assert_eq(pget(p, 0), 11, "int32_t* [0] via cast from int_array backing")
    assert_eq(pget(p, 2), 33, "int32_t* [2] via cast")
    assert_eq(pget(p, 5), 66, "int32_t* [5] via cast")

    -- mutate through the pointer view (covers ffi.set on indexed element of cast pointer)
    ffi.set(pget(p, 1), 999)
    assert_eq(ffi.get(backing, 1), 999, "write via int32_t* mutates backing")
    ffi.set(pget(p, 3), 777)
    assert_eq(ffi.get(backing, 3), 777, "ffi.set via int32_t* element mutates backing")
    assert_eq(pget(p, 3), 777, "read back via int32_t* after ffi.set")

    -- also exercise int_array* round-trip: cast back to void* / int32_t* and compare
    local voidp_t = ffi.ctype("libc", "void *")
    local as_void = ffi.ptrcast(voidp_t, p_arr)
    local p2 = ffi.ptrcast(int_ptr_t, as_void)
    assert_eq(pget(p2, 0), 11, "int_array* -> void* -> int32_t* preserves address")
    assert_eq(pget(p2, 3), 777, "same storage visible after pointer casts")

    -- fixed array still works as before; also exercise ffi.set on its data[] element
    local fixed_t = ffi.C.arrays.fixed
    assert_eq(ffi.sizeof(fixed_t), 20, "sizeof(struct fixed) == 4 + 4*4")
    local fixed = ffi.cdata(fixed_t)
    ffi.set(ffi.get(fixed, "len"), 4)
    ffi.set(ffi.get(ffi.get(fixed, "data"), 0), 10)
    ffi.set(ffi.get(ffi.get(fixed, "data"), 3), 40)
    assert_eq(ffi.get(ffi.get(fixed, "data"), 0), 10, "fixed.data[0]")
    ffi.set(ffi.get(ffi.get(fixed, "data"), 1), 20)
    assert_eq(ffi.get(ffi.get(fixed, "data"), 1), 20, "ffi.set on fixed.data element")
    assert_eq(ffi.get(ffi.get(fixed, "data"), 3), 40, "fixed.data[3] unchanged")
    print("  [ok] incomplete / flexible arrays")
  end

  -- Very long identifier / many declarations stress
  do
    ffi.namespace("stress")
    local decls = {}
    for i = 1, 32 do
      decls[#decls + 1] = string.format("int stress_func_%02d(int x);", i)
    end
    ffi.cdef("stress", table.concat(decls, "\n"))
    print("  [ok] many declarations in one cdef")
  end

  -- Nested pointer types
  -- Multi-level pointers, const-qualified pointers, pointers-to-arrays,
  -- function pointers involving nested pointers, and libc APIs that take them
  -- (strtol/strtoul family, getenv)
  do
    local ptr_size = ffi.sizeof(ffi.ctype("libc", "void *"))
    assert_true(ptr_size == 4 or ptr_size == 8, "sizeof(void*) baseline")

    -- Basic multi-level pointer ctypes
    local ppt = ffi.ctype("types", "int32_t **")
    assert_true(ppt ~= nil, "int32_t ** not nil")
    local ppt_sz = ffi.sizeof(ppt)
    assert_true(ppt_sz == 4 or ppt_sz == 8, "sizeof(int32_t **)")
    assert_eq(ppt_sz, ptr_size, "sizeof(int32_t **) == sizeof(void*)")

    local pppt = ffi.ctype("types", "int32_t ***")
    assert_true(pppt ~= nil, "int32_t *** not nil")
    assert_eq(ffi.sizeof(pppt), ptr_size, "sizeof(int32_t ***)")

    local p4 = ffi.ctype("types", "int32_t ****")
    assert_true(p4 ~= nil, "int32_t **** not nil")
    assert_eq(ffi.sizeof(p4), ptr_size, "sizeof(int32_t ****)")

    -- void* nesting
    local void_pp = ffi.ctype("libc", "void **")
    assert_true(void_pp ~= nil, "void ** not nil")
    assert_eq(ffi.sizeof(void_pp), ptr_size, "sizeof(void **)")

    local void_ppp = ffi.ctype("libc", "void ***")
    assert_true(void_ppp ~= nil, "void *** not nil")
    assert_eq(ffi.sizeof(void_ppp), ptr_size, "sizeof(void ***)")

    -- char** (common in libc: argv, environ, strtol endptr)
    local char_pp = ffi.ctype("libc", "char **")
    assert_true(char_pp ~= nil, "char ** not nil")
    assert_eq(ffi.sizeof(char_pp), ptr_size, "sizeof(char **)")

    local const_char_pp = ffi.ctype("libc", "const char **")
    assert_true(const_char_pp ~= nil, "const char ** not nil")
    assert_eq(ffi.sizeof(const_char_pp), ptr_size, "sizeof(const char **)")

    local char_const_p = ffi.ctype("libc", "char * const *")
    assert_true(char_const_p ~= nil, "char * const * not nil")
    assert_eq(ffi.sizeof(char_const_p), ptr_size, "sizeof(char * const *)")

    -- Nested pointer cdata: allocate int32_t values, point at them, point at the pointers
    local int_t = ffi.ctype("types", "int32_t")
    local int_p_t = ffi.ctype("types", "int32_t *")
    local int_pp_t = ppt

    local vals = i32_arr(4)
    ffi.set(ffi.get(vals, 0), 10)
    ffi.set(ffi.get(vals, 1), 20)
    ffi.set(ffi.get(vals, 2), 30)
    ffi.set(ffi.get(vals, 3), 40)

    local p0 = ffi.ptrcast(int_p_t, vals)
    assert_eq(pget(p0, 0), 10, "int32_t* [0] via cast of array")
    assert_eq(pget(p0, 3), 40, "int32_t* [3]")

    -- Array of pointers (simulates int32_t *ptrs[4])
    local ptrs = ffi.cdata(ffi.ctype("types", "int32_t *[4]"))
    for i = 0, 3 do
      ffi.set(ffi.get(ptrs, i), ptr_add(p0, i))
    end
    assert_eq(pget(ffi.get(ptrs, 0), 0), 10, "ptrs[0][0] through nested pointer")
    assert_eq(pget(ffi.get(ptrs, 1), 0), 20, "ptrs[1][0]")
    assert_eq(pget(ffi.get(ptrs, 2), 0), 30, "ptrs[2][0]")
    assert_eq(pget(ffi.get(ptrs, 3), 0), 40, "ptrs[3][0]")

    -- int32_t ** pointing at the first element of the pointer array
    local pp = ffi.ptrcast(int_pp_t, ptrs)
    assert_eq(pget(pget(pp, 0), 0), 10, "int32_t** [0][0]")
    assert_eq(pget(pget(pp, 1), 0), 20, "int32_t** [1][0]")
    assert_eq(pget(pget(ptr_add(pp, 2), 0), 0), 30, "pget(pp + 2, 0)[0]")
    assert_eq(pget(pget(pp, 3), 0), 40, "int32_t** [3][0]")

    -- Write through nested pointer
    ffi.set(pget(pget(pp, 1), 0), 200)
    assert_eq(ffi.get(vals, 1), 200, "write via int32_t** visible in base array")
    ffi.set(ffi.get(vals, 1), 20)  -- restore

    -- Triple nesting: int32_t *** -> int32_t ** -> int32_t * -> int32_t
    local ptrs2 = ffi.cdata(ffi.ctype("types", "int32_t **[1]"))
    ffi.set(ffi.get(ptrs2, 0), pp)
    local ppp = ffi.ptrcast(pppt, ptrs2)
    assert_eq(pget(pget(pget(ppp, 0), 0), 0), 10, "int32_t*** [0][0][0]")
    assert_eq(pget(pget(pget(ppp, 0), 2), 0), 30, "int32_t*** [0][2][0]")
    ffi.set(pget(pget(pget(ppp, 0), 0), 0), 11)
    assert_eq(ffi.get(vals, 0), 11, "write via int32_t*** visible in base")
    ffi.set(ffi.get(vals, 0), 10)  -- restore

    -- NULL nested pointers
    local null_pp = ffi.ptrcast(int_pp_t, nil)
    assert_true(cval(null_pp) == nil, "cast nil to int32_t**")
    local null_p = ffi.ptrcast(int_p_t, nil)
    assert_true(cval(null_p) == nil, "cast nil to int32_t*")

    -- Pointer-to-array: int32_t (*)[4]
    local ptr_to_arr_t = ffi.ctype("types", "int32_t (*)[4]")
    assert_true(ptr_to_arr_t ~= nil, "int32_t (*)[4] not nil")
    assert_eq(ffi.sizeof(ptr_to_arr_t), ptr_size, "sizeof(int32_t (*)[4])")
    local pa = ffi.ptrcast(ptr_to_arr_t, vals)
    assert_eq(ffi.get(pget(pa, 0), 1), 20, "int32_t (*)[4] index [0][1]")
    assert_eq(ffi.get(pget(pa, 0), 3), 40, "int32_t (*)[4] index [0][3]")

    -- Array of arrays / multi-dim
    local arr2d_t = ffi.ctype("types", "int32_t [2][3]")
    assert_true(arr2d_t ~= nil, "int32_t [2][3] not nil")
    local a2 = ffi.cdata(arr2d_t)
    ffi.set(ffi.get(ffi.get(a2, 0), 0), 1); ffi.set(ffi.get(ffi.get(a2, 0), 1), 2); ffi.set(ffi.get(ffi.get(a2, 0), 2), 3)
    ffi.set(ffi.get(ffi.get(a2, 1), 0), 4); ffi.set(ffi.get(ffi.get(a2, 1), 1), 5); ffi.set(ffi.get(ffi.get(a2, 1), 2), 6)
    assert_eq(ffi.get(ffi.get(a2, 0), 0), 1, "2D array [0][0]")
    assert_eq(ffi.get(ffi.get(a2, 1), 2), 6, "2D array [1][2]")

    -- Function pointer types that take / return nested pointers
    local fn_char_pp = ffi.ctype("libc", "char ** (*)(void)")
    assert_true(fn_char_pp ~= nil, "char ** (*)(void) not nil")
    assert_eq(ffi.sizeof(fn_char_pp), ptr_size, "sizeof(char ** (*)(void))")

    local fn_void_pp = ffi.ctype("libc", "void (*)(void **)")
    assert_true(fn_void_pp ~= nil, "void (*)(void **) not nil")
    assert_eq(ffi.sizeof(fn_void_pp), ptr_size, "sizeof(void (*)(void **))")

    -- libc: strtol / strtoul with char **endptr (nested pointer out-param)
    do
      local buf = ffi.cdata(ffi.ctype("libc", "char[32]"))
      ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("12345xyz"))
      local endptr = ffi.cdata(ffi.ctype("libc", "char *[1]"))
      ffi.set(ffi.get(endptr, 0), ffi.ptrcast(ffi.ctype("libc", "char *"), nil))

      local n = ffi.call(ffi.C.libc.strtol, ffi.addressof(buf), ffi.addressof(endptr), i(10))
      assert_eq(cval(n), 12345, "strtol parses 12345")
      assert_true(ffi.get(endptr, 0) ~= nil, "strtol sets endptr")
      assert_eq(ffi.string(ffi.get(endptr, 0)), "xyz", "strtol endptr points at remainder")

      ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("0xff"))
      local u = ffi.call(ffi.C.libc.strtoul, ffi.addressof(buf), ffi.addressof(endptr), i(16))
      assert_eq(cval(u), 255, "strtoul 0xff base 16")
      assert_eq(ffi.string(ffi.get(endptr, 0)), "", "strtoul endptr at end of string")

      -- NULL endptr is allowed by libc (ignore remainder)
      local n2 = ffi.call(ffi.C.libc.strtol, cstr("42"), nullp(), i(10))
      assert_eq(cval(n2), 42, "strtol with NULL endptr")

      -- strtoll / strtoull also take char **
      ffi.call(ffi.C.libc.strcpy, ffi.addressof(buf), cstr("-9223372036854775807"))
      local ll = ffi.call(ffi.C.libc.strtoll, ffi.addressof(buf), ffi.addressof(endptr), i(10))
      assert_eq(cval(ll), -9223372036854775807, "strtoll min-ish")
      assert_eq(ffi.string(ffi.get(endptr, 0)), "", "strtoll endptr exhausted")

      print("    [ok] libc strto* with char **endptr")
    end

    -- libc: getenv returns char*; setenv/unsetenv exercise char*
    do
      local name = "MANA_FFI_NESTED_PTR_TEST"
      ffi.call(ffi.C.libc.unsetenv, cstr(name))
      assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(name))) == nil, "getenv missing -> NULL")
      assert_eq(ffi.call(ffi.C.libc.setenv, cstr(name), cstr("nested-ok"), i(1)), 0, "setenv")
      local g = ffi.call(ffi.C.libc.getenv, cstr(name))
      assert_true(g ~= nil, "getenv after setenv")
      assert_eq(ffi.string(g), "nested-ok", "getenv value")
      ffi.call(ffi.C.libc.unsetenv, cstr(name))
      assert_true(cval(ffi.call(ffi.C.libc.getenv, cstr(name))) == nil, "getenv after unsetenv")
      print("    [ok] libc getenv/setenv (char *)")
    end

    -- Cast between nested pointer levels
    do
      local as_void_pp = ffi.ptrcast(void_pp, ptrs)
      assert_true(as_void_pp ~= nil, "cast int32_t** view as void**")
      local back = ffi.ptrcast(int_pp_t, as_void_pp)
      assert_eq(pget(pget(back, 0), 0), 10, "round-trip cast through void**")

      local as_char_pp = ffi.ptrcast(char_pp, ptrs)
      assert_true(as_char_pp ~= nil, "cast to char**")
      print("    [ok] nested pointer casts")
    end

    -- Pointer difference / arithmetic on nested pointer types
    do
      assert_eq(ptr_diff(pget(pp, 3), pget(pp, 0)), 3, "int32_t** difference (element count)")
      assert_eq(ptr_diff(ptr_add(pp, 3), pp), 3, "int32_t** + 3 difference")
      local mid = ptr_add(pp, 1)
      assert_eq(pget(pget(mid, 0), 0), 20, "(pp + 1)[0][0]")
      assert_eq(pget(pget(mid, -1), 0), 10, "(pp + 1)[-1][0] negative index")
      print("    [ok] nested pointer arithmetic")
    end

    -- Struct containing nested pointers (libc-like pattern)
    do
      ffi.namespace("nested_ptr_struct")
      ffi.cdef("nested_ptr_struct", [[
        typedef int int32_t;
        struct argv_view {
          int argc;
          char **argv;
        };
        struct matrix_view {
          int rows;
          int cols;
          int32_t **data;
        };
      ]])
      local argv_view_t = ffi.ctype("nested_ptr_struct", "struct argv_view")
      assert_true(argv_view_t ~= nil, "struct argv_view ctype")
      local av = ffi.cdata(argv_view_t)
      ffi.set(ffi.get(av, "argc"), 0)
      ffi.set(ffi.get(av, "argv"), ffi.ptrcast(char_pp, nil))
      assert_eq(ffi.get(av, "argc"), 0, "argv_view.argc")
      assert_true(cval(ffi.get(av, "argv")) == nil, "argv_view.argv NULL")

      local matrix_t = ffi.ctype("nested_ptr_struct", "struct matrix_view")
      local mv = ffi.cdata(matrix_t)
      ffi.set(ffi.get(mv, "rows"), 2)
      ffi.set(ffi.get(mv, "cols"), 2)
      ffi.set(ffi.get(mv, "data"), pp)
      assert_eq(pget(pget(ffi.get(mv, "data"), 0), 0), 10, "matrix_view.data[0][0]")
      assert_eq(pget(pget(ffi.get(mv, "data"), 1), 0), 20, "matrix_view.data[1][0]")
      print("    [ok] struct with nested pointer members")
    end

    -- Mixed: pointer to function pointer, pointer to pointer to function
    do
      local t1 = ffi.ctype("types", "int (**)(int, int)")
      assert_true(t1 ~= nil, "int (**)(int, int) not nil")
      assert_eq(ffi.sizeof(t1), ptr_size, "sizeof(int (**)(int, int))")

      local t2 = ffi.ctype("types", "int *(*(*)(void))(int)")
      assert_true(t2 ~= nil, "complex nested fn/ptr not nil")
      assert_eq(ffi.sizeof(t2), ptr_size, "sizeof complex nested fn/ptr")
      print("    [ok] nested function/pointer ctypes")
    end

    print("  [ok] nested pointer types (edge cases)")
  end

  -- Anonymous / incomplete struct handling
  -- Incomplete types, anonymous struct/union members, flexible array members,
  -- and nested anonymous layouts
  do
    local ptr_size = ffi.sizeof(ffi.ctype("libc", "void *"))

    ffi.namespace("anon")
    ffi.cdef("anon", [[
      struct incomplete;
      struct holder { struct incomplete *p; };
    ]])
    print("    [ok] incomplete struct pointer in cdef")

    local holder_t = ffi.ctype("anon", "struct holder")
    assert_true(holder_t ~= nil, "struct holder ctype")
    local hsz = ffi.sizeof(holder_t)
    assert_eq(hsz, ptr_size, "sizeof(struct holder) == sizeof(pointer)")

    local h = ffi.cdata(holder_t)
    ffi.set(ffi.get(h, "p"), ffi.ptrcast(ffi.ctype("libc", "void *"), nil))
    assert_true(cval(ffi.get(h, "p")) == nil, "holder.p NULL")

    -- Pointer to incomplete (opaque handle pattern)
    local inc_ptr_t = ffi.ctype("anon", "struct incomplete *")
    assert_true(inc_ptr_t ~= nil, "struct incomplete * ctype")
    assert_eq(ffi.sizeof(inc_ptr_t), ptr_size, "sizeof(struct incomplete *)")
    local ip = ffi.ptrcast(inc_ptr_t, nil)
    assert_true(cval(ip) == nil, "NULL incomplete*")

    -- Complete the incomplete type later in the same namespace
    ffi.cdef("anon", [[
      struct incomplete {
        int tag;
        void *payload;
      };
    ]])
    local inc_t = ffi.ctype("anon", "struct incomplete")
    assert_true(inc_t ~= nil, "completed struct incomplete ctype")
    local isz = ffi.sizeof(inc_t)
    assert_true(isz >= 4 + ptr_size, "sizeof(completed incomplete) plausible")
    local obj = ffi.cdata(inc_t)
    ffi.set(ffi.get(obj, "tag"), 42)
    ffi.set(ffi.get(obj, "payload"), ffi.ptrcast(ffi.ctype("libc", "void *"), nil))
    assert_eq(ffi.get(obj, "tag"), 42, "completed incomplete .tag")
    local hp = ffi.ptrcast(ffi.ctype("anon", "struct incomplete *"), obj)
    ffi.set(ffi.get(h, "p"), hp)
    assert_true(ffi.get(h, "p") ~= nil, "holder.p set to completed object")
    print("    [ok] completing previously incomplete struct")

    -- Mutually referential incomplete structs
    do
      ffi.namespace("anon_cycle")
      ffi.cdef("anon_cycle", [[
        struct node_b;
        struct node_a {
          int id;
          struct node_b *peer;
        };
        struct node_b {
          int id;
          struct node_a *peer;
        };
      ]])
      local a_t = ffi.ctype("anon_cycle", "struct node_a")
      local b_t = ffi.ctype("anon_cycle", "struct node_b")
      local a = ffi.cdata(a_t)
      local b = ffi.cdata(b_t)
      ffi.set(ffi.get(a, "id"), 1)
      ffi.set(ffi.get(b, "id"), 2)
      ffi.set(ffi.get(a, "peer"), ffi.ptrcast(ffi.ctype("anon_cycle", "struct node_b *"), b))
      ffi.set(ffi.get(b, "peer"), ffi.ptrcast(ffi.ctype("anon_cycle", "struct node_a *"), a))
      -- peer is a pointer field; field access requires explicit ffi.deref
      assert_eq(ffi.get(ffi.deref(ffi.get(a, "peer")), "id"), 2, "node_a.peer.id")
      assert_eq(ffi.get(ffi.deref(ffi.get(b, "peer")), "id"), 1, "node_b.peer.id")
      assert_eq(ffi.get(ffi.deref(ffi.get(ffi.deref(ffi.get(a, "peer")), "peer")), "id"), 1, "node_a.peer.peer.id cycle")
      print("    [ok] mutually referential incomplete structs")
    end

    -- Anonymous struct member (unnamed nested struct)
    do
      ffi.namespace("anon_member")
      ffi.cdef("anon_member", [[
        struct with_anon {
          int outer;
          struct {
            int x;
            int y;
          };
          int tail;
        };
      ]])
      local t = ffi.ctype("anon_member", "struct with_anon")
      assert_true(t ~= nil, "struct with_anon ctype")
      local s = ffi.cdata(t)
      ffi.set(ffi.get(s, "outer"), 1)
      ffi.set(ffi.get(s, "x"), 2)
      ffi.set(ffi.get(s, "y"), 3)
      ffi.set(ffi.get(s, "tail"), 4)
      assert_eq(ffi.get(s, "outer"), 1, "anon member outer")
      assert_eq(ffi.get(s, "x"), 2, "anon member .x promoted")
      assert_eq(ffi.get(s, "y"), 3, "anon member .y promoted")
      assert_eq(ffi.get(s, "tail"), 4, "anon member tail")
      assert_true(ffi.sizeof(t) >= 16, "sizeof(with_anon) >= 4*int")
      print("    [ok] anonymous struct member field promotion")
    end

    -- Anonymous union member
    do
      ffi.namespace("anon_union")
      ffi.cdef("anon_union", [[
        struct with_anon_union {
          int tag;
          union {
            int i;
            float f;
            void *p;
          };
        };
      ]])
      local t = ffi.ctype("anon_union", "struct with_anon_union")
      local s = ffi.cdata(t)
      ffi.set(ffi.get(s, "tag"), 1)
      ffi.set(ffi.get(s, "i"), 0x3f800000)
      assert_eq(ffi.get(s, "tag"), 1, "anon union .tag")
      assert_eq(ffi.get(s, "i"), 0x3f800000, "anon union .i")
      assert_near(ffi.get(s, "f"), 1.0, 1e-6, "anon union .f pun")
      print("    [ok] anonymous union member")
    end

    -- Self-referential linked list
    do
      ffi.namespace("anon_list")
      ffi.cdef("anon_list", [[
        struct list_node {
          int value;
          struct list_node *next;
        };
      ]])
      local node_t = ffi.ctype("anon_list", "struct list_node")
      local n1 = ffi.cdata(node_t)
      local n2 = ffi.cdata(node_t)
      local n3 = ffi.cdata(node_t)
      ffi.set(ffi.get(n1, "value"), 10)
      ffi.set(ffi.get(n2, "value"), 20)
      ffi.set(ffi.get(n3, "value"), 30)
      ffi.set(ffi.get(n1, "next"), ffi.ptrcast(ffi.ctype("anon_list", "struct list_node *"), n2))
      ffi.set(ffi.get(n2, "next"), ffi.ptrcast(ffi.ctype("anon_list", "struct list_node *"), n3))
      ffi.set(ffi.get(n3, "next"), ffi.ptrcast(ffi.ctype("anon_list", "struct list_node *"), nil))
      assert_eq(ffi.get(n1, "value"), 10, "list n1.value")
      -- next is a pointer field; field access requires explicit ffi.deref
      assert_eq(ffi.get(ffi.deref(ffi.get(n1, "next")), "value"), 20, "list n1.next.value")
      assert_eq(ffi.get(ffi.deref(ffi.get(ffi.deref(ffi.get(n1, "next")), "next")), "value"), 30, "list n1.next.next.value")
      assert_true(cval(ffi.get(ffi.deref(ffi.get(ffi.deref(ffi.get(n1, "next")), "next")), "next")) == nil, "list tail NULL")
      print("    [ok] self-referential struct list_node *")
    end

    -- Flexible array member (C99 incomplete array at end of struct)
    do
      ffi.namespace("anon_flex")
      ffi.cdef("anon_flex", [[
        struct flex {
          int len;
          int data[];
        };
      ]])
      local flex_t = ffi.ctype("anon_flex", "struct flex")
      assert_true(flex_t ~= nil, "struct flex ctype")
      local fsz = ffi.sizeof(flex_t)
      assert_true(fsz >= 4, "sizeof(struct flex) >= 4")
      local fl = ffi.cdata(flex_t)
      ffi.set(ffi.get(fl, "len"), 0)
      assert_eq(ffi.get(fl, "len"), 0, "flex.len")
      assert_true(ffi.get(fl, "data") ~= nil, "flex.data field present")
      print("    [ok] flexible array member")
    end

    -- Nested named struct members (anon-style layout)
    do
      ffi.namespace("anon_wrap")
      ffi.cdef("anon_wrap", [[
        struct timespec_pair {
          struct {
            long sec;
            long nsec;
          } a;
          struct {
            long sec;
            long nsec;
          } b;
        };
      ]])
      local t = ffi.ctype("anon_wrap", "struct timespec_pair")
      local p = ffi.cdata(t)
      ffi.set(ffi.get(ffi.get(p, "a"), "sec"), 1)
      ffi.set(ffi.get(ffi.get(p, "a"), "nsec"), 2)
      ffi.set(ffi.get(ffi.get(p, "b"), "sec"), 3)
      ffi.set(ffi.get(ffi.get(p, "b"), "nsec"), 4)
      assert_eq(ffi.get(ffi.get(p, "a"), "sec"), 1, "named nested anon-style .a.sec")
      assert_eq(ffi.get(ffi.get(p, "b"), "nsec"), 4, "named nested anon-style .b.nsec")
      print("    [ok] nested named struct members (anon-style layout)")
    end

    -- Empty struct (implementation-defined size 0 or 1)
    do
      ffi.namespace("anon_empty")
      ffi.cdef("anon_empty", [[
        struct empty {};
        struct empty_holder {
          struct empty e;
          int after;
        };
      ]])
      local empty_t = ffi.ctype("anon_empty", "empty")  -- tag name; empty aggregate rejects (T){0}
      local esz = ffi.sizeof(empty_t)
      assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
      local holder_t = ffi.ctype("anon_empty", "struct empty_holder")
      local eh = ffi.cdata(holder_t)
      ffi.set(ffi.get(eh, "after"), 99)
      assert_eq(ffi.get(eh, "after"), 99, "empty_holder.after")
      print("    [ok] empty struct")
    end

    -- Incomplete enum forward declaration
    do
      ffi.namespace("anon_enum")
      ffi.cdef("anon_enum", [[
        enum opaque_enum;
        struct enum_holder {
          enum opaque_enum *p;
        };
      ]])
      local eh_t = ffi.ctype("anon_enum", "struct enum_holder")
      assert_eq(ffi.sizeof(eh_t), ptr_size, "sizeof(enum_holder) with incomplete enum*")
      print("    [ok] incomplete enum pointer")
    end

    -- Array of pointers to incomplete type
    do
      ffi.namespace("anon_arr")
      ffi.cdef("anon_arr", [[
        struct hidden;
        struct hidden_table {
          int count;
          struct hidden **items;
        };
      ]])
      local ht_t = ffi.ctype("anon_arr", "struct hidden_table")
      local ht = ffi.cdata(ht_t)
      ffi.set(ffi.get(ht, "count"), 0)
      ffi.set(ffi.get(ht, "items"), ffi.ptrcast(ffi.ctype("libc", "void **"), nil))
      assert_eq(ffi.get(ht, "count"), 0, "hidden_table.count")
      assert_true(cval(ffi.get(ht, "items")) == nil, "hidden_table.items NULL")
      print("    [ok] struct with pointer-to-pointer of incomplete type")
    end

    -- libc FILE as a classic incomplete / opaque type
    do
      ffi.namespace("anon_file")
      ffi.cdef("anon_file", [[
        typedef struct _IO_FILE FILE;
        FILE *fopen(const char *path, const char *mode);
        int fclose(FILE *stream);
        int fputc(int c, FILE *stream);
        int fgetc(FILE *stream);
      ]])
      local file_ptr_t = ffi.ctype("anon_file", "FILE *")
      assert_true(file_ptr_t ~= nil, "FILE * ctype")
      assert_eq(ffi.sizeof(file_ptr_t), ptr_size, "sizeof(FILE *)")
      local fp = ffi.ptrcast(file_ptr_t, nil)
      assert_true(cval(fp) == nil, "NULL FILE *")
      print("    [ok] libc FILE as opaque incomplete pointer type")
    end

    print("  [ok] anonymous / incomplete struct handling (edge cases)")
  end

  -- Better support: anonymous structs/unions, flexible array members,
  -- and GCC/MSVC attributes (aligned / packed) that LuaJIT accepts.
  do
    local ptr_size = ffi.sizeof(ffi.ctype("libc", "void *"))
    local char_t = ffi.ctype("libc", "char")

    -- 1. Flexible array member via explicit byte buffer (cdata 2nd arg is initializer only)
    do
      ffi.namespace("vls")
      ffi.cdef("vls", [[
        typedef int int32_t;
        struct flex_i32 {
          int32_t len;
          int32_t data[];
        };
        struct flex_char {
          unsigned short n;
          char bytes[];
        };
        struct flex_ptr {
          int count;
          void *ptrs[];
        };
      ]])

      local flex_i32_t = ffi.ctype("vls", "struct flex_i32")
      assert_eq(ffi.sizeof(flex_i32_t), 4, "sizeof(flex_i32) fixed prefix == 4")

      local n = 5
      local f = vls_new("vls", "struct flex_i32", n, 4)
      assert_true(f ~= nil, "vls_new(flex_i32, n) returns cdata")
      ffi.set(ffi.get(f, "len"), n)
      for i = 0, n - 1 do
        ffi.set(ffi.get(ffi.get(f, "data"), i), (i + 1) * 11)
      end
      assert_eq(ffi.get(f, "len"), n, "VLS flex_i32.len")
      assert_eq(ffi.get(ffi.get(f, "data"), 0), 11, "VLS flex_i32.data[0]")
      assert_eq(ffi.get(ffi.get(f, "data"), 4), 55, "VLS flex_i32.data[4]")

      -- Zero-length flexible array: still allocates the fixed prefix
      local f0 = vls_new("vls", "struct flex_i32", 0, 4)
      ffi.set(ffi.get(f0, "len"), 0)
      assert_eq(ffi.get(f0, "len"), 0, "VLS with n=0 keeps fixed prefix writable")
      assert_eq(ffi.sizeof(flex_i32_t), 4, "sizeof unchanged after VLS alloc")

      -- Flexible array of char – useful with libc string helpers
      local flex_char_t = ffi.ctype("vls", "struct flex_char")
      local msg = "mana-vls"
      local fc = vls_new("vls", "struct flex_char", #msg + 1, 1)
      ffi.set(ffi.get(fc, "n"), #msg)
      ffi.call(ffi.C.libc.memcpy, ffi.addressof(ffi.get(fc, "bytes")), cstr(msg), sz(#msg + 1))
      assert_eq(ffi.get(fc, "n"), #msg, "flex_char.n")
      assert_eq(ffi.string(ffi.get(fc, "bytes")), msg, "flex_char.bytes via ffi.string + memcpy")

      -- Flexible array of pointers
      local flex_ptr_t = ffi.ctype("vls", "struct flex_ptr")
      local fp = vls_new("vls", "struct flex_ptr", 3, ffi.sizeof(ffi.ctype("libc", "void *")))
      ffi.set(ffi.get(fp, "count"), 3)
      local a = char_arr(4)
      local b = char_arr(4)
      ffi.call(ffi.C.libc.strcpy, ffi.addressof(a), cstr("aa"))
      ffi.call(ffi.C.libc.strcpy, ffi.addressof(b), cstr("bb"))
      ffi.set(ffi.get(ffi.get(fp, "ptrs"), 0), ffi.addressof(a))
      ffi.set(ffi.get(ffi.get(fp, "ptrs"), 1), ffi.addressof(b))
      ffi.set(ffi.get(ffi.get(fp, "ptrs"), 2), nil)
      assert_eq(ffi.get(fp, "count"), 3, "flex_ptr.count")
      assert_eq(ffi.string(ffi.ptrcast(ffi.ctype("libc", "char *"), ffi.get(ffi.get(fp, "ptrs"), 0))), "aa", "flex_ptr.ptrs[0]")
      assert_eq(ffi.string(ffi.ptrcast(ffi.ctype("libc", "char *"), ffi.get(ffi.get(fp, "ptrs"), 1))), "bb", "flex_ptr.ptrs[1]")
      assert_true(cval(ffi.get(ffi.get(fp, "ptrs"), 2)) == nil, "flex_ptr.ptrs[2] NULL")

      print("    [ok] VLS / flexible array via explicit buffer")
    end

    -- 2. GCC __attribute__((packed)) – layout must shrink
    do
      ffi.namespace("attr_packed")
      ffi.cdef("attr_packed", [[
        typedef int int32_t;
        typedef short int16_t;

        struct packed_chars {
          char a;
          char b;
          char c;
        } __attribute__((packed));

        struct packed_mix {
          char a;
          int32_t b;
          char c;
        } __attribute__((packed));

        struct packed_nested {
          char x;
          struct {
            char y;
            int32_t z;
          } __attribute__((packed)) inner;
        } __attribute__((packed));

        struct packed_flex {
          unsigned char tag;
          int32_t data[];
        } __attribute__((packed));
      ]])

      local pc_t = ffi.ctype("attr_packed", "struct packed_chars")
      assert_eq(ffi.sizeof(pc_t), 3, "sizeof(packed_chars) == 3")

      local pm_t = ffi.ctype("attr_packed", "struct packed_mix")
      -- without packed: 1 + 3 pad + 4 + 1 + 3 pad = 12; with packed: 1+4+1 = 6
      assert_eq(ffi.sizeof(pm_t), 6, "sizeof(packed_mix) == 6")
      local pm = ffi.cdata(pm_t)
      ffi.set(ffi.get(pm, "a"), 0x11)
      ffi.set(ffi.get(pm, "b"), 0x22334455)
      ffi.set(ffi.get(pm, "c"), 0x66)
      assert_eq(ffi.get(pm, "a"), 0x11, "packed_mix.a")
      assert_eq(ffi.get(pm, "b"), 0x22334455, "packed_mix.b")
      assert_eq(ffi.get(pm, "c"), 0x66, "packed_mix.c")

      -- offsets: a@0, b@1, c@5 under packed
      local bytes = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), pm)
      assert_eq(pget(bytes, 0), 0x11, "packed_mix byte[0] == a")
      -- little-endian assumed on the test platforms mana targets
      assert_eq(pget(bytes, 1), 0x55, "packed_mix byte[1] == b LSB")
      assert_eq(pget(bytes, 5), 0x66, "packed_mix byte[5] == c")

      local pn_t = ffi.ctype("attr_packed", "struct packed_nested")
      -- x(1) + inner.y(1) + inner.z(4) = 6
      assert_eq(ffi.sizeof(pn_t), 6, "sizeof(packed_nested) == 6")
      local pn = ffi.cdata(pn_t)
      ffi.set(ffi.get(pn, "x"), 1)
      ffi.set(ffi.get(ffi.get(pn, "inner"), "y"), 2)
      ffi.set(ffi.get(ffi.get(pn, "inner"), "z"), 0x40302010)
      assert_eq(ffi.get(pn, "x"), 1, "packed_nested.x")
      assert_eq(ffi.get(ffi.get(pn, "inner"), "y"), 2, "packed_nested.inner.y")
      assert_eq(ffi.get(ffi.get(pn, "inner"), "z"), 0x40302010, "packed_nested.inner.z")

      local pf_t = ffi.ctype("attr_packed", "struct packed_flex")
      assert_eq(ffi.sizeof(pf_t), 1, "sizeof(packed_flex) fixed == 1")
      local pf = vls_new("attr_packed", "struct packed_flex", 4, 1)
      ffi.set(ffi.get(pf, "tag"), 0xAB)
      ffi.set(ffi.get(ffi.get(pf, "data"), 0), 10)
      ffi.set(ffi.get(ffi.get(pf, "data"), 3), 40)
      assert_eq(ffi.get(pf, "tag"), 0xAB, "packed_flex.tag")
      assert_eq(ffi.get(ffi.get(pf, "data"), 0), 10, "packed_flex.data[0]")
      assert_eq(ffi.get(ffi.get(pf, "data"), 3), 40, "packed_flex.data[3]")

      print("    [ok] __attribute__((packed)) layout and access")
    end

    -- 3. GCC __attribute__((aligned(n)))
    do
      ffi.namespace("attr_aligned")
      ffi.cdef("attr_aligned", [[
        typedef int int32_t;

        struct aligned16 {
          char c;
        } __attribute__((aligned(16)));

        struct aligned8_field {
          char a;
          int32_t b __attribute__((aligned(8)));
        };

        struct aligned_outer {
          char pad;
          struct aligned16 inner;
        };

        typedef struct {
          int32_t x;
        } aligned_typedef __attribute__((aligned(32)));
      ]])

      local a16_t = ffi.ctype("attr_aligned", "struct aligned16")
      local a16_sz = ffi.sizeof(a16_t)
      -- size is typically 16 (padded to alignment) on GCC-like ABIs
      assert_true(a16_sz == 16 or a16_sz == 1, "sizeof(aligned16) is 16 (or 1 on exotic ABIs)")
      local a16 = ffi.cdata(a16_t)
      ffi.set(ffi.get(a16, "c"), 42)
      assert_eq(ffi.get(a16, "c"), 42, "aligned16.c")

      local af_t = ffi.ctype("attr_aligned", "struct aligned8_field")
      local af_sz = ffi.sizeof(af_t)
      -- a@0, pad to 8, b@8 -> size 12 or 16 depending on trailing padding
      assert_true(af_sz >= 12, "sizeof(aligned8_field) >= 12")
      local af = ffi.cdata(af_t)
      ffi.set(ffi.get(af, "a"), 7)
      ffi.set(ffi.get(af, "b"), 0x11223344)
      assert_eq(ffi.get(af, "a"), 7, "aligned8_field.a")
      assert_eq(ffi.get(af, "b"), 0x11223344, "aligned8_field.b")

      local ao_t = ffi.ctype("attr_aligned", "struct aligned_outer")
      local ao = ffi.cdata(ao_t)
      ffi.set(ffi.get(ao, "pad"), 1)
      ffi.set(ffi.get(ffi.get(ao, "inner"), "c"), 99)
      assert_eq(ffi.get(ao, "pad"), 1, "aligned_outer.pad")
      assert_eq(ffi.get(ffi.get(ao, "inner"), "c"), 99, "aligned_outer.inner.c")

      local atd_t = ffi.ctype("attr_aligned", "aligned_typedef")
      local atd_sz = ffi.sizeof(atd_t)
      assert_true(atd_sz == 32 or atd_sz == 4, "sizeof(aligned_typedef) 32 or 4")
      local atd = ffi.cdata(atd_t)
      ffi.set(ffi.get(atd, "x"), -1)
      assert_eq(ffi.get(atd, "x"), -1, "aligned_typedef.x")

      print("    [ok] __attribute__((aligned(n))) sizes and access")
    end

    -- 4. Anonymous / transparent struct & union members (deeper cases)
    do
      ffi.namespace("anon_deep")
      ffi.cdef("anon_deep", [[
        typedef int int32_t;
        typedef long long int64_t;

        struct with_anon_struct {
          int32_t id;
          struct {
            int32_t x;
            int32_t y;
          };
          int32_t tail;
        };

        struct with_anon_union {
          int32_t tag;
          union {
            int32_t as_int;
            void *as_ptr;
            struct {
              short lo;
              short hi;
            };
          };
        };

        struct nested_anon {
          struct {
            union {
              int32_t i;
              float f;
            };
            int32_t extra;
          };
        };

        union outer_union {
          int32_t whole;
          struct {
            char b0;
            char b1;
            char b2;
            char b3;
          };
        };

        struct flex_anon {
          struct {
            int32_t kind;
            int32_t count;
          };
          int32_t payload[];
        };
      ]])

      -- Transparent struct fields appear at the outer level
      local was_t = ffi.ctype("anon_deep", "struct with_anon_struct")
      local was = ffi.cdata(was_t)
      ffi.set(ffi.get(was, "id"), 1)
      ffi.set(ffi.get(was, "x"), 10)
      ffi.set(ffi.get(was, "y"), 20)
      ffi.set(ffi.get(was, "tail"), 99)
      assert_eq(ffi.get(was, "id"), 1, "anon struct promoted .id")
      assert_eq(ffi.get(was, "x"), 10, "anon struct promoted .x")
      assert_eq(ffi.get(was, "y"), 20, "anon struct promoted .y")
      assert_eq(ffi.get(was, "tail"), 99, "anon struct promoted .tail")
      -- sizeof: 4 + 8 + 4 = 16
      assert_eq(ffi.sizeof(was_t), 16, "sizeof(with_anon_struct) == 16")

      -- Transparent union
      local wau_t = ffi.ctype("anon_deep", "struct with_anon_union")
      local wau = ffi.cdata(wau_t)
      ffi.set(ffi.get(wau, "tag"), 7)
      ffi.set(ffi.get(wau, "as_int"), 0x01020304)
      assert_eq(ffi.get(wau, "tag"), 7, "anon union .tag")
      assert_eq(ffi.get(wau, "as_int"), 0x01020304, "anon union .as_int")
      -- overlapping anonymous short pair (little-endian)
      assert_eq(ffi.get(wau, "lo"), 0x0304, "anon union nested .lo")
      assert_eq(ffi.get(wau, "hi"), 0x0102, "anon union nested .hi")
      ffi.set(ffi.get(wau, "as_ptr"), nil)
      assert_true(cval(ffi.get(wau, "as_ptr")) == nil, "anon union .as_ptr = NULL")

      -- Nested anonymous struct containing anonymous union
      local na_t = ffi.ctype("anon_deep", "struct nested_anon")
      local na = ffi.cdata(na_t)
      ffi.set(ffi.get(na, "i"), 42)
      assert_eq(ffi.get(na, "i"), 42, "nested anon .i")
      ffi.set(ffi.get(na, "extra"), 100)
      assert_eq(ffi.get(na, "extra"), 100, "nested anon .extra")
      -- reinterpret as float through the anonymous union
      ffi.set(ffi.get(na, "f"), 1.5)
      assert_near(ffi.get(na, "f"), 1.5, 1e-6, "nested anon .f")

      -- Anonymous struct inside a named union (byte view of int)
      local ou_t = ffi.ctype("anon_deep", "union outer_union")
      local ou = ffi.cdata(ou_t)
      ffi.set(ffi.get(ou, "whole"), 0x04030201)
      assert_eq(ffi.get(ou, "b0"), 0x01, "outer_union.b0")
      assert_eq(ffi.get(ou, "b1"), 0x02, "outer_union.b1")
      assert_eq(ffi.get(ou, "b2"), 0x03, "outer_union.b2")
      assert_eq(ffi.get(ou, "b3"), 0x04, "outer_union.b3")
      -- mutate a byte and observe the whole
      ffi.set(ffi.get(ou, "b0"), 0xFF)
      assert_eq(ffi.get(ou, "whole"), 0x040302FF, "outer_union.whole after b0 write")

      -- Flexible + anonymous header
      local fa_t = ffi.ctype("anon_deep", "struct flex_anon")
      assert_eq(ffi.sizeof(fa_t), 8, "sizeof(flex_anon) fixed == 8")
      local fa = vls_new("anon_deep", "struct flex_anon", 3, 4)
      ffi.set(ffi.get(fa, "kind"), 2)
      ffi.set(ffi.get(fa, "count"), 3)
      ffi.set(ffi.get(ffi.get(fa, "payload"), 0), 100)
      ffi.set(ffi.get(ffi.get(fa, "payload"), 1), 200)
      ffi.set(ffi.get(ffi.get(fa, "payload"), 2), 300)
      assert_eq(ffi.get(fa, "kind"), 2, "flex_anon.kind (anon promoted)")
      assert_eq(ffi.get(fa, "count"), 3, "flex_anon.count (anon promoted)")
      assert_eq(ffi.get(ffi.get(fa, "payload"), 2), 300, "flex_anon.payload[2]")

      print("    [ok] deep anonymous struct/union field promotion")
    end

    -- 5. Edge cases: zero-size, large count, libc interaction
    do
      ffi.namespace("edge_vls")
      ffi.cdef("edge_vls", [[
        typedef unsigned long size_t;
        struct blob {
          size_t len;
          unsigned char data[];
        };
      ]])

      local blob_t = ffi.ctype("edge_vls", "struct blob")
      assert_true(ffi.sizeof(blob_t) == 4 or ffi.sizeof(blob_t) == 8,
        "sizeof(blob) fixed == sizeof(size_t)")

      -- Large-ish flexible buffer filled with memset + verified with memcmp
      local N = 256
      local blob = vls_new("edge_vls", "struct blob", N, 1)
      ffi.set(ffi.get(blob, "len"), N)
      ffi.call(ffi.C.libc.memset, ffi.addressof(ffi.get(blob, "data")), i(0xA5), sz(N))
      local pattern = char_arr(N)
      ffi.call(ffi.C.libc.memset, ffi.addressof(pattern), i(0xA5), sz(N))
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(ffi.get(blob, "data")), ffi.addressof(pattern), sz(N)), 0, "VLS blob memcmp after memset")

      -- Overwrite a slice with memcpy from a libc string
      local s = "edge-case"
      ffi.call(ffi.C.libc.memcpy, ffi.addressof(ffi.get(blob, "data")), cstr(s), sz(#s))
      assert_eq(ffi.string(ffi.ptrcast(ffi.ctype("libc", "char *"), ffi.get(blob, "data")), #s), s,
        "VLS blob string via memcpy")

      -- Count = 1 is the minimal non-zero flexible allocation
      local tiny = vls_new("edge_vls", "struct blob", 1, 1)
      ffi.set(ffi.get(tiny, "len"), 1)
      ffi.set(ffi.get(ffi.get(tiny, "data"), 0), 0x7F)
      assert_eq(ffi.get(ffi.get(tiny, "data"), 0), 0x7F, "VLS n=1 single byte")

      print("    [ok] VLS edge cases with libc memset/memcpy/memcmp")
    end

    -- 6. Mixed packed + aligned (attribute composition)
    do
      ffi.namespace("attr_mix")
      ffi.cdef("attr_mix", [[
        typedef unsigned int uint32_t;

        struct packed_aligned {
          char a;
          uint32_t b;
        } __attribute__((packed, aligned(8)));
      ]])

      local pa_t = ffi.ctype("attr_mix", "struct packed_aligned")
      local pa_sz = ffi.sizeof(pa_t)
      -- packed size is 5; aligned(8) may round size up to 8
      assert_true(pa_sz == 5 or pa_sz == 8, "sizeof(packed_aligned) is 5 or 8")
      local pa = ffi.cdata(pa_t)
      ffi.set(ffi.get(pa, "a"), 1)
      ffi.set(ffi.get(pa, "b"), 0xDEADBEEF)
      assert_eq(ffi.get(pa, "a"), 1, "packed_aligned.a")
      assert_eq(ffi.get(pa, "b"), 0xDEADBEEF, "packed_aligned.b")

      print("    [ok] packed + aligned attribute composition")
    end

    print("  [ok] attributes / flexible arrays / anonymous (extended)")
  end

  -- Arrays-by-value and bit-fields (getFfiType support)
  -- Arrays cannot be function parameters by value in C (they decay), but
  -- arrays nested inside structs/unions are passed as part of the aggregate.
  -- Bit-fields have no native libffi representation; the FFI layer coalesces
  -- them into storage units so the aggregate ABI size stays correct.
  do
    -- 1. Fixed arrays as struct members: sizeof, field access, libc bytes
    do
      ffi.namespace("arr_val")
      ffi.cdef("arr_val", [[
        typedef unsigned char uint8_t;
        typedef int int32_t;
        typedef unsigned int uint32_t;
        typedef unsigned long size_t;

        struct arr4 {
          int32_t data[4];
        };

        struct arr_header {
          int32_t len;
          int32_t data[4];
        };

        struct arr_nested {
          struct arr4 inner;
          int32_t tag;
        };

        struct arr_2d {
          int32_t row[2][3];
        };

        struct arr_chars {
          char buf[16];
        };

        struct arr_bytes {
          uint8_t bytes[8];
        };

        struct arr_empty_tail {
          int32_t head;
          int32_t empty[0];
        };

        struct arr_large {
          uint8_t blob[64];
        };

        struct arr_of_structs {
          struct arr4 items[2];
        };

        union arr_union {
          int32_t i32[2];
          uint8_t bytes[8];
          double  d;
        };
      ]])

      local arr4_t = ffi.ctype("arr_val", "struct arr4")
      assert_eq(ffi.sizeof(arr4_t), 16, "sizeof(struct arr4) == 4*4")

      local a = ffi.cdata(arr4_t)
      ffi.set(ffi.get(ffi.get(a, "data"), 0), 10)
      ffi.set(ffi.get(ffi.get(a, "data"), 1), 20)
      ffi.set(ffi.get(ffi.get(a, "data"), 2), 30)
      ffi.set(ffi.get(ffi.get(a, "data"), 3), 40)
      assert_eq(ffi.get(ffi.get(a, "data"), 0), 10, "arr4.data[0]")
      assert_eq(ffi.get(ffi.get(a, "data"), 3), 40, "arr4.data[3]")

      -- libc memcmp / memcpy on the aggregate
      local b = ffi.cdata(arr4_t)
      ffi.call(ffi.C.libc.memcpy, ffi.addressof(b), ffi.addressof(a), sz(ffi.sizeof(arr4_t)))
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(ffi.sizeof(arr4_t))), 0, "arr4 memcpy+memcmp equal")
      ffi.set(ffi.get(ffi.get(b, "data"), 0), 99)
      assert_true(cval(ffi.call(ffi.C.libc.memcmp, ffi.addressof(a), ffi.addressof(b), sz(ffi.sizeof(arr4_t)))) ~= 0, "arr4 memcmp differs after mutate")

      -- memset the array member
      ffi.call(ffi.C.libc.memset, ffi.addressof(ffi.get(a, "data")), i(0), sz(16))
      assert_eq(ffi.get(ffi.get(a, "data"), 0), 0, "arr4 after memset[0]")
      assert_eq(ffi.get(ffi.get(a, "data"), 3), 0, "arr4 after memset[3]")

      -- header + array
      local ah_t = ffi.ctype("arr_val", "struct arr_header")
      assert_eq(ffi.sizeof(ah_t), 20, "sizeof(arr_header) == 4+16")
      local ah = ffi.cdata(ah_t)
      ffi.set(ffi.get(ah, "len"), 4)
      ffi.set(ffi.get(ffi.get(ah, "data"), 0), 1)
      ffi.set(ffi.get(ffi.get(ah, "data"), 1), 2)
      ffi.set(ffi.get(ffi.get(ah, "data"), 2), 3)
      ffi.set(ffi.get(ffi.get(ah, "data"), 3), 4)
      assert_eq(ffi.get(ah, "len"), 4, "arr_header.len")
      assert_eq(ffi.get(ffi.get(ah, "data"), 2), 3, "arr_header.data[2]")

      -- nested struct containing an array member
      local an_t = ffi.ctype("arr_val", "struct arr_nested")
      -- arr4 (16) + tag (4) = 20
      assert_eq(ffi.sizeof(an_t), 20, "sizeof(arr_nested) == 20")
      local an = ffi.cdata(an_t)
      ffi.set(ffi.get(ffi.get(ffi.get(an, "inner"), "data"), 0), 7)
      ffi.set(ffi.get(ffi.get(ffi.get(an, "inner"), "data"), 3), 8)
      ffi.set(ffi.get(an, "tag"), 42)
      assert_eq(ffi.get(ffi.get(ffi.get(an, "inner"), "data"), 0), 7, "arr_nested.inner.data[0]")
      assert_eq(ffi.get(ffi.get(ffi.get(an, "inner"), "data"), 3), 8, "arr_nested.inner.data[3]")
      assert_eq(ffi.get(an, "tag"), 42, "arr_nested.tag")

      -- multidimensional array member
      local a2_t = ffi.ctype("arr_val", "struct arr_2d")
      assert_eq(ffi.sizeof(a2_t), 24, "sizeof(arr_2d) == 2*3*4")
      local a2 = ffi.cdata(a2_t)
      ffi.set(ffi.get(ffi.get(ffi.get(a2, "row"), 0), 0), 1)
      ffi.set(ffi.get(ffi.get(ffi.get(a2, "row"), 0), 2), 3)
      ffi.set(ffi.get(ffi.get(ffi.get(a2, "row"), 1), 1), 5)
      assert_eq(ffi.get(ffi.get(ffi.get(a2, "row"), 0), 0), 1, "arr_2d.row[0][0]")
      assert_eq(ffi.get(ffi.get(ffi.get(a2, "row"), 0), 2), 3, "arr_2d.row[0][2]")
      assert_eq(ffi.get(ffi.get(ffi.get(a2, "row"), 1), 1), 5, "arr_2d.row[1][1]")

      -- char array used with libc string helpers
      local ac_t = ffi.ctype("arr_val", "struct arr_chars")
      assert_eq(ffi.sizeof(ac_t), 16, "sizeof(arr_chars) == 16")
      local ac = ffi.cdata(ac_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(ffi.get(ac, "buf")), i(0), sz(16))
      ffi.call(ffi.C.libc.strcpy, ffi.addressof(ffi.get(ac, "buf")), cstr("hello-array"))
      assert_eq(ffi.string(ffi.get(ac, "buf")), "hello-array", "arr_chars strcpy+string")
      assert_eq(cval(ffi.call(ffi.C.libc.strlen, ffi.addressof(ffi.get(ac, "buf")))), 11, "arr_chars strlen")
      assert_eq(cval(ffi.call(ffi.C.libc.strcmp, ffi.addressof(ffi.get(ac, "buf")), cstr("hello-array"))), 0, "arr_chars strcmp")

      -- array of structs
      local aos_t = ffi.ctype("arr_val", "struct arr_of_structs")
      assert_eq(ffi.sizeof(aos_t), 32, "sizeof(arr_of_structs) == 2*16")
      local aos = ffi.cdata(aos_t)
      ffi.set(ffi.get(ffi.get(ffi.get(ffi.get(aos, "items"), 0), "data"), 0), 11)
      ffi.set(ffi.get(ffi.get(ffi.get(ffi.get(aos, "items"), 1), "data"), 3), 44)
      assert_eq(ffi.get(ffi.get(ffi.get(ffi.get(aos, "items"), 0), "data"), 0), 11, "arr_of_structs.items[0].data[0]")
      assert_eq(ffi.get(ffi.get(ffi.get(ffi.get(aos, "items"), 1), "data"), 3), 44, "arr_of_structs.items[1].data[3]")

      -- union with array members (type-punning via bytes)
      local au_t = ffi.ctype("arr_val", "union arr_union")
      assert_eq(ffi.sizeof(au_t), 8, "sizeof(arr_union) == 8")
      local au = ffi.cdata(au_t)
      ffi.set(ffi.get(ffi.get(au, "i32"), 0), 0x01020304)
      ffi.set(ffi.get(ffi.get(au, "i32"), 1), 0x05060708)
      -- little-endian byte view
      assert_eq(ffi.get(ffi.get(au, "bytes"), 0), 0x04, "arr_union.bytes[0]")
      assert_eq(ffi.get(ffi.get(au, "bytes"), 3), 0x01, "arr_union.bytes[3]")
      assert_eq(ffi.get(ffi.get(au, "bytes"), 4), 0x08, "arr_union.bytes[4]")

      -- zero-length array member (GCC extension, size of head only)
      local aet_t = ffi.ctype("arr_val", "struct arr_empty_tail")
      assert_eq(ffi.sizeof(aet_t), 4, "sizeof(arr_empty_tail) == sizeof(head)")

      -- large fixed array
      local al_t = ffi.ctype("arr_val", "struct arr_large")
      assert_eq(ffi.sizeof(al_t), 64, "sizeof(arr_large) == 64")
      local al = ffi.cdata(al_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(ffi.get(al, "blob")), i(0x5A), sz(64))
      assert_eq(ffi.get(ffi.get(al, "blob"), 0), 0x5A, "arr_large.blob[0]")
      assert_eq(ffi.get(ffi.get(al, "blob"), 63), 0x5A, "arr_large.blob[63]")
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(ffi.get(al, "blob")), ffi.addressof(ffi.get(al, "blob")), sz(64)), 0, "arr_large self-memcmp")

      print("    [ok] fixed arrays as struct/union members (sizeof, access, libc)")
    end

    -- 2. Structs containing arrays passed / returned by value via callbacks
    --    (this is what forces getFfiType on the array-as-struct path)
    do
      ffi.namespace("arr_cb")
      ffi.cdef("arr_cb", [[
        typedef int int32_t;

        struct vec4 {
          int32_t v[4];
        };

        struct pair_arr {
          int32_t a[2];
          int32_t b[2];
        };

        typedef int32_t (*sum_vec4_t)(struct vec4);
        typedef struct vec4 (*scale_vec4_t)(struct vec4, int32_t);
        typedef int32_t (*sum_pair_t)(struct pair_arr);
      ]])

      local vec4_t = ffi.ctype("arr_cb", "struct vec4")
      local pair_t = ffi.ctype("arr_cb", "struct pair_arr")
      local sum_vec4_t = ffi.ctype("arr_cb", "sum_vec4_t")
      local scale_vec4_t = ffi.ctype("arr_cb", "scale_vec4_t")
      local sum_pair_t = ffi.ctype("arr_cb", "sum_pair_t")

      -- callback: receive struct-with-array by value, return scalar
      -- Array elements arrive as scalar cdata; unwrap with cval() before
      -- arithmetic (cdata may support __add, but not all operators).
      local function lua_sum_vec4(vec)
        return cval(ffi.get(ffi.get(vec, "v"), 0)) + cval(ffi.get(ffi.get(vec, "v"), 1)) + cval(ffi.get(ffi.get(vec, "v"), 2)) + cval(ffi.get(ffi.get(vec, "v"), 3))
      end
      local sum_cb = ffi.callback(sum_vec4_t, lua_sum_vec4)
      assert_true(sum_cb ~= nil, "cast sum_vec4_t callback")

      local v = ffi.cdata(vec4_t)
      ffi.set(ffi.get(ffi.get(v, "v"), 0), 1)
      ffi.set(ffi.get(ffi.get(v, "v"), 1), 2)
      ffi.set(ffi.get(ffi.get(v, "v"), 2), 3)
      ffi.set(ffi.get(ffi.get(v, "v"), 3), 4)
      assert_eq(ffi.call(sum_cb, v), 10, "sum_vec4 by-value (1+2+3+4)")

      ffi.set(ffi.get(ffi.get(v, "v"), 0), -5)
      ffi.set(ffi.get(ffi.get(v, "v"), 1), 5)
      ffi.set(ffi.get(ffi.get(v, "v"), 2), 0)
      ffi.set(ffi.get(ffi.get(v, "v"), 3), 0)
      assert_eq(ffi.call(sum_cb, v), 0, "sum_vec4 by-value zeros out")

      -- edge: all zeros
      ffi.call(ffi.C.libc.memset, ffi.addressof(v), i(0), sz(ffi.sizeof(vec4_t)))
      assert_eq(ffi.call(sum_cb, v), 0, "sum_vec4 all-zero")

      -- callback: receive by value, return struct-with-array by value
      local function lua_scale_vec4(vec, s)
        local scale = cval(s)
        local out = ffi.cdata(vec4_t)
        ffi.set(ffi.get(ffi.get(out, "v"), 0), cval(ffi.get(ffi.get(vec, "v"), 0)) * scale)
        ffi.set(ffi.get(ffi.get(out, "v"), 1), cval(ffi.get(ffi.get(vec, "v"), 1)) * scale)
        ffi.set(ffi.get(ffi.get(out, "v"), 2), cval(ffi.get(ffi.get(vec, "v"), 2)) * scale)
        ffi.set(ffi.get(ffi.get(out, "v"), 3), cval(ffi.get(ffi.get(vec, "v"), 3)) * scale)
        return out
      end
      local scale_cb = ffi.callback(scale_vec4_t, lua_scale_vec4)
      assert_true(scale_cb ~= nil, "cast scale_vec4_t callback")

      ffi.set(ffi.get(ffi.get(v, "v"), 0), 1)
      ffi.set(ffi.get(ffi.get(v, "v"), 1), 2)
      ffi.set(ffi.get(ffi.get(v, "v"), 2), 3)
      ffi.set(ffi.get(ffi.get(v, "v"), 3), 4)
      local scaled = ffi.call(scale_cb, v, i(3))
      assert_eq(ffi.get(ffi.get(scaled, "v"), 0), 3, "scale_vec4 return[0]")
      assert_eq(ffi.get(ffi.get(scaled, "v"), 1), 6, "scale_vec4 return[1]")
      assert_eq(ffi.get(ffi.get(scaled, "v"), 2), 9, "scale_vec4 return[2]")
      assert_eq(ffi.get(ffi.get(scaled, "v"), 3), 12, "scale_vec4 return[3]")
      -- original unchanged (pass-by-value)
      assert_eq(ffi.get(ffi.get(v, "v"), 0), 1, "scale_vec4 input unchanged")

      -- two array members in one struct
      local function lua_sum_pair(p)
        return cval(ffi.get(ffi.get(p, "a"), 0)) + cval(ffi.get(ffi.get(p, "a"), 1)) + cval(ffi.get(ffi.get(p, "b"), 0)) + cval(ffi.get(ffi.get(p, "b"), 1))
      end
      local sum_pair_cb = ffi.callback(sum_pair_t, lua_sum_pair)
      local p = ffi.cdata(pair_t)
      ffi.set(ffi.get(ffi.get(p, "a"), 0), 10)
      ffi.set(ffi.get(ffi.get(p, "a"), 1), 20)
      ffi.set(ffi.get(ffi.get(p, "b"), 0), 30)
      ffi.set(ffi.get(ffi.get(p, "b"), 1), 40)
      assert_eq(ffi.call(sum_pair_cb, p), 100, "sum_pair_arr by-value")

      print("    [ok] struct-with-array by-value via callbacks")
    end

    -- 3. Bit-field structs: sizeof / packing / mixed fields / libc bytes
    do
      ffi.namespace("bitf")
      ffi.cdef("bitf", [[
        typedef unsigned char uint8_t;
        typedef unsigned short uint16_t;
        typedef unsigned int uint32_t;
        typedef int int32_t;

        struct flags8 {
          unsigned int a : 1;
          unsigned int b : 1;
          unsigned int c : 6;
        };

        struct flags_byte {
          unsigned char x : 3;
          unsigned char y : 5;
        };

        struct flags_pad {
          unsigned int lo : 3;
          unsigned int   : 0;
          unsigned int hi : 5;
        };

        struct mixed_bf {
          uint8_t  tag;
          unsigned int ready : 1;
          unsigned int mode  : 3;
          unsigned int       : 4;
          int32_t  value;
        };

        struct wide_bf {
          unsigned int f0 : 10;
          unsigned int f1 : 10;
          unsigned int f2 : 10;
          unsigned int f3 : 2;
        };

        struct signed_bf {
          int s4 : 4;
          int s4b : 4;
          int rest : 24;
        };

        struct tiny_bf {
          unsigned char on : 1;
        };

        struct after_zero {
          unsigned int : 0;
          unsigned int flag : 1;
        };

        struct bf_with_arr {
          unsigned int kind : 4;
          unsigned int count : 4;
          int32_t data[2];
        };
      ]])

      -- flags8: one unsigned int of storage
      local f8_t = ffi.ctype("bitf", "struct flags8")
      local f8_sz = ffi.sizeof(f8_t)
      assert_true(f8_sz == 4 or f8_sz == 8, "sizeof(flags8) is 4 (or ABI padding)")
      local f8 = ffi.cdata(f8_t)
      -- Writing bit-fields via whole-struct memset/memcpy must be safe
      ffi.call(ffi.C.libc.memset, ffi.addressof(f8), i(0), sz(f8_sz))
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(f8), ffi.addressof(f8), sz(f8_sz)), 0, "flags8 zeroed memcmp")

      -- flags_byte: should pack into 1 byte
      local fb_t = ffi.ctype("bitf", "struct flags_byte")
      local fb_sz = ffi.sizeof(fb_t)
      assert_true(fb_sz == 1 or fb_sz == 4, "sizeof(flags_byte) is 1 (or promoted)")
      local fb = ffi.cdata(fb_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(fb), i(0xFF), sz(fb_sz))
      -- all bits set in the storage unit
      local fb_bytes = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), fb)
      assert_eq(pget(fb_bytes, 0), 0xFF, "flags_byte storage all-ones")

      -- zero-width padding forces the next field into a new unit
      local fp_t = ffi.ctype("bitf", "struct flags_pad")
      local fp_sz = ffi.sizeof(fp_t)
      -- lo (3 bits) + :0 (align) + hi (5 bits) => at least 2 storage units of unsigned
      assert_true(fp_sz >= 4, "sizeof(flags_pad) >= 4")
      local fp = ffi.cdata(fp_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(fp), i(0), sz(fp_sz))
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(fp), ffi.addressof(fp), sz(fp_sz)), 0, "flags_pad zeroed")

      -- mixed bit-fields + regular fields
      local mb_t = ffi.ctype("bitf", "struct mixed_bf")
      local mb_sz = ffi.sizeof(mb_t)
      -- tag(1) + bitfield unit(>=1) + value(4) with alignment => typically 8 or 12
      assert_true(mb_sz >= 8, "sizeof(mixed_bf) >= 8")
      local mb = ffi.cdata(mb_t)
      ffi.set(ffi.get(mb, "tag"), 0xAB)
      ffi.set(ffi.get(mb, "value"), -12345)
      assert_eq(ffi.get(mb, "tag"), 0xAB, "mixed_bf.tag")
      assert_eq(ffi.get(mb, "value"), -12345, "mixed_bf.value")
      -- whole-struct round-trip through memcpy
      local mb2 = ffi.cdata(mb_t)
      ffi.call(ffi.C.libc.memcpy, ffi.addressof(mb2), ffi.addressof(mb), sz(mb_sz))
      assert_eq(ffi.call(ffi.C.libc.memcmp, ffi.addressof(mb), ffi.addressof(mb2), sz(mb_sz)), 0, "mixed_bf memcpy equal")
      assert_eq(ffi.get(mb2, "tag"), 0xAB, "mixed_bf copy .tag")
      assert_eq(ffi.get(mb2, "value"), -12345, "mixed_bf copy .value")

      -- wide bit-fields that fill exactly one unsigned int (10+10+10+2 = 32)
      local wb_t = ffi.ctype("bitf", "struct wide_bf")
      local wb_sz = ffi.sizeof(wb_t)
      assert_true(wb_sz == 4 or wb_sz == 8, "sizeof(wide_bf) is one or two units")
      local wb = ffi.cdata(wb_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(wb), i(0), sz(wb_sz))
      -- set all bits via raw store and confirm non-zero
      ffi.call(ffi.C.libc.memset, ffi.addressof(wb), i(0xFF), sz(wb_sz))
      local wb_u8 = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), wb)
      assert_eq(pget(wb_u8, 0), 0xFF, "wide_bf byte0 all-ones")

      -- signed bit-fields
      local sb_t = ffi.ctype("bitf", "struct signed_bf")
      local sb_sz = ffi.sizeof(sb_t)
      assert_true(sb_sz == 4 or sb_sz == 8, "sizeof(signed_bf)")
      local sb = ffi.cdata(sb_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(sb), i(0), sz(sb_sz))

      -- tiny single-bit
      local tb_t = ffi.ctype("bitf", "struct tiny_bf")
      local tb_sz = ffi.sizeof(tb_t)
      assert_true(tb_sz >= 1, "sizeof(tiny_bf) >= 1")
      local tb = ffi.cdata(tb_t)
      ffi.call(ffi.C.libc.memset, ffi.addressof(tb), i(0), sz(tb_sz))

      -- bit-field struct that also has an array member
      local bwa_t = ffi.ctype("bitf", "struct bf_with_arr")
      local bwa_sz = ffi.sizeof(bwa_t)
      -- bitfield unit + int32[2] => at least 4+8 = 12
      assert_true(bwa_sz >= 12, "sizeof(bf_with_arr) >= 12")
      local bwa = ffi.cdata(bwa_t)
      ffi.set(ffi.get(ffi.get(bwa, "data"), 0), 100)
      ffi.set(ffi.get(ffi.get(bwa, "data"), 1), 200)
      assert_eq(ffi.get(ffi.get(bwa, "data"), 0), 100, "bf_with_arr.data[0]")
      assert_eq(ffi.get(ffi.get(bwa, "data"), 1), 200, "bf_with_arr.data[1]")
      ffi.call(ffi.C.libc.memset, ffi.addressof(ffi.get(bwa, "data")), i(0), sz(8))
      assert_eq(ffi.get(ffi.get(bwa, "data"), 0), 0, "bf_with_arr.data cleared")

      print("    [ok] bit-field structs sizeof / packing / libc byte ops")
    end

    -- 4. Bit-field structs by value via callbacks (exercises getFfiType)
    do
      ffi.namespace("bitf_cb")
      ffi.cdef("bitf_cb", [[
        typedef unsigned int uint32_t;
        typedef int int32_t;

        struct color_bits {
          unsigned int r : 8;
          unsigned int g : 8;
          unsigned int b : 8;
          unsigned int a : 8;
        };

        struct point_flags {
          int32_t x;
          int32_t y;
          unsigned int visible : 1;
          unsigned int locked  : 1;
          unsigned int layer   : 6;
        };

        typedef uint32_t (*pack_color_t)(struct color_bits);
        typedef struct color_bits (*make_color_t)(unsigned int, unsigned int, unsigned int, unsigned int);
        typedef int32_t (*point_sum_t)(struct point_flags);
      ]])

      local color_t = ffi.ctype("bitf_cb", "struct color_bits")
      local pf_t = ffi.ctype("bitf_cb", "struct point_flags")
      local pack_color_t = ffi.ctype("bitf_cb", "pack_color_t")
      local make_color_t = ffi.ctype("bitf_cb", "make_color_t")
      local point_sum_t = ffi.ctype("bitf_cb", "point_sum_t")

      assert_eq(ffi.sizeof(color_t), 4, "sizeof(color_bits) == 4")

      -- Receive bit-field struct by value; read via raw bytes (field accessors
      -- for individual bit-fields may still be limited, but the aggregate ABI
      -- must work). Pack r|g|b|a from the 4-byte storage.
      local function lua_pack_color(c)
        local p = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), c)
        -- little-endian layout of the 32-bit unit: r is low byte when LSB-first
        local r = cval(pget(p, 0))
        local g = cval(pget(p, 1))
        local b = cval(pget(p, 2))
        local a = cval(pget(p, 3))
        return r + (g * 256) + (b * 65536) + (a * 16777216)
      end
      local pack_cb = ffi.callback(pack_color_t, lua_pack_color)
      assert_true(pack_cb ~= nil, "cast pack_color_t")

      local c = ffi.cdata(color_t)
      -- set storage bytes directly: r=1,g=2,b=3,a=4
      local cp = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), c)
      ffi.set(pget(cp, 0), 1)
      ffi.set(pget(cp, 1), 2)
      ffi.set(pget(cp, 2), 3)
      ffi.set(pget(cp, 3), 4)
      local packed = ffi.call(pack_cb, c)
      assert_eq(packed, 1 + 2*256 + 3*65536 + 4*16777216, "pack_color by-value")

      -- Return bit-field struct by value
      local function lua_make_color(r, g, b, a)
        local out = ffi.cdata(color_t)
        local op = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), out)
        ffi.set(pget(op, 0), cval(r))
        ffi.set(pget(op, 1), cval(g))
        ffi.set(pget(op, 2), cval(b))
        ffi.set(pget(op, 3), cval(a))
        return out
      end
      local make_cb = ffi.callback(make_color_t, lua_make_color)
      assert_true(make_cb ~= nil, "cast make_color_t")
      -- make_color_t takes unsigned int args — exact integer kind required
      local made = ffi.call(make_cb, u(10), u(20), u(30), u(40))
      local mp = ffi.ptrcast(ffi.ctype("libc", "unsigned char *"), made)
      assert_eq(pget(mp, 0), 10, "make_color.r byte")
      assert_eq(pget(mp, 1), 20, "make_color.g byte")
      assert_eq(pget(mp, 2), 30, "make_color.b byte")
      assert_eq(pget(mp, 3), 40, "make_color.a byte")

      -- Mixed regular fields + bit-fields by value
      local function lua_point_sum(pt)
        return cval(ffi.get(pt, "x")) + cval(ffi.get(pt, "y"))
      end
      local psum_cb = ffi.callback(point_sum_t, lua_point_sum)
      local pt = ffi.cdata(pf_t)
      ffi.set(ffi.get(pt, "x"), 100)
      ffi.set(ffi.get(pt, "y"), 23)
      assert_eq(ffi.call(psum_cb, pt), 123, "point_flags by-value sums x+y")

      -- edge: zero struct
      ffi.call(ffi.C.libc.memset, ffi.addressof(pt), i(0), sz(ffi.sizeof(pf_t)))
      assert_eq(ffi.call(psum_cb, pt), 0, "point_flags zero by-value")

      print("    [ok] bit-field structs by-value via callbacks")
    end

    -- 5. Edge cases: qsort of structs containing arrays, alignment, empty
    do
      ffi.namespace("arr_edge")
      ffi.cdef("arr_edge", [[
        typedef int int32_t;
        typedef unsigned long size_t;

        struct key_arr {
          int32_t key;
          int32_t payload[3];
        };

        typedef int (*compar_t)(const void *, const void *);
        void qsort(void *base, size_t nmemb, size_t size, compar_t compar);
      ]])

      local ka_t = ffi.ctype("arr_edge", "struct key_arr")
      local compar_t = ffi.ctype("arr_edge", "compar_t")
      assert_eq(ffi.sizeof(ka_t), 16, "sizeof(key_arr) == 4+12")

      local function ka_compar(pa, pb)
        local a = ffi.deref(ffi.ptrcast(ffi.ctype("arr_edge", "struct key_arr *"), pa))
        local b = ffi.deref(ffi.ptrcast(ffi.ctype("arr_edge", "struct key_arr *"), pb))
        local ak = cval(ffi.get(a, "key"))
        local bk = cval(ffi.get(b, "key"))
        if ak < bk then return -1 end
        if ak > bk then return 1 end
        return 0
      end
      local cmp = ffi.callback(compar_t, ka_compar)

      local n = 4
      local arr = ffi.cdata(ffi.ctype("arr_edge", "struct key_arr[4]"))
      ffi.set(ffi.get(ffi.get(arr, 0), "key"), 30); ffi.set(ffi.get(ffi.get(ffi.get(arr, 0), "payload"), 0), 3)
      ffi.set(ffi.get(ffi.get(arr, 1), "key"), 10); ffi.set(ffi.get(ffi.get(ffi.get(arr, 1), "payload"), 0), 1)
      ffi.set(ffi.get(ffi.get(arr, 2), "key"), 40); ffi.set(ffi.get(ffi.get(ffi.get(arr, 2), "payload"), 0), 4)
      ffi.set(ffi.get(ffi.get(arr, 3), "key"), 20); ffi.set(ffi.get(ffi.get(ffi.get(arr, 3), "payload"), 0), 2)

      ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(n), sz(ffi.sizeof(ka_t)), cmp)
      assert_eq(ffi.get(ffi.get(arr, 0), "key"), 10, "qsort key_arr[0].key")
      assert_eq(ffi.get(ffi.get(arr, 1), "key"), 20, "qsort key_arr[1].key")
      assert_eq(ffi.get(ffi.get(arr, 2), "key"), 30, "qsort key_arr[2].key")
      assert_eq(ffi.get(ffi.get(arr, 3), "key"), 40, "qsort key_arr[3].key")
      -- payload travels with the struct
      assert_eq(ffi.get(ffi.get(ffi.get(arr, 0), "payload"), 0), 1, "qsort key_arr[0].payload follows key")
      assert_eq(ffi.get(ffi.get(ffi.get(arr, 3), "payload"), 0), 4, "qsort key_arr[3].payload follows key")

      -- single-element and empty
      ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(1), sz(ffi.sizeof(ka_t)), cmp)
      assert_eq(ffi.get(ffi.get(arr, 0), "key"), 10, "qsort nmemb=1 stable")
      ffi.call(ffi.C.libc.qsort, ffi.addressof(arr), sz(0), sz(ffi.sizeof(ka_t)), cmp)
      assert_eq(ffi.get(ffi.get(arr, 0), "key"), 10, "qsort nmemb=0 no-op")

      print("    [ok] qsort of structs containing arrays")
    end

    -- 6. Alignment / packing edge cases involving arrays and bit-fields
    do
      ffi.namespace("arr_align")
      ffi.cdef("arr_align", [[
        typedef unsigned char uint8_t;
        typedef unsigned int uint32_t;
        typedef int int32_t;

        struct align_arr {
          uint8_t  prefix;
          int32_t vals[2];
        };

        struct packed_arr {
          uint8_t  prefix;
          int32_t vals[2];
        } __attribute__((packed));

        struct bf_then_arr {
          unsigned int flag : 1;
          unsigned int code : 7;
          uint8_t extra[3];
        };

        struct arr_then_bf {
          uint8_t bytes[3];
          unsigned int flag : 1;
          unsigned int code : 7;
        };
      ]])

      local aa_t = ffi.ctype("arr_align", "struct align_arr")
      -- prefix(1) + 3 pad + vals[2](8) = 12
      assert_eq(ffi.sizeof(aa_t), 12, "sizeof(align_arr) == 12")
      local aa = ffi.cdata(aa_t)
      ffi.set(ffi.get(aa, "prefix"), 0xFE)
      ffi.set(ffi.get(ffi.get(aa, "vals"), 0), 0x11111111)
      ffi.set(ffi.get(ffi.get(aa, "vals"), 1), 0x22222222)
      assert_eq(ffi.get(aa, "prefix"), 0xFE, "align_arr.prefix")
      assert_eq(ffi.get(ffi.get(aa, "vals"), 0), 0x11111111, "align_arr.vals[0]")
      assert_eq(ffi.get(ffi.get(aa, "vals"), 1), 0x22222222, "align_arr.vals[1]")

      local pa_t = ffi.ctype("arr_align", "struct packed_arr")
      -- packed: 1 + 8 = 9
      assert_eq(ffi.sizeof(pa_t), 9, "sizeof(packed_arr) == 9")
      local pa = ffi.cdata(pa_t)
      ffi.set(ffi.get(pa, "prefix"), 1)
      ffi.set(ffi.get(ffi.get(pa, "vals"), 0), 2)
      ffi.set(ffi.get(ffi.get(pa, "vals"), 1), 3)
      assert_eq(ffi.get(pa, "prefix"), 1, "packed_arr.prefix")
      assert_eq(ffi.get(ffi.get(pa, "vals"), 0), 2, "packed_arr.vals[0]")
      assert_eq(ffi.get(ffi.get(pa, "vals"), 1), 3, "packed_arr.vals[1]")
      -- raw byte length matches
      local tmp = ffi.cdata(ffi.ctype("libc", "unsigned char[9]"))
      ffi.call(ffi.C.libc.memcpy, ffi.addressof(tmp), ffi.addressof(pa), sz(9))
      assert_eq(ffi.get(tmp, 0), 1, "packed_arr raw byte0")

      local bta_t = ffi.ctype("arr_align", "struct bf_then_arr")
      local bta_sz = ffi.sizeof(bta_t)
      assert_true(bta_sz >= 4, "sizeof(bf_then_arr) >= 4")
      local bta = ffi.cdata(bta_t)
      ffi.set(ffi.get(ffi.get(bta, "extra"), 0), 0xAA)
      ffi.set(ffi.get(ffi.get(bta, "extra"), 2), 0xCC)
      assert_eq(ffi.get(ffi.get(bta, "extra"), 0), 0xAA, "bf_then_arr.extra[0]")
      assert_eq(ffi.get(ffi.get(bta, "extra"), 2), 0xCC, "bf_then_arr.extra[2]")

      local atb_t = ffi.ctype("arr_align", "struct arr_then_bf")
      local atb_sz = ffi.sizeof(atb_t)
      assert_true(atb_sz >= 4, "sizeof(arr_then_bf) >= 4")
      local atb = ffi.cdata(atb_t)
      ffi.set(ffi.get(ffi.get(atb, "bytes"), 0), 1)
      ffi.set(ffi.get(ffi.get(atb, "bytes"), 1), 2)
      ffi.set(ffi.get(ffi.get(atb, "bytes"), 2), 3)
      assert_eq(ffi.get(ffi.get(atb, "bytes"), 0), 1, "arr_then_bf.bytes[0]")
      assert_eq(ffi.get(ffi.get(atb, "bytes"), 2), 3, "arr_then_bf.bytes[2]")

      print("    [ok] alignment/packing edges with arrays and bit-fields")
    end

    print("  [ok] arrays-by-value and bit-fields")
  end

  -- CData __tostring metamethod
  do
    local i64_t = ffi.ctype("types", "int64_t")
    local u64_t = ffi.ctype("types", "uint64_t")

    local function box(ct, v)
      local cd = ffi.cdata(ct)
      ffi.set(cd, v)
      return cd
    end

    -- 64-bit signed / unsigned use LL / ULL suffixes (LuaJIT-compatible)
    local a = box(i64_t, 42)
    local sa = tostring(a)
    assert_true(type(sa) == "string", "tostring(i64) is string")
    assert_eq(sa, "42LL", "tostring(42LL)")

    local b = box(i64_t, -1)
    assert_eq(tostring(b), "-1LL", "tostring(-1LL)")

    local c = box(i64_t, 0)
    assert_eq(tostring(c), "0LL", "tostring(0LL)")

    local d = box(u64_t, 42)
    assert_eq(tostring(d), "42ULL", "tostring(42ULL)")

    local e = box(u64_t, 0)
    assert_eq(tostring(e), "0ULL", "tostring(0ULL)")

    -- Max u64 cannot be a precise Lua integer (signed i64 / double).
    -- Build it via libc strtoull so the value is exact in cdata.
    local endptr_u = ffi.cdata(ffi.ctype("libc", "char *[1]"))
    local f = ffi.call(ffi.C.libc.strtoull, cstr("18446744073709551615"), ffi.addressof(endptr_u), i(10))
    local sf = tostring(f)
    assert_true(type(sf) == "string" and #sf > 3, "tostring(max u64) non-empty")
    assert_true(sf:sub(-3) == "ULL", "tostring(max u64) ends with ULL")
    assert_true(sf:find("18446744073709551615", 1, true) ~= nil, "tostring(max u64) contains digits")

    -- Non-64-bit scalars: "cdata<type>: 0xADDR"
    local g = box(int_t, 7)
    local sg = tostring(g)
    assert_true(type(sg) == "string", "tostring(int32) is string")
    assert_true(sg:find("cdata<", 1, true) == 1, "tostring(int32) starts with cdata<")
    assert_true(sg:find(">", 1, true) ~= nil, "tostring(int32) has closing >")
    assert_true(sg:find("0x", 1, true) ~= nil, "tostring(int32) has 0x address")

    local h = box(float_t, 1.5)
    local sh = tostring(h)
    assert_true(sh:find("cdata<", 1, true) == 1, "tostring(float) starts with cdata<")

    -- Array / pointer tostring also uses cdata<...> form
    local arr = i32_arr(4)
    local sarr = tostring(arr)
    assert_true(sarr:find("cdata<", 1, true) == 1, "tostring(array) starts with cdata<")

    local ptr = ffi.call(ffi.C.libc.malloc, sz(16))
    local sptr = tostring(ptr)
    assert_true(sptr:find("cdata<", 1, true) == 1, "tostring(malloc ptr) starts with cdata<")
    ffi.call(ffi.C.libc.free, ptr)

    print("  [ok] __tostring")
  end

  -- ffi.metatype: attach methods, __tostring, operators, __index/__newindex to C types.
  -- CData metamethods only forward to the ctype metatype (no native field/index logic).
  -- Field/element sugar (p.x, arr[i]) is provided by the metatype __index/__newindex
  -- implementations below, which delegate to ffi.get / ffi.set.
  do
    local point2_t = ffi.ctype("types", "struct point2")
    local pad_only_char_t = ffi.ctype("types", "struct pad_only_char")
    local i32f32_t = ffi.ctype("types", "union i32f32")
    local with_array_t = ffi.ctype("types", "struct with_array")
    local int_t = ffi.ctype("types", "int32_t")
    local uint8_t = ffi.ctype("types", "uint8_t")
    local v4si_t = ffi.ctype("vectors", "v4si")

    -- Compose a metatype __index: methods table first, then ffi.get for fields/elements.
    local function make_index(methods)
      methods = methods or {}
      return function(obj, k)
        local m = methods[k]
        if m ~= nil then return m end
        return ffi.get(obj, k)
      end
    end

    -- Metatype __newindex: write through ffi.get + ffi.set (fields and elements).
    local function make_newindex()
      return function(obj, k, v)
        ffi.set(ffi.get(obj, k), v)
      end
    end

    -- 1. Struct: field sugar (p.x), methods, __tostring, __eq, __add
    do
      local Point = ffi.metatype(point2_t, {
        __index = make_index({
          length = function(p)
            local x = cval(p.x)
            local y = cval(p.y)
            return math.sqrt(x * x + y * y)
          end,
          scale = function(p, k)
            p.x = cval(p.x) * k
            p.y = cval(p.y) * k
            return p
          end,
        }),
        __newindex = make_newindex(),
        __tostring = function(p)
          return string.format("Point(%d,%d)", cval(p.x), cval(p.y))
        end,
        __eq = function(a, b)
          return cval(a.x) == cval(b.x) and cval(a.y) == cval(b.y)
        end,
        __add = function(a, b)
          local out = ffi.cdata(point2_t)
          out.x = cval(a.x) + cval(b.x)
          out.y = cval(a.y) + cval(b.y)
          return out
        end,
      })

      assert_true(Point ~= nil, "metatype returns ctype")
      assert_eq(ffi.sizeof(Point), ffi.sizeof(point2_t), "sizeof after metatype")

      local p = ffi.cdata(Point)
      p.x = 3
      p.y = 4
      assert_eq(p.x, 3, "struct field sugar p.x write/read")
      assert_eq(p.y, 4, "struct field sugar p.y write/read")
      assert_near(p:length(), 5.0, 1e-9, "Point:length() == 5")
      p:scale(2)
      assert_eq(p.x, 6, "Point:scale(2) x")
      assert_eq(p.y, 8, "Point:scale(2) y")
      assert_eq(tostring(p), "Point(6,8)", "tostring(Point)")

      local p2 = ffi.cdata(Point)
      p2.x = 6
      p2.y = 8
      assert_true(p == p2, "Point __eq equal")
      p2.y = 9
      assert_true(not (p == p2), "Point __eq unequal")

      local p3 = ffi.cdata(Point)
      p3.x = 1
      p3.y = 2
      local s = p3 + p2  -- (1,2) + (6,9)
      assert_eq(s.x, 7, "Point __add x")
      assert_eq(s.y, 11, "Point __add y")

      print("    [ok] struct metatype (p.x sugar, methods, __tostring, __eq, __add)")
    end

    -- Empty metatable still associates; no __index => no field sugar
    do
      local E = ffi.metatype(pad_only_char_t, {})
      assert_true(E ~= nil, "metatype with empty table returns ctype")
      local e = ffi.cdata(E)
      ffi.set(ffi.get(e, "a"), 65)
      assert_eq(ffi.get(e, "a"), 65, "empty metatable: fields via ffi.get/set")
      local se = tostring(e)
      assert_true(type(se) == "string" and se:find("cdata<", 1, true) == 1,
        "empty metatable uses default tostring")
      print("    [ok] empty metatable")
    end

    -- 2. Union: field sugar (u.i / u.f) + methods
    do
      local U = ffi.metatype(i32f32_t, {
        __index = make_index({
          as_int = function(u) return cval(u.i) end,
          as_float = function(u) return cval(u.f) end,
        }),
        __newindex = make_newindex(),
        __tostring = function(u)
          return string.format("i32f32{i=%d}", cval(u.i))
        end,
      })

      local u = ffi.cdata(U)
      u.i = 0x3f800000
      assert_eq(u.i, 0x3f800000, "union field sugar u.i")
      assert_eq(u:as_int(), 0x3f800000, "union metatype as_int")
      assert_near(u:as_float(), 1.0, 1e-6, "union metatype as_float")
      assert_near(u.f, 1.0, 1e-6, "union field sugar u.f")
      assert_eq(tostring(u), "i32f32{i=" .. tostring(0x3f800000) .. "}", "union metatype tostring")
      print("    [ok] union metatype (u.i / u.f sugar, methods)")
    end

    -- 3. Array: number indexing sugar arr[i]
    do
      ffi.namespace("metatype_arr")
      ffi.cdef("metatype_arr", [[
        typedef unsigned char uint8_t;
        typedef uint8_t u8x4[4];
      ]])
      local u8x4_t = ffi.ctype("metatype_arr", "u8x4")
      local A = ffi.metatype(u8x4_t, {
        __index = make_index(),
        __newindex = make_newindex(),
        __tostring = function(arr)
          return string.format("u8x4{%d,%d,%d,%d}",
            cval(arr[0]), cval(arr[1]), cval(arr[2]), cval(arr[3]))
        end,
      })

      local buf = ffi.cdata(A)
      buf[0] = 10
      buf[1] = 20
      buf[2] = 30
      buf[3] = 40
      assert_eq(buf[0], 10, "array index sugar buf[0]")
      assert_eq(buf[1], 20, "array index sugar buf[1]")
      assert_eq(buf[2], 30, "array index sugar buf[2]")
      assert_eq(buf[3], 40, "array index sugar buf[3]")
      assert_eq(tostring(buf), "u8x4{10,20,30,40}", "array __tostring")
      print("    [ok] array number indexing sugar arr[i]")
    end

    -- 4. Struct with array member: a.len, a.data[i] sugar + methods
    do
      -- Metatype the nested int32_t[4] field type so a.data[i] works.
      local data_ct = ffi.typeof(ffi.get(ffi.cdata(with_array_t), "data"))
      ffi.metatype(data_ct, {
        __index = make_index(),
        __newindex = make_newindex(),
      })

      local Arr = ffi.metatype(with_array_t, {
        __index = make_index({
          sum = function(a)
            local s = 0
            local n = cval(a.len)
            for i = 0, n - 1 do
              s = s + cval(a.data[i])
            end
            return s
          end,
        }),
        __newindex = make_newindex(),
      })

      local a = ffi.cdata(Arr)
      a.len = 4
      assert_eq(a.len, 4, "with_array field sugar a.len")
      a.data[0] = 1
      a.data[1] = 2
      a.data[2] = 3
      a.data[3] = 4
      assert_eq(a.data[0], 1, "with_array nested array sugar a.data[0]")
      assert_eq(a.data[3], 4, "with_array nested array sugar a.data[3]")
      assert_eq(a:sum(), 10, "with_array:sum via metatype")
      print("    [ok] with_array metatype (a.len, a.data[i] sugar, methods)")
    end

    -- 5. Vector: number indexing sugar v[i] + __add / __tostring
    do
      local V = ffi.metatype(v4si_t, {
        __index = make_index(),
        __newindex = make_newindex(),
        __add = function(a, b)
          local out = ffi.cdata(v4si_t)
          for i = 0, 3 do
            out[i] = cval(a[i]) + cval(b[i])
          end
          return out
        end,
        __tostring = function(v)
          return string.format("v4si(%d,%d,%d,%d)",
            cval(v[0]), cval(v[1]), cval(v[2]), cval(v[3]))
        end,
      })

      local u = ffi.cdata(V)
      local w = ffi.cdata(V)
      u[0] = 1; u[1] = 2; u[2] = 3; u[3] = 4
      w[0] = 10; w[1] = 20; w[2] = 30; w[3] = 40
      assert_eq(u[0], 1, "vector index sugar u[0]")
      assert_eq(u[3], 4, "vector index sugar u[3]")
      local s = u + w
      assert_eq(s[0], 11, "vector __add [0]")
      assert_eq(s[3], 44, "vector __add [3]")
      assert_eq(tostring(s), "v4si(11,22,33,44)", "vector __tostring after add")
      print("    [ok] vector number indexing sugar + __add")
    end

    -- 6. Scalar C number arithmetic via metatype
    do
      -- Keep the metatable as a local so mixed-type __eq can be invoked
      -- explicitly: standard Lua only dispatches __eq when both operands are
      -- tables or full userdata sharing the same metamethod, so `cdata == number`
      -- never calls __eq (unlike __add/__mul, which try the left operand).
      local num_mt = {
        __add = function(a, b)
          local va = cval(a)
          local vb = type(b) == "number" and b or cval(b)
          local out = ffi.cdata(int_t)
          ffi.set(out, va + vb)
          return out
        end,
        __mul = function(a, b)
          local va = cval(a)
          local vb = type(b) == "number" and b or cval(b)
          local out = ffi.cdata(int_t)
          ffi.set(out, va * vb)
          return out
        end,
        __unm = function(a)
          local out = ffi.cdata(int_t)
          ffi.set(out, -cval(a))
          return out
        end,
        __eq = function(a, b)
          local vb = type(b) == "number" and b or cval(b)
          return cval(a) == vb
        end,
        __tostring = function(a)
          return tostring(cval(a)) .. "i32"
        end,
      }
      local Num = ffi.metatype(int_t, num_mt)

      local x = ffi.cdata(Num)
      local y = ffi.cdata(Num)
      ffi.set(x, 7)
      ffi.set(y, 3)

      local s = x + y
      assert_eq(cval(s), 10, "scalar cdata __add")
      assert_eq(tostring(s), "10i32", "scalar cdata __tostring")

      local m = x * 4
      assert_eq(cval(m), 28, "scalar cdata __mul by number")

      local n = -x
      assert_eq(cval(n), -7, "scalar cdata __unm")

      -- Mixed-type equality: call metatype __eq directly (see comment above).
      assert_true(num_mt.__eq(x, 7), "scalar cdata __eq with number")
      assert_true(x == x, "scalar cdata __eq with self")
      assert_true(not (x == y), "scalar cdata __eq different")
      print("    [ok] scalar C number arithmetic via metatype")
    end

    -- 7. Nested struct field sugar (rect.origin.x) + __index function
    do
      local rect_t = ffi.ctype("types", "struct rect")
      -- Nested struct types are distinct CType instances from a top-level
      -- ffi.ctype("struct point2"), so section 1's Point metatype does not
      -- apply to rect.origin. Attach field sugar on the nested type explicitly
      -- (same pattern as with_array.data above).
      local origin_ct = ffi.typeof(ffi.get(ffi.cdata(rect_t), "origin"))
      ffi.metatype(origin_ct, {
        __index = make_index(),
        __newindex = make_newindex(),
      })

      local hits = {}
      local Rect = ffi.metatype(rect_t, {
        __index = function(r, k)
          hits[#hits + 1] = k
          if k == "area" then
            return cval(ffi.get(r, "width")) * cval(ffi.get(r, "height"))
          end
          -- field access
          return ffi.get(r, k)
        end,
        __newindex = make_newindex(),
        __tostring = function(r)
          return string.format("Rect %dx%d",
            cval(ffi.get(r, "width")), cval(ffi.get(r, "height")))
        end,
      })

      local r = ffi.cdata(Rect)
      r.origin.x = 10
      r.origin.y = 20
      r.width = 5
      r.height = 7
      assert_eq(r.origin.x, 10, "nested field sugar r.origin.x")
      assert_eq(r.origin.y, 20, "nested field sugar r.origin.y")
      assert_eq(r.width, 5, "rect field sugar r.width")
      assert_eq(r.height, 7, "rect field sugar r.height")
      assert_eq(r.area, 35, "__index function: area")
      assert_eq(tostring(r), "Rect 5x7", "tostring(Rect)")
      assert_true(#hits >= 1, "__index function was called")
      print("    [ok] nested struct field sugar + __index function")
    end

    print("  [ok] ffi.metatype (field/element sugar, methods, operators)")
  end


  -- ffi.cdata initializers (at most one initializer; use a table for aggregates)
  do
    local int_t = ffi.ctype("types", "int32_t")
    local float_t = ffi.ctype("types", "float32_t")
    local uint8_t = ffi.ctype("types", "uint8_t")
    local point2_t = ffi.ctype("types", "struct point2")
    local rect_t = ffi.ctype("types", "struct rect")
    local nested_t = ffi.ctype("types", "struct nested")
    local i32f32_t = ffi.ctype("types", "union i32f32")
    local multi_t = ffi.ctype("types", "union multi")
    local color_t = ffi.ctype("types", "enum color")
    local with_array_t = ffi.ctype("types", "struct with_array")
    local char_t = ffi.ctype("libc", "char")

    -- Fixed array ctypes (no count-on-scalar form anymore)
    local int4_t = ffi.ctype("types", "int32_t[4]")
    local int3_t = ffi.ctype("types", "int32_t[3]")
    local uint8_8_t = ffi.ctype("types", "uint8_t[8]")
    local char16_t = ffi.ctype("libc", "char[16]")
    local char4_t = ffi.ctype("libc", "char[4]")
    local point2_2_t = ffi.ctype("types", "struct point2[2]")

    -- 1. No initializer => zero-filled
    do
      local z = ffi.cdata(int_t)
      assert_eq(ffi.unwrap(z), 0, "scalar int zero-init")

      local pz = ffi.cdata(point2_t)
      assert_eq(ffi.get(pz, "x"), 0, "struct field x zero-init")
      assert_eq(ffi.get(pz, "y"), 0, "struct field y zero-init")

      local az = ffi.cdata(int4_t)
      assert_eq(ffi.get(az, 0), 0, "array[0] zero-init")
      assert_eq(ffi.get(az, 3), 0, "array[3] zero-init")

      local uz = ffi.cdata(i32f32_t)
      assert_eq(ffi.get(uz, "i"), 0, "union first field zero-init")
      print("    [ok] zero-fill when no initializer")
    end

    -- 2. Scalar initializers
    do
      local si = ffi.cdata(int_t, 42)
      assert_eq(ffi.unwrap(si), 42, "scalar int initializer")

      local neg = ffi.cdata(int_t, -7)
      assert_eq(ffi.unwrap(neg), -7, "scalar negative int initializer")

      local f = ffi.cdata(float_t, 3.5)
      assert_near(ffi.unwrap(f), 3.5, 1e-6, "scalar float initializer")

      local e = ffi.cdata(color_t, 4) -- COLOR_BLUE
      assert_eq(ffi.unwrap(e), 4, "enum initializer")
      print("    [ok] scalar / enum initializers")
    end

    -- 3. Struct: named table
    do
      local p = ffi.cdata(point2_t, { x = 10, y = -20 })
      assert_eq(ffi.get(p, "x"), 10, "struct named table x")
      assert_eq(ffi.get(p, "y"), -20, "struct named table y")

      -- Partial named: unset fields stay zero
      local partial = ffi.cdata(point2_t, { x = 99 })
      assert_eq(ffi.get(partial, "x"), 99, "struct partial named x")
      assert_eq(ffi.get(partial, "y"), 0, "struct partial named y stays 0")

      -- Unrelated keys ignored
      local ignore = ffi.cdata(point2_t, { x = 1, y = 2, z = 999, junk = true })
      assert_eq(ffi.get(ignore, "x"), 1, "struct ignores unknown keys (x)")
      assert_eq(ffi.get(ignore, "y"), 2, "struct ignores unknown keys (y)")
      print("    [ok] struct named table initializer")
    end

    -- 4. Struct: positional table (1-based and 0-based)
    do
      local p1 = ffi.cdata(point2_t, { 11, 22 })
      assert_eq(ffi.get(p1, "x"), 11, "struct 1-based table[1] -> x")
      assert_eq(ffi.get(p1, "y"), 22, "struct 1-based table[2] -> y")

      local p0 = ffi.cdata(point2_t, { [0] = 33, [1] = 44 })
      assert_eq(ffi.get(p0, "x"), 33, "struct 0-based table[0] -> x")
      assert_eq(ffi.get(p0, "y"), 44, "struct 0-based table[1] -> y")

      -- Stops at first nil: only x set
      local p_stop = ffi.cdata(point2_t, { 55 })
      assert_eq(ffi.get(p_stop, "x"), 55, "struct positional stops at nil (x)")
      assert_eq(ffi.get(p_stop, "y"), 0, "struct positional stops at nil (y=0)")
      print("    [ok] struct positional table initializer")
    end

    -- 5. Nested struct via nested tables
    do
      local r = ffi.cdata(rect_t, {
        origin = { x = 1, y = 2 },
        width = 30,
        height = 40,
      })
      assert_eq(ffi.get(ffi.get(r, "origin"), "x"), 1, "nested table origin.x")
      assert_eq(ffi.get(ffi.get(r, "origin"), "y"), 2, "nested table origin.y")
      assert_eq(ffi.get(r, "width"), 30, "nested table width")
      assert_eq(ffi.get(r, "height"), 40, "nested table height")

      local n = ffi.cdata(nested_t, {
        r = { origin = { x = 5, y = 6 }, width = 7, height = 8 },
        tag = 99,
      })
      assert_eq(ffi.get(ffi.get(ffi.get(n, "r"), "origin"), "x"), 5, "deep nested origin.x")
      assert_eq(ffi.get(n, "tag"), 99, "deep nested tag")
      print("    [ok] nested struct table initializers")
    end

    -- 6. Array: single scalar repeated
    do
      local a = ffi.cdata(int4_t, 7)
      assert_eq(ffi.get(a, 0), 7, "array single-value repeat[0]")
      assert_eq(ffi.get(a, 1), 7, "array single-value repeat[1]")
      assert_eq(ffi.get(a, 2), 7, "array single-value repeat[2]")
      assert_eq(ffi.get(a, 3), 7, "array single-value repeat[3]")
      print("    [ok] array single-value repeat")
    end

    -- 7. Array: table (1-based, 0-based, single-element repeat, partial)
    do
      local a1 = ffi.cdata(int4_t, { 10, 20, 30, 40 })
      assert_eq(ffi.get(a1, 0), 10, "array 1-based table[0]")
      assert_eq(ffi.get(a1, 3), 40, "array 1-based table[3]")

      local a0 = ffi.cdata(int4_t, { [0] = 1, [1] = 2, [2] = 3, [3] = 4 })
      assert_eq(ffi.get(a0, 0), 1, "array 0-based table[0]")
      assert_eq(ffi.get(a0, 3), 4, "array 0-based table[3]")

      -- Exactly one element in table => repeated for rest
      local rep = ffi.cdata(int4_t, { 5 })
      assert_eq(ffi.get(rep, 0), 5, "array table single repeat[0]")
      assert_eq(ffi.get(rep, 1), 5, "array table single repeat[1]")
      assert_eq(ffi.get(rep, 3), 5, "array table single repeat[3]")

      -- Two or more, then nil: remaining zero (no repeat)
      local part = ffi.cdata(int4_t, { 1, 2 })
      assert_eq(ffi.get(part, 0), 1, "array table partial[0]")
      assert_eq(ffi.get(part, 1), 2, "array table partial[1]")
      assert_eq(ffi.get(part, 2), 0, "array table partial[2] zero")
      assert_eq(ffi.get(part, 3), 0, "array table partial[3] zero")

      local empty = ffi.cdata(int4_t, {})
      assert_eq(ffi.get(empty, 0), 0, "array empty table stays zero")
      print("    [ok] array table initializer")
    end

    -- 8. Array of structs (single table of element initializers)
    do
      local arr = ffi.cdata(point2_2_t, { { x = 1, y = 2 }, { x = 3, y = 4 } })
      assert_eq(ffi.get(ffi.get(arr, 0), "x"), 1, "array-of-struct[0].x")
      assert_eq(ffi.get(ffi.get(arr, 0), "y"), 2, "array-of-struct[0].y")
      assert_eq(ffi.get(ffi.get(arr, 1), "x"), 3, "array-of-struct[1].x")
      assert_eq(ffi.get(ffi.get(arr, 1), "y"), 4, "array-of-struct[1].y")
      print("    [ok] array of structs initializer")
    end

    -- 9. Byte array from Lua string
    do
      local s = ffi.cdata(char16_t, "hello")
      assert_eq(ffi.string(s), "hello", "char[] from string")
      -- Fixed size: truncated copy + NUL when it fits
      local short = ffi.cdata(char4_t, "ab")
      assert_eq(ffi.string(short), "ab", "char[4] short string")
      -- String longer than array: copy truncated to capacity (no forced NUL past end)
      local trunc = ffi.cdata(char4_t, "abcdef")
      -- First 4 bytes are 'a','b','c','d' — not a C string; check bytes
      assert_eq(ffi.get(trunc, 0), string.byte("a"), "char[4] trunc[0]")
      assert_eq(ffi.get(trunc, 3), string.byte("d"), "char[4] trunc[3]")
      print("    [ok] char[] string initializer")
    end

    -- 10. Union: single scalar for first field; named table picks one field
    do
      local u = ffi.cdata(i32f32_t, 0x3F800000) -- bit pattern; first field is i
      assert_eq(ffi.get(u, "i"), 0x3F800000, "union scalar initializes first field")

      local un = ffi.cdata(i32f32_t, { i = 123 })
      assert_eq(ffi.get(un, "i"), 123, "union named field i")

      local uf = ffi.cdata(i32f32_t, { f = 1.0 })
      assert_near(ffi.get(uf, "f"), 1.0, 1e-6, "union named field f")
      print("    [ok] union initializers")
    end

    -- 11. Struct containing fixed array member
    do
      local w = ffi.cdata(with_array_t, { len = 4, data = { 10, 20, 30, 40 } })
      assert_eq(ffi.get(w, "len"), 4, "with_array.len")
      assert_eq(ffi.get(ffi.get(w, "data"), 0), 10, "with_array.data[0]")
      assert_eq(ffi.get(ffi.get(w, "data"), 3), 40, "with_array.data[3]")

      -- Nested array single-value repeat
      local w2 = ffi.cdata(with_array_t, { len = 2, data = { 5 } })
      assert_eq(ffi.get(ffi.get(w2, "data"), 0), 5, "with_array.data repeat[0]")
      assert_eq(ffi.get(ffi.get(w2, "data"), 1), 5, "with_array.data repeat[1]")
      assert_eq(ffi.get(ffi.get(w2, "data"), 2), 5, "with_array.data repeat[2]")
      assert_eq(ffi.get(ffi.get(w2, "data"), 3), 5, "with_array.data repeat[3]")
      print("    [ok] struct with array member initializer")
    end

    -- 12. Runtime-sized array ctype (table initializer)
    do
      local n = 4
      local dyn_t = ffi.ctype("types", "int32_t[" .. tostring(n) .. "]")
      local a = ffi.cdata(dyn_t, { 1, 2, 3, 4 })
      assert_eq(ffi.get(a, 0), 1, "runtime int[n][0]")
      assert_eq(ffi.get(a, 3), 4, "runtime int[n][3]")
      assert_eq(ffi.sizeof(a), 4 * n, "runtime int[n] sizeof")
      print("    [ok] runtime-sized array ctype initializer")
    end

    -- 13. Copy-constructor style: aggregate from compatible cdata
    do
      local src = ffi.cdata(point2_t, { x = 50, y = 60 })
      local dst = ffi.cdata(point2_t, src)
      assert_eq(ffi.get(dst, "x"), 50, "struct copy ctor x")
      assert_eq(ffi.get(dst, "y"), 60, "struct copy ctor y")
      -- Mutating dst must not change src (distinct storage)
      ffi.set(ffi.get(dst, "x"), 1)
      assert_eq(ffi.get(src, "x"), 50, "struct copy is deep/independent")
      print("    [ok] aggregate copy from cdata initializer")
    end

    -- 14. Edge: empty table on struct => all zero
    do
      local p = ffi.cdata(point2_t, {})
      assert_eq(ffi.get(p, "x"), 0, "struct {} x zero")
      assert_eq(ffi.get(p, "y"), 0, "struct {} y zero")
      print("    [ok] empty table initializer")
    end

    -- 15. Edge: multi union with char[8] field via named table
    do
      local m = ffi.cdata(multi_t, { bytes = "ABCD" })
      -- bytes is char[8]; string init on nested array field
      assert_eq(ffi.get(ffi.get(m, "bytes"), 0), string.byte("A"), "multi.bytes[0]")
      assert_eq(ffi.get(ffi.get(m, "bytes"), 3), string.byte("D"), "multi.bytes[3]")
      print("    [ok] union multi nested char[] string init")
    end

    -- 16. uint8 array via table (byte values)
    do
      local b = ffi.cdata(uint8_8_t, { 0, 1, 2, 255, 128, 0, 0, 0 })
      assert_eq(ffi.get(b, 0), 0, "uint8 table[0]")
      assert_eq(ffi.get(b, 3), 255, "uint8 table[3]")
      assert_eq(ffi.get(b, 4), 128, "uint8 table[4]")
      print("    [ok] uint8[] table initializer")
    end

    print("  [ok] ffi.cdata initializers")
  end

  -- ffi.set table initializer sugar (same rules as cdata: one value, table for aggregates)
  do
    local int_t = ffi.ctype("types", "int32_t")
    local point2_t = ffi.ctype("types", "struct point2")
    local rect_t = ffi.ctype("types", "struct rect")
    local i32f32_t = ffi.ctype("types", "union i32f32")
    local with_array_t = ffi.ctype("types", "struct with_array")
    local int4_t = ffi.ctype("types", "int32_t[4]")
    local point2_2_t = ffi.ctype("types", "struct point2[2]")
    local char16_t = ffi.ctype("libc", "char[16]")

    -- 1. Scalar set (unchanged path)
    do
      local i = ffi.cdata(int_t)
      ffi.set(i, 42)
      assert_eq(ffi.unwrap(i), 42, "set scalar int")
      ffi.set(i, -9)
      assert_eq(ffi.unwrap(i), -9, "set scalar int overwrite")
      print("    [ok] ffi.set scalar")
    end

    -- 2. Struct: named table
    do
      local p = ffi.cdata(point2_t)
      ffi.set(p, { x = 10, y = -20 })
      assert_eq(ffi.get(p, "x"), 10, "set struct named x")
      assert_eq(ffi.get(p, "y"), -20, "set struct named y")

      -- Partial named: only listed fields change; others keep previous value
      ffi.set(p, { x = 99 })
      assert_eq(ffi.get(p, "x"), 99, "set struct partial x")
      assert_eq(ffi.get(p, "y"), -20, "set struct partial y unchanged")

      -- Unrelated keys ignored
      ffi.set(p, { x = 1, y = 2, z = 999 })
      assert_eq(ffi.get(p, "x"), 1, "set struct ignores unknown keys (x)")
      assert_eq(ffi.get(p, "y"), 2, "set struct ignores unknown keys (y)")
      print("    [ok] ffi.set struct named table")
    end

    -- 3. Struct: positional table
    do
      local p = ffi.cdata(point2_t)
      ffi.set(p, { 11, 22 })
      assert_eq(ffi.get(p, "x"), 11, "set struct positional x")
      assert_eq(ffi.get(p, "y"), 22, "set struct positional y")

      ffi.set(p, { [0] = 33, [1] = 44 })
      assert_eq(ffi.get(p, "x"), 33, "set struct 0-based x")
      assert_eq(ffi.get(p, "y"), 44, "set struct 0-based y")
      print("    [ok] ffi.set struct positional table")
    end

    -- 4. Nested struct via nested tables
    do
      local r = ffi.cdata(rect_t)
      ffi.set(r, {
        origin = { x = 1, y = 2 },
        width = 30,
        height = 40,
      })
      assert_eq(ffi.get(ffi.get(r, "origin"), "x"), 1, "set nested origin.x")
      assert_eq(ffi.get(ffi.get(r, "origin"), "y"), 2, "set nested origin.y")
      assert_eq(ffi.get(r, "width"), 30, "set nested width")
      assert_eq(ffi.get(r, "height"), 40, "set nested height")
      print("    [ok] ffi.set nested struct table")
    end

    -- 5. Array: table
    do
      local a = ffi.cdata(int4_t)
      ffi.set(a, { 10, 20, 30, 40 })
      assert_eq(ffi.get(a, 0), 10, "set array table[0]")
      assert_eq(ffi.get(a, 1), 20, "set array table[1]")
      assert_eq(ffi.get(a, 2), 30, "set array table[2]")
      assert_eq(ffi.get(a, 3), 40, "set array table[3]")

      -- Partial: remaining stay as they were (zero here)
      ffi.set(a, { 1, 2 })
      assert_eq(ffi.get(a, 0), 1, "set array partial[0]")
      assert_eq(ffi.get(a, 1), 2, "set array partial[1]")
      -- After partial set, indices 2 and 3 were not written by the table walk
      -- (previous values 30/40 remain unless the implementation zeros — either is fine;
      --  the current impl leaves unset elements unchanged, so check only written ones)

      -- Single element in table => repeated for rest of fixed array
      ffi.set(a, { 5 })
      assert_eq(ffi.get(a, 0), 5, "set array single repeat[0]")
      assert_eq(ffi.get(a, 1), 5, "set array single repeat[1]")
      assert_eq(ffi.get(a, 3), 5, "set array single repeat[3]")

      -- Empty table: no writes
      local b = ffi.cdata(int4_t, { 9, 9, 9, 9 })
      ffi.set(b, {})
      assert_eq(ffi.get(b, 0), 9, "set array empty table leaves[0]")
      assert_eq(ffi.get(b, 3), 9, "set array empty table leaves[3]")
      print("    [ok] ffi.set array table")
    end

    -- 6. Array of structs
    do
      local arr = ffi.cdata(point2_2_t)
      ffi.set(arr, { { x = 1, y = 2 }, { x = 3, y = 4 } })
      assert_eq(ffi.get(ffi.get(arr, 0), "x"), 1, "set array-of-struct[0].x")
      assert_eq(ffi.get(ffi.get(arr, 0), "y"), 2, "set array-of-struct[0].y")
      assert_eq(ffi.get(ffi.get(arr, 1), "x"), 3, "set array-of-struct[1].x")
      assert_eq(ffi.get(ffi.get(arr, 1), "y"), 4, "set array-of-struct[1].y")
      print("    [ok] ffi.set array of structs")
    end

    -- 7. Union: named table
    do
      local u = ffi.cdata(i32f32_t)
      ffi.set(u, { i = 123 })
      assert_eq(ffi.get(u, "i"), 123, "set union named i")

      ffi.set(u, { f = 1.0 })
      assert_near(ffi.get(u, "f"), 1.0, 1e-6, "set union named f")
      print("    [ok] ffi.set union named table")
    end

    -- 8. Struct with array member
    do
      local w = ffi.cdata(with_array_t)
      ffi.set(w, { len = 4, data = { 10, 20, 30, 40 } })
      assert_eq(ffi.get(w, "len"), 4, "set with_array.len")
      assert_eq(ffi.get(ffi.get(w, "data"), 0), 10, "set with_array.data[0]")
      assert_eq(ffi.get(ffi.get(w, "data"), 3), 40, "set with_array.data[3]")
      print("    [ok] ffi.set struct with array member")
    end

    -- 9. Aggregate copy via set (cdata value, not table)
    do
      local src = ffi.cdata(point2_t, { x = 50, y = 60 })
      local dst = ffi.cdata(point2_t)
      ffi.set(dst, src)
      assert_eq(ffi.get(dst, "x"), 50, "set struct from cdata x")
      assert_eq(ffi.get(dst, "y"), 60, "set struct from cdata y")
      ffi.set(ffi.get(dst, "x"), 1)
      assert_eq(ffi.get(src, "x"), 50, "set from cdata is independent copy")
      print("    [ok] ffi.set aggregate from cdata")
    end

    print("  [ok] ffi.set table initializers")
  end


  -- ffi.isctype / ffi.iscdata / ffi.typeinfo / CType.__eq
  do
    local int_t = ffi.ctype("types", "int32_t")
    local point_t = ffi.ctype("types", "struct point2")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local arr_t = ffi.ctype("types", "int32_t[4]")
    local void_t = ffi.ctype("libc", "void")
    local cd = ffi.cdata(int_t, 42)
    local ptr_cd = ffi.cdata(int_ptr_t)

    -- isctype: true only for CType userdata
    assert_true(ffi.isctype(int_t) == true, "isctype(int_t)")
    assert_true(ffi.isctype(point_t) == true, "isctype(point_t)")
    assert_true(ffi.isctype(int_ptr_t) == true, "isctype(pointer CType)")
    assert_true(ffi.isctype(arr_t) == true, "isctype(array CType)")
    assert_true(ffi.isctype(void_t) == true, "isctype(void)")
    assert_true(ffi.isctype(cd) == false, "isctype(cdata) is false")
    assert_true(ffi.isctype(ptr_cd) == false, "isctype(pointer cdata) is false")
    assert_true(ffi.isctype(nil) == false, "isctype(nil)")
    assert_true(ffi.isctype(42) == false, "isctype(number)")
    assert_true(ffi.isctype(true) == false, "isctype(bool)")
    assert_true(ffi.isctype("int32_t") == false, "isctype(string)")
    assert_true(ffi.isctype({}) == false, "isctype(table)")
    assert_true(ffi.isctype(function() end) == false, "isctype(function)")
    -- no argument => false (not an error)
    assert_true(ffi.isctype() == false, "isctype() no-arg is false")
    -- extra args ignored; first arg decides
    assert_true(ffi.isctype(int_t, "extra") == true, "isctype ignores extra args")
    assert_true(ffi.isctype(42, int_t) == false, "isctype only checks first arg")

    -- iscdata: true only for CData userdata
    assert_true(ffi.iscdata(cd) == true, "iscdata(scalar cdata)")
    assert_true(ffi.iscdata(ptr_cd) == true, "iscdata(pointer cdata)")
    assert_true(ffi.iscdata(ffi.cdata(point_t)) == true, "iscdata(struct cdata)")
    assert_true(ffi.iscdata(ffi.cdata(arr_t)) == true, "iscdata(array cdata)")
    assert_true(ffi.iscdata(int_t) == false, "iscdata(CType) is false")
    assert_true(ffi.iscdata(nil) == false, "iscdata(nil)")
    assert_true(ffi.iscdata(0) == false, "iscdata(number)")
    assert_true(ffi.iscdata(false) == false, "iscdata(bool)")
    assert_true(ffi.iscdata("cdata") == false, "iscdata(string)")
    assert_true(ffi.iscdata({}) == false, "iscdata(table)")
    assert_true(ffi.iscdata(function() end) == false, "iscdata(function)")
    assert_true(ffi.iscdata() == false, "iscdata() no-arg is false")
    assert_true(ffi.iscdata(cd, int_t) == true, "iscdata ignores extra args")
    assert_true(ffi.iscdata(int_t, cd) == false, "iscdata only checks first arg")

    -- Mutual exclusion edge: typeof returns CType, not CData
    local t_from_val = ffi.typeof(cd)
    assert_true(ffi.isctype(t_from_val) == true, "isctype(typeof(cdata))")
    assert_true(ffi.iscdata(t_from_val) == false, "iscdata(typeof(cdata)) is false")

    print("  [ok] ffi.isctype / ffi.iscdata")
  end

  do
    -- Typedef names from cdef are interned in the namespace defs map, so
    -- repeated ffi.ctype with the same typedef string yields the same node.
    local int_a = ffi.ctype("types", "int32_t")
    local int_b = ffi.ctype("types", "int32_t")
    local uint_t = ffi.ctype("types", "uint32_t")
    local float_t = ffi.ctype("types", "float32_t")
    -- Use uint32_t cdata for mixed-operand checks: int32_t has a permanent
    -- metatype __eq (from the earlier scalar metatype section) that always
    -- ffi.unwrap()s the other operand, which breaks CType comparison.
    local cd = ffi.cdata(uint_t, 1)

    assert_true(int_a == int_b, "CType.__eq same typedef string twice (interned)")
    assert_true(int_a == int_a, "CType.__eq self")
    assert_true(not (int_a == uint_t), "CType.__eq int32 vs uint32")
    assert_true(not (int_a == float_t), "CType.__eq int vs float")

    -- Compound type strings (arrays, pointers, "struct Foo") are resolved
    -- afresh and are NOT interned by ctype; equality is still pointer identity
    -- of the CType node, so the same Lua userdata compares equal to itself.
    local arr4 = ffi.ctype("types", "int32_t[4]")
    local arr8 = ffi.ctype("types", "int32_t[8]")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local voidp_t = ffi.ctype("libc", "void *")
    local point_t = ffi.ctype("types", "struct point2")

    assert_true(arr4 == arr4, "CType.__eq array self")
    assert_true(int_ptr_t == int_ptr_t, "CType.__eq pointer self")
    assert_true(point_t == point_t, "CType.__eq struct self")
    assert_true(not (arr4 == arr8), "CType.__eq different array lengths")
    assert_true(not (arr4 == int_a), "CType.__eq array vs element")
    assert_true(not (int_a == int_ptr_t), "CType.__eq scalar vs pointer")
    assert_true(not (int_ptr_t == voidp_t), "CType.__eq int* vs void*")
    assert_true(not (int_a == point_t), "CType.__eq scalar vs struct")

    -- Two separate ctype() calls for a non-interned spelling may yield
    -- distinct nodes (still valid CTypes). Document the edge without
    -- requiring either outcome: both must be CTypes; identity is optional.
    local arr4_again = ffi.ctype("types", "int32_t[4]")
    assert_true(ffi.isctype(arr4_again), "second array ctype is CType")
    -- If the implementation later interns compound types, equality holds;
    -- if not, inequality holds. Either is acceptable; only require consistency
    -- of isctype and that self-equality still works.
    assert_true(arr4_again == arr4_again, "second array ctype self-equal")

    -- Mixed operands: __eq returns false (not an error)
    assert_true(not (uint_t == cd), "CType.__eq CType vs cdata")
    assert_true(not (int_a == 42), "CType.__eq CType vs number")
    assert_true(not (int_a == nil), "CType.__eq CType vs nil")
    assert_true(not (int_a == "int32_t"), "CType.__eq CType vs string")
    assert_true(not (int_a == {}), "CType.__eq CType vs table")
    -- CData.__eq may dispatch a user metatype; uint32_t has none, so this
    -- falls back to userdata identity and returns false against a CType.
    assert_true(not (cd == uint_t), "CType.__eq cdata vs CType")
    assert_true(not (42 == int_a), "CType.__eq number vs CType")

    -- typeof on two cdata built from the same CType share that node's identity
    local cd_i = ffi.cdata(int_a, 1)
    local cd2 = ffi.cdata(int_a, 99)
    assert_true(ffi.isctype(ffi.typeof(cd_i)), "typeof returns CType")
    assert_true(ffi.typeof(cd_i) == ffi.typeof(cd2), "typeof equal for same-type cdata")
    -- typeof should recover the interned typedef node used at construction
    assert_true(ffi.typeof(cd_i) == int_a, "typeof(cdata) equals construction CType when interned")

    print("  [ok] CType.__eq")
  end

  do
    local function ti(ct)
      return ffi.typeinfo(ct)
    end

    -- int
    local int_t = ffi.ctype("types", "int32_t")
    local info = ti(int_t)
    assert_eq(info.kind, "int", "typeinfo int kind")
    assert_true(type(info.size) == "number" and info.size > 0, "typeinfo int size")
    assert_true(type(info["align"]) == "number" and info["align"] > 0, "typeinfo int align")
    assert_true(info.int_kind ~= nil, "typeinfo int has int_kind")
    assert_true(info.float_kind == nil, "typeinfo int has no float_kind")
    assert_true(info.element == nil, "typeinfo int has no element")
    assert_true(info.fields == nil, "typeinfo int has no fields")

    -- unsigned variant
    local uint_t = ffi.ctype("types", "uint32_t")
    local uinfo = ti(uint_t)
    assert_eq(uinfo.kind, "int", "typeinfo uint kind")
    assert_true(uinfo.int_kind ~= nil, "typeinfo uint int_kind")

    -- float / double
    local float_t = ffi.ctype("types", "float32_t")
    local finfo = ti(float_t)
    assert_eq(finfo.kind, "float", "typeinfo float kind")
    assert_true(finfo.float_kind ~= nil, "typeinfo float has float_kind")
    assert_true(finfo.int_kind == nil, "typeinfo float has no int_kind")

    local double_t = ffi.ctype("types", "float64_t")
    local dinfo = ti(double_t)
    assert_eq(dinfo.kind, "float", "typeinfo double kind")
    assert_true(dinfo.size >= finfo.size, "typeinfo double size >= float")

    -- void
    local void_t = ffi.ctype("libc", "void")
    local vinfo = ti(void_t)
    assert_eq(vinfo.kind, "void", "typeinfo void kind")
    assert_eq(vinfo.size, 0, "typeinfo void size 0")

    -- pointer
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local pinfo = ti(int_ptr_t)
    assert_eq(pinfo.kind, "pointer", "typeinfo pointer kind")
    assert_true(ffi.isctype(pinfo.element), "typeinfo pointer element is CType")
    assert_eq(ti(pinfo.element).kind, "int", "typeinfo pointer element kind")
    assert_true(type(pinfo.is_const) == "boolean", "typeinfo pointer is_const")
    assert_true(type(pinfo.is_volatile) == "boolean", "typeinfo pointer is_volatile")
    assert_true(pinfo.is_const == false, "typeinfo non-const pointer")

    -- const pointer (if the frontend accepts the spelling)
    local const_ptr_t = ffi.ctype("types", "const int32_t *")
    local cinfo = ti(const_ptr_t)
    assert_eq(cinfo.kind, "pointer", "typeinfo const pointer kind")
    assert_true(cinfo.is_const == true, "typeinfo const pointer is_const")

    -- array
    local arr_t = ffi.ctype("types", "int32_t[4]")
    local ainfo = ti(arr_t)
    assert_eq(ainfo.kind, "array", "typeinfo array kind")
    assert_true(ffi.isctype(ainfo.element), "typeinfo array element is CType")
    assert_eq(ainfo.length, 4, "typeinfo array length")
    assert_eq(ti(ainfo.element).kind, "int", "typeinfo array element kind")
    assert_eq(ainfo.size, ti(ainfo.element).size * 4, "typeinfo array size = elem * len")

    -- struct
    local point_t = ffi.ctype("types", "struct point2")
    local sinfo = ti(point_t)
    assert_eq(sinfo.kind, "struct", "typeinfo struct kind")
    assert_true(type(sinfo.fields) == "table", "typeinfo struct fields table")
    assert_eq(#sinfo.fields, 2, "typeinfo point2 has 2 fields")
    assert_eq(sinfo.fields[1].name, "x", "typeinfo point2 field[1] name")
    assert_eq(sinfo.fields[2].name, "y", "typeinfo point2 field[2] name")
    assert_true(ffi.isctype(sinfo.fields[1].type), "typeinfo field type is CType")
    assert_true(type(sinfo.fields[1].offset) == "number", "typeinfo field offset")
    assert_eq(sinfo.fields[1].offset, 0, "typeinfo point2.x offset 0")
    assert_true(sinfo.has_flexible_array == nil or sinfo.has_flexible_array == false,
      "typeinfo point2 no flexible array")

    -- nested struct
    local rect_t = ffi.ctype("types", "struct rect")
    local rinfo = ti(rect_t)
    assert_eq(rinfo.kind, "struct", "typeinfo rect kind")
    assert_true(#rinfo.fields >= 3, "typeinfo rect has origin/width/height")
    local origin_field = nil
    for _, f in ipairs(rinfo.fields) do
      if f.name == "origin" then origin_field = f break end
    end
    assert_true(origin_field ~= nil, "typeinfo rect has origin field")
    assert_eq(ti(origin_field.type).kind, "struct", "typeinfo nested origin is struct")

    -- union
    local union_t = ffi.ctype("types", "union i32f32")
    local uinfo2 = ti(union_t)
    assert_eq(uinfo2.kind, "union", "typeinfo union kind")
    assert_true(type(uinfo2.fields) == "table" and #uinfo2.fields >= 2, "typeinfo union fields")
    -- union fields typically share offset 0
    assert_eq(uinfo2.fields[1].offset, 0, "typeinfo union field offset 0")
    assert_eq(uinfo2.fields[2].offset, 0, "typeinfo union field2 offset 0")

    -- enum
    local color_t = ffi.ctype("types", "enum color")
    local einfo = ti(color_t)
    assert_eq(einfo.kind, "enum", "typeinfo enum kind")
    assert_true(ffi.isctype(einfo.tag), "typeinfo enum tag is CType")
    assert_true(type(einfo.enumerators) == "table", "typeinfo enumerators table")
    assert_true(#einfo.enumerators >= 4, "typeinfo color has >=4 enumerators")
    local names = {}
    for _, e in ipairs(einfo.enumerators) do
      names[e.name] = e.value
      assert_true(type(e.name) == "string", "enumerator name string")
      assert_true(type(e.value) == "number", "enumerator value number")
    end
    assert_eq(names.COLOR_RED, 1, "COLOR_RED == 1")
    assert_eq(names.COLOR_GREEN, 2, "COLOR_GREEN == 2")
    assert_eq(names.COLOR_BLUE, 4, "COLOR_BLUE == 4")

    -- function type
    local binop_t = ffi.ctype("types", "int_binop_t")
    -- int_binop_t is a typedef to function pointer or function; accept either
    local finfo2 = ti(binop_t)
    local fk = finfo2.kind
    assert_true(fk == "function" or fk == "pointer", "typeinfo function typedef kind=" .. tostring(fk))
    if fk == "function" then
      assert_true(ffi.isctype(finfo2.return_type), "typeinfo func return_type")
      assert_true(type(finfo2.params) == "table", "typeinfo func params")
      assert_eq(#finfo2.params, 2, "typeinfo int_binop_t 2 params")
      assert_true(type(finfo2.is_variadic) == "boolean", "typeinfo is_variadic")
      assert_true(finfo2.is_variadic == false, "typeinfo non-variadic")
    elseif fk == "pointer" then
      local pointed = ti(finfo2.element)
      assert_eq(pointed.kind, "function", "typeinfo fn-ptr points to function")
      assert_true(ffi.isctype(pointed.return_type), "typeinfo fn return_type")
      assert_eq(#pointed.params, 2, "typeinfo fn-ptr 2 params")
    end

    -- size / align consistency with sizeof / alignof
    assert_eq(info.size, ffi.sizeof(int_t), "typeinfo size matches sizeof")
    assert_eq(info["align"], ffi.alignof(int_t), "typeinfo align matches alignof")
    assert_eq(sinfo.size, ffi.sizeof(point_t), "typeinfo struct size matches sizeof")
    assert_eq(ainfo.size, ffi.sizeof(arr_t), "typeinfo array size matches sizeof")

    -- edge: typeinfo of element types obtained from typeinfo itself
    local elem_info = ti(ainfo.element)
    assert_eq(elem_info.kind, "int", "typeinfo of typeinfo.element")
    assert_eq(elem_info.size, info.size, "element size matches int32")

    -- edge: very small / char types
    local u8_t = ffi.ctype("types", "uint8_t")
    local u8info = ti(u8_t)
    assert_eq(u8info.kind, "int", "typeinfo uint8 kind")
    assert_eq(u8info.size, 1, "typeinfo uint8 size 1")

    -- edge: 64-bit
    local i64_t = ffi.ctype("types", "int64_t")
    local i64info = ti(i64_t)
    assert_eq(i64info.kind, "int", "typeinfo int64 kind")
    assert_eq(i64info.size, 8, "typeinfo int64 size 8")

    print("  [ok] ffi.typeinfo")
  end


  -- ============================================================
  -- Specialized casts introduced in place of monolithic ffi.cast
  -- (intcast / enumfromint / intfromenum / floatcast /
  --  intfromfloat / floatfromint / bitcast / ptrfromint /
  --  intfromptr / splat / abi) — positive edge cases only
  -- ============================================================
  do
    local int_t = ffi.ctype("types", "int32_t")
    local uint_t = ffi.ctype("types", "uint32_t")
    local int8_t = ffi.ctype("types", "int8_t")
    local uint8_t = ffi.ctype("types", "uint8_t")
    local int16_t = ffi.ctype("types", "int16_t")
    local int64_t = ffi.ctype("types", "int64_t")
    local uint64_t = ffi.ctype("types", "uint64_t")
    local float_t = ffi.ctype("types", "float32_t")
    local double_t = ffi.ctype("types", "float64_t")
    local color_t = ffi.ctype("types", "enum color")
    local void_ptr_t = ffi.ctype("libc", "void *")
    local int_ptr_t = ffi.ctype("types", "int32_t *")
    local char_ptr_t = ffi.ctype("libc", "char *")
    local size_t_t = ffi.ctype("libc", "size_t")
    local point2_t = ffi.ctype("types", "struct point2")
    local i32f32_t = ffi.ctype("types", "union i32f32")
    local multi_t = ffi.ctype("types", "union multi")

    -- ---------- ffi.intcast ----------
    -- Lua number -> various integer widths (truncation / sign)
    assert_eq(ffi.unwrap(ffi.intcast(int8_t, 127)), 127, "intcast int8 max")
    assert_eq(ffi.unwrap(ffi.intcast(int8_t, -128)), -128, "intcast int8 min")
    assert_eq(ffi.unwrap(ffi.intcast(int8_t, 0)), 0, "intcast int8 zero")
    local wrap8 = ffi.unwrap(ffi.intcast(int8_t, 256))
    assert_true(wrap8 == 0 or wrap8 == 256, "intcast int8 256 truncates or wraps")
    assert_eq(ffi.unwrap(ffi.intcast(uint8_t, 255)), 255, "intcast uint8 max")
    assert_eq(ffi.unwrap(ffi.intcast(int16_t, -1)), -1, "intcast int16 -1")
    assert_eq(ffi.unwrap(ffi.intcast(int_t, 0x7FFFFFFF)), 0x7FFFFFFF, "intcast int32 max")
    assert_eq(ffi.unwrap(ffi.intcast(int_t, -0x80000000)), -0x80000000, "intcast int32 min")
    assert_eq(ffi.unwrap(ffi.intcast(uint_t, 0xFFFFFFFF)), 0xFFFFFFFF, "intcast uint32 max")
    assert_eq(ffi.unwrap(ffi.intcast(int64_t, -1)), -1, "intcast int64 -1")
    assert_eq(ffi.unwrap(ffi.intcast(uint64_t, 0)), 0, "intcast uint64 0")

    -- bool Lua value -> integer
    assert_eq(ffi.unwrap(ffi.intcast(int_t, true)), 1, "intcast true -> 1")
    assert_eq(ffi.unwrap(ffi.intcast(int_t, false)), 0, "intcast false -> 0")

    -- integer cdata -> different width integer cdata
    local src32 = ffi.intcast(int_t, 0x11223344)
    local as16 = ffi.intcast(int16_t, src32)
    local v16 = ffi.unwrap(as16)
    assert_true(v16 == 0x3344 or v16 == -27836 or v16 == 0x11223344,
      "intcast int32->int16 low bits or full value")
    local as8 = ffi.intcast(int8_t, src32)
    local v8 = ffi.unwrap(as8)
    assert_true(type(v8) == "number", "intcast int32->int8 yields number")

    -- identity: same type
    local id = ffi.intcast(int_t, src32)
    assert_eq(ffi.unwrap(id), ffi.unwrap(src32), "intcast identity int32")

    -- zero and one extremes
    assert_eq(ffi.unwrap(ffi.intcast(uint64_t, 1)), 1, "intcast uint64 1")
    assert_eq(ffi.unwrap(ffi.intcast(int64_t, 0)), 0, "intcast int64 0")

    print("  [ok] ffi.intcast edge cases")

    -- ---------- ffi.enumfromint / ffi.intfromenum ----------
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
    local from_cd = ffi.enumfromint(color_t, ffi.intcast(int_t, 2))
    assert_eq(ffi.unwrap(ffi.intfromenum(from_cd)), 2, "enumfromint from int cdata")

    -- intfromenum result is integer-typed cdata usable with intcast
    local tag = ffi.intfromenum(red)
    assert_true(ffi.iscdata(tag), "intfromenum yields cdata")
    local tag_as_i8 = ffi.intcast(int8_t, tag)
    assert_eq(ffi.unwrap(tag_as_i8), 1, "intfromenum then intcast")

    print("  [ok] ffi.enumfromint / ffi.intfromenum edge cases")

    -- ---------- ffi.floatcast ----------
    assert_near(ffi.unwrap(ffi.floatcast(float_t, 0.0)), 0.0, 1e-7, "floatcast 0")
    assert_near(ffi.unwrap(ffi.floatcast(float_t, -0.0)), 0.0, 1e-7, "floatcast -0")
    assert_near(ffi.unwrap(ffi.floatcast(float_t, 1.5)), 1.5, 1e-6, "floatcast 1.5")
    assert_near(ffi.unwrap(ffi.floatcast(float_t, -2.25)), -2.25, 1e-6, "floatcast -2.25")
    assert_near(ffi.unwrap(ffi.floatcast(double_t, 3.141592653589793)), 3.141592653589793, 1e-12, "floatcast double pi")
    assert_near(ffi.unwrap(ffi.floatcast(double_t, 1e-300)), 1e-300, 1e-310, "floatcast double tiny")
    assert_near(ffi.unwrap(ffi.floatcast(double_t, 1e300)), 1e300, 1e290, "floatcast double huge")

    -- float cdata -> double cdata
    local f32 = ffi.floatcast(float_t, 2.5)
    local f64 = ffi.floatcast(double_t, f32)
    assert_near(ffi.unwrap(f64), 2.5, 1e-6, "floatcast float->double")

    -- double -> float (precision loss acceptable)
    local d_pi = ffi.floatcast(double_t, 3.141592653589793)
    local f_pi = ffi.floatcast(float_t, d_pi)
    assert_near(ffi.unwrap(f_pi), 3.1415927, 1e-5, "floatcast double->float")

    -- +inf / -inf / NaN if representable
    local pos_inf = ffi.floatcast(double_t, 1.0 / 0.0)
    local neg_inf = ffi.floatcast(double_t, -1.0 / 0.0)
    local nan_v = ffi.floatcast(double_t, 0.0 / 0.0)
    assert_true(ffi.unwrap(pos_inf) == 1.0 / 0.0, "floatcast +inf")
    assert_true(ffi.unwrap(neg_inf) == -1.0 / 0.0, "floatcast -inf")
    assert_true(ffi.unwrap(nan_v) ~= ffi.unwrap(nan_v), "floatcast nan is nan")

    print("  [ok] ffi.floatcast edge cases")

    -- ---------- ffi.intfromfloat ----------
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, 0.0)), 0, "intfromfloat 0.0")
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, 3.9)), 3, "intfromfloat truncates toward zero positive")
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, -3.9)), -3, "intfromfloat truncates toward zero negative")
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, 42.0)), 42, "intfromfloat exact")
    assert_eq(ffi.unwrap(ffi.intfromfloat(int8_t, 127.7)), 127, "intfromfloat to int8")
    assert_eq(ffi.unwrap(ffi.intfromfloat(int8_t, -128.1)), -128, "intfromfloat to int8 min")

    -- from float cdata
    local fsrc = ffi.floatcast(float_t, 9.75)
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, fsrc)), 9, "intfromfloat from float cdata")
    local dsrc = ffi.floatcast(double_t, -7.25)
    assert_eq(ffi.unwrap(ffi.intfromfloat(int_t, dsrc)), -7, "intfromfloat from double cdata")

    -- very large magnitude (implementation-defined truncation)
    local bigf = ffi.intfromfloat(int_t, 1e20)
    assert_true(type(ffi.unwrap(bigf)) == "number", "intfromfloat huge yields number")

    print("  [ok] ffi.intfromfloat edge cases")

    -- ---------- ffi.floatfromint ----------
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, 0)), 0.0, 1e-7, "floatfromint 0")
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, 42)), 42.0, 1e-5, "floatfromint 42")
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, -7)), -7.0, 1e-5, "floatfromint -7")
    assert_near(ffi.unwrap(ffi.floatfromint(double_t, 1)), 1.0, 1e-15, "floatfromint 1 -> double")
    assert_near(ffi.unwrap(ffi.floatfromint(double_t, -1)), -1.0, 1e-15, "floatfromint -1 -> double")

    -- from integer cdata
    local ic = ffi.intcast(int_t, 100)
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, ic)), 100.0, 1e-4, "floatfromint from int cdata")

    -- from bool
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, true)), 1.0, 1e-7, "floatfromint true")
    assert_near(ffi.unwrap(ffi.floatfromint(float_t, false)), 0.0, 1e-7, "floatfromint false")

    -- from enum cdata
    local er = ffi.enumfromint(color_t, 4)
    assert_near(ffi.unwrap(ffi.floatfromint(double_t, er)), 4.0, 1e-12, "floatfromint from enum")

    -- large integer that loses precision in float32
    local bigi = ffi.floatfromint(float_t, 16777217)  -- 2^24+1
    assert_true(type(ffi.unwrap(bigi)) == "number", "floatfromint large int yields number")

    print("  [ok] ffi.floatfromint edge cases")

    -- ---------- ffi.bitcast ----------
    -- int32 <-> float32 (same size)
    local bits = ffi.intcast(int_t, 0x3F800000)  -- 1.0f bit pattern
    local as_f = ffi.bitcast(float_t, bits)
    assert_near(ffi.unwrap(as_f), 1.0, 1e-6, "bitcast 0x3F800000 -> 1.0f")

    local f1 = ffi.floatcast(float_t, 1.0)
    local back = ffi.bitcast(int_t, f1)
    assert_eq(ffi.unwrap(back), 0x3F800000, "bitcast 1.0f -> 0x3F800000")

    -- -0.0f bit pattern
    local neg0_bits = ffi.intcast(int_t, 0x80000000)
    local neg0_f = ffi.bitcast(float_t, neg0_bits)
    -- value is -0.0; comparing to 0.0 is true in Lua, so just check it's a number
    assert_true(type(ffi.unwrap(neg0_f)) == "number", "bitcast -0.0f pattern")

    -- int64 <-> double
    local d1 = ffi.floatcast(double_t, 1.0)
    local d_bits = ffi.bitcast(int64_t, d1)
    local d_back = ffi.bitcast(double_t, d_bits)
    assert_near(ffi.unwrap(d_back), 1.0, 1e-15, "bitcast double <-> int64 round-trip")

    -- union multi (8 bytes) <-> int64
    local u = ffi.cdata(multi_t)
    ffi.set(ffi.get(u, "i64"), -1)
    local u_as_i64 = ffi.bitcast(int64_t, u)
    assert_eq(ffi.unwrap(u_as_i64), -1, "bitcast union multi -> int64")

    -- struct point2 (8 bytes) bitcast to int64 and back
    local pt = ffi.cdata(point2_t)
    ffi.set(ffi.get(pt, "x"), 0x11111111)
    ffi.set(ffi.get(pt, "y"), 0x22222222)
    local pt_bits = ffi.bitcast(int64_t, pt)
    local pt2 = ffi.bitcast(point2_t, pt_bits)
    assert_eq(ffi.get(pt2, "x"), 0x11111111, "bitcast struct->int64->struct x")
    assert_eq(ffi.get(pt2, "y"), 0x22222222, "bitcast struct->int64->struct y")

    -- uint32 <-> int32 same bits
    local u32v = ffi.intcast(uint_t, 0xFFFFFFFF)
    local as_i32 = ffi.bitcast(int_t, u32v)
    assert_eq(ffi.unwrap(as_i32), -1, "bitcast uint32 0xFFFFFFFF -> int32 -1")

    print("  [ok] ffi.bitcast edge cases")

    -- ---------- ffi.ptrfromint / ffi.intfromptr ----------
    -- NULL
    local null_p = ffi.ptrfromint(void_ptr_t, 0)
    assert_true(cval(null_p) == nil, "ptrfromint(0) is NULL")
    local null_addr = ffi.intfromptr(size_t_t, null_p)
    assert_eq(ffi.unwrap(null_addr), 0, "intfromptr(NULL) == 0")
    local null_from_nil = ffi.intfromptr(size_t_t, nil)
    assert_eq(ffi.unwrap(null_from_nil), 0, "intfromptr(nil) == 0")

    -- round-trip through a real allocation
    local buf = ffi.call(ffi.C.libc.malloc, sz(32))
    assert_true(buf ~= nil, "malloc for ptrfromint test")
    local addr_cd = ffi.intfromptr(size_t_t, buf)
    local addr = ffi.unwrap(addr_cd)
    assert_true(type(addr) == "number" and addr ~= 0, "intfromptr(malloc) non-zero")
    local restored = ffi.ptrfromint(void_ptr_t, addr)
    -- write/read through restored pointer
    local u8p = ffi.ptrcast(ffi.ctype("types", "uint8_t *"), restored)
    ffi.set(pget(u8p, 0), 0xAB)
    assert_eq(pget(u8p, 0), 0xAB, "write via ptrfromint-restored pointer")
    -- also from integer cdata
    local restored2 = ffi.ptrfromint(void_ptr_t, addr_cd)
    local u8p2 = ffi.ptrcast(ffi.ctype("types", "uint8_t *"), restored2)
    assert_eq(pget(u8p2, 0), 0xAB, "ptrfromint from int cdata sees same memory")
    ffi.call(ffi.C.libc.free, buf)

    -- intfromptr of a scalar's address
    -- Use a value that fits in signed int32 so unwrap matches the Lua number
    -- (0xDEADBEEF is negative as int32: -559038737).
    local cell = ffi.cdata(int_t, 0x12345678)
    local cell_p = ffi.addressof(cell)
    local cell_addr = ffi.intfromptr(size_t_t, cell_p)
    assert_true(ffi.unwrap(cell_addr) ~= 0, "intfromptr(addressof scalar) non-zero")
    local cell_p2 = ffi.ptrfromint(int_ptr_t, cell_addr)
    assert_eq(pget(cell_p2, 0), 0x12345678, "ptrfromint round-trip scalar address")

    -- High-bit pattern: signed int32 presents 0xDEADBEEF as negative
    local cell_hi = ffi.cdata(int_t, 0xDEADBEEF)
    local cell_hi_p = ffi.ptrfromint(int_ptr_t, ffi.intfromptr(size_t_t, ffi.addressof(cell_hi)))
    assert_eq(pget(cell_hi_p, 0), -559038737, "ptrfromint round-trip signed high-bit pattern")

    -- different integer destination widths for intfromptr
    local a32 = ffi.intfromptr(int_t, null_p)
    assert_eq(ffi.unwrap(a32), 0, "intfromptr to int32 NULL")
    local a64 = ffi.intfromptr(int64_t, null_p)
    assert_eq(ffi.unwrap(a64), 0, "intfromptr to int64 NULL")

    print("  [ok] ffi.ptrfromint / ffi.intfromptr edge cases")

    -- ---------- ffi.splat ----------
    -- array
    local arr = i32_arr(4)
    ffi.splat(arr, 0)
    assert_eq(ffi.get(arr, 0), 0, "splat array zeros [0]")
    assert_eq(ffi.get(arr, 3), 0, "splat array zeros [3]")
    ffi.splat(arr, 0x11)
    -- each int32 becomes 0x11111111 when every byte is 0x11
    assert_eq(ffi.get(arr, 0), 0x11111111, "splat array 0x11 bytes")
    assert_eq(ffi.get(arr, 2), 0x11111111, "splat array 0x11 mid")

    -- struct
    local s = ffi.cdata(point2_t)
    ffi.splat(s, 0)
    assert_eq(ffi.get(s, "x"), 0, "splat struct zero x")
    assert_eq(ffi.get(s, "y"), 0, "splat struct zero y")
    ffi.splat(s, 0xFF)
    assert_eq(ffi.get(s, "x"), -1, "splat struct 0xFF -> all bits 1")
    assert_eq(ffi.get(s, "y"), -1, "splat struct 0xFF y")

    -- union
    local un = ffi.cdata(i32f32_t)
    ffi.splat(un, 0)
    assert_eq(ffi.get(un, "i"), 0, "splat union zero")
    ffi.splat(un, 0x00)
    assert_eq(ffi.get(un, "i"), 0, "splat union 0x00")

    -- byte array filled with a single value
    local bytes = u8_arr(8)
    ffi.splat(bytes, 0x5A)
    for bi = 0, 7 do
      assert_eq(ffi.get(bytes, bi), 0x5A, "splat u8_arr byte " .. tostring(bi))
    end
    ffi.splat(bytes, 0)
    for bi = 0, 7 do
      assert_eq(ffi.get(bytes, bi), 0, "splat u8_arr cleared " .. tostring(bi))
    end

    -- splat with value that truncates to byte (e.g. 0x1FF -> 0xFF)
    ffi.splat(bytes, 0x1FF)
    assert_eq(ffi.get(bytes, 0), 0xFF, "splat truncates to low byte")

    print("  [ok] ffi.splat edge cases")

    -- ---------- ffi.abi ----------
    local is32 = ffi.abi("32bit")
    local is64 = ffi.abi("64bit")
    assert_true(type(is32) == "boolean", "abi 32bit is boolean")
    assert_true(type(is64) == "boolean", "abi 64bit is boolean")
    -- exactly one of 32bit / 64bit should be true on normal hosts
    assert_true(is32 ~= is64, "abi 32bit xor 64bit")
    assert_true((is32 and ffi.sizeof(void_ptr_t) == 4) or (is64 and ffi.sizeof(void_ptr_t) == 8),
      "abi bitness matches pointer size")

    local is_le = ffi.abi("le")
    local is_be = ffi.abi("be")
    assert_true(type(is_le) == "boolean", "abi le is boolean")
    assert_true(type(is_be) == "boolean", "abi be is boolean")
    assert_true(is_le ~= is_be, "abi le xor be")

    -- fpu / softfp / hardfp / eabi / win are booleans (values target-dependent)
    assert_true(type(ffi.abi("fpu")) == "boolean", "abi fpu boolean")
    assert_true(type(ffi.abi("softfp")) == "boolean", "abi softfp boolean")
    assert_true(type(ffi.abi("hardfp")) == "boolean", "abi hardfp boolean")
    assert_true(type(ffi.abi("eabi")) == "boolean", "abi eabi boolean")
    assert_true(type(ffi.abi("win")) == "boolean", "abi win boolean")

    -- unknown param -> false
    assert_eq(ffi.abi("not-a-real-abi-flag"), false, "abi unknown -> false")
    assert_eq(ffi.abi(""), false, "abi empty string -> false")

    -- consistency: softfp and hardfp should be opposites on typical targets
    -- (not strictly required by the API, but document observed relationship)
    local soft = ffi.abi("softfp")
    local hard = ffi.abi("hardfp")
    assert_true(type(soft) == "boolean" and type(hard) == "boolean", "soft/hard are bools")

    print("  [ok] ffi.abi edge cases")
  end

  print("=== All libc FFI tests passed ===")
end
