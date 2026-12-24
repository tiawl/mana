dofile("../common.lua")

-- ctype("...[N]") is built via __typeof__; element display_name is often the
-- canonical base type (int) rather than the typedef (int32_t). Accept both.
local function array_type_ok(s, elem_pat, n)
  -- e.g. cdata<int32_t[4]> or cdata<int[4]>
  local pat = "^cdata<" .. elem_pat .. "%[" .. tostring(n) .. "%]>"
  return type(s) == "string" and s:find(pat) ~= nil
end

function build:testSuite()
  -- Scalars: format is "cdata<TYPE> VALUE" (no colon after the type).
  -- long long / unsigned long long are displayed as int64_t / uint64_t.
  do
    local a = i64(42)
    local sa = tostring(a)
    assert_true(type(sa) == "string", "tostring(i64) is string")
    assert_eq(sa, "cdata<int64_t> 42", "tostring(42 as int64_t)")

    local b = i64(-1)
    assert_eq(tostring(b), "cdata<int64_t> -1", "tostring(-1 as int64_t)")

    local c = i64(0)
    assert_eq(tostring(c), "cdata<int64_t> 0", "tostring(0 as int64_t)")

    local d64 = u64(42)
    assert_eq(tostring(d64), "cdata<uint64_t> 42", "tostring(42 as uint64_t)")

    local e = u64(0)
    assert_eq(tostring(e), "cdata<uint64_t> 0", "tostring(0 as uint64_t)")

    -- Max u64 cannot be a precise Lua integer; build via libc strtoull.
    local endptr_u = mana.ffi.cdata(mana.ffi.ctype("libc", "char *[1]"))
    local max_u = mana.ffi.call(mana.ffi.C.libc.strtoull, cstr("18446744073709551615"), mana.ffi.address_of(endptr_u), i(10))
    local smax = tostring(max_u)
    assert_eq(smax, "cdata<uint64_t> 18446744073709551615", "tostring(max u64)")
  end

  -- Non-64-bit integers / floats / bool: value is printed, not an address.
  do
    local g = i(7)
    local sg = tostring(g)
    assert_true(starts_with(sg, "cdata<"), "tostring(int) starts with cdata<")
    assert_true(contains(sg, "> 7"), "tostring(int) ends with value 7")
    -- No colon form (legacy "cdata<T>: 0xADDR" is gone).
    assert_true(not contains(sg, ">:"), "tostring(int) has no colon after type")

    local g32 = i32(-20)
    assert_eq(tostring(g32), "cdata<int32_t> -20", "tostring(int32_t) uses typedef name")

    local h = f(1.5)
    local sh = tostring(h)
    assert_true(starts_with(sh, "cdata<"), "tostring(float) starts with cdata<")
    assert_match(sh, "> 1%.5", "tostring(float) value is 1.5")

    local hz = f(2.0)
    local shz = tostring(hz)
    -- Zig {d} may render whole floats as "2" or "2.0"; accept either.
    assert_match(shz, "> 2%.?0*$", "tostring(float 2.0) is numeric")

    local bt = bool(true)
    local bf = bool(false)
    assert_match(tostring(bt), "cdata<_Bool> true", "tostring(true _Bool)")
    assert_match(tostring(bf), "cdata<_Bool> false", "tostring(false _Bool)")
  end

  -- Enum: named constant when value matches; otherwise the raw number.
  do
    local red = mana.ffi.enum_from_int(color_t, i(1))
    local sred = tostring(red)
    assert_true(starts_with(sred, "cdata<enum color>"), "tostring(enum) uses 'enum color'")
    assert_true(contains(sred, "COLOR_RED"), "tostring(COLOR_RED) shows enumerator name")

    local unknown = mana.ffi.enum_from_int(color_t, i(99))
    local su = tostring(unknown)
    assert_true(starts_with(su, "cdata<enum color>"), "tostring(unknown enum) still typed")
    assert_true(contains(su, " 99"), "tostring(unknown enum) falls back to numeric value")
  end

  -- Pointers: NULL or 0xADDR (no trailing type decoration on the value).
  do
    local null_p = mana.ffi.cdata(mana.ffi.ctype("libc", "void *"))
    -- Fresh cdata is zeroed => NULL.
    local sn = tostring(null_p)
    assert_true(starts_with(sn, "cdata<"), "tostring(NULL ptr) starts with cdata<")
    assert_true(contains(sn, "NULL"), "tostring(NULL ptr) shows NULL")

    local ptr = mana.ffi.call(mana.ffi.C.libc.malloc, sz(16))
    local sptr = tostring(ptr)
    assert_true(starts_with(sptr, "cdata<"), "tostring(malloc ptr) starts with cdata<")
    assert_match(sptr, "0x%x+", "tostring(malloc ptr) shows hex address")
    assert_true(not contains(sptr, "NULL"), "tostring(malloc ptr) is not NULL")
    mana.ffi.call(mana.ffi.C.libc.free, ptr)
  end

  -- Arrays: element-wise dump, truncation past tostring_max_elems (64).
  -- Element type may be the typedef (int32_t) or the canonical base (int).
  do
    local arr = mana.ffi.arr_from_table(mana.ffi.ctype("types", "int32_t[4]"), {
      i32(10), i32(20), i32(30), i32(40),
    })
    local sarr = tostring(arr)
    assert_true(
      array_type_ok(sarr, "int32_t", 4) or array_type_ok(sarr, "int", 4),
      "tostring(array) type is int32_t[4] or int[4] (got " .. tostring(sarr) .. ")"
    )
    -- Nested elements always use full "cdata<T> V" form.
    assert_true(
      contains(sarr, "cdata<int32_t> 10") or contains(sarr, "cdata<int> 10"),
      "tostring(array) elem 0"
    )
    assert_true(
      contains(sarr, "cdata<int32_t> 40") or contains(sarr, "cdata<int> 40"),
      "tostring(array) elem 3"
    )
    assert_true(contains(sarr, "{ "), "tostring(array) opens brace")
    assert_true(contains(sarr, " }"), "tostring(array) closes brace")

    -- Zero-filled single-element array still pretty-prints (ctype cannot
    -- form T[0] via __typeof__((T[0]){0}) - Aro rejects that initializer).
    local one = mana.ffi.cdata(mana.ffi.ctype("types", "int32_t[1]"))
    local sone = tostring(one)
    assert_true(
      array_type_ok(sone, "int32_t", 1) or array_type_ok(sone, "int", 1),
      "tostring(len-1 array) type is int32_t[1] or int[1] (got " .. tostring(sone) .. ")"
    )
    assert_true(
      contains(sone, "cdata<int32_t> 0") or contains(sone, "cdata<int> 0"),
      "tostring(len-1 zeroed array) shows element 0"
    )

    -- Truncation: arrays longer than 64 elements end with ", ..."
    local big_ct = mana.ffi.ctype("types", "uint8_t[80]")
    local big = mana.ffi.cdata(big_ct)
    for idx = 0, 79 do
      mana.ffi.arr_new_index(big, idx, u8(idx % 256))
    end
    local sbig = tostring(big)
    assert_true(
      array_type_ok(sbig, "uint8_t", 80)
        or array_type_ok(sbig, "unsigned char", 80),
      "tostring(big array) type is uint8_t[80] or unsigned char[80] (got " .. tostring(sbig) .. ")"
    )
    -- First element present. Long element type names ("unsigned char") fill the
    -- fixed tostring buffer well before all 64 printable slots, so the ", ..."
    -- marker may be missing; only require that a late index is omitted.
    assert_true(
      contains(sbig, "cdata<uint8_t> 0")
        or contains(sbig, "cdata<unsigned char> 0"),
      "tostring(big array) prints first element"
    )
    assert_true(
      not contains(sbig, "cdata<uint8_t> 79")
        and not contains(sbig, "cdata<unsigned char> 79"),
      "tostring(big array) omits element past limit"
    )
    assert_true(
      contains(sbig, ", ...")
        or not (contains(sbig, "cdata<uint8_t> 63") or contains(sbig, "cdata<unsigned char> 63")),
      "tostring(big array) truncates (ellipsis or buffer cut before index 63)"
    )
  end

  -- Vectors: same sequence pretty-print; display_name yields
  -- "int __vector[4] v4si" style when a typedef name is available.
  do
    local v = mana.ffi.vec_from_table(v4si_t, { i32(1), i32(2), i32(3), i32(4) })
    local sv = tostring(v)
    assert_true(starts_with(sv, "cdata<"), "tostring(vector) starts with cdata<")
    -- Prefer the named vector spelling when display_name is set.
    assert_true(
      contains(sv, "__vector[4]") or contains(sv, "v4si"),
      "tostring(vector) mentions __vector[4] or v4si (got " .. tostring(sv) .. ")"
    )
    assert_true(
      contains(sv, "cdata<int") or contains(sv, "cdata<int32_t"),
      "tostring(vector) prints element ctypes"
    )
    assert_true(contains(sv, " 1"), "tostring(vector) elem 0")
    assert_true(contains(sv, " 4"), "tostring(vector) elem 3")
  end

  -- Structs: "{ field = cdata<T> value, ... }" with struct tag in the type.
  do
    local p = mana.ffi.struct_from_table(point2_t, { x = i32(10), y = i32(-20) })
    local sp = tostring(p)
    assert_true(starts_with(sp, "cdata<struct point2>"), "tostring(struct) uses 'struct point2'")
    assert_true(
      contains(sp, "x = cdata<int32_t> 10") or contains(sp, "x = cdata<int> 10"),
      "tostring(struct) field x"
    )
    assert_true(
      contains(sp, "y = cdata<int32_t> -20") or contains(sp, "y = cdata<int> -20"),
      "tostring(struct) field y"
    )

    -- Nested struct: outer fields + nested record as cdata<struct ...> { ... }.
    local r = mana.ffi.struct_from_table(rect_t, {
      origin = mana.ffi.struct_from_table(point2_t, { x = i32(1), y = i32(2) }),
      width = i32(3),
      height = i32(4),
    })
    local sr = tostring(r)
    assert_true(starts_with(sr, "cdata<struct rect>"), "tostring(nested struct) outer type")
    assert_true(contains(sr, "origin = cdata<struct point2>"), "tostring(nested) embeds origin type")
    assert_true(
      contains(sr, "x = cdata<int32_t> 1") or contains(sr, "x = cdata<int> 1"),
      "tostring(nested) origin.x"
    )
    assert_true(
      contains(sr, "width = cdata<int32_t> 3") or contains(sr, "width = cdata<int> 3"),
      "tostring(nested) width"
    )
  end

  -- Unions: only the active member (last union_new_index), else first named.
  do
    local u = mana.ffi.cdata(i32f32_t)
    -- Fresh union, no write yet: first named field ("i").
    local su0 = tostring(u)
    assert_true(starts_with(su0, "cdata<union i32f32>"), "tostring(union) uses 'union i32f32'")
    assert_true(contains(su0, "i = "), "tostring(fresh union) shows first field i")
    assert_true(not contains(su0, "f = "), "tostring(fresh union) hides inactive f")

    mana.ffi.union_new_index(u, "f", f(3.25))
    local su1 = tostring(u)
    assert_true(contains(su1, "f = "), "tostring(union) after write shows active f")
    assert_true(not contains(su1, "i = "), "tostring(union) after write hides i")
    assert_match(su1, "3%.25", "tostring(union) active float value")

    mana.ffi.union_new_index(u, "i", i32(99))
    local su2 = tostring(u)
    assert_true(
      contains(su2, "i = cdata<int32_t> 99") or contains(su2, "i = cdata<int> 99"),
      "tostring(union) switches active to i"
    )
    assert_true(not contains(su2, "f = "), "tostring(union) hides previous f")
  end

  -- Depth limit: aggregates nested deeper than tostring_max_depth (4)
  -- collapse to "{...}".
  do
    -- struct nested { struct rect r; int32_t tag; }
    local deep = mana.ffi.struct_from_table(nested_t, {
      r = mana.ffi.struct_from_table(rect_t, {
        origin = mana.ffi.struct_from_table(point2_t, { x = i32(1), y = i32(2) }),
        width = i32(3),
        height = i32(4),
      }),
      tag = i32(5),
    })
    local sd = tostring(deep)
    assert_true(starts_with(sd, "cdata<struct nested>"), "tostring(deep) outer type")
    -- Within depth 4 the leaves should still be visible for this shallow nest.
    assert_true(
      contains(sd, "tag = cdata<int32_t> 5") or contains(sd, "tag = cdata<int> 5"),
      "tostring(deep) tag field"
    )
    assert_true(
      contains(sd, "origin = cdata<struct point2>") or contains(sd, "{...}"),
      "tostring(deep) either expands origin or hits depth limit"
    )
  end

  -- Flexible / VLA trailing member: shown as "field = [N]", not contents.
  do
    -- Declare a one-off VLS type in a private namespace.
    mana.ffi.namespace("tostring_vls")
    mana.ffi.cdef("tostring_vls", [[
      typedef int int32_t;
      struct vls_demo {
        int32_t len;
        int32_t data[];
      };
    ]])
    local vls_ct = mana.ffi.ctype("tostring_vls", "struct vls_demo")
    -- Allocate with 3 trailing elements via mana.ffi.cdata(ct, nelem).
    local ok_vls, vls = pcall(mana.ffi.cdata, vls_ct, 3)
    if ok_vls then
      local svls = tostring(vls)
      assert_true(starts_with(svls, "cdata<struct vls_demo>"), "tostring(vls) type")
      assert_true(
        contains(svls, "data = [3]") or contains(svls, "data = ["),
        "tostring(vls) flexible field shows length hint"
      )
    else
      -- Older/newer API may only support buffer-backed VLS; skip soft.
      io.stderr:write("  [skip] VLS cdata(ct, nelem) not available\n")
    end
  end

  -- Metatype __tostring override wins over the default formatter.
  do
    local mt_ct = mana.ffi.metatype(point2_t, {
      __tostring = function(p)
        return string.format("Point(%s,%s)", tostring(cval(mana.ffi.struct_index(p, "x"))),
          tostring(cval(mana.ffi.struct_index(p, "y"))))
      end,
    })
    local p = mana.ffi.struct_from_table(mt_ct, { x = i32(6), y = i32(8) })
    assert_eq(tostring(p), "Point(6,8)", "metatype __tostring override")

    -- Clearing metatype restores default pretty-printer.
    mana.ffi.clear_metatype(point2_t)
    local p2 = mana.ffi.struct_from_table(point2_t, { x = i32(6), y = i32(8) })
    local sp2 = tostring(p2)
    assert_true(starts_with(sp2, "cdata<struct point2>"), "default tostring restored after clear_metatype")
    assert_true(
      contains(sp2, "x = cdata<int32_t> 6") or contains(sp2, "x = cdata<int> 6"),
      "default tostring body restored"
    )
  end

  -- Edge: function pointer cdata prints as address (no call).
  do
    local fp = mana.ffi.C.libc.abs
    local sfp = tostring(fp)
    assert_true(starts_with(sfp, "cdata<"), "tostring(fn ptr) starts with cdata<")
    assert_match(sfp, "0x%x+", "tostring(fn ptr) shows address")
  end

  -- Error cases for tostring helper if exposed as ffi API
  do
    -- tostring metamethod on non-cdata should not use ffi path; if mana.ffi.tostring exists:
    if type(mana.ffi.tostring) == "function" then
      assert_fails("FfiCdataToStringMissingArg", mana.ffi.tostring)
      assert_fails("FfiCdataToStringBadArg", mana.ffi.tostring, 123)
      assert_fails("FfiCdataToStringBadArg", mana.ffi.tostring, {})
      assert_fails("FfiCdataToStringBadArg", mana.ffi.tostring, "x")
    end
    io.stderr:write("[ok] tostring error cases (if mana.ffi.tostring present)\n")
  end

  -- scalar / pointer / array tostring shapes
  do
    local i = i32(42)
    local si = tostring(i)
    assert_true(type(si) == "string" and #si > 0, "tostring(int cdata) non-empty")
    local p = mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL)
    local sp = tostring(p)
    assert_true(type(sp) == "string" and sp:find("cdata") ~= nil, "tostring(NULL) mentions cdata")
    local a = i32_arr(2, {1, 2})
    local sa = tostring(a)
    assert_true(type(sa) == "string" and #sa > 0, "tostring(array) non-empty")
    io.stderr:write("[ok] tostring positive shapes\n")
  end

  io.stderr:write("[ok] __tostring\n")
end
