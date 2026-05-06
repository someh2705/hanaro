const std = @import("std");

pub const Word = u32;
pub const Inst = Word;

pub const Opcode = enum(u7) {
    // zig fmt: off
    lui      = 0b0110111,
    auipc    = 0b0010111,
    jal      = 0b1101111,
    jalr     = 0b1100111,
    op       = 0b0110011,
    op_imm   = 0b0010011,
    load     = 0b0000011,
    store    = 0b0100011,
    branch   = 0b1100011,
    misc_mem = 0b0001111,
    system   = 0b1110011,
    // zig fmt: on
};

pub fn opcode(raw: Word) ?Opcode {
    const op: u7 = @truncate(raw);
    return std.enums.fromInt(Opcode, op);
}

pub fn rd(raw: Word) u5 {
    return @truncate(raw >> 7);
}

pub fn funct3(raw: Word) u3 {
    return @truncate(raw >> 12);
}

pub fn rs1(raw: Word) u5 {
    return @truncate(raw >> 15);
}

pub fn rs2(raw: Word) u5 {
    return @truncate(raw >> 20);
}

pub fn funct7(raw: Word) u7 {
    return @truncate(raw >> 25);
}

pub fn shamt(raw: Word) u5 {
    return @truncate(raw >> 20);
}

pub fn imm12(raw: Word) u12 {
    return @truncate(raw >> 20);
}

pub fn immI(raw: Word) i12 {
    return @bitCast(imm12(raw));
}

pub fn immU(raw: Word) u20 {
    return @truncate(raw >> 12);
}

pub fn immS(raw: Word) i12 {
    const imm11_5: u7 = @truncate(raw >> 25);
    const imm4_0: u5 = @truncate(raw >> 7);
    const imm: u12 = (@as(u12, imm11_5) << 5) | @as(u12, imm4_0);
    return @bitCast(imm);
}

pub fn immB(raw: Word) i13 {
    const imm12_bit: u1 = @truncate(raw >> 31);
    const imm10_5: u6 = @truncate(raw >> 25);
    const imm4_1: u4 = @truncate(raw >> 8);
    const imm11: u1 = @truncate(raw >> 7);
    const imm: u13 = (@as(u13, imm12_bit) << 12) |
        (@as(u13, imm11) << 11) |
        (@as(u13, imm10_5) << 5) |
        (@as(u13, imm4_1) << 1);
    return @bitCast(imm);
}

pub fn immJ(raw: Word) i21 {
    const imm20: u1 = @truncate(raw >> 31);
    const imm10_1: u10 = @truncate(raw >> 21);
    const imm11: u1 = @truncate(raw >> 20);
    const imm19_12: u8 = @truncate(raw >> 12);
    const imm: u21 = (@as(u21, imm20) << 20) |
        (@as(u21, imm19_12) << 12) |
        (@as(u21, imm11) << 11) |
        (@as(u21, imm10_1) << 1);
    return @bitCast(imm);
}

pub fn fenceFm(raw: Word) u4 {
    return @truncate(raw >> 28);
}

pub fn fencePred(raw: Word) u4 {
    return @truncate(raw >> 24);
}

pub fn fenceSucc(raw: Word) u4 {
    return @truncate(raw >> 20);
}
