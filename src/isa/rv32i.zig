pub const bits = @import("bits.zig");
pub const inst = @import("inst.zig");
pub const disasm = @import("disasm.zig");

pub const Word = bits.Word;
pub const Inst = bits.Inst;
pub const Opcode = bits.Opcode;

pub const Reg = inst.Reg;
pub const RType = inst.RType;
pub const Instruction = inst.Instruction;

pub const decode = @import("decode.zig").decode;
