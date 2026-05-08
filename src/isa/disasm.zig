const std = @import("std");
const inst = @import("inst.zig");

pub const Error = std.Io.Writer.Error;

pub fn format(writer: *std.Io.Writer, instruction: inst.Instruction) Error!void {
    switch (instruction) {
        .lui, .auipc => |u| {
            try writer.print("{s} x{}, 0x{x}", .{ @tagName(instruction), u.rd, u.imm });
        },
        .jal => |j| {
            try writer.print("jal x{}, {}", .{ j.rd, j.imm });
        },
        .jalr => |i| {
            try writer.print("jalr x{}, {}(x{})", .{ i.rd, i.imm, i.rs1 });
        },
        .add, .sub, .sll, .slt, .sltu, .xor, .srl, .sra, .@"or", .@"and" => |r| {
            try writer.print("{s} x{}, x{}, x{}", .{ @tagName(instruction), r.rd, r.rs1, r.rs2 });
        },
        .addi, .slti, .sltiu, .xori, .ori, .andi, .slli, .srli, .srai => |i| {
            try writer.print("{s} x{}, x{}, {}", .{ @tagName(instruction), i.rd, i.rs1, i.imm });
        },
        .lb, .lh, .lw, .lbu, .lhu => |i| {
            try writer.print("{s} x{}, {}(x{})", .{ @tagName(instruction), i.rd, i.imm, i.rs1 });
        },
        .sb, .sh, .sw => |s| {
            try writer.print("{s} x{}, {}(x{})", .{ @tagName(instruction), s.rs2, s.imm, s.rs1 });
        },
        .beq, .bne, .blt, .bge, .bltu, .bgeu => |b| {
            try writer.print("{s} x{}, x{}, {}", .{ @tagName(instruction), b.rs1, b.rs2, b.imm });
        },
        .fence => |f| {
            try writer.writeAll("fence ");
            try formatFenceSet(writer, f.pred);
            try writer.writeAll(", ");
            try formatFenceSet(writer, f.succ);
        },
        .fence_i => try writer.writeAll("fence.i"),
        .ecall, .ebreak => try writer.writeAll(@tagName(instruction)),
        .mret => try writer.writeAll("mret"),
        .csr => |c| try writer.print("{s} x{}, 0x{x}, x{}", .{ @tagName(c.op), c.rd, c.csr, c.rs1 }),
        .illegal => |raw| try writer.print(".word 0x{x:0>8}", .{raw}),
    }
}

fn formatFenceSet(writer: *std.Io.Writer, mask: u4) Error!void {
    if (mask == 0) {
        try writer.writeAll("0");
        return;
    }

    if (mask & 0b1000 != 0) try writer.writeAll("i");
    if (mask & 0b0100 != 0) try writer.writeAll("o");
    if (mask & 0b0010 != 0) try writer.writeAll("r");
    if (mask & 0b0001 != 0) try writer.writeAll("w");
}
