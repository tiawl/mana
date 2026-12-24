dofile("../common.lua")

-- Linux errno / open flags (numeric values; not exported as Lua globals by cdef).
local EPERM  = 1
local ENOENT = 2
local EIO    = 5
local EBADF  = 9
local EACCES = 13
local EINVAL = 22
local ENOSYS = 38
local ERANGE = 34
local O_RDONLY = 0
local F_OK = 0

-- Direct libc errno cell (tests that mana keeps *__errno_location in sync).
local function errno_ptr()
  return mana.ffi.call(mana.ffi.C.libc.__errno_location)
end

local function get_errno_libc()
  return cval(mana.ffi.ptr_deref(errno_ptr()))
end

local function set_errno_libc(v)
  mana.ffi.ptr_new_deref(errno_ptr(), ch(v))
end

-- Preferred API under test.
local function get_errno()
  if mana.ffi.errno then
    return mana.ffi.errno()
  end
  return get_errno_libc()
end

local function set_errno(v)
  if mana.ffi.errno then
    mana.ffi.errno(v)
    return
  end
  set_errno_libc(v)
end

local function clear_errno()
  set_errno(0)
end

function build:testSuite()
  -- 1. Basic get / set via libc cell (legacy path still required to work)
  do
    clear_errno()
    assert_eq(get_errno_libc(), 0, "libc errno starts at 0 after clear")

    set_errno_libc(42)
    assert_eq(get_errno_libc(), 42, "libc errno set to 42 is readable")

    set_errno_libc(0)
    assert_eq(get_errno_libc(), 0, "libc errno cleared back to 0")

    set_errno_libc(EINVAL)
    assert_eq(get_errno_libc(), 22, "libc errno set to EINVAL (22)")

    io.stderr:write("[ok] basic libc errno get/set\n")
  end

  -- 2. mana.ffi.errno API (snapshot + libc mirror)
  do
    assert_true(mana.ffi.errno ~= nil, "mana.ffi.errno is registered")

    clear_errno()
    assert_eq(mana.ffi.errno(), 0, "ffi.errno() after clear is 0")
    assert_eq(get_errno_libc(), 0, "libc matches ffi.errno after clear")

    local prev = mana.ffi.errno(EINVAL)
    assert_eq(prev, 0, "ffi.errno(n) returns previous value")
    assert_eq(mana.ffi.errno(), EINVAL, "ffi.errno() reads what was set")
    assert_eq(get_errno_libc(), EINVAL, "libc mirrors ffi.errno set")

    -- Setting again returns previous
    prev = mana.ffi.errno(ENOENT)
    assert_eq(prev, EINVAL, "ffi.errno(n) returns previous non-zero")
    assert_eq(mana.ffi.errno(), ENOENT, "ffi.errno now ENOENT")

    -- Direct libc write is visible on next ffi.errno() get (refresh path)
    set_errno_libc(EACCES)
    assert_eq(mana.ffi.errno(), EACCES, "ffi.errno() refreshes from libc after raw store")

    -- ffi.errno set then raw libc read
    mana.ffi.errno(EIO)
    assert_eq(get_errno_libc(), EIO, "raw libc read sees ffi.errno set")

    -- Edge: zero, negative, large positive
    mana.ffi.errno(0)
    assert_eq(mana.ffi.errno(), 0, "ffi.errno(0)")
    mana.ffi.errno(-1)
    assert_eq(mana.ffi.errno(), -1, "ffi.errno(-1) sentinel")
    mana.ffi.errno(ERANGE)
    assert_eq(mana.ffi.errno(), ERANGE, "ffi.errno(ERANGE)")

    io.stderr:write("[ok] mana.ffi.errno snapshot API\n")
  end

  -- 3. Failing C call sets errno; value survives mana allocations
  do
    clear_errno()
    local bad = "/tmp/mana-errno-surely-missing-" .. tostring(math.random(1, 1000000000))
    local fd = mana.ffi.call(mana.ffi.C.libc.open, cstr(bad), i(O_RDONLY))
    assert_eq(fd, -1, "open(nonexistent) returns -1")
    local err_after_open = get_errno()
    assert_eq(err_after_open, ENOENT, "open(nonexistent) sets ENOENT via ffi.errno")
    assert_eq(get_errno_libc(), ENOENT, "open(nonexistent) sets ENOENT in libc")

    -- Force mana-controlled allocations; errno must be preserved.
    local _a = mana.ffi.cdata(int32_t)
    local _b = i32_arr(64)
    local _c = mana.ffi.cdata(point2_t)
    local _d = u8_arr(1024)
    for i = 0, 63 do mana.ffi.arr_new_index(_b, i, u8(i)) end

    assert_eq(get_errno(), err_after_open, "ffi.errno survives scalar/array/struct allocations")
    assert_eq(get_errno_libc(), err_after_open, "libc errno survives scalar/array/struct allocations")

    -- Return-value allocation path of a successful call must not clobber either.
    local abs_res = mana.ffi.call(mana.ffi.C.libc.abs, i(-7))
    assert_eq(abs_res, 7, "abs(-7) == 7 (successful call)")
    -- abs() is not specified to clear errno; our preservation must keep ENOENT.
    assert_eq(get_errno(), err_after_open, "ffi.errno survives successful call + return cdata")
    assert_eq(get_errno_libc(), err_after_open, "libc errno survives successful call + return cdata")

    io.stderr:write("[ok] errno preserved across allocations after failing open\n")
  end

  -- 4. access() failure + many mixed allocations
  do
    clear_errno()
    local rc = mana.ffi.call(mana.ffi.C.libc.access, cstr("/no/such/mana/errno/path"), i(F_OK))
    assert_eq(rc, -1, "access(nonexistent) returns -1")
    local err = get_errno()
    assert_true(err == ENOENT or err == EACCES, "access sets ENOENT or EACCES")

    for _ = 1, 32 do
      local t = mana.ffi.cdata(int32_t)
      local a = i32_arr(8)
      mana.ffi.arr_new_index(a, 0, i32(1))
    end
    assert_eq(get_errno(), err, "errno survives mixed allocation loop")
    assert_eq(get_errno_libc(), err, "libc errno survives mixed allocation loop")

    io.stderr:write("[ok] access failure + mixed allocations\n")
  end

  -- 5. Snapshot vs successful call that does not clear errno
  do
    mana.ffi.errno(EINVAL)
    local v = mana.ffi.call(mana.ffi.C.libc.abs, i(5))
    assert_eq(v, 5, "successful abs after planted EINVAL")
    assert_eq(mana.ffi.errno(), EINVAL, "mana does not clear snapshot on successful call")
    assert_eq(get_errno_libc(), EINVAL, "mana does not clear libc on successful call")

    io.stderr:write("[ok] successful call does not clear planted errno\n")
  end

  -- 6. Double-fault: last failing call wins
  do
    clear_errno()
    local r1 = mana.ffi.call(mana.ffi.C.libc.access, cstr("/mana-errno-double-fault"), i(F_OK))
    assert_eq(r1, -1, "first failing access")
    local e1 = get_errno()
    assert_true(e1 ~= 0, "first failure sets errno")

    local buf = u8_arr(4)
    local r2 = mana.ffi.call(mana.ffi.C.libc.read, i(-1), mana.ffi.address_of(buf), sz(1))
    assert_eq(r2, -1, "second failing read")
    local e2 = get_errno()
    assert_eq(e2, EBADF, "second failure overwrites errno with EBADF")
    assert_eq(get_errno_libc(), EBADF, "libc also EBADF after second failure")

    io.stderr:write("[ok] double-fault last errno wins\n")
  end

  -- 7. Edge values: 0, -1, large, restore round-trip
  do
    set_errno(0)
    local _1 = (function()
      local c = mana.ffi.cdata(int32_t)
      mana.ffi.ptr_new_deref(mana.ffi.address_of(c), i32(1))
      return c
    end)()
    assert_eq(get_errno(), 0, "errno 0 survives allocation")

    set_errno(-1)
    local _2 = i32_arr(4)
    assert_eq(get_errno(), -1, "errno -1 survives allocation")
    assert_eq(get_errno_libc(), -1, "libc -1 survives allocation")

    set_errno(EPERM)
    local saved = get_errno()
    clear_errno()
    assert_eq(get_errno(), 0, "cleared")
    set_errno(saved)
    assert_eq(get_errno(), EPERM, "restored EPERM")

    -- Large positive (still a c_int pattern used by some APIs)
    set_errno(1000)
    local _3 = u8_arr(256)
    assert_eq(get_errno(), 1000, "errno 1000 survives allocation")

    io.stderr:write("[ok] errno edge cases (0, -1, large, restore)\n")
  end

  -- 8. ffi.errno and libc cell stay synchronized across call + alloc
  do
    clear_errno()
    local bad = "/tmp/mana-errno-sync-" .. tostring(math.random(1, 1000000000))
    local fd = mana.ffi.call(mana.ffi.C.libc.open, cstr(bad), i(O_RDONLY))
    assert_eq(fd, -1, "open fails")
    local via_api = mana.ffi.errno()
    local via_libc = get_errno_libc()
    assert_eq(via_api, via_libc, "ffi.errno and libc agree right after call")
    assert_eq(via_api, ENOENT, "both report ENOENT")

    local _ = mana.ffi.cdata(int32_t)
    assert_eq(mana.ffi.errno(), via_api, "ffi.errno unchanged after cdata")
    assert_eq(get_errno_libc(), via_api, "libc unchanged after cdata")

    io.stderr:write("[ok] ffi.errno and libc stay synchronized\n")
  end

  -- 9. ctype interning does not disturb errno
  do
    set_errno(EIO)
    local t1 = mana.ffi.ctype("libc", "int")
    local t2 = mana.ffi.ctype("libc", "int *")
    local t3 = mana.ffi.ctype("libc", "int*")   -- normalised equivalent of "int *"
    local t4 = mana.ffi.ctype("libc", "  int  ")
    assert_true(t1 ~= nil and t2 ~= nil and t3 ~= nil and t4 ~= nil, "ctype resolves")
    -- pointer spellings should share one interned node when normalised
    assert_true(t2 == t3, "int * and int* share interned CType")
    assert_true(t1 == t4, "int and trimmed int share interned CType")
    assert_eq(get_errno(), EIO, "errno survives ctype lookups")
    assert_eq(get_errno_libc(), EIO, "libc errno survives ctype lookups")

    io.stderr:write("[ok] ctype interning does not disturb errno\n")
  end

  -- 10. strerror smoke + errno still readable afterward
  do
    set_errno(ENOENT)
    local msg_cd = mana.ffi.call(mana.ffi.C.libc.strerror, i(ENOENT))
    assert_true(msg_cd ~= nil, "strerror(ENOENT) returns non-null")
    local first = cval(mana.ffi.ptr_deref(mana.ffi.ptr_cast(mana.ffi.ctype("libc", "char *"), msg_cd)))
    assert_true(first ~= 0, "strerror(ENOENT) yields a non-empty C string")
    -- strerror may or may not leave errno alone; snapshot should still be a real code.
    local after = mana.ffi.errno()
    assert_true(type(after) == "number", "ffi.errno still numeric after strerror")

    io.stderr:write("[ok] strerror smoke\n")
  end

  -- 11. Nested observation: set via ffi.errno, fail call, read both paths
  do
    mana.ffi.errno(0)
    local r = mana.ffi.call(mana.ffi.C.libc.close, i(-1))
    assert_eq(r, -1, "close(-1) fails")
    local e = mana.ffi.errno()
    assert_eq(e, EBADF, "close(-1) -> EBADF in snapshot")
    assert_eq(get_errno_libc(), EBADF, "close(-1) -> EBADF in libc")

    -- Intermediate host work
    local p = mana.ffi.cdata(mana.ffi.ctype("libc", "void *"))
    assert_eq(mana.ffi.errno(), EBADF, "snapshot after void* cdata")
    assert_eq(get_errno_libc(), EBADF, "libc after void* cdata")

    io.stderr:write("[ok] nested set / fail / alloc observation\n")
  end

  -- 12. ffi.errno setter return value chaining
  do
    mana.ffi.errno(0)
    local a = mana.ffi.errno(EPERM)
    local b = mana.ffi.errno(ENOENT)
    local c = mana.ffi.errno(0)
    assert_eq(a, 0, "first set prev was 0")
    assert_eq(b, EPERM, "second set prev was EPERM")
    assert_eq(c, ENOENT, "third set prev was ENOENT")
    assert_eq(mana.ffi.errno(), 0, "final value 0")

    io.stderr:write("[ok] ffi.errno setter return chaining\n")
  end

  -- 13. Documented limit: pure Lua can clobber libc (do not rely on frealloc)
  --     We only assert that re-entering mana republishes a known snapshot
  --     when we set via ffi.errno before pure Lua work and then call errno().
  do
    mana.ffi.errno(EINVAL)
    -- Pure Lua churn (no mana re-entry). libc may or may not change; the
    -- contract is that the next mana.ffi.errno() or host path is coherent.
    local t = {}
    for i = 1, 200 do t[i] = tostring(i) .. "-churn" end
    local sum = 0
    for i = 1, #t do sum = sum + #t[i] end
    assert_true(sum > 0, "pure Lua churn ran")

    -- Re-enter via ffi.errno get: refreshes from libc. If pure Lua clobbered
    -- libc, this may differ from EINVAL - that is the documented limit.
    -- After an explicit set through the API again, both paths must agree.
    mana.ffi.errno(EINVAL)
    assert_eq(mana.ffi.errno(), EINVAL, "re-set after pure Lua churn")
    assert_eq(get_errno_libc(), EINVAL, "libc agrees after re-set")

    io.stderr:write("[ok] pure Lua churn then re-set via ffi.errno\n")
  end

  io.stderr:write("[ok] errno preservation\n")
end
