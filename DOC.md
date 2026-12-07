# Doc

wip

## Log levels

- verbose: `mana` reported an internal debug detail.
- debug: `mana` reported an internal step or success during its execution.
- note: `mana` reported a user step during its execution.
- info: `mana` reported a user success during its execution.
- warning: `mana` encountered an error but ignore it and continue its execution. You can solve it by yourself.
- error: `mana` encountered an error and can't continue its execution. It is a reproducible error. So you can solve it by yourself.
- fatal: `mana` encountered an error and can't continue its execution. It is an unreproducible error. You probably can't solve by yourself. If encountered, you should open an issue.

## The configuration file

Mana supports 2 formats:
- Lua
- Teal

Each format covers a different usecase. Teal promotes explicitness while Lua offers flexibility. If you don't know which one to choose, ask yourself this question: "Should I priorize reading code or writing code ?" If the answer is "reading code", Teal is the right choice, otherwise pick Lua.

## Build context

TODO

## Run context

As stated in the README, one of the core principles of `mana` is "User Control". So it gives you the most freedom it can. But it comes with the cost of responsability. In the run context, tasks are executed asynchronously. Each task is executed in its own thread and in its own Lua stack. So you are free to create new variables and access it whenever you want. But things become touchy for global variables.
From a custom task, if:
- you need to change the value of a global variable
- or you need to read the value of a global variable that could change
You can guarantee a sequential access to a global variable using `taskDependsOn` during build context. But it's a huge cost and it's not really elegant. To solve this usecase, `mana` introduced 3 Lua functions:
- `newMutex(name)`: only usable in build context
- `lockMutex(name)`: only usable in run context
- `unlockMutex(name)`: only usable in run context

## FFI

Mana embed its own FFI (not the LuaJIT one). Even if the Mana FFI is highly inspired by the LuaJIT FFI, it wasn't designed with the same principles. LuaJIT FFI was designed to follow the C language semantics as closely as possible. It also modified Lua deeper to optimize interactions with C and provide better performances. The Mana FFI does't try to compete with the LuaJIT on these aspects. The Mana can't by design: it isn't a Lua fork. It works with it, deals with its limitations and evolves with it. The Mana FFI promotes explicitness and control. It sacrifies the LuaJIT FFI comfort gives you, to provide the tools to implement this comfort if you need it. At least as close as possible Lua allow it. With the Mana FFI, you'll feel using a lower-level api than the LuaJIT one. The huge benefit of this, is:
- There is no risk to be fooled by a C syntax-like not acting like C when interracting with the ffi: it doesn't try to mimic the C language semantics.
- No hidden control flows, no decay, no default promotions and no syntaxic sugar for a more predictible code,
- More lower-api so more control when dealing with C
- TODO

### A simple example

TODO

### `ffi` types

TODO

### `ffi` functions

TODO

### Differences with LuaJIT FFI

#### `ffi.new`

1. `ffi.new` won't be implemented. You can implement it by yourself. Here a naive oneliner:
```lua
function new(s, init)
  return ffi.cdata(ffi.ctype(s), init)
end
```
A better implementation could cache `ffi.ctype` result to avoid same parsing operation over and over.

2. Array syntax with question mark is not supported (like `"int[?]"`). Use `"int[" .. tostring(n) .. "]"` instead.

#### `ffi.load`

`ffi.load` does not return a clib object. Instead it changed the `ffi` global state.
TODO: say why

#### Syntax sugar operations

TODO: say how to implement this sugar with the ffi

#### Decay

Decay is not implemented:

```lua
-- TODO: here show decay with LuaJIT ffi

-- TODO: here what the user should achieve with Mana ffi instead
```

#### Integer / enum / bool conversions

When passing cdata into a fixed parameter (or into `ffi.set` of a typed
slot), the integer kind must match exactly: no silent signedness change,
width change, or `bool` <-> integer conversion. The same rule applies to
enum tag integer kinds. Use the explicit converters to change representation:

| Function | Role |
|---|---|
| `ffi.intcast(ct, value)` | integer / bool conversion |
| `ffi.enumfromint(enum_ct, value)` | integer -> enum |
| `ffi.intfromenum(enum_cd)` | enum -> tag integer |
| `ffi.floatcast(ct, value)` | floating-point conversion |
| `ffi.intfromfloat(int_ct, value)` | float -> integer |
| `ffi.floatfromint(float_ct, value)` | integer -> float |
| `ffi.bitcast(ct, cdata)` | same-size bit reinterpret |
| `ffi.ptrcast(ptr_ct, value)` | pointer reinterpret / nil -> NULL |
| `ffi.ptrfromint(ptr_ct, value)` | integer address -> pointer |
| `ffi.intfromptr(int_ct, value)` | pointer -> integer address |
| `ffi.callback(fn_ct, lua_fn)` | Lua function -> C callback |

There is no monolithic `ffi.cast`.

#### TODO

### Limitations

- Callbacks whose C signature is variadic are rejected.
- `va_list` / `__builtin_va_list` is not yet exposed as a first-class type.
- Recursive structures share type nodes (same as the rest of the FFI). `CType` userdata returned to Lua are handles to these live internal nodes, not independent copies. This keeps the type graph finite for cyclic C types and ensures `ffi.metatype` applies consistently everywhere a type is used (including nested fields obtained via `ffi.typeof`). In practice:
  - Setting a metatype on a type affects all cdata of that type, including ones created later or reached through nested fields.
  - Two `CType` values that refer to the same internal node compare equal (`==`), even if obtained through different paths.
  Treat `CType` as an opaque handle. There is currently no API to obtain an independent deep copy of a type.
- TODO

### Vararg functions

Calling C functions declared with a trailing `...` is supported. Every
argument to `ffi.call` (fixed and variadic) must be a CData userdata — plain
Lua numbers, booleans, strings, or nil are rejected.

There are **no** C default-argument promotions. Each variadic cdata is passed
by value with its own exact type:

| cdata input                         | Passed as                          |
|-------------------------------------|------------------------------------|
| pointer / null / function           | pointer value                      |
| bool, int, float, enum (any width)  | by-value with the cdata's own type |
| aggregate (struct / union / array)  | rejected — use `ffi.addressof`     |

If the callee expects a promoted type (e.g. `double` for a `%f` slot, `int`
for a `%d` slot), create that type explicitly:

```lua
ffi.cdef[[ int printf(const char *fmt, ...); ]]

local int_t = ffi.ctype("C", "int")
local double_t = ffi.ctype("C", "double")

local i = ffi.cdata(int_t)
ffi.set(i, 42)
local d = ffi.cdata(double_t)
ffi.set(d, 3.14)

ffi.call(ffi.C.C.printf, cstr("%d %f\n"), i, d)
```

Narrow integers, `float`, and `bool` are **not** silently widened. Use
`ffi.intcast` / `ffi.floatcast` (or `ffi.cdata` + `ffi.set`) to obtain the
representation the callee expects.
