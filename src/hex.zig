const std = @import("std");
const Memory = @import("memory.zig");

pub const Error = Memory.Error || std.fmt.ParseIntError;

pub fn load(memory: *Memory, content: []const u8) Error!void {
    var addr: u32 = 0;
    var lines = std.mem.splitScalar(u8, content, '\n');

    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r\n");
        if (line.len == 0) continue;

        const digits = if (line.len >= 2 and line[0] == '0' and (line[1] == 'x' or line[1] == 'X'))
            line[2..]
        else
            line;

        const instruction = try std.fmt.parseUnsigned(u32, digits, 16);
        try memory.write32(addr, instruction);

        addr += 4;
    }
}
