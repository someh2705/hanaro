const bits = @import("bits.zig");
const inst = @import("inst.zig");

pub fn decode(raw: bits.Word) inst.Instruction {
    const op = bits.opcode(raw) orelse return .{ .illegal = raw };

    return switch (op) {
        .op => decodeOp(raw),
        else => .{ .illegal = raw },
    };
}

fn decodeOp(raw: bits.Word) inst.Instruction {
    return switch (bits.funct3(raw)) {
        0b000 => switch (bits.funct7(raw)) {
            0b0000000 => .{ .add = .{
                .rd = bits.rd(raw),
                .rs1 = bits.rs1(raw),
                .rs2 = bits.rs2(raw),
            } },
            else => .{ .illegal = raw },
        },
        else => .{ .illegal = raw },
    };
}
