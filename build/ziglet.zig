const std = @import("std");

pub fn addToBuild(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    hanaro_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    const ziglet_mod = b.createModule(.{
        .root_source_file = b.path("src/ziglet/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "hanaro", .module = hanaro_mod },
        },
    });

    const ziglet_exe = b.addExecutable(.{
        .name = "ziglet",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ziglet/cli.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "ziglet", .module = ziglet_mod },
            },
        }),
    });
    b.installArtifact(ziglet_exe);

    const ziglet_run_cmd = b.addRunArtifact(ziglet_exe);
    if (b.args) |args| {
        ziglet_run_cmd.addArgs(args);
    }

    const ziglet_run_step = b.step("ziglet-run", "Run the ziglet Scheme interpreter");
    ziglet_run_step.dependOn(&ziglet_run_cmd.step);

    const hanaro_host_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });

    const ziglet_host_mod = b.createModule(.{
        .root_source_file = b.path("src/ziglet/root.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "hanaro", .module = hanaro_host_mod },
        },
    });

    addCompatibilitySuite(b, optimize, ziglet_host_mod, test_step);
    addJitSmoke(b, optimize, ziglet_host_mod, test_step);
    addRiscvReplSmoke(b, optimize, hanaro_host_mod, ziglet_host_mod, test_step);
    addExternalR7rsSuite(b, optimize, ziglet_host_mod, test_step);
}

fn addCompatibilitySuite(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
    ziglet_host_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    const runner = b.addExecutable(.{
        .name = "ziglet-suite-runner",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ziglet/testing/suite_runner.zig"),
            .target = b.graph.host,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "ziglet", .module = ziglet_host_mod },
            },
        }),
    });

    const suite_step = b.step("ziglet-suite", "Run the build-integrated R7RS-small compatibility suite against ziglet");
    const run_suite = b.addRunArtifact(runner);
    run_suite.addFileArg(b.path("test/ziglet/r7rs-small.scm"));
    suite_step.dependOn(&run_suite.step);
    test_step.dependOn(&run_suite.step);
}

fn addJitSmoke(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
    ziglet_host_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    const runner = b.addExecutable(.{
        .name = "ziglet-jit-smoke",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ziglet/testing/jit_smoke.zig"),
            .target = b.graph.host,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "ziglet", .module = ziglet_host_mod },
            },
        }),
    });

    const smoke_step = b.step("ziglet-jit-smoke", "Run ziglet JIT smoke tests through the RISC-V emulator");
    const run_smoke = b.addRunArtifact(runner);
    smoke_step.dependOn(&run_smoke.step);
    test_step.dependOn(&run_smoke.step);
}

fn addRiscvReplSmoke(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
    hanaro_host_mod: *std.Build.Module,
    ziglet_host_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    const runner = b.addExecutable(.{
        .name = "ziglet-riscv-repl-smoke",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ziglet/testing/riscv_repl_smoke.zig"),
            .target = b.graph.host,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "hanaro", .module = hanaro_host_mod },
                .{ .name = "ziglet", .module = ziglet_host_mod },
            },
        }),
    });

    const smoke_step = b.step("ziglet-riscv-repl-smoke", "Run the RISC-V emulator-backed ziglet REPL protocol smoke test");
    const run_smoke = b.addRunArtifact(runner);
    smoke_step.dependOn(&run_smoke.step);
    test_step.dependOn(&run_smoke.step);
}

fn addExternalR7rsSuite(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
    ziglet_host_mod: *std.Build.Module,
    test_step: *std.Build.Step,
) void {
    if (b.lazyDependency("chibi_scheme", .{})) |chibi_dep| {
        const runner = b.addExecutable(.{
            .name = "ziglet-r7rs-external-runner",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/ziglet/testing/r7rs_external_runner.zig"),
                .target = b.graph.host,
                .optimize = optimize,
                .imports = &.{
                    .{ .name = "ziglet", .module = ziglet_host_mod },
                },
            }),
        });

        const suite_step = b.step("ziglet-r7rs-external", "Run the fetched Chibi R7RS suite against ziglet and print a transparent summary");
        const run_suite = b.addRunArtifact(runner);
        run_suite.addFileArg(chibi_dep.path("tests/r7rs-tests.scm"));
        suite_step.dependOn(&run_suite.step);
        test_step.dependOn(&run_suite.step);
    }
}
