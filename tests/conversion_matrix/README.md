# Conversion matrix test suite

Portable tests for the LuaJIT FFI silent conversion rules
(see [FFI Semantics](https://luajit.org/ext_ffi_semantics.html)):

- Lua value -> C type (initialisers, casts, stores)
- C type -> C type (`ffi.cast`)
- Table initialisers (arrays, structs, unions, nested)
- Edge cases: mixed signedness, nil->NULL, string->char*, enum string constants, 64-bit precision

The test file uses **only** the public LuaJIT FFI API (`ffi.new`, `ffi.cast`,
`ffi.typeof`, indexing, `tonumber` on cdata, ...). It does **not** call
mana-private helpers, so the same file is the reference for both environments.

## 1. Run against real LuaJIT (reference)

```bash
# from this directory
./run_luajit.sh              # non-strict: gaps are reported, exit 0
./run_luajit.sh --strict     # gaps become hard failures

# or directly
luajit conversion_matrix_test.lua
luajit conversion_matrix_test.lua --strict
```

A LuaJIT 2.1 binary may be placed at `./luajit` or provided via `$LUAJIT`.

On a complete LuaJIT build every case should **pass** with zero gaps.

## 2. Run against mana + lj.lua compatibility layer

From a mana host where the global `ffi` is already the raw mana FFI:

```lua
dofile("tests/conversion_matrix/run_under_lj.lua")
```

`run_under_lj.lua` will:

1. Locate and load `lj.lua`
2. Install the compatibility table as `require("ffi")` / global `ffi`
3. Execute `conversion_matrix_test.lua`

Until the silent conversion tables are fully implemented in `lj.lua`, expect
some `[gap]` lines. Those gaps are the acceptance criteria for the
"Full silent conversion tables" work item in `lj.lua`.

Pass `--strict` through your mana invocation if you want gaps to abort.

## 3. Files

| File | Role |
|------|------|
| `conversion_matrix_test.lua` | Portable test body (API = LuaJIT FFI) |
| `run_luajit.sh` | Shell launcher for real LuaJIT |
| `run_under_lj.lua` | Bootstrap for mana + lj.lua |
| `README.md` | This file |
