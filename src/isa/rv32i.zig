pub const bits = @import("bits.zig");
pub const inst = @import("inst.zig");
pub const disasm = @import("disasm.zig");
pub const encoding = @import("encoding.zig");

pub const Word = bits.Word;
pub const Inst = bits.Inst;
pub const Opcode = bits.Opcode;

pub const Reg = inst.Reg;
pub const RType = inst.RType;
pub const IType = inst.IType;
pub const SType = inst.SType;
pub const BType = inst.BType;
pub const UType = inst.UType;
pub const JType = inst.JType;
pub const FenceType = inst.FenceType;
pub const CsrOp = inst.CsrOp;
pub const CsrType = inst.CsrType;
pub const Instruction = inst.Instruction;

pub const decode = @import("decode.zig").decode;
