const std = @import("std");
const hanaro = @import("hanaro");

pub fn main(init: std.process.Init) !void {
    var memory = try hanaro.Memory.init(256, 0, std.heap.page_allocator);
    defer memory.deinit();

    try hanaro.hex.load(&memory, @embedFile("program.hex"));

    var cpu = hanaro.Cpu.init(&memory);
    const step_count = try cpu.runUntilHalt();

    var buffer: [256]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &buffer);
    const stdout = &stdout_writer.interface;

    try stdout.print("executed {} instructions\n", .{step_count});
    try stdout.print("x1 = {}\n", .{cpu.readReg(1)});
    try stdout.print("x2 = {}\n", .{cpu.readReg(2)});
    try stdout.print("x3 = {}\n", .{cpu.readReg(3)});
    try stdout.flush();
}
