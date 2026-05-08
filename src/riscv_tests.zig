const std = @import("std");
const Cpu = @import("cpu.zig");
const Memory = @import("memory.zig");
const elf_mod = @import("elf.zig");

pub const Result = union(enum) {
    pass,
    fail: u32,
};

pub const RunError = std.mem.Allocator.Error || Memory.Error || elf_mod.Error || error{
    Timeout,
    IllegalInstruction,
    UnsupportedInstruction,
};

pub fn runElf(elf_data: []const u8, allocator: std.mem.Allocator, max_steps: usize) RunError!Result {
    const elf = try elf_mod.Elf32.parse(elf_data);
    var memory = try Memory.initFromElf(elf, allocator);
    defer memory.deinit();

    var cpu = Cpu.init(&memory);
    cpu.pc = elf.entryPoint();

    var steps: usize = 0;
    while (steps < max_steps) : (steps += 1) {
        const event = cpu.step() catch |err| switch (err) {
            error.Halt => break,
            error.OutOfBounds => return error.OutOfBounds,
            error.IllegalInstruction => {
                const raw = memory.read32(cpu.pc) catch 0;
                std.debug.print("illegal instruction pc=0x{x} raw=0x{x}\n", .{ cpu.pc, raw });
                return error.IllegalInstruction;
            },
            error.UnsupportedInstruction => return error.UnsupportedInstruction,
        };

        switch (event) {
            .none => {},
            .ecall => signalTohost(&memory, cpu.readReg(3)) catch |err| return err,
        }

        if (memory.tohost_value != 0) break;
    } else {
        return error.Timeout;
    }

    return decodeTohost(memory.tohost_value);
}

fn decodeTohost(value: u32) Result {
    if (value == 1) return .pass;
    return .{ .fail = value >> 1 };
}

fn signalTohost(memory: *Memory, value: u32) Memory.Error!void {
    memory.tohost_value = value;
    if (memory.tohost_addr) |tohost_addr| {
        try memory.write32(tohost_addr, value);
    }
}
