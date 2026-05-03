const std = @import("std");
const isa = @import("isa");

pub fn main() !void {
    const raw: isa.Word = 0x006201b3;
    const decoded = isa.decode(raw);

    var buf: [128]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buf);

    try isa.disasm.format(&writer, decoded);

    std.debug.print("{s}\n", .{writer.buffered()});
}
