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
const build = @import("build");
const buildkit = @import("buildkit").v1;
const protobuf = @import("protobuf");
const report = @import("report");
const json = @import("json");

const user_agent = build.name ++ "-" ++ build.version;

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
const SendInnerError = std.Io.Cancelable || ConnectError || std.Io.Writer.Error || std.Uri.ParseError || std.http.Client.RequestError || std.mem.Allocator.Error || std.http.Client.Request.ReceiveHeadError || std.Io.Writer.Error || Response.Interface.ProcessError || std.json.ParseError(std.json.Scanner) || error{ UnsupportedCompressionMethod, UnsupportedParameterJsonKind, DockerHttpStatus };
const WriteCtxArchiveError = error{ NameTooLong, OctalOverflow } || std.Io.Dir.OpenError || std.mem.Allocator.Error || std.Io.Dir.SelectiveWalker.Error || std.Io.File.OpenError || std.Io.Reader.StreamError || std.Io.Writer.Error || std.tar.Writer.WriteFileError;
const SendRestError = SendInnerError;
const SendBuildkitError = SendInnerError || WriteCtxArchiveError || std.Io.Dir.StatFileError || error{ CtxIsNotDir, UnsupportedCompressionMethod };
pub const SendRequestValueError = SendRestError || SendBuildkitError || error{UnexpectedInputJsonKind};

pub fn init(gpa: std.mem.Allocator, io: std.Io, environ: *const std.process.Environ, max_idle_connections: usize) void {
    singleton.init(gpa, io, environ, max_idle_connections);
}

pub fn deinit() void {
    singleton.deinit();
}

// Public entry point used by the scheduler.  Dispatches on the top-level
// JSON key: "docker_rest" for ordinary Engine API calls, "docker_buildkit"
// for image builds that stream a tar context.
pub fn sendRequestValue(input: *std.json.Value) SendRequestValueError!std.json.Value {
    if (std.meta.activeTag(input.*) != .object) return error.UnexpectedInputJsonKind;

    if (input.object.getPtr("docker_rest")) |req_body| {
        return singleton.sendRest(req_body);
    } else if (input.object.getPtr("docker_buildkit")) |req_body| {
        return singleton.sendBuildkit(req_body);
    } else unreachable;
}

// Process-wide Docker client state (singleton).
//
// Connections are opened concurrently: std.http.Client documents that
// connection open/acquire is thread-safe, while individual Requests are not.
// Each sendInner owns a private connection + Request for the duration of the
// call.  After a successful exchange the connection is returned to `idle`
// (bounded free list) so the next request can skip connect + Plain alloc.
// A process-wide mutex is not held across I/O so independent Docker tasks
// progress in parallel; only the idle list is locked briefly.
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

        if (environ.getAlloc(self.gpa, "DOCKER_HOST")) |*docker_host| {
            defer self.gpa.free(docker_host.*);
            const trimmed_host = trim(docker_host.*);

            if (trimmed_host.len == 0) {
                report.warn(error.DockerHostEmpty, "DOCKER_HOST is empty. Using default host.", .{});
                return;
            }

            var prefixed_uri: []const u8 = undefined;
            const uri = std.Uri.parse(trimmed_host) catch blk: {
                prefixed_uri = self.arena.allocator().print("{s}://{s}", .{ @tagName(DockerHost.DEFAULT_SCHEME), trimmed_host }) catch {
                    report.warn(error.OutOfMemory, "Out of memory when allocating prefix for DOCKER_HOST. Using default host.", .{});
                    return;
                };
                break :blk std.Uri.parse(prefixed_uri) catch {
                    report.warn(error.UnparseableDockerHost, "DOCKER_HOST can't be parsed. Using default host.", .{});
                    return;
                };
            };
            const uri_path = uri.path.toRawMaybeAlloc(self.gpa) catch {
                report.warn(error.OutOfMemory, "Out of memory when allocating for DOCKER_HOST uri path. Using default host.", .{});
                return;
            };
            var uri_host: std.Io.net.HostName = undefined;
            var host_buf: [std.Io.net.HostName.max_len]u8 = undefined;
            if (uri_path.len == 0) {
                uri_host = std.Io.net.HostName.fromUri(uri, &host_buf) catch {
                    report.warn(error.UnparseableDockerUriHost, "DOCKER_HOST uri hostname can't be parsed. Using default host.", .{});
                    return;
                };
                if (uri_host.bytes.len == 0) {
                    report.warn(error.EmptyDockerUriHost, "DOCKER_HOST uri hostname is empty. Using default host.", .{});
                    return;
                }
            }

            if (std.meta.stringToEnum(DockerHost.Scheme, uri.scheme)) |scheme| {
                switch (scheme) {
                    .unix => {
                        checkUnixSocket(self.http_client.io, uri_path) catch {
                            report.warn(error.UnexpectedDockerHost, "DOCKER_HOST uri path doesn't exist or isn't a unix socket. Using default host.", .{});
                            return;
                        };
                        self.host = DockerHost.unix(gpa, uri_path) catch {
                            report.warn(error.OutOfMemory, "Out of memory when duping unix socket path for DOCKER_HOST. Using default host.", .{});
                            return;
                        };
                    },
                    .tcp => self.host = DockerHost.tcp(gpa, uri_host.bytes, uri.port) catch {
                        report.warn(error.OutOfMemory, "Out of memory when duping tcp host name for DOCKER_HOST. Using default host.", .{});
                        return;
                    },
                }
            } else {
                report.warn(error.UnknownSchemeDockerHost, "DOCKER_HOST uses an unknown scheme. Using default host.", .{});
                return;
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
        report.debug(.{
            .scope = .request,
            .method = req.method,
            .path = req.uri.path.percent_encoded,
            .version = req.version,
            .host = req.uri.host.?.percent_encoded
        });
        const info = @typeInfo(@TypeOf(req.headers)).@"struct";
        inline for (0..info.field_names.len) |i| {
            if (info.field_types[i] == std.http.Client.Request.Headers.Value) {
                switch (@field(req.headers, info.field_names[i])) {
                    .override => |overriden| {
                        var header_case_field_name: [info.field_names[i].len]u8 = undefined;
                        @memcpy(&header_case_field_name, info.field_names[i]);
                        toHeaderCase(&header_case_field_name);
                        report.debug(.{
                            .scope = .request,
                            .key = &header_case_field_name,
                            .value = overriden
                        });
                    },
                    else => {},
                }
            }
        }
        for (req.extra_headers) |header| report.debug(.{
            .scope = .request,
            .key = &header.name,
            .value = header.value
        });

        for (req.privileged_headers) |header| report.debug(.{
            .scope = .request,
            .key = &header.name,
            .value = header.value
        });
    }

    fn verboseResponse(self: @This(), http_response: *const std.http.Client.Response) void {
        if (!self.verbose) return;
        var http_response_it = http_response.head.iterateHeaders();
        report.debug(.{
            .scope = .response,
            .code = @backingInt(http_response.head.status),
            .status = @tagName(http_response.head.status)
        });

        while (http_response_it.next()) |header| report.debug(.{
            .scope = .response,
            .key = &header.name,
            .value = header.value
        });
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
    // JSON is parsed into a request-local arena so the process arena is not
    // shared across concurrent requests; REST responses are deep-cloned into
    // the gpa-backed output array for stable ownership.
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

        const parameters = req_body.object.getPtr("parameters").?.object;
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

        const uri = try std.Uri.parse(url.written());

        // Request is local to this call - never shared across tasks
        // (std.http.Client: individual Requests are not thread-safe).
        // keep_alive=true so the peer is asked not to close; we still own the
        // socket and may return it to our idle list.
        var req = try self.http_client.request(std.meta.stringToEnum(std.http.Method, req_body.object.getPtr("method").?.string).?, uri, .{
            .connection = connection,
            .headers = response.headers,
            .keep_alive = true,
        });
        defer {
            req.connection = null;
            req.deinit();
        }

        self.verboseRequest(&req);

        if (response.body.len > 0) try req.sendBodyComplete(response.body) else try req.sendBodiless();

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

        // Per-request arena for transient parses (e.g. BuildKit status lines
        // that are inspected and discarded).  REST process adopts values by
        // cloning out of this arena once into the gpa-backed output array;
        // the task then shares that array via json.Ref (no further deep copies).
        var req_arena_instance: std.heap.ArenaAllocator = .init(self.gpa);
        defer req_arena_instance.deinit();
        const req_arena = req_arena_instance.allocator();

        // Reuse one writer buffer across lines: parse from written() in place
        // then clearRetainingCapacity - avoids per-line toOwnedSlice + free.
        while (true) {
            _ = reader.streamDelimiter(&http_response_body.writer, '\n') catch |err| switch (err) {
                error.ReadFailed => {
                    if (http_response.bodyErr()) |e| return e;
                    break;
                },
                error.EndOfStream => break,
                error.WriteFailed => |e| return e,
            };
            _ = reader.toss(1);

            const line = http_response_body.written();
            if (line.len == 0) {
                http_response_body.clearRetainingCapacity();
                continue;
            }

            // Leaky parse into the request arena; line stays valid until we
            // clear the writer buffer after process returns.
            const parsed = try std.json.parseFromSliceLeaky(std.json.Value, req_arena, line, .{ .ignore_unknown_fields = true });
            try response.process(&output, &parsed);
            http_response_body.clearRetainingCapacity();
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
            process_fn: *const fn (*anyopaque, *std.json.Value, *const std.json.Value) ProcessError!void,
        };

        ptr: *anyopaque,
        vtable: *const VTable,
        body: []u8 = "",
        headers: std.http.Client.Request.Headers,

        const ProcessError = protobuf.DecodingError || std.Io.Reader.Error || std.mem.Allocator.Error || std.base64.Error || error{ BuildkitFailure, DockerBuildEndpointFailure };

        fn process(self: @This(), output: *std.json.Value, parsed: *const std.json.Value) ProcessError!void {
            std.debug.assert(std.meta.activeTag(output.*) == .array);
            try self.vtable.process_fn(self.ptr, output, parsed);
        }
    };

    const Impl = struct {
        const Rest = struct {
            gpa: std.mem.Allocator,

            // Move a gpa-owned parse result into the output array (no deep
            // copy).  sendInner parses with the request-local arena only for
            // transient BuildKit paths; REST re-parses/adopts via clone when
            // the source still lives in that arena - prefer putMove-style
            // adoption when the Value is already exclusively owned.
            fn process(ptr: *anyopaque, output: *std.json.Value, parsed: *const std.json.Value) Interface.ProcessError!void {
                const self: *@This() = @ptrCast(@alignCast(ptr));
                // One tree copy out of the request-local arena into gpa; the
                // resulting Value is then moved into the array (shared later
                // via json.Ref on the task output, not re-cloned).
                var owned = try json.clone(self.gpa, parsed);
                errdefer json.free(self.gpa, &owned);
                try output.array.append(owned);
            }

            fn response(self: *@This()) Response.Interface {
                return .{
                    .ptr = self,
                    .vtable = &.{
                        .process_fn = @This().process,
                    },
                    .headers = .{
                        .user_agent = .{
                            .override = user_agent,
                        },
                    },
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
            b64_buffer: [1024]u8 = undefined,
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
                } else {
                    report.note(.{ .kind = "vertex", .step = step, .name = name, .digest = digest, .phase = "done", .cached = cached });
                }
            }

            fn emitStatus(self: *@This(), step: u32, status_id: []const u8, name: []const u8, vertex: []const u8, phase: []const u8, duration_ms: ?i64) void {
                _ = self;
                if (duration_ms) |ms| {
                    report.note(.{ .kind = "status", .step = step, .id = status_id, .name = name, .vertex = vertex, .phase = phase, .duration_ms = ms });
                } else {
                    report.note(.{ .kind = "status", .step = step, .id = status_id, .name = name, .vertex = vertex, .phase = phase });
                }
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

            fn process(ptr: *anyopaque, output: *std.json.Value, parsed: *const std.json.Value) Interface.ProcessError!void {
                // BuildKit progress is reported via the report API only; the
                // task output array is left empty (REST still populates it).
                _ = output;
                const self: *@This() = @ptrCast(@alignCast(ptr));

                if (parsed.object.contains("id")) {
                    const id = parsed.object.get("id").?.string;
                    if (std.mem.eql(u8, id, "moby.buildkit.trace")) {
                        const b64_encoded = parsed.object.get("aux").?.string;
                        const decoded = self.b64_buffer[0..try std.base64.standard.Decoder.calcSizeForSlice(b64_encoded)];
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
                            .override = user_agent,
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
