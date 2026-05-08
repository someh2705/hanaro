const bits = @import("bits.zig");
const inst = @import("inst.zig");

pub fn decode(raw: bits.Word) inst.Instruction {
    const op = bits.opcode(raw) orelse return .{ .illegal = raw };

    return switch (op) {
        .op => decodeOp(raw),
        .jalr => decodeJalr(raw),
        .load => decodeLoad(raw),
        .store => decodeStore(raw),
        .op_imm => decodeOpImm(raw),
        .branch => decodeBranch(raw),
        .system => decodeSystem(raw),
        .misc_mem => decodeMiscMem(raw),
        .lui => .{ .lui = decodeU(raw) },
        .jal => .{ .jal = decodeJ(raw) },
        .auipc => .{ .auipc = decodeU(raw) },
    };
}

fn decodeU(raw: bits.Word) inst.UType {
    return .{
        .rd = bits.rd(raw),
        .imm = bits.immU(raw),
    };
}

fn decodeJ(raw: bits.Word) inst.JType {
    return .{
        .rd = bits.rd(raw),
        .imm = bits.immJ(raw),
    };
}

fn decodeJalr(raw: bits.Word) inst.Instruction {
    const i = inst.IType{
        .rd = bits.rd(raw),
        .rs1 = bits.rs1(raw),
        .imm = bits.immI(raw),
    };

    return switch (bits.funct3(raw)) {
        0b000 => .{ .jalr = i },
        else => .{ .illegal = raw },
    };
}

fn decodeOp(raw: bits.Word) inst.Instruction {
    const funct7: u7 = bits.funct7(raw);
    const funct3: u3 = bits.funct3(raw);
    const key: u10 = (@as(u10, funct7) << 3) | @as(u10, funct3);
    const r = inst.RType{
        .rd = bits.rd(raw),
        .rs1 = bits.rs1(raw),
        .rs2 = bits.rs2(raw),
    };

    return switch (key) {
        match(0b0000000, 0b000) => .{ .add = r },
        match(0b0100000, 0b000) => .{ .sub = r },
        match(0b0000000, 0b001) => .{ .sll = r },
        match(0b0000000, 0b010) => .{ .slt = r },
        match(0b0000000, 0b011) => .{ .sltu = r },
        match(0b0000000, 0b100) => .{ .xor = r },
        match(0b0000000, 0b101) => .{ .srl = r },
        match(0b0100000, 0b101) => .{ .sra = r },
        match(0b0000000, 0b110) => .{ .@"or" = r },
        match(0b0000000, 0b111) => .{ .@"and" = r },
        else => .{ .illegal = raw },
    };
}

fn match(comptime funct7: u7, comptime funct3: u3) u10 {
    return (@as(u10, funct7) << 3) | @as(u10, funct3);
}

fn decodeOpImm(raw: bits.Word) inst.Instruction {
    const i = inst.IType{
        .rd = bits.rd(raw),
        .rs1 = bits.rs1(raw),
        .imm = bits.immI(raw),
    };
    const sh = inst.IType{
        .rd = bits.rd(raw),
        .rs1 = bits.rs1(raw),
        .imm = @intCast(bits.shamt(raw)),
    };

    return switch (bits.funct3(raw)) {
        0b000 => .{ .addi = i },
        0b001 => switch (bits.funct7(raw)) {
            0b0000000 => .{ .slli = sh },
            else => .{ .illegal = raw },
        },
        0b010 => .{ .slti = i },
        0b011 => .{ .sltiu = i },
        0b100 => .{ .xori = i },
        0b101 => switch (bits.funct7(raw)) {
            0b0000000 => .{ .srli = sh },
            0b0100000 => .{ .srai = sh },
            else => .{ .illegal = raw },
        },
        0b110 => .{ .ori = i },
        0b111 => .{ .andi = i },
    };
}

fn decodeLoad(raw: bits.Word) inst.Instruction {
    const i = inst.IType{
        .rd = bits.rd(raw),
        .rs1 = bits.rs1(raw),
        .imm = bits.immI(raw),
    };

    return switch (bits.funct3(raw)) {
        0b000 => .{ .lb = i },
        0b001 => .{ .lh = i },
        0b010 => .{ .lw = i },
        0b100 => .{ .lbu = i },
        0b101 => .{ .lhu = i },
        else => .{ .illegal = raw },
    };
}

fn decodeStore(raw: bits.Word) inst.Instruction {
    const s = inst.SType{
        .rs1 = bits.rs1(raw),
        .rs2 = bits.rs2(raw),
        .imm = bits.immS(raw),
    };

    return switch (bits.funct3(raw)) {
        0b000 => .{ .sb = s },
        0b001 => .{ .sh = s },
        0b010 => .{ .sw = s },
        else => .{ .illegal = raw },
    };
}

fn decodeBranch(raw: bits.Word) inst.Instruction {
    const b = inst.BType{
        .rs1 = bits.rs1(raw),
        .rs2 = bits.rs2(raw),
        .imm = bits.immB(raw),
    };

    return switch (bits.funct3(raw)) {
        0b000 => .{ .beq = b },
        0b001 => .{ .bne = b },
        0b100 => .{ .blt = b },
        0b101 => .{ .bge = b },
        0b110 => .{ .bltu = b },
        0b111 => .{ .bgeu = b },
        else => .{ .illegal = raw },
    };
}

fn decodeMiscMem(raw: bits.Word) inst.Instruction {
    if (bits.rd(raw) != 0 or bits.rs1(raw) != 0) return .{ .illegal = raw };

    return switch (bits.funct3(raw)) {
        0b000 => if (bits.fenceFm(raw) == 0) .{ .fence = .{
            .fm = bits.fenceFm(raw),
            .pred = bits.fencePred(raw),
            .succ = bits.fenceSucc(raw),
        } } else .{ .illegal = raw },
        0b001 => if (bits.imm12(raw) == 0) .fence_i else .{ .illegal = raw },
        else => .{ .illegal = raw },
    };
}

fn decodeSystem(raw: bits.Word) inst.Instruction {
    if (bits.funct3(raw) != 0) {
        return switch (bits.funct3(raw)) {
            0b001, 0b010, 0b011, 0b101, 0b110, 0b111 => .{ .csr = .{
                .op = switch (bits.funct3(raw)) {
                    0b001 => .csrrw,
                    0b010 => .csrrs,
                    0b011 => .csrrc,
                    0b101 => .csrrwi,
                    0b110 => .csrrsi,
                    0b111 => .csrrci,
                    else => unreachable,
                },
                .rd = bits.rd(raw),
                .rs1 = bits.rs1(raw),
                .csr = bits.imm12(raw),
            } },
            else => .{ .illegal = raw },
        };
    }

    if (bits.rd(raw) != 0 or bits.rs1(raw) != 0) {
        return .{ .illegal = raw };
    }

    return switch (bits.imm12(raw)) {
        0 => .ecall,
        1 => .ebreak,
        0x302 => .mret,
        else => .{ .illegal = raw },
    };
}
