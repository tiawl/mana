//! Docker Engine HTTP client.
//!
//! Talks to the daemon over a Unix socket or TCP connection (honouring
//! `DOCKER_HOST`).  Supports ordinary REST requests and BuildKit-style
//! builds that stream a tar context.  All public entry points take or
//! return JSON values so they can be driven directly from Lua tasks.
//!
//! Performance notes:
//! - A small free-list reuses Plain connections across requests (avoids
//!   repeated connect + buffer allocation when the daemon keeps the socket).
//! - Response lines are parsed in-place from a retained writer buffer
//!   (no per-line toOwnedSlice + free).
//! - BuildKit context walk opens files relative to the context dir (no
//!   per-entry path resolveAlloc).

const std = @import("std");
const buildkit = @import("buildkit").v1;
const protobuf = @import("protobuf");
const report = @import("report");
const json = @import("json");
const pkg = @import("pkg");
const Terminal = @import("Terminal.zig");

fn trim(slice: []const u8) []const u8 {
    return std.mem.trim(u8, slice, &std.ascii.whitespace);
}

// Single-allocation wrapper around std.http.Client.Connection.
//
// Layout in one contiguous block: [Plain | host bytes | read buf | write buf].
// This avoids separate allocations for the host string and the socket buffers
// and makes destroy() a single free of the whole slab.  Connections may be
// returned to DockerClient.idle for reuse when the request completes cleanly.
const Plain = struct {
    connection: std.http.Client.Connection,

    fn create(http_client: *std.http.Client, remote_host: []const u8, port: u16, stream: std.Io.net.Stream) std.mem.Allocator.Error!*@This() {
        const io = http_client.io;
        const gpa = http_client.allocator;
        const alloc_len = allocLen(http_client, remote_host.len);
        const base = try gpa.alignedAlloc(u8, .of(@This()), alloc_len);
        const host_buffer = base[@sizeOf(@This())..][0..remote_host.len];
        const socket_read_buffer = host_buffer.ptr[host_buffer.len..][0..http_client.read_buffer_size];
        const socket_write_buffer = socket_read_buffer.ptr[socket_read_buffer.len..][0..http_client.write_buffer_size];
        std.debug.assert(base.ptr + alloc_len == socket_write_buffer.ptr + socket_write_buffer.len);
        @memcpy(host_buffer, remote_host);
        const plain: *@This() = @ptrCast(base);
        plain.* = .{
            .connection = .{
                .client = http_client,
                .stream_writer = stream.writer(io, socket_write_buffer),
                .stream_reader = stream.reader(io, socket_read_buffer),
                .pool_node = .{},
                .port = port,
                .host_len = @intCast(remote_host.len),
                .proxied = false,
                .closing = false,
                .protocol = .plain,
            },
        };
        return plain;
    }

    fn destroy(plain: *@This()) void {
        const connection = &plain.connection;
        const gpa = connection.client.allocator;
        const base: [*]align(@alignOf(@This())) u8 = @ptrCast(plain);
        gpa.free(base[0..allocLen(connection.client, connection.host_len)]);
    }

    fn allocLen(http_client: *std.http.Client, host_len: usize) usize {
        return @sizeOf(@This()) + host_len + http_client.read_buffer_size + http_client.write_buffer_size;
    }
};

fn checkUnixSocket(io: std.Io, path: []const u8) !void {
    if (path.len == 0) return error.FileNotFound;
    const cwd = std.Io.Dir.cwd();
    const stat = try cwd.statFile(io, path, .{});
    if (stat.kind != .unix_domain_socket) return error.NotAUnixSocket;
}

inline fn toHeaderCase(snake_case_str: []u8) void {
    snake_case_str[0] = std.ascii.toUpper(snake_case_str[0]);
    while (std.mem.indexOfScalar(u8, snake_case_str, '_')) |i| {
        snake_case_str[i] = '-';
        snake_case_str[i + 1] = std.ascii.toUpper(snake_case_str[i + 1]);
    }
}

// Resolved Docker daemon endpoint.
//
// Defaults to the local Unix socket.  When DOCKER_HOST is set,
// DockerClient.init parses it (accepting both full URIs and bare paths) and
// replaces this with either a unix or tcp host. `name` is owned by `gpa`
// when non-null; the default static path does not need freeing.
const DockerHost = @import("DockerHost.zig");

var singleton: DockerClient = undefined;

// Error taxonomy for the client surface.
//
// Connect*   - opening a Unix or TCP stream to the daemon.
// SendInner  - shared request path (URL build, HTTP exchange, response parse).
// WriteCtx*  - packing a local directory into a tar archive for BuildKit.
// SendRestError / SendBuildkitError - REST vs BuildKit entry points.
// SendRequestValueError             - public API; also rejects non-object JSON input.
const ConnectUnixError = std.Io.net.UnixAddress.InitError || std.Io.net.UnixAddress.ConnectError || std.Io.Cancelable || std.mem.Allocator.Error;
const ConnectTcpError = std.http.Client.ConnectTcpError || std.Io.net.HostName.ValidateError;
const ConnectError = ConnectUnixError || ConnectTcpError;
const SendInnerError = std.Io.Cancelable || ConnectError || std.Io.Writer.Error || std.Uri.ParseError || std.http.Client.RequestError || std.mem.Allocator.Error || std.http.Client.Request.ReceiveHeadError || std.Io.Writer.Error || Response.Interface.ProcessError || std.json.ParseError(std.json.Scanner) || error{ UnsupportedCompressionMethod, UnsupportedParameterJsonKind, DockerHttpStatus, InvalidHttpHeaderName, InvalidHttpHeaderValue, BodyFileTooLarge, BodyFileReadFailed, BodyStdinTooLarge, BodyStdinReadFailed, BodyStreamReadFailed, BodyStreamWriteFailed, ConflictingRequestBody, OutputPathWriteFailed, InvalidResponseMode, HijackFailed, HijackUnexpectedStatus, HijackStdinFailed, HijackCancelled };
const WriteCtxArchiveError = error{ NameTooLong, OctalOverflow } || std.Io.Dir.OpenError || std.mem.Allocator.Error || std.Io.Dir.SelectiveWalker.Error || std.Io.File.OpenError || std.Io.Reader.StreamError || std.Io.Writer.Error || std.tar.Writer.WriteFileError;
const SendRestError = SendInnerError;
const SendBuildkitError = SendInnerError || WriteCtxArchiveError || std.Io.Dir.StatFileError || error{ CtxIsNotDir, UnsupportedCompressionMethod };
// Registry REST talks to an arbitrary HTTP(S) host (not the Docker Engine).
// RegistryUnauthorized is reserved for callers that opt into hard-fail on 401;
// the default path returns a structured JSON object (status + www_authenticate)
// so Lua can drive challenge-based token acquisition without string-matching errors.
const SendRegistryRestError = SendInnerError || error{ RegistryUrlInvalid, RegistryConnectFailed, RegistryTlsUnsupported, RegistryHttpStatus, RegistryUnauthorized };
pub const SendRequestValueError = SendRestError || SendBuildkitError || SendRegistryRestError || error{UnexpectedInputJsonKind};

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, max_idle_connections: usize) void {
    singleton.init(gpa, io, environ, max_idle_connections);
}

pub fn deinit() void {
    singleton.deinit();
}

pub fn rebindHost(gpa: std.mem.Allocator, io: std.Io, new_host_uri: []const u8) !void {
    try singleton.rebindHost(gpa, io, new_host_uri);
}

pub fn rebindFromEnviron(gpa: std.mem.Allocator, io: std.Io) !void {
    try singleton.rebindFromEnviron(gpa, io);
}

// Public entry point used by the scheduler.  Dispatches on the top-level
// JSON key:
//   "docker_rest"     - ordinary Engine API calls
//   "docker_buildkit" - image builds that stream a tar context
//   "registry_rest"   - HTTP(S) calls to an arbitrary registry / OCI host
pub fn sendRequestValue(input: *std.json.Value) SendRequestValueError!std.json.Value {
    if (std.meta.activeTag(input.*) != .object) return error.UnexpectedInputJsonKind;

    if (input.object.getPtr("docker_rest")) |req_body| {
        return singleton.sendRest(req_body);
    } else if (input.object.getPtr("docker_buildkit")) |req_body| {
        return singleton.sendBuildkit(req_body);
    } else if (input.object.getPtr("registry_rest")) |req_body| {
        return singleton.sendRegistryRest(req_body);
    } else unreachable;
}

// Process-wide Docker client state (singleton).
//
// Connections are opened concurrently: std.http.Client documents that
// connection open/acquire is thread-safe, while individual Requests are not.
// Each sendInner owns a private connection + Request for the duration of the
// call.  After a successful exchange the connection is returned to `idle`
// (bounded free list) so the next request can skip connect + Plain alloc.
// A process-wide mutex is not held across ordinary REST I/O so independent
// Docker tasks progress in parallel; only the idle list is locked briefly.
// Hijack sessions (hijack_mode=session) take interactive_mutex for the whole
// session so parallel DAG workers cannot interleave process stdio.
const DockerClient = struct {
    arena: std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    http_client: std.http.Client,
    host: DockerHost,
    verbose: bool,
    // Idle Plain connections eligible for reuse.  Guarded by idle_mutex.
    max_idle_connections: usize,
    idle: std.ArrayList(*std.http.Client.Connection),
    idle_mutex: std.Io.Mutex,
    // Serialises hijack_mode=session across parallel DAG workers (process stdio).
    interactive_mutex: std.Io.Mutex,
    environ: *const std.process.Environ,

    // Parse DOCKER_HOST (if set) into self.host.  On any parse / validation
    // failure we log a warning and keep the default Unix socket - the
    // client remains usable rather than aborting startup.
    fn init(self: *@This(), gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, max_idle_connections: usize) void {
        self.arena = .init(std.heap.page_allocator);
        self.gpa = gpa;
        self.http_client = .{
            .allocator = gpa,
            .io = io,
        };
        self.host = .default;
        self.verbose = environ.containsConstant("VERBOSE");
        self.max_idle_connections = max_idle_connections;
        self.idle = .empty;
        self.idle_mutex = .init;
        self.interactive_mutex = .init;
        self.environ = environ;

        if (self.environ.getAlloc(self.gpa, "DOCKER_HOST")) |*docker_host| {
            defer self.gpa.free(docker_host.*);
            self.host = DockerHost.parse(self.gpa, docker_host.*) catch |err| {
                report.warn(err, "Failed to parse DOCKER_HOST. Using default host.", .{});
                return;
            };
            if (self.host.scheme == .unix) {
                checkUnixSocket(self.http_client.io, self.host.name) catch {
                    report.warn(error.UnexpectedDockerHost, "DOCKER_HOST uri path doesn't exist or isn't a unix socket. Using default host.", .{});
                    self.host.deinit();
                    self.host = .default;
                    return;
                };
            }
        } else |_| {}
    }

    // Close every idle + pool-held connection and free the owned Host name.
    // Plain-allocated connections are destroyed via Plain.destroy; any
    // std-managed ones use Connection.destroy.
    fn deinit(self: *@This()) void {
        self.host.deinit();
        const io = self.http_client.io;

        // Drain our reuse free-list first.
        for (self.idle.items) |conn| {
            conn.stream_reader.stream.close(io);
            const plain: *Plain = @alignCast(@fieldParentPtr("connection", conn));
            plain.destroy();
        }
        self.idle.deinit(self.gpa);

        const pool = &self.http_client.connection_pool;
        while (pool.used.popFirst()) |node| {
            const conn: *std.http.Client.Connection = @alignCast(@fieldParentPtr("pool_node", node));
            conn.stream_reader.stream.close(io);
            const plain: *Plain = @alignCast(@fieldParentPtr("connection", conn));
            plain.destroy();
        }
        while (pool.free.popFirst()) |node| {
            const conn: *std.http.Client.Connection = @alignCast(@fieldParentPtr("pool_node", node));
            conn.destroy(io);
        }
        pool.free_len = 0;
        self.arena.deinit();
        self.http_client.deinit();
    }

    // Rebind the client to a new Docker endpoint. Drains the idle connection
    // pool (old sockets are invalid for the new host). Fails with
    // `error.ClientBusy` if a hijack session currently holds the interactive
    // mutex. In-flight REST calls that already hold a connection finish on
    // the previous host; subsequent `connect` uses the new host.
    fn rebindHost(self: *@This(), gpa: std.mem.Allocator, io: std.Io, new_host_uri: []const u8) !void {
        // Prevent concurrent rebinds / connect races while we swap.
        self.idle_mutex.lock(io) catch return error.ClientBusy;
        defer self.idle_mutex.unlock(io);

        // Fail (do not block indefinitely) if a hijack session is open.
        self.interactive_mutex.lock(io) catch return error.ClientBusy;
        defer self.interactive_mutex.unlock(io);

        // Drain idle pool - every pooled connection belongs to the old host.
        for (self.idle.items) |conn| {
            conn.stream_reader.stream.close(io);
            const plain: *Plain = @alignCast(@fieldParentPtr("connection", conn));
            plain.destroy();
        }
        self.idle.clearRetainingCapacity();

        var new_host = try DockerHost.parse(gpa, new_host_uri);
        errdefer new_host.deinit();

        if (new_host.scheme == .unix) try checkUnixSocket(io, new_host.name);

        self.host.deinit();
        self.host = new_host;
    }

    // Re-read DOCKER_HOST from the process environment and rebind.
    fn rebindFromEnviron(self: *@This(), gpa: std.mem.Allocator, io: std.Io) !void {
        if (self.environ.getAlloc(gpa, "DOCKER_HOST")) |*docker_host| {
            defer gpa.free(docker_host.*);
            try self.rebindHost(gpa, io, docker_host.*);
            // Unset or unreadable: fall back to the default Unix socket.
        } else |_| try self.rebindHost(gpa, io, "unix://var/run/docker.sock");
    }

    fn connectUnix(self: *@This()) ConnectUnixError!*std.http.Client.Connection {
        const path = self.host.name;

        const ua = try std.Io.net.UnixAddress.init(path);
        var stream = try ua.connect(self.http_client.io);
        errdefer stream.close(self.http_client.io);

        const pc = try Plain.create(&self.http_client, path, 0, stream);
        return &pc.connection;
    }

    fn connectTcp(self: *@This()) ConnectTcpError!*std.http.Client.Connection {
        const host_name = try std.Io.net.HostName.init(self.host.name);
        var stream = try host_name.connect(self.http_client.io, self.host.port, .{ .mode = .stream });
        errdefer stream.close(self.http_client.io);

        const pc = try Plain.create(&self.http_client, self.host.name, self.host.port, stream);
        return &pc.connection;
    }

    // Prefer a reused idle connection; otherwise open a fresh stream.
    fn connect(self: *@This()) ConnectError!*std.http.Client.Connection {
        self.idle_mutex.lock(self.http_client.io) catch {};
        if (self.idle.items.len > 0) {
            const conn = self.idle.pop().?;
            self.idle_mutex.unlock(self.http_client.io);
            // Reset connection flags for a new request on the same stream.
            conn.closing = false;
            return conn;
        }
        self.idle_mutex.unlock(self.http_client.io);

        return switch (self.host.scheme) {
            .unix => try self.connectUnix(),
            .tcp => try self.connectTcp(),
        };
    }

    // Return a healthy connection to the idle list, or destroy it.
    // `reusable` is false on request errors / when the peer closed.
    fn releaseConnection(self: *@This(), connection: *std.http.Client.Connection, reusable: bool) void {
        const io = self.http_client.io;

        // Detach from std.http.Client pool lists if present.
        const pool = &self.http_client.connection_pool;
        pool.mutex.lockUncancelable(io);
        if (connection.pool_node.next != null or connection.pool_node.prev != null) {
            pool.used.remove(&connection.pool_node);
        }
        pool.mutex.unlock(io);

        if (reusable and !connection.closing) {
            self.idle_mutex.lock(io) catch {
                connection.stream_reader.stream.close(io);
                const plain: *Plain = @alignCast(@fieldParentPtr("connection", connection));
                plain.destroy();
                return;
            };
            if (self.idle.items.len < self.max_idle_connections) {
                self.idle.append(self.gpa, connection) catch {
                    self.idle_mutex.unlock(io);
                    connection.stream_reader.stream.close(io);
                    const plain: *Plain = @alignCast(@fieldParentPtr("connection", connection));
                    plain.destroy();
                    return;
                };
                self.idle_mutex.unlock(io);
                return;
            }
            self.idle_mutex.unlock(io);
        }

        connection.stream_reader.stream.close(io);
        const plain: *Plain = @alignCast(@fieldParentPtr("connection", connection));
        plain.destroy();
    }

    fn verboseRequest(self: @This(), req: *const std.http.Client.Request) void {
        if (!self.verbose) return;
        report.debug(.{ .scope = .request, .method = req.method, .path = req.uri.path.percent_encoded, .version = req.version, .host = req.uri.host.?.percent_encoded });
        const info = @typeInfo(@TypeOf(req.headers)).@"struct";
        inline for (0..info.field_names.len) |i| {
            if (info.field_types[i] == std.http.Client.Request.Headers.Value) {
                switch (@field(req.headers, info.field_names[i])) {
                    .override => |overriden| {
                        var header_case_field_name: [info.field_names[i].len]u8 = undefined;
                        @memcpy(&header_case_field_name, info.field_names[i]);
                        toHeaderCase(&header_case_field_name);
                        report.debug(.{ .scope = .request, .key = &header_case_field_name, .value = overriden });
                    },
                    else => {},
                }
            }
        }
        for (req.extra_headers) |header| report.debug(.{ .scope = .request, .key = &header.name, .value = header.value });

        for (req.privileged_headers) |header| report.debug(.{ .scope = .request, .key = &header.name, .value = header.value });
    }

    fn verboseResponse(self: @This(), http_response: *const std.http.Client.Response) void {
        if (!self.verbose) return;
        var http_response_it = http_response.head.iterateHeaders();
        report.debug(.{ .scope = .response, .code = @backingInt(http_response.head.status), .status = @tagName(http_response.head.status) });

        while (http_response_it.next()) |header| report.debug(.{ .scope = .response, .key = &header.name, .value = header.value });
    }

    // Shared HTTP request path used by both REST and BuildKit sends.
    //
    // Acquires a connection from the idle free-list or opens a new one, builds
    // the URL from version/endpoint/parameters, performs the exchange on a
    // request-local `Request` (not shared across tasks), and feeds each
    // response chunk through `response.process`.  On success the connection
    // is returned to the idle list for reuse; on failure it is destroyed.
    // Concurrent calls from different scheduler tasks run true parallel
    // Docker I/O.
    //
    // JSON response lines are parsed into `gpa` for REST (moved into the
    // output array, then wrapped by `json.Ref.initOwned` - no deep clone) or
    // into a request-local arena for BuildKit (transient status inspection).

    // Validate a single HTTP header name/value for use as extra_headers.
    // Rejects CR/LF (response-splitting), empty names, and oversized values.
    const max_header_name_len: usize = 256;
    const max_header_value_len: usize = 16 * 1024;

    fn validateHttpHeaderName(name: []const u8) error{InvalidHttpHeaderName}!void {
        if (name.len == 0 or name.len > max_header_name_len) return error.InvalidHttpHeaderName;
        for (name) |c| {
            // RFC 7230 token characters (subset): exclude separators and CTL.
            const ok = (c >= '0' and c <= '9') or (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z') or c == '!' or c == '#' or c == '$' or c == '%' or c == '&' or c == '\'' or c == '*' or c == '+' or c == '-' or c == '.' or c == '^' or c == '_' or c == '`' or c == '|' or c == '~';
            if (!ok) return error.InvalidHttpHeaderName;
        }
    }

    fn validateHttpHeaderValue(value: []const u8) error{InvalidHttpHeaderValue}!void {
        if (value.len > max_header_value_len) return error.InvalidHttpHeaderValue;
        for (value) |c| {
            if (c == '\r' or c == '\n') return error.InvalidHttpHeaderValue;
        }
    }

    // Collect optional "headers" object from a docker_rest / docker_buildkit
    // request body into an owned slice of std.http.Header. Caller frees names,
    // values, and the slice via the returned list's items + deinit.
    fn collectExtraHeaders(self: *@This(), req_body: *const std.json.Value, list: *std.ArrayListUnmanaged(std.http.Header)) error{ UnsupportedParameterJsonKind, InvalidHttpHeaderName, InvalidHttpHeaderValue, OutOfMemory }!void {
        const headers_val = req_body.object.getPtr("headers") orelse return;
        if (headers_val.* != .object) return error.UnsupportedParameterJsonKind;
        var it = headers_val.object.iterator();
        while (it.next()) |entry| {
            try validateHttpHeaderName(entry.key_ptr.*);
            const value: []const u8 = switch (entry.value_ptr.*) {
                .string => |s| s,
                else => return error.UnsupportedParameterJsonKind,
            };
            try validateHttpHeaderValue(value);
            const name_owned = try self.gpa.dupe(u8, entry.key_ptr.*);
            errdefer self.gpa.free(name_owned);
            const value_owned = try self.gpa.dupe(u8, value);
            errdefer self.gpa.free(value_owned);
            try list.append(self.gpa, .{ .name = name_owned, .value = value_owned });
        }
    }

    const max_body_file_bytes: usize = 512 * 1024 * 1024; // 512 MiB hard cap

    const ResponseMode = enum { json, raw, hijack };

    const HijackMode = enum {
        // Drain the upgraded stream until EOF, demux offline, then optionally
        // mirror to process stdio and return JSON (default).
        collect,
        // Live session: read the post-upgrade stream in chunks; demux / write to
        // process stdio as data arrives; optionally copy process stdin concurrently
        // until EOF / peer close. One session at a time (interactive_mutex).
        // When the process is attached to a local TTY (stdin+stdout areatty) and
        // the request asks for tty+stdin+stdio, session mode automatically puts
        // the local terminal into raw mode and forwards SIGWINCH as Engine
        // resize requests (POST .../resize?h=&w=) so the remote PTY tracks the
        // local window size. Terminal state and the signal handler are restored
        // when the session ends.
        session,
    };

    fn parseHijackMode(req_body: *const std.json.Value) HijackMode {
        const v = req_body.object.getPtr("hijack_mode") orelse return .collect;
        if (v.* != .string) return .collect;
        if (std.mem.eql(u8, v.string, "session")) return .session;
        return .collect;
    }

    fn jsonBoolField(req_body: *const std.json.Value, key: []const u8, default: bool) bool {
        const v = req_body.object.getPtr(key) orelse return default;
        return switch (v.*) {
            .bool => |b| b,
            else => default,
        };
    }

    // When true on a hijack attach request, POST /containers/{id}/start on a
    // fresh connection after the upgrade succeeds and before draining the
    // stream (official attach-then-start ordering so early output is not lost).
    fn jsonStartAfterAttach(req_body: *const std.json.Value) bool {
        return jsonBoolField(req_body, "start_after_attach", false);
    }

    // Extract container id from an attach endpoint path:
    //   /containers/{id}/attach  or  /containers/{id}/attach?...
    fn containerIdFromAttachEndpoint(endpoint: []const u8) ?[]const u8 {
        // Accept "/containers/{id}/attach" and "/containers/{id}/attach?...".
        const prefix = "/containers/";
        if (!std.mem.startsWith(u8, endpoint, prefix)) return null;
        const rest = endpoint[prefix.len..];
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
        if (slash == 0) return null;
        const after = rest[slash + 1 ..];
        if (!std.mem.startsWith(u8, after, "attach")) return null;
        // after may be "attach" or "attach?stream=true&..."
        if (after.len > 6 and after[6] != '?' and after[6] != '/') return null;
        return rest[0..slash];
    }

    // POST /{version}/containers/{id}/start on a new connection (not the hijacked one).
    fn postContainerStart(self: *@This(), version: []const u8, container_id: []const u8) !void {
        const start_conn = try self.connect();
        var start_reusable = false;
        defer self.releaseConnection(start_conn, start_reusable);

        var url: std.Io.Writer.Allocating = .init(self.gpa);
        defer url.deinit();
        try url.writer.writeAll("http://");
        try url.writer.writeAll(version);
        try url.writer.writeAll("/containers/");
        try url.writer.writeAll(container_id);
        try url.writer.writeAll("/start");

        const uri = try std.Uri.parse(url.written());
        var req = try self.http_client.request(.POST, uri, .{
            .connection = start_conn,
            .headers = .{
                .user_agent = .{ .override = pkg.user_agent },
                .content_type = .{ .override = "application/json" },
            },
            .keep_alive = true,
        });
        defer {
            req.connection = null;
            req.deinit();
        }
        // Engine /start expects no body (204 No Content on success).
        try req.sendBodiless();
        const redirect_buffer = try self.gpa.alloc(u8, 8 * 1024);
        defer self.gpa.free(redirect_buffer);
        var http_response = try req.receiveHead(redirect_buffer);
        if (http_response.head.status.class() != .success) return error.HijackFailed;
        // 204 has no body; avoid blocking forever on keep-alive.
        const no_body = http_response.head.content_length == 0 or
            @backingInt(http_response.head.status) == 204;
        if (!no_body) {
            var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer body_aw.deinit();
            var transfer_buffer: [64]u8 = undefined;
            var decompress: std.http.Decompress = undefined;
            const reader = http_response.readerDecompressing(&transfer_buffer, &decompress, &.{});
            _ = reader.streamRemaining(&body_aw.writer) catch {};
        }
        start_reusable = true;
    }

    // Extract exec id from an exec-start endpoint path:
    //   /exec/{id}/start  or  /exec/{id}/start?...
    fn execIdFromStartEndpoint(endpoint: []const u8) ?[]const u8 {
        const prefix = "/exec/";
        if (!std.mem.startsWith(u8, endpoint, prefix)) return null;
        const rest = endpoint[prefix.len..];
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
        if (slash == 0) return null;
        const after = rest[slash + 1 ..];
        if (!std.mem.startsWith(u8, after, "start")) return null;
        if (after.len > 5 and after[5] != '?' and after[5] != '/') return null;
        return rest[0..slash];
    }

    // POST /{version}/containers/{id}/resize?h=&w= on a fresh connection.
    fn postContainerResize(self: *@This(), version: []const u8, container_id: []const u8, h: u16, w: u16) void {
        const conn = self.connect() catch return;
        var reusable = false;
        defer self.releaseConnection(conn, reusable);

        var url: std.Io.Writer.Allocating = .init(self.gpa);
        defer url.deinit();
        url.writer.print("http://{s}/containers/{s}/resize?h={d}&w={d}", .{ version, container_id, h, w }) catch return;

        const uri = std.Uri.parse(url.written()) catch return;
        var req = self.http_client.request(.POST, uri, .{
            .connection = conn,
            .headers = .{
                .user_agent = .{ .override = pkg.user_agent },
                .content_type = .{ .override = "application/json" },
            },
            .keep_alive = true,
        }) catch return;
        defer {
            req.connection = null;
            req.deinit();
        }
        req.sendBodiless() catch return;
        const redirect_buffer = self.gpa.alloc(u8, 8 * 1024) catch return;
        defer self.gpa.free(redirect_buffer);
        var http_response = req.receiveHead(redirect_buffer) catch return;
        if (http_response.head.status.class() != .success) return;
        const no_body = http_response.head.content_length == 0 or
            @backingInt(http_response.head.status) == 204;
        if (!no_body) {
            var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer body_aw.deinit();
            var transfer_buffer: [64]u8 = undefined;
            var decompress: std.http.Decompress = undefined;
            const reader = http_response.readerDecompressing(&transfer_buffer, &decompress, &.{});
            _ = reader.streamRemaining(&body_aw.writer) catch {};
        }
        reusable = true;
    }

    // POST /{version}/exec/{id}/resize?h=&w= on a fresh connection.
    fn postExecResize(self: *@This(), version: []const u8, exec_id: []const u8, h: u16, w: u16) void {
        const conn = self.connect() catch return;
        var reusable = false;
        defer self.releaseConnection(conn, reusable);

        var url: std.Io.Writer.Allocating = .init(self.gpa);
        defer url.deinit();
        url.writer.print("http://{s}/exec/{s}/resize?h={d}&w={d}", .{ version, exec_id, h, w }) catch return;

        const uri = std.Uri.parse(url.written()) catch return;
        var req = self.http_client.request(.POST, uri, .{
            .connection = conn,
            .headers = .{
                .user_agent = .{ .override = pkg.user_agent },
                .content_type = .{ .override = "application/json" },
            },
            .keep_alive = true,
        }) catch return;
        defer {
            req.connection = null;
            req.deinit();
        }
        req.sendBodiless() catch return;
        const redirect_buffer = self.gpa.alloc(u8, 8 * 1024) catch return;
        defer self.gpa.free(redirect_buffer);
        var http_response = req.receiveHead(redirect_buffer) catch return;
        if (http_response.head.status.class() != .success) return;
        const no_body = http_response.head.content_length == 0 or
            @backingInt(http_response.head.status) == 204;
        if (!no_body) {
            var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer body_aw.deinit();
            var transfer_buffer: [64]u8 = undefined;
            var decompress: std.http.Decompress = undefined;
            const reader = http_response.readerDecompressing(&transfer_buffer, &decompress, &.{});
            _ = reader.streamRemaining(&body_aw.writer) catch {};
        }
        reusable = true;
    }

    // Target of an interactive resize (container attach vs exec start).
    const ResizeTarget = union(enum) {
        container: []const u8,
        exec: []const u8,
    };

    // Session-wide state for SIGWINCH -> Engine resize. Only one session may be
    // live at a time (interactive_mutex), so a single static slot is enough.
    const ResizeSession = struct {
        client: *DockerClient = undefined,
        version: []const u8 = "",
        target: ResizeTarget = .{ .container = "" },
        // Self-pipe: signal handler writes one byte; session loop / drain thread
        // reads it and issues the HTTP resize (never from inside the handler).
        pipe_rd: std.posix.fd_t = -1,
        pipe_wr: std.posix.fd_t = -1,
        active: std.atomic.Value(bool) = .init(false),
    };
    var resize_session: ResizeSession = .{};

    fn sigwinchHandler(sig: std.posix.SIG) callconv(.c) void {
        _ = sig;
        if (!resize_session.active.load(.acquire)) return;
        // Async-signal-safe: single write to the self-pipe.
        const byte: [1]u8 = .{1};
        _ = std.c.write(resize_session.pipe_wr, &byte, 1);
    }

    fn armResizeSession(self: *@This(), version: []const u8, target: ResizeTarget) !void {
        var pipe_fds: [2]std.posix.fd_t = undefined;
        const pipe_rc = std.c.pipe(&pipe_fds);
        if (pipe_rc != 0) return error.HijackFailed;
        errdefer {
            _ = std.c.close(pipe_fds[0]);
            _ = std.c.close(pipe_fds[1]);
        }
        // Non-blocking read side so the session loop can poll without blocking.
        // std.c.fcntl is variadic: integer literals must be fixed-size casts.
        const flags = std.c.fcntl(pipe_fds[0], std.posix.F.GETFL, @as(c_int, 0));
        if (flags < 0) return error.HijackFailed;
        const o_nonblock: c_int = @bitCast(@as(std.posix.O, .{ .NONBLOCK = true }));
        if (std.c.fcntl(pipe_fds[0], std.posix.F.SETFL, @as(c_int, @intCast(flags)) | o_nonblock) < 0) return error.HijackFailed;

        resize_session = .{
            .client = self,
            .version = version,
            .target = target,
            .pipe_rd = pipe_fds[0],
            .pipe_wr = pipe_fds[1],
            .active = .init(true),
        };

        var act = std.posix.Sigaction{
            .handler = .{ .handler = sigwinchHandler },
            .mask = std.posix.sigemptyset(),
            .flags = 0,
        };
        // sigaction may be void or error-union depending on Zig version; ignore failures.
        _ = std.posix.sigaction(std.posix.SIG.WINCH, &act, null);
    }

    fn disarmResizeSession() void {
        if (!resize_session.active.load(.acquire)) return;
        resize_session.active.store(false, .release);
        // Restore default SIGWINCH disposition.
        var act = std.posix.Sigaction{
            .handler = .{ .handler = std.posix.SIG.DFL },
            .mask = std.posix.sigemptyset(),
            .flags = 0,
        };
        _ = std.posix.sigaction(std.posix.SIG.WINCH, &act, null);
        if (resize_session.pipe_rd >= 0) {
            _ = std.c.close(resize_session.pipe_rd);
            resize_session.pipe_rd = -1;
        }
        if (resize_session.pipe_wr >= 0) {
            _ = std.c.close(resize_session.pipe_wr);
            resize_session.pipe_wr = -1;
        }
    }

    // Drain pending SIGWINCH notifications and POST the current winsize.
    fn drainResizeNotifications(self: *@This()) void {
        if (!resize_session.active.load(.acquire)) return;
        var buf: [16]u8 = undefined;
        while (true) {
            const n = std.posix.read(resize_session.pipe_rd, &buf) catch break;
            if (n == 0) break;
        }
        const ws = Terminal.getWinsize(std.posix.STDIN_FILENO) catch return;
        if (ws.rows == 0 or ws.cols == 0) return;
        switch (resize_session.target) {
            .container => |id| self.postContainerResize(resize_session.version, id, ws.rows, ws.cols),
            .exec => |id| self.postExecResize(resize_session.version, id, ws.rows, ws.cols),
        }
    }

    // Resolve resize target from the request endpoint or explicit JSON fields.
    fn resolveResizeTarget(req_body: *const std.json.Value, endpoint: []const u8) ?ResizeTarget {
        if (req_body.object.getPtr("exec_id")) |v| {
            if (v.* == .string and v.string.len > 0) return .{ .exec = v.string };
        }
        if (req_body.object.getPtr("container_id")) |v| {
            if (v.* == .string and v.string.len > 0) return .{ .container = v.string };
        }
        if (containerIdFromAttachEndpoint(endpoint)) |cid| return .{ .container = cid };
        if (execIdFromStartEndpoint(endpoint)) |eid| return .{ .exec = eid };
        return null;
    }

    fn writeAllStdout(io: std.Io, data: []const u8) void {
        if (data.len == 0) return;
        const f = std.Io.File.stdout();
        var w = f.writer(io, &.{});
        _ = w.interface.writeAll(data) catch {};
        // Flush so interactive sessions show output without waiting for a newline buffer.
        w.interface.flush() catch {};
    }

    fn writeAllStderr(io: std.Io, data: []const u8) void {
        if (data.len == 0) return;
        const f = std.Io.File.stderr();
        var w = f.writer(io, &.{});
        _ = w.interface.writeAll(data) catch {};
        w.interface.flush() catch {};
    }

    const DemuxState = struct {
        phase: enum { header, payload } = .header,
        hdr: [8]u8 = undefined,
        hdr_got: usize = 0,
        stream_type: u8 = 1,
        need: u32 = 0,
    };

    // Feed bytes into a non-TTY Docker multiplex demuxer; optionally mirror to stdio
    // and always append into stdout_aw / stderr_aw for the JSON result.
    fn demuxFeed(io: std.Io, state: *DemuxState, chunk: []const u8, stdout_aw: *std.Io.Writer.Allocating, stderr_aw: *std.Io.Writer.Allocating, use_stdio: bool) void {
        var off: usize = 0;
        while (off < chunk.len) {
            switch (state.phase) {
                .header => {
                    const take = @min(8 - state.hdr_got, chunk.len - off);
                    @memcpy(state.hdr[state.hdr_got .. state.hdr_got + take], chunk[off .. off + take]);
                    state.hdr_got += take;
                    off += take;
                    if (state.hdr_got == 8) {
                        state.stream_type = state.hdr[0];
                        state.need = std.mem.readInt(u32, state.hdr[4..8], .big);
                        state.hdr_got = 0;
                        state.phase = .payload;
                    }
                },
                .payload => {
                    const take = @min(state.need, @as(u32, @intCast(chunk.len - off)));
                    const piece = chunk[off .. off + take];
                    off += take;
                    state.need -= take;
                    if (state.stream_type == 2) {
                        stderr_aw.writer.writeAll(piece) catch {};
                    } else stdout_aw.writer.writeAll(piece) catch {};
                    if (use_stdio) if (state.stream_type == 2) writeAllStderr(io, piece) else writeAllStdout(io, piece);
                    if (state.need == 0) state.phase = .header;
                },
            }
        }
    }

    fn parseResponseMode(req_body: *const std.json.Value) error{InvalidResponseMode}!ResponseMode {
        const v = req_body.object.getPtr("response_mode") orelse return .json;
        if (v.* != .string) return error.InvalidResponseMode;
        if (std.mem.eql(u8, v.string, "json")) return .json;
        if (std.mem.eql(u8, v.string, "raw")) return .raw;
        if (std.mem.eql(u8, v.string, "hijack")) return .hijack;
        return error.InvalidResponseMode;
    }

    fn readBodyFile(self: *@This(), path: []const u8) error{ BodyFileTooLarge, BodyFileReadFailed, OutOfMemory }![]u8 {
        return std.Io.Dir.cwd().readFileAlloc(self.http_client.io, path, self.gpa, @fromBackingInt(max_body_file_bytes)) catch |err| switch (err) {
            error.FileTooBig => error.BodyFileTooLarge,
            error.OutOfMemory => error.OutOfMemory,
            else => error.BodyFileReadFailed,
        };
    }

    // Read process stdin until EOF into a single buffer (same size cap as body_file).
    // Used when options.body_stdin is true (e.g. `docker load` from a pipe).
    fn readBodyStdin(self: *@This()) error{ BodyStdinTooLarge, BodyStdinReadFailed, OutOfMemory }![]u8 {
        const io = self.http_client.io;
        const stdin_file = std.Io.File.stdin();
        var read_buf: [16 * 1024]u8 = undefined;
        var file_reader = stdin_file.reader(io, &read_buf);
        var aw: std.Io.Writer.Allocating = .init(self.gpa);
        errdefer aw.deinit();
        while (true) {
            var tmp: [16 * 1024]u8 = undefined;
            const n = file_reader.interface.readSliceShort(&tmp) catch return error.BodyStdinReadFailed;
            if (n == 0) break;
            if (aw.written().len + n > max_body_file_bytes) return error.BodyStdinTooLarge;
            aw.writer.writeAll(tmp[0..n]) catch return error.OutOfMemory;
        }
        const owned = try self.gpa.dupe(u8, aw.written());
        aw.deinit();
        return owned;
    }

    // Stream a request body without buffering the full payload in process memory.
    // body_stream == "stdin"  -> Transfer-Encoding: chunked from process stdin.
    // body_stream == <path>   -> Content-Length from file size, stream file chunks.
    // No max_body_file_bytes cap applies. Preferred for large POST /images/load tars.
    fn sendStreamingBody(self: *@This(), req: *std.http.Client.Request, stream_spec: []const u8) error{
        BodyStreamReadFailed,
        BodyStreamWriteFailed,
        BodyFileReadFailed,
        OutOfMemory,
    }!void {
        const io = self.http_client.io;
        const is_stdin = std.mem.eql(u8, stream_spec, "stdin") or std.mem.eql(u8, stream_spec, "-");

        if (is_stdin) {
            req.transfer_encoding = .chunked;
            var write_buf: [64 * 1024]u8 = undefined;
            var body_writer = req.sendBodyUnflushed(&write_buf) catch return error.BodyStreamWriteFailed;
            const stdin_file = std.Io.File.stdin();
            var read_buf: [64 * 1024]u8 = undefined;
            var file_reader = stdin_file.reader(io, &read_buf);
            while (true) {
                var tmp: [64 * 1024]u8 = undefined;
                const n = file_reader.interface.readSliceShort(&tmp) catch return error.BodyStreamReadFailed;
                if (n == 0) break;
                body_writer.writer.writeAll(tmp[0..n]) catch return error.BodyStreamWriteFailed;
            }
            body_writer.end() catch return error.BodyStreamWriteFailed;
            req.connection.?.flush() catch return error.BodyStreamWriteFailed;
            return;
        }

        // Stream from a local file with known Content-Length (no size cap).
        const cwd = std.Io.Dir.cwd();
        const stat = cwd.statFile(io, stream_spec, .{}) catch return error.BodyFileReadFailed;
        const file = cwd.openFile(io, stream_spec, .{ .mode = .read_only }) catch return error.BodyFileReadFailed;
        defer file.close(io);

        req.transfer_encoding = .{ .content_length = stat.size };
        var write_buf: [64 * 1024]u8 = undefined;
        var body_writer = req.sendBodyUnflushed(&write_buf) catch return error.BodyStreamWriteFailed;
        var read_buf: [64 * 1024]u8 = undefined;
        var file_reader = file.reader(io, &read_buf);
        var remaining: u64 = stat.size;
        while (remaining > 0) {
            var tmp: [64 * 1024]u8 = undefined;
            const to_read: usize = @intCast(@min(remaining, tmp.len));
            const n = file_reader.interface.readSliceShort(tmp[0..to_read]) catch return error.BodyStreamReadFailed;
            if (n == 0) return error.BodyStreamReadFailed; // premature EOF
            body_writer.writer.writeAll(tmp[0..n]) catch return error.BodyStreamWriteFailed;
            remaining -= n;
        }
        body_writer.end() catch return error.BodyStreamWriteFailed;
        req.connection.?.flush() catch return error.BodyStreamWriteFailed;
    }

    fn writeOutputPath(self: *@This(), path: []const u8, data: []const u8) error{OutputPathWriteFailed}!void {
        const file = std.Io.Dir.cwd().createFile(self.http_client.io, path, .{}) catch return error.OutputPathWriteFailed;
        defer file.close(self.http_client.io);
        var w = file.writer(self.http_client.io, &.{});
        w.interface.writeAll(data) catch return error.OutputPathWriteFailed;
    }

    fn sendInner(self: *@This(), response: *const Response.Interface, req_body: *std.json.Value) SendInnerError!std.json.Value {
        const connection = try self.connect();
        // Track whether the exchange completed cleanly so the defer can
        // decide between reuse and destroy.
        var reusable = false;
        defer self.releaseConnection(connection, reusable);

        var url: std.Io.Writer.Allocating = .init(self.gpa);
        defer url.deinit();

        try url.writer.writeAll("http://");
        try url.writer.writeAll(req_body.object.getPtr("version").?.string);
        try url.writer.writeAll(req_body.object.getPtr("endpoint").?.string);

        const method_str = req_body.object.getPtr("method").?.string;
        const method = std.meta.stringToEnum(std.http.Method, method_str) orelse return error.UnsupportedParameterJsonKind;
        const parameters_value = req_body.object.getPtr("parameters").?;
        const parameters = parameters_value.object;

        // Query-string vs JSON body:
        // - BuildKit (and any caller that already set response.body) keeps
        //   parameters as URL query and uses the prebuilt body (e.g. tar).
        // - REST POST/PUT/PATCH send parameters as application/json body
        //   (Docker Engine create/start/... expect a JSON object, not query).
        // - GET/HEAD/DELETE keep parameters as query string (all=true, etc.).
        // Endpoints may already include a query (e.g. /containers/create?name=).
        const has_explicit_body = response.body.len > 0;
        const body_file_val = req_body.object.getPtr("body_file");
        if (body_file_val) |bf| {
            if (bf.* != .string) return error.UnsupportedParameterJsonKind;
        }
        const has_body_file = body_file_val != null;
        // body_stdin: REST request body from process stdin (distinct from hijack options.stdin).
        // Fully buffered (same size cap as body_file). Prefer body_stream for large uploads.
        const has_body_stdin = jsonBoolField(req_body, "body_stdin", false);
        // body_stream: zero-copy / streaming request body (no in-process size cap).
        // String value is "stdin" (chunked from process stdin) or a filesystem path
        // (Content-Length from file size, streamed in chunks). Used by large
        // POST /images/load tars so the full archive never sits in the process heap.
        const body_stream_val = req_body.object.getPtr("body_stream");
        if (body_stream_val) |bs| {
            if (bs.* != .string) return error.UnsupportedParameterJsonKind;
        }
        const has_body_stream = body_stream_val != null;
        const body_sources: u2 =
            @as(u2, @intFromBool(has_body_file)) +
            @as(u2, @intFromBool(has_body_stdin)) +
            @as(u2, @intFromBool(has_body_stream));
        if (body_sources > 1) return error.ConflictingRequestBody;
        if (has_explicit_body and body_sources > 0) return error.ConflictingRequestBody;
        const response_mode_early = try parseResponseMode(req_body);
        const is_hijack = response_mode_early == .hijack;
        // body_file / body_stdin / body_stream force parameters into the query string
        // (like BuildKit tar uploads).
        // Hijack attach uses query params + empty body; hijack exec start needs a
        // JSON body (Detach/Tty) while still upgrading the connection.
        const hijack_needs_json_body = is_hijack and parameters.count() > 0 and (method == .POST or method == .PUT or method == .PATCH);
        const use_json_body = !has_explicit_body and body_sources == 0 and (hijack_needs_json_body or (!is_hijack and (method == .POST or method == .PUT or method == .PATCH)));

        if (!use_json_body) {
            var it = parameters.iterator();
            var is_first = true;
            while (it.next()) |entry| {
                if (is_first) {
                    try url.writer.writeAll("?");
                    is_first = false;
                } else try url.writer.writeAll("&");

                try url.writer.writeAll(entry.key_ptr.*);
                try url.writer.writeAll("=");
                switch (entry.value_ptr.*) {
                    .null => {},
                    .bool => |b| try url.writer.writeAll(if (b) "true" else "false"),
                    .integer => |i| try url.writer.print("{d}", .{i}),
                    .float => |f| try url.writer.print("{d}", .{f}),
                    .number_string => |s| try url.writer.writeAll(s),
                    .string => |s| try url.writer.writeAll(s),
                    else => return error.UnsupportedParameterJsonKind,
                }
            }
        }

        const uri = try std.Uri.parse(url.written());

        // Request is local to this call - never shared across tasks
        // (std.http.Client: individual Requests are not thread-safe).
        // keep_alive=true so the peer is asked not to close; we still own the
        // socket and may return it to our idle list.
        var headers = response.headers;
        if (use_json_body) {
            headers.content_type = .{ .override = "application/json" };
            // Default for archive uploads (load / cp); callers may still override
            // via extra headers but std may send both - prefer this default.
        } else if (has_body_file or has_body_stdin or has_body_stream) headers.content_type = .{ .override = "application/x-tar" };

        // Optional caller-supplied headers (e.g. X-Registry-Auth). Owned copies
        // live until the request is fully sent; Content-Type remains controlled
        // by the response strategy / use_json_body / body_file|body_stdin|body_stream path above.
        var extra_headers_list: std.ArrayListUnmanaged(std.http.Header) = .empty;
        defer {
            for (extra_headers_list.items) |h| {
                self.gpa.free(h.name);
                self.gpa.free(h.value);
            }
            extra_headers_list.deinit(self.gpa);
        }
        try self.collectExtraHeaders(req_body, &extra_headers_list);

        // Docker Engine hijack (attach / exec start): request an HTTP upgrade to a
        // raw multiplexed stream on the same socket (Connection: Upgrade, Upgrade: tcp).
        if (is_hijack) {
            const conn_name = try self.gpa.dupe(u8, "Connection");
            errdefer self.gpa.free(conn_name);
            const conn_val = try self.gpa.dupe(u8, "Upgrade");
            errdefer self.gpa.free(conn_val);
            try extra_headers_list.append(self.gpa, .{ .name = conn_name, .value = conn_val });
            const up_name = try self.gpa.dupe(u8, "Upgrade");
            errdefer self.gpa.free(up_name);
            const up_val = try self.gpa.dupe(u8, "tcp");
            errdefer self.gpa.free(up_val);
            try extra_headers_list.append(self.gpa, .{ .name = up_name, .value = up_val });
        }

        var req = try self.http_client.request(method, uri, .{
            .connection = connection,
            .headers = headers,
            .extra_headers = extra_headers_list.items,
            // Hijack keeps the socket; keep_alive is still true so the peer does not
            // close after headers, but we never return this connection to the idle pool.
            .keep_alive = true,
        });
        defer {
            req.connection = null;
            req.deinit();
        }

        self.verboseRequest(&req);

        // Request body selection:
        // - body_file / body_stdin: buffered in-process (max_body_file_bytes cap).
        // - body_stream: zero-copy / streaming path for large uploads (e.g. POST
        //   /images/load). No size cap. "stdin" uses chunked transfer; a path uses
        //   Content-Length from the file size and streams in chunks so the full
        //   tar never sits on the heap. Connection remains reusable after a clean
        //   stream (same as buffered sends) because the body is fully written
        //   before receiveHead.
        var file_body_owned: ?[]u8 = null;
        defer if (file_body_owned) |b| self.gpa.free(b);
        var stdin_body_owned: ?[]u8 = null;
        defer if (stdin_body_owned) |b| self.gpa.free(b);
        if (has_body_file) {
            file_body_owned = try self.readBodyFile(body_file_val.?.string);
        } else if (has_body_stdin) stdin_body_owned = try self.readBodyStdin();

        if (has_body_stream) {
            try self.sendStreamingBody(&req, body_stream_val.?.string);
        } else if (has_explicit_body) {
            try req.sendBodyComplete(response.body);
        } else if (file_body_owned) |fb| {
            try req.sendBodyComplete(fb);
        } else if (stdin_body_owned) |sb| {
            try req.sendBodyComplete(sb);
        } else if (use_json_body) {
            var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer body_aw.deinit();
            try std.json.Stringify.value(parameters_value.*, .{}, &body_aw.writer);
            try req.sendBodyComplete(body_aw.written());
        } else try req.sendBodiless();

        const redirect_buffer = try self.gpa.alloc(u8, 8 * 1024);
        defer self.gpa.free(redirect_buffer);

        var http_response = try req.receiveHead(redirect_buffer);
        self.verboseResponse(&http_response);

        var http_response_body: std.Io.Writer.Allocating = .init(self.gpa);
        defer http_response_body.deinit();

        const decompress_buffer: []u8 = switch (http_response.head.content_encoding) {
            .identity => &.{},
            .zstd => try self.gpa.alloc(u8, std.compress.zstd.default_window_len),
            .deflate, .gzip => try self.gpa.alloc(u8, std.compress.flate.max_window_len),
            .compress => return error.UnsupportedCompressionMethod,
        };
        defer if (decompress_buffer.len != 0) self.gpa.free(decompress_buffer);

        var transfer_buffer: [64]u8 = undefined;
        var decompress: std.http.Decompress = undefined;
        const reader = http_response.readerDecompressing(&transfer_buffer, &decompress, decompress_buffer);

        var output: std.json.Value = .{ .array = .init(self.gpa) };
        errdefer json.free(self.gpa, &output);

        // Per-request arena for transient parses (BuildKit status lines that
        // are inspected and discarded).  REST lines are parsed directly into
        // `gpa` and moved into the output array (no clone); the task then
        // shares that array via `json.Ref.initOwned`.
        var req_arena_instance: std.heap.ArenaAllocator = .init(self.gpa);
        defer req_arena_instance.deinit();
        const req_arena = req_arena_instance.allocator();

        // Empty bodies (DELETE volume -> 204, etc.): do not touch the reader.
        // With keep-alive, streamDelimiter can block forever waiting for a
        // '\n' that will never arrive when there is no payload.
        const skip_body = switch (http_response.head.status) {
            .no_content, .not_modified => true,
            else => if (http_response.head.content_length) |cl| cl == 0 else false,
        };

        // Reuse response_mode_early (parsed before the request was sent).
        const response_mode = response_mode_early;
        // Binary bodies only when the caller sets response_mode="raw".
        // Do NOT inspect head.content_type or iterateHeaders() here: on Zig
        // 0.18-dev those views can point at invalid memory after receiveHead
        // and cause a general protection fault (see integration tests).
        const treat_as_raw = response_mode == .raw;

        if (response_mode == .hijack) {
            // Accept 101 Switching Protocols or a success status (some Engine
            // versions answer attach/exec with 200 and still hijack the socket).
            const status = http_response.head.status;
            const status_ok = @backingInt(status) == 101 or status.class() == .success;
            if (!status_ok) return error.HijackUnexpectedStatus;

            const tty = jsonBoolField(req_body, "tty", false);
            const use_stdio = jsonBoolField(req_body, "stdio", true);
            var open_stdin = jsonBoolField(req_body, "stdin", false);
            const hijack_mode = parseHijackMode(req_body);

            var stdout_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer stdout_aw.deinit();
            var stderr_aw: std.Io.Writer.Allocating = .init(self.gpa);
            defer stderr_aw.deinit();

            // Connection was hijacked - never reuse.
            reusable = false;

            // Attach-then-start for both collect and session when requested.
            if (jsonStartAfterAttach(req_body)) {
                const endpoint = req_body.object.getPtr("endpoint").?.string;
                const version = req_body.object.getPtr("version").?.string;
                const cid = containerIdFromAttachEndpoint(endpoint) orelse return error.HijackFailed;
                try self.postContainerStart(version, cid);
            }

            if (hijack_mode == .session) {
                // Exclusive stdio: only one interactive hijack session at a time
                // (declarative DAG workers otherwise race on process stdin/stdout).
                self.interactive_mutex.lock(self.http_client.io) catch return error.HijackFailed;
                defer self.interactive_mutex.unlock(self.http_client.io);

                // Optional opt-out: auto_tty defaults true when tty+stdin+stdio.
                const auto_tty = jsonBoolField(req_body, "auto_tty", true);
                const local_tty = auto_tty and use_stdio and open_stdin and tty and
                    Terminal.isTty(std.posix.STDIN_FILENO) and
                    Terminal.isTty(std.posix.STDOUT_FILENO);

                // Local raw mode + SIGWINCH resize (only when attached to a real TTY).
                var saved_termios: ?std.posix.termios = null;
                if (local_tty) {
                    saved_termios = Terminal.enterRawMode(std.posix.STDIN_FILENO) catch null;
                    const endpoint = req_body.object.getPtr("endpoint").?.string;
                    const version = req_body.object.getPtr("version").?.string;
                    if (resolveResizeTarget(req_body, endpoint)) |target| {
                        self.armResizeSession(version, target) catch {};
                        // Initial resize so the remote PTY matches the local window.
                        self.drainResizeNotifications();
                        // Force an immediate resize even without a pending signal.
                        if (Terminal.getWinsize(std.posix.STDIN_FILENO)) |ws| {
                            if (ws.rows > 0 and ws.cols > 0) {
                                switch (target) {
                                    .container => |id| self.postContainerResize(version, id, ws.rows, ws.cols),
                                    .exec => |id| self.postExecResize(version, id, ws.rows, ws.cols),
                                }
                            }
                        } else |_| {}
                    }
                }
                defer {
                    disarmResizeSession();
                    if (saved_termios) |saved| {
                        Terminal.restoreTermios(std.posix.STDIN_FILENO, saved);
                    }
                }

                // Live session: single-threaded poll loop over the hijacked socket
                // and process stdin. A second OS thread that shared process std.Io with
                // the main reader's blocking netRead deadlocked (no input reached the
                // daemon; raw mode hid Ctrl-C). Posix poll/read/write on both ends
                // avoids the Io runtime entirely for the interactive path.
                connection.stream_writer.interface.flush() catch {};
                const sock_fd = connection.stream_reader.stream.socket.handle;

                const writeAllFd = struct {
                    fn go(fd: std.posix.fd_t, bytes: []const u8) !void {
                        var off: usize = 0;
                        while (off < bytes.len) {
                            const b = bytes[off..];
                            const n = std.c.write(fd, b.ptr, b.len);
                            if (n == 0) return error.BrokenPipe;
                            off += @intCast(n);
                        }
                    }
                }.go;

                const max_session_capture: usize = 16 * 1024 * 1024;
                const appendCapture = struct {
                    fn go(aw: *std.Io.Writer.Allocating, data: []const u8, cap: usize) void {
                        if (data.len == 0) return;
                        const have = aw.written().len;
                        if (have >= cap) return;
                        const room = cap - have;
                        const take = @min(room, data.len);
                        aw.writer.writeAll(data[0..take]) catch {};
                    }
                }.go;

                var demux_state: DemuxState = .{};

                // Consume any bytes already buffered in the HTTP/stream reader after
                // receiveHead (over-read past the response headers) before switching
                // the socket to pure posix I/O.
                {
                    const r = &connection.stream_reader.interface;
                    if (r.seek < r.end) {
                        const buffered = r.buffer[r.seek..r.end];
                        if (tty) {
                            appendCapture(&stdout_aw, buffered, max_session_capture);
                            if (use_stdio) writeAllFd(std.posix.STDOUT_FILENO, buffered) catch {};
                        } else {
                            demuxFeed(self.http_client.io, &demux_state, buffered, &stdout_aw, &stderr_aw, use_stdio);
                        }
                        r.seek = r.end;
                    }
                }

                if (!skip_body) {
                    var chunk_buf: [16 * 1024]u8 = undefined;
                    var stdin_buf: [8 * 1024]u8 = undefined;
                    session: while (true) {
                        if (local_tty) self.drainResizeNotifications();

                        var pfds: [2]std.posix.pollfd = .{
                            .{ .fd = sock_fd, .events = std.posix.POLL.IN, .revents = 0 },
                            .{
                                .fd = if (open_stdin and use_stdio) std.posix.STDIN_FILENO else -1,
                                .events = std.posix.POLL.IN,
                                .revents = 0,
                            },
                        };
                        // 200ms timeout so SIGWINCH resize can be applied without traffic.
                        const pr = std.posix.poll(&pfds, 200) catch break :session;
                        _ = pr;

                        // Socket -> local stdout/stderr
                        if ((pfds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP | std.posix.POLL.NVAL)) != 0) {
                            // Still drain any remaining readable data, then end.
                        }
                        if ((pfds[0].revents & std.posix.POLL.IN) != 0) {
                            const n = std.posix.read(sock_fd, &chunk_buf) catch break :session;
                            if (n == 0) break :session; // peer EOF
                            const chunk = chunk_buf[0..n];
                            if (tty) {
                                appendCapture(&stdout_aw, chunk, max_session_capture);
                                if (use_stdio) writeAllFd(std.posix.STDOUT_FILENO, chunk) catch {};
                            } else {
                                demuxFeed(self.http_client.io, &demux_state, chunk, &stdout_aw, &stderr_aw, use_stdio);
                            }
                        } else if ((pfds[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP | std.posix.POLL.NVAL)) != 0) {
                            break :session;
                        }

                        // Local stdin -> socket
                        if (open_stdin and use_stdio and (pfds[1].revents & std.posix.POLL.IN) != 0) {
                            const n = std.posix.read(std.posix.STDIN_FILENO, &stdin_buf) catch break :session;
                            if (n == 0) {
                                // stdin EOF: stop forwarding input; keep draining socket until peer closes.
                                // (Avoid posix.shutdown API variance across Zig 0.18-dev snapshots.)
                                open_stdin = false;
                                continue :session;
                            }
                            const data = stdin_buf[0..n];
                            if (tty) {
                                writeAllFd(sock_fd, data) catch break :session;
                            } else {
                                var hdr: [8]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0 };
                                std.mem.writeInt(u32, hdr[4..8], @intCast(data.len), .big);
                                writeAllFd(sock_fd, &hdr) catch break :session;
                                writeAllFd(sock_fd, data) catch break :session;
                            }
                        } else if (open_stdin and use_stdio and (pfds[1].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP | std.posix.POLL.NVAL)) != 0) {
                            open_stdin = false;
                        }
                    }
                }
            } else {
                // collect (default): drain fully, demux offline, optional stdio mirror.
                if (!skip_body) {
                    _ = reader.streamRemaining(&http_response_body.writer) catch |err| switch (err) {
                        error.ReadFailed => {
                            if (http_response.bodyErr()) |e| return e;
                        },
                        error.WriteFailed => |e| return e,
                    };
                }
                const stream_bytes = http_response_body.written();
                if (tty or stream_bytes.len == 0) {
                    try stdout_aw.writer.writeAll(stream_bytes);
                } else {
                    var off: usize = 0;
                    while (off + 8 <= stream_bytes.len) {
                        const stream_type = stream_bytes[off];
                        const size: u32 = std.mem.readInt(u32, stream_bytes[off + 4 ..][0..4], .big);
                        off += 8;
                        if (off + size > stream_bytes.len) {
                            const rest = stream_bytes[off..];
                            if (stream_type == 2) try stderr_aw.writer.writeAll(rest) else try stdout_aw.writer.writeAll(rest);
                            off = stream_bytes.len;
                            break;
                        }
                        const payload = stream_bytes[off .. off + size];
                        off += size;
                        switch (stream_type) {
                            2 => try stderr_aw.writer.writeAll(payload),
                            else => try stdout_aw.writer.writeAll(payload),
                        }
                    }
                    if (off < stream_bytes.len) {
                        try stdout_aw.writer.writeAll(stream_bytes[off..]);
                    }
                }
                if (use_stdio) {
                    writeAllStdout(self.http_client.io, stdout_aw.written());
                    writeAllStderr(self.http_client.io, stderr_aw.written());
                }
            }

            const out_bytes = stdout_aw.written();
            const err_bytes = stderr_aw.written();

            var result_obj: std.json.Value = .{ .object = .empty };
            {
                const k = try self.gpa.dupe(u8, "hijack");
                try result_obj.object.put(self.gpa, k, .{ .bool = true });
            }
            {
                const k = try self.gpa.dupe(u8, "hijack_mode");
                const mode_str: []const u8 = if (hijack_mode == .session) "session" else "collect";
                try result_obj.object.put(self.gpa, k, .{ .string = try self.gpa.dupe(u8, mode_str) });
            }
            {
                const k = try self.gpa.dupe(u8, "tty");
                try result_obj.object.put(self.gpa, k, .{ .bool = tty });
            }
            {
                const k = try self.gpa.dupe(u8, "stdin");
                try result_obj.object.put(self.gpa, k, .{ .bool = open_stdin });
            }
            {
                const k = try self.gpa.dupe(u8, "stdout_size");
                try result_obj.object.put(self.gpa, k, .{ .integer = @intCast(out_bytes.len) });
            }
            {
                const k = try self.gpa.dupe(u8, "stderr_size");
                try result_obj.object.put(self.gpa, k, .{ .integer = @intCast(err_bytes.len) });
            }
            {
                const k = try self.gpa.dupe(u8, "stdout");
                try result_obj.object.put(self.gpa, k, .{ .string = try self.gpa.dupe(u8, out_bytes) });
            }
            {
                const k = try self.gpa.dupe(u8, "stderr");
                try result_obj.object.put(self.gpa, k, .{ .string = try self.gpa.dupe(u8, err_bytes) });
            }
            try output.array.append(result_obj);
            return output;
        }

        if (treat_as_raw) {
            // Drain the full body as opaque bytes (export / save / archive).
            if (!skip_body) {
                _ = reader.streamRemaining(&http_response_body.writer) catch |err| switch (err) {
                    error.ReadFailed => {
                        if (http_response.bodyErr()) |e| return e;
                    },
                    error.WriteFailed => |e| return e,
                };
            }
            const data = http_response_body.written();
            const output_path_val = req_body.object.getPtr("output_path");
            var result_obj: std.json.Value = .{ .object = .empty };
            {
                const k = try self.gpa.dupe(u8, "binary");
                try result_obj.object.put(self.gpa, k, .{ .bool = true });
            }
            {
                const k = try self.gpa.dupe(u8, "size");
                try result_obj.object.put(self.gpa, k, .{ .integer = @intCast(data.len) });
            }
            if (output_path_val) |op| {
                if (op.* != .string) return error.UnsupportedParameterJsonKind;
                try self.writeOutputPath(op.string, data);
                const k = try self.gpa.dupe(u8, "path");
                try result_obj.object.put(self.gpa, k, .{ .string = try self.gpa.dupe(u8, op.string) });
            } else {
                // Inline binary as a JSON string value (Lua strings are binary-safe).
                const k = try self.gpa.dupe(u8, "data");
                try result_obj.object.put(self.gpa, k, .{ .string = try self.gpa.dupe(u8, data) });
            }
            try output.array.append(result_obj);
        } else if (!skip_body) {
            // Helper: parse one JSON value from a buffer and hand it to process.
            // REST (`takes_ownership`): parse into gpa and transfer ownership
            // into the output array (no deep clone).  BuildKit: parse into the
            // request-local arena for transient inspection only.
            const processLine = struct {
                fn call(alloc: std.mem.Allocator, resp: *const Response.Interface, out: *std.json.Value, line: []const u8) SendInnerError!void {
                    if (line.len == 0) return;
                    var parsed = try std.json.parseFromSliceLeaky(std.json.Value, alloc, line, .{ .ignore_unknown_fields = true });
                    errdefer if (resp.takes_ownership) json.free(alloc, &parsed);
                    try resp.process(out, &parsed);
                    // On success with takes_ownership, process nulls `parsed`.
                }
            }.call;

            // Allocator for this response's line parses: gpa for REST (owned
            // by output / Ref), request arena for BuildKit (discarded).
            const line_alloc: std.mem.Allocator = if (response.takes_ownership) self.gpa else req_arena;

            // Reuse one writer buffer across lines: parse from written() in place
            // then clearRetainingCapacity - avoids per-line toOwnedSlice + free.
            // On EndOfStream, still process any bytes that arrived without a
            // trailing newline (Engine often returns a single JSON object with
            // no '\n', which used to be dropped).
            while (true) {
                _ = reader.streamDelimiter(&http_response_body.writer, '\n') catch |err| switch (err) {
                    error.ReadFailed => {
                        if (http_response.bodyErr()) |e| return e;
                        try processLine(line_alloc, response, &output, http_response_body.written());
                        http_response_body.clearRetainingCapacity();
                        break;
                    },
                    error.EndOfStream => {
                        try processLine(line_alloc, response, &output, http_response_body.written());
                        http_response_body.clearRetainingCapacity();
                        break;
                    },
                    error.WriteFailed => |e| return e,
                };
                _ = reader.toss(1);

                const line = http_response_body.written();
                if (line.len == 0) {
                    http_response_body.clearRetainingCapacity();
                    continue;
                }

                try processLine(line_alloc, response, &output, line);
                http_response_body.clearRetainingCapacity();
            }
        }

        // Non-2xx Engine responses are task-scoped failures (e.g. 404 page not
        // found).  Dependents are skipped by the scheduler instead of running
        // against an error payload treated as success.
        switch (http_response.head.status.class()) {
            .success => {},
            else => return error.DockerHttpStatus,
        }

        // Full response consumed without transport error - eligible for reuse.
        reusable = true;
        return output;
    }

    // Ordinary Engine API request: response chunks are collected as a JSON array.
    fn sendRest(self: *@This(), req_body: *std.json.Value) SendRestError!std.json.Value {
        var default_impl: Response.Impl.Rest = .{ .gpa = self.gpa };
        const response = default_impl.response();
        return self.sendInner(&response, req_body);
    }

    // Registry / OCI HTTP(S) request against an arbitrary host.
    //
    // Request body shape (under the "registry_rest" key):
    //   base_url   string  - e.g. "https://registry-1.docker.io"
    //   endpoint   string  - path, e.g. "/v2/library/alpine/manifests/latest"
    //   method     string  - GET / POST / ...
    //   parameters object  - optional JSON body for POST/PUT/PATCH
    //   headers    object  - optional string->string map
    //   insecure   bool    - reserved (system TLS defaults for now)
    //
    // Does NOT use the Docker Engine idle connection pool or DockerHost.
    // Response shape matches docker_rest: one-element JSON array on success.
    // On HTTP 401/403 the array element is a structured object:
    //   { status: 401|403, www_authenticate?: string, body: <parsed|raw|{}> }
    // so Lua can parse the Bearer challenge and request a token.  Other
    // non-2xx statuses still raise error.RegistryHttpStatus.
    // Successful JSON-object bodies may also carry Docker-Content-Digest and
    // Content-Type fields copied from response headers when absent in the body.
    fn sendRegistryRest(self: *@This(), req_body: *std.json.Value) SendRegistryRestError!std.json.Value {
        const base_url_val = req_body.object.getPtr("base_url") orelse return error.RegistryUrlInvalid;
        if (base_url_val.* != .string) return error.RegistryUrlInvalid;
        const endpoint_val = req_body.object.getPtr("endpoint") orelse return error.RegistryUrlInvalid;
        if (endpoint_val.* != .string) return error.RegistryUrlInvalid;
        const method_str = (req_body.object.getPtr("method") orelse return error.UnsupportedParameterJsonKind).string;
        const method = std.meta.stringToEnum(std.http.Method, method_str) orelse return error.UnsupportedParameterJsonKind;

        var url_buf: std.Io.Writer.Allocating = .init(self.gpa);
        defer url_buf.deinit();
        const base = trim(base_url_val.string);
        const path = endpoint_val.string;
        if (base.len == 0) return error.RegistryUrlInvalid;
        try url_buf.writer.writeAll(base);
        if (base[base.len - 1] == '/' and path.len > 0 and path[0] == '/') {
            try url_buf.writer.writeAll(path[1..]);
        } else if (base[base.len - 1] != '/' and path.len > 0 and path[0] != '/') {
            try url_buf.writer.writeAll("/");
            try url_buf.writer.writeAll(path);
        } else try url_buf.writer.writeAll(path);
        const full_url = url_buf.written();

        const uri = std.Uri.parse(full_url) catch return error.RegistryUrlInvalid;
        const is_https = uri.scheme.len >= 5 and std.ascii.eqlIgnoreCase(uri.scheme, "https");
        const is_http = uri.scheme.len >= 4 and std.ascii.eqlIgnoreCase(uri.scheme, "http");
        if (!is_http and !is_https) return error.RegistryUrlInvalid;

        var extra_headers_list: std.ArrayListUnmanaged(std.http.Header) = .empty;
        defer {
            for (extra_headers_list.items) |h| {
                self.gpa.free(h.name);
                self.gpa.free(h.value);
            }
            extra_headers_list.deinit(self.gpa);
        }
        try self.collectExtraHeaders(req_body, &extra_headers_list);

        var body_owned: ?[]u8 = null;
        defer if (body_owned) |b| self.gpa.free(b);
        const parameters_value = req_body.object.getPtr("parameters");
        const use_json_body = (method == .POST or method == .PUT or method == .PATCH) and parameters_value != null;
        if (use_json_body) {
            if (parameters_value.?.* == .object and parameters_value.?.object.count() > 0) {
                var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
                errdefer body_aw.deinit();
                try std.json.Stringify.value(parameters_value.?.*, .{}, &body_aw.writer);
                body_owned = try self.gpa.dupe(u8, body_aw.written());
                body_aw.deinit();
            }
        }

        var req = self.http_client.request(method, uri, .{
            .headers = .{
                .user_agent = .{ .override = pkg.user_agent },
                .content_type = if (body_owned != null)
                    .{ .override = "application/json" }
                else
                    .omit,
            },
            .extra_headers = extra_headers_list.items,
            .keep_alive = false,
        }) catch return error.RegistryConnectFailed;
        defer req.deinit();

        if (body_owned) |body| {
            req.transfer_encoding = .{ .content_length = body.len };
            var body_writer = try req.sendBodyUnflushed(&.{});
            try body_writer.writer.writeAll(body);
            try body_writer.end();
            try req.connection.?.flush();
        } else try req.sendBodiless();

        const redirect_buffer = try self.gpa.alloc(u8, 8 * 1024);
        defer self.gpa.free(redirect_buffer);
        var http_response = try req.receiveHead(redirect_buffer);

        // Copy challenge / digest headers immediately after receiveHead.
        // On Zig 0.18-dev, header iterators can become invalid once the body
        // stream is consumed - reading them after streamRemaining loses
        // WWW-Authenticate and breaks Bearer token acquisition.
        var www_authenticate: ?[]u8 = null;
        defer if (www_authenticate) |v| self.gpa.free(v);
        var content_type_hdr: ?[]u8 = null;
        defer if (content_type_hdr) |v| self.gpa.free(v);
        var docker_content_digest: ?[]u8 = null;
        defer if (docker_content_digest) |v| self.gpa.free(v);
        {
            var it = http_response.head.iterateHeaders();
            while (it.next()) |header| {
                if (std.ascii.eqlIgnoreCase(header.name, "www-authenticate")) {
                    if (www_authenticate == null) www_authenticate = try self.gpa.dupe(u8, header.value);
                } else if (std.ascii.eqlIgnoreCase(header.name, "content-type")) {
                    if (content_type_hdr == null) content_type_hdr = try self.gpa.dupe(u8, header.value);
                } else if (std.ascii.eqlIgnoreCase(header.name, "docker-content-digest")) {
                    if (docker_content_digest == null) docker_content_digest = try self.gpa.dupe(u8, header.value);
                }
            }
        }

        var body_aw: std.Io.Writer.Allocating = .init(self.gpa);
        defer body_aw.deinit();
        const max_registry_body: usize = 64 * 1024 * 1024;
        var transfer_buffer: [64]u8 = undefined;
        var decompress: std.http.Decompress = undefined;
        const reader = http_response.readerDecompressing(&transfer_buffer, &decompress, &.{});
        _ = reader.streamRemaining(&body_aw.writer) catch |err| switch (err) {
            error.WriteFailed => return error.OutOfMemory,
            else => {},
        };
        if (body_aw.written().len > max_registry_body) return error.BodyFileTooLarge;
        const body_bytes = body_aw.written();

        const status_code: u16 = @intCast(@backingInt(http_response.head.status));
        const is_success = http_response.head.status.class() == .success;
        const is_unauthorized = status_code == 401 or status_code == 403;

        // Helper: parse body as JSON when possible, else raw string, else empty object.
        // Parses directly into `gpa` so the resulting tree is already owned by the
        // same allocator that `json.Ref.initOwned` will use - no arena + deep clone.
        // std.json allocates strings/containers via the provided allocator, so the
        // input `bytes` buffer may be freed afterward.
        const parse_body = struct {
            fn go(gpa: std.mem.Allocator, bytes: []const u8) !std.json.Value {
                if (bytes.len == 0) return .{ .object = .empty };
                return std.json.parseFromSliceLeaky(std.json.Value, gpa, bytes, .{ .ignore_unknown_fields = true }) catch {
                    const s = try gpa.dupe(u8, bytes);
                    return .{ .string = s };
                };
            }
        }.go;

        // 401/403: return structured challenge metadata so Lua can obtain a
        // bearer token from WWW-Authenticate without heuristic realm guessing.
        // Shape: [ { status, www_authenticate?, body } ]
        if (is_unauthorized) {
            var out_array: std.json.Value = .{ .array = .init(self.gpa) };
            errdefer json.free(self.gpa, &out_array);
            var obj: std.json.Value = .{ .object = .empty };
            errdefer json.free(self.gpa, &obj);
            {
                const key = try self.gpa.dupe(u8, "status");
                errdefer self.gpa.free(key);
                try obj.object.put(self.gpa, key, .{ .integer = status_code });
            }
            if (www_authenticate) |wa| {
                const key = try self.gpa.dupe(u8, "www_authenticate");
                errdefer self.gpa.free(key);
                const val = try self.gpa.dupe(u8, wa);
                errdefer self.gpa.free(val);
                try obj.object.put(self.gpa, key, .{ .string = val });
                // ownership of www_authenticate copy moved; prevent double-free
                self.gpa.free(www_authenticate.?);
                www_authenticate = null;
            }
            {
                const key = try self.gpa.dupe(u8, "body");
                errdefer self.gpa.free(key);
                const body_val = try parse_body(self.gpa, body_bytes);
                try obj.object.put(self.gpa, key, body_val);
            }
            try out_array.array.append(obj);
            return out_array;
        }

        if (!is_success) return error.RegistryHttpStatus;

        var out_array: std.json.Value = .{ .array = .init(self.gpa) };
        errdefer json.free(self.gpa, &out_array);

        var body_val = try parse_body(self.gpa, body_bytes);

        // When the body is a JSON object, attach selected response headers so
        // callers can read Docker-Content-Digest / Content-Type without a
        // second round-trip.  Non-object bodies keep the previous shape.
        if (std.meta.activeTag(body_val) == .object) {
            if (docker_content_digest) |d| {
                const key = try self.gpa.dupe(u8, "Docker-Content-Digest");
                errdefer self.gpa.free(key);
                // Only inject if the document does not already carry the field.
                if (body_val.object.get(key) == null) {
                    const val = try self.gpa.dupe(u8, d);
                    errdefer self.gpa.free(val);
                    try body_val.object.put(self.gpa, key, .{ .string = val });
                    self.gpa.free(docker_content_digest.?);
                    docker_content_digest = null;
                } else self.gpa.free(key);
            }
            if (content_type_hdr) |ct| {
                const key = try self.gpa.dupe(u8, "Content-Type");
                errdefer self.gpa.free(key);
                if (body_val.object.get(key) == null) {
                    const val = try self.gpa.dupe(u8, ct);
                    errdefer self.gpa.free(val);
                    try body_val.object.put(self.gpa, key, .{ .string = val });
                    self.gpa.free(content_type_hdr.?);
                    content_type_hdr = null;
                } else self.gpa.free(key);
            }
            try out_array.array.append(body_val);
            return out_array;
        }

        try out_array.array.append(body_val);
        return out_array;
    }

    // Walk `ctx` (a local directory) and write a tar archive of its contents
    // to `writer`.  Used as the request body for BuildKit /build calls.
    //
    // Files are streamed via `std.tar.Writer.writeFile` (header size from
    // `File.Reader.getSize` + `sendFileAll`) so peak memory stays O(buffer)
    // instead of O(largest file).  Paths are opened relative to the context
    // directory - no per-entry resolveAlloc.
    fn writeCtxArchive(self: @This(), writer: *std.Io.Writer, ctx: []const u8) WriteCtxArchiveError!void {
        var archive: std.tar.Writer = .{ .underlying_writer = writer };

        try archive.writeDir(".", .{});

        const cwd = std.Io.Dir.cwd();
        var dir = try cwd.openDir(self.http_client.io, ctx, .{ .iterate = true });
        defer dir.close(self.http_client.io);

        var walker = try dir.walk(self.gpa);
        defer walker.deinit();
        var read_buf: [64 * 1024]u8 = undefined;

        while (try walker.next(self.http_client.io)) |entry| {
            switch (entry.kind) {
                .directory => try archive.writeDir(entry.path, .{}),
                .file => {
                    // Open relative to the context dir - avoids resolveAlloc
                    // and a second path walk through cwd for every file.
                    const file = try dir.openFile(self.http_client.io, entry.path, .{ .mode = .read_only });
                    defer file.close(self.http_client.io);

                    var file_reader = file.reader(self.http_client.io, &read_buf);
                    try archive.writeFile(entry.path, &file_reader, 0);
                },
                else => unreachable,
            }
        }
    }

    // BuildKit image build: pack the context directory into a tar archive,
    // rewrite the request as POST /build with the appropriate parameters,
    // and use Response.Impl.Build to decode the streaming status protocol.
    fn sendBuildkit(self: *@This(), req_body: *std.json.Value) SendBuildkitError!std.json.Value {
        const cwd = std.Io.Dir.cwd();
        const ctx = req_body.object.getPtr("ctx").?.string;
        const stat = try cwd.statFile(self.http_client.io, ctx, .{});
        if (stat.kind != .directory) return error.CtxIsNotDir;

        var archive_buf: std.Io.Writer.Allocating = .init(self.gpa);
        defer archive_buf.deinit();

        try self.writeCtxArchive(&archive_buf.writer, ctx);

        // fetchSwapRemove transfers ownership of the value; the map key must
        // still be freed by us.  Moved values are adopted into new_req_body and
        // released via json.free (never a shallow object.deinit).
        const parameters_entry = req_body.object.fetchSwapRemove("parameters").?;
        self.gpa.free(parameters_entry.key);
        var parameters = parameters_entry.value;
        errdefer json.free(self.gpa, &parameters);

        const t_entry = req_body.object.fetchSwapRemove("t").?;
        self.gpa.free(t_entry.key);
        var t_value = t_entry.value;
        errdefer json.free(self.gpa, &t_value);

        const version_entry = req_body.object.fetchSwapRemove("version").?;
        self.gpa.free(version_entry.key);
        var version_value = version_entry.value;
        errdefer json.free(self.gpa, &version_value);

        {
            const key = try self.gpa.dupe(u8, "version");
            errdefer self.gpa.free(key);
            try parameters.object.put(self.gpa, key, .{ .integer = 2 });
        }
        {
            const key = try self.gpa.dupe(u8, "t");
            errdefer self.gpa.free(key);
            try parameters.object.put(self.gpa, key, t_value);
            t_value = .null; // ownership moved into parameters
        }

        var new_req_body: std.json.Value = .{ .object = .empty };
        defer json.free(self.gpa, &new_req_body);
        {
            const key = try self.gpa.dupe(u8, "version");
            errdefer self.gpa.free(key);
            try new_req_body.object.put(self.gpa, key, version_value);
            version_value = .null; // ownership moved into new_req_body
        }
        {
            const key = try self.gpa.dupe(u8, "endpoint");
            errdefer self.gpa.free(key);
            const val = try self.gpa.dupe(u8, "/build");
            errdefer self.gpa.free(val);
            try new_req_body.object.put(self.gpa, key, .{ .string = val });
        }
        {
            const key = try self.gpa.dupe(u8, "method");
            errdefer self.gpa.free(key);
            const val = try self.gpa.dupe(u8, "POST");
            errdefer self.gpa.free(val);
            try new_req_body.object.put(self.gpa, key, .{ .string = val });
        }
        {
            const key = try self.gpa.dupe(u8, "parameters");
            errdefer self.gpa.free(key);
            try new_req_body.object.put(self.gpa, key, parameters);
            parameters = .{ .null = {} }; // ownership moved into new_req_body
        }

        // Request-local arena for BuildKit protobuf decode.  Avoids racing
        // the process-wide arena under concurrent builds.  Progress is
        // reported via the report API (user-overridable from Lua).
        var build_arena_instance: std.heap.ArenaAllocator = .init(self.gpa);
        defer build_arena_instance.deinit();

        var build_impl: Response.Impl.Buildkit = .{
            .arena_allocator = build_arena_instance.allocator(),
            .gpa = self.gpa,
            .steps = .empty,
            .started_announced = .empty,
            .completed_announced = .empty,
            .status_announced = .empty,
        };
        defer build_impl.deinitMaps();
        const response = build_impl.response(&archive_buf);
        return self.sendInner(&response, &new_req_body);
    }
};

// Strategy object that customises request headers and how each parsed JSON
// response chunk is accumulated.
//
// REST: append every chunk to an output array.
// BuildKit: decode base64 protobuf status messages, report structured
//           progress through the report API (overridable from Lua via the
//           global `report` callback), and fail on build errors.
const Response = struct {
    const Interface = struct {
        const VTable = struct {
            // When `takes_ownership` is true, `parsed` is gpa-owned and the
            // implementation must either move it into `output` or free it.
            // When false, `parsed` lives in a request-local arena and is
            // read-only for the duration of the call.
            process_fn: *const fn (*anyopaque, *std.json.Value, *std.json.Value) ProcessError!void,
        };

        ptr: *anyopaque,
        vtable: *const VTable,
        body: []u8 = "",
        headers: std.http.Client.Request.Headers,
        // True for REST (parse into gpa, move into output). False for BuildKit
        // (parse into request-local arena, inspect and discard).
        takes_ownership: bool = false,

        const ProcessError = protobuf.DecodingError || std.Io.Reader.Error || std.mem.Allocator.Error || std.base64.Error || error{ BuildkitFailure, DockerBuildEndpointFailure };

        fn process(self: @This(), output: *std.json.Value, parsed: *std.json.Value) ProcessError!void {
            std.debug.assert(std.meta.activeTag(output.*) == .array);
            try self.vtable.process_fn(self.ptr, output, parsed);
        }
    };

    const Impl = struct {
        const Rest = struct {
            gpa: std.mem.Allocator,

            // Move a gpa-owned parse result into the output array with no deep
            // copy.  sendInner parses REST lines directly into `gpa` so the
            // Value is already exclusively owned; we transfer it into the array.
            // The task then wraps the array with `json.Ref.initOwned`.
            fn process(ptr: *anyopaque, output: *std.json.Value, parsed: *std.json.Value) Interface.ProcessError!void {
                _ = ptr;
                try output.array.append(parsed.*);
                // Disarm caller's errdefer / prevent double-free: ownership moved.
                parsed.* = .null;
            }

            fn response(self: *@This()) Response.Interface {
                return .{
                    .ptr = self,
                    .vtable = &.{
                        .process_fn = @This().process,
                    },
                    .headers = .{
                        .user_agent = .{
                            .override = pkg.user_agent,
                        },
                    },
                    .takes_ownership = true,
                };
            }
        };

        // BuildKit progress processor.
        //
        // Reports structured progress through the report API so the user can
        // override presentation with a global Lua `report(rec)` callback.
        // Does **not** write to stderr directly and does **not** append
        // progress events to task.output.
        //
        // report.note details (level "note") carry:
        //   kind = "vertex" | "status" | "log" | "image_id"
        //   step = <stable u32>
        //   phase = "start" | "done"          (vertex/status)
        //   name / digest / id / data / ...   (kind-specific)
        //   duration_ms                       (when both timestamps present)
        //   cached                            (vertex)
        //   stream                            (log)
        //
        // Warnings use report.warn; vertex errors use report.Logger.err.
        const Buildkit = struct {
            arena_allocator: std.mem.Allocator,
            gpa: std.mem.Allocator,
            proto_reader: std.Io.Reader = undefined,
            status_resp: buildkit.StatusResponse = undefined,

            next_step: u32 = 0,
            // digest (or synthetic key) -> stable step number
            steps: std.StringHashMapUnmanaged(u32) = .empty,
            started_announced: std.StringHashMapUnmanaged(void) = .empty,
            completed_announced: std.StringHashMapUnmanaged(void) = .empty,
            status_announced: std.StringHashMapUnmanaged(void) = .empty,

            fn deinitMaps(self: *@This()) void {
                self.steps.deinit(self.gpa);
                self.started_announced.deinit(self.gpa);
                self.completed_announced.deinit(self.gpa);
                self.status_announced.deinit(self.gpa);
            }

            // Stable step number for a vertex digest (or any stable key).
            fn stepFor(self: *@This(), key: []const u8) !u32 {
                const gop = try self.steps.getOrPut(self.gpa, key);
                if (!gop.found_existing) {
                    self.next_step += 1;
                    gop.value_ptr.* = self.next_step;
                    // Keys come from the request-local arena (protobuf decode);
                    // the map only borrows them for the duration of sendBuildkit.
                    gop.key_ptr.* = key;
                }
                return gop.value_ptr.*;
            }

            // Convert optional protobuf timestamps to a duration in ms.
            fn durationMs(started: anytype, completed: anytype) ?i64 {
                if (started == null or completed == null) return null;
                const s = started.?;
                const c = completed.?;
                const s_ms: i64 = s.seconds * 1000 + @divTrunc(@as(i64, s.nanos), 1_000_000);
                const c_ms: i64 = c.seconds * 1000 + @divTrunc(@as(i64, c.nanos), 1_000_000);
                return c_ms - s_ms;
            }

            fn emitVertexStart(self: *@This(), step: u32, name: []const u8, digest: []const u8, cached: bool) void {
                _ = self;
                report.note(.{ .kind = "vertex", .step = step, .name = name, .digest = digest, .phase = "start", .cached = cached });
            }

            fn emitVertexDone(self: *@This(), step: u32, name: []const u8, digest: []const u8, cached: bool, duration_ms: ?i64) void {
                _ = self;
                if (duration_ms) |ms| {
                    report.note(.{ .kind = "vertex", .step = step, .name = name, .digest = digest, .phase = "done", .cached = cached, .duration_ms = ms });
                } else report.note(.{ .kind = "vertex", .step = step, .name = name, .digest = digest, .phase = "done", .cached = cached });
            }

            fn emitStatus(self: *@This(), step: u32, status_id: []const u8, name: []const u8, vertex: []const u8, phase: []const u8, duration_ms: ?i64) void {
                _ = self;
                if (duration_ms) |ms| {
                    report.note(.{ .kind = "status", .step = step, .id = status_id, .name = name, .vertex = vertex, .phase = phase, .duration_ms = ms });
                } else report.note(.{ .kind = "status", .step = step, .id = status_id, .name = name, .vertex = vertex, .phase = phase });
            }

            fn emitLog(self: *@This(), step: u32, vertex: []const u8, stream: i64, data: []const u8) void {
                _ = self;
                report.note(.{ .kind = "log", .step = step, .vertex = vertex, .stream = stream, .data = data });
            }

            fn emitWarning(self: *@This(), vertex: []const u8, short: []const u8) void {
                _ = self;
                report.warn(error.BuildkitFailure, "", .{ .kind = "warning", .vertex = vertex, .short = short });
            }

            fn emitImageId(self: *@This(), step: u32, image_id: []const u8) void {
                _ = self;
                report.note(.{ .kind = "image_id", .step = step, .id = image_id });
            }

            fn processVertexes(self: *@This()) Interface.ProcessError!void {
                for (self.status_resp.vertexes.items) |v| {
                    const name = trim(v.name);
                    const digest = trim(v.digest);
                    const key = if (digest.len > 0) digest else name;

                    if (v.@"error".len > 0) {
                        const e = error.BuildkitFailure;
                        report.Logger.err(e, trim(v.@"error"), .{});
                        return e;
                    }

                    const step = try self.stepFor(key);

                    if (v.started != null) {
                        const gop = try self.started_announced.getOrPut(self.gpa, key);
                        if (!gop.found_existing) {
                            gop.key_ptr.* = key;
                            self.emitVertexStart(step, name, digest, v.cached);
                        }
                    }

                    if (v.started != null and v.completed != null) {
                        const gop = try self.completed_announced.getOrPut(self.gpa, key);
                        if (!gop.found_existing) {
                            gop.key_ptr.* = key;
                            self.emitVertexDone(step, name, digest, v.cached, durationMs(v.started, v.completed));
                        }
                    }
                }
            }

            fn processStatuses(self: *@This()) Interface.ProcessError!void {
                for (self.status_resp.statuses.items) |s| {
                    const status_id = trim(s.ID);
                    const name = trim(s.name);
                    const vertex = trim(s.vertex);
                    // Prefer the vertex step when we know it; otherwise allocate by status ID.
                    const key = if (vertex.len > 0) vertex else status_id;
                    const step = try self.stepFor(key);

                    if (s.started != null) {
                        const announce_key = status_id;
                        const gop = try self.status_announced.getOrPut(self.gpa, announce_key);
                        if (!gop.found_existing) {
                            gop.key_ptr.* = announce_key;
                            self.emitStatus(step, status_id, name, vertex, "start", null);
                        }
                    }

                    if (s.started != null and s.completed != null) {
                        const done_key = try std.fmt.allocPrint(self.arena_allocator, "{s}\x00done", .{status_id});
                        const gop = try self.status_announced.getOrPut(self.gpa, done_key);
                        if (!gop.found_existing) {
                            gop.key_ptr.* = done_key;
                            self.emitStatus(step, status_id, name, vertex, "done", durationMs(s.started, s.completed));
                        }
                    }
                }
            }

            fn processLogs(self: *@This()) Interface.ProcessError!void {
                for (self.status_resp.logs.items) |l| {
                    const vertex = trim(l.vertex);
                    const data = trim(l.msg);
                    if (data.len == 0) continue;
                    const key = if (vertex.len > 0) vertex else "log";
                    const step = try self.stepFor(key);
                    self.emitLog(step, vertex, l.stream, data);
                }
            }

            fn processWarnings(self: *@This()) Interface.ProcessError!void {
                for (self.status_resp.warnings.items) |w| {
                    self.emitWarning(trim(w.vertex), trim(w.short));
                }
            }

            fn process(ptr: *anyopaque, output: *std.json.Value, parsed: *std.json.Value) Interface.ProcessError!void {
                // BuildKit progress is reported via the report API only; the
                // task output array is left empty (REST still populates it).
                // `parsed` is arena-backed (takes_ownership=false); do not free.
                _ = output;
                const self: *@This() = @ptrCast(@alignCast(ptr));

                if (parsed.object.contains("id")) {
                    const id = parsed.object.get("id").?.string;
                    if (std.mem.eql(u8, id, "moby.buildkit.trace")) {
                        const b64_encoded = parsed.object.get("aux").?.string;
                        // Status protobuf payloads can exceed a fixed 1KiB scratch
                        // buffer (panic: index out of bounds). Size from the
                        // encoded length and allocate on the request-local arena.
                        const decoded_len = try std.base64.standard.Decoder.calcSizeForSlice(b64_encoded);
                        const decoded = try self.arena_allocator.alloc(u8, decoded_len);
                        try std.base64.standard.Decoder.decode(decoded, b64_encoded);
                        self.proto_reader = .fixed(decoded);
                        self.status_resp = try buildkit.StatusResponse.decode(&self.proto_reader, self.arena_allocator);

                        // A single StatusResponse may carry any mix of the four
                        // repeated fields; process all that are present (not
                        // mutually exclusive).
                        if (self.status_resp.vertexes.items.len > 0) try self.processVertexes();
                        if (self.status_resp.statuses.items.len > 0) try self.processStatuses();
                        if (self.status_resp.logs.items.len > 0) try self.processLogs();
                        if (self.status_resp.warnings.items.len > 0) try self.processWarnings();
                    } else if (std.mem.eql(u8, id, "moby.image.id")) {
                        const image_id = parsed.object.get("aux").?.object.get("ID").?.string;
                        const step = try self.stepFor("moby.image.id");
                        self.emitImageId(step, image_id);
                    }
                    // Unknown aux ids are ignored (forward-compatible).
                } else if (parsed.object.contains("errorDetail")) {
                    const error_message = parsed.object.get("errorDetail").?.object.get("message").?.string;
                    const e = error.DockerBuildEndpointFailure;
                    report.Logger.err(e, error_message, .{});
                    return e;
                }
                // Other JSON lines (stream, status, ...) are ignored.
            }

            fn response(self: *@This(), w: *std.Io.Writer.Allocating) Response.Interface {
                return .{
                    .ptr = self,
                    .vtable = &.{
                        .process_fn = @This().process,
                    },
                    .body = w.written(),
                    .headers = .{
                        .user_agent = .{
                            .override = pkg.user_agent,
                        },
                        .content_type = .{
                            .override = "application/x-tar",
                        },
                    },
                };
            }
        };
    };
};
