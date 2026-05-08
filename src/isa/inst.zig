pub const Reg = u5;

pub const RType = struct {
    rd: Reg,
    rs1: Reg,
    rs2: Reg,
};

pub const IType = struct {
    rd: Reg,
    rs1: Reg,
    imm: i12,
};

pub const SType = struct {
    rs1: Reg,
    rs2: Reg,
    imm: i12,
};

pub const BType = struct {
    rs1: Reg,
    rs2: Reg,
    imm: i13,
};

pub const UType = struct {
    rd: Reg,
    imm: u20,
};

pub const JType = struct {
    rd: Reg,
    imm: i21,
};

pub const FenceType = struct {
    fm: u4,
    pred: u4,
    succ: u4,
};

pub const CsrOp = enum {
    csrrw,
    csrrs,
    csrrc,
    csrrwi,
    csrrsi,
    csrrci,
};

pub const CsrType = struct {
    op: CsrOp,
    rd: Reg,
    rs1: Reg,
    csr: u12,
};

pub const Instruction = union(enum) {
    // zig fmt: off
    lui:   UType,
    auipc: UType,

    jal:  JType,
    jalr: IType,

    add:    RType,
    sub:    RType,
    sll:    RType,
    slt:    RType,
    sltu:   RType,
    xor:    RType,
    srl:    RType,
    sra:    RType,
    @"or":  RType,
    @"and": RType,

    addi:  IType,
    slti:  IType,
    sltiu: IType,
    xori:  IType,
    ori:   IType,
    andi:  IType,
    slli:  IType,
    srli:  IType,
    srai:  IType,

    lb:  IType,
    lh:  IType,
    lw:  IType,
    lbu: IType,
    lhu: IType,

    sb: SType,
    sh: SType,
    sw: SType,

    beq:  BType,
    bne:  BType,
    blt:  BType,
    bge:  BType,
    bltu: BType,
    bgeu: BType,

    fence: FenceType,
    fence_i,

    ecall,
    ebreak,
    mret,
    csr: CsrType,

    illegal: u32,
    // zig fmt: on
};
