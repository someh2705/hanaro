const std = @import("std");
const ziglet = @import("ziglet");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var vm = try ziglet.Vm.initWithOptions(init.gpa, .{
        .system_io = init.io,
        .environ_map = init.environ_map,
        .command_line = args,
    });
    defer vm.deinit();

    var checks: usize = 0;
    try expectInt(&vm, "42", 42, &checks);
    try expectInt(&vm, "(+ 1 2 3)", 6, &checks);
    try expectInt(&vm, "(- (+ 10 2) 5)", 7, &checks);

    std.debug.print("ziglet jit smoke: {} checks passed\n", .{checks});
}

fn expectInt(vm: *ziglet.Vm, source: []const u8, expected: i64, checks: *usize) !void {
    const result = try ziglet.jit.evalSource(vm, source);
    if (result != .integer or result.integer != expected) return error.UnexpectedResult;
    checks.* += 1;
}
