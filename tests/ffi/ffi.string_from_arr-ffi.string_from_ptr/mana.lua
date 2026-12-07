dofile("../common.lua")

function build:testSuite()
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

  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("mana"))
  assert_eq(ffi.string_from_arr(buf), "mana", "strcpy")

  ffi.call(ffi.C.libc.strncpy, ffi.address_of(buf), cstr("ffi-test"), sz(3))
  ffi.arr_new_index(buf, 3, i32(0))
  assert_eq(ffi.string_from_arr(buf), "ffi", "strncpy truncate")

  ffi.call(ffi.C.libc.strncpy, ffi.address_of(buf), cstr("hi"), sz(5))
  assert_eq(ffi.arr_index(buf, 0), string.byte("h"), "strncpy pad[0]")
  assert_eq(ffi.arr_index(buf, 1), string.byte("i"), "strncpy pad[1]")
  assert_eq(ffi.arr_index(buf, 2), 0, "strncpy pad[2]")
  assert_eq(ffi.arr_index(buf, 3), 0, "strncpy pad[3]")
  assert_eq(ffi.arr_index(buf, 4), 0, "strncpy pad[4]")

  -- strncpy with n exactly equal to source length (no NUL written by strncpy)
  ffi.call(ffi.C.libc.strncpy, ffi.address_of(buf), cstr("abcd"), sz(4))
  ffi.arr_new_index(buf, 4, i32(0))
  assert_eq(ffi.string_from_arr(buf), "abcd", "strncpy exact length")

  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("hello"))
  ffi.call(ffi.C.libc.strcat, ffi.address_of(buf), cstr(" world"))
  assert_eq(ffi.string_from_arr(buf), "hello world", "strcat")

  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("hello"))
  ffi.call(ffi.C.libc.strncat, ffi.address_of(buf), cstr(" world!!!"), sz(6))
  assert_eq(ffi.string_from_arr(buf), "hello world", "strncat")

  -- strncat n=0 leaves destination unchanged
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("base"))
  ffi.call(ffi.C.libc.strncat, ffi.address_of(buf), cstr("xxx"), sz(0))
  assert_eq(ffi.string_from_arr(buf), "base", "strncat n=0")

  local p = ffi.call(ffi.C.libc.strstr, cstr(s3), cstr("world"))
  assert_true(p ~= nil, "strstr found")
  assert_eq(ffi.string_from_ptr(p), "world", "strstr content")
  assert_true(cval(ffi.call(ffi.C.libc.strstr, cstr(s3), cstr("xyz"))) == nil, "strstr not found")
  assert_eq(ffi.string_from_ptr(ffi.call(ffi.C.libc.strstr, cstr(s3), cstr(""))), s3, "strstr empty needle")
  assert_true(cval(ffi.call(ffi.C.libc.strstr, cstr(empty), cstr("a"))) == nil, "strstr empty haystack")
  assert_eq(ffi.string_from_ptr(ffi.call(ffi.C.libc.strstr, cstr(empty), cstr(""))), empty, "strstr empty/empty")

  p = ffi.call(ffi.C.libc.strchr, cstr(s1), i(string.byte("l")))
  assert_true(p ~= nil, "strchr found")
  assert_eq(ffi.string_from_ptr(p), "llo", "strchr content")
  assert_true(cval(ffi.call(ffi.C.libc.strchr, cstr(s1), i(string.byte("z")))) == nil, "strchr not found")
  p = ffi.call(ffi.C.libc.strchr, cstr(s1), i(0))
  assert_true(p ~= nil, "strchr NUL")
  assert_eq(pget(p, 0), 0, "strchr NUL value")

  p = ffi.call(ffi.C.libc.strrchr, cstr(s1), i(string.byte("l")))
  assert_true(p ~= nil, "strrchr found")
  assert_eq(ffi.string_from_ptr(p), "lo", "strrchr content")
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
  assert_eq(ffi.string_from_ptr(p), "ello", "strpbrk content")
  assert_true(cval(ffi.call(ffi.C.libc.strpbrk, cstr("xyz"), cstr("aeiou"))) == nil, "strpbrk not found")
  assert_true(cval(ffi.call(ffi.C.libc.strpbrk, cstr(empty), cstr("a"))) == nil, "strpbrk empty")

  -- strtok (mutates the buffer; sequential calls with NULL)
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("a,b,,c"))
  local tok = ffi.call(ffi.C.libc.strtok, ffi.address_of(buf), cstr(","))
  assert_true(tok ~= nil, "strtok first")
  assert_eq(ffi.string_from_ptr(tok), "a", "strtok[0]")
  tok = ffi.call(ffi.C.libc.strtok, ffi.NULL, cstr(","))
  assert_eq(ffi.string_from_ptr(tok), "b", "strtok[1]")
  tok = ffi.call(ffi.C.libc.strtok, ffi.NULL, cstr(","))
  assert_eq(ffi.string_from_ptr(tok), "c", "strtok[2]")
  tok = ffi.call(ffi.C.libc.strtok, ffi.NULL, cstr(","))
  assert_true(cval(tok) == nil, "strtok end")

  -- strxfrm identity for C locale (dest size 0 returns needed length)
  local n_xfrm = cval(ffi.call(ffi.C.libc.strxfrm, ffi.NULL, cstr("abc"), sz(0)))
  assert_true(n_xfrm >= 3, "strxfrm size query")

  io.stderr:write("[ok] string\n")

  -- ffi.string: nil / NULL yields empty string
  assert_eq(ffi.string_from_ptr(ffi.NULL), "", "string(nil) -> empty")

  local null_char_p = ffi.ptr_cast(char_ptr_t, ffi.NULL)
  assert_eq(ffi.string_from_ptr(null_char_p), "", "string(NULL char*) -> empty")

  -- Empty C string via buffer
  local empty_buf = char_arr(8)
  ffi.arr_new_index(empty_buf, 0, i32(0))
  assert_eq(ffi.string_from_arr(empty_buf), "", "string(empty C buffer)")
  assert_eq(ffi.string_from_ptr(ffi.ptr_cast(char_ptr_t, ffi.address_of(empty_buf))), "", "string(cast empty buffer)")

  -- Normal null-terminated content
  local msg_buf = char_arr(32)
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(msg_buf), cstr("edge-string"))
  assert_eq(ffi.string_from_arr(msg_buf), "edge-string", "string(array cdata)")
  assert_eq(ffi.string_from_ptr(ffi.ptr_cast(char_ptr_t, ffi.address_of(msg_buf))), "edge-string", "string(pointer cdata)")

  -- String that starts with non-ASCII / high bytes (still null-terminated)
  ffi.arr_new_index(msg_buf, 0, i32(0xC3))
  ffi.arr_new_index(msg_buf, 1, i32(0xA9))  -- UTF-8 é
  ffi.arr_new_index(msg_buf, 2, ch(string.byte("!")))
  ffi.arr_new_index(msg_buf, 3, i32(0))
  local s_utf = ffi.string_from_arr(msg_buf)
  assert_eq(#s_utf, 3, "string(utf8-ish bytes) length")
  assert_eq(s_utf:byte(1), 0xC3, "string high byte[0]")
  assert_eq(s_utf:byte(2), 0xA9, "string high byte[1]")
  assert_eq(s_utf:byte(3), string.byte("!"), "string high byte[2]")

  -- Embedded NUL: without an explicit length, reading stops at first zero
  local emb = char_arr(8)
  ffi.arr_new_index(emb, 0, ch(string.byte("a")))
  ffi.arr_new_index(emb, 1, ch(string.byte("b")))
  ffi.arr_new_index(emb, 2, i32(0))
  ffi.arr_new_index(emb, 3, ch(string.byte("c")))
  ffi.arr_new_index(emb, 4, i32(0))
  assert_eq(ffi.string_from_arr(emb), "ab", "string stops at first embedded NUL")

  -- Offset into a buffer (pointer arithmetic + string)
  ffi.call(ffi.C.libc.strcpy, ffi.address_of(msg_buf), cstr("prefix-SUFFIX"))
  local mid = ptr_add(ffi.ptr_cast(char_ptr_t, ffi.address_of(msg_buf)), 7)
  assert_eq(ffi.string_from_ptr(mid), "SUFFIX", "string after pointer arithmetic")

  -- Single-char and one-past patterns
  local one = char_arr(2)
  ffi.arr_new_index(one, 0, ch(string.byte("Z")))
  ffi.arr_new_index(one, 1, i32(0))
  assert_eq(ffi.string_from_arr(one), "Z", "string single char")

  -- string on a pointer returned by libc
  local path_env = ffi.call(ffi.C.libc.getenv, cstr("PATH"))
  local path_s = ffi.string_from_ptr(path_env)
  assert_true(type(path_s) == "string", "string(getenv) is Lua string")
  assert_true(#path_s >= 0, "string(getenv) length non-negative")

  -- explicit length (truncate / pad behaviour)
  do
    local buf = char_arr(16)
    ffi.call(ffi.C.libc.strcpy, ffi.address_of(buf), cstr("hello-world"))
    assert_eq(ffi.string_from_arr(buf, 5), "hello", "string_from_arr with explicit len")
    assert_eq(ffi.string_from_ptr(ffi.address_of(buf), 5), "hello", "string_from_ptr with explicit len")
    assert_eq(ffi.string_from_arr(buf, 0), "", "string_from_arr len=0")
    assert_eq(ffi.string_from_ptr(ffi.address_of(buf), 0), "", "string_from_ptr len=0")
    io.stderr:write("[ok] string_from_* explicit length\n")
  end

  do
    assert_fails("FfiStringFromArrMissingArg", ffi.string_from_arr)
    assert_fails("FfiStringFromArrExpectedCData", ffi.string_from_arr, 123)
    assert_fails("FfiStringFromArrExpectedCData", ffi.string_from_arr, true)
    assert_fails("FfiStringFromArrExpectedCData", ffi.string_from_arr, {})
    assert_fails("FfiStringFromArrExpectedCData", ffi.string_from_arr, function() end)
    assert_fails("FfiStringFromArrNotArray", ffi.string_from_arr, ffi.cdata(int32_t))
    assert_fails("FfiStringFromArrLenExpectedNumber", ffi.string_from_arr, char_arr(4), "4")
    assert_fails("FfiStringFromArrLenExpectedNumber", ffi.string_from_arr, char_arr(4), {})
    assert_fails("FfiStringFromArrLenExpectedNumber", ffi.string_from_arr, char_arr(4), true)
    assert_fails("FfiStringFromArrNegativeLen", ffi.string_from_arr, char_arr(4), -1)
    assert_fails("FfiStringFromArrNegativeLen", ffi.string_from_arr, char_arr(4), -99)
    -- non-char element type
    assert_fails("FfiStringFromArrBadElement", ffi.string_from_arr, i32_arr(4))

    assert_fails("FfiStringFromPtrMissingArg", ffi.string_from_ptr)
    assert_fails("FfiStringFromPtrExpectedCData", ffi.string_from_ptr, 123)
    assert_fails("FfiStringFromPtrExpectedCData", ffi.string_from_ptr, true)
    assert_fails("FfiStringFromPtrExpectedCData", ffi.string_from_ptr, {})
    assert_fails("FfiStringFromPtrNotPointer", ffi.string_from_ptr, ffi.cdata(int32_t))
    assert_fails("FfiStringFromPtrLenExpectedNumber", ffi.string_from_ptr, ffi.NULL, "4")
    assert_fails("FfiStringFromPtrLenExpectedNumber", ffi.string_from_ptr, ffi.NULL, {})
    assert_fails("FfiStringFromPtrNegativeLen", ffi.string_from_ptr, ffi.NULL, -1)
    assert_fails("FfiStringFromPtrNegativeLen", ffi.string_from_ptr, ffi.NULL, -7)
  end

  io.stderr:write("[ok] ffi.string_from_arr / ffi.string_from_ptr\n")
end
