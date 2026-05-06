const Memory = @import("memory.zig");
const inst = @import("isa/inst.zig");

pc: u32,
regs: [31]u32,
memory: *Memory,

const Cpu = @This();

pub const Error = Memory.Error || error{
    Halt,
    IllegalInstruction,
    UnsupportedInstruction,
};

pub const RunError = Memory.Error || error{
    IllegalInstruction,
    UnsupportedInstruction,
};

pub fn init(memory: *Memory) Cpu {
    return .{
        .pc = 0,
        .regs = [_]u32{0} ** 31,
        .memory = memory,
    };
}

pub fn step(self: *Cpu) Error!void {
    const instruction = try self.memory.read32(self.pc);
    const decoded = decode(instruction);
    var next_pc = self.pc +% 4;

    try self.execute(decoded, &next_pc);
    self.pc = next_pc;
}

pub fn runUntilHalt(self: *Cpu) RunError!usize {
    var step_count: usize = 0;

    while (true) {
        self.step() catch |err| switch (err) {
            error.Halt => return step_count + 1,
            error.OutOfBounds => return error.OutOfBounds,
            error.IllegalInstruction => return error.IllegalInstruction,
            error.UnsupportedInstruction => return error.UnsupportedInstruction,
        };

        step_count += 1;
    }
}

fn execute(self: *Cpu, decoded: inst.Instruction, next_pc: *u32) Error!void {
    _ = next_pc;

    switch (decoded) {
        .addi => |i| self.writeReg(i.rd, self.readReg(i.rs1) +% signExtend(i.imm)),
        .add => |r| self.writeReg(r.rd, self.readReg(r.rs1) +% self.readReg(r.rs2)),
        .sub => |r| self.writeReg(r.rd, self.readReg(r.rs1) -% self.readReg(r.rs2)),
        .ebreak => return error.Halt,
        .illegal => return error.IllegalInstruction,
        else => return error.UnsupportedInstruction,
    }
}

pub fn readReg(self: *const Cpu, reg: inst.Reg) u32 {
    if (reg == 0) return 0;
    return self.regs[regIndex(reg)];
}

fn writeReg(self: *Cpu, reg: inst.Reg, value: u32) void {
    if (reg == 0) return;
    self.regs[regIndex(reg)] = value;
}

fn signExtend(value: i12) u32 {
    return @bitCast(@as(i32, value));
}

fn regIndex(reg: inst.Reg) usize {
    return @as(usize, @intCast(reg)) - 1;
}

const decode = @import("isa/decode.zig").decode;
