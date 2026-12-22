dofile("../common.lua")

function build:testSuite()
  mana.ffi.namespace("arrays")
  mana.ffi.cdef("arrays", [[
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

  local flex_t = mana.ffi.C.arrays.flex
  assert_eq(mana.ffi.static_size_of(flex_t), 4, "sizeof(struct flex) == sizeof(int32_t)")

  local n = 8
  local flex_ptr_t = mana.ffi.ctype("arrays", "struct flex *")
  local buf = char_arr(4 + n * 4)
  local _f = mana.ffi.ptr_cast(flex_ptr_t, mana.ffi.address_of(buf))
  -- field access does not auto-deref pointer-to-struct; field access requires explicit deref
  local fv = mana.ffi.ptr_deref(_f)
  mana.ffi.struct_new_index(fv, "len", i32(n))
  for i = 0, n-1 do mana.ffi.arr_new_index(mana.ffi.struct_index(fv, "data"), i, i32(i * 10)) end
  assert_eq(mana.ffi.struct_index(fv, "len"), n, "flex.len")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(fv, "data"), 3), 30, "flex.data[3]")

  -- pure incomplete array type also has size 0
  local int_array_t = mana.ffi.C.arrays.int_array
  assert_true(int_array_t ~= nil, "mana.ffi.C.arrays.int_array resolves typedef")
  assert_eq(mana.ffi.static_size_of(int_array_t), 0, "sizeof(int_array) == 0")
  assert_eq(mana.ffi.static_size_of(mana.ffi.C.arrays.int_array), 0, "sizeof(int_array) via mana.ffi.C == 0")

  -- indexing typedef from previous cdef: resolve via mana.ffi.ctype
  local int_array_ctype = mana.ffi.ctype("arrays", "int_array")
  assert_true(int_array_ctype ~= nil, "mana.ffi.ctype(arrays, int_array) resolves typedef")
  assert_eq(mana.ffi.static_size_of(int_array_ctype), 0, "sizeof(ctype int_array) == 0")

  -- pointer-to-incomplete-array is a usable (non-zero-size) type for cast
  local int_array_ptr_t = mana.ffi.ctype("arrays", "int_array *")
  assert_true(int_array_ptr_t ~= nil, "mana.ffi.ctype(arrays, int_array *) resolves")
  local ptr_sz = mana.ffi.static_size_of(int_array_ptr_t)
  assert_true(ptr_sz == 4 or ptr_sz == 8, "sizeof(int_array *) is pointer size")

  -- allocate concrete int storage and obtain an int_array* view via cast
  local n_elems = 6
  local backing = i32_arr(n_elems)
  for i = 0, n_elems - 1 do mana.ffi.arr_new_index(backing, i, i32((i + 1) * 11)) end
  local p_arr = mana.ffi.ptr_cast(int_array_ptr_t, mana.ffi.address_of(backing))
  assert_true(p_arr ~= nil, "mana.ffi.ptr_cast(int_array *, backing) succeeds")

  -- int_array* element type is zero-sized, so index via int32_t* instead
  local p = mana.ffi.ptr_cast(int32_ptr_t, mana.ffi.address_of(backing))
  assert_true(p ~= nil, "mana.ffi.ptr_cast(int32_t *, backing) succeeds")
  assert_eq(pget(p, 0), 11, "int32_t* [0] via cast from int_array backing")
  assert_eq(pget(p, 2), 33, "int32_t* [2] via cast")
  assert_eq(pget(p, 5), 66, "int32_t* [5] via cast")

  -- mutate through the pointer view (covers pset / ptr_new_deref on cast pointer elements)
  pset(p, 1, i32(999))
  assert_eq(mana.ffi.arr_index(backing, 1), 999, "write via int32_t* mutates backing")
  pset(p, 3, i32(777))
  assert_eq(mana.ffi.arr_index(backing, 3), 777, "pset via int32_t* element mutates backing")
  assert_eq(pget(p, 3), 777, "read back via int32_t* after pset")

  -- also exercise int_array* round-trip: cast back to void* / int32_t* and compare
  local as_void = mana.ffi.ptr_cast(void_ptr_t, p_arr)
  local p2 = mana.ffi.ptr_cast(int32_ptr_t, as_void)
  assert_eq(pget(p2, 0), 11, "int_array* -> void* -> int32_t* preserves address")
  assert_eq(pget(p2, 3), 777, "same storage visible after pointer casts")

  -- fixed array still works as before; also exercise arr_new_index on its data[] element
  local fixed_t = mana.ffi.C.arrays.fixed
  assert_eq(mana.ffi.static_size_of(fixed_t), 20, "sizeof(struct fixed) == 4 + 4*4")
  local fixed = mana.ffi.cdata(fixed_t)
  mana.ffi.struct_new_index(fixed, "len", i32(4))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fixed, "data"), 0, i32(10))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fixed, "data"), 3, i32(40))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(fixed, "data"), 0), 10, "fixed.data[0]")
  mana.ffi.arr_new_index(mana.ffi.struct_index(fixed, "data"), 1, i32(20))
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(fixed, "data"), 1), 20, "arr_new_index on fixed.data element")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(fixed, "data"), 3), 40, "fixed.data[3] unchanged")
  io.stderr:write("[ok] incomplete / flexible arrays\n")

  mana.ffi.namespace("vla")
  mana.ffi.cdef("vla", [[
    typedef int int32_t;
    typedef unsigned char uint8_t;
    typedef struct { int32_t x; int32_t y; } point_t;
    typedef int32_t int_vla[];
    typedef uint8_t byte_vla[];
    typedef point_t point_vla[];
  ]])

  local int_vla_t = mana.ffi.ctype("vla", "int_vla")
  local byte_vla_t = mana.ffi.ctype("vla", "byte_vla")
  local point_vla_t = mana.ffi.ctype("vla", "point_vla")
  local int_t = mana.ffi.ctype("vla", "int32_t")
  local point_t = mana.ffi.ctype("vla", "point_t")

  -- Type remains incomplete
  assert_eq(mana.ffi.static_size_of(int_vla_t), 0, "sizeof(int_vla) type is 0")
  local ti_type = mana.ffi.static_type_info(int_vla_t)
  assert_eq(ti_type.kind, "array", "typeinfo(int_vla) kind array")
  assert_eq(ti_type.length, 0, "typeinfo(int_vla) static length 0")
  assert_true(ti_type.is_incomplete == true, "typeinfo(int_vla) is_incomplete")
  assert_eq(ti_type.element_size, 4, "typeinfo(int_vla) element_size 4")

  -- Also accept spelling int32_t[] directly
  local direct_vla_t = mana.ffi.ctype("vla", "int32_t[]")
  assert_eq(mana.ffi.static_size_of(direct_vla_t), 0, "sizeof(int32_t[]) type is 0")
  assert_eq(mana.ffi.static_type_info(direct_vla_t).length, 0, "typeinfo(int32_t[]) length 0")

  -- Allocate with various lengths
  local a0 = mana.ffi.cdata(int_vla_t, 0)
  assert_true(a0 ~= nil, "VLA nelem=0 allocates")
  assert_eq(mana.ffi.runtime_size_of(a0), 0, "sizeof(VLA nelem=0) == 0")
  assert_eq(#a0, 0, "#VLA nelem=0 == 0")

  local a1 = mana.ffi.cdata(int_vla_t, 1)
  assert_eq(mana.ffi.runtime_size_of(a1), 4, "sizeof(VLA nelem=1) == 4")
  assert_eq(#a1, 1, "#VLA nelem=1 == 1")
  mana.ffi.arr_new_index(a1, 0, i32(42))
  assert_eq(mana.ffi.arr_index(a1, 0), 42, "VLA[0] read/write nelem=1")

  local n = 7
  local a = mana.ffi.cdata(int_vla_t, n)
  assert_true(a ~= nil, "VLA nelem=7 allocates")
  assert_eq(mana.ffi.runtime_size_of(a), n * 4, "sizeof(VLA) == nelem * element_size")
  assert_eq(#a, n, "#VLA == nelem")

  -- Zero-initialized
  for i = 0, n - 1 do
    assert_eq(mana.ffi.arr_index(a, i), 0, "VLA zero-init index " .. i)
  end

  -- Write / read all elements
  for i = 0, n - 1 do
    mana.ffi.arr_new_index(a, i, i32((i + 1) * 10))
  end
  for i = 0, n - 1 do
    assert_eq(mana.ffi.arr_index(a, i), (i + 1) * 10, "VLA readback index " .. i)
  end

  -- type_of keeps the incomplete type (not rewritten to int[7])
  local a_ct = mana.ffi.type_of(a)
  assert_true(mana.ffi.is_ctype(a_ct), "type_of(VLA) is CType")
  assert_eq(mana.ffi.static_size_of(a_ct), 0, "type_of(VLA) still incomplete (sizeof 0)")
  local ti_a_ct = mana.ffi.static_type_info(a_ct)
  assert_eq(ti_a_ct.length, 0, "type_of(VLA) typeinfo length still 0")
  assert_true(ti_a_ct.is_incomplete == true, "type_of(VLA) still is_incomplete")

  -- typeinfo on the cdata reports runtime length and size
  local ti_cd = mana.ffi.runtime_type_info(a)
  assert_eq(ti_cd.kind, "array", "typeinfo(VLA cdata) kind")
  assert_eq(ti_cd.length, n, "typeinfo(VLA cdata) runtime length")
  assert_eq(ti_cd.size, n * 4, "typeinfo(VLA cdata) runtime size")
  assert_true(ti_cd.is_incomplete == nil or ti_cd.is_incomplete == false,
    "typeinfo(VLA cdata) not incomplete when length known")
  assert_eq(ti_cd.element_size, 4, "typeinfo(VLA cdata) element_size")

  -- Two VLAs of different lengths both keep an incomplete type_of
  local b = mana.ffi.cdata(int_vla_t, 3)
  assert_eq(#b, 3, "#VLA nelem=3")
  assert_eq(mana.ffi.runtime_size_of(b), 12, "sizeof(VLA nelem=3)")
  assert_eq(mana.ffi.static_size_of(mana.ffi.type_of(a)), 0, "type_of(VLA a) still incomplete")
  assert_eq(mana.ffi.static_size_of(mana.ffi.type_of(b)), 0, "type_of(VLA b) still incomplete")
  assert_eq(mana.ffi.static_type_info(mana.ffi.type_of(a)).length, 0, "type_of(VLA a).length == 0")
  assert_eq(mana.ffi.static_type_info(mana.ffi.type_of(b)).length, 0, "type_of(VLA b).length == 0")
  -- Runtime lengths differ while types stay incomplete
  assert_eq(mana.ffi.runtime_type_info(a).length, n, "runtime length of a")
  assert_eq(mana.ffi.runtime_type_info(b).length, 3, "runtime length of b")

  -- Large-ish length
  local big_n = 1024
  local big = mana.ffi.cdata(int_vla_t, big_n)
  assert_eq(#big, big_n, "#VLA large")
  assert_eq(mana.ffi.runtime_size_of(big), big_n * 4, "sizeof(VLA large)")
  mana.ffi.arr_new_index(big, 0, i32(1))
  mana.ffi.arr_new_index(big, big_n - 1, i32(99))
  assert_eq(mana.ffi.arr_index(big, 0), 1, "VLA large first element")
  assert_eq(mana.ffi.arr_index(big, big_n - 1), 99, "VLA large last element")

  -- Byte VLA
  local bytes = mana.ffi.cdata(byte_vla_t, 5)
  assert_eq(#bytes, 5, "#byte VLA")
  assert_eq(mana.ffi.runtime_size_of(bytes), 5, "sizeof(byte VLA)")
  for i = 0, 4 do mana.ffi.arr_new_index(bytes, i, u8(i + 1)) end
  assert_eq(mana.ffi.arr_index(bytes, 4), 5, "byte VLA[4]")

  -- Struct-element VLA
  local pts = mana.ffi.cdata(point_vla_t, 3)
  assert_eq(#pts, 3, "#point VLA")
  assert_eq(mana.ffi.runtime_size_of(pts), 3 * mana.ffi.static_size_of(point_t), "sizeof(point VLA)")
  local p0 = mana.ffi.arr_index(pts, 0)
  mana.ffi.struct_new_index(p0, "x", i32(10))
  mana.ffi.struct_new_index(p0, "y", i32(20))
  assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(pts, 0), "x"), 10, "point VLA[0].x")
  assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(pts, 0), "y"), 20, "point VLA[0].y")
  -- Other elemeo      still zernts
  assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(pts, 1), "x"), 0, "point VLA[1].x zero")
  assert_eq(mana.ffi.struct_index(mana.ffi.arr_index(pts, 2), "y"), 0, "point VLA[2].y zero")

  -- Default __len on fixed-size arrays still works
  local fixed4 = mana.ffi.cdata(mana.ffi.ctype("vla", "int32_t[4]"))
  assert_eq(#fixed4, 4, "#fixed int32_t[4]")
  assert_eq(mana.ffi.runtime_size_of(fixed4), 16, "sizeof fixed int32_t[4]")

  -- address_of on VLA yields a pointer (usable with libc)
  local ap = mana.ffi.address_of(a)
  assert_true(ap ~= nil, "address_of(VLA)")
  local ap_i = mana.ffi.ptr_cast(int32_ptr_t, ap)
  assert_eq(cval(mana.ffi.ptr_deref(ap_i)), 10, "ptr_deref address_of(VLA) sees first element")

  -- Independent allocations do not alias
  local c1 = mana.ffi.cdata(int_vla_t, 2)
  local c2 = mana.ffi.cdata(int_vla_t, 2)
  mana.ffi.arr_new_index(c1, 0, i32(111))
  mana.ffi.arr_new_index(c2, 0, i32(222))
  assert_eq(mana.ffi.arr_index(c1, 0), 111, "VLA alloc independence c1")
  assert_eq(mana.ffi.arr_index(c2, 0), 222, "VLA alloc independence c2")

  io.stderr:write("[ok] VLA incomplete array T[] via mana.ffi.cdata(ctype, nelem)\n")

  mana.ffi.namespace("mdvla")
  mana.ffi.cdef("mdvla", [[
    typedef int int32_t;
    typedef unsigned char uint8_t;

    struct flex_rows {
      int32_t n;
      int32_t data[][4];
    };
  ]])

  local row_vla_t = mana.ffi.ctype("mdvla", "int32_t[][10]")
  local ti = mana.ffi.static_type_info(row_vla_t)
  assert_eq(ti.kind, "array", "typeinfo(int[][10]) kind array")
  assert_eq(ti.length, 0, "typeinfo(int[][10]) outer length 0")
  assert_true(ti.is_incomplete == true, "typeinfo(int[][10]) is_incomplete")
  assert_eq(ti.element_size, 40, "typeinfo(int[][10]) element_size == 10*4")
  assert_eq(mana.ffi.static_size_of(row_vla_t), 0, "sizeof(int[][10]) type is 0")

  -- Element type is fixed int[10]
  assert_true(mana.ffi.is_ctype(ti.element), "element is CType")
  local ti_elem = mana.ffi.static_type_info(ti.element)
  assert_eq(ti_elem.kind, "array", "element kind array")
  assert_eq(ti_elem.length, 10, "element length 10")
  assert_eq(ti_elem.size, 40, "element size 40")

  -- Allocate outer VLA of 3 rows
  local rows = 3
  local a = mana.ffi.cdata(row_vla_t, rows)
  assert_eq(#a, rows, "# outer VLA == rows")
  assert_eq(mana.ffi.runtime_size_of(a), rows * 40, "sizeof outer VLA")
  assert_eq(mana.ffi.runtime_type_info(a).length, rows, "typeinfo(cd).length")
  assert_eq(mana.ffi.runtime_type_info(a).size, rows * 40, "typeinfo(cd).size")

  -- Zero-init
  for i = 0, rows - 1 do
    for j = 0, 9 do
      assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a, i), j), 0, "zero-init [" .. i .. "][" .. j .. "]")
    end
  end

  -- Write / read through nested indices
  for i = 0, rows - 1 do
    for j = 0, 9 do
      mana.ffi.arr_new_index(mana.ffi.arr_index(a, i), j, i32(i * 100 + j))
    end
  end
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a, 0), 0), 0, "a[0][0]")
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a, 1), 5), 105, "a[1][5]")
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(a, 2), 9), 209, "a[2][9]")

  -- Inner fixed array views
  local row0 = mana.ffi.arr_index(a, 0)
  assert_eq(#row0, 10, "#a[0] == 10")
  assert_eq(mana.ffi.runtime_size_of(row0), 40, "sizeof(a[0])")
  assert_eq(mana.ffi.runtime_type_info(row0).length, 10, "typeinfo(a[0]).length static")
  assert_eq(mana.ffi.static_size_of(mana.ffi.type_of(a)), 0, "type_of outer still incomplete")

  -- nelem=0 / nelem=1 edges
  local z = mana.ffi.cdata(row_vla_t, 0)
  assert_eq(#z, 0, "# outer nelem=0")
  assert_eq(mana.ffi.runtime_size_of(z), 0, "sizeof outer nelem=0")
  local one = mana.ffi.cdata(row_vla_t, 1)
  assert_eq(#one, 1, "# outer nelem=1")
  assert_eq(mana.ffi.runtime_size_of(one), 40, "sizeof outer nelem=1")
  assert_eq(#mana.ffi.arr_index(one, 0), 10, "#one[0]")

  -- Complete multi-dim fixed array
  local mat_t = mana.ffi.ctype("mdvla", "uint8_t[4][8]")
  assert_eq(mana.ffi.static_size_of(mat_t), 32, "sizeof(uint8_t[4][8])")
  local mat = mana.ffi.cdata(mat_t)
  assert_eq(#mat, 4, "#mat rows")
  assert_eq(#mana.ffi.arr_index(mat, 0), 8, "#mat[0] cols")
  mana.ffi.arr_new_index(mana.ffi.arr_index(mat, 3), 7, i32(255))
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mat, 3), 7), 255, "mat[3][7]")

  -- 3D outer VLA: int[][2][3]
  local cube_t = mana.ffi.ctype("mdvla", "int32_t[][2][3]")
  assert_eq(mana.ffi.static_size_of(cube_t), 0, "sizeof(int[][2][3]) type 0")
  local ti_c = mana.ffi.static_type_info(cube_t)
  assert_eq(ti_c.element_size, 24, "element_size int[2][3] == 24")
  local cube = mana.ffi.cdata(cube_t, 2)
  assert_eq(#cube, 2, "#cube")
  assert_eq(mana.ffi.runtime_size_of(cube), 48, "sizeof cube")
  assert_eq(#mana.ffi.arr_index(cube, 0), 2, "#cube[0]")
  assert_eq(#mana.ffi.arr_index(mana.ffi.arr_index(cube, 0), 1), 3, "#cube[0][1]")
  mana.ffi.arr_new_index(mana.ffi.arr_index(mana.ffi.arr_index(cube, 1), 1), 2, i32(42))
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mana.ffi.arr_index(cube, 1), 1), 2), 42, "cube[1][1][2]")

  -- VLS with multi-dim flexible tail: data[][4]
  local flex_rows_t = mana.ffi.ctype("mdvla", "struct flex_rows")
  local prefix = mana.ffi.static_size_of(flex_rows_t)
  assert_true(prefix >= 4, "flex_rows prefix")
  assert_true(mana.ffi.static_type_info(flex_rows_t).has_flexible_array == true, "flex_rows has_flexible_array")
  local fr = mana.ffi.cdata(flex_rows_t, 3)
  assert_eq(mana.ffi.runtime_size_of(fr), prefix + 3 * 16, "sizeof flex_rows VLS")
  assert_eq(mana.ffi.runtime_type_info(fr).flex_length, 3, "flex_length")
  local data = mana.ffi.struct_index(fr, "data")
  assert_eq(#data, 3, "#flex_rows.data")
  assert_eq(#mana.ffi.arr_index(data, 0), 4, "#data[0]")
  mana.ffi.arr_new_index(mana.ffi.arr_index(data, 2), 3, i32(77))
  assert_eq(mana.ffi.arr_index(mana.ffi.arr_index(mana.ffi.struct_index(fr, "data"), 2), 3), 77, "flex_rows.data[2][3]")

  io.stderr:write("[ok] multi-dim outer VLA T[][N] / complete T[N][M]\n")

  -- VLA (incomplete array T[]): second arg must be a non-negative nelem
  do
    local vla_t = mana.ffi.ctype("types", "int_array")
    -- missing nelem
    assert_fails("FfiCdataVlaNeedsLen", mana.ffi.cdata, vla_t)
    -- non-number nelem
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, "10")
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, {})
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, true)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, function() end)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, vla_t, nil)
    -- negative nelem
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, vla_t, -1)
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, vla_t, -100)
    -- excess arguments still rejected
    assert_fails("FfiCdataExcessInitializers", function()
      return mana.ffi.cdata(vla_t, 4, 0)
    end)
    -- out-of-bounds index on a successfully allocated VLA
    local v = mana.ffi.cdata(vla_t, 3)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(v, 3) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(v, -1) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(v, 3, i32(0)) end)
    assert_fails("FfiCdataItemOutOfBounds", function() mana.ffi.arr_new_index(v, -1, i32(0)) end)
    -- nelem=0: any index is out of bounds
    local z = mana.ffi.cdata(vla_t, 0)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(z, 0) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(z, -1) end)
  end

  -- Multi-dim outer VLA (int[][10]): same nelem rules; inner rank fixed
  do
    local rows_t = mana.ffi.ctype("types", "int_rows")
    assert_fails("FfiCdataVlaNeedsLen", mana.ffi.cdata, rows_t)
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, rows_t, "3")
    assert_fails("FfiCdataVlaLenExpectedNumber", mana.ffi.cdata, rows_t, {})
    assert_fails("FfiCdataVlaNegativeLen", mana.ffi.cdata, rows_t, -1)
    assert_fails("FfiCdataExcessInitializers", function()
      return mana.ffi.cdata(rows_t, 2, 0)
    end)
    local a = mana.ffi.cdata(rows_t, 2)
    -- outer OOB
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(a, 2) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(a, -1) end)
    -- inner fixed rank OOB on a row view
    local row = mana.ffi.arr_index(a, 0)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(row, 10) end)
    assert_fails("FfiCdataItemOutOfBounds", function() return mana.ffi.arr_index(row, -1) end)
    -- incomplete element type T[][]: either ctype is rejected by the C
    -- frontend, or cdata refuses to allocate (elem size 0).
    assert_fails("FfiCtypeCompilationFailed", function()
      return mana.ffi.ctype("types", "int32_t[][]")
    end)
    -- If a nested-incomplete spelling somehow resolves, allocation must fail.
    do
      local ok, bad = pcall(mana.ffi.ctype, "types", "int32_t [] []")
      if ok and bad ~= nil then
        assert_fails("FfiCdataVlaIncompleteElement", mana.ffi.cdata, bad, 2)
      end
    end
  end
end
