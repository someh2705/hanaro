const std = @import("std");
const riscv_tests = @import("riscv_tests");

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    if (args.len < 2) {
        std.debug.print("usage: test_runner <elf> [elf...]\n", .{});
        std.process.exit(2);
    }

    var failed = false;
    for (args[1..]) |elf_path| {
        failed = runOne(init.io, allocator, elf_path) or failed;
    }

    if (failed) {
        std.process.exit(1);
    }
}

fn runOne(io: std.Io, allocator: std.mem.Allocator, elf_path: []const u8) bool {
    const elf_data = std.Io.Dir.cwd().readFileAlloc(io, elf_path, allocator, .limited(16 * 1024 * 1024)) catch |err| {
        std.debug.print("error reading {s}: {}\n", .{ elf_path, err });
        return true;
    };
    defer allocator.free(elf_data);

    const test_name = std.fs.path.stem(elf_path);
    const result = riscv_tests.runElf(elf_data, allocator, 2_000_000) catch |err| {
        std.debug.print("FATAL {s}: {}\n", .{ test_name, err });
        return true;
    };

    switch (result) {
        .pass => {
            std.debug.print("PASS  {s}\n", .{test_name});
            return false;
        },
        .fail => |n| {
            std.debug.print("FAIL  {s}  (test case #{})\n", .{ test_name, n });
            return true;
        },
    }
}
