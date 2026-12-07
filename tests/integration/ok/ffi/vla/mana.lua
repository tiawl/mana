dofile("../common.lua")

function build:testSuite()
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
  assert_eq(ffi.staticsizeof(flex_t), 4, "sizeof(struct flex) == sizeof(int32_t)")

  local n = 8
  local flex_ptr_t = ffi.ctype("arrays", "struct flex *")
  local buf = char_arr(4 + n * 4)
  local _f = ffi.ptrcast(flex_ptr_t, ffi.addressof(buf))
  -- field access does not auto-deref pointer-to-struct; field access requires explicit deref
  local fv = ffi.ptrderef(_f)
  ffi.structnewindex(fv, "len", i32(n))
  for i = 0, n-1 do ffi.arrnewindex(ffi.structindex(fv, "data"), i, i32(i * 10)) end
  assert_eq(ffi.structindex(fv, "len"), n, "flex.len")
  assert_eq(ffi.arrindex(ffi.structindex(fv, "data"), 3), 30, "flex.data[3]")

  -- pure incomplete array type also has size 0
  local int_array_t = ffi.C.arrays.int_array
  assert_true(int_array_t ~= nil, "ffi.C.arrays.int_array resolves typedef")
  assert_eq(ffi.staticsizeof(int_array_t), 0, "sizeof(int_array) == 0")
  assert_eq(ffi.staticsizeof(ffi.C.arrays.int_array), 0, "sizeof(int_array) via ffi.C == 0")

  -- indexing typedef from previous cdef: resolve via ffi.ctype
  local int_array_ctype = ffi.ctype("arrays", "int_array")
  assert_true(int_array_ctype ~= nil, "ffi.ctype(arrays, int_array) resolves typedef")
  assert_eq(ffi.staticsizeof(int_array_ctype), 0, "sizeof(ctype int_array) == 0")

  -- pointer-to-incomplete-array is a usable (non-zero-size) type for cast
  local int_array_ptr_t = ffi.ctype("arrays", "int_array *")
  assert_true(int_array_ptr_t ~= nil, "ffi.ctype(arrays, int_array *) resolves")
  local ptr_sz = ffi.staticsizeof(int_array_ptr_t)
  assert_true(ptr_sz == 4 or ptr_sz == 8, "sizeof(int_array *) is pointer size")

  -- allocate concrete int storage and obtain an int_array* view via cast
  local n_elems = 6
  local backing = i32_arr(n_elems)
  for i = 0, n_elems - 1 do ffi.arrnewindex(backing, i, i32((i + 1) * 11)) end
  local p_arr = ffi.ptrcast(int_array_ptr_t, ffi.addressof(backing))
  assert_true(p_arr ~= nil, "ffi.ptrcast(int_array *, backing) succeeds")

  -- int_array* element type is zero-sized, so index via int32_t* instead
  local p = ffi.ptrcast(int32_ptr_t, ffi.addressof(backing))
  assert_true(p ~= nil, "ffi.ptrcast(int32_t *, backing) succeeds")
  assert_eq(pget(p, 0), 11, "int32_t* [0] via cast from int_array backing")
  assert_eq(pget(p, 2), 33, "int32_t* [2] via cast")
  assert_eq(pget(p, 5), 66, "int32_t* [5] via cast")

  -- mutate through the pointer view (covers pset / ptrnewderef on cast pointer elements)
  pset(p, 1, i32(999))
  assert_eq(ffi.arrindex(backing, 1), 999, "write via int32_t* mutates backing")
  pset(p, 3, i32(777))
  assert_eq(ffi.arrindex(backing, 3), 777, "pset via int32_t* element mutates backing")
  assert_eq(pget(p, 3), 777, "read back via int32_t* after pset")

  -- also exercise int_array* round-trip: cast back to void* / int32_t* and compare
  local as_void = ffi.ptrcast(void_ptr_t, p_arr)
  local p2 = ffi.ptrcast(int32_ptr_t, as_void)
  assert_eq(pget(p2, 0), 11, "int_array* -> void* -> int32_t* preserves address")
  assert_eq(pget(p2, 3), 777, "same storage visible after pointer casts")

  -- fixed array still works as before; also exercise arrnewindex on its data[] element
  local fixed_t = ffi.C.arrays.fixed
  assert_eq(ffi.staticsizeof(fixed_t), 20, "sizeof(struct fixed) == 4 + 4*4")
  local fixed = ffi.cdata(fixed_t)
  ffi.structnewindex(fixed, "len", i32(4))
  ffi.arrnewindex(ffi.structindex(fixed, "data"), 0, i32(10))
  ffi.arrnewindex(ffi.structindex(fixed, "data"), 3, i32(40))
  assert_eq(ffi.arrindex(ffi.structindex(fixed, "data"), 0), 10, "fixed.data[0]")
  ffi.arrnewindex(ffi.structindex(fixed, "data"), 1, i32(20))
  assert_eq(ffi.arrindex(ffi.structindex(fixed, "data"), 1), 20, "arrnewindex on fixed.data element")
  assert_eq(ffi.arrindex(ffi.structindex(fixed, "data"), 3), 40, "fixed.data[3] unchanged")
  print("[ok] incomplete / flexible arrays")

  ffi.namespace("vla")
  ffi.cdef("vla", [[
    typedef int int32_t;
    typedef unsigned char uint8_t;
    typedef struct { int32_t x; int32_t y; } point_t;
    typedef int32_t int_vla[];
    typedef uint8_t byte_vla[];
    typedef point_t point_vla[];
  ]])

  local int_vla_t = ffi.ctype("vla", "int_vla")
  local byte_vla_t = ffi.ctype("vla", "byte_vla")
  local point_vla_t = ffi.ctype("vla", "point_vla")
  local int_t = ffi.ctype("vla", "int32_t")
  local point_t = ffi.ctype("vla", "point_t")

  -- Type remains incomplete
  assert_eq(ffi.staticsizeof(int_vla_t), 0, "sizeof(int_vla) type is 0")
  local ti_type = ffi.statictypeinfo(int_vla_t)
  assert_eq(ti_type.kind, "array", "typeinfo(int_vla) kind array")
  assert_eq(ti_type.length, 0, "typeinfo(int_vla) static length 0")
  assert_true(ti_type.is_incomplete == true, "typeinfo(int_vla) is_incomplete")
  assert_eq(ti_type.element_size, 4, "typeinfo(int_vla) element_size 4")

  -- Also accept spelling int32_t[] directly
  local direct_vla_t = ffi.ctype("vla", "int32_t[]")
  assert_eq(ffi.staticsizeof(direct_vla_t), 0, "sizeof(int32_t[]) type is 0")
  assert_eq(ffi.statictypeinfo(direct_vla_t).length, 0, "typeinfo(int32_t[]) length 0")

  -- Allocate with various lengths
  local a0 = ffi.cdata(int_vla_t, 0)
  assert_true(a0 ~= nil, "VLA nelem=0 allocates")
  assert_eq(ffi.runtimesizeof(a0), 0, "sizeof(VLA nelem=0) == 0")
  assert_eq(#a0, 0, "#VLA nelem=0 == 0")

  local a1 = ffi.cdata(int_vla_t, 1)
  assert_eq(ffi.runtimesizeof(a1), 4, "sizeof(VLA nelem=1) == 4")
  assert_eq(#a1, 1, "#VLA nelem=1 == 1")
  ffi.arrnewindex(a1, 0, i32(42))
  assert_eq(ffi.arrindex(a1, 0), 42, "VLA[0] read/write nelem=1")

  local n = 7
  local a = ffi.cdata(int_vla_t, n)
  assert_true(a ~= nil, "VLA nelem=7 allocates")
  assert_eq(ffi.runtimesizeof(a), n * 4, "sizeof(VLA) == nelem * element_size")
  assert_eq(#a, n, "#VLA == nelem")

  -- Zero-initialized
  for i = 0, n - 1 do
    assert_eq(ffi.arrindex(a, i), 0, "VLA zero-init index " .. i)
  end

  -- Write / read all elements
  for i = 0, n - 1 do
    ffi.arrnewindex(a, i, i32((i + 1) * 10))
  end
  for i = 0, n - 1 do
    assert_eq(ffi.arrindex(a, i), (i + 1) * 10, "VLA readback index " .. i)
  end

  -- typeof keeps the incomplete type (not rewritten to int[7])
  local a_ct = ffi.typeof(a)
  assert_true(ffi.isctype(a_ct), "typeof(VLA) is CType")
  assert_eq(ffi.staticsizeof(a_ct), 0, "typeof(VLA) still incomplete (sizeof 0)")
  local ti_a_ct = ffi.statictypeinfo(a_ct)
  assert_eq(ti_a_ct.length, 0, "typeof(VLA) typeinfo length still 0")
  assert_true(ti_a_ct.is_incomplete == true, "typeof(VLA) still is_incomplete")

  -- typeinfo on the cdata reports runtime length and size
  local ti_cd = ffi.runtimetypeinfo(a)
  assert_eq(ti_cd.kind, "array", "typeinfo(VLA cdata) kind")
  assert_eq(ti_cd.length, n, "typeinfo(VLA cdata) runtime length")
  assert_eq(ti_cd.size, n * 4, "typeinfo(VLA cdata) runtime size")
  assert_true(ti_cd.is_incomplete == nil or ti_cd.is_incomplete == false,
    "typeinfo(VLA cdata) not incomplete when length known")
  assert_eq(ti_cd.element_size, 4, "typeinfo(VLA cdata) element_size")

  -- Two VLAs of different lengths both keep an incomplete typeof
  local b = ffi.cdata(int_vla_t, 3)
  assert_eq(#b, 3, "#VLA nelem=3")
  assert_eq(ffi.runtimesizeof(b), 12, "sizeof(VLA nelem=3)")
  assert_eq(ffi.staticsizeof(ffi.typeof(a)), 0, "typeof(VLA a) still incomplete")
  assert_eq(ffi.staticsizeof(ffi.typeof(b)), 0, "typeof(VLA b) still incomplete")
  assert_eq(ffi.statictypeinfo(ffi.typeof(a)).length, 0, "typeof(VLA a).length == 0")
  assert_eq(ffi.statictypeinfo(ffi.typeof(b)).length, 0, "typeof(VLA b).length == 0")
  -- Runtime lengths differ while types stay incomplete
  assert_eq(ffi.runtimetypeinfo(a).length, n, "runtime length of a")
  assert_eq(ffi.runtimetypeinfo(b).length, 3, "runtime length of b")

  -- Large-ish length
  local big_n = 1024
  local big = ffi.cdata(int_vla_t, big_n)
  assert_eq(#big, big_n, "#VLA large")
  assert_eq(ffi.runtimesizeof(big), big_n * 4, "sizeof(VLA large)")
  ffi.arrnewindex(big, 0, i32(1))
  ffi.arrnewindex(big, big_n - 1, i32(99))
  assert_eq(ffi.arrindex(big, 0), 1, "VLA large first element")
  assert_eq(ffi.arrindex(big, big_n - 1), 99, "VLA large last element")

  -- Byte VLA
  local bytes = ffi.cdata(byte_vla_t, 5)
  assert_eq(#bytes, 5, "#byte VLA")
  assert_eq(ffi.runtimesizeof(bytes), 5, "sizeof(byte VLA)")
  for i = 0, 4 do ffi.arrnewindex(bytes, i, u8(i + 1)) end
  assert_eq(ffi.arrindex(bytes, 4), 5, "byte VLA[4]")

  -- Struct-element VLA
  local pts = ffi.cdata(point_vla_t, 3)
  assert_eq(#pts, 3, "#point VLA")
  assert_eq(ffi.runtimesizeof(pts), 3 * ffi.staticsizeof(point_t), "sizeof(point VLA)")
  local p0 = ffi.arrindex(pts, 0)
  ffi.structnewindex(p0, "x", i32(10))
  ffi.structnewindex(p0, "y", i32(20))
  assert_eq(ffi.structindex(ffi.arrindex(pts, 0), "x"), 10, "point VLA[0].x")
  assert_eq(ffi.structindex(ffi.arrindex(pts, 0), "y"), 20, "point VLA[0].y")
  -- Other elemeo      still zernts
  assert_eq(ffi.structindex(ffi.arrindex(pts, 1), "x"), 0, "point VLA[1].x zero")
  assert_eq(ffi.structindex(ffi.arrindex(pts, 2), "y"), 0, "point VLA[2].y zero")

  -- Default __len on fixed-size arrays still works
  local fixed4 = ffi.cdata(ffi.ctype("vla", "int32_t[4]"))
  assert_eq(#fixed4, 4, "#fixed int32_t[4]")
  assert_eq(ffi.runtimesizeof(fixed4), 16, "sizeof fixed int32_t[4]")

  -- addressof on VLA yields a pointer (usable with libc)
  local ap = ffi.addressof(a)
  assert_true(ap ~= nil, "addressof(VLA)")
  local ap_i = ffi.ptrcast(int32_ptr_t, ap)
  assert_eq(cval(ffi.ptrderef(ap_i)), 10, "ptrderef addressof(VLA) sees first element")

  -- Independent allocations do not alias
  local c1 = ffi.cdata(int_vla_t, 2)
  local c2 = ffi.cdata(int_vla_t, 2)
  ffi.arrnewindex(c1, 0, i32(111))
  ffi.arrnewindex(c2, 0, i32(222))
  assert_eq(ffi.arrindex(c1, 0), 111, "VLA alloc independence c1")
  assert_eq(ffi.arrindex(c2, 0), 222, "VLA alloc independence c2")

  print("[ok] VLA incomplete array T[] via ffi.cdata(ctype, nelem)")

  ffi.namespace("mdvla")
  ffi.cdef("mdvla", [[
    typedef int int32_t;
    typedef unsigned char uint8_t;

    struct flex_rows {
      int32_t n;
      int32_t data[][4];
    };
  ]])

  local row_vla_t = ffi.ctype("mdvla", "int32_t[][10]")
  local ti = ffi.statictypeinfo(row_vla_t)
  assert_eq(ti.kind, "array", "typeinfo(int[][10]) kind array")
  assert_eq(ti.length, 0, "typeinfo(int[][10]) outer length 0")
  assert_true(ti.is_incomplete == true, "typeinfo(int[][10]) is_incomplete")
  assert_eq(ti.element_size, 40, "typeinfo(int[][10]) element_size == 10*4")
  assert_eq(ffi.staticsizeof(row_vla_t), 0, "sizeof(int[][10]) type is 0")

  -- Element type is fixed int[10]
  assert_true(ffi.isctype(ti.element), "element is CType")
  local ti_elem = ffi.statictypeinfo(ti.element)
  assert_eq(ti_elem.kind, "array", "element kind array")
  assert_eq(ti_elem.length, 10, "element length 10")
  assert_eq(ti_elem.size, 40, "element size 40")

  -- Allocate outer VLA of 3 rows
  local rows = 3
  local a = ffi.cdata(row_vla_t, rows)
  assert_eq(#a, rows, "# outer VLA == rows")
  assert_eq(ffi.runtimesizeof(a), rows * 40, "sizeof outer VLA")
  assert_eq(ffi.runtimetypeinfo(a).length, rows, "typeinfo(cd).length")
  assert_eq(ffi.runtimetypeinfo(a).size, rows * 40, "typeinfo(cd).size")

  -- Zero-init
  for i = 0, rows - 1 do
    for j = 0, 9 do
      assert_eq(ffi.arrindex(ffi.arrindex(a, i), j), 0, "zero-init [" .. i .. "][" .. j .. "]")
    end
  end

  -- Write / read through nested indices
  for i = 0, rows - 1 do
    for j = 0, 9 do
      ffi.arrnewindex(ffi.arrindex(a, i), j, i32(i * 100 + j))
    end
  end
  assert_eq(ffi.arrindex(ffi.arrindex(a, 0), 0), 0, "a[0][0]")
  assert_eq(ffi.arrindex(ffi.arrindex(a, 1), 5), 105, "a[1][5]")
  assert_eq(ffi.arrindex(ffi.arrindex(a, 2), 9), 209, "a[2][9]")

  -- Inner fixed array views
  local row0 = ffi.arrindex(a, 0)
  assert_eq(#row0, 10, "#a[0] == 10")
  assert_eq(ffi.runtimesizeof(row0), 40, "sizeof(a[0])")
  assert_eq(ffi.runtimetypeinfo(row0).length, 10, "typeinfo(a[0]).length static")
  assert_eq(ffi.staticsizeof(ffi.typeof(a)), 0, "typeof outer still incomplete")

  -- nelem=0 / nelem=1 edges
  local z = ffi.cdata(row_vla_t, 0)
  assert_eq(#z, 0, "# outer nelem=0")
  assert_eq(ffi.runtimesizeof(z), 0, "sizeof outer nelem=0")
  local one = ffi.cdata(row_vla_t, 1)
  assert_eq(#one, 1, "# outer nelem=1")
  assert_eq(ffi.runtimesizeof(one), 40, "sizeof outer nelem=1")
  assert_eq(#ffi.arrindex(one, 0), 10, "#one[0]")

  -- Complete multi-dim fixed array
  local mat_t = ffi.ctype("mdvla", "uint8_t[4][8]")
  assert_eq(ffi.staticsizeof(mat_t), 32, "sizeof(uint8_t[4][8])")
  local mat = ffi.cdata(mat_t)
  assert_eq(#mat, 4, "#mat rows")
  assert_eq(#ffi.arrindex(mat, 0), 8, "#mat[0] cols")
  ffi.arrnewindex(ffi.arrindex(mat, 3), 7, i32(255))
  assert_eq(ffi.arrindex(ffi.arrindex(mat, 3), 7), 255, "mat[3][7]")

  -- 3D outer VLA: int[][2][3]
  local cube_t = ffi.ctype("mdvla", "int32_t[][2][3]")
  assert_eq(ffi.staticsizeof(cube_t), 0, "sizeof(int[][2][3]) type 0")
  local ti_c = ffi.statictypeinfo(cube_t)
  assert_eq(ti_c.element_size, 24, "element_size int[2][3] == 24")
  local cube = ffi.cdata(cube_t, 2)
  assert_eq(#cube, 2, "#cube")
  assert_eq(ffi.runtimesizeof(cube), 48, "sizeof cube")
  assert_eq(#ffi.arrindex(cube, 0), 2, "#cube[0]")
  assert_eq(#ffi.arrindex(ffi.arrindex(cube, 0), 1), 3, "#cube[0][1]")
  ffi.arrnewindex(ffi.arrindex(ffi.arrindex(cube, 1), 1), 2, i32(42))
  assert_eq(ffi.arrindex(ffi.arrindex(ffi.arrindex(cube, 1), 1), 2), 42, "cube[1][1][2]")

  -- VLS with multi-dim flexible tail: data[][4]
  local flex_rows_t = ffi.ctype("mdvla", "struct flex_rows")
  local prefix = ffi.staticsizeof(flex_rows_t)
  assert_true(prefix >= 4, "flex_rows prefix")
  assert_true(ffi.statictypeinfo(flex_rows_t).has_flexible_array == true, "flex_rows has_flexible_array")
  local fr = ffi.cdata(flex_rows_t, 3)
  assert_eq(ffi.runtimesizeof(fr), prefix + 3 * 16, "sizeof flex_rows VLS")
  assert_eq(ffi.runtimetypeinfo(fr).flex_length, 3, "flex_length")
  local data = ffi.structindex(fr, "data")
  assert_eq(#data, 3, "#flex_rows.data")
  assert_eq(#ffi.arrindex(data, 0), 4, "#data[0]")
  ffi.arrnewindex(ffi.arrindex(data, 2), 3, i32(77))
  assert_eq(ffi.arrindex(ffi.arrindex(ffi.structindex(fr, "data"), 2), 3), 77, "flex_rows.data[2][3]")

  print("[ok] multi-dim outer VLA T[][N] / complete T[N][M]")
end
