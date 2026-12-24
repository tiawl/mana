//! Task scheduler and dependency-graph orchestrator.
//!
//! Owns the directed acyclic graph of tasks (request, custom, and the
//! synthetic init task).  Tasks run concurrently via `std.Io.Group`; a
//! parent is released only after all of its children have finished.  The
//! module exposes a thin public API used by the scripting layer to register
//! tasks and declare dependencies during the build context, then executes
//! the graph in the run context.
//!
//! Task failure isolation:
//! - Each task ends in one of: ok, failed, skipped.
//! - Recoverable failures (script errors, selected Docker/network errors)
//!   mark the task failed, store the error id on the node, report via
//!   `report.fail` (no process exit), and let independent siblings continue.
//! - Dependents of a failed or skipped task are themselves skipped (still
//!   spawned, but their body is not run), unless the edge was declared soft
//!   with `taskRunsAfter`.
//! - Custom tasks inspect dependency outcomes via `Task.output` / `Task.status`
//!   / `Task.error_id` on the Task userdata they closed over (or received in
//!   build_data).  By the time a custom task body runs, every dependency has
//!   reached a terminal status.
//! - After the whole group finishes, statuses are aggregated into a single
//!   process exit code (`report.ExitCode`) with a per-task summary.  The
//!   user Lua `report` callback may intercept printing and claim termination.
//!
//! Performance notes (task model):
//! - Spawn idempotency uses an atomic CAS on `spawned` (no per-task mutex).
//! - Cycle detection uses a single colour map instead of two HashMaps.
//! - Adjacency is a single arena-backed CSR graph (child/parent edges + soft
//!   flags); each task only stores index ranges after `sealGraph`.
//! - Soft-dependency membership is O(1) via parallel soft flags (build path
//!   uses an AutoHashMap until seal).
//! - Task outputs are shared via refcounted `json.Ref` / lazy `View` userdata;
//!   avoid materialising large trees into Lua unless the script needs them.
//! - Custom tasks borrow a coroutine from a fixed-size Lua thread pool instead
//!   of allocating one `newThread()` per task; threads are reset with
//!   `closeThread` and returned to the free list after each run.

const std = @import("std");
const zlua = @import("zlua");
const json = @import("json");
const report = @import("report");
const client = @import("docker");

pub const Task = @import("Task.zig");
const Scheduler = @import("Scheduler.zig");

var singleton: Scheduler = undefined;

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, pool_size: usize) void {
    singleton.init(gpa, io, environ, pool_size);
}

pub fn deinit() void {
    singleton.deinit();
}

// Must be called once the main Lua VM exists (after `zlua.Lua.init` + `openLibs`).
// Pre-creates `pool_size` coroutines anchored in the registry so custom tasks
// can borrow them instead of allocating one thread per task.
pub fn initLuaPool(main_vm: *zlua.Lua, pool_size: usize) void {
    singleton.initLuaPool(main_vm, pool_size);
}

pub fn taskDependsOn(child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskDependsOn(child_id, parent_id);
}

// Soft dependency: child still waits for parent, but a failed/skipped parent
// does not force the child to be skipped.  The child body runs and can inspect
// statuses[parent].status / .error_id.
pub fn taskRunsAfter(child_id: u32, parent_id: u32) error{ UndefinedChildTaskId, UndefinedParentTaskId }!void {
    try singleton.taskRunsAfter(child_id, parent_id);
}

// Takes ownership of `input_ref` (one retain held by the task).
pub fn newRequestTask(id: u32, input_ref: *json.Ref) error{DuplicatedTaskId}!void {
    try singleton.newRequestTask(id, input_ref);
}

pub fn newCustomTask(id: u32, func_ref: i32, build_data_ref: i32) error{DuplicatedTaskId}!void {
    try singleton.newCustomTask(id, func_ref, build_data_ref);
}

// Look up a registered task node by id.  Used by the scripting layer to
// back `Task.output` / `Task.status` / `Task.error_id` on Lua userdata.
pub fn getTask(id: u32) ?*Task {
    return singleton.tasks.get(id);
}

// Run the task graph and return the aggregated process exit code.
// Callers (script / main) should pass this to `report.exit` so the user Lua
// `report` callback can intercept termination in one place.
pub fn run() report.ExitCode {
    return singleton.run();
}

// Forward Docker client errors to the caller.  Classification into
// task-failed vs process-fatal happens at the call site (RequestTask or
// the run-context Lua helpers) so recoverable failures can be isolated.
pub fn sendRequestValue(input: *std.json.Value) client.SendRequestValueError!std.json.Value {
    return client.sendRequestValue(input);
}

pub const isTaskScopedRequestError = Scheduler.isTaskScopedRequestError;

pub fn rebindHost(gpa: std.mem.Allocator, io: std.Io, new_host: []const u8) !void {
    try client.rebindHost(gpa, io, new_host);
}

pub fn rebindFromEnviron(gpa: std.mem.Allocator, io: std.Io) !void {
    try client.rebindFromEnviron(gpa, io);
}
