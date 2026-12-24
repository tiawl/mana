--[[
  lj.lua  -  LuaJIT-style FFI compatibility layer for mana

  This module re-implements the high-value subset of the LuaJIT FFI API
  on top of mana's explicit, low-level FFI.

  Usage (inside a mana configuration):

      local ffi = require("lj")          -- or dofile("lj.lua")
      ffi.cdef "int abs(int);"
      local p = ffi.new("int[10]")
      ...

  The original mana `mana.ffi` table is preserved as `ffi._mana` (and is
  also available as the global `mana.ffi` if you need the raw API).

  Design notes:
  * Namespaces: mana requires an explicit namespace string for cdef/ctype/load.
    This layer maintains a default namespace ("__lj") and routes most calls
    through it.  You can still call the underlying mana functions via
    ffi._mana if you need multiple namespaces.
  * CType interning is handled by mana itself (namespace defs map after the
    first successful resolve).  This layer does not keep a parallel string
    cache for parsed ctypes; repeated ffi.new / ffi.typeof / ffi.cast string
    forms rely on mana's cache.

  -----------------------------------------------------------------------------
  Limitations
  -----------------------------------------------------------------------------
  Some implemented features, their limitations and missing LuaJIT features you
  should notice before using this compatibility layer

  * cdata == nil for NULL pointers
    - Possible today:
      - LuaJIT treats a NULL cdata pointer as equal to nil. Stock Lua userdata
        cannot make `cdata == nil` evaluate to true. The layer provides
        lj.isnull and special-cases one side being nil inside
        __eq, but the natural LuaJIT idiom does not work.
    - Impossible:
      - It is a fundamental limitation of the stock Lua VM's userdata model
        versus LuaJIT's custom cdata type that participates in the VM's
        equality rules. mana cannot compensate without becoming a Lua fork.

  * The layer overwrites _G.tonumber so that scalar cdata
    (int/float/enum/bool) can be converted the way LuaJIT does.
    - This is a process-wide side effect.  Code that relies on the original
      tonumber behaviour (or that loads multiple FFI compatibility layers)
      can observe the change.

  * Metatype application model
    - The sugar path is a catch-all metakind predicate (applied to every
      cdata) rather than per-ctype operator tables.  Predicate order and
      composition with user metatypes may differ from LuaJIT.
    - The compatibility table itself does not fall through via __index to
      the original mana table; only the explicitly wrapped APIs plus
      ffi._mana are available.

  * ffi.typeof on a string returns a thin Lua table proxy, not a real ctype
    - Because mana CType objects cannot be mutated to make them callable,
      lj.typeof("...") returns a proxy table { _ctype = real } with __call.
    - Proxies are cached by the underlying mana CType, and the proxy
      metatable defines __eq on _ctype, so
        ffi.typeof("int") == ffi.typeof("int")
      is true (matching LuaJIT for practical purposes).
    - Remaining differences versus LuaJIT (where typeof yields a special
      ctype that is a kind of cdata):
      - type(ffi.typeof("int")) == "table"
      - Proxies cannot be passed to pure-mana APIs that expect a real
        CType without unwrapping.
      - Layer helpers (istype, sizeof, ...) unwrap the proxy; anything that
        bypasses the layer sees a plain table.
      - As table keys, Lua still hashes by object identity; the cached
        proxy makes repeated typeof results work as keys, but equality
        alone does not make two different proxy objects share a slot.

  * clib objects and ffi.C are ordinary tables with metatables
    - ffi.load returns a plain table + __index/__tostring; ffi.C is a proxy
      table.  They are not the special clib userdata objects of LuaJIT
      (different type(), identity, equality, and introspection behaviour).

  * String -> const char* / pointer conversions retain temporary buffers
    - When a Lua string is converted to a pointer, a temporary char[N] is
      allocated and stored in a process-global keep-alive table so the
      pointer remains valid.  This is a permanent retain (unbounded growth
      under repeated conversions).  LuaJIT does not keep such temporaries
      this way.

  * Array decay (array cdata automatically becomes a pointer in most
    call / assignment contexts):
    - Applied on layer-controlled paths: lj.call (all args, and again for
      pointer-typed fixed parameters), to_cdata / cdata_store when the
      destination is a pointer, prepare_store_value / box_for_store on
      __newindex field and element writes, and the optional metakind
      __call route into lj.call.
    - Multidimensional arrays decay one rank at a time (C rule).
    - Remaining gaps: any path that still invokes mana.call / mana write
      APIs directly, bypassing the layer, does not decay.

  * Default C argument promotions for vararg functions:
    - Applied by lj.call (and the metakind __call shim) on the variadic
      tail; also available via lj.vararg_promote.
    - Remaining gaps: if mana's native CData __call takes precedence over
      the metakind __call, promotions and plain-Lua boxing require an
      explicit lj.call (or prior lj.vararg_promote / to_cdata).

  * Implicit conversions on layer-controlled paths
    - lj.call boxes plain Lua numbers / strings / bools into the declared
      parameter type (or a default int/double box), and converts already-
      boxed cdata into the parameter type when not assignment-compatible.
    - __newindex / cdata_store / box_for_store likewise box and convert
      into the destination field / element type, including array->pointer
      decay.
    - Remaining gaps: raw mana.call and mana.* write helpers still reject
      plain Lua scalars; mixing layer calls with raw mana calls sees
      different acceptance rules.

  * Pointer arithmetic (__add / __sub) and pointer comparisons:
    - Remaining gaps: Exotic incomplete types that mana still cannot describe
      at all (parser / type-system limits) remain out of reach; for every type
      mana can represent, typeinfo exposes element_size and
      is_incomplete / is_void_element reliably.

  * 64-bit integer / mixed-signedness arithmetic edge cases
    - Arithmetic and conversion go through pure-Lua paths plus mana's
      int64*/uint64* helpers (or double intermediates in places).  Full-range
      behaviour is attempted, but exact two's-complement mixed-signedness
      results, overflow wrapping, and promotion order can still differ from
      LuaJIT's VM-level rules on some inputs (especially values near 2^63 or
      outside the exact integer range of double).

  * tostring / printing of cdata
    - Delegated to mana's CData.__tostring . The layer does not install its
      own __tostring (so it does not override mana).

  * ffi.istype
    - After proxy/string resolution it first tests CType identity, then a
      structural compatibility check (kind, size, int_kind/float_kind,
      recursive element types for pointers/arrays/vectors, field names and
      types for struct/union, enum<->int of equal size).
    - Remaining gaps: two independently compiled struct types with the same
      layout but different parser nodes may still diverge when typeinfo is
      incomplete; full C assignment-compatibility (e.g. void* vs T*) is not
      mirrored in every case.

  * VLA/VLS sugar and parameterized types
    - "[?]" is rewritten to mana's incomplete "[]"; "$" placeholders are
      expanded in pure Lua.  Edge cases around multi-dimensional VLAs,
      flexible-array members, or malformed "$" counts produce layer-specific
      errors rather than LuaJIT's exact diagnostics.

  * Bitfield read/write
    - Possible today:
      - mana.offset_of can return bit position / size (when implemented);
        pure-Lua getters/setters can mask and shift.
    - Impossible / missing mana features:
      - Native packed bitfield layout matching every compiler; mana may
        not yet expose the full bit-field descriptor for every target.

  * Variadic callbacks
    - Variadic callback signatures ("...") remain rejected by mana.

  * Callback lifetime
    - Possible today:
      - lj.callback already wraps mana.callback for non-variadic function
        types.
      - Users can keep an explicit reference to the callback cdata to
        prevent collection.
      - lj.gc / mana.gc associates a finalizer with a cdata (invoked from
        the CData metatable __gc).  Lua finalizers are auto-wrapped via
        lj.callback; mana.gc itself only accepts C function CData.
    - Remaining gaps:
      - Automatic lifetime coupling that keeps a callback's upvalues (or
        other referents) alive without an explicit reference still requires
        deep GC integration (see below).

  * ffi.abi / ffi.os / ffi.arch and related introspection
    - Remaining gaps:
      - Exact string values and bit-flag coverage may still diverge from
        LuaJIT on some platforms (especially Windows / non-x86).
      - The implementation simply forwards mana's values with no further
        normalization.

  * Complex-number
    - Possible only when mana's parser and type system accept _Complex.

  * ffi.C exact semantics / automatic global-symbol binding
    - Still unimplemented: Windows fixed module set (kernel32, user32,
      gdi32, CRT, ...).
    - On POSIX the search order is process-default + libraries loaded with
      the global flag; that is the only implemented path.

  * Deep GC integration / cdata tracing
    - Available today: ffi.gc(cdata, finalizer) via mana.gc / mana.clear_gc
      (finalizer association invoked from the CData __gc metamethod).
      Lua functions are converted to C function-pointer CData via
      ffi.callback before being handed to mana.gc.
    - Missing mana feature: the ability for the Lua GC to see inside
      cdata objects and keep referents alive (e.g. a callback's upvalues,
      or a struct that embeds a pointer to another managed object).
      LuaJIT implements that tracing in the VM; mana, being an ordinary
      C/Zig extension, cannot.

  * JIT specialisation of FFI calls and cdata operations
    - Missing by design: mana is not a LuaJIT fork.  All performance
      characteristics of the original LuaJIT FFI (trace recording of
      ctype layout, allocation sinking, etc.) are unavailable.  A
      compatibility layer can only ever provide source-level
      compatibility, never the same speed.

  * The compatibility sugar itself is interpreted metamethods and is
    consequently slower than LuaJIT's specialised JIT.
    - Proxy tables, keep-alive tables and pure-Lua metamethods also produce
      different allocation profiles, GC pressure and observability (e.g. via
      debug libraries) than LuaJIT's specialised cdata.

  * Exact errno preservation across internal VM activity
    - mana snapshots errno after every managed foreign call and re-publishes
      it across its own host allocations / post-call cleanup / callback
      entry-exit.  Prefer mana.ffi.errno() (or lj.errno) for observation.
    - The Lua VM frealloc path is intentionally *not* wrapped (too hot);
      pure Lua activity between mana calls can still overwrite libc errno.
      That gap is inherent to not being a Lua fork.

  * Transparent reference-type semantics (C++-style int &)
    - permanently out of scope: Aro does not parse C++. LuaJIT supports them;
      mana can't.

  * Full set of GCC/MSVC attributes
    - Anything Aro still cannot lower cannot be declared and therefore
      cannot be used from the compatibility layer.

  * Lightuserdata interop
    - No special conversion from lightuserdata to void* (or similar) that
      some LuaJIT environments provide.

  * Error messages and exact failure modes
    - Many paths raise layer-specific strings ("unknown type", "VLA requires
      element count...", "attempt to subtract incompatible pointers", etc.)
      rather than LuaJIT's messages.

  * Windows calling-convention / stdcall auto-detection
    - Only the fixed module set for ffi.C is mentioned.  Automatic
      detection of stdcall (and related Windows ABI details that
      LuaJIT handles) is not listed.
    - Missing mana features to close the gap:
      - Platform-specific calling-convention attributes and automatic
        detection of stdcall / winapi functions on Windows.
      - Correct marshalling of the Windows x86 stdcall stack cleanup
        and related ABI details.
    - Missing implementation / changes in the compatibility layer:
      - Once mana exposes the necessary ABI information, teach the
        cdef / load / call paths to honour stdcall and the other
        Windows conventions without requiring the user to annotate
        every declaration.
    - Dependency note: this depends on both the host platform and on
      mana's ability to query or encode calling conventions.  libffi
      itself supports multiple ABIs; the missing piece is mana's
      (and Aro's) exposure of Windows-specific attributes and the
      automatic detection logic LuaJIT performs.

  * Vector / SIMD completeness
    - The code contains vector arithmetic helpers, but remaining gaps in
      mana's vector type support, layout, or element-wise operations
      relative to LuaJIT may still exist.
    - Missing mana features to close the gap:
      - Full parsing and layout of GCC/Clang vector_size /
        ext_vector_type attributes.
      - Native element-wise arithmetic, comparisons and shuffles that
        match the semantics LuaJIT exposes for vector cdata.
      - Consistent typeinfo for vector length, element type and
        alignment.
    - Missing implementation / changes in the compatibility layer:
      - Extend the vector_arith path and the metamethods once mana
        guarantees complete vector support.
      - Add tests that exercise the same vector operations LuaJIT
        accepts.
    - Dependency note: vector support is limited by what Aro can
      parse and what mana's type system and libffi-based call path
      can represent. It requires coordinated work in the parser, type system
      and the compatibility layer.

  * Default namespace hard-wiring
    - Everything is routed through the fixed namespace "__lj".  Multi-
      namespace use requires dropping to ffi._mana.
]]

local mana = mana and mana.ffi  -- capture the original mana FFI
assert(mana and mana.ctype and mana.cdata, "mana FFI not found (expected mana.ffi)")

local lj = {}
lj._mana = mana

-- Preserve mana's userdata metatable anchors on the compatibility table.
-- mana identifies CType / CData / CNamespace / Index userdata by comparing
-- their metatable to mana.ffi.CType etc. (see userdataMetatableIs in
-- ffi.zig).  When run_under_lj (or a user) replaces a local `ffi` binding with
-- this lj table, those lookups must still resolve to the original mana
-- metatables or every mana.static_type_info / is_ctype / is_cdata / call path fails
-- with FfiTypeinfoBadArg on otherwise valid CType userdata.
for _, key in ipairs({ "CType", "CData", "CNamespace", "Index" }) do
  lj[key] = mana[key]
end

-- Expose OS / arch introspection the same way LuaJIT does (ffi.os / ffi.arch).
-- Values come from mana (set from builtin.os.tag and builtin.cpu.arch).
-- Exact spellings may still differ from LuaJIT on some platforms; see Limitations.
lj.os = mana.os
lj.arch = mana.arch

local DEFAULT_NS = "__lj"


-- POSIX ffi.C support state
--
-- Libraries loaded via lj.load(name, true).  Searched in order after the
-- process-default handle when resolving ffi.C.<symbol>.  Entries are
-- namespace names (mana side); the corresponding clib proxies are kept
-- alive in global_clibs so their DynLib handles are not collected.
local global_libs = {}
local global_clibs = {}   -- strong refs: ns -> clib proxy

-- Positive cache for ffi.C lookups (name -> cdata).  Bindings are permanent
-- once established, matching LuaJIT.
local C_cache = {}

-- Ensure the default namespace exists and is bound to the process default
-- symbol namespace (dlopen(NULL) / RTLD_DEFAULT equivalent on POSIX).
-- mana.bind(ns) maps to std.c.dlopen(null, LAZY) on the Zig side.
do
  mana.namespace(DEFAULT_NS)
  -- Load process-default symbols into DEFAULT_NS.  Ignore failures so the
  -- rest of the layer still works if the host forbids dlopen(NULL).
  mana.bind(DEFAULT_NS)
  -- Portable address-sized integers for pointer <-> integer conversions
  -- (int_from_ptr / ptr_from_int / pointer indexing).  Ignore failures if the
  -- host already defines them or rejects the typedef.
  mana.cdef(DEFAULT_NS, [[
    typedef unsigned long uintptr_t;
    typedef long intptr_t;
    typedef unsigned long size_t;
  ]])
  -- LuaJIT accepts bare "bool" as a synonym for C99 _Bool / stdbool.h.
  -- mana's Aro frontend does not predefine it; install the alias so
  -- ffi.new("bool", ...), ffi.new("bool[N]", ...) and casts match LuaJIT.
  mana.cdef(DEFAULT_NS, [[
    typedef _Bool bool;
  ]])
end

local uintptr_ct_cache
local function get_uintptr_ct()
  if uintptr_ct_cache then return uintptr_ct_cache end
  for _, name in ipairs{ "uintptr_t", "size_t", "unsigned long", "uint64_t" } do
    local ok, t = pcall(mana.ctype, DEFAULT_NS, name)
    if ok and t then
      uintptr_ct_cache = t
      return t
    end
  end
  error("cannot resolve uintptr_t for pointer arithmetic", 2)
end

local function is_cdata(x)
  return mana.is_cdata(x)
end

local function is_ctype(x)
  return mana.is_ctype(x)
end

-- Compatibility replacement for the former unwrap API.
-- Dispatches to the specific conversion helpers:
--   number_from_int / number_from_float / bool_from_int / nil_from_nullptr
-- Enum cdata is converted via int_from_enum then number_from_int.
local function unwrap(cd)
  local ct = mana.type_of(cd)
  local info = nil
  if ct then
    local ok_i, ti = pcall(mana.runtime_type_info, ct)
    if ok_i then info = ti end
    if not info then
      local ok_s, ti2 = pcall(mana.static_type_info, ct)
      if ok_s then info = ti2 end
    end
  end
  local kind = info and info.kind
  if kind == "int" then
    return mana.number_from_int(cd)
  elseif kind == "bool" then
    return mana.bool_from_int(cd)
  elseif kind == "float" then
    return mana.number_from_float(cd)
  elseif kind == "enum" then
    local int_cd = mana.int_from_enum(cd)
    return mana.number_from_int(int_cd)
  elseif kind == "pointer" or kind == "null" then
    return mana.nil_from_nullptr(cd)
  end
  -- Sparse typeinfo: try converters in turn (preserves old call-site behaviour).
  local ok, v = pcall(mana.number_from_int, cd)
  if ok then return v end
  ok, v = pcall(mana.number_from_float, cd)
  if ok then return v end
  ok, v = pcall(mana.bool_from_int, cd)
  if ok then return v end
  ok, v = pcall(mana.nil_from_nullptr, cd)
  if ok then return v end
  error("cannot unwrap cdata of kind " .. tostring(kind), 2)
end

-- LuaJIT VLA/VLS sugar "[?]" -> mana incomplete array "[]".
-- Applies to top-level types ("int[?]"), multi-dim outer VLAs ("int[?][10]"),
-- and flexible members ("int data[?]", "int data[?][4]").
local function normalize_vla_syntax(s)
  return (s:gsub("%[%s*%?%s*%]", "[]"))
end

-- Expand LuaJIT-style "$" placeholders in a cdecl (numbers / identifiers).
-- Used by typeof/cdef for complete multi-dim types: "uint8_t[$][$]", w, h.
local function expand_parameterized(s, args)
  local i = 0
  local out, n = s:gsub("%$", function()
    i = i + 1
    local a = args[i]
    if a == nil then
      error("ffi: missing argument for $ placeholder", 3)
    end
    if type(a) == "number" then
      if a ~= a or a == math.huge or a == -math.huge then
        error("ffi: $ placeholder expects a finite number", 3)
      end
      return string.format("%d", math.floor(a))
    elseif type(a) == "string" then
      return a
    else
      error("ffi: $ placeholder expects a number or string", 3)
    end
  end)
  if i < #args then
    -- Extra args are ignored (LuaJIT replaces only as many $ as present).
  end
  return out
end

-- True when ctype is an incomplete array (VLA) type.
local function ctype_is_vla(ctype)
  if ctype == nil then return false end
  local info = mana.static_type_info(ctype)
  if type(info) ~= "table" then return false end
  if info.kind ~= "array" then return false end
  if info.is_incomplete then return true end
  return (info.length == nil or info.length == 0)
end

-- True when ctype is a VLS (struct with trailing flexible array).
local function ctype_is_vls(ctype)
  if ctype == nil then return false end
  local info = mana.static_type_info(ctype)
  if type(info) ~= "table" then return false end
  return info.kind == "struct" and info.has_flexible_array == true
end

-- Resolve a ct argument (string / ctype / cdata) to a mana CType.
-- Strings are looked up in the default namespace via mana.ctype, which
-- interns successful resolves in the namespace defs map (so repeated string
-- forms do not re-run the C frontend).  LuaJIT VLA/VLS sugar "[?]" is
-- normalized to mana "[]".
local function resolve_ctype(ct)
  -- Thin ctor proxy from lj.typeof(string)
  if type(ct) == "table" and ct._ctype then
    return ct._ctype
  end
  if type(ct) == "string" then
    local key = normalize_vla_syntax(ct)
    -- LuaJIT spells C99 _Bool as "bool".  Prefer our typedef; if the
    -- host rejected it, rewrite bare "bool" tokens to "_Bool".
    local ok, t = pcall(mana.ctype, DEFAULT_NS, key)
    if not ok or t == nil then
      local alt = key
      -- whole-word bool -> _Bool (bool, bool *, bool[2], const bool, ...)
      alt = alt:gsub("(%A)bool(%A)", "%1_Bool%2")
      alt = alt:gsub("^bool(%A)", "_Bool%1")
      alt = alt:gsub("(%A)bool$", "%1_Bool")
      if alt == key and key == "bool" then alt = "_Bool" end
      if alt ~= key then
        ok, t = pcall(mana.ctype, DEFAULT_NS, alt)
      end
    end
    if not ok or t == nil then
      error("unknown type: " .. tostring(ct), 2)
    end
    return t
  elseif is_ctype(ct) then
    return ct
  elseif is_cdata(ct) then
    return mana.type_of(ct)
  else
    error("bad ctype argument (expected string, ctype or cdata)", 2)
  end
end

-- Silent conversion matrices (LuaJIT FFI Semantics)
--
-- Pure-Lua reimplementation of the conversion rules from
-- https://luajit.org/ext_ffi_semantics.html so that lj.new / lj.cast /
-- argument marshalling / __newindex accept the same Lua values as LuaJIT.
--
-- Directions implemented:
--   * Lua value  -> C type   (writes, initialisers, casts, call args)
--   * C type     -> C type   (via mana int_cast/float_cast/ptr_cast when present)
--
-- Special cases:
--   * 64-bit integers: avoid double intermediates where possible
--   * enum string constants: look up names in typeinfo.fields
--   * nil -> NULL for pointers; zero-init for scalars
--   * string -> char/byte arrays (copy + NUL) and const char*
--   * table initialisers for arrays / structs / unions (incl. nested)
--   * boolean -> 0/1 for integer and bool destinations

local function ctype_info(ct)
  if ct == nil then return nil end
  local info = mana.static_type_info(ct)
  if type(info) == "table" then return info end
  return nil
end

local function info_kind(info)
  return info and info.kind or nil
end

local function is_pointer_info(info)
  local k = info_kind(info)
  return k == "pointer" or k == "function" -- function types decay to pointers in some contexts
end

local function is_integer_info(info)
  local k = info_kind(info)
  return k == "int" or k == "enum" or k == "bool"
end

local function is_float_info(info)
  return info_kind(info) == "float"
end


-- Box a Lua number/boolean into integer, enum, or bool CData.
-- Enums must use enum_from_int (int_cast rejects enum ctypes).
-- enum_from_int requires scalar int/bool CData (not a bare Lua number); box via
-- int_cast on "int" first.
-- Bool is written as a 0/1 byte via int_cast on a 1-byte int when possible,
-- falling back to a zeroed bool cdata + ptr_new_deref of an integer byte.
local function box_int_like(ct, info, n)
  if type(n) == "boolean" then
    n = n and 1 or 0
  end
  if info and info.kind == "enum" then
    local int_ct = resolve_ctype("int")
    local ok_i, ival = pcall(mana.int_cast, int_ct, n)
    if ok_i and ival ~= nil then
      local ok, res = pcall(mana.enum_from_int, ct, ival)
      if ok and res ~= nil then return res end
    end
  end
  if info and info.kind == "bool" then
    -- Prefer constructing via a 1-byte integer then bit_cast, so we never
    -- depend on lua_toboolean (which treats numeric 0 as true).
    local byte_ct = nil
    local ok_ct, ct_u8 = pcall(resolve_ctype, "unsigned char")
    if ok_ct then byte_ct = ct_u8 end
    if byte_ct == nil then
      local ok2, ct2 = pcall(resolve_ctype, "uint8_t")
      if ok2 then byte_ct = ct2 end
    end
    if byte_ct then
      local ok_b, byte = pcall(mana.int_cast, byte_ct, n ~= 0 and 1 or 0)
      if ok_b and byte ~= nil then
        local ok_c, casted = pcall(mana.bit_cast, ct, byte)
        if ok_c and casted ~= nil then return casted end
      end
    end
    -- Fallback: allocate and store through ptr_new_deref of a 1-byte integer cdata
    local cd = mana.cdata(ct)
    if byte_ct then
      local ok_b, byte = pcall(mana.int_cast, byte_ct, n ~= 0 and 1 or 0)
      if ok_b and byte ~= nil then
        pcall(mana.ptr_new_deref, mana.address_of(cd), byte)
      end
    end
    return cd
  end
  local ok, res = pcall(mana.int_cast, ct, n)
  if ok and res ~= nil then return res end
  return nil
end


local function is_array_info(info)
  return info_kind(info) == "array"
end

local function is_struct_info(info)
  return info_kind(info) == "struct"
end

local function is_union_info(info)
  return info_kind(info) == "union"
end

local function is_aggregate_info(info)
  local k = info_kind(info)
  return k == "array" or k == "struct" or k == "union"
end

-- Byte-oriented array element? (char / signed char / unsigned char / int8 / uint8)
local function is_byte_element_info(info)
  if not info then return false end
  if info.kind == "int" then
    local ik = info.int_kind
    if ik == "char" or ik == "signed char" or ik == "unsigned char" then
      return true
    end
    -- fixed-width 8-bit
    if info.size == 1 then return true end
  end
  return false
end

local function array_element_ctype(info)
  if info and info.element then return info.element end
  return nil
end

-- Enum constant lookup: typeinfo.fields[i] = { name=string, value=number? } or similar.
local function enum_value_from_string(info, name)
  if type(info) ~= "table" or type(name) ~= "string" then return nil end
  -- mana.static_type_info exposes enum constants as `enumerators` (not `fields`).
  -- Each entry is { name = string, value = integer }.
  local lists = { info.enumerators, info.fields, info.constants }
  for _, fields in ipairs(lists) do
    if type(fields) == "table" then
      for i = 1, #fields do
        local f = fields[i]
        if type(f) == "table" and f.name == name then
          if f.value ~= nil then return f.value end
          if f.val ~= nil then return f.val end
        end
      end
      -- map-style fields[name] = value | { value = ... }
      local v = fields[name]
      if type(v) == "number" then return v end
      if type(v) == "table" and (v.value ~= nil or v.val ~= nil) then
        return v.value or v.val
      end
    end
  end
  return nil
end

-- True when value is a NULL pointer cdata (or already Lua nil).
-- Stock Lua cannot make userdata == nil via __eq (different types skip
-- metamethods); LuaJIT special-cases this in the VM.  Callers that need
-- NULL testing should use lj.isnull / ffi.isnull.
local function is_null_pointer(val)
  if val == nil then return true end
  if not is_cdata(val) then return false end
  -- unwrap(NULL pointer) pushes Lua nil.
  local ok, u = pcall(unwrap, val)
  if ok and u == nil then
    local ct = mana.type_of(val)
    local info = ct and ctype_info(ct)
    if info and (info.kind == "pointer" or info.kind == "null") then
      return true
    end
    -- type_of failed: fall through to int_from_ptr
  end
  local ok, addr = pcall(function()
    return unwrap(mana.int_from_ptr(get_uintptr_ct(), val))
  end)
  if ok and (addr == 0 or addr == nil) then return true end
  return false
end

-- Convert a Lua number to an unsigned bit-pattern in [0, 2^bits) for mixed-signedness.
local function as_unsigned_bits(n, bits)
  if type(n) ~= "number" then return n end
  n = math.floor(n)
  -- 2^64 is not exact in IEEE double, so modulus arithmetic for a full
  -- 64-bit unsigned range is unreliable.  For 64-bit destinations, pass
  -- negative values through unchanged so mana.int_cast can apply the same
  -- mixed-signedness two's-complement rule LuaJIT uses (e.g. uint64(-1)
  -- -> all bits one).  Non-negative values that already fit in the exact
  -- integer range of double are returned as-is.
  if bits >= 64 then
    if n >= 0 then return n end
    return n  -- negative: preserve for int_cast mixed-signedness
  end
  local mod = 2 ^ bits  -- exact for bits <= 53
  if n >= 0 and n < mod then return n end
  n = n % mod
  if n < 0 then n = n + mod end
  return n
end

local function as_signed_bits(n, bits)
  if type(n) ~= "number" then return n end
  local mod = 2 ^ bits
  local half = 2 ^ (bits - 1)
  n = math.floor(n) % mod
  if n < 0 then n = n + mod end
  if n >= half then n = n - mod end
  return n
end

-- Normalise a Lua value destined for an integer/bool/enum C type.
local function normalize_scalar_integer(val, info)
  local t = type(val)
  if t == "boolean" then
    return val and 1 or 0
  end
  if t == "string" and info_kind(info) == "enum" then
    local ev = enum_value_from_string(info, val)
    if ev == nil then
      error("invalid enum constant: " .. tostring(val), 3)
    end
    return ev
  end
  if t == "number" then
    local bits = (info and info.size and info.size * 8) or 32
    if bits > 64 then bits = 64 end
    if bits <= 0 then bits = 32 end
    local signed = true
    if info then
      if info.kind == "bool" then
        return (val == 0 or val ~= val) and 0 or 1  -- NaN -> 1 like C
      end
      if info.kind == "int" and info.is_unsigned then
        signed = false
      elseif info.kind == "int" and info.int_kind then
        local ik = info.int_kind
        if ik:find("unsigned", 1, true) or ik:find("^u", 1) then
          signed = false
        end
        -- uint64_t / uint32_t style fixed-width names
        if ik:find("uint", 1, true) then signed = false end
      end
      -- Heuristic: uint* / unsigned* names on the typeinfo
      if info.name then
        local nm = tostring(info.name)
        if nm:find("^u") or nm:find("unsigned", 1, true) then signed = false end
      end
    end
    if not signed then
      return as_unsigned_bits(val, bits)
    end
    -- signed: keep value; mana/int_cast will truncate
    return val
  end
  if is_cdata(val) then
    local ok, u = pcall(unwrap, val)
    if ok and type(u) == "number" then return u end
    if ok and type(u) == "boolean" then return u and 1 or 0 end
  end
  return val
end

-- Build a 1-based Lua table of bytes from a string for char/byte array init.
local function string_to_byte_table(s, arr_len)
  local n = #s
  local out = {}
  local copy = n
  if arr_len and arr_len > 0 then
    -- Copy min(n, arr_len); add NUL if room (LuaJIT copies string + NUL when capacity allows)
    copy = math.min(n, arr_len)
    for i = 1, copy do
      out[i] = string.byte(s, i)
    end
    if copy < arr_len then
      out[copy + 1] = 0  -- explicit NUL when there is room
      for i = copy + 2, arr_len do
        out[i] = 0
      end
    end
  else
    for i = 1, n do
      out[i] = string.byte(s, i)
    end
    out[n + 1] = 0
  end
  return out
end

-- Detect whether a table is zero-based (index [0] present and non-nil).
local function table_is_zero_based(t)
  return t[0] ~= nil
end

-- Forward declaration for mutual recursion
local convert_init_value
local convert_table_initializer

-- Convert one Lua value for use as an initialiser / store / cast source
-- for destination ctype (or its typeinfo). Returns a Lua value or cdata that
-- to_cdata / cdata_store will box further.
-- Note: mana.call and *newindex / ptr_new_deref accept only CData; callers must
-- box via to_cdata / int_cast / float_cast / *fromtable before those APIs.
convert_init_value = function(ctype, val, flags)
  flags = flags or {}
  local info = ctype_info(ctype)
  local t = type(val)

  -- nil: zero-init / NULL - caller allocates empty cdata
  if val == nil then
    return nil
  end

  -- Already cdata: pass through (mana handles compatible conversions)
  if is_cdata(val) then
    return val
  end

  -- boolean
  if t == "boolean" then
    -- C bool / _Bool: keep as Lua boolean (mana set uses lua_toboolean).
    if info_kind(info) == "bool" then
      return val
    end
    if is_integer_info(info) or is_float_info(info) or info_kind(info) == nil then
      return val and 1 or 0
    end
    return val and 1 or 0
  end

  -- number
  if t == "number" then
    if info_kind(info) == "bool" then
      return val ~= 0
    end
    if is_integer_info(info) then
      return normalize_scalar_integer(val, info)
    end
    return val
  end

  -- string
  if t == "string" then
    -- enum constant name
    if info_kind(info) == "enum" then
      local ev = enum_value_from_string(info, val)
      if ev == nil then
        error("invalid enum constant: '" .. val .. "'", 3)
      end
      return ev
    end
    -- byte/char array: expand to byte table
    if is_array_info(info) then
      local elem = array_element_ctype(info)
      local einfo = ctype_info(elem) or { kind = "int", size = 1, int_kind = "char" }
      if is_byte_element_info(einfo) or (einfo and einfo.size == 1) then
        local len = info.length
        if not len or len == 0 then len = #val + 1 end
        return string_to_byte_table(val, len)
      end
    end
    -- pointer to char / void: keep the Lua string so to_cdata can box it
    -- (mana.string_from_ptr / pointer cdata); mana.call and ptr_new_deref need CData.
    if is_pointer_info(info) then
      return val
    end
    -- fallback: try as-is
    return val
  end

  -- table initialiser
  if t == "table" then
    if is_aggregate_info(info) or info_kind(info) == nil then
      return convert_table_initializer(ctype, info, val, flags)
    end
    -- scalar given a table: error-ish; return as-is and let mana reject
    return val
  end

  -- function -> callback is handled elsewhere (lj.callback)
  return val
end

convert_table_initializer = function(ctype, info, tbl, flags)
  info = info or ctype_info(ctype)
  local kind = info_kind(info)

  -- Array
  if kind == "array" then
    local len = info.length
    local elem_ct = array_element_ctype(info)
    local zero_based = table_is_zero_based(tbl)
    local start = zero_based and 0 or 1
    local out = {}
    local count = 0
    local i = start
    while true do
      local v = tbl[i]
      if v == nil then break end
      count = count + 1
      if len and len > 0 and count > len then
        error("too many initializers", 3)
      end
      local conv
      if elem_ct then
        conv = convert_init_value(elem_ct, v, flags)
      else
        conv = v
      end
      -- Store 1-based for mana
      out[count] = conv
      i = i + 1
    end
    -- Single-element repeat (LuaJIT): exactly one element given for fixed array
    if len and len > 0 and count == 1 then
      local v = out[1]
      for j = 2, len do
        out[j] = v
      end
    end
    return out
  end

  -- Struct
  if kind == "struct" then
    local fields = info and info.fields
    local out = {}
    local zero_based = table_is_zero_based(tbl)
    local has_positional = tbl[0] ~= nil or tbl[1] ~= nil

    if has_positional and type(fields) == "table" then
      local start = zero_based and 0 or 1
      local idx = start
      for fi = 1, #fields do
        local v = tbl[idx]
        if v == nil then break end
        local f = fields[fi]
        local fct = f and f.type or nil
        if fct then
          out[f.name] = convert_init_value(fct, v, flags)
        else
          out[f.name] = v
        end
        idx = idx + 1
      end
      -- Also merge any named keys present
      for k, v in pairs(tbl) do
        if type(k) == "string" and out[k] == nil then
          local fct = nil
          for fi = 1, #fields do
            if fields[fi].name == k then fct = fields[fi].type; break end
          end
          out[k] = fct and convert_init_value(fct, v, flags) or v
        end
      end
      return out
    end

    -- Named-field initialiser
    if type(fields) == "table" then
      for fi = 1, #fields do
        local f = fields[fi]
        local v = tbl[f.name]
        if v ~= nil then
          out[f.name] = f.type and convert_init_value(f.type, v, flags) or v
        end
      end
      -- Pass through any extra string keys (ignored by mana / LuaJIT)
      for k, v in pairs(tbl) do
        if type(k) == "string" and out[k] == nil then
          out[k] = v
        end
      end
      return out
    end

    -- No field metadata: return table as-is
    return tbl
  end

  -- Union: first field only for positional; named otherwise
  if kind == "union" then
    local fields = info and info.fields
    local out = {}
    if type(fields) == "table" and #fields > 0 then
      -- Named takes priority if any field name is present
      local named = false
      for fi = 1, #fields do
        local f = fields[fi]
        if tbl[f.name] ~= nil then
          out[f.name] = f.type and convert_init_value(f.type, tbl[f.name], flags) or tbl[f.name]
          named = true
          break  -- only one field for union
        end
      end
      if not named then
        local zero_based = table_is_zero_based(tbl)
        local v = zero_based and tbl[0] or tbl[1]
        if v ~= nil then
          local f = fields[1]
          out[f.name] = f.type and convert_init_value(f.type, v, flags) or v
        end
      end
      return out
    end
    return tbl
  end

  return tbl
end

-- Forward declarations: used by to_cdata before their full definitions
-- (array decay / typeinfo helpers live further down with the operator sugar).
local typeinfo_of_ctype, typeinfo_of_cdata, typeinfo_is_array, maybe_decay_array
-- Used by box_for_store / lj.call before the full definition near lj.istype.
local ctypes_compatible

-- Forward declaration: cdata_store and to_cdata call each other.
local to_cdata
local _lj_string_keep = {}

-- Store a Lua/CData value into existing cdata storage: scalars go through
-- ptr_new_deref with a boxed CData value; tables go through *fromtable then
-- a bulk copy.
local function cdata_store(cd, val)
  if not is_cdata(cd) then
    error("cdata_store: expected cdata destination", 2)
  end
  local ct = mana.type_of(cd)
  local info = ctype_info(ct)

  if type(val) == "table" then
    local kind = info and info.kind
    local tmp
    if kind == "struct" then
      tmp = mana.struct_from_table(ct, val)
    elseif kind == "union" then
      tmp = mana.union_from_table(ct, val)
    elseif kind == "array" then
      tmp = mana.arr_from_table(ct, val)
    elseif kind == "vector" then
      tmp = mana.vec_from_table(ct, val)
    else
      error("cdata_store: table init unsupported for kind " .. tostring(kind), 2)
    end
    mana.ptr_new_deref(mana.address_of(cd), tmp)
    return
  end

  if val == nil then
    if is_pointer_info(info) then
      mana.ptr_new_deref(mana.address_of(cd), mana.NULL)
      return
    end
    -- zero-fill scalars / aggregates
    if is_integer_info(info) or (info and info.kind == "enum") then
      local z = box_int_like(ct, info, 0)
      if z ~= nil then
        mana.ptr_new_deref(mana.address_of(cd), z)
      end
      return
    end
    if is_float_info(info) then
      mana.ptr_new_deref(mana.address_of(cd), mana.float_cast(ct, 0))
      return
    end
    -- leave as zeroed allocation
    return
  end

  local boxed = val
  if not is_cdata(val) then
    if type(val) == "boolean" then
      local n = val and 1 or 0
      boxed = box_int_like(ct, info, n)
      if boxed == nil then boxed = to_cdata(ct, n) end
    elseif type(val) == "number" then
      if is_float_info(info) then
        boxed = mana.float_cast(ct, val)
      elseif is_integer_info(info) or (info and info.kind == "enum") or (info and info.kind == "bool") then
        boxed = box_int_like(ct, info, val)
        if boxed == nil then boxed = to_cdata(ct, val) end
      elseif is_pointer_info(info) then
        -- ptr_from_int requires integer CData, not a bare Lua number.
        local int_ct = resolve_ctype("intptr_t")
        if int_ct == nil then int_ct = resolve_ctype("long") end
        if int_ct == nil then int_ct = resolve_ctype("int") end
        local ok_i, ival = pcall(mana.int_cast, int_ct, val)
        if ok_i and ival ~= nil then
          boxed = mana.ptr_from_int(ct, ival)
        else
          boxed = nil
        end
      else
        boxed = to_cdata(ct, val)
      end
    elseif type(val) == "string" then
      -- Enum constant names: resolve to integer then enum_from_int
      if info and info.kind == "enum" then
        local ev = enum_value_from_string(info, val)
        if ev == nil then
          error("invalid enum constant: '" .. val .. "'", 2)
        end
        boxed = box_int_like(ct, info, ev)
        if boxed == nil then error("enum_from_int failed for " .. val, 2) end
      else
        boxed = to_cdata(ct, val)
      end
    else
      boxed = to_cdata(ct, val)
    end
  elseif is_cdata(val) then
    -- Array cdata assigned to a pointer slot: decay to pointer-to-element.
    if is_pointer_info(info) then
      boxed = maybe_decay_array(val)
    end
  end
  mana.ptr_new_deref(mana.address_of(cd), boxed)
end

-- Convert a Lua value into a cdata of the given CType when possible.
-- Used by ffi.new / ffi.cast and by the argument-marshalling helpers.
--
-- Tracks mana's explicit FFI surface:
--   * nil -> pointer uses mana.NULL
--   * integer address -> pointer uses mana.ptr_from_int (not ptr_cast)
--   * aggregate/array -> pointer uses address_of (+ array decay) then ptr_cast
--   * ptr_cast is pointer-to-pointer only
--   * tables use *fromtable constructors
--   * scalars via int_cast/float_cast; copies via ptr_new_deref
to_cdata = function(ct, val)
  local ctype = ct
  if not is_ctype(ctype) then
    ctype = resolve_ctype(ct)
  end
  local info = ctype_info(ctype)

  if val == nil then
    -- nil -> NULL for pointer types via the explicit mana.NULL sentinel;
    -- zero-init for scalars / aggregates.
    if is_pointer_info(info) then
      local ok, res = pcall(mana.ptr_cast, ctype, mana.NULL)
      if ok and res ~= nil then return res end
    end
    return mana.cdata(ctype)
  end

  -- Pre-convert Lua value according to the silent conversion matrix.
  local conv = convert_init_value(ctype, val, { is_init = true })

  if is_cdata(conv) then
    -- Enum source: extract tag via int_from_enum, then re-box for destination.
    do
      local src_info = typeinfo_of_cdata(conv)
      if src_info and src_info.kind == "enum" then
        local ok_tag, tag = pcall(mana.int_from_enum, conv)
        if ok_tag and type(tag) == "number" then
          if is_integer_info(info) or (info and info.kind == "bool") then
            local res = box_int_like(ctype, info, tag)
            if res ~= nil then return res end
          end
        end
      end
    end
    -- Try specialised casts when the source is already cdata of another type.
    if is_pointer_info(info) then
      local src_info = typeinfo_of_cdata(conv)
      if typeinfo_is_array(src_info) or (src_info and (src_info.kind == "struct"
          or src_info.kind == "union" or src_info.kind == "vector")) then
        -- Aggregate/array -> pointer: explicit address_of (+ decay for arrays).
        local ptr = maybe_decay_array(conv)
        if not is_pointer_info(typeinfo_of_cdata(ptr)) then
          local ok_a, addr = pcall(mana.address_of, conv)
          if ok_a then ptr = addr end
        end
        local ok, res = pcall(mana.ptr_cast, ctype, ptr)
        if ok then return res end
      else
        -- Pointer/func/null cdata: pure ptr_cast.
        local ok, res = pcall(mana.ptr_cast, ctype, conv)
        if ok then return res end
      end
    end
    if is_integer_info(info) then
      -- Float CData -> integer/enum/bool: int_cast rejects float sources;
      -- use int_from_float (truncates toward zero with saturation).
      local src_info = typeinfo_of_cdata(conv)
      if src_info and src_info.kind == "float" then
        local dest_ct = ctype
        -- int_from_float destinations are int/bool only; for enum, convert to
        -- the tag integer type then enum_from_int.
        if info and info.kind == "enum" then
          local tag_ct = nil
          if info.tag then
            if is_ctype(info.tag) then
              tag_ct = info.tag
            else
              -- typeinfo may expose tag as a nested info table; resolve "int".
              tag_ct = resolve_ctype("int")
            end
          else
            tag_ct = resolve_ctype("int")
          end
          local ok_i, ival = pcall(mana.int_from_float, tag_ct, conv)
          if ok_i and ival ~= nil then
            local res = box_int_like(ctype, info, ival)
            if res ~= nil then return res end
            -- box_int_like may expect a Lua number for non-enum paths; try
            -- enum_from_int with the already-boxed integer CData.
            local ok_e, eres = pcall(mana.enum_from_int, ctype, ival)
            if ok_e and eres ~= nil then return eres end
          end
        else
          local ok, res = pcall(mana.int_from_float, dest_ct, conv)
          if ok and res ~= nil then return res end
        end
      else
        local ok, res = pcall(mana.int_cast, ctype, conv)
        if ok then return res end
      end
    end
    if is_float_info(info) then
      -- Integer/bool CData -> float: prefer float_from_int; float_cast only
      -- accepts Lua numbers or float CData.
      local src_info = typeinfo_of_cdata(conv)
      if src_info and (src_info.kind == "int" or src_info.kind == "bool") then
        local ok, res = pcall(mana.float_from_int, ctype, conv)
        if ok and res ~= nil then return res end
      else
        local ok, res = pcall(mana.float_cast, ctype, conv)
        if ok then return res end
      end
    end
    -- Same-size / aggregate copy into freshly allocated storage
    local cd = mana.cdata(ctype)
    local ok = pcall(mana.ptr_new_deref, mana.address_of(cd), conv)
    if ok then return cd end
    return conv
  end

  -- Table -> *fromtable constructors
  if type(conv) == "table" then
    local kind = info and info.kind
    if kind == "struct" then
      return mana.struct_from_table(ctype, conv)
    elseif kind == "union" then
      return mana.union_from_table(ctype, conv)
    elseif kind == "array" then
      return mana.arr_from_table(ctype, conv)
    elseif kind == "vector" then
      return mana.vec_from_table(ctype, conv)
    end
  end

  -- Integer / enum / bool path
  if type(conv) == "number" and is_integer_info(info) then
    local res = box_int_like(ctype, info, conv)
    if res ~= nil then return res end
  end

  -- Float path
  if type(conv) == "number" and is_float_info(info) then
    local ok, res = pcall(mana.float_cast, ctype, conv)
    if ok then return res end
  end

  -- Pointer from number (integer address) via ptr_from_int; not ptr_cast.
  -- ptr_from_int requires integer CData (not a bare Lua number).
  if is_pointer_info(info) then
    if type(conv) == "number" then
      local int_ct = resolve_ctype("intptr_t")
      if int_ct == nil then int_ct = resolve_ctype("long") end
      if int_ct == nil then int_ct = resolve_ctype("int") end
      local ok_i, ival = pcall(mana.int_cast, int_ct, conv)
      if ok_i and ival ~= nil then
        local ok, res = pcall(mana.ptr_from_int, ctype, ival)
        if ok and res ~= nil then return res end
      end
    end
    if type(conv) == "string" then
      -- Build a NUL-terminated char[] and take its address (mana.string_from_arr / string_from_ptr are readers).
      local n = #conv + 1
      local arr_ct = resolve_ctype("char[" .. tostring(n) .. "]")
      local bytes = {}
      for i = 1, #conv do bytes[i - 1] = string.byte(conv, i) end
      bytes[#conv] = 0
      local arr
      arr = mana.arr_from_table(arr_ct, bytes)
      -- Retain the array so the pointer stays valid for the suite lifetime.
      _lj_string_keep = _lj_string_keep or {}
      _lj_string_keep[#_lj_string_keep + 1] = arr
      local addr = mana.address_of(arr)
      local ok, res = pcall(mana.ptr_cast, ctype, addr)
      if ok and res ~= nil then return res end
      return addr
    end
  end

  -- Boolean
  if type(conv) == "boolean" then
    local n = conv and 1 or 0
    if info and (info.kind == "bool" or is_integer_info(info)) then
      local res = box_int_like(ctype, info, n)
      if res ~= nil then return res end
    end
  end

  -- Generic: allocate zeroed storage then store
  local cd = mana.cdata(ctype)
  if conv ~= nil or type(conv) == "boolean" then
    pcall(cdata_store, cd, conv)
  end
  return cd
end


-- Prepare a value for field store (__newindex) before boxing to CData.
-- True when dest ctype is a C bool / _Bool.
local function ctype_is_bool(dest_ctype)
  if dest_ctype == nil then return false end
  local info = ctype_info(dest_ctype)
  if info and info.kind == "bool" then return true end
  -- typedef _Bool bool may surface as int_kind in some builds
  if info and info.kind == "int" and info.size == 1 and info.int_kind then
    local ik = info.int_kind
    if ik == "bool" or ik == "_Bool" then return true end
  end
  return false
end

local function prepare_store_value(dest_ctype, val)
  -- nil means zero/NULL for non-bool; bool uses Lua boolean (see below).
  -- Pointers: pass the explicit NULL sentinel rather than bare Lua nil.
  if val == nil then
    if dest_ctype ~= nil then
      local info = ctype_info(dest_ctype)
      if is_pointer_info(info) then
        return mana.NULL
      end
    end
    return nil
  end
  -- Array decay into pointer destinations (assignment context).
  if is_cdata(val) and dest_ctype ~= nil then
    local di = ctype_info(dest_ctype)
    if is_pointer_info(di) then
      val = maybe_decay_array(val)
    end
  end
  -- Bool destinations: normalise to 0/1 numbers for int_cast boxing.
  if ctype_is_bool(dest_ctype) then
    if type(val) == "boolean" then return val and 1 or 0 end
    if type(val) == "number" then return val ~= 0 and 1 or 0 end
    if is_cdata(val) then
      local ok, u = pcall(unwrap, val)
      if ok then
        if type(u) == "boolean" then return u and 1 or 0 end
        if type(u) == "number" then return u ~= 0 and 1 or 0 end
      end
    end
    return val and 1 or 0
  end
  if type(val) == "boolean" then
    val = val and 1 or 0
  end
  return convert_init_value(dest_ctype, val, { is_store = true })
end

-- Convert a value for field store without the classic Lua "a and b or c" pitfall.
-- Result is still a Lua value / cdata; box_for_store turns it into CData.
local function store_converted(dest_ctype, val)
  if dest_ctype ~= nil then
    return prepare_store_value(dest_ctype, val)
  end
  if type(val) == "boolean" then return val and 1 or 0 end
  return val
end

-- Box a prepared store value as CData for *newindex / ptr_new_deref.
local function box_for_store(dest_ctype, val)
  if dest_ctype ~= nil and is_cdata(val) then
    local di = ctype_info(dest_ctype)
    -- Array -> pointer assignment: decay before the identity check.
    if is_pointer_info(di) then
      val = maybe_decay_array(val)
    end
    local have = mana.type_of(val)
    if have == dest_ctype or ctypes_compatible(dest_ctype, have) then
      return val
    end
    -- Implicit conversion into the destination type (int/float/pointer casts).
    local ok, boxed = pcall(to_cdata, dest_ctype, val)
    if ok and boxed ~= nil then return boxed end
    return val
  end
  if is_cdata(val) then return val end
  if dest_ctype == nil then
    if type(val) == "number" then
      -- best-effort int
      local ok, r = pcall(mana.int_cast, resolve_ctype("int"), val)
      if ok then return r end
    end
    return val
  end
  if val == nil then
    local info = ctype_info(dest_ctype)
    if is_pointer_info(info) then return mana.NULL end
    return to_cdata(dest_ctype, 0)
  end
  return to_cdata(dest_ctype, val)
end

-- 1. ffi.cdef(def)
--    Accepts a single string of C declarations and feeds them into the
--    default namespace.
function lj.cdef(def, ...)
  if type(def) ~= "string" then
    error("ffi.cdef: string expected", 2)
  end
  local n = select("#", ...)
  if n > 0 then
    local args = {...}
    def = expand_parameterized(def, args)
  end
  -- Map LuaJIT "[?]" VLA/flexible-array sugar to mana "[]".
  mana.cdef(DEFAULT_NS, normalize_vla_syntax(def))
end

-- 2. ffi.C  - default C library namespace (POSIX)
--
-- LuaJIT binds ffi.C to the process default / global symbol namespace:
--   exported symbols of the executable, libc, libm, libdl, libgcc, and any
--   libraries previously loaded with RTLD_GLOBAL.
--
-- mana exposes symbols under ffi.C.<ns> and resolves addresses via the
-- DynLib attached to that namespace.  We:
--   * bind DEFAULT_NS to dlopen(NULL) at load time (done above);
--   * search DEFAULT_NS first (declarations from lj.cdef live there);
--   * then search namespaces of libraries loaded with the global flag;
--   * then fall back to the conventional "libc" / "libm" / "libdl" namespaces
--     that mana scripts often load explicitly;
--   * cache successful bindings permanently.
--
-- Windows fixed-module search is intentionally left unimplemented here.
local function try_ns_symbol(ns_name, key)
  local lib = mana.C[ns_name]
  if lib == nil then return nil end
  -- mana.C[ns][key] raises on missing definition / unloaded library /
  -- unresolved symbol.  Treat any failure as "not here".
  local ok, val = pcall(function() return lib[key] end)
  if ok and val ~= nil then return val end
  return nil
end

local C_proxy = {}
setmetatable(C_proxy, {
  __index = function(_, key)
    if type(key) ~= "string" then return nil end

    local cached = rawget(C_cache, key)
    if cached ~= nil then return cached end

    -- 1. Process default (DEFAULT_NS loaded with dlopen(NULL))
    local v = try_ns_symbol(DEFAULT_NS, key)
    if v ~= nil then
      C_cache[key] = v
      return v
    end

    -- 2. Libraries loaded with the global flag, in registration order
    for i = 1, #global_libs do
      v = try_ns_symbol(global_libs[i], key)
      if v ~= nil then
        C_cache[key] = v
        return v
      end
    end

    -- 3. Conventional fallbacks used by many mana scripts
    for _, n in ipairs{ "libc", "libm", "libdl" } do
      v = try_ns_symbol(n, key)
      if v ~= nil then
        C_cache[key] = v
        return v
      end
    end

    return nil
  end,
})
lj.C = C_proxy

-- 3. ffi.load(name [,global])
--    mana's load mutates global state and takes a namespace.
--    We map the LuaJIT signature onto a dedicated namespace per library and
--    optionally register it for ffi.C global-symbol search.
--
--    On POSIX, global == true records the library so subsequent ffi.C
--    lookups search it (LuaJIT RTLD_GLOBAL analogue at the lj layer).
--    The returned clib proxy is kept alive in global_clibs when global
--    so the underlying DynLib handle is not collected.
function lj.load(name, global)
  if type(name) ~= "string" then
    error("ffi.load: string expected", 2)
  end

  -- Derive a stable mana namespace for this library.
  -- Short names ("z", "libc") become the namespace directly.
  -- Paths use the final path component without extension so that
  -- DEFAULT_NS (process default) is never overwritten by a path load.
  local ns
  if not name:find("[/\\]") then
    -- Strip a trailing shared-object version suffix for the ns key when
    -- the caller passed e.g. "libc.so.6", but keep the full string as the
    -- open path below.
    ns = name:match("^([^/\\]+)") or name
    if ns:find("%.") then
      ns = ns:match("^([^%.]+)") or ns
    end
  else
    local base = name:match("([^/\\]+)$") or name
    ns = base:match("^([^%.]+)") or base
  end

  pcall(mana.namespace, ns)
  -- Pass the original name as the path.  mana uses DynLib.open for a
  -- non-empty path and dlopen(NULL) when the path is nil/empty.
  mana.load(ns, name)

  local clib = {}
  setmetatable(clib, {
    __index = function(_, key)
      return try_ns_symbol(ns, key)
    end,
    __tostring = function()
      return "clib<" .. ns .. ">"
    end,
  })

  if global then
    -- Append if not already present (stable search order, no duplicates).
    local found = false
    for i = 1, #global_libs do
      if global_libs[i] == ns then found = true; break end
    end
    if not found then
      global_libs[#global_libs + 1] = ns
    end
    -- Strong reference so the handle stays alive for ffi.C searches.
    global_clibs[ns] = clib
  end

  return clib
end

-- 4. ffi.typeof(ct [, ...])  -- optional $ args for parameterized types
function lj.typeof(ct, ...)
  if type(ct) == "string" and select("#", ...) > 0 then
    ct = expand_parameterized(ct, {...})
  end
  return resolve_ctype(ct)
end

-- 5. ffi.new(ct [,nelem] [,init...])
--    Supports the common patterns:
--      ffi.new("int")
--      ffi.new("int", 42)
--      ffi.new("int[10]")
--      ffi.new("int[?]", n)          -- true VLA: incomplete type + runtime length
--      ffi.new("int[?][10]", rows)   -- outer VLA of int[10] (one nelem)
--      ffi.new("struct flex", n)     -- VLS: trailing flexible array sized by n
--      ffi.new(ctype)
--      ffi.new(ctype, init)
--    LuaJIT "[?]" is mapped to mana "[]".  For VLA and VLS types the element
--    count is passed to mana.cdata(ctype, nelem) so the length is stored on
--    the cdata object (enables faithful # / sizeof / field views).
function lj.new(ct, ...)
  local n = select("#", ...)
  local args = {...}

  -- Unwrap ctor proxy tables produced by lj.typeof(string).
  if type(ct) == "table" and ct._ctype then ct = ct._ctype end

  local ctype = resolve_ctype(ct)
  local info = ctype_info(ctype)

  -- Incomplete array (VLA) or VLS (struct with trailing flexible array):
  -- first argument must be the element count for the variable part.
  if ctype_is_vla(ctype) or ctype_is_vls(ctype) then
    local kind = ctype_is_vls(ctype) and "VLS" or "VLA"
    if n < 1 or type(args[1]) ~= "number" then
      error(kind .. " requires element count as first argument to ffi.new", 2)
    end
    local nelem = args[1]
    table.remove(args, 1)
    n = n - 1
    local cd = mana.cdata(ctype, nelem)
    if n >= 1 then
      local init
      if n == 1 then
        init = convert_init_value(ctype, args[1], { is_init = true })
      else
        init = convert_init_value(ctype, args, { is_init = true })
      end
      if init ~= nil then
        pcall(cdata_store, cd, init)
      end
    end
    return cd
  end

  if n == 0 then
    return mana.cdata(ctype)
  end

  if n == 1 then
    -- Single initialiser: full silent conversion (scalar / table / string / cdata)
    return to_cdata(ctype, args[1])
  end

  -- Flat list of initialisers -> treat as array/struct positional table
  local init = convert_init_value(ctype, args, { is_init = true })
  if type(init) == "table" then
    local kind = info and info.kind
    if kind == "struct" then
      return mana.struct_from_table(ctype, init)
    elseif kind == "union" then
      return mana.union_from_table(ctype, init)
    elseif kind == "array" then
      return mana.arr_from_table(ctype, init)
    elseif kind == "vector" then
      return mana.vec_from_table(ctype, init)
    end
  end
  local cd = mana.cdata(ctype)
  pcall(cdata_store, cd, init)
  return cd
end

-- Make a ctype callable as a constructor (LuaJIT idiom).
-- We cannot mutate the mana CType objects, so we return a thin proxy
-- when the user does ffi.typeof("...") and then calls it.
-- Proxies are cached by the underlying mana CType so that
--   ffi.typeof("int") == ffi.typeof("int")
-- holds (same proxy object).  An __eq metamethod is also provided so
-- equality is based on the underlying ctype even if two proxies somehow
-- exist.
local ctype_ctor_cache = {}

local function make_ctype_ctor(ctype)
  local cached = ctype_ctor_cache[ctype]
  if cached then
    return cached
  end
  local mt = {
    __call = function(_, ...)
      return lj.new(ctype, ...)
    end,
    __tostring = function()
      return tostring(ctype)
    end,
    __eq = function(a, b)
      if type(a) ~= "table" or type(b) ~= "table" then
        return false
      end
      return a._ctype == b._ctype
    end,
  }
  local proxy = setmetatable({_ctype = ctype}, mt)
  ctype_ctor_cache[ctype] = proxy
  return proxy
end

-- Override typeof so that the returned object is callable.
-- Forwards $ placeholder args to the underlying typeof expansion.
local _typeof = lj.typeof
function lj.typeof(ct, ...)
  local t = _typeof(ct, ...)
  if type(ct) == "string" then
    return make_ctype_ctor(t)
  end
  return t
end

-- 6. ffi.cast(ct, init)
function lj.cast(ct, init)
  local ctype = resolve_ctype(ct)
  -- nil and all other sources go through to_cdata so pointer destinations
  -- receive mana.NULL / ptr_from_int / address_of+ptr_cast as appropriate.
  return to_cdata(ctype, init)
end

-- 7. Type-information helpers (thin wrappers)

-- Unwrap lj.typeof() proxy tables so mana.static_type_info sees a real CType.
-- For cdata, prefer runtime_type_info when a runtime view is needed (VLA length).
function lj.typeinfo(ct)
  if type(ct) == "table" and ct._ctype then
    ct = ct._ctype
  elseif type(ct) == "string" then
    ct = resolve_ctype(ct)
  elseif is_cdata(ct) then
    return mana.runtime_type_info(ct)
  end
  return mana.static_type_info(ct)
end

function lj.sizeof(ct, nelem)
  -- CData: mana reports runtime size for VLAs (incl. multi-dim) and VLSs.
  if is_cdata(ct) then
    return mana.runtime_size_of(ct)
  end
  if nelem ~= nil then
    local ctype = resolve_ctype(ct)
    local info = mana.static_type_info(ctype)
    -- VLA (1D or outer multi-dim): element_size * nelem
    -- element_size is sizeof(inner), e.g. sizeof(int[10]) for int[][10].
    if info and info.kind == "array" and info.element_size and info.element_size > 0 then
      return info.element_size * nelem
    end
    -- VLS: prefix size + trailing element_size * nelem
    if info and info.kind == "struct" and info.has_flexible_array then
      local prefix = info.size or mana.static_size_of(ctype) or 0
      local elem_sz = 0
      if info.fields then
        local last = info.fields[#info.fields]
        if last and last.type then
          local fi = mana.static_type_info(last.type)
          if fi and fi.element_size then
            elem_sz = fi.element_size
          elseif fi and fi.size and fi.length and fi.length > 0 then
            elem_sz = fi.size / fi.length
          end
        end
      end
      if elem_sz == 0 and info.element_size then
        elem_sz = info.element_size
      end
      if elem_sz > 0 then
        return prefix + elem_sz * nelem
      end
      local ok, cd = pcall(mana.cdata, ctype, nelem)
      if ok and cd then
        return mana.runtime_size_of(cd)
      end
    end
    return mana.static_size_of(ctype)
  end
  return mana.static_size_of(resolve_ctype(ct))
end

function lj.align_of(ct)
  return mana.align_of(resolve_ctype(ct))
end

function lj.offset_of(ct, field)
  return mana.offset_of(resolve_ctype(ct), field)
end

-- Structural / size-based compatibility for when two CType userdata are not
-- pointer-identical but describe the same (or assignment-compatible) type.
-- Used by lj.istype after the identity check fails.
ctypes_compatible = function(want, have, depth)
  depth = depth or 0
  if want == nil or have == nil then return false end
  if want == have then return true end
  if depth > 8 then return false end

  -- Unwrap typeof() proxy tables.
  if type(want) == "table" and want._ctype then want = want._ctype end
  if type(have) == "table" and have._ctype then have = have._ctype end
  if want == have then return true end

  local wi = ctype_info(want)
  local hi = ctype_info(have)
  if not wi or not hi then return false end

  local wk, hk = wi.kind, hi.kind

  -- enum <-> int of the same size (common typedef / tag divergence).
  if (wk == "int" and hk == "enum") or (wk == "enum" and hk == "int") then
    return (wi.size or 0) == (hi.size or 0) and (wi.size or 0) > 0
  end
  if wk ~= hk then return false end

  if wk == "int" or wk == "bool" then
    if (wi.size or 0) ~= (hi.size or 0) then return false end
    if wi.int_kind and hi.int_kind and wi.int_kind ~= hi.int_kind then return false end
    return true
  end
  if wk == "float" then
    if (wi.size or 0) ~= (hi.size or 0) then return false end
    if wi.float_kind and hi.float_kind and wi.float_kind ~= hi.float_kind then return false end
    return true
  end
  if wk == "enum" then
    return (wi.size or 0) == (hi.size or 0)
  end
  if wk == "pointer" or wk == "function" then
    if wi.element and hi.element then
      return ctypes_compatible(wi.element, hi.element, depth + 1)
    end
    -- void* / missing element: fall back to pointer size.
    return (wi.size or 0) == (hi.size or 0)
  end
  if wk == "array" then
    if wi.element and hi.element then
      if not ctypes_compatible(wi.element, hi.element, depth + 1) then return false end
    end
    local wl = wi.length or wi.len
    local hl = hi.length or hi.len
    -- Incomplete (0 / nil) matches any length of the same element type.
    if wl == nil or wl == 0 or hl == nil or hl == 0 then return true end
    return wl == hl
  end
  if wk == "vector" then
    if (wi.length or wi.len) ~= (hi.length or hi.len) then return false end
    if wi.element and hi.element then
      return ctypes_compatible(wi.element, hi.element, depth + 1)
    end
    return (wi.size or 0) == (hi.size or 0)
  end
  if wk == "struct" or wk == "union" then
    if (wi.size or 0) ~= (hi.size or 0) then return false end
    local wf, hf = wi.fields, hi.fields
    if type(wf) == "table" and type(hf) == "table" then
      if #wf ~= #hf then return false end
      for i = 1, #wf do
        local a, b = wf[i], hf[i]
        if type(a) == "table" and type(b) == "table" then
          if a.name and b.name and a.name ~= b.name then return false end
          if a.type and b.type and not ctypes_compatible(a.type, b.type, depth + 1) then
            return false
          end
        end
      end
    end
    return true
  end
  -- void / va_list / unknown: size match only.
  return (wi.size or 0) == (hi.size or 0)
end

function lj.istype(ct, obj)
  if not is_cdata(obj) and not is_ctype(obj) then
    -- Also reject typeof proxy tables that are not the type being tested
    -- against itself (LuaJIT returns false for non-cdata/non-ctype).
    if type(obj) == "table" and obj._ctype then
      local want = resolve_ctype(ct)
      return ctypes_compatible(want, obj._ctype)
    end
    return false
  end
  local want = resolve_ctype(ct)
  local have = is_ctype(obj) and obj or mana.type_of(obj)
  if type(want) == "table" and want._ctype then want = want._ctype end
  if type(have) == "table" and have._ctype then have = have._ctype end
  if want == have then return true end
  return ctypes_compatible(want, have)
end

-- 8. Utility functions

function lj.string(ptr, len)
  -- LuaJIT ffi.string accepts pointer cdata (and historically some aggregates).
  -- mana splits the reader: string_from_arr for char/u8 array CData,
  -- string_from_ptr for pointer CData (or NULL).  Dispatch on the kind.
  if is_cdata(ptr) then
    local info = mana.runtime_type_info(ptr)
    if not info then
      local ct = mana.type_of(ptr)
      if ct then info = mana.static_type_info(ct) end
    end
    if info and info.kind == "array" then
      return mana.string_from_arr(ptr, len)
    end
  end
  return mana.string_from_ptr(ptr, len)
end

function lj.copy(dst, src, len)
  if type(src) == "string" and not len then
    -- LuaJIT: copy string + NUL terminator into dst
    len = #src + 1
  end
  if len == nil then
    error("ffi.copy: length required when src is not a string", 2)
  end
  -- Prefer libc memcpy.  Destination / source may be pointer or aggregate
  -- cdata; array decay is applied by lj.call-style helpers above when needed.
  -- mana.call itself requires cdata (no plain Lua string / number args).
  local memcpy = lj.C.memcpy
  if memcpy then
    local n = type(len) == "number" and lj.new("size_t", len) or len
    if type(src) == "string" then
      -- mana.call rejects plain Lua strings: always box into a temporary
      -- char buffer (include the trailing NUL that LuaJIT copies).
      local tmp = lj.new("char[?]", len)
      for i = 0, len - 2 do
        tmp[i] = string.byte(src, i + 1) or 0
      end
      if len > 0 then tmp[len - 1] = 0 end
      return mana.call(memcpy, dst, tmp, n)
    end
    return mana.call(memcpy, dst, src, n)
  end
  error("ffi.copy: no implementation available", 2)
end

function lj.fill(dst, len, c)
  -- LuaJIT: ffi.fill(dst, len [, c]) fills `len` consecutive bytes starting
  -- at dst with byte value `c` (default 0).  Unlike mana.struct_splat /
  -- mana.union_splat (which allocate a new aggregate CData byte-filled),
  -- the length argument is mandatory for partial fills and pointer destinations.
  c = c or 0
  if len == nil then
    error("ffi.fill: length required", 2)
  end
  local memset = lj.C.memset
  if memset then
    local n = type(len) == "number" and lj.new("size_t", len) or len
    local byte = type(c) == "number" and lj.new("int", c) or c
    return mana.call(memset, dst, byte, n)
  end
  -- Fallback: when dst is a sized struct/union and len covers its full storage,
  -- allocate a filled object via mana.struct_splat / mana.union_splat and copy it in.
  if is_cdata(dst) then
    local ok, sz = pcall(mana.runtime_size_of, dst)
    if ok and type(len) == "number" and len == sz then
      local info = typeinfo_of_cdata(dst)
      local ct = mana.type_of(dst)
      local filled
      if info and info.kind == "struct" then
        local ok2, r = pcall(mana.struct_splat, ct, c)
        if ok2 then filled = r end
      elseif info and info.kind == "union" then
        local ok2, r = pcall(mana.union_splat, ct, c)
        if ok2 then filled = r end
      end
      if filled ~= nil then
        mana.ptr_new_deref(mana.address_of(dst), filled)
        return
      end
    end
  end
  error("ffi.fill: no implementation available", 2)
end

function lj.errno(newerr)
  -- Prefer mana's snapshot-backed errno so values survive mana host
  -- allocations without wrapping the Lua frealloc path.
  if mana.errno then
    if newerr ~= nil then
      return mana.errno(newerr)
    end
    return mana.errno()
  end
  -- Fallback when running against an older mana without ffi.errno.
  local errno_loc = lj.C.__errno_location or lj.C.__error or lj.C._errno
  if not errno_loc then
    error("ffi.errno: cannot locate errno", 2)
  end
  local p = mana.call(errno_loc)
  local cur = unwrap(mana.ptr_deref(p))
  if newerr ~= nil then
    local cell = mana.ptr_deref(p)
    local boxed = type(newerr) == "number" and mana.int_cast(mana.type_of(cell), newerr) or to_cdata(mana.type_of(cell), newerr)
    mana.ptr_new_deref(mana.address_of(cell), boxed)
  end
  return cur
end

function lj.abi(param)
  return not not mana.abi(param)
end

-- 9. Callback (thin wrapper)
function lj.callback(fn_ct, lua_fn)
  return mana.callback(resolve_ctype(fn_ct), lua_fn)
end

-- 10. Metatype (best-effort)
--     mana splits exact-type and predicate registration:
--       mana.metatype(ct, mt)     -- exact CType
--       mana.metakind(pred, mt)   -- first-match predicate
--       mana.clear_metatype(ct)    -- clear exact association
--     LuaJIT only exposes the exact form; this wrapper keeps that surface.
--     mana already documents that metatype affects every cdata of that type
--     because of shared internal nodes.
function lj.metatype(ct, mt)
  local ctype = resolve_ctype(ct)
  return mana.metatype(ctype, mt)
end

-- Array decay helpers (LuaJIT-compatible behaviour on top of mana)
--
-- Detection uses mana.static_type_info(ct).kind == "array" only. Multidimensional
-- arrays decay one rank at a time (C rule: T[N][M] -> T(*)[M]).
-- mana.address_of is exact (T(*)[N] for arrays, never T*); decay is performed
-- here by taking the address of element 0, which yields a pointer to the
-- outermost element type (T* for T[N], T(*)[M] for T[N][M]).
-- Incomplete arrays / VLAs (typeinfo.length == 0) still decay the same way.

typeinfo_of_ctype = function(ct)
  if ct == nil then return nil end
  return mana.static_type_info(ct)
end

typeinfo_of_cdata = function(cd)
  local ct = mana.type_of(cd)
  if ct == nil then return nil end
  return typeinfo_of_ctype(ct)
end

-- Index/field access dispatcher for the split mana API.
-- use arr_index / struct_index / union_index / vec_index according to key type
-- and cdata kind.
-- Convert a C scalar (integer/float/bool/enum cdata) to a Lua value,
-- matching LuaJIT "Conversions from C types to Lua objects".
local function c_to_lua(val)
  if val == nil or not is_cdata(val) then
    return val
  end
  local info = typeinfo_of_cdata(val)
  local kind = info and info.kind
  if kind == "int" or kind == "enum" or kind == "bool" or kind == "float" then
    local ok, u = pcall(unwrap, val)
    if ok then
      if kind == "bool" then
        if type(u) == "boolean" then return u end
        if type(u) == "number" then return u ~= 0 end
        return not not u
      end
      return u
    end
  end
  -- Pointer: leave as cdata (LuaJIT boxes pointers).  NULL compares to nil via __eq.
  return val
end

local function cdata_get_raw(cd, k)
  local info = typeinfo_of_cdata(cd)
  local kind = info and info.kind
  local result
  if type(k) == "number" then
    if kind == "array" then
      result = mana.arr_index(cd, k)
    elseif kind == "vector" then
      local ok, r = pcall(mana.vec_index, cd, k)
      if ok then result = r end
    elseif kind == "pointer" then
      -- Pointer indexing: p[i] == *(p + i)  (LuaJIT / C semantics)
      local ok, r = pcall(mana.arr_index, cd, k)
      if ok then result = r end
      if result == nil then
        local idx = math.floor(tonumber(k) or 0)
        if idx == 0 then
          local ok, r = pcall(mana.ptr_deref, cd)
          if ok then result = r end
        end
        if result == nil then
          -- General path: form p+i then dereference (no dependency on
          -- cdata_element_size which is declared later in this file).
          local ok, r = pcall(function()
            local es = 1
            if info and type(info.element_size) == "number" and info.element_size > 0 then
              es = info.element_size
            elseif info and info.element then
              local ok2, sz = pcall(mana.runtime_size_of, info.element)
              if ok2 and type(sz) == "number" and sz > 0 then es = sz end
            end
            local ct = mana.type_of(cd)
            local uptr_t = get_uintptr_ct()
            local addr = unwrap(mana.int_from_ptr(uptr_t, cd))
            local new_addr = addr + idx * es
            -- ptr_from_int requires integer CData, not a bare Lua number.
            local addr_cd = mana.int_cast(uptr_t, new_addr)
            local p = mana.ptr_from_int(ct, addr_cd)
            return mana.ptr_deref(p)
          end)
          if ok then result = r end
        end
      end
    else
      -- Kind unknown: try array, then vector (pcall), never hard-error on vec_index
      local ok, r = pcall(mana.arr_index, cd, k)
      if ok then result = r end
      if result == nil then
        local ok, r = pcall(mana.vec_index, cd, k)
        if ok then result = r end
      end
    end
  elseif type(k) == "string" then
    if kind == "struct" then
      result = mana.struct_index(cd, k)
    elseif kind == "union" then
      result = mana.union_index(cd, k)
    else
      local ok, r = pcall(mana.struct_index, cd, k)
      if ok then result = r end
      if result == nil then
        local ok, r = pcall(mana.union_index, cd, k)
        if ok then result = r end
      end
    end
  end
  if result == nil and result ~= false then
    error("cdata index requires mana.arr_index / mana.struct_index / mana.union_index / vec_index", 2)
  end
  return result
end

local function cdata_get(cd, k)
  return c_to_lua(cdata_get_raw(cd, k))
end

-- True when typeinfo describes an array type (including multi-dim and
-- incomplete length-0 arrays). Not exported as a mana API.
typeinfo_is_array = function(info)
  return type(info) == "table" and info.kind == "array"
end

-- True when typeinfo describes a GCC vector_size / ext_vector type.
local function typeinfo_is_vector(info)
  return type(info) == "table" and info.kind == "vector"
end

-- Element-wise arithmetic on vector cdata (and vector +/- scalar).
-- Delegates to mana.vec* native helpers, which require both binary
-- operands to be same-length vector cdata (no native scalar splat).
-- This layer preserves LuaJIT-style scalar splat by building a temporary
-- same-length vector when one operand is a scalar.  Returns a new vector
-- cdata of the same type as the (left) vector operand, or nil when the
-- helpers are absent / the operands are not vectors / the call fails.
--
-- Supported ops: add, sub, mul, div, mod, unm, pow, band, bor, bxor, bnot,
-- shl, shr.
local vector_native_ops = {
  add = "vec_add", sub = "vec_sub", mul = "vec_mul", div = "vec_div",
  mod = "vec_mod", unm = "vec_unm", pow = "vec_pow",
  band = "vec_band", bor = "vec_bor", bxor = "vec_bxor", bnot = "vec_bnot",
  shl = "vec_shl", shr = "vec_shr",
}

-- Build a same-length vector filled with a scalar (Lua number / scalar
-- cdata), for use with mana.vec* when the right operand is not a vector.
-- Uses mana.vec_splat(ctype, scalar_cdata) which requires a CData of the
-- vector element type.
local function splat_scalar_to_vector(vec_cd, scalar)
  local info = typeinfo_of_cdata(vec_cd)
  if not typeinfo_is_vector(info) or not info.length then
    return nil
  end
  local len = info.length
  if len == 0 then return nil end
  local ct = mana.type_of(vec_cd)
  local elem_ct = info.element
  if not elem_ct then return nil end

  local boxed = box_for_store(elem_ct, scalar)
  if boxed == nil then return nil end

  if type(mana.vec_splat) == "function" then
    local ok, result = pcall(mana.vec_splat, ct, boxed)
    if ok and result ~= nil then return result end
  end

  -- Fallback: element table init.
  local tbl = {}
  for i = 0, len - 1 do
    tbl[i] = boxed
  end
  local ok2, r = pcall(mana.vec_from_table, ct, tbl)
  if ok2 and r ~= nil then return r end
  return nil
end

local function vector_arith(op, a, b)
  local native_name = vector_native_ops[op]
  if not native_name or not mana[native_name] then
    return nil
  end

  -- Native helpers require the left operand to be a vector.  If only the
  -- right side is a vector (scalar op vector), swap for commutative ops.
  local left, right = a, b
  local a_info = is_cdata(a) and typeinfo_of_cdata(a) or nil
  local b_info = (b ~= nil and is_cdata(b)) and typeinfo_of_cdata(b) or nil
  if not typeinfo_is_vector(a_info) and typeinfo_is_vector(b_info) then
    if op == "add" or op == "mul" or op == "band" or op == "bor" or op == "bxor" then
      left, right = b, a
      a_info, b_info = b_info, a_info
    end
  end

  if op == "unm" or op == "bnot" then
    if not typeinfo_is_vector(a_info) then return nil end
    local ok, r = pcall(mana[native_name], left)
    if ok and r ~= nil then return r end
    return nil
  end

  -- Ensure left is a vector (a_info tracks left after any commutative swap).
  if not typeinfo_is_vector(a_info) then
    return nil
  end

  -- Native helpers only accept same-length vector cdata for the 2nd
  -- operand.  Splat scalars (Lua numbers or non-vector scalar cdata) here.
  local right_info = is_cdata(right) and typeinfo_of_cdata(right) or nil
  if not typeinfo_is_vector(right_info) then
    right = splat_scalar_to_vector(left, right)
    if right == nil then return nil end
  end

  local ok, r = pcall(mana[native_name], left, right)
  if ok and r ~= nil then return r end
  return nil
end

-- Decay array cdata to a pointer (pointer-to-outermost-element). Non-arrays
-- and non-cdata are returned unchanged.
-- mana.address_of(array) returns T(*)[N]; taking address_of of element 0
-- yields T* (or T(*)[M] for multi-dim), matching C array decay.
maybe_decay_array = function(cd)
  if not is_cdata(cd) then return cd end
  local info = typeinfo_of_cdata(cd)
  if not typeinfo_is_array(info) then return cd end
  local ok, elem = pcall(mana.arr_index, cd, 0)
  if ok and is_cdata(elem) then
    local ok2, ptr = pcall(mana.address_of, elem)
    if ok2 then return ptr end
  end
  -- Fall-back: address_of the array itself (T(*)[N]) if element path fails.
  return mana.address_of(cd)
end

-- Default C argument promotions for variadic calls
--
-- C99 6.5.2.2 / classic default argument promotions for the variadic tail:
--   * float                  -> double
--   * bool / _Bool           -> int
--   * integer types narrower than int (char, signed/unsigned char, short,
--     unsigned short) and enums whose tag is narrower than int -> int
-- Fixed parameters are left unchanged by promotion (they are boxed to the
-- declared parameter type in lj.call).  mana.call requires cdata and does
-- not apply these promotions itself; this layer allocates temporary cdata
-- of the promoted type when needed.

-- Resolve function-type info from a function cdata or a pointer-to-function.
-- Returns the typeinfo table for the function type, or nil.
local function function_typeinfo(fn)
  if not is_cdata(fn) then return nil end
  local info = typeinfo_of_cdata(fn)
  if not info then return nil end
  if info.kind == "function" then
    return info
  end
  -- Pointer to function: typeinfo.element is the pointee CType.
  if info.kind == "pointer" and info.element then
    local einfo = typeinfo_of_ctype(info.element)
    if einfo and einfo.kind == "function" then
      return einfo
    end
  end
  return nil
end

local function is_narrow_integer_info(info)
  if type(info) ~= "table" then return false end
  if info.kind == "bool" then return true end
  if info.kind == "int" then
    local k = info.int_kind
    return k == "char" or k == "signed char" or k == "unsigned char"
        or k == "short" or k == "unsigned short"
  end
  if info.kind == "enum" and info.tag then
    return is_narrow_integer_info(typeinfo_of_ctype(info.tag))
  end
  return false
end

local function is_float32_info(info)
  return type(info) == "table"
     and info.kind == "float"
     and info.float_kind == "float"
end

-- Cached promoted target types (resolved on first use in the default ns).
local promoted_int_ct
local promoted_double_ct

local function get_promoted_int_ct()
  if not promoted_int_ct then
    promoted_int_ct = resolve_ctype("int")
  end
  return promoted_int_ct
end

local function get_promoted_double_ct()
  if not promoted_double_ct then
    promoted_double_ct = resolve_ctype("double")
  end
  return promoted_double_ct
end

-- Box a Lua number into a fresh cdata of the given ctype.
local function box_scalar(ct, n)
  local info = ctype_info(ct)
  if is_integer_info(info) then
    local r = box_int_like(ct, info, n)
    if r ~= nil then return r end
  end
  if is_float_info(info) then
    local ok, r = pcall(mana.float_cast, ct, n)
    if ok and r ~= nil then return r end
  end
  local cd = mana.cdata(ct)
  cdata_store(cd, n)
  return cd
end

-- Cached const char* for boxing Lua strings used as call arguments.
local const_char_ptr_ct
local function get_const_char_ptr_ct()
  if not const_char_ptr_ct then
    const_char_ptr_ct = resolve_ctype("const char *")
  end
  return const_char_ptr_ct
end

-- Box a plain Lua value for use as a mana.call argument when no declared
-- parameter type is available (e.g. variadic tail).  mana.call rejects
-- residual implicit conversions of numbers / bools / strings.
local function box_plain_for_call(val)
  local t = type(val)
  if t == "number" then
    -- Classic default promotion of a floating value / Lua number ->  double.
    return box_scalar(get_promoted_double_ct(), val)
  end
  if t == "boolean" then
    return box_scalar(get_promoted_int_ct(), val and 1 or 0)
  end
  if t == "string" then
    local ok, cd = pcall(to_cdata, get_const_char_ptr_ct(), val)
    if ok and cd ~= nil then return cd end
    -- Fallback: box Lua string as const char* cdata.
    return to_cdata(get_const_char_ptr_ct(), val)
  end
  return val
end

-- Apply default C argument promotions to a single vararg-tail value.
-- Plain Lua numbers / bools / strings are boxed (mana.call requires cdata).
-- Existing cdata of narrow integer or float32 is promoted to int / double.
local function promote_vararg_value(val)
  if not is_cdata(val) then
    return box_plain_for_call(val)
  end
  local info = typeinfo_of_cdata(val)
  if is_float32_info(info) then
    local ok, n = pcall(unwrap, val)
    if not ok then return val end
    return box_scalar(get_promoted_double_ct(), n)
  end
  if is_narrow_integer_info(info) then
    local ok, n = pcall(unwrap, val)
    if not ok then return val end
    -- bool unwrap may yield true/false; normalise to 0/1.
    if n == true then n = 1 elseif n == false then n = 0 end
    return box_scalar(get_promoted_int_ct(), n)
  end
  return val
end

-- Number of fixed parameters declared on a function typeinfo, or 0.
local function fixed_param_count(finfo)
  if not finfo or type(finfo.params) ~= "table" then return 0 end
  return #finfo.params
end

-- Promote the variadic tail of an argument list in place.
-- `args` is a 1-based array; `n` is select("#", ...); `fixed` is the
-- number of declared (non-variadic) parameters.
local function promote_vararg_tail(args, n, fixed)
  for i = fixed + 1, n do
    args[i] = promote_vararg_value(args[i])
  end
end

-- Opt-in helper: apply default C promotions to a sequence of values as if
-- they were the variadic tail of a call.  Does not need the callee.
-- Returns the promoted values (multiple return values).
function lj.vararg_promote(...)
  local n = select("#", ...)
  if n == 0 then return end
  local args = { ... }
  for i = 1, n do
    args[i] = promote_vararg_value(maybe_decay_array(args[i]))
  end
  return table.unpack(args, 1, n)
end

-- lj.call decays array-typed arguments, boxes plain Lua numbers / strings /
-- bools into cdata (mana.call rejects residual implicit conversions), converts
-- already-boxed cdata into the declared parameter type when needed, and
-- when the callee is variadic applies default C promotions to the tail.
function lj.call(fn, ...)
  local n = select("#", ...)
  if n == 0 then
    return mana.call(fn)
  end
  local args = { ... }
  for i = 1, n do
    args[i] = maybe_decay_array(args[i])
  end
  local finfo = function_typeinfo(fn)
  -- Convert fixed parameters to declared C types and always box non-cdata
  -- so mana.call receives only exact-type CData / lightuserdata / tables.
  if finfo and type(finfo.params) == "table" then
    local nfixed = #finfo.params
    for i = 1, math.min(n, nfixed) do
      local p = finfo.params[i]
      local pct = type(p) == "table" and (p.type or p.ctype) or p
      if pct and type(pct) == "table" and pct._ctype then pct = pct._ctype end
      if not is_cdata(args[i]) then
        if pct then
          local ok, boxed = pcall(to_cdata, pct, args[i])
          if ok and boxed ~= nil then
            args[i] = boxed
          else
            -- Fall back to plain boxing when the declared type path fails.
            args[i] = box_plain_for_call(args[i])
          end
        else
          args[i] = box_plain_for_call(args[i])
        end
      elseif pct then
        -- Already cdata: decay into pointer params and convert when the
        -- concrete type is not assignment-compatible with the declaration.
        local pi = ctype_info(pct)
        if is_pointer_info(pi) then
          args[i] = maybe_decay_array(args[i])
        end
        local have = mana.type_of(args[i])
        if have ~= pct and not ctypes_compatible(pct, have) then
          local ok, boxed = pcall(to_cdata, pct, args[i])
          if ok and boxed ~= nil then
            args[i] = boxed
          end
        end
      end
    end
  else
    -- No parameter typeinfo: box every plain Lua scalar / string.
    for i = 1, n do
      if not is_cdata(args[i]) then
        args[i] = box_plain_for_call(args[i])
      end
    end
  end
  if finfo and finfo.is_variadic then
    promote_vararg_tail(args, n, fixed_param_count(finfo))
  elseif finfo and type(finfo.params) == "table" then
    -- Extra args beyond declared fixed params (non-variadic overflow): box them.
    local nfixed = #finfo.params
    for i = nfixed + 1, n do
      if not is_cdata(args[i]) then
        args[i] = box_plain_for_call(args[i])
      end
    end
  end
  return mana.call(fn, table.unpack(args, 1, n))
end
-- 11. Finalisers
--     mana.gc only accepts a C function / function-pointer CData finalizer.
--     LuaJIT accepted a Lua function; convert it via ffi.callback so the
--     compatibility surface remains usable.  Use lj.clear_gc to clear.
function lj.gc(cd, finalizer)
  if finalizer == nil then
    return mana.clear_gc(cd)
  end
  if type(finalizer) == "function" then
    -- Convert Lua finalizer to a C function pointer CData.
    -- Signature expected by the runtime: void (*)(void *) (or compatible).
    local ok, void_fn_t = pcall(resolve_ctype, "void (*)(void *)")
    if not ok or not void_fn_t then
      -- Declare it if the host has not seen the typedef yet.
      pcall(mana.cdef, DEFAULT_NS, "typedef void (*__lj_gc_finalizer_t)(void *);")
      void_fn_t = resolve_ctype("__lj_gc_finalizer_t")
    end
    finalizer = lj.callback(void_fn_t, finalizer)
  end
  return mana.gc(cd, finalizer)
end

-- Indexing / operator sugar (metamethods on cdata)
--
-- mana already supplies solid __call / __index / __newindex / __tostring
-- implementations.  The code below only fills gaps that are still missing
-- or that are useful for objects created through this compatibility layer.
--
-- Pieces implemented here:
--   * __index / __newindex fallbacks (array & struct field access)
--   * __len for sized arrays / pointers (LuaJIT-style)
--   * __eq / __lt / __le for scalar integers (via mana.int64*/uint64*),
--     enums and pointers (address compare)
--   * __add / __sub for pointer +/- integer and pointer - pointer
--   * __unm / __add / __sub / __mul / __div / __mod / __pow for 64-bit
--     integer cdata (and mixed with Lua numbers) via mana.int64* / mana.uint64*,
--     following LuaJIT promotion rules (see scalar_arith / scalar_cmp).
--     Native helpers accept only matching 64-bit integer cdata; this layer
--     boxes Lua numbers to int64_t / uint64_t before calling them.
--   * __band / __bor / __bxor / __bnot / __shl / __shr for 64-bit integer
--     cdata via mana.int64_band ... / mana.uint64_band ... (same promotion rules).
--   * Element-wise vector arithmetic (__add / __sub / __mul / __div / __mod /
--     __unm / __pow and bitwise ops) on GCC vector_size cdata via vector_arith,
--     which calls mana.vec* native helpers.  Native helpers require both
--     binary operands to be same-length vector cdata; this layer implements
--     LuaJIT-style scalar splat by building a temporary vector first.
--
-- Performance remains limited to pure-Lua metamethods (no JIT specialisation
-- of FFI ops; see the Limitations block at the top of the file).

local function cdata_addr(cd)
  return unwrap(mana.int_from_ptr(get_uintptr_ct(), cd))
end

local function cdata_element_size(cd)
  -- Prefer mana.static_type_info.element_size (arrays, pointers, vectors).
  -- typeinfo reports element_size == 1 for void* (LuaJIT byte-oriented
  -- convention) and flags incomplete pointees with is_incomplete.
  local ct = mana.type_of(cd)
  local info = mana.static_type_info(ct)
  -- Refuse only when the *element* type is incomplete (non-void).
  -- An incomplete array (length 0 / VLA) still has a well-defined element_size
  -- as long as the element type itself is complete.
  if info and info.is_incomplete and not info.is_void_element then
    local elem_incomplete = true
    if info.element then
      local ei = mana.static_type_info(info.element)
      if ei and not ei.is_incomplete and (not ei.size or ei.size > 0 or ei.kind == "void") then
        elem_incomplete = (ei.kind ~= "void" and (not ei.size or ei.size == 0))
      end
    end
    if elem_incomplete and info.kind == "pointer" then
      return nil
    end
  end
  if info and type(info.element_size) == "number" and info.element_size > 0 then
    return info.element_size
  end
  -- Nested array: size / length when both are known and length > 0.
  if info and info.kind == "array" and info.size and info.length and info.length > 0 then
    return math.floor(info.size / info.length)
  end
  -- Fallback: try to form a pointer-to-element and take sizeof(*p)
  local ok, sz = pcall(function()
    local ptr_deref = mana.ptr_deref(cd)
    return mana.runtime_size_of(mana.type_of(ptr_deref))
  end)
  if ok and type(sz) == "number" and sz > 0 then return sz end
  -- void* / unknown: treat as byte pointer (matches LuaJIT void* arithmetic)
  return 1
end

-- True when typeinfo describes a void* (or pointer whose element is void).
local function typeinfo_is_void_pointer(info)
  if type(info) ~= "table" then return false end
  if info.is_void_element then return true end
  if info.kind == "pointer" and info.element then
    local ei = mana.static_type_info(info.element)
    return ei and ei.kind == "void"
  end
  return false
end

-- LuaJIT rule: pointer subtraction is only defined when both operands are
-- pointers to the same type, or one/both are void*.  Returns true when the
-- subtraction is allowed.
local function pointer_types_compatible_for_sub(a, b)
  local ia = typeinfo_of_cdata(a)
  local ib = typeinfo_of_cdata(b)
  if not ia or not ib then return false end
  -- Decay arrays to their pointer view for comparison.
  if ia.kind == "array" and ia.element then
    -- Treat array as pointer-to-element for compatibility checks.
    ia = { kind = "pointer", element = ia.element, element_size = ia.element_size,
           is_void_element = (mana.static_type_info(ia.element) or {}).kind == "void" }
  end
  if ib.kind == "array" and ib.element then
    ib = { kind = "pointer", element = ib.element, element_size = ib.element_size,
           is_void_element = (mana.static_type_info(ib.element) or {}).kind == "void" }
  end
  if typeinfo_is_void_pointer(ia) or typeinfo_is_void_pointer(ib) then
    return true
  end
  -- Same element type: compare CType identity when available.
  if ia.element and ib.element then
    if ia.element == ib.element then return true end
    -- Fallback: compare kind + element_size + size of the element types.
    local ea = mana.static_type_info(ia.element)
    local eb = mana.static_type_info(ib.element)
    if ea and eb and ea.kind == eb.kind and ea.size == eb.size
       and ea.element_size == eb.element_size then
      return true
    end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- 64-bit scalar integer ops via mana.int64* / mana.uint64*
--
-- Lua numbers lose integer precision beyond 2^53.  Full-range arithmetic,
-- comparison and bitwise ops are delegated to the native helpers.  Native
-- mana.int64* / mana.uint64* accept only matching 64-bit integer cdata
-- (no Lua numbers).  This layer:
--   * classifies operands (int64 / uint64 / exact Lua number),
--   * applies LuaJIT promotion (any uint64_t forces the unsigned family),
--   * boxes Lua numbers into int64_t / uint64_t cdata,
--   * converts between signed/unsigned via bit_cast/int_cast as needed,
--   * dispatches to the matching mana.int64* / mana.uint64* function.
--
-- There is no pure-Lua limb fallback.
-- ---------------------------------------------------------------------------

-- Cached ctypes (resolved lazily so the default namespace is ready).
local _ct_int64, _ct_uint64
local function ct_int64()
  if not _ct_int64 then _ct_int64 = resolve_ctype("int64_t") end
  return _ct_int64
end
local function ct_uint64()
  if not _ct_uint64 then _ct_uint64 = resolve_ctype("uint64_t") end
  return _ct_uint64
end

-- Classify a value: returns "i64", "u64", "number", or nil (not usable).
local function classify64(x)
  if type(x) == "number" then
    return "number"
  end
  if not is_cdata(x) then return nil end
  local info = typeinfo_of_cdata(x)
  if not info or info.kind ~= "int" or info.size ~= 8 then return nil end
  local ik = info.int_kind
  if ik == "unsigned long long" or ik == "unsigned long" then
    return "u64"
  end
  if ik == "long long" or ik == "long" then
    return "i64"
  end
  -- Fallback: treat any 8-byte integer as signed.
  return "i64"
end

-- Convert operand to int64_t cdata as required by mana.int64*.
-- Lua numbers and uint64 cdata are boxed / bit_cast; native helpers no
-- longer accept plain Lua numbers.
local function to_native_i64_operand(x)
  local kind = classify64(x)
  if kind == "i64" then
    return x
  elseif kind == "number" then
    local ok, r = pcall(mana.int_cast, ct_int64(), x)
    if ok and r ~= nil then return r end
    return nil
  elseif kind == "u64" then
    local ok, r = pcall(mana.bit_cast, ct_int64(), x)
    if ok and r ~= nil then return r end
    local ok2, r2 = pcall(mana.int_cast, ct_int64(), x)
    if ok2 and r2 ~= nil then return r2 end
    return nil
  end
  return nil
end

-- Convert operand to uint64_t cdata as required by mana.uint64*.
-- Lua numbers and int64 cdata are boxed / bit_cast; native helpers no
-- longer accept plain Lua numbers.
local function to_native_u64_operand(x)
  local kind = classify64(x)
  if kind == "u64" then
    return x
  elseif kind == "number" then
    if type(x) == "number" and x < 0 then
      -- Reinterpret negative Lua number as unsigned via int64 then bit_cast.
      local ok, i = pcall(mana.int_cast, ct_int64(), x)
      if ok and i ~= nil then
        local ok2, u = pcall(mana.bit_cast, ct_uint64(), i)
        if ok2 and u ~= nil then return u end
      end
      return nil
    end
    local ok, r = pcall(mana.int_cast, ct_uint64(), x)
    if ok and r ~= nil then return r end
    return nil
  elseif kind == "i64" then
    local ok, r = pcall(mana.bit_cast, ct_uint64(), x)
    if ok and r ~= nil then return r end
    local ok2, r2 = pcall(mana.int_cast, ct_uint64(), x)
    if ok2 and r2 ~= nil then return r2 end
    return nil
  end
  return nil
end

-- Op name -> native function name suffix (shared by int64 / uint64 families).
local native_arith_ops = {
  add = "add", sub = "sub", mul = "mul", div = "div", mod = "mod",
  unm = "unm", pow = "pow",
  band = "band", bor = "bor", bxor = "bxor", bnot = "bnot",
  shl = "shl", shr = "shr",
}
local native_cmp_ops = {
  eq = "eq", lt = "lt", le = "le",
}

local function try_native_arith(op, a, b, unsigned)
  local suffix = native_arith_ops[op]
  if not suffix then return nil end

  if unsigned then
    local fn = mana["uint64" .. suffix]
    if type(fn) ~= "function" then return nil end
    if op == "unm" or op == "bnot" then
      -- LuaJIT-style: unary minus on integer cdata yields a signed result.
      if op == "unm" and type(mana.int64_unm) == "function" then
        local aa = to_native_i64_operand(a)
        if aa == nil then return nil end
        local ok, r = pcall(mana.int64_unm, aa)
        if ok then return r end
        return nil
      end
      local aa = to_native_u64_operand(a)
      if aa == nil then return nil end
      local ok, r = pcall(fn, aa)
      if not ok then return nil end
      if op == "unm" then
        local ok2, s = pcall(mana.bit_cast, ct_int64(), r)
        if ok2 then return s end
      end
      return r
    end
    local aa = to_native_u64_operand(a)
    local bb = to_native_u64_operand(b)
    if aa == nil or bb == nil then return nil end
    local ok, r = pcall(fn, aa, bb)
    if ok then return r end
    return nil
  else
    local fn = mana["int64" .. suffix]
    if type(fn) ~= "function" then return nil end
    if op == "unm" or op == "bnot" then
      local aa = to_native_i64_operand(a)
      if aa == nil then return nil end
      local ok, r = pcall(fn, aa)
      if ok then return r end
      return nil
    end
    local aa = to_native_i64_operand(a)
    local bb = to_native_i64_operand(b)
    if aa == nil or bb == nil then return nil end
    local ok, r = pcall(fn, aa, bb)
    if ok then return r end
    return nil
  end
end

local function try_native_cmp(op, a, b, unsigned)
  local suffix = native_cmp_ops[op]
  if not suffix then return nil end
  if unsigned then
    local fn = mana["uint64" .. suffix]
    if type(fn) ~= "function" then return nil end
    local aa = to_native_u64_operand(a)
    local bb = to_native_u64_operand(b)
    if aa == nil or bb == nil then return nil end
    local ok, r = pcall(fn, aa, bb)
    if ok and type(r) == "boolean" then return r end
    return nil
  else
    local fn = mana["int64" .. suffix]
    if type(fn) ~= "function" then return nil end
    local aa = to_native_i64_operand(a)
    local bb = to_native_i64_operand(b)
    if aa == nil or bb == nil then return nil end
    local ok, r = pcall(fn, aa, bb)
    if ok and type(r) == "boolean" then return r end
    return nil
  end
end

local function scalar_arith(op, a, b)
  -- Dispatch to mana.int64* / mana.uint64*.  No pure-Lua limb fallback.
  -- Promotion follows LuaJIT: any uint64_t operand forces unsigned
  -- (wrap-modulo-2^64) arithmetic; otherwise signed two's-complement.

  local a_kind = classify64(a)
  if a_kind == nil then return nil end

  if op == "unm" or op == "bnot" then
    local a_unsigned = (a_kind == "u64")
    return try_native_arith(op, a, nil, a_unsigned)
  end

  local b_kind = classify64(b)
  if b_kind == nil then return nil end
  local unsigned = (a_kind == "u64") or (b_kind == "u64")

  if not native_arith_ops[op] then return nil end
  return try_native_arith(op, a, b, unsigned)
end

-- Full-range comparison for 64-bit integers via mana.int64_eq/lt/le and
-- mana.uint64_eq/lt/le.  Promotion: any uint64_t forces unsigned comparison.
local function scalar_cmp(op, a, b)
  local a_kind = classify64(a)
  if a_kind == nil then return nil end
  local b_kind = classify64(b)
  if b_kind == nil then return nil end
  local unsigned = (a_kind == "u64") or (b_kind == "u64")
  return try_native_cmp(op, a, b, unsigned)
end

local function pointer_arith(op, a, b)
  -- a is expected to be a pointer/array cdata. Decay arrays first so
  -- address extraction and element size use the pointer view.
  -- Native mana helpers do not array-decay; that stays a lj-layer concern.
  if typeinfo_is_array(typeinfo_of_cdata(a)) then
    a = maybe_decay_array(a)
  end

  if op == "add" then
    return mana.ptr_add(a, b)
  elseif op == "sub" then
    if is_cdata(b) then
      -- pointer - pointer -> element difference (Lua number).
      if typeinfo_is_array(typeinfo_of_cdata(b)) then
        b = maybe_decay_array(b)
      end
      if not pointer_types_compatible_for_sub(a, b) then
        error("attempt to subtract incompatible pointers", 2)
      end
      return mana.ptr_diff(a, b)
    else
      return mana.ptr_sub(a, b)
    end
  end
  error("attempt to perform arithmetic on incompatible cdata", 2)
end

-- Install operator sugar via mana's predicate-based global metatype so that
-- *every* cdata (including those created by mana itself) receives the sugar.
--
-- Global sugar metatable.
local global_sugar_mt = {
  -- Route function-pointer / function cdata calls through lj.call so that
  -- array decay, plain-Lua boxing, and vararg promotions apply even when
  -- the user writes fn(...) instead of ffi.call(fn, ...).  When mana's own
  -- userdata __call takes precedence over metakind, callers must still use
  -- lj.call explicitly (see Limitations).
  __call = function(self, ...)
    return lj.call(self, ...)
  end,
  __index = function(self, k)
    if type(k) == "number" or type(k) == "string" then
      return cdata_get(self, k)
    end
  end,
  __newindex = function(self, k, v)
    if type(k) ~= "number" and type(k) ~= "string" then return end
    local self_ct = mana.type_of(self) or nil
    local info = self_ct and ctype_info(self_ct)
    local dest_ct = nil
    if info and info.fields and type(k) == "string" then
      for _, f in ipairs(info.fields) do
        if f.name == k and f.type then dest_ct = f.type; break end
      end
    elseif info and (info.kind == "array" or info.kind == "vector" or info.kind == "pointer") and info.element then
      dest_ct = info.element
    end
    -- Resolve field ctype from the live child when typeinfo lacks it.
    if dest_ct == nil then
      local ok, field = pcall(cdata_get_raw, self, k)
      if ok and is_cdata(field) then
        dest_ct = mana.type_of(field)
      end
    end
    local prepared = store_converted(dest_ct, v)
    local boxed = box_for_store(dest_ct, prepared)

    local kind = info and info.kind
    if type(k) == "number" then
      if kind == "array" then
        mana.arr_new_index(self, k, boxed)
        return
      elseif kind == "vector" then
        mana.vec_new_index(self, k, boxed)
        return
      elseif kind == "pointer" then
        if k == 0 then
          mana.ptr_new_deref(self, boxed)
        else
          -- *(p + k) = value
          local ok, elem = pcall(cdata_get_raw, self, k)
          if ok and is_cdata(elem) then
            mana.ptr_new_deref(mana.address_of(elem), boxed)
          else
            error("cdata __newindex: cannot write pointer element", 2)
          end
        end
        return
      end
    elseif type(k) == "string" then
      if kind == "struct" then
        mana.struct_new_index(self, k, boxed)
        return
      elseif kind == "union" then
        mana.union_new_index(self, k, boxed)
        return
      end
    end
    -- Fallback: write through a child view
    local field = cdata_get_raw(self, k)
    if is_cdata(field) then
      mana.ptr_new_deref(mana.address_of(field), boxed)
    else
      error("cdata __newindex: unsupported destination", 2)
    end
  end,
  __len = function(self)
    -- Prefer runtime_type_info on the cdata object (runtime VLA length).
    local ok, info = pcall(mana.runtime_type_info, self)
    if ok and type(info) == "table" then
      if (info.kind == "array" or info.kind == "vector") and info.length ~= nil then
        return info.length
      end
      if info.size and info.element_size and info.element_size > 0 then
        return math.floor(info.size / info.element_size)
      end
    end
    local ok, sz = pcall(mana.runtime_size_of, self)
    if ok and type(sz) == "number" then
      local es = cdata_element_size(self)
      if es > 0 then return math.floor(sz / es) end
    end
    error("cannot determine length of cdata", 2)
  end,
  __eq = function(a, b)
    local r = scalar_cmp("eq", a, b)
    if r ~= nil then return r end
    -- LuaJIT: NULL cdata compares equal to nil
    if a == nil or b == nil then
      local other = (a == nil) and b or a
      if is_cdata(other) then
        local ok, addr = pcall(cdata_addr, other)
        if ok then return addr == 0 end
        return false
      end
      return a == b
    end
    if is_cdata(a) and is_cdata(b) then
      local ok, r = pcall(mana.ptr_eq, a, b)
      if ok then return r end
      local ok1, addr1 = pcall(cdata_addr, a)
      local ok2, addr2 = pcall(cdata_addr, b)
      if ok1 and ok2 then return addr1 == addr2 end
      local ok3, va = pcall(unwrap, a)
      local ok4, vb = pcall(unwrap, b)
      if ok3 and ok4 then return va == vb end
    elseif is_cdata(a) and type(b) == "number" then
      local ok, va = pcall(unwrap, a)
      if ok then return va == b end
    elseif is_cdata(b) and type(a) == "number" then
      local ok, vb = pcall(unwrap, b)
      if ok then return a == vb end
    end
    return false
  end,
  __lt = function(a, b)
    local r = scalar_cmp("lt", a, b)
    if r ~= nil then return r end
    if is_cdata(a) and is_cdata(b) then
      local ok, r = pcall(mana.ptr_lt, a, b)
      if ok then return r end
    end
    local ok1, addr1 = pcall(cdata_addr, a)
    local ok2, addr2 = pcall(cdata_addr, b)
    if ok1 and ok2 then return addr1 < addr2 end
    local va, vb
    if is_cdata(a) then
      local ok, v = pcall(unwrap, a); if ok then va = v end
    else va = a end
    if is_cdata(b) then
      local ok, v = pcall(unwrap, b); if ok then vb = v end
    else vb = b end
    if type(va) == "number" and type(vb) == "number" then
      return va < vb
    end
    error("attempt to compare incompatible cdata", 2)
  end,
  __le = function(a, b)
    local r = scalar_cmp("le", a, b)
    if r ~= nil then return r end
    if is_cdata(a) and is_cdata(b) then
      local ok, r = pcall(mana.ptr_le, a, b)
      if ok then return r end
    end
    local ok1, addr1 = pcall(cdata_addr, a)
    local ok2, addr2 = pcall(cdata_addr, b)
    if ok1 and ok2 then return addr1 <= addr2 end
    local va, vb
    if is_cdata(a) then
      local ok, v = pcall(unwrap, a); if ok then va = v end
    else va = a end
    if is_cdata(b) then
      local ok, v = pcall(unwrap, b); if ok then vb = v end
    else vb = b end
    if type(va) == "number" and type(vb) == "number" then
      return va <= vb
    end
    error("attempt to compare incompatible cdata", 2)
  end,
  __add = function(a, b)
    local r = vector_arith("add", a, b)
    if r ~= nil then return r end
    r = scalar_arith("add", a, b)
    if r ~= nil then return r end
    error("attempt to add incompatible cdata", 2)
  end,
  __sub = function(a, b)
    local r = vector_arith("sub", a, b)
    if r ~= nil then return r end
    r = scalar_arith("sub", a, b)
    if r ~= nil then return r end
    error("attempt to subtract incompatible cdata", 2)
  end,
  __mul = function(a, b)
    local r = vector_arith("mul", a, b)
    if r ~= nil then return r end
    r = scalar_arith("mul", a, b)
    if r ~= nil then return r end
    error("attempt to multiply incompatible cdata", 2)
  end,
  __div = function(a, b)
    local r = vector_arith("div", a, b)
    if r ~= nil then return r end
    r = scalar_arith("div", a, b)
    if r ~= nil then return r end
    error("attempt to divide incompatible cdata", 2)
  end,
  __mod = function(a, b)
    local r = vector_arith("mod", a, b)
    if r ~= nil then return r end
    r = scalar_arith("mod", a, b)
    if r ~= nil then return r end
    error("attempt to modulo incompatible cdata", 2)
  end,
  __unm = function(a)
    local r = vector_arith("unm", a)
    if r ~= nil then return r end
    r = scalar_arith("unm", a)
    if r ~= nil then return r end
    error("attempt to negate incompatible cdata", 2)
  end,
  __pow = function(a, b)
    local r = vector_arith("pow", a, b)
    if r ~= nil then return r end
    r = scalar_arith("pow", a, b)
    if r ~= nil then return r end
    error("attempt to power incompatible cdata", 2)
  end,
  __band = function(a, b)
    local r = vector_arith("band", a, b)
    if r ~= nil then return r end
    r = scalar_arith("band", a, b)
    if r ~= nil then return r end
    error("attempt to bitwise-and incompatible cdata", 2)
  end,
  __bor = function(a, b)
    local r = vector_arith("bor", a, b)
    if r ~= nil then return r end
    r = scalar_arith("bor", a, b)
    if r ~= nil then return r end
    error("attempt to bitwise-or incompatible cdata", 2)
  end,
  __bxor = function(a, b)
    local r = vector_arith("bxor", a, b)
    if r ~= nil then return r end
    r = scalar_arith("bxor", a, b)
    if r ~= nil then return r end
    error("attempt to bitwise-xor incompatible cdata", 2)
  end,
  __bnot = function(a)
    local r = vector_arith("bnot", a)
    if r ~= nil then return r end
    r = scalar_arith("bnot", a)
    if r ~= nil then return r end
    error("attempt to bitwise-not incompatible cdata", 2)
  end,
  __shl = function(a, b)
    local r = vector_arith("shl", a, b)
    if r ~= nil then return r end
    r = scalar_arith("shl", a, b)
    if r ~= nil then return r end
    error("attempt to left-shift incompatible cdata", 2)
  end,
  __shr = function(a, b)
    local r = vector_arith("shr", a, b)
    if r ~= nil then return r end
    r = scalar_arith("shr", a, b)
    if r ~= nil then return r end
    error("attempt to right-shift incompatible cdata", 2)
  end,
  -- __tostring is intentionally omitted: leave it to mana's CData.__tostring
  -- (formatCDataString), which produces LuaJIT-style "cdata<T>: ..." strings.
  -- A sugar __tostring here would override that via metakind.
}

mana.metakind(function() return true end, global_sugar_mt)

-- Module export

-- Compatibility table is self-contained; unwrapped mana APIs are available
-- via lj._mana (or the original global ffi), not via automatic __index fallthrough.

-- LuaJIT patches tonumber() to accept scalar cdata (int/float/enum/bool).
-- mana cdata is userdata, so stock tonumber returns nil.  Install a
-- compatible wrapper for the lifetime of this process.
do
  local orig_tonumber = tonumber
  local function lj_tonumber(x, base)
    if base ~= nil then
      return orig_tonumber(x, base)
    end
    if x == nil then return nil end
    if is_cdata(x) then
      local ok, u = pcall(unwrap, x)
      if ok and (type(u) == "number" or type(u) == "boolean") then
        if type(u) == "boolean" then return u and 1 or 0 end
        return u
      end
      -- non-scalar cdata: LuaJIT tonumber returns nil
      return nil
    end
    return orig_tonumber(x)
  end
  _G.tonumber = lj_tonumber
  lj.tonumber = lj_tonumber
end

-- Public NULL test (LuaJIT: ptr == nil; stock Lua cannot emulate that for userdata).
lj.isnull = is_null_pointer

-- Explicit null pointer sentinel (void *).  Prefer lj.NULL / ffi.NULL over
-- bare Lua nil when writing or casting null pointers; mana rejects nil in
-- ptr_new_deref / ptr_cast / cFromLua / *newindex.  to_cdata / prepare_store_value
-- still map nil to this sentinel for LuaJIT source compatibility.
lj.NULL = mana.NULL

return lj
