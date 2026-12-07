# mana Documentation

A Docker Engine scheduler written for Teal (and Lua) wizards.

This document is the user-facing reference for mana. It explains how to write configurations, how the dual-context (build / run) model works, how tasks are scheduled, how logging behaves, and how the embedded FFI differs from the familiar LuaJIT FFI.

mana is still in active development (0.1.0 alpha). Expect breaking changes. API surface described here matches commit `6a8f6d7`

---

## 1. Introduction

mana lets you describe Docker-related work (and arbitrary side work) as a directed acyclic graph of tasks written in Lua or Teal. The tool evaluates your script in two distinct phases:

- **Build context** - declare tasks, their dependencies, mutexes and any static data.
- **Run context** - the declared tasks execute concurrently; each runs in its own thread and its own Lua state.

Core principles:

- **Asynchronicity** - tasks run concurrently by default.
- **User control** - you decide ordering, synchronisation and resource lifetimes; mana does not hide control flow.
- **Explicitness** - especially visible in the FFI, which deliberately avoids LuaJIT-style syntactic sugar and silent conversions.

The project targets Linux only.

---

## 2. Quick Start

A minimal configuration that talks to the Docker Engine and prints a greeting:

```lua
function run:printPlatformAndSayHello(outputs, build_data)
    io.stderr:write(outputs.get_docker_version[1].Platform.Name .. "\n")
    io.stderr:write("Hello world !\n")
end

function build:hello()
    newDockerRestTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    newCustomTask("hello", run.printPlatformAndSayHello, nil)
    taskDependsOn("hello", "get_docker_version")
end
```

Save the file as `mana.lua` in the current working directory, then run:

```
mana hello
```

A **rule** is the name of the `build:` function you want to start from (here `hello`). Dependencies are resolved automatically; independent tasks may run in parallel.

### How to run

```
mana [options] rule [rule-arguments]
```

Current options (see also `mana -h`):

| Flag            | Meaning                  |
|-----------------|--------------------------|
| `-h`, `--help`  | Print help and exit     |
| `-V`, `--version` | Print version and exit |

There is currently **no** flag to select a different configuration file or to change the log level. The configuration file is always read from the current working directory and must be named `mana.lua` (Teal support is planned but not yet wired into the loader).

Rule arguments (anything after the rule name) are pushed into the global `arg` table available in the build context.

---

## 3. Configuration

mana accepts two configuration languages:

- **Lua** - maximum flexibility, concise, dynamic.
- **Teal** - static typing, better readability for larger or shared code bases (support is planned; currently the loader expects a Lua file).

If you prioritise writing speed and experimentation, choose Lua. If you prioritise long-term readability and catch errors early, choose Teal once the loader supports it.

The entry point is a set of functions named `build:<rule>`. The rule given on the command line selects which `build:` function is executed first. From that function you declare the whole task graph.

Globals installed for every script:

- `arg` - table of rule arguments passed on the command line.
- `JSON_NULL` - sentinel representing a JSON null (distinct from Lua `nil`).
- `JSON_EMPTY_OBJECT` - empty table tagged so that it is serialised as a JSON object `{}` rather than an array `[]`.

---

## 4. Build Context vs Run Context

### Build context

Only the `build:<rule>` functions (and anything they call) run in the build context. Here you:

- declare tasks (`newCustomTask`, `newDockerRestTask`, `newDockerBuildkitTask`),
- express ordering with `taskDependsOn`,
- create named mutexes with `newMutex`,
- prepare any static data that will be handed to run-time tasks,
- load dynamic libraries with `ffi.load` / `ffi.bind` (recommended only here).

No Docker work and no side-effecting I/O that depends on task results should happen here; the build phase is purely declarative. Calling a run-only API from the build context raises a structured error.

### Run context

Only the `run:<name>` functions that were registered as custom tasks by the selected rule execute in the run context. Characteristics:

- each task receives its own OS thread and its own Lua stack,
- direct Docker requests are allowed (`dockerRest`, `dockerBuildkit`),
- tasks that have no dependency relationship may run concurrently,
- the only safe way to share mutable global state is through the mutex API (or by making the dependency graph sequential).

Calling a build-only API from the run context raises a structured error.

### Shared mutable state

Globals that are written by one task and read by another are race-prone. Two approaches exist:

1. Force sequential execution with `taskDependsOn` (simple but reduces parallelism).
2. Protect the critical section with a mutex:

```lua
-- build context
newMutex("accessMessage")

-- run context (inside a custom task)
lockMutex("accessMessage")
-- read / write the shared value
unlockMutex("accessMessage")
```

`newMutex` is legal only in the build context; `lockMutex` / `unlockMutex` are legal only in the run context.

---

## 5. Logging

mana uses a strict severity ladder for messages emitted by the runtime:

| Level    | Meaning |
|----------|---------|
| verbose  | Internal debug detail. |
| debug    | Internal step or success. |
| note     | User-visible step. |
| info     | User-visible success. |
| warning  | An error occurred but execution continues; you can usually fix it. |
| error    | A reproducible error that stops execution; you can usually fix it. |
| fatal    | An unreproducible internal error; open an issue. |

Process exit codes:

- `0` - success (or a non-fatal warning),
- `1` - reproducible error (user/script problem),
- `2` - fatal / internal error,
- `3` - clean early exit after `--help` / `--version`.

There is currently no command-line flag to filter log levels. Fatal messages indicate a bug in mana itself; please open an issue at https://github.com/tiawl/mana/issues.

Structured errors raised into Lua appear as an `err` userdata that carries source location and details. If the error escapes back to Zig it is printed and the process exits with code 1.

---

## 6. Tasks & Scheduling

Tasks form a DAG. A task becomes runnable only after all of its dependencies have completed successfully.

- `newCustomTask(name, fn, build_data)` - arbitrary Lua function.
- `newDockerRestTask(name, api_version, path, method, body)` - HTTP call against the Docker Engine API.
- `newDockerBuildkitTask(name, api_version, context, tag, body)` - BuildKit image build (context directory, image tag, optional parameters object).
- `taskDependsOn(child, parent)` - edge in the graph (`child` waits for `parent`).

Each custom task receives two arguments:

- `outputs` - a table of results produced by the tasks it depends on,
- `build_data` - the (immutable) value that was supplied at declaration time (or `nil`).

**Return values.** Return a table from a custom task if later tasks need to consume its results. Docker REST tasks automatically publish the decoded JSON response under the task's name. The response is wrapped in a one-element array for uniformity, so you normally read `outputs.<task_name>[1]`.

Because every task owns a private Lua state, local variables never race. Only deliberately shared globals (or external resources) need protection.

---

## 7. Docker Integration

mana speaks the Docker Engine HTTP API directly. The helper `newDockerRestTask` constructs a task that performs a single request and stores the JSON response under the task's name in the `outputs` table of every dependent task.

Typical pattern:

```lua
newDockerRestTask("get_docker_version", "v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
taskDependsOn("my_follow_up", "get_docker_version")
```

Inside the follow-up task you read `outputs.get_docker_version[1]` (the response is wrapped in a one-element array).

API version strings must be of the form `vMAJOR.MINOR` (e.g. `v1.56`).

All Docker interaction is asynchronous with respect to other tasks; a long-running container operation does not block unrelated work.

BuildKit builds are declared the same way. The `context` argument is a path to a build context directory; `tag` is the image name to produce; `body` is a JSON object of extra parameters (use `JSON_EMPTY_OBJECT` when none are needed):

```lua
newDockerBuildkitTask("build_base", "v1.56", "./dockerfiles/base", "base:latest", JSON_EMPTY_OBJECT)
```

Inside a custom task you can also issue Docker calls directly with the run-context helpers `dockerRest` and `dockerBuildkit`. These perform the request immediately and return the decoded response (they do not declare a named task in the DAG):

```lua
function run:printPlatformAndSayHello(outputs, build_data)
    local version = dockerRest("v1.56", "/version", "GET", JSON_EMPTY_OBJECT)
    io.stderr:write(version[1].Platform.Name .. "\n")
end

function build:hello()
    newCustomTask("hello", run.printPlatformAndSayHello, nil)
end
```

---

## 8. Foreign Function Interface (FFI)

mana embeds its own FFI. It is deliberately lower-level and more explicit than the LuaJIT FFI.

### Design goals

- No hidden control flow, no array decay, no default argument promotions, no silent integer/bool conversions.
- The API stays as close as possible to the underlying C types and calling convention.
- Comfort features (sugar, automatic casts, `ffi.new`, overloaded initialisers, ...) are omitted so that users can re-implement exactly the subset they need.
- Call arguments and field/element writes (`*_new_index`, `ptr_new_deref`) accept **only CData values**. Box scalars with `ffi.int_cast` / `ffi.float_cast` / `ffi.cdata` (or the typed helpers) before writing; use `*_from_table` constructors when building aggregates from Lua tables.

You will feel closer to a thin C binding than to the LuaJIT experience. The benefit is predictability: what you write is what the machine does.

### Differences from LuaJIT FFI

Differences between both APIs are numerous. It is not useful to list them all. Treat the mana FFI as a completely different API. If you already know the LuaJIT FFI, a LuaJIT-compatibility layer that rebuilds familiar sugar on top of mana's explicit API is provided by `lj.lua`. Gaps remain between that compatibility layer and the original LuaJIT FFI (see the `Limitations` header at the top of `lj.lua`).

### Basic workflow

```lua
ffi.namespace("libc")
ffi.cdef("libc", [[
  int abs(int x);
  size_t strlen(const char *s);
  void *malloc(size_t size);
  void free(void *ptr);
]])
ffi.bind("libc")

-- obtain a ctype
local int_t = ffi.ctype("libc", "int")

-- allocate zero-filled cdata, then box a scalar value
local x = ffi.int_cast(int_t, -42)

-- or allocate and write through a pointer view (value must be cdata):
--   local x = ffi.cdata(int_t)
--   ffi.ptr_new_deref(ffi.address_of(x), ffi.int_cast(int_t, -42))

-- call (every argument must already be cdata)
local r = ffi.call(ffi.C.libc.abs, x)
print(ffi.number_from_int(r))  -- 42
```

Aggregates are built with the dedicated `*_from_table` constructors, and fields or elements are written with the dedicated `*_new_index` helpers. **The value argument must already be CData** (plain Lua numbers, strings, and tables are rejected with `Ffi*ValueExpectedCData`; box scalars with `ffi.int_cast` / `ffi.float_cast` / `ffi.cdata`, and nested aggregates with `struct_from_table` / `arr_from_table` / ...):

```lua
local point_t = ffi.ctype("types", "struct point2")  -- after a matching cdef
local int32_t = ffi.ctype("types", "int32_t")
local float_t = ffi.ctype("types", "float")
local p = ffi.struct_from_table(point_t, { x = 10, y = -20 })
ffi.struct_new_index(p, "x", ffi.int_cast(int32_t, 99))

local int4_t = ffi.ctype("types", "int32_t[4]")
local a = ffi.arr_from_table(int4_t, { 1, 2, 3, 4 })
ffi.arr_new_index(a, 0, ffi.int_cast(int32_t, 42))

-- float / union fields: box with float_cast (or int_cast for the integer view)
local u = ffi.cdata(ffi.ctype("types", "union i32f32"))
ffi.union_new_index(u, "f", ffi.float_cast(float_t, 2.0))
ffi.union_new_index(u, "i", ffi.int_cast(int32_t, 0x3F800000))  -- bit pattern of 1.0f

-- nested aggregate fields: pass a struct/array cdata, not a Lua table
local rect_t = ffi.ctype("types", "struct rect")
local r = ffi.cdata(rect_t)
ffi.struct_new_index(r, "origin", ffi.struct_from_table(point_t, { x = 7, y = 8 }))
```

### Core concepts

- `ffi.ctype(ns, decl)` - parse a C type declaration, return a `CType` handle.
- `ffi.cdata(ct [, nelem])` - allocate zero-filled storage. Fixed types take no initializer. Incomplete arrays (`T[]`) and flexible-array structs (VLS) take a non-negative `nelem` that sizes the runtime length.
- `ffi.int_cast` / `ffi.float_cast` / string boxing helpers - box scalars into cdata. `int_cast` accepts a Lua number, boolean, or int/bool CData; `float_cast` accepts a Lua number or float CData. Required before `*_new_index` / `ptr_new_deref` writes (and before `ffi.call` arguments). Related converters: `enum_from_int` / `float_from_int` take int/bool CData only; `int_from_float` takes float CData only; `ptr_from_int` takes integer CData only. Read C strings back with `ffi.string_from_arr` / `ffi.string_from_ptr`.
- `ffi.NULL` - the explicit null pointer sentinel (a `void *` cdata whose address is null). Lua `nil` is **not** accepted as a null pointer; pass `ffi.NULL` (or `ffi.ptr_cast(ptr_ct, ffi.NULL)` for a typed null).
- `ffi.struct_from_table` / `ffi.union_from_table` / `ffi.arr_from_table` / `ffi.vec_from_table` - allocate an aggregate and initialise it from a Lua table. Use these when you need a table-shaped initializer.
- `ffi.struct_new_index` / `ffi.union_new_index` / `ffi.arr_new_index` / `ffi.vec_new_index` - write a field or element of an existing aggregate; the value must be CData (integer/float/pointer/aggregate cdata as appropriate).
- `ffi.ptr_new_deref(ptr, cd)` - store through a pointer cdata (`*ptr = cd`); `cd` must be CData. For an existing scalar cdata `x`, use `ffi.ptr_new_deref(ffi.address_of(x), boxed_value)`.
- `ffi.struct_index` / `ffi.union_index` / `ffi.arr_index` / `ffi.vec_index` / `ffi.ptr_deref` - read a field, element, or pointed-to value as cdata.
- `ffi.table_from_struct` / `ffi.table_from_union` / `ffi.table_from_arr` / `ffi.table_from_vec` - convert aggregate cdata back to a Lua table.
- `ffi.number_from_int(cd)` - convert a scalar int/bool CData into a Lua number/integer.
- `ffi.number_from_float(cd)` - convert a scalar float CData into a Lua number.
- `ffi.bool_from_int(cd)` - convert a scalar int (0/1) or bool CData into a Lua boolean.
- `ffi.bool_from_float(cd)` - convert a scalar float CData that holds exactly 0.0 or 1.0 into a Lua boolean.
- `ffi.nil_from_nullptr(cd)` - convert a null pointer CData into Lua `nil`.
Aggregates are not converted here; use the `tablefrom*` helpers.
- `ffi.call(fn, ...)` - invoke a C function; every argument must already be cdata. Returns cdata for non-void results.

### Variable-length arrays (VLA)

Variable-length arrays use incomplete array types (`T[]`, not `T[?]`). The element count is supplied only at allocation time via `ffi.cdata`:

```lua
local vla_t = ffi.ctype("libc", "int[]")   -- incomplete array type
local n = 16
local arr = ffi.cdata(vla_t, n)            -- allocates n elements; length stored on the cdata
print(ffi.runtime_size_of(arr))                    -- 16 * sizeof(int)
print(ffi.static_size_of(vla_t))                  -- 0 (type is still incomplete)
local info = ffi.runtime_type_info(arr)
-- info.length reflects the runtime length for this cdata
```

Alternatively, `ffi.arr_from_table` on an incomplete array type sizes the array from the table length:

```lua
local arr = ffi.arr_from_table(vla_t, { 1, 2, 3, 4 })
```

Multi-dimensional incomplete outer dimensions work the same way:

```lua
local row_vla_t = ffi.ctype("libc", "int[][10]")  -- VLA of int[10]
local rows = ffi.cdata(row_vla_t, 3)              -- 3 rows
print(ffi.runtime_size_of(rows))                           -- 3 * 10 * sizeof(int)
print(#ffi.arr_index(rows, 0))                     -- 10 (inner fixed array)
print(ffi.runtime_size_of(ffi.arr_index(rows, 0)))          -- 10 * sizeof(int)
```

Fixed multi-dimensional arrays do not need a length argument:

```lua
local mat_t = ffi.ctype("libc", "uint8_t[4][8]")
local mat = ffi.cdata(mat_t)
print(ffi.runtime_size_of(mat))  -- 32
```

### Variable-length structs (VLS)

A struct whose last member is an incomplete array (`T data[]`) is allocated with the same `ffi.cdata(ctype, nelem)` form. `nelem` sizes the flexible tail:

```lua
ffi.cdef("ns", [[
  typedef struct {
    int len;
    int data[];
  } flex_t;
]])
local flex_t = ffi.ctype("ns", "flex_t")
local s = ffi.cdata(flex_t, 10)     -- prefix + 10 ints for data[]
print(ffi.runtime_size_of(s))               -- offset(data) + 10*sizeof(int)
print(ffi.static_size_of(flex_t))          -- prefix only (incomplete struct size)
local data = ffi.struct_index(s, "data")    -- incomplete array view with runtime length
print(ffi.runtime_type_info(s).flex_length) -- 10
```

A fixed-size array whose length is only known at runtime can still be expressed by building the declaration string:

```lua
local n = 16
local arr_t = ffi.ctype("libc", "int[" .. tostring(n) .. "]")
local arr = ffi.cdata(arr_t)  -- fixed type; no nelem argument
```

### Metatypes (`ffi.metatype` / `ffi.metakind` / `ffi.clear_metatype`)

Associate a Lua metatable with cdata so that metamethods (`__index`, `__tostring`, arithmetic operators, ...) can be defined in Lua.

```lua
local Point = ffi.ctype("libc", "struct Point")
-- exact type
ffi.metatype(Point, {
  __tostring = function(p)
    return string.format("Point(%d, %d)", ffi.struct_index(p, "x"), ffi.struct_index(p, "y"))
  end,
})

-- clear exact association
ffi.clear_metatype(Point)

-- predicate: every matching type (first-match-wins after exact CType metatable)
ffi.metakind(function(ct) return true end, {
  __tostring = function(cd) return "cdata" end,
})
ffi.metakind(function(ct)
  return ffi.static_type_info(ct).kind == "pointer"
end, { __tostring = function(cd) return "ptr" end })
```

A metatype may define `__gc`. When a cdata is collected and has **no** per-object finalizer from `ffi.gc`, the runtime looks up `__gc` on the exact CType metatable (then predicates) and calls it with the cdata as its single argument. This is the type-level counterpart of `ffi.gc`.

### Finalisers (`ffi.gc` / `ffi.clear_gc`)

```lua
local p = ffi.gc(ffi.C.libc.malloc(n), ffi.C.libc.free)
```

`ffi.gc(cdata, finalizer)` associates a **C** function or function-pointer cdata finalizer with a cdata object and returns the same cdata. Lua functions are not accepted; convert them with `ffi.callback` first. Use `ffi.clear_gc(p)` to clear an existing association, e.g. before an explicit free.

**Precedence:** if a cdata has a per-object `ffi.gc` finalizer, that runs exclusively and the metatype `__gc` is skipped for that instance. Otherwise the metatype `__gc` (exact or predicate) is used when present.

### Vararg functions

Calling a C function declared with a trailing `...` is supported. Every argument (fixed and variadic) must be a cdata. Aggregates are rejected; pass their address with `ffi.address_of` if needed. Narrow integers, `float` and `bool` are **not** silently widened - create the exact type the callee expects:

```lua
ffi.namespace("libc")
ffi.cdef("libc", [[ int printf(const char *fmt, ...); ]])
ffi.bind("libc")

local int_t = ffi.ctype("libc", "int")
local double_t = ffi.ctype("libc", "double")

local i = ffi.int_cast(int_t, 42)
local d = ffi.float_cast(double_t, 3.14)

local fmt = "%d %f\n"
local n = #fmt + 1
local char_arr = ffi.ctype("libc", "char[" .. tostring(n) .. "]")
local char_t = ffi.ctype("libc", "char")
local buf = ffi.cdata(char_arr)
for i = 1, #fmt do
  ffi.arr_new_index(buf, i - 1, ffi.int_cast(char_t, string.byte(fmt, i)))
end
ffi.arr_new_index(buf, #fmt, ffi.int_cast(char_t, 0))

ffi.call(ffi.C.libc.printf, ffi.address_of(buf), i, d)
```

### Limitations (current)

- Variadic callbacks are rejected.
- `va_list` / `__builtin_va_list` is a first-class type (`kind == "va_list"`).
  Obtain it with `ffi.ctype(ns, "va_list")` or via declarations that use stdarg.
  Callbacks and ordinary calls can receive/pass `va_list` cdata; the ABI object
  is copied into the callback arena when delivered to Lua. Full `va_arg` /
  `va_start` helpers are not yet exposed - pass the cdata through to C helpers
  such as `vsnprintf`.
- Recursive / mutually-recursive C types share internal type nodes. A `CType` userdata is a handle to a live node, not an independent deep copy. Consequently:
  - `ffi.metatype` applied to a type affects every cdata of that type,
  - two `CType` values that refer to the same node compare equal with `==`.
- Treat `CType` as an opaque handle.

---

## 9. Advanced Topics / Recipes

### Safe resource lifetimes

Because tasks run concurrently, any resource obtained from C (file descriptors, `malloc` blocks, library handles) must be released by the same task that acquired it, or protected by a mutex and a well-defined ownership protocol. Prefer `ffi.gc(ptr, finalizer)` so the Lua GC runs the finalizer when the cdata becomes unreachable. Explicit acquire/release remains valid when lifetimes cross task boundaries.

### Sharing data without races

Prefer returning values through the `outputs` table. When a true shared mutable cell is unavoidable, create a mutex in the build context and bracket every access.

### Teal configurations

Teal support is planned. Keep the same `build:` / `run:` naming convention. Once the loader is wired, the extra static checks will catch many of the classic "wrong type passed to FFI" mistakes early. At the present commit the loader only reads `mana.lua`.

---

## 10. Reference

### Build-context only

| Function | Purpose |
|----------|---------|
| `newCustomTask(name, fn, build_data)` | Declare a custom task |
| `newDockerRestTask(name, api_version, path, method, body)` | Declare a Docker REST task |
| `newDockerBuildkitTask(name, api_version, context, tag, body)` | Declare a BuildKit image-build task |
| `newMutex(name)` | Create a named mutex |
| `taskDependsOn(dependent, dependency)` | Add a dependency edge |
| `ffi.bind(ns)` | Bind a namespace to the process default symbol search (dlopen(null)) |
| `ffi.load(ns, path)` | Load a dynamic library from an explicit path into a previously declared namespace |

### Run-context only

| Function | Purpose |
|----------|---------|
| `dockerRest(api_version, path, method, body)` | Immediate Docker REST call |
| `dockerBuildkit(api_version, context, tag, body)` | Immediate BuildKit build |
| `lockMutex(name)` | Acquire a mutex |
| `unlockMutex(name)` | Release a mutex |

### Both contexts (selected)

Logging helpers (where exposed), the whole `ffi.*` surface (with the usual caveats about global state), and ordinary Lua standard libraries.

Selected `ffi.*` functions:

| Function | Purpose |
|----------|---------|
| `ffi.abi(param)` | Query ABI properties (`"32bit"`, `"64bit"`, `"le"`, `"be"`, `"fpu"`, `"softfp"`, `"hardfp"`, `"eabi"`, `"win"`) |
| `ffi.address_of(cd)` | Take the address of a cdata (no array decay) |
| `ffi.align_of(ct)` | Alignment in bytes |
| `ffi.arr_from_table(ct, tbl)` | Allocate an array cdata and initialise it from a Lua table |
| `ffi.arr_index(cd, index)` | Read an array element as cdata |
| `ffi.arr_new_index(cd, index, cd)` | Write an array element; `cd` must be CData (no plain Lua numbers/strings/tables) |
| `ffi.arr_splat(ct, scalar_cd)` | Allocate an array CData of type `ct` with every element set from scalar CData of the element type |
| `ffi.bit_cast(ct, cdata)` | Same-size bit reinterpret |
| `ffi.bool_from_int(cd)` | Convert scalar int(0/1)/bool cdata to a Lua boolean |
| `ffi.bool_from_float(cd)` | Convert scalar float (0.0/1.0) cdata to a Lua boolean |
| `ffi.call(fn, ...)` | Call a C function (all args must be cdata) |
| `ffi.callback(fn_ct, lua_fn)` | Create a C callback from a Lua function |
| `ffi.cdata(ct[, nelem])` | Allocate zero-filled cdata; for VLA (`T[]`) / VLS the optional `nelem` is the element count |
| `ffi.cdef(ns, decls)` | Parse C declarations into the namespace |
| `ffi.clear_gc(cd)` | Clear any per-object finalizer on a cdata |
| `ffi.clear_metatype(ct)` | Clear the exact CType metatable association |
| `ffi.ctype(ns, decl)` | Obtain a `CType` handle from a declaration string |
| `ffi.enum_from_int(enum_ct, value)` | Integer -> enum; `value` must be scalar int/bool CData (not a Lua number/boolean, not enum CData) |
| `ffi.float_cast(ct, value)` | Floating-point conversion; `value` is a Lua number or scalar float CData only; result is CData suitable for `*_new_index` / `ptr_new_deref` / `ffi.call` |
| `ffi.float_from_int(float_ct, value)` | Integer -> float; `value` must be scalar int/bool CData (not a Lua number/boolean, not enum CData) |
| `ffi.gc(cd, c_fn_cd)` | Associate a C function / function-pointer CData finalizer with a cdata |
| `ffi.int64_add(a, b)` | Signed 64-bit add (wrap); operands: matching `int64_t` / `long long` cdata only (no Lua numbers) |
| `ffi.int64_band(a, b)` | Signed 64-bit bitwise AND; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_bnot(a)` | Signed 64-bit bitwise NOT; operand: matching `int64_t` / `long long` cdata only |
| `ffi.int64_bor(a, b)` | Signed 64-bit bitwise OR; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_bxor(a, b)` | Signed 64-bit bitwise XOR; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_div(a, b)` | Signed 64-bit divide toward zero; error on divide-by-zero; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_eq(a, b)` | Signed 64-bit equality -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_le(a, b)` | Signed 64-bit less-or-equal -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_lt(a, b)` | Signed 64-bit less-than -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_mod(a, b)` | Signed 64-bit remainder (C99 sign-of-dividend); error on divide-by-zero; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_mul(a, b)` | Signed 64-bit multiply (wrap); operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_pow(a, b)` | Signed 64-bit integer power (wrap); error on negative exponent; operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_shl(a, b)` | Signed 64-bit left shift (count mod 64); operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_shr(a, b)` | Signed 64-bit arithmetic right shift (count mod 64); operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_sub(a, b)` | Signed 64-bit subtract (wrap); operands: matching `int64_t` / `long long` cdata only |
| `ffi.int64_unm(a)` | Signed 64-bit unary minus (wrap; `INT64_MIN` stays `INT64_MIN`); operand: matching `int64_t` / `long long` cdata only |
| `ffi.int_cast(ct, value)` | Integer / bool conversion; `value` is a Lua number, Lua boolean, or scalar int/bool CData (not enum CData); result is CData suitable for `*_new_index` / `ptr_new_deref` / `ffi.call` |
| `ffi.int_from_enum(enum_cd)` | Enum -> tag integer |
| `ffi.int_from_float(int_ct, value)` | Float -> integer; `value` must be scalar float CData (not a Lua number) |
| `ffi.int_from_ptr(int_ct, value)` | Pointer -> integer address |
| `ffi.is_cdata(x)` | Predicate: is `x` a CData userdata? |
| `ffi.is_ctype(x)` | Predicate: is `x` a CType userdata? |
| `ffi.metakind(pred, mt)` | Attach a Lua metatable via a predicate function (first-match-wins) |
| `ffi.metatype(ct, mt)` | Attach a Lua metatable to an exact CType |
| `ffi.namespace(name)` | Create a logical namespace for types and symbols |
| `ffi.nil_from_nullptr(cd)` | Convert a null pointer cdata to Lua nil |
| `ffi.NULL` | Explicit null `void *` cdata sentinel (Lua `nil` is not a null pointer) |
| `ffi.number_from_int(cd)` | Convert scalar int/bool cdata to a Lua number |
| `ffi.number_from_float(cd)` | Convert scalar float cdata to a Lua number |
| `ffi.offset_of(ct, field)` | Byte offset of a struct/union field |
| `ffi.ptr_add(ptr_cd, n)` | Pointer + integer (scaled by element size; `void*` is byte-oriented) |
| `ffi.ptr_cast(ptr_ct, value)` | Pointer reinterpret only (pointer/null/func cdata or lightuserdata); use `ffi.NULL` for null |
| `ffi.ptr_deref(cd)` | Dereference a pointer cdata (read) |
| `ffi.ptr_new_deref(ptr_cd, cd)` | Write through a pointer cdata (store into `*ptr_cd`); `cd` must be CData |
| `ffi.ptr_diff(ptr_a, ptr_b)` | Element difference `(a - b) / sizeof(*a)` as a Lua integer |
| `ffi.ptr_eq(ptr_a, ptr_b)` | Pointer address equality |
| `ffi.ptr_from_int(ptr_ct, value)` | Integer address -> pointer; `value` must be integer CData (not a Lua number, not enum CData) |
| `ffi.ptr_le(ptr_a, ptr_b)` | Pointer address less-or-equal (compatible pointees or `void*`) |
| `ffi.ptr_lt(ptr_a, ptr_b)` | Pointer address less-than (compatible pointees or `void*`) |
| `ffi.ptr_sub(ptr_cd, n)` | Pointer - integer (scaled by element size) |
| `ffi.runtime_size_of(cd)` | Runtime size of a CData object in bytes (VLA/VLS length included) |
| `ffi.runtime_type_info(cd)` | Diagnostic table for a CData (runtime length / flex_length for VLA/VLS) |
| `ffi.static_size_of(ct)` | Static size of a CType in bytes (0 for incomplete arrays / VLS prefix) |
| `ffi.static_type_info(ct)` | Diagnostic table describing a CType |
| `ffi.string_from_arr(arr[, len])` | Read a Lua string from a char/u8 array CData |
| `ffi.string_from_ptr(ptr[, len])` | Read a Lua string from a pointer CData or NULL |
| `ffi.struct_from_table(ct, tbl)` | Allocate a struct cdata and initialise it from a Lua table |
| `ffi.struct_index(cd, name)` | Read a struct field as cdata |
| `ffi.struct_new_index(cd, name, cd)` | Write a struct field; `cd` must be CData (use `struct_from_table` for nested aggregates) |
| `ffi.struct_splat(ct, byte)` | Allocate a struct CData of type `ct` with storage byte-filled from a Lua number |
| `ffi.table_from_arr(cd)` | Convert an array cdata to a Lua table (0-based keys) |
| `ffi.table_from_struct(cd)` | Convert a struct cdata to a Lua table (field names as keys) |
| `ffi.table_from_union(cd)` | Convert a union cdata to a Lua table |
| `ffi.table_from_vec(cd)` | Convert a vector cdata to a Lua table (0-based keys) |
| `ffi.type_of(cd)` | `CType` of an existing cdata |
| `ffi.uint64_add(a, b)` | Unsigned 64-bit add (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only (no Lua numbers) |
| `ffi.uint64_band(a, b)` | Unsigned 64-bit bitwise AND; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_bnot(a)` | Unsigned 64-bit bitwise NOT; operand: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_bor(a, b)` | Unsigned 64-bit bitwise OR; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_bxor(a, b)` | Unsigned 64-bit bitwise XOR; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_div(a, b)` | Unsigned 64-bit divide; error on divide-by-zero; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_eq(a, b)` | Unsigned 64-bit equality -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_le(a, b)` | Unsigned 64-bit less-or-equal -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_lt(a, b)` | Unsigned 64-bit less-than -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_mod(a, b)` | Unsigned 64-bit remainder; error on divide-by-zero; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_mul(a, b)` | Unsigned 64-bit multiply (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_pow(a, b)` | Unsigned 64-bit integer power (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_shl(a, b)` | Unsigned 64-bit left shift (count mod 64); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_shr(a, b)` | Unsigned 64-bit logical right shift (count mod 64); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_sub(a, b)` | Unsigned 64-bit subtract (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.uint64_unm(a)` | Unsigned 64-bit two's-complement negation (mod 2⁶⁴); operand: matching `uint64_t` / `unsigned long long` cdata only |
| `ffi.union_from_table(ct, tbl)` | Allocate a union cdata and initialise it from a Lua table |
| `ffi.union_index(cd, name)` | Read a union field as cdata |
| `ffi.union_new_index(cd, name, cd)` | Write a union field; `cd` must be CData |
| `ffi.union_splat(ct, byte)` | Allocate a union CData of type `ct` with storage byte-filled from a Lua number |
| `ffi.vec_add(a, b)` | Element-wise vector add; both operands must be same-length vector cdata (no scalar splat) |
| `ffi.vec_band(a, b)` | Element-wise vector bitwise AND (integer lanes only); both operands same-length vector cdata |
| `ffi.vec_bnot(a)` | Element-wise vector bitwise NOT (integer lanes only) |
| `ffi.vec_bor(a, b)` | Element-wise vector bitwise OR (integer lanes only); both operands same-length vector cdata |
| `ffi.vec_bxor(a, b)` | Element-wise vector bitwise XOR (integer lanes only); both operands same-length vector cdata |
| `ffi.vec_div(a, b)` | Element-wise vector divide; error on divide-by-zero; both operands same-length vector cdata |
| `ffi.vec_from_table(ct, tbl)` | Allocate a vector cdata and initialise it from a Lua table |
| `ffi.vec_index(cd, index)` | Read a vector element as cdata |
| `ffi.vec_mod(a, b)` | Element-wise vector remainder; error on divide-by-zero; both operands same-length vector cdata |
| `ffi.vec_mul(a, b)` | Element-wise vector multiply; both operands same-length vector cdata |
| `ffi.vec_new_index(cd, index, cd)` | Write a vector lane; `cd` must be CData |
| `ffi.vec_pow(a, b)` | Element-wise vector integer/float power; integer path errors on negative exponent; both operands same-length vector cdata |
| `ffi.vec_shl(a, b)` | Element-wise vector left shift (integer lanes; count mod 64); both operands same-length vector cdata |
| `ffi.vec_shr(a, b)` | Element-wise vector right shift (integer lanes; arithmetic for signed, logical for unsigned; count mod 64); both operands same-length vector cdata |
| `ffi.vec_splat(ct, scalar_cd)` | Allocate a vector CData of type `ct` with every lane set from scalar CData of the element type |
| `ffi.vec_sub(a, b)` | Element-wise vector subtract; both operands same-length vector cdata |
| `ffi.vec_unm(a)` | Element-wise vector unary minus |

### Log levels (quick reminder)

`verbose` < `debug` < `note` < `info` < `warning` < `error` < `fatal`

---

## 11. Known limitations (0.1.0 alpha)

- No `--file` / `-f` option; configuration is always `./mana.lua`.
- No CLI flag to set the log level.
- Teal loader not yet implemented.
- Variadic callbacks remain unsupported.
- First-class `va_list` is supported as an opaque ABI object; `va_arg` helpers are not yet provided.
- The project is Linux-only.

This document will grow as the 0.1.0 milestone is completed. Contributions that keep the same explicit, no-magic style are welcome.
