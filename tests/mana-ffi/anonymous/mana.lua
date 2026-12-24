dofile("../common.lua")

function build:testSuite()
  mana.ffi.namespace("anon")
  mana.ffi.cdef("anon", [[
    struct incomplete;
    struct holder { struct incomplete *p; };
  ]])
  io.stderr:write("  [ok] incomplete struct pointer in cdef\n")

  local holder_t = mana.ffi.ctype("anon", "struct holder")
  assert_true(holder_t ~= nil, "struct holder ctype")
  local hsz = mana.ffi.static_size_of(holder_t)
  assert_eq(hsz, ptr_size, "sizeof(struct holder) == sizeof(pointer)")

  local h = mana.ffi.cdata(holder_t)
  mana.ffi.struct_new_index(h, "p", mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_true(cval(mana.ffi.struct_index(h, "p")) == nil, "holder.p NULL")

  -- Pointer to incomplete (opaque handle pattern)
  local inc_ptr_t = mana.ffi.ctype("anon", "struct incomplete *")
  assert_true(inc_ptr_t ~= nil, "struct incomplete * ctype")
  assert_eq(mana.ffi.static_size_of(inc_ptr_t), ptr_size, "sizeof(struct incomplete *)")
  local ip = mana.ffi.ptr_cast(inc_ptr_t, mana.ffi.NULL)
  assert_true(cval(ip) == nil, "NULL incomplete*")

  -- Complete the incomplete type later in the same namespace
  mana.ffi.cdef("anon", [[
    struct incomplete {
      int tag;
      void *payload;
    };
  ]])
  local inc_t = mana.ffi.ctype("anon", "struct incomplete")
  assert_true(inc_t ~= nil, "completed struct incomplete ctype")
  local isz = mana.ffi.static_size_of(inc_t)
  assert_true(isz >= 4 + ptr_size, "sizeof(completed incomplete) plausible")
  local obj = mana.ffi.cdata(inc_t)
  mana.ffi.struct_new_index(obj, "tag", i32(42))
  mana.ffi.struct_new_index(obj, "payload", mana.ffi.ptr_cast(void_ptr_t, mana.ffi.NULL))
  assert_eq(mana.ffi.struct_index(obj, "tag"), 42, "completed incomplete .tag")
  local hp = mana.ffi.address_of(obj)
  mana.ffi.struct_new_index(h, "p", hp)
  assert_true(mana.ffi.struct_index(h, "p") ~= nil, "holder.p set to completed object")
  io.stderr:write("  [ok] completing previously incomplete struct\n")

  -- Mutually referential incomplete structs
  do
    mana.ffi.namespace("anon_cycle")
    mana.ffi.cdef("anon_cycle", [[
      struct node_b;
      struct node_a {
        int id;
        struct node_b *peer;
      };
      struct node_b {
        int id;
        struct node_a *peer;
      };
    ]])
    local a_t = mana.ffi.ctype("anon_cycle", "struct node_a")
    local b_t = mana.ffi.ctype("anon_cycle", "struct node_b")
    local a = mana.ffi.cdata(a_t)
    local b = mana.ffi.cdata(b_t)
    mana.ffi.struct_new_index(a, "id", i32(1))
    mana.ffi.struct_new_index(b, "id", i32(2))
    mana.ffi.struct_new_index(a, "peer", mana.ffi.address_of(b))
    mana.ffi.struct_new_index(b, "peer", mana.ffi.address_of(a))
    -- peer is a pointer field; field access requires explicit mana.ffi.ptr_deref
    assert_eq(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(a, "peer")), "id"), 2, "node_a.peer.id")
    assert_eq(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(b, "peer")), "id"), 1, "node_b.peer.id")
    assert_eq(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(a, "peer")), "peer")), "id"), 1, "node_a.peer.peer.id cycle")
    io.stderr:write("  [ok] mutually referential incomplete structs\n")
  end

  -- Anonymous struct member (unnamed nested struct)
  do
    mana.ffi.namespace("anon_member")
    mana.ffi.cdef("anon_member", [[
      struct with_anon {
        int outer;
        struct {
          int x;
          int y;
        };
        int tail;
      };
    ]])
    local t = mana.ffi.ctype("anon_member", "struct with_anon")
    assert_true(t ~= nil, "struct with_anon ctype")
    local s = mana.ffi.cdata(t)
    mana.ffi.struct_new_index(s, "outer", i32(1))
    mana.ffi.struct_new_index(s, "x", i32(2))
    mana.ffi.struct_new_index(s, "y", i32(3))
    mana.ffi.struct_new_index(s, "tail", i32(4))
    assert_eq(mana.ffi.struct_index(s, "outer"), 1, "anon member outer")
    assert_eq(mana.ffi.struct_index(s, "x"), 2, "anon member .x promoted")
    assert_eq(mana.ffi.struct_index(s, "y"), 3, "anon member .y promoted")
    assert_eq(mana.ffi.struct_index(s, "tail"), 4, "anon member tail")
    assert_true(mana.ffi.static_size_of(t) >= 16, "sizeof(with_anon) >= 4*int")
    io.stderr:write("  [ok] anonymous struct member field promotion\n")
  end

  -- Anonymous union member
  do
    mana.ffi.namespace("anon_union")
    mana.ffi.cdef("anon_union", [[
      struct with_anon_union {
        int tag;
        union {
          int i;
          float f;
          void *p;
        };
      };
    ]])
    local t = mana.ffi.ctype("anon_union", "struct with_anon_union")
    local s = mana.ffi.cdata(t)
    mana.ffi.struct_new_index(s, "tag", i32(1))
    mana.ffi.struct_new_index(s, "i", i32(0x3f800000))
    assert_eq(mana.ffi.struct_index(s, "tag"), 1, "anon union .tag")
    assert_eq(mana.ffi.struct_index(s, "i"), 0x3f800000, "anon union .i")
    assert_near(mana.ffi.struct_index(s, "f"), 1.0, 1e-6, "anon union .f pun")
    io.stderr:write("  [ok] anonymous union member\n")
  end

  -- Self-referential linked list
  do
    mana.ffi.namespace("anon_list")
    mana.ffi.cdef("anon_list", [[
      struct list_node {
        int value;
        struct list_node *next;
      };
    ]])
    local node_t = mana.ffi.ctype("anon_list", "struct list_node")
    local n1 = mana.ffi.cdata(node_t)
    local n2 = mana.ffi.cdata(node_t)
    local n3 = mana.ffi.cdata(node_t)
    mana.ffi.struct_new_index(n1, "value", i32(10))
    mana.ffi.struct_new_index(n2, "value", i32(20))
    mana.ffi.struct_new_index(n3, "value", i32(30))
    mana.ffi.struct_new_index(n1, "next", mana.ffi.address_of(n2))
    mana.ffi.struct_new_index(n2, "next", mana.ffi.address_of(n3))
    mana.ffi.struct_new_index(n3, "next", mana.ffi.NULL)
    assert_eq(mana.ffi.struct_index(n1, "value"), 10, "list n1.value")
    -- next is a pointer field; field access requires explicit mana.ffi.ptr_deref
    assert_eq(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(n1, "next")), "value"), 20, "list n1.next.value")
    assert_eq(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(n1, "next")), "next")), "value"), 30, "list n1.next.next.value")
    assert_true(cval(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(mana.ffi.ptr_deref(mana.ffi.struct_index(n1, "next")), "next")), "next")) == nil, "list tail NULL")
    io.stderr:write("  [ok] self-referential struct list_node *\n")
  end

  -- Flexible array member (C99 incomplete array at end of struct)
  do
    mana.ffi.namespace("anon_flex")
    mana.ffi.cdef("anon_flex", [[
      struct flex {
        int len;
        int data[];
      };
    ]])
    local flex_t = mana.ffi.ctype("anon_flex", "struct flex")
    assert_true(flex_t ~= nil, "struct flex ctype")
    local fsz = mana.ffi.static_size_of(flex_t)
    assert_true(fsz >= 4, "sizeof(struct flex) >= 4")
    -- VLS requires nelem for the trailing flexible array (0 = prefix only).
    local fl = mana.ffi.cdata(flex_t, 0)
    mana.ffi.struct_new_index(fl, "len", i32(0))
    assert_eq(mana.ffi.struct_index(fl, "len"), 0, "flex.len")
    assert_true(mana.ffi.struct_index(fl, "data") ~= nil, "flex.data field present")
    assert_eq(#mana.ffi.struct_index(fl, "data"), 0, "flex.data length 0")
    io.stderr:write("  [ok] flexible array member\n")
  end

  -- Nested named struct members (anon-style layout)
  do
    mana.ffi.namespace("anon_wrap")
    mana.ffi.cdef("anon_wrap", [[
      struct timespec_pair {
        struct {
          long sec;
          long nsec;
        } a;
        struct {
          long sec;
          long nsec;
        } b;
      };
    ]])
    local t = mana.ffi.ctype("anon_wrap", "struct timespec_pair")
    local p = mana.ffi.cdata(t)
    mana.ffi.struct_new_index(mana.ffi.struct_index(p, "a"), "sec", i32(1))
    mana.ffi.struct_new_index(mana.ffi.struct_index(p, "a"), "nsec", i32(2))
    mana.ffi.struct_new_index(mana.ffi.struct_index(p, "b"), "sec", i32(3))
    mana.ffi.struct_new_index(mana.ffi.struct_index(p, "b"), "nsec", i32(4))
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(p, "a"), "sec"), 1, "named nested anon-style .a.sec")
    assert_eq(mana.ffi.struct_index(mana.ffi.struct_index(p, "b"), "nsec"), 4, "named nested anon-style .b.nsec")
    io.stderr:write("  [ok] nested named struct members (anon-style layout)\n")
  end

  -- Empty struct (implementation-defined size 0 or 1)
  do
    mana.ffi.namespace("anon_empty")
    mana.ffi.cdef("anon_empty", [[
      struct empty {};
      struct empty_holder {
        struct empty e;
        int after;
      };
    ]])
    local empty_t = mana.ffi.ctype("anon_empty", "empty")  -- tag name; empty aggregate rejects (T){0}
    local esz = mana.ffi.static_size_of(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local holder_t = mana.ffi.ctype("anon_empty", "struct empty_holder")
    local eh = mana.ffi.cdata(holder_t)
    mana.ffi.struct_new_index(eh, "after", i32(99))
    assert_eq(mana.ffi.struct_index(eh, "after"), 99, "empty_holder.after")
    io.stderr:write("  [ok] empty struct\n")
  end

  -- Incomplete enum forward declaration
  do
    mana.ffi.namespace("anon_enum")
    mana.ffi.cdef("anon_enum", [[
      enum opaque_enum;
      struct enum_holder {
        enum opaque_enum *p;
      };
    ]])
    local eh_t = mana.ffi.ctype("anon_enum", "struct enum_holder")
    assert_eq(mana.ffi.static_size_of(eh_t), ptr_size, "sizeof(enum_holder) with incomplete enum*")
    io.stderr:write("  [ok] incomplete enum pointer\n")
  end

  -- Array of pointers to incomplete type
  do
    mana.ffi.namespace("anon_arr")
    mana.ffi.cdef("anon_arr", [[
      struct hidden;
      struct hidden_table {
        int count;
        struct hidden **items;
      };
    ]])
    local ht_t = mana.ffi.ctype("anon_arr", "struct hidden_table")
    local ht = mana.ffi.cdata(ht_t)
    mana.ffi.struct_new_index(ht, "count", i32(0))
    mana.ffi.struct_new_index(ht, "items", mana.ffi.ptr_cast(void_ptr2_t, mana.ffi.NULL))
    assert_eq(mana.ffi.struct_index(ht, "count"), 0, "hidden_table.count")
    assert_true(cval(mana.ffi.struct_index(ht, "items")) == nil, "hidden_table.items NULL")
    io.stderr:write("  [ok] struct with pointer-to-pointer of incomplete type\n")
  end

  -- libc FILE as a classic incomplete / opaque type
  do
    mana.ffi.namespace("anon_file")
    mana.ffi.cdef("anon_file", [[
      typedef struct _IO_FILE FILE;
      FILE *fopen(const char *path, const char *mode);
      int fclose(FILE *stream);
      int fputc(int c, FILE *stream);
      int fgetc(FILE *stream);
    ]])
    local file_ptr_t = mana.ffi.ctype("anon_file", "FILE *")
    assert_true(file_ptr_t ~= nil, "FILE * ctype")
    assert_eq(mana.ffi.static_size_of(file_ptr_t), ptr_size, "sizeof(FILE *)")
    local fp = mana.ffi.ptr_cast(file_ptr_t, mana.ffi.NULL)
    assert_true(cval(fp) == nil, "NULL FILE *")
    io.stderr:write("  [ok] libc FILE as opaque incomplete pointer type\n")
  end

  io.stderr:write("[ok] anonymous / incomplete struct handling (edge cases)\n")

  mana.ffi.namespace("anon_deep")
  mana.ffi.cdef("anon_deep", [[
    typedef int int32_t;
    typedef long long int64_t;

    struct with_anon_struct {
      int32_t id;
      struct {
        int32_t x;
        int32_t y;
      };
      int32_t tail;
    };

    struct with_anon_union {
      int32_t tag;
      union {
        int32_t as_int;
        void *as_ptr;
        struct {
          short lo;
          short hi;
        };
      };
    };

    struct nested_anon {
      struct {
        union {
          int32_t i;
          float f;
        };
        int32_t extra;
      };
    };

    union outer_union {
      int32_t whole;
      struct {
        char b0;
        char b1;
        char b2;
        char b3;
      };
    };

    struct flex_anon {
      struct {
        int32_t kind;
        int32_t count;
      };
      int32_t payload[];
    };
  ]])

  -- Transparent struct fields appear at the outer level
  local was_t = mana.ffi.ctype("anon_deep", "struct with_anon_struct")
  local was = mana.ffi.cdata(was_t)
  mana.ffi.struct_new_index(was, "id", i32(1))
  mana.ffi.struct_new_index(was, "x", i32(10))
  mana.ffi.struct_new_index(was, "y", i32(20))
  mana.ffi.struct_new_index(was, "tail", i32(99))
  assert_eq(mana.ffi.struct_index(was, "id"), 1, "anon struct promoted .id")
  assert_eq(mana.ffi.struct_index(was, "x"), 10, "anon struct promoted .x")
  assert_eq(mana.ffi.struct_index(was, "y"), 20, "anon struct promoted .y")
  assert_eq(mana.ffi.struct_index(was, "tail"), 99, "anon struct promoted .tail")
  -- sizeof: 4 + 8 + 4 = 16
  assert_eq(mana.ffi.static_size_of(was_t), 16, "sizeof(with_anon_struct) == 16")

  -- Transparent union
  local wau_t = mana.ffi.ctype("anon_deep", "struct with_anon_union")
  local wau = mana.ffi.cdata(wau_t)
  mana.ffi.struct_new_index(wau, "tag", i32(7))
  mana.ffi.struct_new_index(wau, "as_int", i32(0x01020304))
  assert_eq(mana.ffi.struct_index(wau, "tag"), 7, "anon union .tag")
  assert_eq(mana.ffi.struct_index(wau, "as_int"), 0x01020304, "anon union .as_int")
  -- overlapping anonymous short pair (little-endian)
  assert_eq(mana.ffi.struct_index(wau, "lo"), 0x0304, "anon union nested .lo")
  assert_eq(mana.ffi.struct_index(wau, "hi"), 0x0102, "anon union nested .hi")
  mana.ffi.struct_new_index(wau, "as_ptr", mana.ffi.NULL)
  assert_true(cval(mana.ffi.struct_index(wau, "as_ptr")) == nil, "anon union .as_ptr = NULL")

  -- Nested anonymous struct containing anonymous union
  local na_t = mana.ffi.ctype("anon_deep", "struct nested_anon")
  local na = mana.ffi.cdata(na_t)
  mana.ffi.struct_new_index(na, "i", i32(42))
  assert_eq(mana.ffi.struct_index(na, "i"), 42, "nested anon .i")
  mana.ffi.struct_new_index(na, "extra", i32(100))
  assert_eq(mana.ffi.struct_index(na, "extra"), 100, "nested anon .extra")
  -- reinterpret as float through the anonymous union
  mana.ffi.struct_new_index(na, "f", f32(1.5))
  assert_near(mana.ffi.struct_index(na, "f"), 1.5, 1e-6, "nested anon .f")

  -- Anonymous struct inside a named union (byte view of int)
  local ou_t = mana.ffi.ctype("anon_deep", "union outer_union")
  local ou = mana.ffi.cdata(ou_t)
  mana.ffi.union_new_index(ou, "whole", i32(0x04030201))
  assert_eq(mana.ffi.union_index(ou, "b0"), 0x01, "outer_union.b0")
  assert_eq(mana.ffi.union_index(ou, "b1"), 0x02, "outer_union.b1")
  assert_eq(mana.ffi.union_index(ou, "b2"), 0x03, "outer_union.b2")
  assert_eq(mana.ffi.union_index(ou, "b3"), 0x04, "outer_union.b3")
  -- mutate a byte and observe the whole
  mana.ffi.union_new_index(ou, "b0", i32(0xFF))
  assert_eq(mana.ffi.union_index(ou, "whole"), 0x040302FF, "outer_union.whole after b0 write")

  -- Flexible + anonymous header
  local fa_t = mana.ffi.ctype("anon_deep", "struct flex_anon")
  assert_eq(mana.ffi.static_size_of(fa_t), 8, "sizeof(flex_anon) fixed == 8")
  local fa = vls_new("anon_deep", "struct flex_anon", 3, 4)
  mana.ffi.struct_new_index(fa, "kind", i32(2))
  mana.ffi.struct_new_index(fa, "count", i32(3))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fa, "payload"), 0, i32(100))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fa, "payload"), 1, i32(200))
  mana.ffi.arr_new_index(mana.ffi.struct_index(fa, "payload"), 2, i32(300))
  assert_eq(mana.ffi.struct_index(fa, "kind"), 2, "flex_anon.kind (anon promoted)")
  assert_eq(mana.ffi.struct_index(fa, "count"), 3, "flex_anon.count (anon promoted)")
  assert_eq(mana.ffi.arr_index(mana.ffi.struct_index(fa, "payload"), 2), 300, "flex_anon.payload[2]")

  io.stderr:write("  [ok] deep anonymous struct/union field promotion\n")
end
