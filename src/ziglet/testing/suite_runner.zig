const std = @import("std");
const ziglet = @import("ziglet");

const Stats = struct {
    assertions: usize = 0,
    passed: usize = 0,
    failed: usize = 0,
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) {
        std.debug.print("usage: ziglet-suite-runner <suite.scm>\n", .{});
        std.process.exit(2);
    }

    const source = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(2 * 1024 * 1024));
    defer init.gpa.free(source);

    var vm = try ziglet.Vm.initWithOptions(init.gpa, .{
        .system_io = init.io,
        .environ_map = init.environ_map,
        .command_line = args,
    });
    defer vm.deinit();

    const forms = try ziglet.readAll(vm.allocator, source);
    var stats: Stats = .{};
    for (forms) |form| {
        try runForm(&vm, form, &stats);
    }

    std.debug.print("ziglet r7rs-small suite: {}/{} assertions passed\n", .{ stats.passed, stats.assertions });
    if (stats.failed != 0 or stats.assertions == 0) {
        std.debug.print("ziglet suite failed: {} failed assertions\n", .{stats.failed});
        std.process.exit(1);
    }
}

fn runForm(vm: *ziglet.Vm, form: ziglet.Value, stats: *Stats) !void {
    if (form != .pair or form.pair.car != .symbol or !std.mem.eql(u8, form.pair.car.symbol, "assert-equal")) {
        _ = try vm.eval(vm.global, form);
        return;
    }

    const args = try ziglet.core.listToSlice(vm.allocator, form.pair.cdr);
    if (args.len != 2) return error.InvalidSpecialForm;
    stats.assertions += 1;
    const expected = try vm.eval(vm.global, args[0]);
    const actual = try vm.eval(vm.global, args[1]);
    if (ziglet.Value.equal(expected, actual)) {
        stats.passed += 1;
    } else {
        stats.failed += 1;
        const expected_text = try ziglet.formatAlloc(vm.allocator, expected);
        const actual_text = try ziglet.formatAlloc(vm.allocator, actual);
        std.debug.print("FAIL expected {s}, got {s}\n", .{ expected_text, actual_text });
    }
}
