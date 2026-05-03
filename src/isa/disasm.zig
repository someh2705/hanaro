const std = @import("std");
const inst = @import("inst.zig");

pub const Error = std.Io.Writer.Error;

pub fn format(writer: *std.Io.Writer, instruction: inst.Instruction) Error!void {
    switch (instruction) {
        .add => |r| try writer.print("add x{}, x{}, x{}", .{ r.rd, r.rs1, r.rs2 }),
        .illegal => |raw| try writer.print(".word 0x{x:0>8}", .{raw}),
    }
}
