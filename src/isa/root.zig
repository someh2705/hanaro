pub const rv32i = @import("rv32i.zig");
pub const encoding = @import("encoding.zig");

pub const bits = rv32i.bits;
pub const inst = rv32i.inst;
pub const disasm = rv32i.disasm;

pub const Word = rv32i.Word;
pub const Inst = rv32i.Inst;
pub const Opcode = rv32i.Opcode;

pub const Reg = rv32i.Reg;
pub const RType = rv32i.RType;
pub const IType = rv32i.IType;
pub const SType = rv32i.SType;
pub const BType = rv32i.BType;
pub const UType = rv32i.UType;
pub const JType = rv32i.JType;
pub const FenceType = rv32i.FenceType;
pub const CsrOp = rv32i.CsrOp;
pub const CsrType = rv32i.CsrType;
pub const Instruction = rv32i.Instruction;

pub const decode = rv32i.decode;
