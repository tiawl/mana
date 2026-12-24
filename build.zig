const std = @import("std");
const pkg = @import("build.zig.zon");
const pkg_name = @tagName(pkg.name);
const protobuf = @import("protobuf");
const RunProtocStep = protobuf.RunProtocStep;
const TranslateC = @import("translate_c").Translator;
const report = @import("src/report.zig");

fn buildOptionsModule(builder: *std.Build) *std.Build.Module {
    const options = builder.addOptions();

    const pkg_version_sem = std.SemanticVersion.parse(pkg.version) catch |err| std.debug.panic(
        \\std.SemanticVersion.parse("{s}"): {s} when parsing build.zig.zon version
    , .{ @errorName(err), pkg.version });

    const raw_git_describe = blk: {
        const git = builder.findProgram(.{ .names = &.{"git"} }) orelse break :blk pkg.version;
        const argv = [_][]const u8{
            git, "--git-dir", ".git", "describe", "--match", "*.*.*", "--tags", "--abbrev=9",
        };
        break :blk switch (builder.runFallible(&argv, .{ .cwd = .{ .dir = builder.root.root_dir.handle } })) {
            .success => |stdout| stdout,
            .spawn_failed, .bad_exit_code, .crashed => pkg.version,
        };
    };
    const git_describe = std.mem.trim(u8, raw_git_describe, &std.ascii.whitespace);

    var it = std.mem.splitScalar(u8, git_describe, '-');
    const tagged_ancestor = it.first();

    const tagged_ancestor_sem = std.SemanticVersion.parse(tagged_ancestor) catch |err| std.debug.panic(
        \\std.SemanticVersion.parse("{s}"): {s} when parsing tagged ancestor
    , .{ tagged_ancestor, @errorName(err) });
    if (pkg_version_sem.order(tagged_ancestor_sem) != .eq) {
        std.debug.panic("build.zig.zon version '{}.{}.{}' must be equal to tagged ancestor '{}.{}.{}'\n", .{
            pkg_version_sem.major, pkg_version_sem.minor, pkg_version_sem.patch, tagged_ancestor_sem.major, tagged_ancestor_sem.minor, tagged_ancestor_sem.patch,
        });
    }

    const suffix = switch (std.mem.count(u8, git_describe, "-")) {
        // Tagged commit
        0 => "",
        // Untagged commit
        2 => blk: {
            const commit_height = it.next().?;
            const commit_id = it.next().?;

            // Check that the commit hash is prefixed with a 'g' (a Git convention).
            if (commit_id.len < 1 or commit_id[0] != 'g') {
                std.debug.panic("Unexpected `git describe` output: {s}\n", .{git_describe});
            }

            _ = std.fmt.parseUnsigned(u32, commit_height, 10) catch |err| std.debug.panic(
                \\std.fmt.parseUnsigned(u32, "{s}"): {s} when parsing commit height
            , .{ commit_height, @errorName(err) });
            break :blk builder.fmt("-nightly.{s}+{s}", .{ commit_height, commit_id[1..] });
        },
        else => std.debug.panic("Unexpected `git describe` output: {s}\n", .{git_describe}),
    };

    const version_option = builder.fmt("{d}.{d}.{d}{s}", .{
        pkg_version_sem.major, pkg_version_sem.minor, pkg_version_sem.patch, suffix,
    });
    options.addOption([:0]const u8, "name", pkg_name);
    options.addOption([:0]const u8, "version", builder.graph.arena.dupeSentinel(u8, version_option, 0) catch @panic("OOM"));
    options.addOption([:0]const u8, "description", pkg.description);
    options.addOption([:0]const u8, "repository_url", pkg.repository_url);
    options.addOption([:0]const u8, "issue_tracker_url", pkg.repository_url ++ "/issues");
    options.addOption([]const u8, "user_agent", builder.fmt("{s}-{s}", .{ pkg_name, version_option }));
    return options.createModule();
}

fn buildProtobufGeneratorExecutable(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    return builder.addExecutable(.{
        .name = "protobuf_generator",
        .root_module = builder.createModule(.{
            .root_source_file = builder.path(builder.pathResolve(&.{ "src", "protobuf_generator.zig" })),
            .target = target,
            .optimize = optimize,
            .imports = &.{},
        }),
    });
}

fn buildBuildkitModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, protobuf_dep: *std.Build.Dependency, protobuf_mod: *std.Build.Module) struct { *RunProtocStep, *std.Build.Module } {
    const protobuf_generator_exe = buildProtobufGeneratorExecutable(builder, target, optimize);

    const generated_zig = builder.addWriteFiles().add("generated.zig",
        \\pub const v1 = @import("moby/buildkit/v1.pb.zig");
    );

    const protobuf_generator = builder.addRunArtifact(protobuf_generator_exe);
    const proto_dir = protobuf_generator.addOutputDirectoryArg2("proto", .{});

    var protobuf_compiler: *RunProtocStep = .create(protobuf_dep.builder, target, .{
        .destination_directory = generated_zig.dirname(),
        .source_files = &.{
            proto_dir.path(builder, builder.pathJoin(&[_][]const u8{
                "vendor", "api", "services", "control", "control.proto",
            })),
        },
        .include_directories = &.{proto_dir},
    });

    protobuf_compiler.step.dependOn(&protobuf_generator.step);

    return .{
        protobuf_compiler,
        builder.createModule(.{
            .root_source_file = generated_zig,
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "protobuf", .module = protobuf_mod },
            },
        }),
    };
}

fn buildDockerModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, protobuf_mod: *std.Build.Module, buildkit_mod: *std.Build.Module, json_mod: *std.Build.Module, report_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "docker.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "pkg", .module = options_mod },
            .{ .name = "buildkit", .module = buildkit_mod },
            .{ .name = "protobuf", .module = protobuf_mod },
            .{ .name = "json", .module = json_mod },
            .{ .name = "report", .module = report_mod },
        },
    });
}

fn buildReportModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, zlua_mod: *std.Build.Module, json_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "report.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "json", .module = json_mod },
            .{ .name = "pkg", .module = options_mod },
        },
    });
}

fn buildZluaModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const zlua_dep = builder.dependency("zlua", .{
        .target = target,
        .optimize = optimize,
        .lang = .lua55,
    });
    return zlua_dep.module("zlua");
}

fn buildJsonModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, zlua_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "json.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "pkg", .module = options_mod },
        },
    });
}

fn buildFfiModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, translate_c_dep: *std.Build.Dependency, zlua_mod: *std.Build.Module, report_mod: *std.Build.Module) *std.Build.Module {
    const aro_dep = translate_c_dep.builder.dependency("aro", .{ .target = target, .optimize = optimize });
    const libffi_dep = builder.dependency("libffi", .{ .target = target, .optimize = optimize });

    const translate_libffi = TranslateC.init(translate_c_dep, .{
        .c_source_file = builder.addWriteFiles().add("ffi_mod.h",
            \\#include "ffi.h"
        ),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const libffi_lib = libffi_dep.artifact("ffi");
    translate_libffi.addIncludePath(libffi_lib.getEmittedIncludeTree());
    translate_libffi.linkLibrary(libffi_lib);

    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "ffi.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "pkg", .module = options_mod },
            .{ .name = "aro", .module = aro_dep.module("aro") },
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "report", .module = report_mod },
            .{ .name = "libffi", .module = translate_libffi.mod },
        },
    });
}

fn buildSchedulerModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, docker_mod: *std.Build.Module, zlua_mod: *std.Build.Module, json_mod: *std.Build.Module, report_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "scheduler.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "docker", .module = docker_mod },
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "json", .module = json_mod },
            .{ .name = "report", .module = report_mod },
        },
    });
}

fn buildLuaModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, scheduler_mod: *std.Build.Module, ffi_mod: *std.Build.Module, zlua_mod: *std.Build.Module, json_mod: *std.Build.Module, report_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", "lua.zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "scheduler", .module = scheduler_mod },
            .{ .name = "pkg", .module = options_mod },
            .{ .name = "report", .module = report_mod },
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "ffi", .module = ffi_mod },
            .{ .name = "json", .module = json_mod },
        },
    });
}

fn buildPackageModule(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options_mod: *std.Build.Module, lua_mod: *std.Build.Module, report_mod: *std.Build.Module) *std.Build.Module {
    return builder.createModule(.{
        .root_source_file = builder.path(builder.pathResolve(&.{ "src", pkg_name ++ ".zig" })),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "lua", .module = lua_mod },
            .{ .name = "pkg", .module = options_mod },
            .{ .name = "report", .module = report_mod },
        },
    });
}

fn buildPackageExecutable(builder: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) !struct { *std.Build.Step.Compile, *std.Build.Step.InstallArtifact, *std.Build.Module, *std.Build.Module, *std.Build.Module, *std.Build.Module } {
    const options_mod = buildOptionsModule(builder);
    const protobuf_dep = builder.dependency("protobuf", .{});
    const protobuf_mod = protobuf_dep.module("protobuf");
    const protobuf_compiler, const buildkit_mod = buildBuildkitModule(builder, target, optimize, protobuf_dep, protobuf_mod);
    const translate_c_dep = builder.dependency("translate_c", .{});
    const zlua_mod = buildZluaModule(builder, target, optimize);
    const json_mod = buildJsonModule(builder, target, optimize, options_mod, zlua_mod);
    const report_mod = buildReportModule(builder, target, optimize, options_mod, zlua_mod, json_mod);
    const docker_mod = buildDockerModule(builder, target, optimize, options_mod, protobuf_mod, buildkit_mod, json_mod, report_mod);
    const scheduler_mod = buildSchedulerModule(builder, target, optimize, docker_mod, zlua_mod, json_mod, report_mod);
    const ffi_mod = buildFfiModule(builder, target, optimize, options_mod, translate_c_dep, zlua_mod, report_mod);
    const lua_mod = buildLuaModule(builder, target, optimize, options_mod, scheduler_mod, ffi_mod, zlua_mod, json_mod, report_mod);
    const pkg_mod = buildPackageModule(builder, target, optimize, options_mod, lua_mod, report_mod);

    var pkg_exe = builder.addExecutable(.{
        .name = pkg_name,
        .root_module = pkg_mod,
    });

    pkg_exe.step.dependOn(protobuf_compiler.step);

    const pkg_install = builder.addInstallArtifact(pkg_exe, .{});
    builder.getInstallStep().dependOn(&pkg_install.step);

    return .{ pkg_exe, pkg_install, options_mod, zlua_mod, json_mod, report_mod };
}

// Shared test runner: runs the real command, captures stderr, and always
// prints it when the child exits non-zero / is signalled. This replaces
// bare captureStdErr which previously hid the output on failure.
fn buildTestRunnerExecutable(builder: *std.Build, report_mod: *std.Build.Module) *std.Build.Step.Compile {
    return builder.addExecutable(.{
        .name = "test_runner",
        .root_module = builder.createModule(.{
            .root_source_file = builder.path("tests/runner.zig"),
            .target = builder.graph.host,
            .optimize = .debug,
            .imports = &.{
                .{ .name = "report", .module = report_mod },
            },
        }),
    });
}

pub fn build(builder: *std.Build) !void {
    const target = builder.standardTargetOptions(.{});
    const optimize = builder.standardOptimizeOption(.{}) orelse .debug;
    const pkg_exe, const pkg_install, const options_mod, const zlua_mod, const json_mod, const report_mod = try buildPackageExecutable(builder, target, optimize);

    const test_step = builder.step("test", "Run tests");
    test_step.dependOn(&pkg_install.step);

    const runner_exe = buildTestRunnerExecutable(builder, report_mod);

    try runPackageExecutableTests(builder, test_step, pkg_exe, runner_exe);
    try runLuaJitCompatibilityLayerTests(builder, test_step, pkg_exe, runner_exe);
    try runPackageFfiTests(builder, test_step, pkg_exe, runner_exe);
    try runJsonModuleTests(builder, test_step, options_mod, zlua_mod, json_mod);
    try runReportModuleTests(builder, test_step, report_mod);
    try runDockerCliUnitTests(builder, test_step, runner_exe);
    try runDockerCliIntegrationTests(builder, test_step, pkg_exe, runner_exe);
}

const TestEnvironment = struct {
    DOCKER_HOST: ?[]const u8 = null,
};

const TestOptions = struct {
    args: []const []const u8,
    stderrEqual: ?[]const u8 = null,
    stderrMatch: ?[]const u8 = null,
    err: ?[]const u8 = null,
    runs: []const TestEnvironment,
};

fn runPackageExecutableTest(builder: *std.Build, pkg_exe: *std.Build.Step.Compile, runner_exe: *std.Build.Step.Compile, test_step: *std.Build.Step, tests_dir: std.Io.Dir, start_redirect_step: *std.Build.Step, stop_redirect_step: *std.Build.Step, options_zon: []const u8, integration_path: []const u8) !void {
    const test_dir = std.fs.path.dirname(options_zon).?;
    var it = std.fs.path.componentIterator(test_dir);
    const exit_code = it.first().?.name;
    const options_source = try tests_dir.readFileAllocOptions(builder.graph.io, options_zon, builder.graph.arena, .unlimited, .of(u8), 0);
    var diag: std.zon.parse.Diagnostics = undefined;
    const options = try std.zon.parse.fromSlice(TestOptions, .{
        .gpa = builder.allocator,
        .arena = builder.graph.arena,
        .source = options_source,
        .diagnostics = &diag,
    });
    var pkg_run: *std.Build.Step.Run = undefined;
    for (0..options.runs.len) |i| {
        // For the "info" case we previously discarded stderr via captureStdErr.
        // Route it through the runner so a failure still surfaces the full stderr.
        // Other cases keep expectStdErr* which already print mismatches.
        if (std.mem.eql(u8, exit_code, "info")) {
            pkg_run = builder.addRunArtifact(runner_exe);
            pkg_run.addArtifactArg(pkg_exe);
        } else {
            pkg_run = builder.addRunArtifact(pkg_exe);
        }
        pkg_run.step.name = builder.fmt("run {s}/{s}/{s}.lua", .{ integration_path, test_dir, pkg_name });
        pkg_run.has_side_effects = true;
        pkg_run.addArgs(options.args);
        pkg_run.setCwd(builder.path(builder.pathResolve(&.{ "tests", pkg_name, "integration", test_dir })));
        pkg_run.expectExitCode((std.meta.stringToEnum(report.ExitCode, exit_code) orelse unreachable).backingInt());
        if (std.mem.eql(u8, exit_code, "ok")) {
            if (options.stderrEqual) |stderr| {
                pkg_run.expectStdErrEqual(builder.fmt("{s}\n", .{stderr}));
            } else if (options.stderrMatch) |stderr| {
                pkg_run.expectStdErrMatch(builder.fmt("{s}\n", .{stderr}));
            } else unreachable;
        } else if (std.mem.eql(u8, exit_code, "err")) {
            pkg_run.expectStdErrMatch(builder.fmt("    .id = .{s},", .{options.err.?}));
        } else if (std.mem.eql(u8, exit_code, "info")) {
            // stderr is printed by the runner on failure; nothing to capture here
        } else unreachable;
        test_step.dependOn(&pkg_run.step);
        inline for (@typeInfo(TestEnvironment).@"struct".field_names) |field_name| {
            if (@field(options.runs[i], field_name)) |env_var| pkg_run.setEnvironmentVariable(field_name, env_var);
        }
        if (options.runs[i].DOCKER_HOST != null) {
            pkg_run.step.dependOn(start_redirect_step);
            stop_redirect_step.dependOn(&pkg_run.step);
        }
    }
}

fn runPackageExecutableTests(builder: *std.Build, test_step: *std.Build.Step, pkg_exe: *std.Build.Step.Compile, runner_exe: *std.Build.Step.Compile) !void {
    _ = builder.findProgram(.{ .names = &.{"sleep"} }) orelse return error.InstallSleepPlease;
    _ = builder.findProgram(.{ .names = &.{"socat"} }) orelse return error.InstallSocatPlease;
    const start_redirect = builder.addSystemCommand(&.{
        "sh", "-c", "socat TCP-LISTEN:2375,reuseaddr,fork UNIX-CLIENT:/var/run/docker.sock & sleep 0.15",
    });
    start_redirect.has_side_effects = true;

    const pkill = builder.findProgram(.{ .names = &.{"pkill"} }) orelse return error.InstallPKillPlease;
    const stop_redirect = builder.addSystemCommand(&.{
        pkill, "-f", "socat TCP-LISTEN:2375,reuseaddr,fork UNIX-CLIENT:/var/run/docker.sock",
    });
    stop_redirect.has_side_effects = true;

    test_step.dependOn(&stop_redirect.step);

    const integration_path = builder.pathResolve(&.{ "tests", pkg_name, "integration" });
    const tests_dir = try builder.root.openDir(builder.graph.io, integration_path, .{ .iterate = true });
    defer tests_dir.close(builder.graph.io);

    var walker = try tests_dir.walk(builder.graph.arena);
    defer walker.deinit();

    while (try walker.next(builder.graph.io)) |entry| {
        switch (entry.kind) {
            .file => if (std.mem.eql(u8, entry.basename, "options.zon")) {
                try runPackageExecutableTest(builder, pkg_exe, runner_exe, test_step, tests_dir, &start_redirect.step, &stop_redirect.step, entry.path, integration_path);
            },
            else => {},
        }
    }
}

fn runReportModuleTests(builder: *std.Build, test_step: *std.Build.Step, report_mod: *std.Build.Module) !void {
    const tester_path = builder.pathResolve(&.{ "tests", pkg_name, "unit", "report", "tester.zig" });
    const tester_mod = builder.createModule(.{
        .root_source_file = builder.path(tester_path),
        .target = builder.graph.host,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "report", .module = report_mod },
        },
    });

    const tester_exe = builder.addTest(.{
        .name = "report_tester",
        .root_module = tester_mod,
    });
    const tester = builder.addRunArtifact(tester_exe);
    tester.step.name = builder.fmt("run {s}", .{tester_path});
    tester.has_side_effects = true;
    test_step.dependOn(&tester.step);
}

fn runJsonModuleTests(builder: *std.Build, test_step: *std.Build.Step, options_mod: *std.Build.Module, zlua_mod: *std.Build.Module, json_mod: *std.Build.Module) !void {
    const tester_path = builder.pathResolve(&.{ "tests", pkg_name, "unit", "json", "tester.zig" });
    const tester_mod = builder.createModule(.{
        .root_source_file = builder.path(tester_path),
        .target = builder.graph.host,
        .optimize = .debug,
        .imports = &.{
            .{ .name = "zlua", .module = zlua_mod },
            .{ .name = "json", .module = json_mod },
            .{ .name = "pkg", .module = options_mod },
        },
    });

    const tester_exe = builder.addExecutable(.{
        .name = "json_tester",
        .root_module = tester_mod,
    });

    var tester = builder.addRunArtifact(tester_exe);
    tester.step.name = builder.fmt("run {s}", .{tester_path});
    tester.has_side_effects = true;
    tester.addFileArg2(builder.path(builder.pathResolve(&.{ "tests", pkg_name, "unit", "json", "test_suite.json" })), .{});
    tester.addFileArg2(builder.path(builder.pathResolve(&.{ "tests", pkg_name, "unit", "json", "test_suite.lua" })), .{});
    tester.expectExitCode(3);
    tester.addCheck(.{ .expect_stdout_exact = tester.step.owner.graph.dupeString("") });

    test_step.dependOn(&tester.step);
}

fn runLuaJitCompatibilityLayerTests(builder: *std.Build, test_step: *std.Build.Step, pkg_exe: *std.Build.Step.Compile, runner_exe: *std.Build.Step.Compile) !void {
    const tests_dir = try builder.root.openDir(builder.graph.io, builder.pathResolve(&.{ "tests", "luajit-ffi" }), .{ .iterate = true });
    defer tests_dir.close(builder.graph.io);

    var walker = try tests_dir.walk(builder.graph.arena);
    defer walker.deinit();

    while (try walker.next(builder.graph.io)) |entry| {
        switch (entry.kind) {
            .file => if (std.mem.eql(u8, entry.basename, pkg_name ++ ".lua")) {
                // Route through the runner so a failure surfaces the full stderr
                // (previously discarded by captureStdErr).
                var pkg_run = builder.addRunArtifact(runner_exe);
                pkg_run.addArtifactArg(pkg_exe);
                const testdir_path = builder.pathResolve(&.{ "tests", "luajit-ffi", std.fs.path.dirname(entry.path).? });
                pkg_run.step.name = builder.fmt("run {s}/{s}.lua", .{ testdir_path, pkg_name });
                pkg_run.has_side_effects = true;
                pkg_run.addArgs(&.{ "testSuite", std.fs.path.relativeAlloc(builder.graph.arena, ".", null, testdir_path, builder.pathResolve(&.{ "poc", "luajit-ffi", "lj.lua" })) catch @panic("OOM") });
                pkg_run.setCwd(builder.path(testdir_path));
                pkg_run.expectExitCode(report.ExitCode.ok.backingInt());
                test_step.dependOn(&pkg_run.step);
            },
            else => {},
        }
    }
}

fn runPackageFfiTests(builder: *std.Build, test_step: *std.Build.Step, pkg_exe: *std.Build.Step.Compile, runner_exe: *std.Build.Step.Compile) !void {
    const tests_dir = try builder.root.openDir(builder.graph.io, builder.pathResolve(&.{ "tests", pkg_name ++ "-ffi" }), .{ .iterate = true });
    defer tests_dir.close(builder.graph.io);

    var walker = try tests_dir.walk(builder.graph.arena);
    defer walker.deinit();

    while (try walker.next(builder.graph.io)) |entry| {
        switch (entry.kind) {
            .file => if (std.mem.eql(u8, entry.basename, pkg_name ++ ".lua")) {
                // Route through the runner so a failure surfaces the full stderr
                // (previously discarded by captureStdErr).
                var pkg_run = builder.addRunArtifact(runner_exe);
                pkg_run.addArtifactArg(pkg_exe);
                const testdir_path = builder.pathResolve(&.{ "tests", pkg_name ++ "-ffi", std.fs.path.dirname(entry.path).? });
                pkg_run.step.name = builder.fmt("run {s}/{s}.lua", .{ testdir_path, pkg_name });
                pkg_run.has_side_effects = true;
                pkg_run.addArgs(&.{"testSuite"});
                pkg_run.setCwd(builder.path(testdir_path));
                pkg_run.expectExitCode(report.ExitCode.ok.backingInt());
                test_step.dependOn(&pkg_run.step);
            },
            else => {},
        }
    }
}

fn runDockerCliUnitTests(builder: *std.Build, test_step: *std.Build.Step, runner_exe: *std.Build.Step.Compile) !void {
    const lua = builder.findProgram(.{ .names = &.{"lua"} }) orelse return error.InstallLuaPlease;

    const run_all_unit = builder.pathResolve(&.{ "tests", "docker-cli", "unit", "run_all.lua" });
    // Route through the runner so a failure surfaces the full stderr.
    var run = builder.addRunArtifact(runner_exe);
    run.addArgs(&.{ lua, run_all_unit });
    run.step.name = builder.fmt("run {s}", .{run_all_unit});
    run.has_side_effects = true;
    run.setCwd(builder.path("."));
    run.expectExitCode(0);
    test_step.dependOn(&run.step);
}

fn runDockerCliIntegrationTests(builder: *std.Build, test_step: *std.Build.Step, pkg_exe: *std.Build.Step.Compile, runner_exe: *std.Build.Step.Compile) !void {
    const tester_path = builder.pathResolve(&.{ "tests", "docker-cli", "integration", "tester.zig" });
    const tester_mod = builder.createModule(.{
        .root_source_file = builder.path(tester_path),
        .target = builder.graph.host,
        .optimize = .debug,
        .link_libc = true,
    });
    const tester_exe = builder.addExecutable(.{
        .name = "docker_cli_integration_tester",
        .root_module = tester_mod,
    });

    // Route through the runner so a failure surfaces the full stderr
    // (previously discarded by captureStdErr).
    var tester = builder.addRunArtifact(runner_exe);
    tester.addArtifactArg(tester_exe);
    tester.step.name = builder.fmt("run {s}", .{tester_path});
    tester.has_side_effects = true;
    // Prefer the just-built package binary (path injected as argv[1] of the real tester)
    tester.addArtifactArg(pkg_exe);
    tester.addFileArg2(builder.path(builder.pathResolve(&.{ "poc", "docker-cli", "docker-cli.lua" })), .{});
    tester.expectExitCode(0);
    test_step.dependOn(&tester.step);
}
