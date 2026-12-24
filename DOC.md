# mana Documentation

A Docker Engine scheduler written for Lua wizards.

This document is the user-facing reference for mana. It explains how to write configurations, how the dual-context (build / run) model works, how tasks are scheduled, how logging behaves, and how the embedded FFI differs from the familiar LuaJIT FFI.

mana is still in active development (0.1.0 alpha). Expect breaking changes. API surface described here matches commit `6a8f6d7`

---

## 1. Introduction

mana lets you describe Docker-related work (and arbitrary side work) as a directed acyclic graph of tasks written in Lua. The tool evaluates your script in two distinct phases:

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
function build:hello()
    local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    local hello = mana.build.add_custom_task(function(self, build_data)
        io.stderr:write(get_docker_version.output[1].Platform.Name .. "\n")
        io.stderr:write("Hello world !\n")
    end, nil)
    hello:depends_on(get_docker_version)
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

| Flag | Meaning |
|------|---------|
| `-h`, `--help` | Print help and exit |
| `-V`, `--version` | Print version and exit |
| `-f`, `--file PATH` | Use `PATH` as the configuration file |

There is currently **no** flag to change the log level. Without `-f`, the configuration file is read from the current working directory and must be named `mana.lua`.

Rule arguments (anything after the rule name) are pushed into the global `arg` table available in the build context.

---

## 3. Configuration

mana accepts Lua 5.5.

The entry point is a set of functions named `build:<rule>`. The rule given on the command line selects which `build:` function is executed first. From that function you declare the whole task graph.

Globals installed for every script:

- `arg` - table of rule arguments passed on the command line.
- `mana` - root table for the public API:
  - `mana.build.*` - build-context only constructors (`add_docker_rest_task`, `add_docker_rest_raw_task`, `add_docker_rest_hijack_task`, `add_docker_buildkit_task`, `add_custom_task`, `add_mutex`)
  - `mana.run.*` - run-context only helpers (`call_docker_rest`, `call_docker_rest_raw`, `call_docker_rest_hijack`, `call_docker_buildkit`)
  - `mana.ffi.*` - the explicit FFI surface (available in both contexts)
  - `mana.json.NULL` - sentinel representing a JSON null (distinct from Lua `nil`).
  - `mana.json.EMPTY_OBJECT` - empty table tagged so that it is serialised as a JSON object `{}` rather than an array `[]`.
- `build` / `run` - tables used as the `__index` of the instance objects passed as the first argument to `build:` / `run:` functions

---

## 4. Build Context vs Run Context

### Build context

Only the `build:<rule>` functions (and anything they call) run in the build context. Here you:

- declare tasks (`mana.build.add_custom_task`, `mana.build.add_docker_rest_task`, `mana.build.add_docker_buildkit_task`) - each returns a `Task` object,
- express ordering with `Task:depends_on` / `Task:runs_after`,
- create mutexes with `mana.build.add_mutex` - returns a `Mutex` object,
- prepare any static data that will be handed to run-time tasks,
- load dynamic libraries with `mana.ffi.load` / `mana.ffi.bind` (recommended only here).

No Docker work and no side-effecting I/O that depends on task results should happen here; the build phase is purely declarative. Calling a run-only API from the build context raises a structured error.

### Run context

Only the `run:<name>` functions that were registered as custom tasks by the selected rule execute in the run context. Characteristics:

- each task receives its own OS thread and its own Lua stack,
- direct Docker requests are allowed (`mana.run.call_docker_rest`, `mana.run.call_docker_buildkit`),
- tasks that have no dependency relationship may run concurrently,
- the only safe way to share mutable global state is through the mutex API (or by making the dependency graph sequential).

Calling a build-only API from the run context raises a structured error.

### Shared mutable state

Globals that are written by one task and read by another are race-prone. Two approaches exist:

1. Force sequential execution with `Task:depends_on` (simple but reduces parallelism).
2. Protect the critical section with a mutex:

```lua
-- build context
local accessMessage = mana.build.add_mutex()

-- run context (inside a custom task; capture the mutex in a closure or build_data)
accessMessage:lock()
-- read / write the shared value
accessMessage:unlock()
```

`mana.build.add_mutex` is legal only in the build context; `Mutex:lock` / `Mutex:unlock` are legal only in the run context.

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

### User `report` callback

If `mana.lua` defines a global `function report(rec) ... end`, every structured record is delivered to it before (or instead of) the default ZON printer. `rec` fields:

| Field | Meaning |
|-------|---------|
| `level` | `"error"`, `"warning"`, `"fatal"`, `"debug"`, `"note"`, `"info"`, `"verbose"`, or `"exit"` |
| `id` | error id string (e.g. `TaskGraphSummary`); empty for non-error levels |
| `message` | human-readable message |
| `details` | **Lua table** (or JSON null). |
| `exit_code` | present only on the final `"exit"` record |

When no `report` callback is installed, or when it returns `0`, mana prints the usual ZON record from the original Zig value (default logging is unchanged). The JSON conversion runs **only** when a callback is present.

Integer return codes from `report`:

- `0` / `nil` - default: mana prints the ZON record; termination policy unchanged
- `1` - handled: skip mana's printer; termination policy unchanged
- `2` - claim_exit: skip printer **and** mana's process exit for this event (callback must call `os.exit` if the process should die)

---

## 6. Tasks & Scheduling

Tasks form a DAG. A task becomes runnable only after all of its dependencies have reached a terminal status (`ok`, `failed`, or `skipped`).

- `mana.build.add_custom_task(fn, build_data)` - arbitrary Lua function; returns a `Task`.
- `mana.build.add_docker_rest_task(api_version, path, method, body)` - HTTP call against the Docker Engine API; returns a `Task`.
- `mana.build.add_docker_buildkit_task(api_version, context, tag, body)` - BuildKit image build (context directory, image tag, optional parameters object); returns a `Task`.
- `Task:depends_on(parent)` - hard edge (receiver waits for `parent`; unsuccessful parent skips the receiver).
- `Task:runs_after(parent)` - soft edge (ordering only; unsuccessful parent does **not** skip the receiver).
- Dependency results are read from the `Task` object itself: `.output`, `.status`, `.error_id` (capture the task in a closure or pass it via `build_data`).

Each custom task is called as:

```lua
function run:my_task(build_data)
```

- `build_data` - the (immutable) value supplied at declaration time (or `nil`).
- Dependency results are available on the `Task` objects themselves (`.output`, `.status`, `.error_id`); capture them in a closure or pass them via `build_data`:

```lua
dep.status     -- "ok" | "failed" | "skipped"
dep.error_id   -- present when status is "failed" or "skipped"
dep.output     -- JSON result, or mana.json.NULL when failed/skipped/no output
```

**Return values.** Return a table from a custom task if later tasks need to consume its results. Docker REST tasks automatically publish the decoded JSON response on the task as `.output`. The response is wrapped in a one-element array for uniformity, so you normally read `task.output[1]` (capture the `Task` in a closure or pass it via `build_data`). Soft dependencies can inspect `task.status` (`"ok"` / `"failed"` / `"skipped"`) and `task.error_id`.

Because every task owns a private Lua state, local variables never race. Only deliberately shared globals (or external resources) need protection.

### Task failure isolation

Recoverable failures (script errors, most Docker/network errors) mark the task `failed`, record the error id on the node, report via `report.fail` without exiting the process, and let independent siblings continue. Dependents of a failed or skipped task are themselves `skipped` unless the dependency was declared with `Task:runs_after`. After the whole graph finishes, statuses are aggregated into a single process exit code; a `TaskGraphSummary` record lists failed task names, their error ids, and skipped dependents. A user `function report(rec)` callback may intercept printing (return `1`) or claim process termination (return `2`).

Example - hard isolation (default):

```lua
function run:boom()
  error("intentional")
end

function run:after(outputs, build_data, statuses)
  -- not reached: hard dependency failed
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local after = mana.build.add_custom_task(run.after, nil)
  after:depends_on(boom)
end
```

Example - soft dependency that inspects the failure:

```lua
function run:after(outputs, build_data, statuses)
  if statuses.boom.status == "failed" then
    io.stderr:write("boom failed with " .. tostring(statuses.boom.error_id) .. "\n")
    return { recovered = true }
  end
  return outputs.boom
end

function build:hello()
  local boom = mana.build.add_custom_task(run.boom, nil)
  local after = mana.build.add_custom_task(run.after, nil)
  after:runs_after(boom)
end
```

---

## 7. Docker Integration

mana speaks the Docker Engine HTTP API directly. The helper `mana.build.add_docker_rest_task` constructs a task that performs a single request and stores the JSON response under the task's auto-generated `.id` in the `outputs` table of every dependent task.

Typical pattern:

```lua
local get_docker_version = mana.build.add_docker_rest_task("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
local my_follow_up = mana.build.add_custom_task(run.follow_up, nil)
my_follow_up:depends_on(get_docker_version)
```

Inside the follow-up task you read `get_docker_version.output[1]` (the response is wrapped in a one-element array). Capture the `Task` in a closure or pass it via `build_data`.

API version strings must be of the form `vMAJOR.MINOR` (e.g. `v1.56`).

All Docker interaction is asynchronous with respect to other tasks; a long-running container operation does not block unrelated work.

BuildKit builds are declared the same way. The `context` argument is a path to a build context directory; `tag` is the image name to produce; `body` is a JSON object of extra parameters (use `mana.json.EMPTY_OBJECT` when none are needed):

```lua
local build_base = mana.build.add_docker_buildkit_task("v1.56", "./dockerfiles/base", "base:latest", mana.json.EMPTY_OBJECT)
```

While a BuildKit task runs, mana reports **structured progress** through the
internal [report API](#5-logging) (level `note`, and `warning` for build
warnings).

Each progress record's `details` is a **Lua table** (when a `report` callback
is installed) with a `kind` field:

| `kind` | Fields | Meaning |
|--------|--------|---------|
| `vertex` | `step`, `name`, `digest`, `phase` (`"start"` \| `"done"`), `cached`, `duration_ms?` | A BuildKit vertex started or finished |
| `status` | `step`, `id`, `name?`, `vertex?`, `phase`, `duration_ms?` | Sub-status under a vertex (e.g. writing image) |
| `log` | `step`, `vertex?`, `stream`, `data` | `RUN` / vertex log chunk |
| `warning` | `vertex?`, `short` | Build warning (level `warning`) |
| `image_id` | `id`, `step` | Final image id (`sha256:...`) |

Step numbers are stable per vertex digest (logs and statuses under the same vertex reuse the same step). Durations are derived from the protobuf `started` / `completed` timestamps when both are present.

Override presentation with a global Lua callback (return `1` to suppress the default ZON printer):

```lua
function report(rec)
    if rec.level == "note" and type(rec.details) == "table" then
        local d = rec.details
        if d.kind == "vertex" and d.phase == "done" then
            io.stderr:write(string.format(" => %s  %.1fs\n", d.name, (d.duration_ms or 0) / 1000))
            return 1
        end
    end
    return 0 -- keep default ZON for everything else
end
```

Inside a custom task you can also issue Docker calls directly with the run-context helpers `mana.run.call_docker_rest` and `mana.run.call_docker_buildkit`.

### Rebinding the Docker endpoint (in-process)

The Docker client reads `DOCKER_HOST` once at process start. To switch the daemon endpoint without restarting mana (for example after a POC sets a different context socket):

```lua
mana.run.docker_set_host("unix:///var/run/docker.sock")
-- or after exporting DOCKER_HOST in the process environment:
mana.run.docker_rebind_from_env()
```

Rebind drains the idle connection pool so no connection opened against the previous host is reused. It fails if a hijack session (`hijack_mode = "session"`) is still open. Do not rebind while Docker REST or hijack tasks are in flight; in-flight REST calls that already hold a connection finish against the previous host.

 These perform the request immediately and return the decoded response (they do not declare a named task in the DAG):

Optional extra HTTP headers (for example registry authentication) can be passed as a fifth argument to the REST helpers. Values must be strings; header names must be valid HTTP tokens. `Content-Type` for JSON bodies is still set by mana itself.

```lua
-- After `docker login` (or Auth.login_task), push/pull helpers attach this automatically.
local headers = { ["X-Registry-Auth"] = auth.encode_registry_auth("user", "pass", "registry.example.com") }
mana.run.call_docker_rest("v1.56", "/images/registry.example.com/app/push", "POST", mana.json.EMPTY_OBJECT, headers)
```

### REST API surface

Three specialised entry points keep exclusive / conditional options invisible:

| Function (run / build) | Purpose |
|------------------------|---------|
| `call_docker_rest` / `add_docker_rest_task` | JSON in / JSON out (optional headers only) |
| `call_docker_rest_raw` / `add_docker_rest_raw_task` | Raw response written to `output_path`; optional tagged `body` |
| `call_docker_rest_hijack` / `add_docker_rest_hijack_task` | Hijacked stream; options live only in `hijack_opts` |

**Happy path (JSON):**

```lua
function run:printPlatformAndSayHello(outputs, build_data)
    local version = mana.run.call_docker_rest("v1.56", "/version", "GET", mana.json.EMPTY_OBJECT)
    io.stderr:write(version[1].Platform.Name .. "\n")
end

function build:hello()
    mana.build.add_custom_task(run.printPlatformAndSayHello, nil)
end
```

**Raw response** - signature:

```lua
mana.run.call_docker_rest_raw(api, endpoint, method, params, output_path [, headers] [, opts])
```

`opts` may contain a tagged `body` table:

```lua
body = { kind = "file", path = "/tmp/foo.tar" }       -- buffered (size-capped)
     | { kind = "stdin" }                             -- buffered from process stdin
     | { kind = "stream", path = "/tmp/foo.tar" }     -- streaming file (Content-Length, no size cap)
     | { kind = "stream_stdin" }                      -- streaming stdin (chunked, no size cap)
```

Buffered `file` / `stdin` share an in-process size cap (512 MiB). Streaming
variants (`stream` / `stream_stdin`) never materialise the full body in the
process heap and are the preferred path for large uploads such as
`POST /images/load`.

```lua
-- Save an image tarball to disk
mana.run.call_docker_rest_raw("v1.56", "/images/alpine/get", "GET",
    mana.json.EMPTY_OBJECT, "/tmp/alpine.tar")

-- Load from a local tar (streaming; preferred for large archives)
mana.run.call_docker_rest_raw("v1.56", "/images/load", "POST",
    mana.json.EMPTY_OBJECT, "/dev/null", nil,
    { body = { kind = "stream", path = "/tmp/alpine.tar" } })

-- Load from a pipe (streaming, chunked; e.g. `cat image.tar | mana ...`)
mana.run.call_docker_rest_raw("v1.56", "/images/load", "POST",
    mana.json.EMPTY_OBJECT, "/dev/null", nil,
    { body = { kind = "stream_stdin" } })

-- Buffered variants remain available when the body is small and already in memory
mana.run.call_docker_rest_raw("v1.56", "/images/load", "POST",
    mana.json.EMPTY_OBJECT, "/dev/null", nil,
    { body = { kind = "file", path = "/tmp/small.tar" } })
```

**Hijack** - signature:

```lua
mana.run.call_docker_rest_hijack(api, endpoint, method, params, hijack_opts [, headers])
```

`hijack_opts` keys:

| Key | Meaning |
|-----|---------|
| `mode` | `"collect"` (default) - drain until EOF, demux offline; `"session"` - live stdio, optional concurrent stdin |
| `tty` | Raw byte stream (no multiplex headers) |
| `stdio` | Mirror demuxed output to this process (default true) |
| `stdin` | With `mode = "session"`, copy process stdin to the Engine stream |
| `start_after_attach` | After upgrade on `/containers/{id}/attach`, POST `/start` on a separate connection |
| `body` | Optional tagged body (`{ kind = "file", path = "..." }` or `{ kind = "stdin" }`) |

Only one `session` hijack runs at a time (`interactive_mutex`). Local terminal raw mode and SIGWINCH resize are not applied automatically.

```lua
mana.run.call_docker_rest_hijack("v1.56",
    "/containers/" .. id .. "/attach?stream=true&stdout=true&stderr=true&stdin=true",
    "POST", mana.json.EMPTY_OBJECT, {
        mode = "session",
        tty = false,
        stdio = true,
        stdin = true,
    })
```

---



### Registry / HTTP REST

| Function (run / build) | Purpose |
|------------------------|---------|
| `call_registry_rest` / `add_registry_rest_task` | HTTP(S) JSON request to a user-supplied base URL |

```lua
mana.run.call_registry_rest(base_url, path, method, params [, opts])
-- opts.headers : string->string (Accept, Authorization, ...)
-- opts.insecure : reserved

local data = mana.run.call_registry_rest(
  "https://registry-1.docker.io",
  "/v2/library/alpine/manifests/latest",
  "GET",
  mana.json.EMPTY_OBJECT,
  { headers = { ["Accept"] = "application/vnd.docker.distribution.manifest.v2+json" } }
)
```

Connections are short-lived and never enter the Docker Engine idle pool.
TLS uses system defaults; `insecure` is accepted but not yet applied.

**Response shape.** On success the return value is a one-element array whose
element is the parsed JSON body (or a raw string when the body is not JSON).
Successful JSON-object bodies may also carry `Docker-Content-Digest` and
`Content-Type` fields copied from the response headers when those keys are
absent from the document.

**HTTP 401 / 403 (auth challenge).** Instead of raising an error, the call
returns a normal Lua value whose array element is a structured object:

```lua
{
  status = 401,  -- or 403
  www_authenticate = 'Bearer realm="https://auth.docker.io/token",service="registry.docker.io",scope="repository:library/alpine:pull"',
  body = { ... },  -- parsed error body, raw string, or empty object
}
```

Callers (including the docker-cli POC `docker.registry` helper) parse
`www_authenticate`, request a Bearer token from the realm, and retry with
`Authorization`. Other non-2xx statuses still raise `RegistryHttpStatus`.

The POC `docker.registry.fetch_manifest` additionally supports
`opts.platform = "os/arch[/variant]"` to resolve multi-arch manifest lists /
OCI indexes to a single platform-specific image manifest.


## 8. Foreign Function Interface (FFI)

mana embeds its own FFI. It is deliberately lower-level and more explicit than the LuaJIT FFI.

### Design goals

- No hidden control flow, no array decay, no default argument promotions, no silent integer/bool conversions.
- The API stays as close as possible to the underlying C types and calling convention.
- Comfort features (sugar, automatic casts, `mana.ffi.new`, overloaded initialisers, ...) are omitted so that users can re-implement exactly the subset they need.
- Call arguments and field/element writes (`*_new_index`, `ptr_new_deref`) accept **only CData values**. Box scalars with `mana.ffi.int_cast` / `mana.ffi.float_cast` / `mana.ffi.cdata` (or the typed helpers) before writing; use `*_from_table` constructors when building aggregates from Lua tables.

You will feel closer to a thin C binding than to the LuaJIT experience. The benefit is predictability: what you write is what the machine does.

### Differences from LuaJIT FFI

Differences between both APIs are numerous. It is not useful to list them all. Treat the mana FFI as a completely different API. If you already know the LuaJIT FFI, a LuaJIT-compatibility layer that rebuilds familiar sugar on top of mana's explicit API is provided by `lj.lua`. Gaps remain between that compatibility layer and the original LuaJIT FFI (see the `Limitations` header at the top of `lj.lua`).

### Basic workflow

```lua
mana.ffi.namespace("libc")
mana.ffi.cdef("libc", [[
  int abs(int x);
  size_t strlen(const char *s);
  void *malloc(size_t size);
  void free(void *ptr);
]])
mana.ffi.bind("libc")

-- obtain a ctype
local int_t = mana.ffi.ctype("libc", "int")

-- allocate zero-filled cdata, then box a scalar value
local x = mana.ffi.int_cast(int_t, -42)

-- or allocate and write through a pointer view (value must be cdata):
--   local x = mana.ffi.cdata(int_t)
--   mana.ffi.ptr_new_deref(mana.ffi.address_of(x), mana.ffi.int_cast(int_t, -42))

-- call (every argument must already be cdata)
local r = mana.ffi.call(mana.ffi.C.libc.abs, x)
print(mana.ffi.number_from_int(r))  -- 42
```

Aggregates are built with the dedicated `*_from_table` constructors, and fields or elements are written with the dedicated `*_new_index` helpers. **The value argument must already be CData** (plain Lua numbers, strings, and tables are rejected with `Ffi*ValueExpectedCData`; box scalars with `mana.ffi.int_cast` / `mana.ffi.float_cast` / `mana.ffi.cdata`, and nested aggregates with `struct_from_table` / `arr_from_table` / ...):

```lua
local point_t = mana.ffi.ctype("types", "struct point2")  -- after a matching cdef
local int32_t = mana.ffi.ctype("types", "int32_t")
local float_t = mana.ffi.ctype("types", "float")
local p = mana.ffi.struct_from_table(point_t, { x = 10, y = -20 })
mana.ffi.struct_new_index(p, "x", mana.ffi.int_cast(int32_t, 99))

local int4_t = mana.ffi.ctype("types", "int32_t[4]")
local a = mana.ffi.arr_from_table(int4_t, { 1, 2, 3, 4 })
mana.ffi.arr_new_index(a, 0, mana.ffi.int_cast(int32_t, 42))

-- float / union fields: box with float_cast (or int_cast for the integer view)
local u = mana.ffi.cdata(mana.ffi.ctype("types", "union i32f32"))
mana.ffi.union_new_index(u, "f", mana.ffi.float_cast(float_t, 2.0))
mana.ffi.union_new_index(u, "i", mana.ffi.int_cast(int32_t, 0x3F800000))  -- bit pattern of 1.0f

-- nested aggregate fields: pass a struct/array cdata, not a Lua table
local rect_t = mana.ffi.ctype("types", "struct rect")
local r = mana.ffi.cdata(rect_t)
mana.ffi.struct_new_index(r, "origin", mana.ffi.struct_from_table(point_t, { x = 7, y = 8 }))
```

### Core concepts

- `mana.ffi.ctype(ns, decl)` - parse a C type declaration, return a `CType` handle.
- `mana.ffi.cdata(ct [, nelem])` - allocate zero-filled storage. Fixed types take no initializer. Incomplete arrays (`T[]`) and flexible-array structs (VLS) take a non-negative `nelem` that sizes the runtime length.
- `mana.ffi.int_cast` / `mana.ffi.float_cast` / string boxing helpers - box scalars into cdata. `int_cast` accepts a Lua number, boolean, or int/bool CData; `float_cast` accepts a Lua number or float CData. Required before `*_new_index` / `ptr_new_deref` writes (and before `mana.ffi.call` arguments). Related converters: `enum_from_int` / `float_from_int` take int/bool CData only; `int_from_float` takes float CData only; `ptr_from_int` takes integer CData only. Read C strings back with `mana.ffi.string_from_arr` / `mana.ffi.string_from_ptr`.
- `mana.ffi.NULL` - the explicit null pointer sentinel (a `void *` cdata whose address is null). Lua `nil` is **not** accepted as a null pointer; pass `mana.ffi.NULL` (or `mana.ffi.ptr_cast(ptr_ct, mana.ffi.NULL)` for a typed null).
- `mana.ffi.struct_from_table` / `mana.ffi.union_from_table` / `mana.ffi.arr_from_table` / `mana.ffi.vec_from_table` - allocate an aggregate and initialise it from a Lua table. Use these when you need a table-shaped initializer.
- `mana.ffi.struct_new_index` / `mana.ffi.union_new_index` / `mana.ffi.arr_new_index` / `mana.ffi.vec_new_index` - write a field or element of an existing aggregate; the value must be CData (integer/float/pointer/aggregate cdata as appropriate).
- `mana.ffi.ptr_new_deref(ptr, cd)` - store through a pointer cdata (`*ptr = cd`); `cd` must be CData. For an existing scalar cdata `x`, use `mana.ffi.ptr_new_deref(mana.ffi.address_of(x), boxed_value)`.
- `mana.ffi.struct_index` / `mana.ffi.union_index` / `mana.ffi.arr_index` / `mana.ffi.vec_index` / `mana.ffi.ptr_deref` - read a field, element, or pointed-to value as cdata.
- `mana.ffi.table_from_struct` / `mana.ffi.table_from_union` / `mana.ffi.table_from_arr` / `mana.ffi.table_from_vec` - convert aggregate cdata back to a Lua table.
- `mana.ffi.number_from_int(cd)` - convert a scalar int/bool CData into a Lua number/integer.
- `mana.ffi.number_from_float(cd)` - convert a scalar float CData into a Lua number.
- `mana.ffi.bool_from_int(cd)` - convert a scalar int (0/1) or bool CData into a Lua boolean.
- `mana.ffi.bool_from_float(cd)` - convert a scalar float CData that holds exactly 0.0 or 1.0 into a Lua boolean.
- `mana.ffi.nil_from_nullptr(cd)` - convert a null pointer CData into Lua `nil`.
Aggregates are not converted here; use the `tablefrom*` helpers.
- `mana.ffi.call(fn, ...)` - invoke a C function; every argument must already be cdata. Returns cdata for non-void results. Snapshots libc `errno` after the call.
- `mana.ffi.errno([n])` - read the mana errno snapshot (refreshes from libc on get), or set snapshot and libc to `n` and return the previous value. Prefer this over reading `__errno_location` by hand.
- `mana.ffi.ctype(ns, type_str)` - resolve a type string in namespace `ns`. Equivalent spellings are interned (see **CType interning**).

### Variable-length arrays (VLA)

Variable-length arrays use incomplete array types (`T[]`, not `T[?]`). The element count is supplied only at allocation time via `mana.ffi.cdata`:

```lua
local vla_t = mana.ffi.ctype("libc", "int[]")   -- incomplete array type
local n = 16
local arr = mana.ffi.cdata(vla_t, n)            -- allocates n elements; length stored on the cdata
print(mana.ffi.runtime_size_of(arr))                    -- 16 * sizeof(int)
print(mana.ffi.static_size_of(vla_t))                  -- 0 (type is still incomplete)
local info = mana.ffi.runtime_type_info(arr)
-- info.length reflects the runtime length for this cdata
```

Alternatively, `mana.ffi.arr_from_table` on an incomplete array type sizes the array from the table length:

```lua
local arr = mana.ffi.arr_from_table(vla_t, { 1, 2, 3, 4 })
```

Multi-dimensional incomplete outer dimensions work the same way:

```lua
local row_vla_t = mana.ffi.ctype("libc", "int[][10]")  -- VLA of int[10]
local rows = mana.ffi.cdata(row_vla_t, 3)              -- 3 rows
print(mana.ffi.runtime_size_of(rows))                           -- 3 * 10 * sizeof(int)
print(#mana.ffi.arr_index(rows, 0))                     -- 10 (inner fixed array)
print(mana.ffi.runtime_size_of(mana.ffi.arr_index(rows, 0)))          -- 10 * sizeof(int)
```

Fixed multi-dimensional arrays do not need a length argument:

```lua
local mat_t = mana.ffi.ctype("libc", "uint8_t[4][8]")
local mat = mana.ffi.cdata(mat_t)
print(mana.ffi.runtime_size_of(mat))  -- 32
```

### Variable-length structs (VLS)

A struct whose last member is an incomplete array (`T data[]`) is allocated with the same `mana.ffi.cdata(ctype, nelem)` form. `nelem` sizes the flexible tail:

```lua
mana.ffi.cdef("ns", [[
  typedef struct {
    int len;
    int data[];
  } flex_t;
]])
local flex_t = mana.ffi.ctype("ns", "flex_t")
local s = mana.ffi.cdata(flex_t, 10)     -- prefix + 10 ints for data[]
print(mana.ffi.runtime_size_of(s))               -- offset(data) + 10*sizeof(int)
print(mana.ffi.static_size_of(flex_t))          -- prefix only (incomplete struct size)
local data = mana.ffi.struct_index(s, "data")    -- incomplete array view with runtime length
print(mana.ffi.runtime_type_info(s).flex_length) -- 10
```

A fixed-size array whose length is only known at runtime can still be expressed by building the declaration string:

```lua
local n = 16
local arr_t = mana.ffi.ctype("libc", "int[" .. tostring(n) .. "]")
local arr = mana.ffi.cdata(arr_t)  -- fixed type; no nelem argument
```

### Metatypes (`mana.ffi.metatype` / `mana.ffi.metakind` / `mana.ffi.clear_metatype`)

Associate a Lua metatable with cdata so that metamethods (`__index`, `__tostring`, arithmetic operators, ...) can be defined in Lua.

```lua
local Point = mana.ffi.ctype("libc", "struct Point")
-- exact type
mana.ffi.metatype(Point, {
  __tostring = function(p)
    return string.format("Point(%d, %d)", mana.ffi.struct_index(p, "x"), mana.ffi.struct_index(p, "y"))
  end,
})

-- clear exact association
mana.ffi.clear_metatype(Point)

-- predicate: every matching type (first-match-wins after exact CType metatable)
mana.ffi.metakind(function(ct) return true end, {
  __tostring = function(cd) return "cdata" end,
})
mana.ffi.metakind(function(ct)
  return mana.ffi.static_type_info(ct).kind == "pointer"
end, { __tostring = function(cd) return "ptr" end })
```

A metatype may define `__gc`. When a cdata is collected and has **no** per-object finalizer from `mana.ffi.gc`, the runtime looks up `__gc` on the exact CType metatable (then predicates) and calls it with the cdata as its single argument. This is the type-level counterpart of `mana.ffi.gc`.

### Finalisers (`mana.ffi.gc` / `mana.ffi.clear_gc`)

```lua
local p = mana.ffi.gc(mana.ffi.C.libc.malloc(n), mana.ffi.C.libc.free)
```

`mana.ffi.gc(cdata, finalizer)` associates a **C** function or function-pointer cdata finalizer with a cdata object and returns the same cdata. Lua functions are not accepted; convert them with `mana.ffi.callback` first. Use `mana.ffi.clear_gc(p)` to clear an existing association, e.g. before an explicit free.

**Precedence:** if a cdata has a per-object `mana.ffi.gc` finalizer, that runs exclusively and the metatype `__gc` is skipped for that instance. Otherwise the metatype `__gc` (exact or predicate) is used when present.

### Vararg functions

Calling a C function declared with a trailing `...` is supported. Every argument (fixed and variadic) must be a cdata. Aggregates are rejected; pass their address with `mana.ffi.address_of` if needed. Narrow integers, `float` and `bool` are **not** silently widened - create the exact type the callee expects:

```lua
mana.ffi.namespace("libc")
mana.ffi.cdef("libc", [[ int printf(const char *fmt, ...); ]])
mana.ffi.bind("libc")

local int_t = mana.ffi.ctype("libc", "int")
local double_t = mana.ffi.ctype("libc", "double")

local i = mana.ffi.int_cast(int_t, 42)
local d = mana.ffi.float_cast(double_t, 3.14)

local fmt = "%d %f\n"
local n = #fmt + 1
local char_arr = mana.ffi.ctype("libc", "char[" .. tostring(n) .. "]")
local char_t = mana.ffi.ctype("libc", "char")
local buf = mana.ffi.cdata(char_arr)
for i = 1, #fmt do
  mana.ffi.arr_new_index(buf, i - 1, mana.ffi.int_cast(char_t, string.byte(fmt, i)))
end
mana.ffi.arr_new_index(buf, #fmt, mana.ffi.int_cast(char_t, 0))

mana.ffi.call(mana.ffi.C.libc.printf, mana.ffi.address_of(buf), i, d)
```

### CType interning

Successful `mana.ffi.ctype(ns, type_str)` results are interned in the namespace
`defs` map. A second request with an equivalent type string is a HashMap lookup
instead of another C frontend compile.

Type strings are normalised before lookup and storage:

- leading/trailing whitespace is stripped,
- runs of whitespace between keywords collapse to a single space
  (`unsigned  long` -> `unsigned long`),
- spaces adjacent to declarator punctuation are removed
  (`int *`, `int*`, and ` int  * ` all map to `int*`).

`cdef` already populates the same map. Nested child type nodes created during
translation are owned with the root and force-freed when the namespace is
destroyed.

### errno

After a managed foreign call (`mana.ffi.call`), mana snapshots libc `errno` into
a thread-local value and re-publishes it after post-call cleanup (temporary
arenas, return cdata allocation, Lua stack push). Host allocations such as
`allocAligned` save and restore the live libc value so observers of either
`mana.ffi.errno` or `*__errno_location()` keep seeing the post-call status
across mana-driven work.

```lua
-- Preferred API (LuaJIT-style)
local e = mana.ffi.errno()       -- read (refreshes from libc if you wrote via __errno_location)
local prev = mana.ffi.errno(22)  -- set snapshot + libc; returns previous value

-- Failing call + observe
local fd = mana.ffi.call(mana.ffi.C.libc.open, path_cd, flags_cd)
if mana.ffi.number_from_int(fd) < 0 then
  io.stderr:write("open failed, errno=" .. tostring(mana.ffi.errno()) .. "\n")
end
```

The Lua VM allocator is **not** wrapped. Pure Lua activity (table growth, GC,
string work) that never re-enters mana can still overwrite libc `errno`. Prefer
`mana.ffi.errno()` and read it before long stretches of pure Lua, or re-enter
mana (another `call` / `cdata` / `errno`) so the snapshot is published again.
The `lj.lua` compatibility layer routes `ffi.errno` to this API when present.

### Limitations (current)

- Variadic callbacks are rejected.
- `va_list` / `__builtin_va_list` is a first-class type (`kind == "va_list"`).
  Obtain it with `mana.ffi.ctype(ns, "va_list")` or via declarations that use stdarg.
  Callbacks and ordinary calls can receive/pass `va_list` cdata; the ABI object
  is copied into the callback arena when delivered to Lua. Full `va_arg` /
  `va_start` helpers are not yet exposed - pass the cdata through to C helpers
  such as `vsnprintf`.
- Recursive / mutually-recursive C types share internal type nodes. A `CType` userdata is a handle to a live node, not an independent deep copy. Consequently:
  - `mana.ffi.metatype` applied to a type affects every cdata of that type,
  - two `CType` values that refer to the same node compare equal with `==`.
- Treat `CType` as an opaque handle.
- Pure Lua frealloc is not errno-preserving; see **errno** above.

---

## 9. Advanced Topics / Recipes

### Safe resource lifetimes

Because tasks run concurrently, any resource obtained from C (file descriptors, `malloc` blocks, library handles) must be released by the same task that acquired it, or protected by a mutex and a well-defined ownership protocol. Prefer `mana.ffi.gc(ptr, finalizer)` so the Lua GC runs the finalizer when the cdata becomes unreachable. Explicit acquire/release remains valid when lifetimes cross task boundaries.

### Sharing data without races

Prefer returning values through the `outputs` table. When a true shared mutable cell is unavoidable, create a mutex in the build context and bracket every access.

---

## 10. Reference

### Build-context only

| Function | Purpose |
|----------|---------|
| `mana.build.add_custom_task(fn, build_data)` | Declare a custom task; returns `Task` |
| `mana.build.add_docker_rest_task(api_version, path, method, body [, headers])` | Declare Docker REST task (JSON in/out); returns `Task` |
| `mana.build.add_registry_rest_task(base_url, path, method, body [, opts])` | Declare registry HTTP(S) REST task; returns `Task` |
| `mana.build.add_docker_rest_raw_task(api, path, method, body, output_path [, headers] [, opts])` | Declare Docker REST task with raw response to `output_path` |
| `mana.build.add_docker_rest_hijack_task(api, path, method, body, hijack_opts [, headers])` | Declare Docker REST hijack task |
| `mana.build.add_docker_buildkit_task(api_version, context, tag, body)` | Declare a BuildKit image-build task; returns `Task` |
| `mana.build.add_mutex()` | Create a mutex; returns `Mutex` |
| `Task:depends_on(parent)` | Add a hard dependency edge |
| `Task:runs_after(parent)` | Add a soft dependency edge |
| `Task.output` | JSON result of the task (or `mana.json.NULL`) |
| `Task.status` | `"ok"` / `"failed"` / `"skipped"` / ... |
| `Task.error_id` | Error name when failed/skipped, else `nil` |
| `Task.id` | Internal id (reports / debug) |

### Run-context only

| Function | Purpose |
|----------|---------|
| `mana.run.call_docker_rest(api_version, path, method, body [, headers])` | Immediate Docker REST call (JSON in/out) |
| `mana.run.call_registry_rest(base_url, path, method, body [, opts])` | Immediate registry HTTP(S) REST call |
| `mana.run.call_docker_rest_raw(api, path, method, body, output_path [, headers] [, opts])` | Immediate REST call; raw response to `output_path` |
| `mana.run.call_docker_rest_hijack(api, path, method, body, hijack_opts [, headers])` | Immediate REST hijack call |
| `mana.run.call_docker_buildkit(api_version, context, tag, body)` | Immediate BuildKit build |
| `mana.run.docker_set_host(docker_host)` | Rebind Docker client to a new host URI |
| `mana.run.docker_rebind_from_env()` | Rebind Docker client from current `DOCKER_HOST` |
| `Mutex:lock()` | Acquire a mutex |
| `Mutex:unlock()` | Release a mutex |

### Both contexts (selected)

Logging helpers (where exposed), the whole `mana.ffi.*` surface (with the usual caveats about global state), and ordinary Lua standard libraries.

Selected `mana.ffi.*` functions:

| Function | Purpose |
|----------|---------|
| `mana.ffi.abi(param)` | Query ABI properties (`"32bit"`, `"64bit"`, `"le"`, `"be"`, `"fpu"`, `"softfp"`, `"hardfp"`, `"eabi"`, `"win"`) |
| `mana.ffi.address_of(cd)` | Take the address of a cdata (no array decay) |
| `mana.ffi.align_of(ct)` | Alignment in bytes |
| `mana.ffi.arr_from_table(ct, tbl)` | Allocate an array cdata and initialise it from a Lua table |
| `mana.ffi.arr_index(cd, index)` | Read an array element as cdata |
| `mana.ffi.arr_new_index(cd, index, cd)` | Write an array element; `cd` must be CData (no plain Lua numbers/strings/tables) |
| `mana.ffi.arr_splat(ct, scalar_cd)` | Allocate an array CData of type `ct` with every element set from scalar CData of the element type |
| `mana.ffi.bind(ns)` | Bind a namespace to the process default symbol search (dlopen(null)) |
| `mana.ffi.bit_cast(ct, cdata)` | Same-size bit reinterpret |
| `mana.ffi.bool_from_int(cd)` | Convert scalar int(0/1)/bool cdata to a Lua boolean |
| `mana.ffi.bool_from_float(cd)` | Convert scalar float (0.0/1.0) cdata to a Lua boolean |
| `mana.ffi.call(fn, ...)` | Call a C function (all args must be cdata) |
| `mana.ffi.callback(fn_ct, lua_fn)` | Create a C callback from a Lua function |
| `mana.ffi.cdata(ct[, nelem])` | Allocate zero-filled cdata; for VLA (`T[]`) / VLS the optional `nelem` is the element count |
| `mana.ffi.cdef(ns, decls)` | Parse C declarations into the namespace |
| `mana.ffi.clear_gc(cd)` | Clear any per-object finalizer on a cdata |
| `mana.ffi.clear_metatype(ct)` | Clear the exact CType metatable association |
| `mana.ffi.ctype(ns, decl)` | Obtain a `CType` handle from a declaration string |
| `mana.ffi.enum_from_int(enum_ct, value)` | Integer -> enum; `value` must be scalar int/bool CData (not a Lua number/boolean, not enum CData) |
| `mana.ffi.errno([n])` | Read (or set) the mana errno snapshot; mirrors libc. Returns current / previous integer. Preferred over raw `__errno_location` |
| `mana.ffi.float_cast(ct, value)` | Floating-point conversion; `value` is a Lua number or scalar float CData only; result is CData suitable for `*_new_index` / `ptr_new_deref` / `mana.ffi.call` |
| `mana.ffi.float_from_int(float_ct, value)` | Integer -> float; `value` must be scalar int/bool CData (not a Lua number/boolean, not enum CData) |
| `mana.ffi.gc(cd, c_fn_cd)` | Associate a C function / function-pointer CData finalizer with a cdata |
| `mana.ffi.int64_add(a, b)` | Signed 64-bit add (wrap); operands: matching `int64_t` / `long long` cdata only (no Lua numbers) |
| `mana.ffi.int64_band(a, b)` | Signed 64-bit bitwise AND; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_bnot(a)` | Signed 64-bit bitwise NOT; operand: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_bor(a, b)` | Signed 64-bit bitwise OR; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_bxor(a, b)` | Signed 64-bit bitwise XOR; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_div(a, b)` | Signed 64-bit divide toward zero; error on divide-by-zero; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_eq(a, b)` | Signed 64-bit equality -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_le(a, b)` | Signed 64-bit less-or-equal -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_lt(a, b)` | Signed 64-bit less-than -> Lua boolean; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_mod(a, b)` | Signed 64-bit remainder (C99 sign-of-dividend); error on divide-by-zero; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_mul(a, b)` | Signed 64-bit multiply (wrap); operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_pow(a, b)` | Signed 64-bit integer power (wrap); error on negative exponent; operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_shl(a, b)` | Signed 64-bit left shift (count mod 64); operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_shr(a, b)` | Signed 64-bit arithmetic right shift (count mod 64); operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_sub(a, b)` | Signed 64-bit subtract (wrap); operands: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int64_unm(a)` | Signed 64-bit unary minus (wrap; `INT64_MIN` stays `INT64_MIN`); operand: matching `int64_t` / `long long` cdata only |
| `mana.ffi.int_cast(ct, value)` | Integer / bool conversion; `value` is a Lua number, Lua boolean, or scalar int/bool CData (not enum CData); result is CData suitable for `*_new_index` / `ptr_new_deref` / `mana.ffi.call` |
| `mana.ffi.int_from_enum(enum_cd)` | Enum -> tag integer |
| `mana.ffi.int_from_float(int_ct, value)` | Float -> integer; `value` must be scalar float CData (not a Lua number) |
| `mana.ffi.int_from_ptr(int_ct, value)` | Pointer -> integer address |
| `mana.ffi.is_cdata(x)` | Predicate: is `x` a CData userdata? |
| `mana.ffi.is_ctype(x)` | Predicate: is `x` a CType userdata? |
| `mana.ffi.load(ns, path)` | Load a dynamic library from an explicit path into a previously declared namespace |
| `mana.ffi.metakind(pred, mt)` | Attach a Lua metatable via a predicate function (first-match-wins) |
| `mana.ffi.metatype(ct, mt)` | Attach a Lua metatable to an exact CType |
| `mana.ffi.namespace(name)` | Create a logical namespace for types and symbols |
| `mana.ffi.nil_from_nullptr(cd)` | Convert a null pointer cdata to Lua nil |
| `mana.ffi.NULL` | Explicit null `void *` cdata sentinel (Lua `nil` is not a null pointer) |
| `mana.ffi.number_from_int(cd)` | Convert scalar int/bool cdata to a Lua number |
| `mana.ffi.number_from_float(cd)` | Convert scalar float cdata to a Lua number |
| `mana.ffi.offset_of(ct, field)` | Byte offset of a struct/union field |
| `mana.ffi.ptr_add(ptr_cd, n)` | Pointer + integer (scaled by element size; `void*` is byte-oriented) |
| `mana.ffi.ptr_cast(ptr_ct, value)` | Pointer reinterpret only (pointer/null/func cdata or lightuserdata); use `mana.ffi.NULL` for null |
| `mana.ffi.ptr_deref(cd)` | Dereference a pointer cdata (read) |
| `mana.ffi.ptr_new_deref(ptr_cd, cd)` | Write through a pointer cdata (store into `*ptr_cd`); `cd` must be CData |
| `mana.ffi.ptr_diff(ptr_a, ptr_b)` | Element difference `(a - b) / sizeof(*a)` as a Lua integer |
| `mana.ffi.ptr_eq(ptr_a, ptr_b)` | Pointer address equality |
| `mana.ffi.ptr_from_int(ptr_ct, value)` | Integer address -> pointer; `value` must be integer CData (not a Lua number, not enum CData) |
| `mana.ffi.ptr_le(ptr_a, ptr_b)` | Pointer address less-or-equal (compatible pointees or `void*`) |
| `mana.ffi.ptr_lt(ptr_a, ptr_b)` | Pointer address less-than (compatible pointees or `void*`) |
| `mana.ffi.ptr_sub(ptr_cd, n)` | Pointer - integer (scaled by element size) |
| `mana.ffi.runtime_size_of(cd)` | Runtime size of a CData object in bytes (VLA/VLS length included) |
| `mana.ffi.runtime_type_info(cd)` | Diagnostic table for a CData (runtime length / flex_length for VLA/VLS) |
| `mana.ffi.static_size_of(ct)` | Static size of a CType in bytes (0 for incomplete arrays / VLS prefix) |
| `mana.ffi.static_type_info(ct)` | Diagnostic table describing a CType |
| `mana.ffi.string_from_arr(arr[, len])` | Read a Lua string from a char/u8 array CData |
| `mana.ffi.string_from_ptr(ptr[, len])` | Read a Lua string from a pointer CData or NULL |
| `mana.ffi.struct_from_table(ct, tbl)` | Allocate a struct cdata and initialise it from a Lua table |
| `mana.ffi.struct_index(cd, name)` | Read a struct field as cdata |
| `mana.ffi.struct_new_index(cd, name, cd)` | Write a struct field; `cd` must be CData (use `struct_from_table` for nested aggregates) |
| `mana.ffi.struct_splat(ct, byte)` | Allocate a struct CData of type `ct` with storage byte-filled from a Lua number |
| `mana.ffi.table_from_arr(cd)` | Convert an array cdata to a Lua table (0-based keys) |
| `mana.ffi.table_from_struct(cd)` | Convert a struct cdata to a Lua table (field names as keys) |
| `mana.ffi.table_from_union(cd)` | Convert a union cdata to a Lua table |
| `mana.ffi.table_from_vec(cd)` | Convert a vector cdata to a Lua table (0-based keys) |
| `mana.ffi.type_of(cd)` | `CType` of an existing cdata |
| `mana.ffi.uint64_add(a, b)` | Unsigned 64-bit add (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only (no Lua numbers) |
| `mana.ffi.uint64_band(a, b)` | Unsigned 64-bit bitwise AND; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_bnot(a)` | Unsigned 64-bit bitwise NOT; operand: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_bor(a, b)` | Unsigned 64-bit bitwise OR; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_bxor(a, b)` | Unsigned 64-bit bitwise XOR; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_div(a, b)` | Unsigned 64-bit divide; error on divide-by-zero; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_eq(a, b)` | Unsigned 64-bit equality -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_le(a, b)` | Unsigned 64-bit less-or-equal -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_lt(a, b)` | Unsigned 64-bit less-than -> Lua boolean; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_mod(a, b)` | Unsigned 64-bit remainder; error on divide-by-zero; operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_mul(a, b)` | Unsigned 64-bit multiply (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_pow(a, b)` | Unsigned 64-bit integer power (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_shl(a, b)` | Unsigned 64-bit left shift (count mod 64); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_shr(a, b)` | Unsigned 64-bit logical right shift (count mod 64); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_sub(a, b)` | Unsigned 64-bit subtract (mod 2⁶⁴); operands: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.uint64_unm(a)` | Unsigned 64-bit two's-complement negation (mod 2⁶⁴); operand: matching `uint64_t` / `unsigned long long` cdata only |
| `mana.ffi.union_from_table(ct, tbl)` | Allocate a union cdata and initialise it from a Lua table |
| `mana.ffi.union_index(cd, name)` | Read a union field as cdata |
| `mana.ffi.union_new_index(cd, name, cd)` | Write a union field; `cd` must be CData |
| `mana.ffi.union_splat(ct, byte)` | Allocate a union CData of type `ct` with storage byte-filled from a Lua number |
| `mana.ffi.vec_add(a, b)` | Element-wise vector add; both operands must be same-length vector cdata (no scalar splat) |
| `mana.ffi.vec_band(a, b)` | Element-wise vector bitwise AND (integer lanes only); both operands same-length vector cdata |
| `mana.ffi.vec_bnot(a)` | Element-wise vector bitwise NOT (integer lanes only) |
| `mana.ffi.vec_bor(a, b)` | Element-wise vector bitwise OR (integer lanes only); both operands same-length vector cdata |
| `mana.ffi.vec_bxor(a, b)` | Element-wise vector bitwise XOR (integer lanes only); both operands same-length vector cdata |
| `mana.ffi.vec_div(a, b)` | Element-wise vector divide; error on divide-by-zero; both operands same-length vector cdata |
| `mana.ffi.vec_from_table(ct, tbl)` | Allocate a vector cdata and initialise it from a Lua table |
| `mana.ffi.vec_index(cd, index)` | Read a vector element as cdata |
| `mana.ffi.vec_mod(a, b)` | Element-wise vector remainder; error on divide-by-zero; both operands same-length vector cdata |
| `mana.ffi.vec_mul(a, b)` | Element-wise vector multiply; both operands same-length vector cdata |
| `mana.ffi.vec_new_index(cd, index, cd)` | Write a vector lane; `cd` must be CData |
| `mana.ffi.vec_pow(a, b)` | Element-wise vector integer/float power; integer path errors on negative exponent; both operands same-length vector cdata |
| `mana.ffi.vec_shl(a, b)` | Element-wise vector left shift (integer lanes; count mod 64); both operands same-length vector cdata |
| `mana.ffi.vec_shr(a, b)` | Element-wise vector right shift (integer lanes; arithmetic for signed, logical for unsigned; count mod 64); both operands same-length vector cdata |
| `mana.ffi.vec_splat(ct, scalar_cd)` | Allocate a vector CData of type `ct` with every lane set from scalar CData of the element type |
| `mana.ffi.vec_sub(a, b)` | Element-wise vector subtract; both operands same-length vector cdata |
| `mana.ffi.vec_unm(a)` | Element-wise vector unary minus |

### Log levels (quick reminder)

`verbose` < `debug` < `note` < `info` < `warning` < `error` < `fatal`

---

## 11. Known limitations (0.1.0 alpha)

- No CLI flag to set the log level.
- Variadic callbacks remain unsupported.
- First-class `va_list` is supported as an opaque ABI object; `va_arg` helpers are not yet provided.
- The project is Linux-only.
- The Lua VM frealloc path does not preserve libc `errno`. Use `mana.ffi.errno()`
  and mana-driven allocations/`call` for the post-call guarantee; pure Lua GC
  between observations can still clobber libc errno.

This document will grow as the 0.1.0 milestone is completed. Contributions that keep the same explicit, no-magic style are welcome.


### Interactive hijack and the task graph

`hijack_mode=session` serialises on a process-wide Docker client lock (`interactive_mutex`)
so concurrent DAG workers cannot interleave process stdio. Prefer a single interactive
task (or a clear dependency chain) in declarative mana graphs. Local terminal raw mode
and SIGWINCH resize are not applied automatically.


### Attach-then-start (`start_after_attach`)

For non-detach `docker run` parity, open a hijack attach first, then start the
container so no early output is lost:

```lua
mana.run.call_docker_rest_hijack(ver, "/containers/" .. id .. "/attach",
  "POST", {
    stream = true,
    stdout = true,
    stderr = true,
  }, {
    mode = "session",
    start_after_attach = true, -- POST /containers/{id}/start after upgrade
    tty = false,
    stdio = true,
  })
```

`start_after_attach` only applies when the endpoint is `/containers/{id}/attach`.
The start request uses a separate connection; the hijacked socket is never reused.
