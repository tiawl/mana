mana.ffi.namespace("libc")
mana.ffi.cdef("libc", [[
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

  typedef int *errno_loc_t;

  errno_loc_t __errno_location(void);
  char *strerror(int errnum);

  int open(const char *pathname, int flags, ...);
  int close(int fd);
  ssize_t read(int fd, void *buf, size_t count);
  int access(const char *pathname, int mode);
]])
mana.ffi.bind("libc")

mana.ffi.namespace("libm")
mana.ffi.cdef("libm", [[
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
mana.ffi.load("libm", "libm.so.6")

mana.ffi.namespace("types")
mana.ffi.cdef("types", [[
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

  typedef enum color color_t;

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

  struct flex_i32 {
    int32_t len;
    int32_t data[];
  };

  typedef int32_t int_array[];
  typedef int32_t int_rows[][10];

  typedef int (*int_func_t)(int);
  typedef int (*variadic_func_t)(const char *, ...);
  typedef void (*void_func_t)(void);
  typedef double (*double_func_t)(double);
  typedef struct point2 (*point2_func_t)(int, int);
  typedef void (*enum_cb_t)(enum color);
  typedef int (*enum_ret_cb_t)(enum color);
  typedef void (*fn_arg_cb_t)(int (*fp)(int));
]])

mana.ffi.namespace("vectors")
mana.ffi.cdef("vectors", [[
  typedef int int32_t;
  typedef float float32_t;

  typedef int32_t v4si __attribute__((vector_size(16)));
  typedef float32_t v4sf __attribute__((vector_size(16)));
  typedef int32_t v8si __attribute__((vector_size(32)));
]])

-- Convert scalar CData to a plain Lua value using the split unwrap API.
-- Tries number_from_int, number_from_float, bool_from_int, nil_from_nullptr in turn.
function cval(x)
  if x == nil then return nil end
  if type(x) ~= "userdata" then return x end
  local ok, val = pcall(mana.ffi.number_from_int, x)
  if ok then return val end
  ok, val = pcall(mana.ffi.number_from_float, x)
  if ok then return val end
  ok, val = pcall(mana.ffi.bool_from_int, x)
  if ok then return val end
  ok, val = pcall(mana.ffi.nil_from_nullptr, x)
  if ok then return val end
  return x
end

-- Preserve errno across the diagnostic write: io.stderr:write() (a C library
-- call) can clobber the thread-local errno on some libcs even on the success
-- path; tests that check errno after an assert would then see 0 instead of
-- the value left by a prior FFI call.
local function with_errno_preserved(fn)
  local saved = nil
  if mana and mana.ffi and mana.ffi.C and mana.ffi.C.libc and mana.ffi.C.libc.__errno_location then
    local ok, p = pcall(mana.ffi.call, mana.ffi.C.libc.__errno_location)
    if ok and p ~= nil then
      local ok2, v = pcall(function() return cval(mana.ffi.ptr_deref(p)) end)
      if ok2 then saved = v end
    end
  end
  fn()
  if saved ~= nil and mana and mana.ffi and mana.ffi.C and mana.ffi.C.libc and mana.ffi.C.libc.__errno_location then
    local ok, p = pcall(mana.ffi.call, mana.ffi.C.libc.__errno_location)
    if ok and p ~= nil and ch then
      pcall(mana.ffi.ptr_new_deref, p, ch(saved))
    end
  end
end

function assert_eq(actual, expected, msg)
  actual = cval(actual)
  expected = cval(expected)
  if actual ~= expected then
    error(string.format("FAIL: %s  (got %s, expected %s)", msg or "assertion", tostring(actual), tostring(expected)))
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] %s\n", msg))
  end)
end

function assert_true(cond, msg)
  if not cond then
    error("FAIL: " .. (msg or "condition was false"))
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] %s\n", msg))
  end)
end

function assert_near(actual, expected, eps, msg)
  actual = cval(actual)
  expected = cval(expected)
  if math.abs(actual - expected) >= eps then
    error(string.format("FAIL: %s  (got %s, expected ~%s)", msg or "assertion", tostring(actual), tostring(expected)))
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] %s\n", msg))
  end)
end

function assert_nil(val, msg)
  val = cval(val)
  if val ~= nil then
    error(string.format("FAIL: %s  (expected nil, got %s)", msg or "assertion", tostring(val)))
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] %s\n", msg))
  end)
end

function assert_i64_eq(actual, expected, msg)
  assert_true(mana.ffi.int64_eq(actual, expected) == true, msg)
end

function assert_u64_eq(actual, expected, msg)
  assert_true(mana.ffi.uint64_eq(actual, expected) == true, msg)
end

-- Assert all four int lanes of a v4si.
function assert_v4si(v, a, b, c, d, msg)
  assert_eq(mana.ffi.vec_index(v, 0), a, (msg or "v4si") .. "[0]")
  assert_eq(mana.ffi.vec_index(v, 1), b, (msg or "v4si") .. "[1]")
  assert_eq(mana.ffi.vec_index(v, 2), c, (msg or "v4si") .. "[2]")
  assert_eq(mana.ffi.vec_index(v, 3), d, (msg or "v4si") .. "[3]")
end

-- Assert all four float lanes of a v4sf (eps default 1e-5).
function assert_v4sf(v, a, b, c, d, msg, eps)
  eps = eps or 1e-5
  assert_near(mana.ffi.vec_index(v, 0), a, eps, (msg or "v4sf") .. "[0]")
  assert_near(mana.ffi.vec_index(v, 1), b, eps, (msg or "v4sf") .. "[1]")
  assert_near(mana.ffi.vec_index(v, 2), c, eps, (msg or "v4sf") .. "[2]")
  assert_near(mana.ffi.vec_index(v, 3), d, eps, (msg or "v4sf") .. "[3]")
end

function starts_with(s, prefix)
  return type(s) == "string" and s:sub(1, #prefix) == prefix
end

function contains(s, sub)
  return type(s) == "string" and s:find(sub, 1, true) ~= nil
end

function assert_match(s, pat, msg)
  if type(s) ~= "string" then
    error(string.format("FAIL: %s (expected string, got %s)", msg or "assert_match", type(s)))
  end
  if s:find(pat) == nil then
    error(string.format("FAIL: %s  (got %q, pattern %s)", msg or "assert_match", s, pat))
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] %s\n", msg))
  end)
end

function assert_fails(err_id, fn, ...)
  local ok, err
  if type(fn) == "userdata" then
    ok, err = pcall(mana.ffi.call, fn, ...)
  else
    ok, err = pcall(fn, ...)
  end
  if ok then
    error("expected failure " .. tostring(err_id) .. " but call succeeded")
  end
  local got = tostring(err)
  if got ~= err_id then
    error("expected failure with " .. err_id .. " but got " .. got)
  end
  with_errno_preserved(function()
    io.stderr:write(string.format("  [ok] fails with %s\n", err_id))
  end)
end

bool_t = mana.ffi.ctype("libc", "_Bool")
char_t = mana.ffi.ctype("libc", "char")
int_t = mana.ffi.ctype("libc", "int")
long_t = mana.ffi.ctype("libc", "long");
llong_t = mana.ffi.ctype("libc", "long long")
uint_t = mana.ffi.ctype("libc", "unsigned int")
ulong_t = mana.ffi.ctype("libc", "unsigned long")
ullong_t = mana.ffi.ctype("libc", "unsigned long long")
float_t = mana.ffi.ctype("libc", "float")
double_t = mana.ffi.ctype("libc", "double")
ldouble_t = mana.ffi.ctype("libc", "long double")
size_t = mana.ffi.ctype("libc", "size_t")
void_t = mana.ffi.ctype("libc", "void")

int8_t = mana.ffi.ctype("types", "int8_t")
int16_t = mana.ffi.ctype("types", "int16_t")
int32_t = mana.ffi.ctype("types", "int32_t")
int64_t = mana.ffi.ctype("types", "int64_t")
uint8_t = mana.ffi.ctype("types", "uint8_t")
uint16_t = mana.ffi.ctype("types", "uint16_t")
uint32_t = mana.ffi.ctype("types", "uint32_t")
uint64_t = mana.ffi.ctype("types", "uint64_t")
float32_t = mana.ffi.ctype("types", "float32_t")
float64_t = mana.ffi.ctype("types", "float64_t")

function i(n) return mana.ffi.int_cast(int_t, n) end
function l(n) return mana.ffi.int_cast(long_t, n) end
function ll(n) return mana.ffi.int_cast(llong_t, n) end
function u(n) return mana.ffi.int_cast(uint_t, n) end
function ul(n) return mana.ffi.int_cast(ulong_t, n) end
function ull(n) return mana.ffi.int_cast(ullong_t, n) end
function f(n) return mana.ffi.float_cast(float_t, n) end
function d(n) return mana.ffi.float_cast(double_t, n) end
function ld(n) return mana.ffi.float_cast(ldouble_t, n) end
function sz(n) return mana.ffi.int_cast(size_t, n) end
function ch(n) return mana.ffi.int_cast(char_t, n) end
function u8(n) return mana.ffi.int_cast(uint8_t, n) end
function i8(n) return mana.ffi.int_cast(int8_t, n) end
function i16(n) return mana.ffi.int_cast(int16_t, n) end
function i32(n) return mana.ffi.int_cast(int32_t, n) end
function u32(n) return mana.ffi.int_cast(uint32_t, n) end
function f32(n) return mana.ffi.float_cast(float32_t, n) end
function i64(n) return mana.ffi.int_cast(int64_t, n) end
function u64(n) return mana.ffi.int_cast(uint64_t, n) end
function f64(n) return mana.ffi.float_cast(float64_t, n) end
function bool(b) if b then return mana.ffi.int_cast(bool_t, 1) else return mana.ffi.int_cast(bool_t, 0) end end

char_ptr_t = mana.ffi.ctype("libc", "char *")
char_ptr2_t = mana.ffi.ctype("libc", "char **")
uchar_ptr_t = mana.ffi.ctype("libc", "unsigned char *")
int32_ptr_t = mana.ffi.ctype("types", "int32_t *")
int32_ptr2_t = mana.ffi.ctype("types", "int32_t **")
int32_ptr3_t = mana.ffi.ctype("types", "int32_t ***")
int32_ptr4_t = mana.ffi.ctype("types", "int32_t ****")
uint8_ptr_t = mana.ffi.ctype("types", "uint8_t *")
float32_ptr_t = mana.ffi.ctype("types", "float32_t *")
void_ptr_t = mana.ffi.ctype("libc", "void *")
void_ptr2_t = mana.ffi.ctype("libc", "void **")
void_ptr3_t = mana.ffi.ctype("libc", "void ***")

time_t = mana.ffi.ctype("libc", "time_t")
timespec_t = mana.ffi.ctype("libc", "struct timespec")
timeval_t = mana.ffi.ctype("libc", "struct timeval")
sigval_t = mana.ffi.ctype("libc", "union sigval")
point2_t = mana.ffi.ctype("types", "struct point2")
rect_t = mana.ffi.ctype("types", "struct rect")
nested_t = mana.ffi.ctype("types", "struct nested")
i32f32_t = mana.ffi.ctype("types", "union i32f32")
multi_t = mana.ffi.ctype("types", "union multi")
color_t = mana.ffi.ctype("types", "enum color")
packed_t = mana.ffi.ctype("types", "struct packed_like")
with_array_t = mana.ffi.ctype("types", "struct with_array")
with_ptr_t = mana.ffi.ctype("types", "struct with_ptr")

div_t = mana.ffi.ctype("libc", "div_t")
ldiv_t = mana.ffi.ctype("libc", "ldiv_t")
lldiv_t = mana.ffi.ctype("libc", "lldiv_t")

-- Padding edge-case ctypes
pad_char_int_t = mana.ffi.ctype("types", "struct pad_char_int")
pad_char_ptr_t = mana.ffi.ctype("types", "struct pad_char_ptr")
pad_trailing_t = mana.ffi.ctype("types", "struct pad_trailing")
pad_two_chars_t = mana.ffi.ctype("types", "struct pad_two_chars")
pad_char_short_int_t = mana.ffi.ctype("types", "struct pad_char_short_int")
pad_nested_inner_t = mana.ffi.ctype("types", "struct pad_nested_inner")
pad_nested_outer_t = mana.ffi.ctype("types", "struct pad_nested_outer")
pad_only_char_t = mana.ffi.ctype("types", "struct pad_only_char")
pad_union_small_t = mana.ffi.ctype("types", "union pad_union_small")
pad_union_char_int_t = mana.ffi.ctype("types", "union pad_union_char_int")
pad_array_member_t = mana.ffi.ctype("types", "struct pad_array_member")

ptr_size = mana.ffi.static_size_of(void_ptr_t)
size_t_size = mana.ffi.static_size_of(size_t)
long_size = mana.ffi.static_size_of(long_t)
time_t_size = mana.ffi.static_size_of(time_t)

-- int_binop_t is a typedef to function pointer or function; accept either
binop_t = mana.ffi.ctype("types", "int_binop_t")
compar_t = mana.ffi.ctype("types", "compar_t")

v4si_t = mana.ffi.ctype("vectors", "v4si")
v4sf_t = mana.ffi.ctype("vectors", "v4sf")
v8si_t = mana.ffi.ctype("vectors", "v8si")

-- Fixed-size char array initialized from a Lua string (NUL-terminated when
-- capacity allows), returned as a pointer via mana.ffi.address_of (no array decay).
-- Backing arrays are retained so the pointer stays valid for the suite.
-- mana.ffi.cdata no longer accepts a string initializer; fill byte-by-byte via set.
local _cstr_keep = {}
function cstr(s)
  local n = #s + 1
  local ct = mana.ffi.ctype("libc", "char[" .. tostring(n) .. "]")
  local arr = mana.ffi.cdata(ct)
  for i = 1, #s do
    mana.ffi.arr_new_index(arr, i - 1, ch(string.byte(s, i)))
  end
  mana.ffi.arr_new_index(arr, #s, ch(0))
  _cstr_keep[#_cstr_keep + 1] = arr
  return mana.ffi.address_of(arr)
end

-- Array of element type string in namespace with length n, optional init.
-- init may be a table (arr_from_table), a string (byte fill for char/uint8),
-- a CData scalar (written to element 0), a Lua number (boxed by the typed
-- wrappers below), or nil (zeroed allocation).
-- arr_new_index requires CData values; callers must not pass plain Lua numbers
-- here unless a typed wrapper boxes them first.
local function arr_ns(ns, type_str, n, init, box)
  local ct = mana.ffi.ctype(ns, type_str .. "[" .. tostring(n) .. "]")
  if init == nil then
    return mana.ffi.cdata(ct)
  end
  if type(init) == "table" then
    return mana.ffi.arr_from_table(ct, init)
  end
  local arr = mana.ffi.cdata(ct)
  if type(init) == "string" then
    local lim = math.min(#init, n)
    for i = 1, lim do
      local b = string.byte(init, i)
      mana.ffi.arr_new_index(arr, i - 1, box(b))
    end
    if lim < n then
      mana.ffi.arr_new_index(arr, lim, box(0))
    end
    return arr
  end
  -- scalar: write into first element (must be CData after boxing)
  if type(init) == "number" then
    if not box then error("arr_ns: numeric init requires a box function") end
    init = box(init)
  end
  mana.ffi.arr_new_index(arr, 0, init)
  return arr
end

function char_arr(n, init)
  return arr_ns("libc", "char", n, init, ch)
end

function u8_arr(n, init)
  return arr_ns("types", "uint8_t", n, init, u8)
end

function i32_arr(n, init)
  return arr_ns("types", "int32_t", n, init, i32)
end

function i64_arr(n, init)
  return arr_ns("types", "int64_t", n, init, i64)
end

-- Element at index 0: arrays/vectors via mana.ffi.arr_index, pointers via mana.ffi.ptr_deref only.
local function first_elem(x)
  local ok, v = pcall(function() return mana.ffi.arr_index(x, 0) end)
  if ok then return v end
  return mana.ffi.ptr_deref(x)
end

local function ptr_as_pointer(p)
  return mana.ffi.address_of(first_elem(p))
end

local function ptr_addr(p)
  return cval(mana.ffi.int_cast(size_t, ptr_as_pointer(p)))
end

function ptr_add(p, n)
  local base = ptr_as_pointer(p)
  return mana.ffi.ptr_add(base, n)
end

function ptr_sub(p, n)
  local base = ptr_as_pointer(p)
  return mana.ffi.ptr_sub(base, n)
end

function ptr_diff(a, b)
  local pa = ptr_as_pointer(a)
  local pb = ptr_as_pointer(b)
  return mana.ffi.ptr_diff(pa, pb)
end

-- Pointer element access (replaces indexing on pointer cdata).
function pget(p, i)
  i = i or 0
  if i == 0 then return mana.ffi.ptr_deref(p) end
  return mana.ffi.ptr_deref(ptr_add(p, i))
end

function pset(p, i, v)
  i = i or 0
  if i == 0 then
    mana.ffi.ptr_new_deref(p, v)
    return
  end
  mana.ffi.ptr_new_deref(ptr_add(p, i), v)
end

-- Parse decimal strings into 64-bit cdata via libc (exact full range).
function i64_from_str(s)
  local endptr = mana.ffi.cdata(mana.ffi.ctype("libc", "char *[1]"))
  local v = mana.ffi.call(mana.ffi.C.libc.strtoll, cstr(s), mana.ffi.address_of(endptr), i(10))
  assert_true(v ~= nil, "strtoll(" .. s .. ") non-nil")
  if type(v) == "userdata" then
    return i64(v)
  end
  return i64(v)
end

function u64_from_str(s)
  local endptr = mana.ffi.cdata(mana.ffi.ctype("libc", "char *[1]"))
  local v = mana.ffi.call(mana.ffi.C.libc.strtoull, cstr(s), mana.ffi.address_of(endptr), i(10))
  assert_true(v ~= nil, "strtoull(" .. s .. ") non-nil")
  if type(v) == "userdata" then
    return u64(v)
  end
  return u64(v)
end

-- Allocate a flexible-array struct over an explicit byte buffer.
-- (Alternatively mana.ffi.cdata(vls_ct, nelem) sizes the flexible tail directly.)
function vls_new(ns, type_str, n, elem_size)
  local ct = mana.ffi.ctype(ns, type_str)
  local prefix = mana.ffi.static_size_of(ct)
  local total = prefix + n * elem_size
  if total < 1 then total = 1 end
  local buf = mana.ffi.cdata(mana.ffi.ctype("libc", "unsigned char[" .. tostring(total) .. "]"))
  local ptr_t = mana.ffi.ctype(ns, type_str .. " *")
  return mana.ffi.ptr_deref(mana.ffi.ptr_cast(ptr_t, mana.ffi.address_of(buf)))
end
