const std = @import("std");

pub fn alloc(allocator: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]u8 {
    if (std.math.isNan(value)) return allocator.dupe(u8, "+nan.0");
    if (std.math.isPositiveInf(value)) return allocator.dupe(u8, "+inf.0");
    if (std.math.isNegativeInf(value)) return allocator.dupe(u8, "-inf.0");

    const magnitude = @abs(value);
    if (magnitude != 0.0 and (magnitude >= 1.0e20 or magnitude < 1.0e-3)) {
        var buffer: [std.fmt.float.bufferSize(.scientific, f64)]u8 = undefined;
        const rendered = std.fmt.float.render(&buffer, value, .{ .mode = .scientific }) catch unreachable;
        return normalizeScientific(allocator, rendered);
    }

    const text = try std.fmt.allocPrint(allocator, "{d}", .{value});
    if (std.mem.indexOfAny(u8, text, ".eE") != null) return text;
    defer allocator.free(text);
    return std.fmt.allocPrint(allocator, "{s}.0", .{text});
}

fn normalizeScientific(allocator: std.mem.Allocator, rendered: []const u8) std.mem.Allocator.Error![]u8 {
    const exponent_index = std.mem.indexOfScalar(u8, rendered, 'e') orelse return copyMantissa(allocator, rendered);
    const mantissa = rendered[0..exponent_index];
    const exponent = rendered[exponent_index + 1 ..];
    if (std.mem.eql(u8, exponent, "0")) return copyMantissa(allocator, mantissa);

    var out: std.ArrayList(u8) = .empty;
    try appendMantissa(allocator, &out, mantissa);
    try out.append(allocator, 'e');
    if (exponent.len == 0 or (exponent[0] != '-' and exponent[0] != '+')) {
        try out.append(allocator, '+');
    }
    try out.appendSlice(allocator, exponent);
    return out.toOwnedSlice(allocator);
}

fn copyMantissa(allocator: std.mem.Allocator, mantissa: []const u8) std.mem.Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try appendMantissa(allocator, &out, mantissa);
    return out.toOwnedSlice(allocator);
}

fn appendMantissa(allocator: std.mem.Allocator, out: *std.ArrayList(u8), mantissa: []const u8) std.mem.Allocator.Error!void {
    try out.appendSlice(allocator, mantissa);
    if (std.mem.indexOfScalar(u8, mantissa, '.') == null) {
        try out.appendSlice(allocator, ".0");
    }
}
