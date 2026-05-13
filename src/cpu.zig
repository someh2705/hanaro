const Memory = @import("memory.zig");
const inst = @import("isa/inst.zig");

pc: u32,
regs: [31]u32,
memory: *Memory,

const Cpu = @This();

pub const Event = enum {
    none,
    ecall,
};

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

pub fn step(self: *Cpu) Error!Event {
    const instruction = try self.memory.read32(self.pc);
    const decoded = decode(instruction);
    var next_pc = self.pc +% 4;

    const event = try self.execute(decoded, &next_pc);
    self.pc = next_pc;
    return event;
}

pub fn runUntilHalt(self: *Cpu) RunError!usize {
    var step_count: usize = 0;

    while (true) {
        _ = self.step() catch |err| switch (err) {
            error.Halt => return step_count + 1,
            error.OutOfBounds => return error.OutOfBounds,
            error.IllegalInstruction => return error.IllegalInstruction,
            error.UnsupportedInstruction => return error.UnsupportedInstruction,
        };

        step_count += 1;
    }
}

fn execute(self: *Cpu, decoded: inst.Instruction, next_pc: *u32) Error!Event {
    switch (decoded) {
        .lui => |u| self.writeReg(u.rd, @as(u32, u.imm) << 12),
        .auipc => |u| self.writeReg(u.rd, self.pc +% (@as(u32, u.imm) << 12)),
        .jal => |j| {
            self.writeReg(j.rd, next_pc.*);
            next_pc.* = self.pc +% @as(u32, @bitCast(@as(i32, j.imm)));
        },
        .jalr => |i| {
            const target = (self.readReg(i.rs1) +% ext32(i.imm)) & ~@as(u32, 1);
            self.writeReg(i.rd, next_pc.*);
            next_pc.* = target;
        },

        .lb => |i| self.writeReg(i.rd, sext8(try self.memory.read8(self.ea(i)))),
        .lh => |i| self.writeReg(i.rd, sext16(try self.memory.read16(self.ea(i)))),
        .lw => |i| self.writeReg(i.rd, try self.memory.read32(self.ea(i))),
        .lbu => |i| self.writeReg(i.rd, try self.memory.read8(self.ea(i))),
        .lhu => |i| self.writeReg(i.rd, try self.memory.read16(self.ea(i))),

        .sb => |s| try self.memory.write8(self.sa(s), @truncate(self.readReg(s.rs2))),
        .sh => |s| try self.memory.write16(self.sa(s), @truncate(self.readReg(s.rs2))),
        .sw => |s| try self.memory.write32(self.sa(s), self.readReg(s.rs2)),

        .add => |r| self.writeReg(r.rd, self.readReg(r.rs1) +% self.readReg(r.rs2)),
        .sub => |r| self.writeReg(r.rd, self.readReg(r.rs1) -% self.readReg(r.rs2)),
        .sll => |r| self.writeReg(r.rd, self.readReg(r.rs1) << shamt(self.readReg(r.rs2))),
        .slt => |r| self.writeReg(r.rd, boolToU32(signed(self.readReg(r.rs1)) < signed(self.readReg(r.rs2)))),
        .sltu => |r| self.writeReg(r.rd, boolToU32(self.readReg(r.rs1) < self.readReg(r.rs2))),
        .xor => |r| self.writeReg(r.rd, self.readReg(r.rs1) ^ self.readReg(r.rs2)),
        .srl => |r| self.writeReg(r.rd, self.readReg(r.rs1) >> shamt(self.readReg(r.rs2))),
        .sra => |r| self.writeReg(r.rd, @bitCast(signed(self.readReg(r.rs1)) >> shamt(self.readReg(r.rs2)))),
        .@"or" => |r| self.writeReg(r.rd, self.readReg(r.rs1) | self.readReg(r.rs2)),
        .@"and" => |r| self.writeReg(r.rd, self.readReg(r.rs1) & self.readReg(r.rs2)),

        .addi => |i| self.writeReg(i.rd, self.readReg(i.rs1) +% ext32(i.imm)),
        .slti => |i| self.writeReg(i.rd, boolToU32(signed(self.readReg(i.rs1)) < @as(i32, i.imm))),
        .sltiu => |i| self.writeReg(i.rd, boolToU32(self.readReg(i.rs1) < ext32(i.imm))),
        .xori => |i| self.writeReg(i.rd, self.readReg(i.rs1) ^ ext32(i.imm)),
        .ori => |i| self.writeReg(i.rd, self.readReg(i.rs1) | ext32(i.imm)),
        .andi => |i| self.writeReg(i.rd, self.readReg(i.rs1) & ext32(i.imm)),
        .slli => |i| self.writeReg(i.rd, self.readReg(i.rs1) << shamtI(i.imm)),
        .srli => |i| self.writeReg(i.rd, self.readReg(i.rs1) >> shamtI(i.imm)),
        .srai => |i| self.writeReg(i.rd, @bitCast(signed(self.readReg(i.rs1)) >> shamtI(i.imm))),

        .beq => |b| {
            if (self.readReg(b.rs1) == self.readReg(b.rs2)) next_pc.* = self.brTarget(b.imm);
        },
        .bne => |b| {
            if (self.readReg(b.rs1) != self.readReg(b.rs2)) next_pc.* = self.brTarget(b.imm);
        },
        .blt => |b| {
            if (signed(self.readReg(b.rs1)) < signed(self.readReg(b.rs2))) next_pc.* = self.brTarget(b.imm);
        },
        .bge => |b| {
            if (signed(self.readReg(b.rs1)) >= signed(self.readReg(b.rs2))) next_pc.* = self.brTarget(b.imm);
        },
        .bltu => |b| {
            if (self.readReg(b.rs1) < self.readReg(b.rs2)) next_pc.* = self.brTarget(b.imm);
        },
        .bgeu => |b| {
            if (self.readReg(b.rs1) >= self.readReg(b.rs2)) next_pc.* = self.brTarget(b.imm);
        },

        .ecall => return .ecall,
        .ebreak => return error.Halt,
        .mret => {},
        .csr => |c| self.writeReg(c.rd, readCsr(c.csr)),
        .fence => {},
        .fence_i => {},
        .illegal => return error.IllegalInstruction,
    }

    return .none;
}

pub fn readReg(self: *const Cpu, reg: inst.Reg) u32 {
    if (reg == 0) return 0;
    return self.regs[regIdx(reg)];
}

pub fn writeReg(self: *Cpu, reg: inst.Reg, value: u32) void {
    if (reg == 0) return;
    self.regs[regIdx(reg)] = value;
}

fn ea(self: *const Cpu, i: inst.IType) u32 {
    return self.readReg(i.rs1) +% ext32(i.imm);
}

fn sa(self: *const Cpu, s: inst.SType) u32 {
    return self.readReg(s.rs1) +% ext32(s.imm);
}

fn brTarget(self: *const Cpu, imm: i13) u32 {
    return self.pc +% @as(u32, @bitCast(@as(i32, imm)));
}

fn ext32(imm: i12) u32 {
    return @bitCast(@as(i32, imm));
}

fn signed(value: u32) i32 {
    return @bitCast(value);
}

fn shamt(value: u32) u5 {
    return @truncate(value);
}

fn shamtI(imm: i12) u5 {
    return @truncate(@as(u12, @bitCast(imm)));
}

fn sext8(value: u8) u32 {
    return @bitCast(@as(i32, @as(i8, @bitCast(value))));
}

fn sext16(value: u16) u32 {
    return @bitCast(@as(i32, @as(i16, @bitCast(value))));
}

fn boolToU32(value: bool) u32 {
    return if (value) 1 else 0;
}

fn readCsr(csr: u12) u32 {
    // Enough for riscv-test-env startup: mhartid and ignored setup CSRs read as zero.
    _ = csr;
    return 0;
}

fn regIdx(reg: inst.Reg) usize {
    return @as(usize, @intCast(reg)) - 1;
}

const decode = @import("isa/decode.zig").decode;
