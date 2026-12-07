dofile("../common.lua")

function build:testSuite()
  ffi.namespace("anon")
  ffi.cdef("anon", [[
    struct incomplete;
    struct holder { struct incomplete *p; };
  ]])
  print("  [ok] incomplete struct pointer in cdef")

  local holder_t = ffi.ctype("anon", "struct holder")
  assert_true(holder_t ~= nil, "struct holder ctype")
  local hsz = ffi.staticsizeof(holder_t)
  assert_eq(hsz, ptr_size, "sizeof(struct holder) == sizeof(pointer)")

  local h = ffi.cdata(holder_t)
  ffi.structnewindex(h, "p", ffi.ptrcast(void_ptr_t, ffi.NULL))
  assert_true(cval(ffi.structindex(h, "p")) == nil, "holder.p NULL")

  -- Pointer to incomplete (opaque handle pattern)
  local inc_ptr_t = ffi.ctype("anon", "struct incomplete *")
  assert_true(inc_ptr_t ~= nil, "struct incomplete * ctype")
  assert_eq(ffi.staticsizeof(inc_ptr_t), ptr_size, "sizeof(struct incomplete *)")
  local ip = ffi.ptrcast(inc_ptr_t, ffi.NULL)
  assert_true(cval(ip) == nil, "NULL incomplete*")

  -- Complete the incomplete type later in the same namespace
  ffi.cdef("anon", [[
    struct incomplete {
      int tag;
      void *payload;
    };
  ]])
  local inc_t = ffi.ctype("anon", "struct incomplete")
  assert_true(inc_t ~= nil, "completed struct incomplete ctype")
  local isz = ffi.staticsizeof(inc_t)
  assert_true(isz >= 4 + ptr_size, "sizeof(completed incomplete) plausible")
  local obj = ffi.cdata(inc_t)
  ffi.structnewindex(obj, "tag", i32(42))
  ffi.structnewindex(obj, "payload", ffi.ptrcast(void_ptr_t, ffi.NULL))
  assert_eq(ffi.structindex(obj, "tag"), 42, "completed incomplete .tag")
  local hp = ffi.addressof(obj)
  ffi.structnewindex(h, "p", hp)
  assert_true(ffi.structindex(h, "p") ~= nil, "holder.p set to completed object")
  print("  [ok] completing previously incomplete struct")

  -- Mutually referential incomplete structs
  do
    ffi.namespace("anon_cycle")
    ffi.cdef("anon_cycle", [[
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
    local a_t = ffi.ctype("anon_cycle", "struct node_a")
    local b_t = ffi.ctype("anon_cycle", "struct node_b")
    local a = ffi.cdata(a_t)
    local b = ffi.cdata(b_t)
    ffi.structnewindex(a, "id", i32(1))
    ffi.structnewindex(b, "id", i32(2))
    ffi.structnewindex(a, "peer", ffi.addressof(b))
    ffi.structnewindex(b, "peer", ffi.addressof(a))
    -- peer is a pointer field; field access requires explicit ffi.ptrderef
    assert_eq(ffi.structindex(ffi.ptrderef(ffi.structindex(a, "peer")), "id"), 2, "node_a.peer.id")
    assert_eq(ffi.structindex(ffi.ptrderef(ffi.structindex(b, "peer")), "id"), 1, "node_b.peer.id")
    assert_eq(ffi.structindex(ffi.ptrderef(ffi.structindex(ffi.ptrderef(ffi.structindex(a, "peer")), "peer")), "id"), 1, "node_a.peer.peer.id cycle")
    print("  [ok] mutually referential incomplete structs")
  end

  -- Anonymous struct member (unnamed nested struct)
  do
    ffi.namespace("anon_member")
    ffi.cdef("anon_member", [[
      struct with_anon {
        int outer;
        struct {
          int x;
          int y;
        };
        int tail;
      };
    ]])
    local t = ffi.ctype("anon_member", "struct with_anon")
    assert_true(t ~= nil, "struct with_anon ctype")
    local s = ffi.cdata(t)
    ffi.structnewindex(s, "outer", i32(1))
    ffi.structnewindex(s, "x", i32(2))
    ffi.structnewindex(s, "y", i32(3))
    ffi.structnewindex(s, "tail", i32(4))
    assert_eq(ffi.structindex(s, "outer"), 1, "anon member outer")
    assert_eq(ffi.structindex(s, "x"), 2, "anon member .x promoted")
    assert_eq(ffi.structindex(s, "y"), 3, "anon member .y promoted")
    assert_eq(ffi.structindex(s, "tail"), 4, "anon member tail")
    assert_true(ffi.staticsizeof(t) >= 16, "sizeof(with_anon) >= 4*int")
    print("  [ok] anonymous struct member field promotion")
  end

  -- Anonymous union member
  do
    ffi.namespace("anon_union")
    ffi.cdef("anon_union", [[
      struct with_anon_union {
        int tag;
        union {
          int i;
          float f;
          void *p;
        };
      };
    ]])
    local t = ffi.ctype("anon_union", "struct with_anon_union")
    local s = ffi.cdata(t)
    ffi.structnewindex(s, "tag", i32(1))
    ffi.structnewindex(s, "i", i32(0x3f800000))
    assert_eq(ffi.structindex(s, "tag"), 1, "anon union .tag")
    assert_eq(ffi.structindex(s, "i"), 0x3f800000, "anon union .i")
    assert_near(ffi.structindex(s, "f"), 1.0, 1e-6, "anon union .f pun")
    print("  [ok] anonymous union member")
  end

  -- Self-referential linked list
  do
    ffi.namespace("anon_list")
    ffi.cdef("anon_list", [[
      struct list_node {
        int value;
        struct list_node *next;
      };
    ]])
    local node_t = ffi.ctype("anon_list", "struct list_node")
    local n1 = ffi.cdata(node_t)
    local n2 = ffi.cdata(node_t)
    local n3 = ffi.cdata(node_t)
    ffi.structnewindex(n1, "value", i32(10))
    ffi.structnewindex(n2, "value", i32(20))
    ffi.structnewindex(n3, "value", i32(30))
    ffi.structnewindex(n1, "next", ffi.addressof(n2))
    ffi.structnewindex(n2, "next", ffi.addressof(n3))
    ffi.structnewindex(n3, "next", ffi.NULL)
    assert_eq(ffi.structindex(n1, "value"), 10, "list n1.value")
    -- next is a pointer field; field access requires explicit ffi.ptrderef
    assert_eq(ffi.structindex(ffi.ptrderef(ffi.structindex(n1, "next")), "value"), 20, "list n1.next.value")
    assert_eq(ffi.structindex(ffi.ptrderef(ffi.structindex(ffi.ptrderef(ffi.structindex(n1, "next")), "next")), "value"), 30, "list n1.next.next.value")
    assert_true(cval(ffi.structindex(ffi.ptrderef(ffi.structindex(ffi.ptrderef(ffi.structindex(n1, "next")), "next")), "next")) == nil, "list tail NULL")
    print("  [ok] self-referential struct list_node *")
  end

  -- Flexible array member (C99 incomplete array at end of struct)
  do
    ffi.namespace("anon_flex")
    ffi.cdef("anon_flex", [[
      struct flex {
        int len;
        int data[];
      };
    ]])
    local flex_t = ffi.ctype("anon_flex", "struct flex")
    assert_true(flex_t ~= nil, "struct flex ctype")
    local fsz = ffi.staticsizeof(flex_t)
    assert_true(fsz >= 4, "sizeof(struct flex) >= 4")
    -- VLS requires nelem for the trailing flexible array (0 = prefix only).
    local fl = ffi.cdata(flex_t, 0)
    ffi.structnewindex(fl, "len", i32(0))
    assert_eq(ffi.structindex(fl, "len"), 0, "flex.len")
    assert_true(ffi.structindex(fl, "data") ~= nil, "flex.data field present")
    assert_eq(#ffi.structindex(fl, "data"), 0, "flex.data length 0")
    print("  [ok] flexible array member")
  end

  -- Nested named struct members (anon-style layout)
  do
    ffi.namespace("anon_wrap")
    ffi.cdef("anon_wrap", [[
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
    local t = ffi.ctype("anon_wrap", "struct timespec_pair")
    local p = ffi.cdata(t)
    ffi.structnewindex(ffi.structindex(p, "a"), "sec", i32(1))
    ffi.structnewindex(ffi.structindex(p, "a"), "nsec", i32(2))
    ffi.structnewindex(ffi.structindex(p, "b"), "sec", i32(3))
    ffi.structnewindex(ffi.structindex(p, "b"), "nsec", i32(4))
    assert_eq(ffi.structindex(ffi.structindex(p, "a"), "sec"), 1, "named nested anon-style .a.sec")
    assert_eq(ffi.structindex(ffi.structindex(p, "b"), "nsec"), 4, "named nested anon-style .b.nsec")
    print("  [ok] nested named struct members (anon-style layout)")
  end

  -- Empty struct (implementation-defined size 0 or 1)
  do
    ffi.namespace("anon_empty")
    ffi.cdef("anon_empty", [[
      struct empty {};
      struct empty_holder {
        struct empty e;
        int after;
      };
    ]])
    local empty_t = ffi.ctype("anon_empty", "empty")  -- tag name; empty aggregate rejects (T){0}
    local esz = ffi.staticsizeof(empty_t)
    assert_true(esz == 0 or esz == 1, "sizeof(empty struct) is 0 or 1")
    local holder_t = ffi.ctype("anon_empty", "struct empty_holder")
    local eh = ffi.cdata(holder_t)
    ffi.structnewindex(eh, "after", i32(99))
    assert_eq(ffi.structindex(eh, "after"), 99, "empty_holder.after")
    print("  [ok] empty struct")
  end

  -- Incomplete enum forward declaration
  do
    ffi.namespace("anon_enum")
    ffi.cdef("anon_enum", [[
      enum opaque_enum;
      struct enum_holder {
        enum opaque_enum *p;
      };
    ]])
    local eh_t = ffi.ctype("anon_enum", "struct enum_holder")
    assert_eq(ffi.staticsizeof(eh_t), ptr_size, "sizeof(enum_holder) with incomplete enum*")
    print("  [ok] incomplete enum pointer")
  end

  -- Array of pointers to incomplete type
  do
    ffi.namespace("anon_arr")
    ffi.cdef("anon_arr", [[
      struct hidden;
      struct hidden_table {
        int count;
        struct hidden **items;
      };
    ]])
    local ht_t = ffi.ctype("anon_arr", "struct hidden_table")
    local ht = ffi.cdata(ht_t)
    ffi.structnewindex(ht, "count", i32(0))
    ffi.structnewindex(ht, "items", ffi.ptrcast(void_ptr2_t, ffi.NULL))
    assert_eq(ffi.structindex(ht, "count"), 0, "hidden_table.count")
    assert_true(cval(ffi.structindex(ht, "items")) == nil, "hidden_table.items NULL")
    print("  [ok] struct with pointer-to-pointer of incomplete type")
  end

  -- libc FILE as a classic incomplete / opaque type
  do
    ffi.namespace("anon_file")
    ffi.cdef("anon_file", [[
      typedef struct _IO_FILE FILE;
      FILE *fopen(const char *path, const char *mode);
      int fclose(FILE *stream);
      int fputc(int c, FILE *stream);
      int fgetc(FILE *stream);
    ]])
    local file_ptr_t = ffi.ctype("anon_file", "FILE *")
    assert_true(file_ptr_t ~= nil, "FILE * ctype")
    assert_eq(ffi.staticsizeof(file_ptr_t), ptr_size, "sizeof(FILE *)")
    local fp = ffi.ptrcast(file_ptr_t, ffi.NULL)
    assert_true(cval(fp) == nil, "NULL FILE *")
    print("  [ok] libc FILE as opaque incomplete pointer type")
  end

  print("[ok] anonymous / incomplete struct handling (edge cases)")

  ffi.namespace("anon_deep")
  ffi.cdef("anon_deep", [[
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
  local was_t = ffi.ctype("anon_deep", "struct with_anon_struct")
  local was = ffi.cdata(was_t)
  ffi.structnewindex(was, "id", i32(1))
  ffi.structnewindex(was, "x", i32(10))
  ffi.structnewindex(was, "y", i32(20))
  ffi.structnewindex(was, "tail", i32(99))
  assert_eq(ffi.structindex(was, "id"), 1, "anon struct promoted .id")
  assert_eq(ffi.structindex(was, "x"), 10, "anon struct promoted .x")
  assert_eq(ffi.structindex(was, "y"), 20, "anon struct promoted .y")
  assert_eq(ffi.structindex(was, "tail"), 99, "anon struct promoted .tail")
  -- sizeof: 4 + 8 + 4 = 16
  assert_eq(ffi.staticsizeof(was_t), 16, "sizeof(with_anon_struct) == 16")

  -- Transparent union
  local wau_t = ffi.ctype("anon_deep", "struct with_anon_union")
  local wau = ffi.cdata(wau_t)
  ffi.structnewindex(wau, "tag", i32(7))
  ffi.structnewindex(wau, "as_int", i32(0x01020304))
  assert_eq(ffi.structindex(wau, "tag"), 7, "anon union .tag")
  assert_eq(ffi.structindex(wau, "as_int"), 0x01020304, "anon union .as_int")
  -- overlapping anonymous short pair (little-endian)
  assert_eq(ffi.structindex(wau, "lo"), 0x0304, "anon union nested .lo")
  assert_eq(ffi.structindex(wau, "hi"), 0x0102, "anon union nested .hi")
  ffi.structnewindex(wau, "as_ptr", ffi.NULL)
  assert_true(cval(ffi.structindex(wau, "as_ptr")) == nil, "anon union .as_ptr = NULL")

  -- Nested anonymous struct containing anonymous union
  local na_t = ffi.ctype("anon_deep", "struct nested_anon")
  local na = ffi.cdata(na_t)
  ffi.structnewindex(na, "i", i32(42))
  assert_eq(ffi.structindex(na, "i"), 42, "nested anon .i")
  ffi.structnewindex(na, "extra", i32(100))
  assert_eq(ffi.structindex(na, "extra"), 100, "nested anon .extra")
  -- reinterpret as float through the anonymous union
  ffi.structnewindex(na, "f", f32(1.5))
  assert_near(ffi.structindex(na, "f"), 1.5, 1e-6, "nested anon .f")

  -- Anonymous struct inside a named union (byte view of int)
  local ou_t = ffi.ctype("anon_deep", "union outer_union")
  local ou = ffi.cdata(ou_t)
  ffi.unionnewindex(ou, "whole", i32(0x04030201))
  assert_eq(ffi.unionindex(ou, "b0"), 0x01, "outer_union.b0")
  assert_eq(ffi.unionindex(ou, "b1"), 0x02, "outer_union.b1")
  assert_eq(ffi.unionindex(ou, "b2"), 0x03, "outer_union.b2")
  assert_eq(ffi.unionindex(ou, "b3"), 0x04, "outer_union.b3")
  -- mutate a byte and observe the whole
  ffi.unionnewindex(ou, "b0", i32(0xFF))
  assert_eq(ffi.unionindex(ou, "whole"), 0x040302FF, "outer_union.whole after b0 write")

  -- Flexible + anonymous header
  local fa_t = ffi.ctype("anon_deep", "struct flex_anon")
  assert_eq(ffi.staticsizeof(fa_t), 8, "sizeof(flex_anon) fixed == 8")
  local fa = vls_new("anon_deep", "struct flex_anon", 3, 4)
  ffi.structnewindex(fa, "kind", i32(2))
  ffi.structnewindex(fa, "count", i32(3))
  ffi.arrnewindex(ffi.structindex(fa, "payload"), 0, i32(100))
  ffi.arrnewindex(ffi.structindex(fa, "payload"), 1, i32(200))
  ffi.arrnewindex(ffi.structindex(fa, "payload"), 2, i32(300))
  assert_eq(ffi.structindex(fa, "kind"), 2, "flex_anon.kind (anon promoted)")
  assert_eq(ffi.structindex(fa, "count"), 3, "flex_anon.count (anon promoted)")
  assert_eq(ffi.arrindex(ffi.structindex(fa, "payload"), 2), 300, "flex_anon.payload[2]")

  print("  [ok] deep anonymous struct/union field promotion")
end
