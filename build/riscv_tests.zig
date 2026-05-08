const std = @import("std");

pub fn addTests(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    const suite_name = b.option([]const u8, "riscv-suite", "riscv-tests ISA suite to run, such as rv32ui or rv64ui") orelse "rv32ui";
    const filter = b.option([]const u8, "riscv-test", "riscv-tests case name(s) to run, such as add or add,sub") orelse "all";

    const tests_dep = b.lazyDependency("riscv_tests", .{}) orelse return;
    const env_dep = b.lazyDependency("riscv_test_env", .{}) orelse return;
    const suite = Suite.init(b, suite_name);

    const all_test_names = collectSuiteTests(b, tests_dep, suite.name);
    const test_names = selectSuiteTests(b, all_test_names, suite.name, filter);

    const runner = buildRunner(b, optimize);
    const suite_run = b.addRunArtifact(runner);
    suite_run.stdio = .inherit;

    for (test_names) |test_name| {
        const elf = compileTest(b, .{
            .tests_dep = tests_dep,
            .env_dep = env_dep,
            .suite = suite,
            .name = test_name,
        });
        suite_run.addArtifactArg(elf);
    }

    const test_step = b.step("test", if (usesAllTests(filter))
        b.fmt("Run riscv-tests {s} ISA conformance suite", .{suite.name})
    else
        b.fmt("Run selected riscv-tests {s} cases: {s}", .{ suite.name, filter }));
    test_step.dependOn(&suite_run.step);
}

const Suite = struct {
    name: []const u8,
    target: std.Build.ResolvedTarget,
    march: []const u8,
    mabi: []const u8,

    fn init(b: *std.Build, name: []const u8) Suite {
        if (name.len < 6) {
            std.debug.panic("unsupported riscv-tests suite '{s}'; expected a name like rv32ui or rv64ui", .{name});
        }

        if (std.mem.startsWith(u8, name, "rv32")) return .{
            .name = name,
            .target = b.resolveTargetQuery(.{
                .cpu_arch = .riscv32,
                .os_tag = .freestanding,
                .abi = .none,
                .cpu_model = .{ .explicit = &std.Target.riscv.cpu.generic_rv32 },
            }),
            .march = marchForExtension(b, "rv32", name[5..]),
            .mabi = "ilp32",
        };

        if (std.mem.startsWith(u8, name, "rv64")) return .{
            .name = name,
            .target = b.resolveTargetQuery(.{
                .cpu_arch = .riscv64,
                .os_tag = .freestanding,
                .abi = .none,
                .cpu_model = .{ .explicit = &std.Target.riscv.cpu.generic_rv64 },
            }),
            .march = marchForExtension(b, "rv64", name[5..]),
            .mabi = "lp64",
        };

        std.debug.panic("unsupported riscv-tests suite '{s}'; expected a name starting with rv32 or rv64", .{name});
    }
};

fn buildRunner(b: *std.Build, optimize: std.builtin.OptimizeMode) *std.Build.Step.Compile {
    const hanaro_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });

    const tests_mod = b.createModule(.{
        .root_source_file = b.path("src/riscv_tests.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "hanaro", .module = hanaro_mod },
        },
    });

    return b.addExecutable(.{
        .name = "riscv-test-runner",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/test_runner.zig"),
            .target = b.graph.host,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "riscv_tests", .module = tests_mod },
            },
        }),
    });
}

const TestCase = struct {
    tests_dep: *std.Build.Dependency,
    env_dep: *std.Build.Dependency,
    suite: Suite,
    name: []const u8,
};

fn compileTest(b: *std.Build, case: TestCase) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = null,
        .target = case.suite.target,
        .optimize = .ReleaseSmall,
        .link_libc = false,
    });

    mod.addCSourceFile(.{
        .file = case.tests_dep.path(b.fmt("isa/{s}/{s}.S", .{ case.suite.name, case.name })),
        .flags = &.{
            b.fmt("-march={s}", .{case.suite.march}),
            b.fmt("-mabi={s}", .{case.suite.mabi}),
            "-static",
            "-mcmodel=medany",
            "-fvisibility=hidden",
            "-nostdlib",
        },
    });

    mod.addIncludePath(case.env_dep.path("p"));
    mod.addIncludePath(case.tests_dep.path("isa/macros/scalar"));

    const elf = b.addExecutable(.{
        .name = b.fmt("{s}-p-{s}", .{ case.suite.name, case.name }),
        .root_module = mod,
    });
    elf.setLinkerScript(case.env_dep.path("p/link.ld"));

    return elf;
}

fn collectSuiteTests(b: *std.Build, tests_dep: *std.Build.Dependency, suite: []const u8) []const []const u8 {
    var dir = tests_dep.builder.build_root.handle.openDir(b.graph.io, b.fmt("isa/{s}", .{suite}), .{
        .iterate = true,
    }) catch |err| std.debug.panic("unable to open riscv-tests suite '{s}': {}", .{ suite, err });
    defer dir.close(b.graph.io);

    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (it.next(b.graph.io) catch |err| std.debug.panic("unable to scan riscv-tests suite '{s}': {}", .{ suite, err })) |entry| {
        if (!std.mem.endsWith(u8, entry.name, ".S")) continue;
        const name = entry.name[0 .. entry.name.len - ".S".len];
        names.append(b.allocator, b.dupe(name)) catch @panic("OOM");
    }

    if (names.items.len == 0) {
        std.debug.panic("riscv-tests suite '{s}' does not contain any .S tests", .{suite});
    }

    std.mem.sort([]const u8, names.items, {}, stringLessThan);
    return names.toOwnedSlice(b.allocator) catch @panic("OOM");
}

fn selectSuiteTests(b: *std.Build, all_names: []const []const u8, suite: []const u8, filter: []const u8) []const []const u8 {
    if (usesAllTests(filter)) return all_names;

    var selected: std.ArrayList([]const u8) = .empty;
    var it = std.mem.tokenizeScalar(u8, filter, ',');
    while (it.next()) |raw_name| {
        const name = normalizeFilterName(suite, std.mem.trim(u8, raw_name, " \t\r\n"));
        if (!hasTest(all_names, name)) {
            std.debug.panic("unknown riscv-test '{s}' in suite '{s}'", .{ name, suite });
        }
        selected.append(b.allocator, name) catch @panic("OOM");
    }

    if (selected.items.len == 0) std.debug.panic("-Driscv-test did not select any tests from suite '{s}'", .{suite});
    return selected.toOwnedSlice(b.allocator) catch @panic("OOM");
}

fn usesAllTests(filter: []const u8) bool {
    const trimmed = std.mem.trim(u8, filter, " \t\r\n");
    return trimmed.len == 0 or std.mem.eql(u8, trimmed, "all");
}

fn normalizeFilterName(suite: []const u8, name: []const u8) []const u8 {
    const prefix_len = suite.len + "-p-".len;
    if (name.len > prefix_len and std.mem.eql(u8, name[0..suite.len], suite) and std.mem.eql(u8, name[suite.len..prefix_len], "-p-")) {
        return name[prefix_len..];
    }
    if (std.mem.startsWith(u8, name, "p-")) return name["p-".len..];
    return name;
}

fn hasTest(names: []const []const u8, needle: []const u8) bool {
    for (names) |name| {
        if (std.mem.eql(u8, name, needle)) return true;
    }
    return false;
}

fn stringLessThan(_: void, lhs: []const u8, rhs: []const u8) bool {
    return std.mem.lessThan(u8, lhs, rhs);
}

fn marchForExtension(b: *std.Build, xlen: []const u8, extension: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, extension, 'd') != null) {
        return b.fmt("{s}ifd", .{xlen});
    }
    if (std.mem.indexOfScalar(u8, extension, 'f') != null) {
        return b.fmt("{s}if", .{xlen});
    }
    if (std.mem.indexOfScalar(u8, extension, 'i') != null) {
        return b.fmt("{s}{s}", .{ xlen, extension });
    }
    return b.fmt("{s}i{s}", .{ xlen, extension });
}
