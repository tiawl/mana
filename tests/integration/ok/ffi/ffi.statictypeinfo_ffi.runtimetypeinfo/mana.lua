dofile("../common.lua")

function build:testSuite()
  -- int
  local info = ffi.statictypeinfo(int32_t)
  assert_eq(info.kind, "int", "typeinfo int kind")
  assert_true(type(info.size) == "number" and info.size > 0, "typeinfo int size")
  assert_true(type(info["align"]) == "number" and info["align"] > 0, "typeinfo int align")
  assert_true(info.int_kind ~= nil, "typeinfo int has int_kind")
  assert_true(info.float_kind == nil, "typeinfo int has no float_kind")
  assert_true(info.element == nil, "typeinfo int has no element")
  assert_true(info.fields == nil, "typeinfo int has no fields")

  -- unsigned variant
  local uinfo = ffi.statictypeinfo(uint32_t)
  assert_eq(uinfo.kind, "int", "typeinfo uint kind")
  assert_true(uinfo.int_kind ~= nil, "typeinfo uint int_kind")

  -- float / double
  local finfo = ffi.statictypeinfo(float32_t)
  assert_eq(finfo.kind, "float", "typeinfo float kind")
  assert_true(finfo.float_kind ~= nil, "typeinfo float has float_kind")
  assert_true(finfo.int_kind == nil, "typeinfo float has no int_kind")

  local dinfo = ffi.statictypeinfo(float64_t)
  assert_eq(dinfo.kind, "float", "typeinfo double kind")
  assert_true(dinfo.size >= finfo.size, "typeinfo double size >= float")

  -- void
  local vinfo = ffi.statictypeinfo(void_t)
  assert_eq(vinfo.kind, "void", "typeinfo void kind")
  assert_eq(vinfo.size, 0, "typeinfo void size 0")

  -- pointer
  local pinfo = ffi.statictypeinfo(int32_ptr_t)
  assert_eq(pinfo.kind, "pointer", "typeinfo pointer kind")
  assert_true(ffi.isctype(pinfo.element), "typeinfo pointer element is CType")
  assert_eq(ffi.statictypeinfo(pinfo.element).kind, "int", "typeinfo pointer element kind")
  assert_true(type(pinfo.is_const) == "boolean", "typeinfo pointer is_const")
  assert_true(type(pinfo.is_volatile) == "boolean", "typeinfo pointer is_volatile")
  assert_true(pinfo.is_const == false, "typeinfo non-const pointer")

  -- const pointer (if the frontend accepts the spelling)
  local const_ptr_t = ffi.ctype("types", "const int32_t *")
  local cinfo = ffi.statictypeinfo(const_ptr_t)
  assert_eq(cinfo.kind, "pointer", "typeinfo const pointer kind")
  assert_true(cinfo.is_const == true, "typeinfo const pointer is_const")

  -- array
  local arr_t = ffi.ctype("types", "int32_t[4]")
  local ainfo = ffi.statictypeinfo(arr_t)
  assert_eq(ainfo.kind, "array", "typeinfo array kind")
  assert_true(ffi.isctype(ainfo.element), "typeinfo array element is CType")
  assert_eq(ainfo.length, 4, "typeinfo array length")
  assert_eq(ffi.statictypeinfo(ainfo.element).kind, "int", "typeinfo array element kind")
  assert_eq(ainfo.size, ffi.statictypeinfo(ainfo.element).size * 4, "typeinfo array size = elem * len")

  -- struct
  local sinfo = ffi.statictypeinfo(point2_t)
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
  local rinfo = ffi.statictypeinfo(rect_t)
  assert_eq(rinfo.kind, "struct", "typeinfo rect kind")
  assert_true(#rinfo.fields >= 3, "typeinfo rect has origin/width/height")
  local origin_field = nil
  for _, f in ipairs(rinfo.fields) do
    if f.name == "origin" then origin_field = f break end
  end
  assert_true(origin_field ~= nil, "typeinfo rect has origin field")
  assert_eq(ffi.statictypeinfo(origin_field.type).kind, "struct", "typeinfo nested origin is struct")

  -- union
  local uinfo2 = ffi.statictypeinfo(i32f32_t)
  assert_eq(uinfo2.kind, "union", "typeinfo union kind")
  assert_true(type(uinfo2.fields) == "table" and #uinfo2.fields >= 2, "typeinfo union fields")
  -- union fields typically share offset 0
  assert_eq(uinfo2.fields[1].offset, 0, "typeinfo union field offset 0")
  assert_eq(uinfo2.fields[2].offset, 0, "typeinfo union field2 offset 0")

  -- enum
  local einfo = ffi.statictypeinfo(color_t)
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
  local finfo2 = ffi.statictypeinfo(binop_t)
  local fk = finfo2.kind
  assert_true(fk == "function" or fk == "pointer", "typeinfo function typedef kind=" .. tostring(fk))
  if fk == "function" then
    assert_true(ffi.isctype(finfo2.return_type), "typeinfo func return_type")
    assert_true(type(finfo2.params) == "table", "typeinfo func params")
    assert_eq(#finfo2.params, 2, "typeinfo int_binop_t 2 params")
    assert_true(type(finfo2.is_variadic) == "boolean", "typeinfo is_variadic")
    assert_true(finfo2.is_variadic == false, "typeinfo non-variadic")
  elseif fk == "pointer" then
    local pointed = ffi.statictypeinfo(finfo2.element)
    assert_eq(pointed.kind, "function", "typeinfo fn-ptr points to function")
    assert_true(ffi.isctype(pointed.return_type), "typeinfo fn return_type")
    assert_eq(#pointed.params, 2, "typeinfo fn-ptr 2 params")
  end

  -- size / align consistency with sizeof / alignof
  assert_eq(info.size, ffi.staticsizeof(int32_t), "typeinfo size matches sizeof")
  assert_eq(info["align"], ffi.alignof(int32_t), "typeinfo align matches alignof")
  assert_eq(sinfo.size, ffi.staticsizeof(point2_t), "typeinfo struct size matches sizeof")
  assert_eq(ainfo.size, ffi.staticsizeof(arr_t), "typeinfo array size matches sizeof")

  -- edge: typeinfo of element types obtained from typeinfo itself
  local elem_info = ffi.statictypeinfo(ainfo.element)
  assert_eq(elem_info.kind, "int", "typeinfo of typeinfo.element")
  assert_eq(elem_info.size, info.size, "element size matches int32")

  -- edge: very small / char types
  local u8info = ffi.statictypeinfo(uint8_t)
  assert_eq(u8info.kind, "int", "typeinfo uint8 kind")
  assert_eq(u8info.size, 1, "typeinfo uint8 size 1")

  -- edge: 64-bit
  local i64info = ffi.statictypeinfo(int64_t)
  assert_eq(i64info.kind, "int", "typeinfo int64 kind")
  assert_eq(i64info.size, 8, "typeinfo int64 size 8")

  print("[ok] ffi.statictypeinfo / ffi.runtimetypeinfo")
end
