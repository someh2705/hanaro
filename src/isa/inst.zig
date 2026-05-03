pub const Reg = u5;

pub const RType = struct {
    rd: Reg,
    rs1: Reg,
    rs2: Reg,
};

pub const Instruction = union(enum) {
    add: RType,

    illegal: u32,
};
