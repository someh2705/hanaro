const std = @import("std");

const isa = @import("isa");

pub fn main() !void {
    try write(0x006201b3);
    try write(0xffc502e7);
    try write(0xffc50283);
    try write(0xfe322e23);
    try write(0x01060193);
    try write(0xfe418ee3);
    try write(0x00000073);
    try write(0x0ff0000f);
    try write(0x123452b7);
    try write(0xffdff2ef);
    try write(0x12345297);
}

fn write(raw: isa.Word) !void {
    const decoded = isa.decode(raw);

    var buf: [128]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buf);

    try isa.disasm.format(&writer, decoded);

    std.debug.print("{s}\n", .{writer.buffered()});
}
