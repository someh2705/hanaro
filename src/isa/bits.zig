const std = @import("std");
const testing = std.testing;

pub const Word = u32;
pub const Inst = Word;

pub const Opcode = enum(u7) {
    // zig fmt: off
    op     = 0b0110011,
    load   = 0b0000011,
    store  = 0b0100011,
    branch = 0b1100011,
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

test "extract R-type fields: add x3, x4, x6" {
    const raw = 0x006201b3;

    try testing.expectEqual(Opcode.op, opcode(raw).?);
    try testing.expectEqual(@as(u5, 3), rd(raw));
    try testing.expectEqual(@as(u3, 0), funct3(raw));
    try testing.expectEqual(@as(u5, 4), rs1(raw));
    try testing.expectEqual(@as(u5, 6), rs2(raw));
    try testing.expectEqual(@as(u7, 0), funct7(raw));
}
