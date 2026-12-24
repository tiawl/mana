//! Entry point for the mana binary.
//!
//! Parses command-line options, initialises allocators and the threaded I/O
//! runtime, then drives the dual-context (build / run) Lua scripting layer
//! that builds and executes the Docker task graph.

const std = @import("std");
const builtin = @import("builtin");
const script = @import("script");
const report = @import("report");
const opt = @import("opt.zig");

var safe_allocator_instance: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
const use_safe_allocator = switch (builtin.mode) {
    .debug, .safe => true,
    .fast, .small => false,
};

pub fn main(init: std.process.Init.Minimal) void {
    const gpa = if (use_safe_allocator) safe_allocator_instance.allocator() else std.heap.smp_allocator;
    defer if (use_safe_allocator) {
        _ = safe_allocator_instance.deinit();
    };

    var threaded: std.Io.Threaded = .init(gpa, .{
        .environ = init.environ,
        .argv0 = .init(init.args),
    });
    defer threaded.deinit();
    const io = threaded.io();

    const pool_size = (std.Thread.getCpuCount() catch 0) + 1;
    threaded.setAsyncLimit(.limited(pool_size));

    var options = opt.OptionsParser.init(gpa);
    defer options.deinit();
    options.parse(&init.args);

    if (options.version) {
        options.printVersion();
        if (!options.help) report.exit(.info);
    }

    if (options.help) {
        options.printHelp();
        report.exit(.info);
    }

    script.init(gpa, io, &init.environ, pool_size);
    defer script.deinit();

    const config: script.ConfigSelection = .{ .path = options.file };

    script.build(options.rule, options.args.items, config);
    // Aggregated exit code from the task graph.  `report.exit` is the single
    // termination point so a future Lua report callback can intercept it.
    report.exit(script.run());
}
