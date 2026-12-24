dofile("../common.lua")

function build:testSuite()
  -- Typedef names from cdef are interned in the namespace defs map, so
  -- repeated mana.ffi.ctype with the same typedef string yields the same node.
  local int_a = int32_t
  local int_b = int32_t
  -- Use uint32_t cdata for mixed-operand checks: int32_t has a
  -- metatype __eq (from the earlier scalar metatype section) that always
  -- Scalar conversion helpers must not be applied to CType operands.
  local cd = u32(1)

  assert_true(int_a == int_b, "CType.__eq same typedef string twice (interned)")
  assert_true(int_a == int_a, "CType.__eq self")
  assert_true(not (int_a == uint32_t), "CType.__eq int32 vs uint32")
  assert_true(not (int_a == float32_t), "CType.__eq int vs float")

  -- Compound type strings (arrays, pointers, "struct Foo") are resolved
  -- afresh and are NOT interned by ctype; equality is still pointer identity
  -- of the CType node, so the same Lua userdata compares equal to itself.
  local arr4 = mana.ffi.ctype("types", "int32_t[4]")
  local arr8 = mana.ffi.ctype("types", "int32_t[8]")

  assert_true(arr4 == arr4, "CType.__eq array self")
  assert_true(int32_ptr_t == int32_ptr_t, "CType.__eq pointer self")
  assert_true(point2_t == point2_t, "CType.__eq struct self")
  assert_true(not (arr4 == arr8), "CType.__eq different array lengths")
  assert_true(not (arr4 == int_a), "CType.__eq array vs element")
  assert_true(not (int_a == int32_ptr_t), "CType.__eq scalar vs pointer")
  assert_true(not (int32_ptr_t == void_ptr_t), "CType.__eq int* vs void*")
  assert_true(not (int_a == point2_t), "CType.__eq scalar vs struct")

  -- Two separate ctype() calls for a non-interned spelling may yield
  -- distinct nodes (still valid CTypes). Document the edge without
  -- requiring either outcome: both must be CTypes; identity is optional.
  local arr4_again = mana.ffi.ctype("types", "int32_t[4]")
  assert_true(mana.ffi.is_ctype(arr4_again), "second array ctype is CType")
  -- If the implementation later interns compound types, equality holds;
  -- if not, inequality holds. Either is acceptable; only require consistency
  -- of is_ctype and that self-equality still works.
  assert_true(arr4_again == arr4_again, "second array ctype self-equal")

  -- Mixed operands: __eq returns false (not an error)
  assert_true(not (uint32_t == cd), "CType.__eq CType vs cdata")
  assert_true(not (int_a == 42), "CType.__eq CType vs number")
  assert_true(not (int_a == nil), "CType.__eq CType vs nil")
  assert_true(not (int_a == "int32_t"), "CType.__eq CType vs string")
  assert_true(not (int_a == {}), "CType.__eq CType vs table")
  -- CData.__eq may dispatch a user metatype; uint32_t has none, so this
  -- falls back to userdata identity and returns false against a CType.
  assert_true(not (cd == uint32_t), "CType.__eq cdata vs CType")
  assert_true(not (42 == int_a), "CType.__eq number vs CType")

  -- type_of on two cdata built from the same CType share that node's identity
  local cd_i = mana.ffi.int_cast(int_a, 1)
  local cd2 = mana.ffi.int_cast(int_a, 99)
  assert_true(mana.ffi.is_ctype(mana.ffi.type_of(cd_i)), "type_of returns CType")
  assert_true(mana.ffi.type_of(cd_i) == mana.ffi.type_of(cd2), "type_of equal for same-type cdata")
  -- type_of should recover the interned typedef node used at construction
  assert_true(mana.ffi.type_of(cd_i) == int_a, "type_of(cdata) equals construction CType when interned")

  io.stderr:write("[ok] CType.__eq\n")
end
