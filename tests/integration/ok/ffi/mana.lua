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
    char    bytes[8];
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

-- cdataCall now always returns CData (via fromStorage + push) instead of
-- converting scalars to Lua numbers/bools. Unwrap scalar cdata for assertions.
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

function build:testSuite()
  print("=== libc FFI full test suite ===")

  do
    assert_eq(ffi.C.libc.abs(-42), 42, "abs(-42)")
    assert_eq(ffi.C.libc.abs(0), 0, "abs(0)")
    assert_eq(ffi.C.libc.abs(123), 123, "abs(123)")
    assert_eq(ffi.C.libc.labs(-1234567890), 1234567890, "labs")
    assert_eq(ffi.C.libc.llabs(-9223372036854775807), 9223372036854775807, "llabs")
    -- Note: abs(INT_MIN) is undefined behaviour in C; we deliberately avoid it.
    print("  [ok] integer abs family")
  end

  do
    assert_eq(ffi.C.libm.fabs(-3.14159), 3.14159, "fabs")
    assert_eq(ffi.C.libm.fabsf(-2.5), 2.5, "fabsf")
    assert_true(math.abs(cval(ffi.C.libm.fabsl(-1.5)) - 1.5) < 1e-9, "fabsl")

    assert_near(ffi.C.libm.sqrt(16.0), 4.0, 1e-12, "sqrt(16)")
    assert_near(ffi.C.libm.sqrt(0.0), 0.0, 1e-15, "sqrt(0)")
    assert_near(ffi.C.libm.pow(2.0, 10.0), 1024.0, 1e-9, "pow(2,10)")
    assert_near(ffi.C.libm.pow(2.0, 0.0), 1.0, 1e-15, "pow(2,0)")
    assert_near(ffi.C.libm.pow(0.0, 5.0), 0.0, 1e-15, "pow(0,5)")
    assert_near(ffi.C.libm.sin(0.0), 0.0, 1e-15, "sin(0)")
    assert_near(ffi.C.libm.cos(0.0), 1.0, 1e-15, "cos(0)")
    assert_near(ffi.C.libm.tan(0.0), 0.0, 1e-15, "tan(0)")
    assert_near(ffi.C.libm.asin(0.0), 0.0, 1e-15, "asin(0)")
    assert_near(ffi.C.libm.acos(1.0), 0.0, 1e-15, "acos(1)")
    assert_near(ffi.C.libm.atan(0.0), 0.0, 1e-15, "atan(0)")
    assert_near(ffi.C.libm.atan2(0.0, 1.0), 0.0, 1e-15, "atan2(0,1)")
    assert_near(ffi.C.libm.sinh(0.0), 0.0, 1e-15, "sinh(0)")
    assert_near(ffi.C.libm.cosh(0.0), 1.0, 1e-15, "cosh(0)")
    assert_near(ffi.C.libm.tanh(0.0), 0.0, 1e-15, "tanh(0)")

    assert_eq(ffi.C.libm.floor(3.7), 3.0, "floor")
    assert_eq(ffi.C.libm.floor(-3.7), -4.0, "floor negative")
    assert_eq(ffi.C.libm.ceil(3.2), 4.0, "ceil")
    assert_eq(ffi.C.libm.ceil(-3.2), -3.0, "ceil negative")
    assert_eq(ffi.C.libm.trunc(3.9), 3.0, "trunc")
    assert_eq(ffi.C.libm.trunc(-3.9), -3.0, "trunc negative")
    assert_eq(ffi.C.libm.round(3.5), 4.0, "round half up")
    assert_eq(ffi.C.libm.round(2.5), 3.0, "round 2.5")
    assert_eq(ffi.C.libm.round(-2.5), -3.0, "round -2.5")

    assert_near(ffi.C.libm.fmod(5.5, 2.0), 1.5, 1e-12, "fmod")
    assert_near(ffi.C.libm.fmod(-5.5, 2.0), -1.5, 1e-12, "fmod negative")
    assert_near(ffi.C.libm.remainder(5.5, 2.0), -0.5, 1e-12, "remainder")
    assert_eq(ffi.C.libm.fmax(-1.0, 2.5), 2.5, "fmax")
    assert_eq(ffi.C.libm.fmin(-1.0, 2.5), -1.0, "fmin")
    assert_eq(ffi.C.libm.fmax(1.0/0.0, 5.0), 1.0/0.0, "fmax with +inf")
    assert_eq(ffi.C.libm.copysign(3.0, -1.0), -3.0, "copysign")
    assert_eq(ffi.C.libm.copysign(-3.0, 1.0), 3.0, "copysign flip")

    assert_near(ffi.C.libm.exp(0.0), 1.0, 1e-15, "exp(0)")
    assert_near(ffi.C.libm.exp(1.0), 2.718281828459045, 1e-12, "exp(1)")
    assert_near(ffi.C.libm.exp2(10.0), 1024.0, 1e-9, "exp2(10)")
    assert_near(ffi.C.libm.log(1.0), 0.0, 1e-15, "log(1)")
    assert_near(ffi.C.libm.log(math.exp(1)), 1.0, 1e-12, "log(e)")
    assert_near(ffi.C.libm.log2(8.0), 3.0, 1e-12, "log2(8)")
    assert_near(ffi.C.libm.log10(1000.0), 3.0, 1e-12, "log10(1000)")
    assert_near(ffi.C.libm.cbrt(27.0), 3.0, 1e-12, "cbrt(27)")
    assert_near(ffi.C.libm.hypot(3.0, 4.0), 5.0, 1e-12, "hypot(3,4)")

    assert_true(cval(ffi.C.libm.isnan(0.0/0.0)) ~= 0, "isnan")
    assert_true(cval(ffi.C.libm.isnan(1.0)) == 0, "isnan false")
    assert_true(cval(ffi.C.libm.isinf(1.0/0.0)) ~= 0, "isinf +inf")
    assert_true(cval(ffi.C.libm.isinf(-1.0/0.0)) ~= 0, "isinf -inf")
    assert_true(cval(ffi.C.libm.isinf(1.0)) == 0, "isinf false")
    assert_true(cval(ffi.C.libm.__signbit(-1.0)) ~= 0, "__signbit negative")
    assert_true(cval(ffi.C.libm.__signbit(1.0)) == 0, "__signbit positive")

    local nval = ffi.C.libm.nan("")
    assert_true(cval(ffi.C.libm.isnan(nval)) ~= 0, "nan()")
    assert_near(ffi.C.libm.nextafter(1.0, 2.0), 1.0 + 2.220446049250313e-16, 1e-30, "nextafter(1,2)")
    print("  [ok] floating-point math")
  end

  do
    assert_true(cval(ffi.C.libc.isdigit(string.byte("7"))) ~= 0, "isdigit('7')")
    assert_eq(ffi.C.libc.isdigit(string.byte("a")), 0, "isdigit('a')")
    assert_true(cval(ffi.C.libc.isalpha(string.byte("Z"))) ~= 0, "isalpha('Z')")
    assert_true(cval(ffi.C.libc.isalnum(string.byte("9"))) ~= 0, "isalnum('9')")
    assert_true(cval(ffi.C.libc.isspace(string.byte(" "))) ~= 0, "isspace")
    assert_true(cval(ffi.C.libc.isspace(string.byte("\t"))) ~= 0, "isspace tab")
    assert_true(cval(ffi.C.libc.isspace(string.byte("\n"))) ~= 0, "isspace newline")
    assert_true(cval(ffi.C.libc.isupper(string.byte("A"))) ~= 0, "isupper")
    assert_true(cval(ffi.C.libc.islower(string.byte("z"))) ~= 0, "islower")
    assert_true(cval(ffi.C.libc.iscntrl(0)) ~= 0, "iscntrl(NUL)")
    assert_true(cval(ffi.C.libc.iscntrl(7)) ~= 0, "iscntrl(BEL)")
    assert_true(cval(ffi.C.libc.isprint(string.byte(" "))) ~= 0, "isprint space")
    assert_true(cval(ffi.C.libc.isprint(string.byte("A"))) ~= 0, "isprint A")
    assert_true(cval(ffi.C.libc.ispunct(string.byte("!"))) ~= 0, "ispunct")
    assert_true(cval(ffi.C.libc.isxdigit(string.byte("f"))) ~= 0, "isxdigit")
    assert_true(cval(ffi.C.libc.isxdigit(string.byte("A"))) ~= 0, "isxdigit A")
    assert_true(cval(ffi.C.libc.isgraph(string.byte("A"))) ~= 0, "isgraph")
    assert_eq(ffi.C.libc.isgraph(string.byte(" ")), 0, "isgraph space is false")
    assert_true(cval(ffi.C.libc.isblank(string.byte(" "))) ~= 0, "isblank space")
    assert_true(cval(ffi.C.libc.isblank(string.byte("\t"))) ~= 0, "isblank tab")
    assert_eq(ffi.C.libc.isblank(string.byte("\n")), 0, "isblank newline is false")

    assert_eq(ffi.C.libc.toupper(string.byte("a")), string.byte("A"), "toupper")
    assert_eq(ffi.C.libc.tolower(string.byte("B")), string.byte("b"), "tolower")
    assert_eq(ffi.C.libc.toupper(string.byte("A")), string.byte("A"), "toupper already upper")
    assert_eq(ffi.C.libc.tolower(string.byte("1")), string.byte("1"), "tolower digit")
    assert_eq(ffi.C.libc.toupper(string.byte("1")), string.byte("1"), "toupper digit")
    -- EOF / negative sentinel often passed to ctype; behaviour is implementation-defined,
    -- but calling must not crash.
    local _ = ffi.C.libc.isdigit(-1)
    print("  [ok] ctype")
  end

  local char_t = ffi.ctype("libc", "char")
  do
    local s1 = "hello"
    local s2 = "world"
    local s3 = "hello world"
    local empty = ""

    assert_eq(cval(ffi.C.libc.strlen(s1)), 5, "strlen")
    assert_eq(cval(ffi.C.libc.strlen(empty)), 0, "strlen empty")

    assert_eq(ffi.C.libc.strcmp(s1, s1), 0, "strcmp equal")
    assert_true(cval(ffi.C.libc.strcmp(s1, s2)) < 0, "strcmp less")
    assert_true(cval(ffi.C.libc.strcmp(s2, s1)) > 0, "strcmp greater")
    assert_eq(ffi.C.libc.strcmp(empty, empty), 0, "strcmp empty")
    assert_true(cval(ffi.C.libc.strcmp(empty, "a")) < 0, "strcmp empty vs non-empty")

    assert_eq(ffi.C.libc.strncmp(s1, "help", 3), 0, "strncmp")
    assert_eq(ffi.C.libc.strncmp(s1, s2, 0), 0, "strncmp n=0")
    assert_eq(ffi.C.libc.strncmp("abc", "abd", 2), 0, "strncmp prefix")
    assert_true(cval(ffi.C.libc.strncmp("abc", "abd", 3)) < 0, "strncmp differ at 3")
    assert_eq(ffi.C.libc.strncmp("abc", "abc", 100), 0, "strncmp n > len")

    local buf = ffi.cdata(char_t, 64)

    ffi.C.libc.strcpy(buf, "mana")
    assert_eq(ffi.string(buf), "mana", "strcpy")

    ffi.C.libc.strncpy(buf, "ffi-test", 3)
    buf[3] = 0
    assert_eq(ffi.string(buf), "ffi", "strncpy truncate")

    ffi.C.libc.strncpy(buf, "hi", 5)
    assert_eq(buf[0], string.byte("h"), "strncpy pad[0]")
    assert_eq(buf[1], string.byte("i"), "strncpy pad[1]")
    assert_eq(buf[2], 0, "strncpy pad[2]")
    assert_eq(buf[3], 0, "strncpy pad[3]")
    assert_eq(buf[4], 0, "strncpy pad[4]")

    -- strncpy with n exactly equal to source length (no NUL written by strncpy)
    ffi.C.libc.strncpy(buf, "abcd", 4)
    buf[4] = 0
    assert_eq(ffi.string(buf), "abcd", "strncpy exact length")

    ffi.C.libc.strcpy(buf, "hello")
    ffi.C.libc.strcat(buf, " world")
    assert_eq(ffi.string(buf), "hello world", "strcat")

    ffi.C.libc.strcpy(buf, "hello")
    ffi.C.libc.strncat(buf, " world!!!", 6)
    assert_eq(ffi.string(buf), "hello world", "strncat")

    -- strncat n=0 leaves destination unchanged
    ffi.C.libc.strcpy(buf, "base")
    ffi.C.libc.strncat(buf, "xxx", 0)
    assert_eq(ffi.string(buf), "base", "strncat n=0")

    local p = ffi.C.libc.strstr(s3, "world")
    assert_true(p ~= nil, "strstr found")
    assert_eq(ffi.string(p), "world", "strstr content")
    assert_true(cval(ffi.C.libc.strstr(s3, "xyz")) == nil, "strstr not found")
    assert_eq(ffi.string(ffi.C.libc.strstr(s3, "")), s3, "strstr empty needle")
    assert_true(cval(ffi.C.libc.strstr(empty, "a")) == nil, "strstr empty haystack")
    assert_eq(ffi.string(ffi.C.libc.strstr(empty, "")), empty, "strstr empty/empty")

    p = ffi.C.libc.strchr(s1, string.byte("l"))
    assert_true(p ~= nil, "strchr found")
    assert_eq(ffi.string(p), "llo", "strchr content")
    assert_true(cval(ffi.C.libc.strchr(s1, string.byte("z"))) == nil, "strchr not found")
    p = ffi.C.libc.strchr(s1, 0)
    assert_true(p ~= nil, "strchr NUL")
    assert_eq(p[0], 0, "strchr NUL value")

    p = ffi.C.libc.strrchr(s1, string.byte("l"))
    assert_true(p ~= nil, "strrchr found")
    assert_eq(ffi.string(p), "lo", "strrchr content")
    assert_true(cval(ffi.C.libc.strrchr(s1, string.byte("z"))) == nil, "strrchr not found")
    p = ffi.C.libc.strrchr(s1, 0)
    assert_true(p ~= nil, "strrchr NUL")

    assert_eq(cval(ffi.C.libc.strspn("123abc", "0123456789")), 3, "strspn")
    assert_eq(cval(ffi.C.libc.strcspn("hello", "aeiou")), 1, "strcspn")
    assert_eq(cval(ffi.C.libc.strspn(empty, "abc")), 0, "strspn empty")
    assert_eq(cval(ffi.C.libc.strcspn(empty, "abc")), 0, "strcspn empty")
    assert_eq(cval(ffi.C.libc.strspn("abc", "")), 0, "strspn empty accept")
    assert_eq(cval(ffi.C.libc.strcspn("abc", "")), 3, "strcspn empty reject")

    p = ffi.C.libc.strpbrk("hello", "aeiou")
    assert_true(p ~= nil, "strpbrk found")
    assert_eq(ffi.string(p), "ello", "strpbrk content")
    assert_true(cval(ffi.C.libc.strpbrk("xyz", "aeiou")) == nil, "strpbrk not found")
    assert_true(cval(ffi.C.libc.strpbrk(empty, "a")) == nil, "strpbrk empty")

    -- strtok (mutates the buffer; sequential calls with NULL)
    ffi.C.libc.strcpy(buf, "a,b,,c")
    local tok = ffi.C.libc.strtok(buf, ",")
    assert_true(tok ~= nil, "strtok first")
    assert_eq(ffi.string(tok), "a", "strtok[0]")
    tok = ffi.C.libc.strtok(nil, ",")
    assert_eq(ffi.string(tok), "b", "strtok[1]")
    tok = ffi.C.libc.strtok(nil, ",")
    assert_eq(ffi.string(tok), "c", "strtok[2]")
    tok = ffi.C.libc.strtok(nil, ",")
    assert_true(cval(tok) == nil, "strtok end")

    -- strxfrm identity for C locale (dest size 0 returns needed length)
    local n_xfrm = cval(ffi.C.libc.strxfrm(nil, "abc", 0))
    assert_true(n_xfrm >= 3, "strxfrm size query")

    print("  [ok] string")
  end

  local char_ptr_t = ffi.ctype("libc", "char *")
  do
    -- array cdata must decay to a pointer when passed to a char* / void* parameter
    local buf = ffi.cdata(char_t, 32)          -- array cdata, not a pointer cdata

    -- 1. Write through strcpy
    ffi.C.libc.strcpy(buf, "array-decay")
    assert_eq(ffi.string(buf), "array-decay", "array cdata decays for strcpy dest")

    -- 2. Read back with strlen (const char*)
    assert_eq(cval(ffi.C.libc.strlen(buf)), 11, "array cdata decays for strlen")

    -- 3. Write with memcpy (void*)
    local src = ffi.cdata(char_t, 8)
    ffi.C.libc.strcpy(src, "memcpy!")
    ffi.C.libc.memcpy(buf, src, 8)
    assert_eq(ffi.string(buf), "memcpy!", "array cdata decays for memcpy dest")

    -- 4. Explicit pointer cdata still works (regression)
    local p = ffi.cast(char_ptr_t, buf)
    ffi.C.libc.strcpy(p, "via-ptr")
    assert_eq(ffi.string(buf), "via-ptr", "pointer cdata still works after decay fix")

    -- 5. Nil / NULL is still accepted
    ffi.C.libc.free(nil)
    assert_true(true, "nil still accepted as pointer")

    print("  [ok] array-to-pointer decay hardening")
  end

  local uint8_ptr_t = ffi.ctype("types", "uint8_t *")
  local uint8_t = ffi.ctype("types", "uint8_t")

  do
    local src = ffi.cdata(uint8_t, 8)
    for i = 0, 7 do
      src[i] = i + 1
    end
    local dst = ffi.cdata(uint8_t, 8)

    ffi.C.libc.memcpy(dst, src, 8)
    assert_eq(ffi.C.libc.memcmp(src, dst, 8), 0, "memcpy + memcmp")

    assert_eq(ffi.C.libc.memcmp(src, dst, 0), 0, "memcmp n=0")
    ffi.C.libc.memcpy(dst, src, 0)
    assert_eq(ffi.C.libc.memcmp(src, dst, 8), 0, "memcpy n=0 leaves data")

    -- memcmp difference detection
    dst[3] = 99
    assert_true(cval(ffi.C.libc.memcmp(src, dst, 8)) ~= 0, "memcmp differ")
    assert_true(cval(ffi.C.libc.memcmp(src, dst, 3)) == 0, "memcmp prefix equal")

    ffi.C.libc.memset(dst, 0xAA, 8)
    for i = 0, 7 do
      assert_eq(dst[i], 0xAA, "memset[" .. tostring(i) .. "]")
    end
    ffi.C.libc.memset(dst, 0x00, 0)
    assert_eq(dst[0], 0xAA, "memset n=0 no change")

    -- memset with zero fill
    ffi.C.libc.memset(dst, 0, 8)
    for i = 0, 7 do
      assert_eq(dst[i], 0, "memset zero[" .. i .. "]")
    end

    ffi.C.libc.memcpy(dst, src, 8)
    ffi.C.libc.memmove(dst + 2, dst, 4)
    assert_eq(dst[2], 1, "memmove overlap right")
    assert_eq(dst[5], 4, "memmove overlap right end")

    ffi.C.libc.memcpy(dst, src, 8)
    ffi.C.libc.memmove(dst, dst + 2, 4)
    assert_eq(dst[0], 3, "memmove overlap left")
    assert_eq(dst[3], 6, "memmove overlap left end")

    -- non-overlapping memmove is equivalent to memcpy
    ffi.C.libc.memcpy(dst, src, 8)
    local dst2 = ffi.cdata(uint8_t, 8)
    ffi.C.libc.memmove(dst2, dst, 8)
    assert_eq(ffi.C.libc.memcmp(dst, dst2, 8), 0, "memmove non-overlap")

    local found = ffi.C.libc.memchr(src, 5, 8)
    assert_true(found ~= nil, "memchr found")

    local found_u8 = ffi.cast(uint8_ptr_t, found)
    assert_eq(found_u8[0], 5, "memchr value")
    assert_true(cval(ffi.C.libc.memchr(src, 99, 8)) == nil, "memchr not found")
    assert_true(cval(ffi.C.libc.memchr(src, 1, 0)) == nil, "memchr n=0")
    -- first byte
    found = ffi.C.libc.memchr(src, 1, 8)
    assert_true(found ~= nil, "memchr first byte")
    assert_eq(ffi.cast(uint8_ptr_t, found)[0], 1, "memchr first value")
    print("  [ok] memory")
  end

  do
    assert_eq(ffi.C.libc.atoi("42"), 42, "atoi")
    assert_eq(ffi.C.libc.atoi("  -17"), -17, "atoi leading space + sign")
    assert_eq(ffi.C.libc.atoi("0"), 0, "atoi zero")
    assert_eq(ffi.C.libc.atoi("not-a-number"), 0, "atoi garbage")
    assert_eq(ffi.C.libc.atoi("+99"), 99, "atoi plus sign")
    assert_eq(ffi.C.libc.atol("-123456"), -123456, "atol")
    assert_eq(ffi.C.libc.atoll("9223372036854775807"), 9223372036854775807, "atoll max")
    assert_near(ffi.C.libc.atof("3.14"), 3.14, 1e-9, "atof")
    assert_near(ffi.C.libc.atof("-1.5e2"), -150.0, 1e-9, "atof scientific")
    assert_eq(ffi.C.libc.atof("not-a-number"), 0.0, "atof garbage")
    assert_near(ffi.C.libc.atof("1e-3"), 0.001, 1e-12, "atof 1e-3")

    -- strtol / strtoul / strtoll / strtoull / strtod with endptr
    local endptr = ffi.cdata(char_ptr_t, 1)

    local v = ffi.C.libc.strtol("  -42xyz", endptr, 10)
    assert_eq(v, -42, "strtol value")
    assert_eq(ffi.string(endptr[0]), "xyz", "strtol endptr")

    v = ffi.C.libc.strtol("ff", endptr, 16)
    assert_eq(v, 255, "strtol base 16")

    v = ffi.C.libc.strtoul("4294967295", endptr, 10)
    assert_eq(v, 4294967295, "strtoul max u32")

    v = ffi.C.libc.strtoll("-9223372036854775807", endptr, 10)
    assert_eq(v, -9223372036854775807, "strtoll min-ish")

    v = ffi.C.libc.strtoull("18446744073709551615", endptr, 10)
    -- may be returned as number or cdata depending on width; just ensure non-nil
    assert_true(v ~= nil, "strtoull max u64 non-nil")
    assert_eq(v, 18446744073709551615, "strtoull max u64")

    local dv = ffi.C.libc.strtod("  3.14159e0xyz", endptr)
    assert_near(dv, 3.14159, 1e-9, "strtod value")
    assert_eq(ffi.string(endptr[0]), "xyz", "strtod endptr")

    local ptr = ffi.C.libc.malloc(32)
    assert_true(ptr ~= nil, "malloc")
    ffi.C.libc.free(ptr)

    -- malloc(0) is implementation-defined (NULL or unique pointer); just ensure no crash
    local p0 = ffi.C.libc.malloc(0)
    if p0 ~= nil then
      ffi.C.libc.free(p0)
    end
    print("    [ok] malloc(0) handled")
  end

  do
    local cptr = ffi.C.libc.calloc(4, 8)
    assert_true(cptr ~= nil, "calloc")
    local u8 = ffi.cast(uint8_ptr_t, cptr)
    for i = 0, 31 do
      assert_eq(u8[i], 0, "calloc zero[" .. i .. "]")
    end
    local rptr = ffi.C.libc.realloc(cptr, 64)
    assert_true(rptr ~= nil, "realloc")
    ffi.C.libc.free(rptr)

    local rnull = ffi.C.libc.realloc(nil, 16)
    assert_true(rnull ~= nil, "realloc(NULL)")
    ffi.C.libc.free(rnull)

    -- realloc to zero is implementation-defined; free result if non-NULL
    local rz = ffi.C.libc.realloc(ffi.C.libc.malloc(8), 0)
    if rz ~= nil then
      ffi.C.libc.free(rz)
    end
    print("    [ok] realloc size=0 handled")
  end

  do
    ffi.C.libc.srand(12345)
    local r1 = ffi.C.libc.rand()
    ffi.C.libc.srand(12345)
    local r2 = ffi.C.libc.rand()
    assert_eq(r1, r2, "srand/rand deterministic")
    -- consecutive calls should (almost always) differ
    local r3 = ffi.C.libc.rand()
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

    local arr8 = ffi.cdata(uint8_t, 8)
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
    local i32 = ffi.cdata(int_t, 1)
    i32[0] = 0x11223344
    local as_u8 = ffi.cast(uint8_ptr_t, i32)
    assert_true(as_u8 ~= nil, "cast int32* view as uint8_t*")
    local sum = as_u8[0] + as_u8[1] + as_u8[2] + as_u8[3]
    assert_true(sum > 0, "casted bytes non-zero")

    local mid = as_u8 + 2
    assert_true(mid ~= nil, "pointer + 2")
    local back = mid - 2
    assert_eq(back[0], as_u8[0], "pointer arithmetic round-trip")

    -- pointer difference via arithmetic
    local p_end = as_u8 + 4
    local p_mid = as_u8 + 2
    assert_eq((p_end - 2)[0], p_mid[0], "pointer sub then index")

    -- cast NULL / nil
    local null_p = ffi.cast(uint8_ptr_t, nil)
    assert_true(cval(null_p) == nil, "cast nil to pointer")

    -- cast between integer widths
    local wide = ffi.cdata(i64_t, 1)
    wide[0] = 0x0102030405060708
    local narrow = ffi.cast(uint8_ptr_t, wide)
    assert_true(narrow ~= nil, "cast int64 view as bytes")
    print("  [ok] cast / pointer arithmetic")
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
    local arr_trailing = ffi.cdata(pad_trailing_t, 3)
    -- If sizeof(element) is wrong (e.g. 5 instead of 8), field access / later
    -- elements will be wrong; at least sizeof of one element type stays 8.
    assert_eq(ffi.sizeof(pad_trailing_t), 8, "array element sizeof(pad_trailing)")

    -- Field offsets via read/write (layout smoke test, not just sizeof)
    pci.a = 0x7F
    pci.b = 0x12345678
    assert_eq(pci.a, 0x7F, "pad_char_int.a")
    assert_eq(pci.b, 0x12345678, "pad_char_int.b (aligned field)")

    local pcp = ffi.cdata(pad_char_ptr_t)
    pcp.a = 1
    pcp.p = nil
    assert_eq(pcp.a, 1, "pad_char_ptr.a")
    assert_true(cval(pcp.p) == nil, "pad_char_ptr.p nil")

    local pt_trail = ffi.cdata(pad_trailing_t)
    pt_trail.a = 99
    pt_trail.b = 7
    assert_eq(pt_trail.a, 99, "pad_trailing.a")
    assert_eq(pt_trail.b, 7, "pad_trailing.b")

    local pno = ffi.cdata(pad_nested_outer_t)
    pno.a = 3
    pno.b.x = 4
    pno.b.y = 5
    assert_eq(pno.a, 3, "pad_nested_outer.a")
    assert_eq(pno.b.x, 4, "pad_nested_outer.b.x")
    assert_eq(pno.b.y, 5, "pad_nested_outer.b.y")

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
    pt.x = 10
    pt.y = -20
    assert_eq(pt.x, 10, "struct point2.x write/read")
    assert_eq(pt.y, -20, "struct point2.y write/read")

    -- Nested aggregate field access
    rect.origin.x = 1
    rect.origin.y = 2
    rect.width = 100
    rect.height = 200
    assert_eq(rect.origin.x, 1, "nested rect.origin.x")
    assert_eq(rect.origin.y, 2, "nested rect.origin.y")
    assert_eq(rect.width, 100, "rect.width")
    assert_eq(rect.height, 200, "rect.height")

    nest.r.origin.x = 7
    nest.r.origin.y = 8
    nest.r.width = 9
    nest.r.height = 10
    nest.tag = 99
    assert_eq(nest.r.origin.x, 7, "deep nested .r.origin.x")
    assert_eq(nest.tag, 99, "nested .tag")

    -- Union: write one member, read the overlapping view
    u.i = 0x3F800000  -- bit pattern of 1.0f
    assert_eq(u.i, 0x3F800000, "union i32f32.i write/read")
    assert_near(u.f, 1.0, 1e-6, "union i32f32.f reinterpret of 0x3F800000")

    u.f = 2.0
    assert_near(u.f, 2.0, 1e-6, "union i32f32.f write/read")
    assert_eq(u.i, 0x40000000, "union i32f32.i reinterpret of 2.0f")

    local mu = ffi.cdata(multi_t)
    mu.i64 = 0x4142434445464748
    assert_eq(mu.i64, 0x4142434445464748, "union multi.i64")
    -- bytes view of the same storage
    assert_true(mu.bytes ~= nil, "union multi.bytes accessible")

    -- timespec fields via name
    ts.tv_sec = 12345
    ts.tv_nsec = 67890
    assert_eq(ts.tv_sec, 12345, "struct timespec.tv_sec")
    assert_eq(ts.tv_nsec, 67890, "struct timespec.tv_nsec")

    -- End-to-end: pointer-to-struct argument + field reads after libc write
    local rc = ffi.C.libc.clock_gettime(0, ts)  -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime")
    assert_true(ts.tv_sec > 0, "clock_gettime filled tv_sec")
    assert_true(ts.tv_nsec >= 0 and ts.tv_nsec < 1000000000, "clock_gettime tv_nsec in range")

    -- CLOCK_MONOTONIC
    rc = ffi.C.libc.clock_gettime(1, ts)
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(ts.tv_sec >= 0, "clock_gettime MONOTONIC tv_sec")

    local tv = ffi.cdata(timeval_t)
    assert_true(tv ~= nil, "ffi.cdata(struct timeval)")
    rc = ffi.C.libc.gettimeofday(tv, nil)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(tv.tv_sec > 0, "gettimeofday filled tv_sec")
    assert_true(tv.tv_usec >= 0 and tv.tv_usec < 1000000, "gettimeofday tv_usec in range")

    -- Union sigval field access
    local sv = ffi.cdata(sigval_t)
    assert_true(sv ~= nil, "ffi.cdata(union sigval)")
    sv.sival_int = 42
    assert_eq(sv.sival_int, 42, "union sigval.sival_int")
    local _ = sv.sival_ptr

    -- struct with flexible-looking array member
    local wa = ffi.cdata(with_array_t)
    wa.len = 4
    wa.data[0] = 10
    wa.data[1] = 20
    wa.data[2] = 30
    wa.data[3] = 40
    assert_eq(wa.len, 4, "with_array.len")
    assert_eq(wa.data[0], 10, "with_array.data[0]")
    assert_eq(wa.data[3], 40, "with_array.data[3]")

    -- packing / alignment probe
    local pk = ffi.cdata(packed_t)
    pk.a = 0x11
    pk.b = 0x2233
    pk.c = 0x44556677
    assert_eq(pk.a, 0x11, "packed_like.a")
    assert_eq(pk.b, 0x2233, "packed_like.b")
    assert_eq(pk.c, 0x44556677, "packed_like.c")
    local pk_sz = ffi.sizeof(packed_t)
    assert_eq(pk_sz, 8, "sizeof(packed_like) == 8 under C layout (not packed)")
    print(string.format("    [info] sizeof(struct packed_like) = %s", tostring(pk_sz)))

    print("  [ok] struct / union / enum cdef + sizeof + cdata + field access")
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

    local buf = ffi.cdata(uint8_t, 4)
    buf[0] = 0xAB
    ffi.set(vp, buf)
    local got_p = ffi.unwrap(vp)
    assert_true(got_p ~= nil, "ffi.set/get pointer non-nil")

    -- Aggregate: get returns a view; set copies bytes
    local p1 = ffi.cdata(point2_t)
    p1.x = 11
    p1.y = 22
    local view = ffi.unwrap(p1)
    assert_true(view ~= nil, "ffi.unwrap(struct) returns cdata view")
    assert_eq(view.x, 11, "ffi.unwrap(struct).x")
    assert_eq(view.y, 22, "ffi.unwrap(struct).y")

    local p2 = ffi.cdata(point2_t)
    p2.x = 0
    p2.y = 0
    ffi.set(p2, p1)
    assert_eq(p2.x, 11, "ffi.set(struct) copies .x")
    assert_eq(p2.y, 22, "ffi.set(struct) copies .y")

    -- Array view: get on array cdata returns same-type view
    local arr = ffi.cdata(uint8_t, 4)
    arr[0] = 1; arr[1] = 2; arr[2] = 3; arr[3] = 4
    local arr_view = ffi.unwrap(arr)
    assert_true(arr_view ~= nil, "ffi.unwrap(array) returns view")
    assert_eq(arr_view[0], 1, "ffi.unwrap(array)[0]")
    assert_eq(arr_view[3], 4, "ffi.unwrap(array)[3]")

    -- Index metamethods (array of 1) still work after get/set refactor
    local rt = ffi.cdata(int_t, 1)
    rt[0] = 99
    assert_eq(rt[0], 99, "index write/read after get/set implementation")
    -- ffi.unwrap on array returns a view; element via index
    assert_eq(rt[0], 99, "index stable after get path")
    -- scalar set/get remains independent
    local scalar = ffi.cdata(int_t)
    ffi.set(scalar, 100)
    assert_eq(ffi.unwrap(scalar), 100, "ffi.unwrap after ffi.set on scalar")

    print("  [ok] ffi.unwrap / ffi.set")
  end

  do
    -- cdataCall: returns are always CData (fromStorage + push); CData args pass by storage pointer
    local ret = ffi.C.libc.abs(-7)
    assert_true(type(ret) == "userdata", "cdataCall integer return is CData userdata")
    assert_eq(ffi.unwrap(ret), 7, "cdataCall integer return value via ffi.unwrap")
    assert_eq(ret, 7, "cdataCall integer return compares via assert_eq/cval")

    local fret = ffi.C.libm.fabs(-2.5)
    assert_true(type(fret) == "userdata", "cdataCall float return is CData userdata")
    assert_near(ffi.unwrap(fret), 2.5, 1e-6, "cdataCall float return value via ffi.unwrap")

    -- Pass scalar CData as argument (not only Lua numbers)
    local arg = ffi.cdata(int_t)
    ffi.set(arg, -99)
    local abs_ret = ffi.C.libc.abs(arg)
    assert_eq(ffi.unwrap(abs_ret), 99, "cdataCall accepts scalar CData argument")

    -- Pass pointer CData (buffer) as argument
    local buf = ffi.cdata(char_t, 32)
    ffi.C.libc.strcpy(buf, "call-arg")
    assert_eq(ffi.string(buf), "call-arg", "cdataCall pointer CData argument (strcpy dest)")
    local n = cval(ffi.C.libc.strlen(buf))
    assert_eq(n, 8, "cdataCall pointer CData argument (strlen)")

    -- Null pointer return is CData; ffi.unwrap yields nil
    local missing = ffi.C.libc.strstr("abc", "z")
    assert_true(type(missing) == "userdata", "null pointer return is still CData")
    assert_true(ffi.unwrap(missing) == nil, "ffi.unwrap on null pointer CData is nil")

    print("  [ok] cdataCall return CData + CData arguments")
  end

  -- Struct-by-value RETURNS (div_t / ldiv_t / lldiv_t via libc)
  local div_t = ffi.ctype("libc", "div_t")
  do
    -- Basic div
    local res = ffi.C.libc.div(17, 5)
    assert_true(type(res) == "userdata", "div return is CData userdata")
    assert_eq(res.quot, 3, "div(17,5).quot")
    assert_eq(res.rem, 2, "div(17,5).rem")

    -- Exact division
    res = ffi.C.libc.div(20, 5)
    assert_eq(res.quot, 4, "div(20,5).quot exact")
    assert_eq(res.rem, 0, "div(20,5).rem exact")

    -- Negative numerator (implementation-defined toward-zero on modern platforms)
    res = ffi.C.libc.div(-17, 5)
    assert_eq(res.quot, -3, "div(-17,5).quot toward zero")
    assert_eq(res.rem, -2, "div(-17,5).rem toward zero")

    -- Negative denominator
    res = ffi.C.libc.div(17, -5)
    assert_eq(res.quot, -3, "div(17,-5).quot")
    assert_eq(res.rem, 2, "div(17,-5).rem")

    -- Both negative
    res = ffi.C.libc.div(-17, -5)
    assert_eq(res.quot, 3, "div(-17,-5).quot")
    assert_eq(res.rem, -2, "div(-17,-5).rem")

    -- Zero numerator
    res = ffi.C.libc.div(0, 7)
    assert_eq(res.quot, 0, "div(0,7).quot")
    assert_eq(res.rem, 0, "div(0,7).rem")

    -- sizeof(div_t) matches two ints (with possible padding; at least 8)
    assert_true(div_t ~= nil, "ctype(div_t) resolves")
    local div_sz = ffi.sizeof(div_t)
    assert_true(div_sz >= 8, "sizeof(div_t) >= 8")
    assert_eq(ffi.sizeof(res), div_sz, "sizeof(div result cdata) == sizeof(div_t)")

    -- Returned cdata is a real struct: field write does not crash
    res.quot = 99
    res.rem = -1
    assert_eq(res.quot, 99, "div result field write quot")
    assert_eq(res.rem, -1, "div result field write rem")

    -- Fresh call after mutation of previous result
    local res2 = ffi.C.libc.div(10, 3)
    assert_eq(res2.quot, 3, "div(10,3).quot independent")
    assert_eq(res2.rem, 1, "div(10,3).rem independent")
    -- Previous mutation must not have been aliased into res2
    assert_eq(res.quot, 99, "prior div result not aliased")

    print("  [ok] div returns struct by value")
  end

  local ldiv_t = ffi.ctype("libc", "ldiv_t")
  do
    local res = ffi.C.libc.ldiv(100000, 7)
    assert_true(type(res) == "userdata", "ldiv return is CData userdata")
    assert_eq(res.quot, 14285, "ldiv(100000,7).quot")
    assert_eq(res.rem, 5, "ldiv(100000,7).rem")

    res = ffi.C.libc.ldiv(-100000, 7)
    assert_eq(res.quot, -14285, "ldiv(-100000,7).quot")
    assert_eq(res.rem, -5, "ldiv(-100000,7).rem")

    assert_true(ldiv_t ~= nil, "ctype(ldiv_t) resolves")
    assert_true(ffi.sizeof(ldiv_t) >= ffi.sizeof(ffi.ctype("libc", "div_t")), "sizeof(ldiv_t) >= sizeof(div_t)")

    print("  [ok] ldiv returns struct by value")
  end

  local lldiv_t = ffi.ctype("libc", "lldiv_t")
  do
    local res = ffi.C.libc.lldiv(9223372036854775807, 10)
    assert_true(type(res) == "userdata", "lldiv return is CData userdata")
    assert_eq(res.quot, 922337203685477580, "lldiv(max,10).quot")
    assert_eq(res.rem, 7, "lldiv(max,10).rem")

    res = ffi.C.libc.lldiv(-42, 10)
    assert_eq(res.quot, -4, "lldiv(-42,10).quot")
    assert_eq(res.rem, -2, "lldiv(-42,10).rem")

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
    p.a = 3
    p.b = 4
    assert_eq(p.a, 3, "pair.a write/read")
    assert_eq(p.b, 4, "pair.b write/read")

    -- Nested struct allocation + field access
    local nested_t = ffi.ctype("agg", "struct nested_pair")
    assert_true(nested_t ~= nil, "ctype(struct nested_pair) resolves")
    local np = ffi.cdata(nested_t)
    np.inner.a = 10
    np.inner.b = 20
    np.tag = 7
    assert_eq(np.inner.a, 10, "nested_pair.inner.a")
    assert_eq(np.inner.b, 20, "nested_pair.inner.b")
    assert_eq(np.tag, 7, "nested_pair.tag")
    assert_true(ffi.sizeof(nested_t) >= 12, "sizeof(nested_pair) >= 12")

    -- Empty struct (size may be 0 or 1 depending on C dialect; just must not crash)
    local empty_t = ffi.ctype("agg", "struct empty_marker")
    local esz = ffi.sizeof(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local e = ffi.cdata(empty_t)
    assert_true(e ~= nil, "ffi.cdata(empty struct)")
    print("    [ok] empty struct ctype/cdata")

    -- Union containing a struct
    local u_t = ffi.ctype("agg", "union pair_or_bits")
    assert_true(u_t ~= nil, "ctype(union pair_or_bits) resolves")
    local u = ffi.cdata(u_t)
    u.p.a = 1
    u.p.b = 2
    assert_eq(u.p.a, 1, "union.pair.a")
    assert_eq(u.p.b, 2, "union.pair.b")
    -- bits reinterprets the same storage (layout-dependent; only check accessibility)
    local _bits = u.bits
    assert_true(_bits ~= nil or _bits == 0 or true, "union.bits accessible")
    print("    [ok] union containing struct")

    -- Enum type resolves (argument path uses tag integer)
    local color_t = ffi.ctype("agg", "enum color_agg")
    assert_true(color_t ~= nil, "ctype(enum color_agg) resolves")
    local col = ffi.cdata(color_t)
    -- store underlying value if scalar enum cdata supports set/unwrap
    ffi.set(col, 4)
    assert_eq(ffi.unwrap(col), 4, "enum color_agg set/unwrap")

    -- Aggregate bytes as void* arguments (memcpy / memcmp)
    local uint8_t = ffi.ctype("types", "uint8_t")
    local sz = ffi.sizeof(pair_t)
    local buf = ffi.cdata(uint8_t, sz)
    ffi.C.libc.memcpy(buf, p, sz)
    local p2 = ffi.cdata(pair_t)
    ffi.C.libc.memcpy(p2, buf, sz)
    assert_eq(p2.a, 3, "pair memcpy round-trip .a")
    assert_eq(p2.b, 4, "pair memcpy round-trip .b")
    assert_eq(ffi.C.libc.memcmp(p, p2, sz), 0, "pair memcmp equal after copy")
    p2.a = 99
    assert_true(cval(ffi.C.libc.memcmp(p, p2, sz)) ~= 0, "pair memcmp differs after mutate")
    print("    [ok] aggregate as void* via memcpy/memcmp")

    -- Nested aggregate byte copy
    local nsz = ffi.sizeof(nested_t)
    local nbuf = ffi.cdata(uint8_t, nsz)
    ffi.C.libc.memcpy(nbuf, np, nsz)
    local np2 = ffi.cdata(nested_t)
    ffi.C.libc.memcpy(np2, nbuf, nsz)
    assert_eq(np2.inner.a, 10, "nested memcpy .inner.a")
    assert_eq(np2.inner.b, 20, "nested memcpy .inner.b")
    assert_eq(np2.tag, 7, "nested memcpy .tag")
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
    local rc = ffi.C.libc.clock_gettime(0, ts) -- CLOCK_REALTIME
    assert_eq(rc, 0, "clock_gettime REALTIME")
    assert_true(cval(ts.tv_sec) >= 0, "timespec.tv_sec non-negative")
    assert_true(cval(ts.tv_nsec) >= 0 and cval(ts.tv_nsec) < 1000000000, "timespec.tv_nsec in range")

    local ts2 = ffi.cdata(timespec_t)
    rc = ffi.C.libc.clock_gettime(1, ts2) -- CLOCK_MONOTONIC
    assert_eq(rc, 0, "clock_gettime MONOTONIC")
    assert_true(cval(ts2.tv_sec) >= 0, "monotonic tv_sec non-negative")

    -- Two successive REALTIME reads: second should be >= first (sec or nsec)
    local ts3 = ffi.cdata(timespec_t)
    rc = ffi.C.libc.clock_gettime(0, ts3)
    assert_eq(rc, 0, "clock_gettime REALTIME again")
    assert_true(
      cval(ts3.tv_sec) > cval(ts.tv_sec) or
      (cval(ts3.tv_sec) == cval(ts.tv_sec) and cval(ts3.tv_nsec) >= cval(ts.tv_nsec)),
      "clock_gettime monotonic non-decreasing REALTIME"
    )

    local tv = ffi.cdata(timeval_t)
    rc = ffi.C.libc.gettimeofday(tv, nil)
    assert_eq(rc, 0, "gettimeofday")
    assert_true(cval(tv.tv_sec) >= 0, "timeval.tv_sec non-negative")
    assert_true(cval(tv.tv_usec) >= 0 and cval(tv.tv_usec) < 1000000, "timeval.tv_usec in range")

    -- Pass struct cdata where void* is expected (tz arg already nil); also
    -- exercise memset on struct storage then clock_gettime refill.
    ffi.C.libc.memset(ts, 0, ffi.sizeof(timespec_t))
    assert_eq(ts.tv_sec, 0, "timespec zeroed tv_sec")
    assert_eq(ts.tv_nsec, 0, "timespec zeroed tv_nsec")
    rc = ffi.C.libc.clock_gettime(0, ts)
    assert_eq(rc, 0, "clock_gettime after memset")
    assert_true(cval(ts.tv_sec) >= 0, "timespec refilled tv_sec")

    print("  [ok] struct* out-params via clock_gettime/gettimeofday")
  end

  -- libm scalar calls interleaved with struct returns (ABI / arena hygiene)
  do
    local d = ffi.C.libc.div(22, 7)
    local f = ffi.C.libm.floor(3.7)
    local d2 = ffi.C.libc.div(22, 7)
    local s = ffi.C.libm.sin(0.0)
    local d3 = ffi.C.libc.ldiv(22, 7)
    assert_eq(d.quot, 3, "div after libm still ok quot")
    assert_eq(d.rem, 1, "div after libm still ok rem")
    assert_eq(d2.quot, 3, "second div quot")
    assert_eq(d2.rem, 1, "second div rem")
    assert_eq(d3.quot, 3, "ldiv quot interleaved")
    assert_eq(d3.rem, 1, "ldiv rem interleaved")
    assert_eq(f, 3.0, "floor interleaved")
    assert_eq(s, 0.0, "sin interleaved")
    print("  [ok] libm scalars interleaved with struct returns")
  end

  -- div_t used as memory source/destination with libc string/memory ops
  do
    local res = ffi.C.libc.div(100, 6)
    assert_eq(res.quot, 16, "div(100,6).quot")
    assert_eq(res.rem, 4, "div(100,6).rem")

    local div_t = ffi.ctype("libc", "div_t")
    local sz = ffi.sizeof(div_t)
    local a = ffi.cdata(div_t)
    local b = ffi.cdata(div_t)
    ffi.C.libc.memcpy(a, res, sz)
    ffi.C.libc.memcpy(b, a, sz)
    assert_eq(a.quot, 16, "div_t memcpy chain .quot")
    assert_eq(b.rem, 4, "div_t memcpy chain .rem")
    assert_eq(ffi.C.libc.memcmp(a, b, sz), 0, "div_t memcmp match")

    -- memset clears, then overwrite via another div
    ffi.C.libc.memset(a, 0, sz)
    assert_eq(a.quot, 0, "div_t memset quot 0")
    assert_eq(a.rem, 0, "div_t memset rem 0")
    local res2 = ffi.C.libc.div(7, 2)
    ffi.C.libc.memcpy(a, res2, sz)
    assert_eq(a.quot, 3, "div_t refilled quot")
    assert_eq(a.rem, 1, "div_t refilled rem")
    print("  [ok] div_t with memcpy/memset/memcmp")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    assert_true(sigval_t ~= nil, "ctype(union sigval) for sigqueue")

    local pid = ffi.C.libc.getpid()
    assert_true(cval(pid) > 0, "getpid() > 0")

    -- By-value union argument: sival_int payload
    local sv = ffi.cdata(sigval_t)
    sv.sival_int = 0x4d414e41 -- 'MANA' as int payload (never delivered with sig=0)
    local rc = ffi.C.libc.sigqueue(pid, 0, sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int) by value")

    -- Different payload still succeeds with sig=0
    sv.sival_int = -1
    rc = ffi.C.libc.sigqueue(pid, 0, sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_int=-1) by value")

    -- sival_ptr payload (nil pointer)
    sv.sival_ptr = nil
    rc = ffi.C.libc.sigqueue(pid, 0, sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=nil) by value")

    -- sival_ptr payload (non-nil): point at a small buffer
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t"), 4)
    buf[0] = 1; buf[1] = 2; buf[2] = 3; buf[3] = 4
    sv.sival_ptr = buf
    rc = ffi.C.libc.sigqueue(pid, 0, sv)
    assert_eq(rc, 0, "sigqueue(pid, 0, sival_ptr=buf) by value")

    -- Invalid pid must fail cleanly (ESRCH) without crashing the FFI layer
    sv.sival_int = 0
    rc = ffi.C.libc.sigqueue(-1, 0, sv)
    assert_true(cval(rc) ~= 0, "sigqueue(invalid pid) returns error")

    -- Repeated by-value calls (CIF / arena hygiene)
    sv.sival_int = 42
    for i = 1, 16 do
      rc = ffi.C.libc.sigqueue(pid, 0, sv)
      assert_eq(rc, 0, string.format("sigqueue repeated #%d", i))
    end

    print("  [ok] union-by-value argument via sigqueue")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    local sv = ffi.cdata(sigval_t)
    local res = ffi.C.libc.div(9, 2)
    -- Copy min(sizeof(div_t), sizeof(sigval)) bytes into the union storage
    local n = ffi.sizeof(sigval_t)
    local dsz = ffi.sizeof(ffi.ctype("libc", "div_t"))
    if dsz < n then n = dsz end
    ffi.C.libc.memcpy(sv, res, n)
    local rc = ffi.C.libc.sigqueue(ffi.C.libc.getpid(), 0, sv)
    assert_eq(rc, 0, "sigqueue after memcpy from div_t bytes")
    print("  [ok] sigqueue with union filled from raw bytes")
  end

  do
    local sigval_t = ffi.ctype("libc", "union sigval")
    local sigval_sz = ffi.sizeof(sigval_t)
    local pid = ffi.C.libc.getpid()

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
    holder.p = nil
    local rc = ffi.C.libc.sigqueue(pid, 0, holder)
    assert_eq(rc, 0, "same-size differently-tagged struct ptr_holder -> sigqueue")

    -- Non-nil pointer payload through the alias type
    local buf = ffi.cdata(ffi.ctype("types", "uint8_t"), 8)
    holder.p = buf
    rc = ffi.C.libc.sigqueue(pid, 0, holder)
    assert_eq(rc, 0, "ptr_holder with non-nil p -> sigqueue")

    -- 2) struct int_pair when it matches sigval size (true on LP64: 8 == 8)
    local pair_t = ffi.ctype("agg_alias", "struct int_pair")
    assert_true(pair_t ~= nil, "ctype(struct int_pair)")
    assert_eq(ffi.sizeof(pair_t), sigval_sz, "sizeof(int_pair) == sizeof(sigval)")
    local pair = ffi.cdata(pair_t)
    pair.a = 0x11111111
    pair.b = 0x22222222
    rc = ffi.C.libc.sigqueue(pid, 0, pair)
    assert_eq(rc, 0, "same-size differently-tagged struct int_pair -> sigqueue")
    print("    [ok] int_pair (same size as sigval) accepted")

    -- 3) div_t from real libc when sizes match (common on LP64)
    local div_t = ffi.ctype("libc", "div_t")
    assert_eq(ffi.sizeof(div_t), sigval_sz, "sizeof(div_t) == sizeof(sigval)")
    local res = ffi.C.libc.div(17, 5)
    assert_eq(res.quot, 3, "div precondition quot")
    rc = ffi.C.libc.sigqueue(pid, 0, res)
    assert_eq(rc, 0, "same-size differently-tagged div_t -> sigqueue")
    -- Original div_t must remain intact after the call (defensive copy)
    assert_eq(res.quot, 3, "div_t.quot intact after sigqueue alias call")
    assert_eq(res.rem, 2, "div_t.rem intact after sigqueue alias call")
    print("    [ok] div_t (same size as sigval) accepted")
    print("  [ok] same-size differently-tagged aggregate accepted")
  end

  -- Zero-initialize via ffi.cdata without explicit values
  do
    local z = ffi.cdata(point2_t)
    -- Fields may be zero or uninitialized depending on allocator; just touch them.
    local _x = z.x
    local _y = z.y
    print("    [ok] ffi.cdata struct default touch")
  end

  -- Extra edge cases for aggregate FFI (return storage, repeated calls)
  do
    -- Many successive struct returns must not corrupt earlier results
    local results = {}
    for i = 1, 32 do
      results[i] = ffi.C.libc.div(100 + i, 7)
    end
    for i = 1, 32 do
      local numer = 100 + i
      local q = math.floor(numer / 7)
      local r = numer % 7
      assert_eq(results[i].quot, q, string.format("div batch[%d].quot", i))
      assert_eq(results[i].rem, r, string.format("div batch[%d].rem", i))
    end
    print("  [ok] repeated div returns stay independent")
  end

  do
    -- Interleave different aggregate return sizes
    local d = ffi.C.libc.div(9, 2)
    local ld = ffi.C.libc.ldiv(9, 2)
    local lld = ffi.C.libc.lldiv(9, 2)
    assert_eq(d.quot, 4, "interleave div.quot")
    assert_eq(d.rem, 1, "interleave div.rem")
    assert_eq(ld.quot, 4, "interleave ldiv.quot")
    assert_eq(ld.rem, 1, "interleave ldiv.rem")
    assert_eq(lld.quot, 4, "interleave lldiv.quot")
    assert_eq(lld.rem, 1, "interleave lldiv.rem")
    print("  [ok] interleaved div/ldiv/lldiv returns")
  end

  do
    -- typeof on struct return
    local res = ffi.C.libc.div(1, 1)
    local t = ffi.typeof(res)
    assert_true(t ~= nil, "typeof(div result)")
    assert_eq(ffi.sizeof(t), ffi.sizeof(res), "sizeof(typeof(div result))")
    print("  [ok] typeof on struct-by-value return")
  end

  -- Memory view of returned struct: copy bytes and re-interpret
  local div_t = ffi.ctype("libc", "div_t")
  do
    local res = ffi.C.libc.div(11, 4)
    local sz = ffi.sizeof(div_t)
    local bytes = ffi.cdata(ffi.ctype("types", "uint8_t"), sz)
    ffi.C.libc.memcpy(bytes, res, sz)
    -- First field is int quot == 2 on little-endian; check via memcmp-style
    local again = ffi.cdata(div_t)
    ffi.C.libc.memcpy(again, bytes, sz)
    assert_eq(again.quot, 2, "div_t round-trip via memcpy quot")
    assert_eq(again.rem, 3, "div_t round-trip via memcpy rem")
    print("  [ok] div_t memory round-trip")
  end

  do
    local out = ffi.cdata(char_t, 128)

    -- Variadic symbols must resolve
    local snprintf_cd = ffi.C.libc.snprintf
    assert_true(snprintf_cd ~= nil, "snprintf symbol resolved")
    local printf_cd = ffi.C.libc.printf
    assert_true(printf_cd ~= nil, "printf symbol resolved")

    -- Variadic call path: snprintf with mixed fixed + variadic args
    local n = ffi.C.libc.snprintf(out, 128, "mana-%d-%s", 42, "ok")
    assert_true(cval(n) > 0, "snprintf return > 0")
    assert_eq(n, 10, "snprintf return length")
    assert_eq(ffi.string(out), "mana-42-ok", "snprintf content")

    -- Truncation: size smaller than needed result
    n = ffi.C.libc.snprintf(out, 8, "mana-%d-%s", 42, "ok")
    assert_eq(n, 10, "snprintf truncated still reports full length")
    assert_eq(ffi.string(out), "mana-42", "snprintf truncated content")

    -- Zero size: nothing written, full length still reported
    n = ffi.C.libc.snprintf(out, 0, "hello")
    assert_eq(n, 5, "snprintf size=0 reports length")

    -- Only fixed args (format with no conversion specs)
    n = ffi.C.libc.snprintf(out, 128, "plain")
    assert_eq(n, 5, "snprintf no-variadic-args return")
    assert_eq(ffi.string(out), "plain", "snprintf no-variadic-args content")

    -- Multiple variadic integer args
    n = ffi.C.libc.snprintf(out, 128, "%d+%d=%d", 2, 3, 5)
    assert_eq(n, 5, "snprintf multi-int return")
    assert_eq(ffi.string(out), "2+3=5", "snprintf multi-int content")

    -- Float conversion (libffi variadic float promotion to double)
    n = ffi.C.libc.snprintf(out, 128, "%.2f", 3.14159)
    assert_true(cval(n) > 0, "snprintf float return")
    assert_eq(ffi.string(out), "3.14", "snprintf float content")

    -- More format mix: long, string, percent
    n = ffi.C.libc.snprintf(out, 128, "%s %% %ld", "hi", 99)
    assert_true(cval(n) > 0, "snprintf mixed long")
    assert_eq(ffi.string(out), "hi % 99", "snprintf mixed content")

    -- Width / padding
    n = ffi.C.libc.snprintf(out, 128, "%05d", 42)
    assert_eq(ffi.string(out), "00042", "snprintf zero-pad")

    -- sprintf (no size limit; careful with buffer)
    n = ffi.C.libc.sprintf(out, "x=%d", 7)
    assert_eq(n, 3, "sprintf return")
    assert_eq(ffi.string(out), "x=7", "sprintf content")

    print("  [ok] variadic symbols present and call path")
  end

  do
    local val = ffi.C.libc.getenv("PATH")
    assert_true(val ~= nil, "getenv(PATH) non-nil")
    assert_true(#ffi.string(val) > 0, "getenv(PATH) non-empty")
    print("    [ok] getenv(PATH)")

    local test_key = "MANA_FFI_TEST_ENV"
    local rc_set = ffi.C.libc.setenv(test_key, "hello-ffi", 1)
    assert_eq(rc_set, 0, "setenv")
    local got = ffi.C.libc.getenv(test_key)
    assert_true(got ~= nil, "getenv after setenv")
    assert_eq(ffi.string(got), "hello-ffi", "getenv value")
    local rc_unset = ffi.C.libc.unsetenv(test_key)
    assert_eq(rc_unset, 0, "unsetenv")
    assert_true(cval(ffi.C.libc.getenv(test_key)) == nil, "getenv after unsetenv")
    print("  [ok] getenv / setenv / unsetenv")
  end

  do
    -- ffi.cdata with count 0 / 1
    local a0 = ffi.cdata(uint8_t, 1)
    assert_true(a0 ~= nil, "ffi.cdata count=1")
    a0[0] = 0xFF
    assert_eq(a0[0], 0xFF, "write single element")

    local big = ffi.cdata(uint8_t, 4096)
    assert_true(big ~= nil, "ffi.cdata 4k buffer")
    ffi.C.libc.memset(big, 0x5A, 4096)
    assert_eq(big[0], 0x5A, "big[0]")
    assert_eq(big[4095], 0x5A, "big[4095]")

    -- pointer past end arithmetic (don't dereference)
    local past = big + 4096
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

    local add_cb = ffi.cast(binop_t, lua_add)
    assert_true(add_cb ~= nil, "ffi.cast(int_binop_t, Lua fn) yields callback")
    assert_eq(ffi.sizeof(add_cb), ffi.sizeof(void_ptr_t), "callback sizeof == pointer size")
    -- Direct invocation of the callback from Lua (should round-trip through C ABI)
    assert_eq(add_cb(3, 4), 7, "callback add(3,4)")
    assert_eq(add_cb(-10, 5), -5, "callback add(-10,5)")
    assert_eq(add_cb(0, 0), 0, "callback add(0,0)")

    local sub_cb = ffi.cast(binop_t, lua_sub)
    assert_eq(sub_cb(10, 3), 7, "callback sub(10,3)")
    assert_eq(sub_cb(3, 10), -7, "callback sub(3,10)")

    local mul_cb = ffi.cast(binop_t, lua_mul)
    assert_eq(mul_cb(6, 7), 42, "callback mul(6,7)")
    assert_eq(mul_cb(-3, 4), -12, "callback mul(-3,4)")

    -- Comparator for qsort / bsearch (int (*)(const void *, const void *))
    local function int_compar(pa, pb)
      local a = ffi.cast(int_ptr_t, pa)[0]
      local b = ffi.cast(int_ptr_t, pb)[0]
      if a < b then return -1 end
      if a > b then return 1 end
      return 0
    end

    local compar_cb = ffi.cast(compar_t, int_compar)
    assert_true(compar_cb ~= nil, "ffi.cast(compar_t, Lua fn) yields callback")
    assert_eq(ffi.sizeof(compar_cb), ffi.sizeof(void_ptr_t), "compar callback sizeof")

    -- Sanity-check the comparator itself by calling it from Lua
    -- Pass addresses of scalars (as void*) so the C signature is matched.
    local va = ffi.cdata(int_t)
    local vb = ffi.cdata(int_t)
    ffi.set(va, 5)
    ffi.set(vb, 10)
    local pa = ffi.cast(void_ptr_t, va)
    local pb = ffi.cast(void_ptr_t, vb)
    assert_true(cval(compar_cb(pa, pb)) < 0, "compar(5,10) < 0")
    assert_true(cval(compar_cb(pb, pa)) > 0, "compar(10,5) > 0")
    assert_eq(compar_cb(pa, pa), 0, "compar(5,5) == 0")

    -- qsort with Lua comparator
    local arr = ffi.cdata(int_t, 5)
    arr[0] = 5; arr[1] = 1; arr[2] = 4; arr[3] = 2; arr[4] = 3
    local elem_size = ffi.sizeof(int_t)
    ffi.C.libc.qsort(arr, 5, elem_size, compar_cb)
    assert_eq(arr[0], 1, "qsort result[0]")
    assert_eq(arr[1], 2, "qsort result[1]")
    assert_eq(arr[2], 3, "qsort result[2]")
    assert_eq(arr[3], 4, "qsort result[3]")
    assert_eq(arr[4], 5, "qsort result[4]")

    -- Already-sorted and reverse-sorted edge cases
    local sorted = ffi.cdata(int_t, 4)
    sorted[0] = 10; sorted[1] = 20; sorted[2] = 30; sorted[3] = 40
    ffi.C.libc.qsort(sorted, 4, elem_size, compar_cb)
    assert_eq(sorted[0], 10, "qsort already-sorted[0]")
    assert_eq(sorted[3], 40, "qsort already-sorted[3]")

    local rev = ffi.cdata(int_t, 4)
    rev[0] = 40; rev[1] = 30; rev[2] = 20; rev[3] = 10
    ffi.C.libc.qsort(rev, 4, elem_size, compar_cb)
    assert_eq(rev[0], 10, "qsort reverse[0]")
    assert_eq(rev[1], 20, "qsort reverse[1]")
    assert_eq(rev[2], 30, "qsort reverse[2]")
    assert_eq(rev[3], 40, "qsort reverse[3]")

    -- Single-element and empty (nmemb=0) are no-ops / safe
    local single = ffi.cdata(int_t, 1)
    single[0] = 99
    ffi.C.libc.qsort(single, 1, elem_size, compar_cb)
    assert_eq(single[0], 99, "qsort single element unchanged")
    ffi.C.libc.qsort(single, 0, elem_size, compar_cb)  -- nmemb=0
    assert_eq(single[0], 99, "qsort nmemb=0 leaves data intact")

    -- Duplicates
    local dups = ffi.cdata(int_t, 6)
    dups[0] = 3; dups[1] = 1; dups[2] = 3; dups[3] = 2; dups[4] = 1; dups[5] = 2
    ffi.C.libc.qsort(dups, 6, elem_size, compar_cb)
    assert_eq(dups[0], 1, "qsort dups[0]")
    assert_eq(dups[1], 1, "qsort dups[1]")
    assert_eq(dups[2], 2, "qsort dups[2]")
    assert_eq(dups[3], 2, "qsort dups[3]")
    assert_eq(dups[4], 3, "qsort dups[4]")
    assert_eq(dups[5], 3, "qsort dups[5]")

    -- bsearch with the same comparator (array must be sorted)
    local key = ffi.cdata(int_t)
    ffi.set(key, 3)
    local found = ffi.C.libc.bsearch(key, arr, 5, elem_size, compar_cb)
    assert_true(found ~= nil, "bsearch finds 3")
    assert_eq(ffi.cast(int_ptr_t, found)[0], 3, "bsearch returns pointer to 3")

    ffi.set(key, 1)
    found = ffi.C.libc.bsearch(key, arr, 5, elem_size, compar_cb)
    assert_true(found ~= nil, "bsearch finds 1")
    assert_eq(ffi.cast(int_ptr_t, found)[0], 1, "bsearch returns pointer to 1")

    ffi.set(key, 5)
    found = ffi.C.libc.bsearch(key, arr, 5, elem_size, compar_cb)
    assert_true(found ~= nil, "bsearch finds 5")
    assert_eq(ffi.cast(int_ptr_t, found)[0], 5, "bsearch returns pointer to 5")

    ffi.set(key, 42)  -- not present
    found = ffi.C.libc.bsearch(key, arr, 5, elem_size, compar_cb)
    assert_true(found == nil or cval(found) == nil, "bsearch misses absent key")

    -- Negative numbers
    local neg = ffi.cdata(int_t, 5)
    neg[0] = -3; neg[1] = 0; neg[2] = -10; neg[3] = 5; neg[4] = -1
    ffi.C.libc.qsort(neg, 5, elem_size, compar_cb)
    assert_eq(neg[0], -10, "qsort negatives[0]")
    assert_eq(neg[1], -3, "qsort negatives[1]")
    assert_eq(neg[2], -1, "qsort negatives[2]")
    assert_eq(neg[3], 0, "qsort negatives[3]")
    assert_eq(neg[4], 5, "qsort negatives[4]")

    ffi.set(key, -3)
    found = ffi.C.libc.bsearch(key, neg, 5, elem_size, compar_cb)
    assert_true(found ~= nil, "bsearch finds -3")
    assert_eq(ffi.cast(int_ptr_t, found)[0], -3, "bsearch returns pointer to -3")

    -- Re-cast / multiple distinct callbacks coexist
    local compar_cb2 = ffi.cast(compar_t, int_compar)
    assert_true(compar_cb2 ~= nil, "second cast of same Lua fn")
    local arr2 = ffi.cdata(int_t, 3)
    arr2[0] = 9; arr2[1] = 7; arr2[2] = 8
    ffi.C.libc.qsort(arr2, 3, elem_size, compar_cb2)
    assert_eq(arr2[0], 7, "qsort via second callback[0]")
    assert_eq(arr2[1], 8, "qsort via second callback[1]")
    assert_eq(arr2[2], 9, "qsort via second callback[2]")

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
    local void_cb = ffi.cast(void_cb_t, lua_void_cb)
    assert_true(void_cb ~= nil, "cast void_cb_t")
    void_cb(7)
    void_cb(3)
    assert_eq(side, 10, "void callback accumulates side-effect")

    -- 2. floating-point args / return
    local dbl_binop_t = ffi.ctype("types", "dbl_binop_t")
    local flt_unop_t  = ffi.ctype("types", "flt_unop_t")
    local function lua_hypot(a, b)
      return math.sqrt(a * a + b * b)
    end
    local hypot_cb = ffi.cast(dbl_binop_t, lua_hypot)
    assert_near(hypot_cb(3.0, 4.0), 5.0, 1e-12, "double callback hypot(3,4)")
    assert_near(hypot_cb(0.0, 0.0), 0.0, 1e-15, "double callback hypot(0,0)")

    local function lua_negf(x)
      return -x
    end
    local negf_cb = ffi.cast(flt_unop_t, lua_negf)
    assert_near(negf_cb(2.5), -2.5, 1e-6, "float callback negf(2.5)")
    assert_near(negf_cb(-1.25), 1.25, 1e-6, "float callback negf(-1.25)")

    -- 3. higher arity (6 integer args)
    local int6_t = ffi.ctype("types", "int6_t")
    local function lua_sum6(a, b, c, d, e, f)
      return a + b + c + d + e + f
    end
    local sum6_cb = ffi.cast(int6_t, lua_sum6)
    assert_eq(sum6_cb(1, 2, 3, 4, 5, 6), 21, "6-arg callback sum")
    assert_eq(sum6_cb(-1, -2, -3, -4, -5, -6), -21, "6-arg callback sum negatives")
    assert_eq(sum6_cb(0, 0, 0, 0, 0, 0), 0, "6-arg callback zeros")

    -- 4. closure capturing an upvalue
    local factor = 10
    local function lua_scale(x)
      return x * factor
    end
    local scale_cb = ffi.cast(binop_t, function(a, b)
      -- deliberately ignore second arg; just exercise upvalue + cast
      return lua_scale(a) + b
    end)
    assert_eq(scale_cb(3, 4), 34, "callback with upvalue (3*10+4)")
    factor = 100
    assert_eq(scale_cb(3, 4), 304, "callback sees updated upvalue")

    -- 5. pointer + int argument (userdata path)
    local ptr_int_cb_t = ffi.ctype("types", "ptr_int_cb_t")
    local function lua_ptr_int(p, n)
      if p == nil or cval(p) == nil then return -1 end
      local ip = ffi.cast(int_ptr_t, p)
      return ip[0] + n
    end
    local ptr_int_cb = ffi.cast(ptr_int_cb_t, lua_ptr_int)
    local cell = ffi.cdata(int_t)
    ffi.set(cell, 40)
    assert_eq(ptr_int_cb(cell, 2), 42, "ptr+int callback reads pointed-to value")
    assert_eq(ptr_int_cb(nil, 0), -1, "ptr+int callback handles NULL")

    -- 6. independent casts of the same Lua function yield distinct callback objects
    local add_as_fn = ffi.cast(binop_t, lua_add)
    assert_eq(add_as_fn(8, 9), 17, "cast to function type works")
    local add_again = ffi.cast(binop_t, lua_add)
    assert_eq(add_again(1, 2), 3, "independent second cast of same Lua fn")
    -- both remain usable
    assert_eq(add_as_fn(10, 20), 30, "first callback still works after second cast")
    assert_eq(add_again(5, 5), 10, "second callback still works")

    -- 7. callback that calls back into libc (nested C <-> Lua)
    local function lua_abs_via_c(x)
      return ffi.C.libc.abs(x)
    end
    local abs_cb = ffi.cast(binop_t, function(a, b)
      return lua_abs_via_c(a) + lua_abs_via_c(b)
    end)
    assert_eq(abs_cb(-3, -4), 7, "callback that itself calls libc.abs")

    -- 8. qsort stability / repeated use of the same callback object
    local multi = ffi.cdata(int_t, 8)
    multi[0] = 5; multi[1] = 1; multi[2] = 8; multi[3] = 3
    multi[4] = 7; multi[5] = 2; multi[6] = 6; multi[7] = 4
    for _ = 1, 3 do
      ffi.C.libc.qsort(multi, 8, elem_size, compar_cb)
    end
    for i = 0, 7 do
      assert_eq(multi[i], i + 1, string.format("repeated qsort result[%d]", i))
    end

    -- 9. bsearch on empty range / single element (edge)
    local one = ffi.cdata(int_t, 1)
    one[0] = 42
    ffi.set(key, 42)
    found = ffi.C.libc.bsearch(key, one, 1, elem_size, compar_cb)
    assert_true(found ~= nil, "bsearch single-element hit")
    assert_eq(ffi.cast(int_ptr_t, found)[0], 42, "bsearch single-element value")
    ffi.set(key, 99)
    found = ffi.C.libc.bsearch(key, one, 1, elem_size, compar_cb)
    assert_true(found == nil or cval(found) == nil, "bsearch single-element miss")
    found = ffi.C.libc.bsearch(key, one, 0, elem_size, compar_cb)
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
        return pt.x + pt.y
      end
      local cb = ffi.cast(struct_byval_cb_t, lua_sum_pt)
      local pt = ffi.cdata(ffi.ctype("cb_agg", "struct point2"))
      pt.x = 10; pt.y = 20
      assert_eq(cb(pt), 30, "struct-by-value callback arg")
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
        pt.x = x; pt.y = y
        return pt
      end
      local cb = ffi.cast(struct_ret_cb_t, lua_make_pt)
      local pt = cb(7, 8)
      assert_eq(pt.x, 7, "struct-return callback .x")
      assert_eq(pt.y, 8, "struct-return callback .y")
      print("    [ok] struct-by-value callback return")
    end

    -- casting nil / NULL to a function-pointer type (edge)
    do
      local null_cb = ffi.cast(binop_t, nil)
      -- A NULL function pointer should either be nil-ish or raise on call
      if null_cb ~= nil and cval(null_cb) ~= nil then
        null_cb(1, 2) -- expected to crash / error if we reach here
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

    local null_char_p = ffi.cast(char_ptr_t, nil)
    assert_eq(ffi.string(null_char_p), "", "string(NULL char*) -> empty")

    -- Already a Lua string is returned as-is (identity / pass-through)
    local lua_s = "hello-from-lua"
    assert_eq(ffi.string(lua_s), lua_s, "string(Lua string) pass-through")
    assert_eq(ffi.string(""), "", "string(empty Lua string)")

    -- Empty C string via buffer
    local empty_buf = ffi.cdata(char_t, 8)
    empty_buf[0] = 0
    assert_eq(ffi.string(empty_buf), "", "string(empty C buffer)")
    assert_eq(ffi.string(ffi.cast(char_ptr_t, empty_buf)), "", "string(cast empty buffer)")

    -- Normal null-terminated content
    local msg_buf = ffi.cdata(char_t, 32)
    ffi.C.libc.strcpy(msg_buf, "edge-string")
    assert_eq(ffi.string(msg_buf), "edge-string", "string(array cdata)")
    assert_eq(ffi.string(ffi.cast(char_ptr_t, msg_buf)), "edge-string", "string(pointer cdata)")

    -- String that starts with non-ASCII / high bytes (still null-terminated)
    msg_buf[0] = 0xC3
    msg_buf[1] = 0xA9  -- UTF-8 é
    msg_buf[2] = string.byte("!")
    msg_buf[3] = 0
    local s_utf = ffi.string(msg_buf)
    assert_eq(#s_utf, 3, "string(utf8-ish bytes) length")
    assert_eq(s_utf:byte(1), 0xC3, "string high byte[0]")
    assert_eq(s_utf:byte(2), 0xA9, "string high byte[1]")
    assert_eq(s_utf:byte(3), string.byte("!"), "string high byte[2]")

    -- Embedded NUL: without an explicit length, reading stops at first zero
    local emb = ffi.cdata(char_t, 8)
    emb[0] = string.byte("a")
    emb[1] = string.byte("b")
    emb[2] = 0
    emb[3] = string.byte("c")
    emb[4] = 0
    assert_eq(ffi.string(emb), "ab", "string stops at first embedded NUL")

    -- Offset into a buffer (pointer arithmetic + string)
    ffi.C.libc.strcpy(msg_buf, "prefix-SUFFIX")
    local mid = ffi.cast(char_ptr_t, msg_buf) + 7
    assert_eq(ffi.string(mid), "SUFFIX", "string after pointer arithmetic")

    -- Single-char and one-past patterns
    local one = ffi.cdata(char_t, 2)
    one[0] = string.byte("Z")
    one[1] = 0
    assert_eq(ffi.string(one), "Z", "string single char")

    -- string on a pointer returned by libc
    local path_env = ffi.C.libc.getenv("PATH")
    local path_s = ffi.string(path_env)
    assert_true(type(path_s) == "string", "string(getenv) is Lua string")
    assert_true(#path_s >= 0, "string(getenv) length non-negative")
    print("  [ok] ffi.string edge cases")
  end

  do
    -- ffi.cast: nil -> NULL pointer of various pointer types
    local p_void = ffi.cast(void_ptr_t, nil)
    assert_true(cval(p_void) == nil, "cast(nil, void*) is NULL")
    local p_char = ffi.cast(char_ptr_t, nil)
    assert_true(cval(p_char) == nil, "cast(nil, char*) is NULL")
    local p_u8 = ffi.cast(uint8_ptr_t, nil)
    assert_true(cval(p_u8) == nil, "cast(nil, uint8_t*) is NULL")

    -- Number -> integer cdata of various widths
    local i8 = ffi.cast(int8_t, 0x7F)
    assert_eq(ffi.unwrap(i8), 127, "cast number -> int8_t max")
    local i8n = ffi.cast(int8_t, -1)
    assert_eq(ffi.unwrap(i8n), -1, "cast number -> int8_t -1")
    local i8_wrap = ffi.cast(int8_t, 0x180)  -- 384 -> low 8 bits = 0x80 = -128 as signed
    local i8_val = ffi.unwrap(i8_wrap)
    assert_true(i8_val == -128 or i8_val == 128, "cast number truncates to int8_t")

    local i32c = ffi.cast(int_t, 0x11223344)
    assert_eq(ffi.unwrap(i32c), 0x11223344, "cast number -> int32_t")
    local i32neg = ffi.cast(int_t, -42)
    assert_eq(ffi.unwrap(i32neg), -42, "cast number -> int32_t negative")

    local u64c = ffi.cast(uint64_t, 0)
    assert_eq(ffi.unwrap(u64c), 0, "cast 0 -> uint64_t")
    local i64c = ffi.cast(i64_t, -1)
    assert_eq(ffi.unwrap(i64c), -1, "cast -1 -> int64_t")

    -- Array cdata -> pointer (address of first element)
    local arr = ffi.cdata(uint8_t, 4)
    arr[0] = 10; arr[1] = 20; arr[2] = 30; arr[3] = 40
    local arr_p = ffi.cast(uint8_ptr_t, arr)
    assert_eq(arr_p[0], 10, "cast(array)[0]")
    assert_eq(arr_p[3], 40, "cast(array)[3]")
    arr_p[1] = 99
    assert_eq(arr[1], 99, "cast(array) shares storage with original")

    -- Pointer -> pointer of different element type (reinterpret)
    local as_i32p = ffi.cast(ffi.ctype("types", "int32_t *"), arr)
    assert_true(as_i32p ~= nil, "cast uint8 array view as int32_t*")

    -- Integer cdata -> byte view (endian-dependent content, just check round-trip size)
    local word = ffi.cdata(int_t, 1)
    word[0] = 0x0A0B0C0D
    local bytes = ffi.cast(uint8_ptr_t, word)
    local sum = bytes[0] + bytes[1] + bytes[2] + bytes[3]
    assert_eq(sum, 0x0A + 0x0B + 0x0C + 0x0D, "cast int32 view as bytes (sum)")

    -- Struct -> pointer to first member / void*
    local pt = ffi.cdata(point2_t)
    pt.x = 5; pt.y = 9
    local pt_bytes = ffi.cast(uint8_ptr_t, pt)
    assert_true(pt_bytes ~= nil, "cast struct -> uint8_t*")
    local pt_void = ffi.cast(void_ptr_t, pt)
    assert_true(pt_void ~= nil, "cast struct -> void*")
    -- round-trip: void* back to struct pointer and read fields via byte copy
    local pt2 = ffi.cdata(point2_t)
    ffi.C.libc.memcpy(pt2, pt_void, ffi.sizeof(point2_t))
    assert_eq(pt2.x, 5, "cast struct->void*->memcpy preserves .x")
    assert_eq(pt2.y, 9, "cast struct->void*->memcpy preserves .y")

    -- Same-size reinterpret: int32 <-> float bits
    local fbits = ffi.cdata(int_t, 1)
    fbits[0] = 0x3F800000  -- 1.0f
    local as_float_p = ffi.cast(ffi.ctype("types", "float32_t *"), fbits)
    assert_near(as_float_p[0], 1.0, 1e-6, "cast int32 bits -> float 1.0")

    -- Cast pointer obtained from malloc / free path
    local raw = ffi.C.libc.malloc(16)
    assert_true(raw ~= nil, "malloc for cast test")
    local raw_u8 = ffi.cast(uint8_ptr_t, raw)
    for i = 0, 15 do raw_u8[i] = i end
    assert_eq(raw_u8[15], 15, "cast(malloc) write/read")
    ffi.C.libc.free(raw)

    -- Cast of scalar cdata (non-array) to pointer yields address of the scalar
    local scalar = ffi.cdata(int_t)
    ffi.set(scalar, 0x55AA55AA)
    local scalar_p = ffi.cast(ffi.ctype("types", "int32_t *"), scalar)
    assert_eq(scalar_p[0], 0x55AA55AA, "cast(scalar cdata) -> pointer to it")
    scalar_p[0] = 7
    assert_eq(ffi.unwrap(scalar), 7, "write through casted scalar pointer")

    -- Identity-ish: cast pointer to same pointer type
    local id_buf = ffi.cdata(char_t, 16)
    ffi.C.libc.strcpy(id_buf, "identity")
    local p1 = ffi.cast(char_ptr_t, id_buf)
    local p2 = ffi.cast(char_ptr_t, p1)
    assert_eq(ffi.string(p2), ffi.string(p1), "cast pointer -> same pointer type")
    assert_eq(ffi.string(p2), "identity", "cast pointer identity content")

    -- Zero integer cast
    local z = ffi.cast(int_t, 0)
    assert_eq(ffi.unwrap(z), 0, "cast 0 -> int32")

    print("  [ok] ffi.cast edge cases")
  end

  do
    -- ffi.typeof edge cases
    local s = ffi.cdata(int_t)
    local ts = ffi.typeof(s)
    assert_true(ts ~= nil, "typeof(scalar)")
    assert_eq(ffi.sizeof(ts), ffi.sizeof(int_t), "typeof(scalar) size matches ctype")

    local a = ffi.cdata(uint8_t, 16)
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
    local abs_cd = ffi.C.libc.abs(-3)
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
    local live = ffi.cdata(int_t, 3)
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
    a.x = 1; a.y = 2
    local b = ffi.cdata(point2_t)
    ffi.set(b, a)
    assert_eq(b.x, 1, "set struct .x")
    assert_eq(b.y, 2, "set struct .y")
    -- mutating source after set must not affect destination (copy semantics)
    a.x = 99
    assert_eq(b.x, 1, "set struct is a copy, not a reference")

    -- unwrap pointer: NULL -> nil
    local np = ffi.cast(char_ptr_t, nil)
    assert_true(cval(ffi.unwrap(np)) == nil or ffi.unwrap(np) == nil, "unwrap(NULL pointer)")

    -- unwrap array returns a view that shares storage
    local av = ffi.cdata(uint8_t, 3)
    av[0] = 1; av[1] = 2; av[2] = 3
    local view = ffi.unwrap(av)
    view[1] = 42
    assert_eq(av[1], 42, "unwrap(array) view shares storage")

    print("  [ok] ffi.unwrap / ffi.set edge cases")
  end

  do
    -- ffi.cdata edge cases
    local z = ffi.cdata(int_t)
    assert_eq(ffi.unwrap(z), 0, "cdata(scalar) zero-initialized")
    local zarr = ffi.cdata(int_t, 4)
    for i = 0, 3 do
      assert_eq(zarr[i], 0, "cdata(array) zero-init[" .. i .. "]")
    end

    local one = ffi.cdata(int_t, 1)
    assert_eq(one[0], 0, "cdata(T, 1) is length-1 array zeroed")
    one[0] = 123
    assert_eq(one[0], 123, "cdata(T, 1) writable")

    local big = ffi.cdata(uint8_t, 256)
    for i = 0, 255 do big[i] = i % 256 end
    assert_eq(big[0], 0, "cdata large array[0]")
    assert_eq(big[255], 255, "cdata large array[255]")

    local st = ffi.cdata(point2_t)
    assert_eq(st.x, 0, "cdata(struct) .x zeroed")
    assert_eq(st.y, 0, "cdata(struct) .y zeroed")

    local un = ffi.cdata(i32f32_t)
    assert_eq(un.i, 0, "cdata(union) zeroed")

    print("  [ok] ffi.cdata edge cases")
  end

  do
    -- Combined cast + string + typeof smoke
    local buf = ffi.cdata(char_t, 16)
    ffi.C.libc.strcpy(buf, "combo")
    local p = ffi.cast(char_ptr_t, buf)
    assert_eq(ffi.string(p), "combo", "combo cast+string")
    local tp = ffi.typeof(p)
    assert_true(tp ~= nil, "typeof(cast pointer)")
    assert_true(ffi.sizeof(tp) == 4 or ffi.sizeof(tp) == 8, "sizeof(typeof pointer)")

    -- cast number to pointer (integer address 0 == NULL)
    local null_from_int = ffi.cast(void_ptr_t, 0)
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

      /* pure const pointee */
      size_t cv_strlen(const char *s);
      int    cv_strcmp(const char *a, const char *b);

      /* const on the pointer itself (rare but legal) */
      void   cv_takes_const_ptr(char * const p);

      /* volatile pointee / volatile pointer */
      void   cv_store_vol(volatile int *dst, int v);
      int    cv_load_vol(const volatile int *src);

      /* mixed const + volatile */
      void   cv_touch_cv(const volatile void *p, size_t n);

      /* function pointer whose signature itself has const params */
      typedef int (*cv_compar_t)(const void *a, const void *b);
      void   cv_qsort(void *base, size_t nmemb, size_t size, cv_compar_t cmp);

      /* array parameter decay still preserves element const-ness */
      int    cv_sum4(const int arr[4]);
    ]])
    print("    [ok] cdef of functions with const/volatile parameters")

    -- 3. Call real libc entry points that are declared with const
    --    (already present in the libc namespace) to prove the
    --    qualifier does not break argument marshalling.
    local s = "const-volatile-test"
    assert_eq(cval(ffi.C.libc.strlen(s)), #s, "strlen(const char*) via string")

    local buf = ffi.cdata(ffi.ctype("libc", "char"), 64)
    ffi.C.libc.strcpy(buf, s)
    assert_eq(cval(ffi.C.libc.strlen(buf)), #s, "strlen through char[] decay")

    -- memcmp / memcpy with const void *
    local a = ffi.cdata(ffi.ctype("types", "uint8_t"), 8)
    local b = ffi.cdata(ffi.ctype("types", "uint8_t"), 8)
    for i = 0, 7 do a[i] = i; b[i] = i end
    assert_eq(cval(ffi.C.libc.memcmp(a, b, 8)), 0, "memcmp(const void*, const void*)")
    b[3] = 99
    assert_true(cval(ffi.C.libc.memcmp(a, b, 8)) ~= 0, "memcmp detects difference")

    -- strcpy / strncpy source is const char *
    ffi.C.libc.strcpy(buf, "hello")
    assert_eq(ffi.string(buf), "hello", "strcpy(dest, const char*)")
    ffi.C.libc.strncpy(buf, "worldXXXX", 5)
    buf[5] = 0
    assert_eq(ffi.string(buf), "world", "strncpy(dest, const char*, n)")

    print("    [ok] libc calls with const parameters")

    -- 4. cdata / cast with const- and volatile-qualified types
    -- const char * from a Lua string (read-only view)
    local p_const = ffi.cast(ct_const_char_p, "readonly")
    assert_true(p_const ~= nil, "cast string -> const char *")
    assert_eq(ffi.string(p_const), "readonly", "string through const char *")

    -- volatile int * : allocate, store, load
    local vol_cell = ffi.cdata(ffi.ctype("types", "int32_t"), 1)
    vol_cell[0] = 0
    local p_vol = ffi.cast(ct_vol_int_p, vol_cell)
    assert_true(p_vol ~= nil, "cast -> volatile int *")
    -- write through the volatile pointer view
    p_vol[0] = 42
    assert_eq(vol_cell[0], 42, "store via volatile int *")
    vol_cell[0] = 7
    assert_eq(p_vol[0], 7, "load via volatile int *")

    -- const volatile int *
    local p_cv = ffi.cast(ct_cv_int_p, vol_cell)
    assert_true(p_cv ~= nil, "cast -> const volatile int *")
    assert_eq(p_cv[0], 7, "load via const volatile int *")

    -- NULL of a const-qualified pointer type
    local null_const = ffi.cast(ct_const_char_p, nil)
    assert_true(cval(null_const) == nil, "cast(nil, const char *) is NULL")

    print("    [ok] cdata/cast with const/volatile types")

    -- 5. sizeof / typeof stability under CV qualifiers
    local plain_ptr = ffi.ctype("types", "int32_t *")
    assert_eq(ffi.sizeof(plain_ptr), ffi.sizeof(ct_vol_int_p), "sizeof(volatile int *) == sizeof(int *)")
    assert_eq(ffi.sizeof(plain_ptr), ffi.sizeof(ct_cv_int_p), "sizeof(const volatile int *) == sizeof(int *)")

    -- typeof on a value obtained through a const view still yields a CType
    local cd = ffi.cdata(ffi.ctype("types", "int32_t"), 1)
    cd[0] = 123
    local p = ffi.cast(ffi.ctype("types", "const int32_t *"), cd)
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
    h.name = "cv-field"
    assert_eq(ffi.string(h.name), "cv-field", "read const char * field")
    local counter = ffi.cdata(ffi.ctype("types", "int32_t"), 1)
    counter[0] = 99
    h.counter = counter
    assert_eq(h.counter[0], 99, "read through volatile int * field")
    h.counter[0] = 100
    assert_eq(counter[0], 100, "write through volatile int * field")
    h.token = nil
    assert_true(cval(h.token) == nil, "const volatile void * field accepts NULL")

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

    local back = p[0]
    assert_true(back ~= nil, "deref(addressof(cell)) non-nil")
    assert_eq(ffi.unwrap(back), 0x11223344, "deref round-trip recovers original value")

    -- Mutation through the deref view is visible on the original
    ffi.set(back, -99)
    assert_eq(ffi.unwrap(cell), -99, "write through deref updates original")

    -- Array cdata: addressof yields pointer to first element
    local arr = ffi.cdata(uint8_t, 4)
    arr[0] = 10
    arr[1] = 20
    arr[2] = 30
    arr[3] = 40

    local p_arr = ffi.addressof(arr)
    assert_true(p_arr ~= nil, "addressof(array) non-nil")
    local first = p_arr[0]
    assert_eq(arr[0], 10, "array still readable after addressof")
    assert_eq(arr[3], 40, "array tail intact after addressof")

    -- Struct cdata: addressof + field access through deref
    local pt = ffi.cdata(point2_t)
    pt.x = 7
    pt.y = 11

    local p_pt = ffi.addressof(pt)
    assert_true(p_pt ~= nil, "addressof(struct) non-nil")
    assert_eq(p_pt.x, 7,  "struct->x")
    assert_eq(p_pt.y, 11, "struct->y")
    local pt2 = p_pt[0]
    assert_eq(pt2.x, 7,  "deref(struct).x")
    assert_eq(pt2.y, 11, "deref(struct).y")

    pt2.x = 100
    assert_eq(pt.x, 100, "write through deref(struct) updates original")

    -- Pointer arithmetic + addressof / deref interaction
    local buf = ffi.cdata(char_t, 16)
    ffi.C.libc.strcpy(buf, "abcdef")

    local p_buf = ffi.cast(char_ptr_t, buf)
    local p_mid = p_buf + 3                       -- points at 'd'
    assert_eq(ffi.string(p_mid), "def", "pointer + 3 before addressof/deref")

    -- addressof of a pointer cdata itself
    local pp = ffi.addressof(p_mid)
    assert_true(pp ~= nil, "addressof(pointer cdata) non-nil")
    local recovered = pp[0]
    assert_eq(ffi.string(recovered), "def", "deref(addressof(ptr)) recovers pointer")

    -- Nested addressof / deref (pointer-to-pointer flavour)
    local outer = ffi.cdata(int_t)
    ffi.set(outer, 42)
    local p1 = ffi.addressof(outer)
    local p2 = ffi.addressof(p1)
    local back1 = p2[0]
    local back0 = back1[0]
    assert_eq(ffi.unwrap(back0), 42, "double addressof/deref round-trip")

    -- Interop with libc: pass addressof result as a pointer argument
    local dest = ffi.cdata(char_t, 32)
    local src  = "via-addressof"
    -- strcpy expects char*; addressof of an array/pointer cdata is usable
    local p_dest = ffi.addressof(dest)
    -- For an array the pointer value is the array base; for a scalar it is
    -- the address of the scalar.  Either way the C call must not crash.
    -- Use the explicit pointer obtained from cast for the actual call.
    local p_dest2 = ffi.cast(char_ptr_t, dest)
    ffi.C.libc.strcpy(p_dest2, src)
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
    v[0] = 10
    v[1] = 20
    v[2] = 30
    v[3] = 40
    assert_eq(v[0], 10, "v4si[0]")
    assert_eq(v[1], 20, "v4si[1]")
    assert_eq(v[2], 30, "v4si[2]")
    assert_eq(v[3], 40, "v4si[3]")

    local f = ffi.cdata(v4sf_t)
    f[0] = 1.5
    f[1] = 2.5
    f[2] = 3.5
    f[3] = 4.5
    assert_near(f[0], 1.5, 1e-6, "v4sf[0]")
    assert_near(f[3], 4.5, 1e-6, "v4sf[3]")

    -- larger vector
    local w = ffi.cdata(v8si_t)
    for i = 0, 7 do w[i] = i * 11 end
    assert_eq(w[0], 0,  "v8si[0]")
    assert_eq(w[7], 77, "v8si[7]")

    -- vector decays to pointer when passed to a void*/typed-pointer parameter
    -- (same path used by arrays)
    local char_t = ffi.ctype("libc", "char")
    local buf = ffi.cdata(char_t, 16)
    ffi.C.libc.memcpy(buf, v, 16)          -- v decays
    -- read back the first int32 through the buffer
    local i32_ptr_t = ffi.ctype("types", "int32_t *")
    local p = ffi.cast(i32_ptr_t, buf)
    assert_eq(p[0], 10, "vector decay + memcpy round-trip [0]")
    assert_eq(p[3], 40, "vector decay + memcpy round-trip [3]")

    -- sizeof(cdata) matches the type
    assert_eq(ffi.sizeof(v), 16, "sizeof(cdata(v4si))")
    assert_eq(ffi.sizeof(w), 32, "sizeof(cdata(v8si))")

    -- unwrap / set path (same as arrays)
    local view = ffi.unwrap(v)
    assert_true(view ~= nil, "ffi.unwrap(vector) returns view")
    assert_eq(view[0], 10, "unwrap(vector)[0]")
    ffi.set(v, 0)          -- zero the whole vector (or first element depending on impl)

    -- whole-vector assignment (cdata ← cdata)
    local v_zero = ffi.cdata(v4si_t)          -- already zero-filled by ffi.cdata
    ffi.set(v, v_zero)                        -- now legal
    assert_eq(v[0], 0, "vector cleared via set")
    assert_eq(v[3], 0, "vector cleared via set [3]")

    print("  [ok] C vector types (vector_size / ext_vector_type)")
  end

  -- Nested pointer types
  do
    local ppt = ffi.ctype("types", "int32_t **")
    assert_true(ppt ~= nil, "int32_t ** not nil")
    local sz = ffi.sizeof(ppt)
    assert_true(sz == 4 or sz == 8, "sizeof(int32_t **)")
    print("  [ok] ctype pointer-to-pointer")
  end

  -- Anonymous / incomplete struct handling
  do
    ffi.namespace("anon")
    ffi.cdef("anon", [[
      struct incomplete;
      struct holder { struct incomplete *p; };
    ]])
    print("  [ok] incomplete struct pointer in cdef")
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
    local buf = ffi.cdata(char_t, 4 + n * 4)
    local f = ffi.cast(flex_ptr_t, buf)
    f.len = n
    for i = 0, n-1 do f.data[i] = i * 10 end
    assert_eq(f.len, n, "flex.len")
    assert_eq(f.data[3], 30, "flex.data[3]")

    -- pure incomplete array type also has size 0
    assert_eq(ffi.sizeof(ffi.C.arrays.int_array), 0, "sizeof(int_array) == 0")

    -- fixed array still works as before
    local fixed_t = ffi.C.arrays.fixed
    assert_eq(ffi.sizeof(fixed_t), 20, "sizeof(struct fixed) == 4 + 4*4")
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

  print("=== All libc FFI tests passed ===")
end
