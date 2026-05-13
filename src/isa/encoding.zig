pub const ecall: u32 = 0x00000073;
pub const ebreak: u32 = 0x00100073;

pub fn add(rd: u5, rs1: u5, rs2: u5) u32 {
    return rType(0b0000000, rs2, rs1, 0b000, rd, 0b0110011);
}

pub fn sub(rd: u5, rs1: u5, rs2: u5) u32 {
    return rType(0b0100000, rs2, rs1, 0b000, rd, 0b0110011);
}

pub fn addi(rd: u5, rs1: u5, imm: i12) u32 {
    return iType(imm, rs1, 0b000, rd, 0b0010011);
}

pub fn lui(rd: u5, imm: u20) u32 {
    return uType(imm, rd, 0b0110111);
}

pub fn sw(rs2: u5, rs1: u5, imm: i12) u32 {
    return sType(imm, rs2, rs1, 0b010, 0b0100011);
}

pub fn rType(funct7: u7, rs2: u5, rs1: u5, funct3: u3, rd: u5, opcode: u7) u32 {
    return (@as(u32, funct7) << 25) |
        (@as(u32, rs2) << 20) |
        (@as(u32, rs1) << 15) |
        (@as(u32, funct3) << 12) |
        (@as(u32, rd) << 7) |
        opcode;
}

pub fn iType(imm: i12, rs1: u5, funct3: u3, rd: u5, opcode: u7) u32 {
    const raw_imm: u12 = @bitCast(imm);
    return (@as(u32, raw_imm) << 20) |
        (@as(u32, rs1) << 15) |
        (@as(u32, funct3) << 12) |
        (@as(u32, rd) << 7) |
        opcode;
}

pub fn uType(imm: u20, rd: u5, opcode: u7) u32 {
    return (@as(u32, imm) << 12) |
        (@as(u32, rd) << 7) |
        opcode;
}

pub fn sType(imm: i12, rs2: u5, rs1: u5, funct3: u3, opcode: u7) u32 {
    const raw_imm: u12 = @bitCast(imm);
    return (@as(u32, raw_imm >> 5) << 25) |
        (@as(u32, rs2) << 20) |
        (@as(u32, rs1) << 15) |
        (@as(u32, funct3) << 12) |
        (@as(u32, raw_imm & 0x1f) << 7) |
        opcode;
}
