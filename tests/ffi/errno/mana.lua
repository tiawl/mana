dofile("../common.lua")

-- Linux errno / open flags (numeric values; not exported as Lua globals by cdef).
local EPERM  = 1
local ENOENT = 2
local EIO    = 5
local EBADF  = 9
local EACCES = 13
local EINVAL = 22
local ENOSYS = 38
local O_RDONLY = 0
local F_OK = 0

local function errno_ptr()
  return ffi.call(ffi.C.libc.__errno_location)
end

local function get_errno()
  return cval(ffi.ptr_deref(errno_ptr()))
end

local function set_errno(v)
  ffi.ptr_new_deref(errno_ptr(), ch(v))
end

local function clear_errno()
  set_errno(0)
end

function build:testSuite()
  -- basic get / set of the thread-local errno
  do
    clear_errno()
    assert_eq(get_errno(), 0, "errno starts at 0 after clear")

    set_errno(42)
    assert_eq(get_errno(), 42, "errno set to 42 is readable")

    set_errno(0)
    assert_eq(get_errno(), 0, "errno cleared back to 0")

    set_errno(EINVAL)
    assert_eq(get_errno(), 22, "errno set to EINVAL (22)")

    io.stderr:write("[ok] basic errno get/set\n")
  end

  -- a failing C call sets errno; value survives mana allocations
  do
    clear_errno()
    -- open() of a path that cannot exist -> -1 and ENOENT
    local bad = "/tmp/mana-errno-surely-missing-" .. tostring(math.random(1, 1000000000))
    local fd = ffi.call(ffi.C.libc.open, cstr(bad), i(O_RDONLY))
    assert_eq(fd, -1, "open(nonexistent) returns -1")
    local err_after_open = get_errno()
    assert_eq(err_after_open, ENOENT, "open(nonexistent) sets ENOENT")

    -- Force mana-controlled allocations; errno must be preserved.
    local _a = ffi.cdata(int32_t)
    local _b = i32_arr(64)
    local _c = ffi.cdata(point2_t)
    local _d = u8_arr(1024)
    for i = 0, 63 do ffi.arr_new_index(_b, i, u8(i)) end

    assert_eq(get_errno(), err_after_open, "errno survives scalar/array/struct allocations")

    -- Return-value allocation path of a successful call must not clobber either.
    local abs_res = ffi.call(ffi.C.libc.abs, i(-7))
    assert_eq(abs_res, 7, "abs(-7) == 7 (successful call)")
    -- abs() is not specified to clear errno; our preservation must keep ENOENT.
    assert_eq(get_errno(), err_after_open, "errno survives a subsequent successful ffi.call + return cdata")

    io.stderr:write("[ok] errno preserved across allocations after failing open\n")
  end

  -- access() failure + many mixed allocations
  do
    clear_errno()
    local rc = ffi.call(ffi.C.libc.access, cstr("/no/such/mana/errno/path"), i(F_OK))
    assert_eq(rc, -1, "access(nonexistent) returns -1")
    local err = get_errno()
    assert_true(err == ENOENT or err == EACCES, "access sets ENOENT or EACCES")

    -- Burst of allocations of varying sizes / alignments.
    for n = 1, 32 do
      local arr = u8_arr(n * 8)
      ffi.arr_new_index(arr, 0, i32(n))
    end
    local big = u8_arr(4096)
    ffi.arr_new_index(big, 0, i32(1))
    ffi.arr_new_index(big, 4095, i32(2))

    assert_eq(get_errno(), err, "errno survives burst of mixed-size allocations")

    io.stderr:write("[ok] errno preserved across allocation burst after access()\n")
  end

  -- void-returning call path still preserves errno
  do
    set_errno(EIO)
    assert_eq(get_errno(), EIO, "precondition: errno is EIO")

    -- srand returns void; exercises the void return branch in Ffi.call.
    ffi.call(ffi.C.libc.srand, u(12345))
    assert_eq(get_errno(), EIO, "errno survives void-returning ffi.call (srand)")

    io.stderr:write("[ok] errno preserved across void-returning call\n")
  end

  -- read() on a bad fd sets EBADF; survives post-call bookkeeping
  do
    clear_errno()
    local buf = u8_arr(16)
    local n = ffi.call(ffi.C.libc.read, i(-1), ffi.address_of(buf), sz(16))
    assert_eq(n, -1, "read(-1, ...) returns -1")
    local err = get_errno()
    assert_eq(err, EBADF, "read(-1) sets EBADF")

    -- Construct more return values / cdata after the failing call.
    local x = ffi.call(ffi.C.libc.abs, i(0))
    assert_eq(x, 0, "abs(0) after failing read")
    local y = (function() local c=ffi.cdata(int64_t); ffi.ptr_new_deref(ffi.address_of(c), i32(99)); return c end)()
    assert_eq(ffi.number_from_int(y), 99, "int64 cdata after failing read")

    assert_eq(get_errno(), err, "EBADF survives post-call bookkeeping and further calls")

    io.stderr:write("[ok] EBADF preserved after read(-1) and subsequent activity\n")
  end

  -- callback trampoline preserves errno for the C caller
  --
  -- We install a Lua callback that deliberately allocates and mutates Lua
  -- state.  Before invoking it we plant a known errno; after the callback
  -- returns to us via ffi.call the value must still be intact.
  do
    local binop_t = ffi.ctype("libc", "int (*)(int, int)")
    local function lua_add(a, b)
      -- Force mana allocations inside the callback.
      local tmp = i32_arr(8)
      for i = 0, 7 do ffi.arr_new_index(tmp, i, i32(i)) end
      local s = ffi.cdata(point2_t)
      ffi.struct_new_index(s, "x", i32(a))
      ffi.struct_new_index(s, "y", i32(b))
      return i(a + b)
    end
    local cb = ffi.callback(binop_t, lua_add)
    assert_true(cb ~= nil, "callback created")

    set_errno(EINVAL)
    local sum = ffi.call(cb, i(3), i(4))
    assert_eq(sum, 7, "callback add(3,4) == 7")
    assert_eq(get_errno(), EINVAL, "errno preserved across callback entry/exit")

    -- Also check that a failing libc call's errno survives a later callback.
    clear_errno()
    local rc = ffi.call(ffi.C.libc.access, cstr("/mana-errno-cb-missing"), i(F_OK))
    assert_eq(rc, -1, "access for callback test returns -1")
    local err = get_errno()
    assert_true(err ~= 0, "access left a non-zero errno")

    local sum2 = ffi.call(cb, i(10), i(20))
    assert_eq(sum2, 30, "callback add(10,20) == 30")
    assert_eq(get_errno(), err, "errno from access survives a subsequent callback")

    io.stderr:write("[ok] errno preserved across callback trampoline\n")
  end

  -- Edge cases
  do
    -- Zero-size-ish / minimal allocations must not clobber errno.
    set_errno(ENOSYS)
    local z = ffi.cdata(int32_t)
    assert_eq(ffi.number_from_int(z), 0, "minimal scalar allocation")
    assert_eq(get_errno(), ENOSYS, "errno survives minimal scalar allocation")

    -- Large allocation
    local large = u8_arr(64 * 1024)
    ffi.arr_new_index(large, 0, i32(0xab))
    ffi.arr_new_index(large, 64 * 1024 - 1, i32(0xcd))
    assert_eq(get_errno(), ENOSYS, "errno survives large (64KiB) allocation")

    -- Setting errno to 0 is a valid edge value and must stick.
    set_errno(0)
    local _ = (function() local c=ffi.cdata(int32_t); ffi.ptr_new_deref(ffi.address_of(c), i32(1)); return c end)()
    assert_eq(get_errno(), 0, "errno 0 survives allocation")

    -- Negative sentinel (some code paths use -1); still a c_int value.
    set_errno(-1)
    local _2 = i32_arr(4)
    assert_eq(get_errno(), -1, "errno -1 survives allocation")

    -- Restoring a previously observed non-zero value after clear.
    set_errno(EPERM)
    local saved = get_errno()
    clear_errno()
    assert_eq(get_errno(), 0, "cleared")
    set_errno(saved)
    assert_eq(get_errno(), EPERM, "restored EPERM")

    io.stderr:write("[ok] errno edge cases (0, -1, large alloc, restore)\n")
  end

  -- Error / failure-mode cases (API misuse and documented limits)
  do
    -- 1. Double-fault style: two failing calls in a row; last errno wins.
    clear_errno()
    local r1 = ffi.call(ffi.C.libc.access, cstr("/mana-errno-double-fault"), i(F_OK))
    assert_eq(r1, -1, "first failing access")
    local e1 = get_errno()
    assert_true(e1 ~= 0, "first failure sets errno")

    local buf = u8_arr(4)
    local r2 = ffi.call(ffi.C.libc.read, i(-1), ffi.address_of(buf), sz(1))
    assert_eq(r2, -1, "second failing read")
    local e2 = get_errno()
    assert_eq(e2, EBADF, "second failure overwrites errno with EBADF")
    assert_true(e2 ~= e1 or e1 == EBADF, "second errno differs from first (or both EBADF)")

    -- 2. Successful call after failure: errno is *not* required to be cleared
    --    by the C function, and mana must not clear it either.
    set_errno(EINVAL)
    local v = ffi.call(ffi.C.libc.abs, i(5))
    assert_eq(v, 5, "successful abs after planted EINVAL")
    assert_eq(get_errno(), EINVAL, "mana does not clear errno on successful call")

    -- 3. strerror must be callable with the preserved errno (smoke test that
    --    the numeric value is still a real errno code).
    set_errno(ENOENT)
    local msg_cd = ffi.call(ffi.C.libc.strerror, i(ENOENT))
    assert_true(msg_cd ~= nil, "strerror(ENOENT) returns non-null")
    -- We do not depend on the exact English text; just that it is non-empty.
    local first = cval(ffi.ptr_deref(ffi.ptr_cast(ffi.ctype("libc", "char *"), msg_cd)))
    assert_true(first ~= 0, "strerror(ENOENT) yields a non-empty C string")

    io.stderr:write("[ok] error-mode cases (double fault, no auto-clear, strerror)\n")
  end

  io.stderr:write("[ok] errno preservation\n")
end
