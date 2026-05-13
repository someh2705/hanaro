const std = @import("std");
const complex_mod = @import("complex.zig");
const realfmt = @import("realfmt.zig");
const value_mod = @import("value.zig");

const Value = value_mod.Value;

pub fn alloc(allocator: std.mem.Allocator, value: Value) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try appendValue(allocator, &out, value);
    return out.toOwnedSlice(allocator);
}

fn appendValue(allocator: std.mem.Allocator, out: *std.ArrayList(u8), value: Value) std.mem.Allocator.Error!void {
    switch (value) {
        .nil => try out.appendSlice(allocator, "()"),
        .boolean => |boolean| try out.appendSlice(allocator, if (boolean) "#t" else "#f"),
        .integer => |integer| {
            var buffer: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "{}", .{integer}) catch unreachable;
            try out.appendSlice(allocator, text);
        },
        .big_integer => |integer| {
            const text = integer.toString(allocator, 10, .lower) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => unreachable,
            };
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
        .rational => |rational| {
            var buffer: [64]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "{}/{}", .{ rational.numerator, rational.denominator }) catch unreachable;
            try out.appendSlice(allocator, text);
        },
        .real => |real| {
            const text = try realfmt.alloc(allocator, real);
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
        .complex => |complex| {
            try appendNumber(allocator, out, complex.real);
            const imaginary = complex.imaginary;
            if (numericSign(imaginary) == .negative) {
                try out.append(allocator, '-');
                try appendNumberWithoutLeadingPlus(allocator, out, negateNumber(imaginary));
            } else {
                try out.append(allocator, '+');
                try appendNumberWithoutLeadingPlus(allocator, out, imaginary);
            }
            try out.append(allocator, 'i');
        },
        .char => |char| {
            try out.appendSlice(allocator, "#\\");
            switch (char) {
                ' ' => try out.appendSlice(allocator, "space"),
                '\n' => try out.appendSlice(allocator, "newline"),
                else => {
                    if (char <= std.math.maxInt(u8) and std.ascii.isPrint(@intCast(char))) {
                        try out.append(allocator, @intCast(char));
                    } else {
                        try out.append(allocator, 'x');
                        var buffer: [8]u8 = undefined;
                        const text = std.fmt.bufPrint(&buffer, "{x}", .{char}) catch unreachable;
                        try out.appendSlice(allocator, text);
                    }
                },
            }
        },
        .string => |string| {
            try out.append(allocator, '"');
            for (string.bytes) |ch| switch (ch) {
                '\n' => try out.appendSlice(allocator, "\\n"),
                '\r' => try out.appendSlice(allocator, "\\r"),
                '\t' => try out.appendSlice(allocator, "\\t"),
                '"' => try out.appendSlice(allocator, "\\\""),
                '\\' => try out.appendSlice(allocator, "\\\\"),
                else => try out.append(allocator, ch),
            };
            try out.append(allocator, '"');
        },
        .symbol => |symbol| try appendSymbol(allocator, out, symbol),
        .pair => try appendPair(allocator, out, value),
        .vector => |vector| {
            try out.appendSlice(allocator, "#(");
            for (vector.items, 0..) |item, index| {
                if (index != 0) try out.append(allocator, ' ');
                try appendValue(allocator, out, item);
            }
            try out.append(allocator, ')');
        },
        .bytevector => |bytes| {
            try out.appendSlice(allocator, "#u8(");
            for (bytes, 0..) |byte, index| {
                if (index != 0) try out.append(allocator, ' ');
                var buffer: [3]u8 = undefined;
                const text = std.fmt.bufPrint(&buffer, "{}", .{byte}) catch unreachable;
                try out.appendSlice(allocator, text);
            }
            try out.append(allocator, ')');
        },
        .values => |items| {
            try out.appendSlice(allocator, "#<values");
            for (items) |item| {
                try out.append(allocator, ' ');
                try appendValue(allocator, out, item);
            }
            try out.append(allocator, '>');
        },
        .eof_object => try out.appendSlice(allocator, "#<eof>"),
        .port => try out.appendSlice(allocator, "#<port>"),
        .builtin => |builtin| {
            try out.appendSlice(allocator, "#<builtin ");
            try out.appendSlice(allocator, builtin.name);
            try out.append(allocator, '>');
        },
        .lambda, .case_lambda, .parameter, .continuation => try out.appendSlice(allocator, "#<procedure>"),
        .syntax_rules => try out.appendSlice(allocator, "#<syntax-rules>"),
        .promise => try out.appendSlice(allocator, "#<promise>"),
        .environment => try out.appendSlice(allocator, "#<environment>"),
        .error_object => try out.appendSlice(allocator, "#<error>"),
        .record_type => |record_type| {
            const text = try std.fmt.allocPrint(allocator, "#<record-type {s}>", .{record_type.name});
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
        .record => |record| {
            const text = try std.fmt.allocPrint(allocator, "#<record {s}>", .{record.record_type.name});
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
    }
}

const Sign = enum { negative, non_negative };

fn numericSign(value: Value) Sign {
    const real = complex_mod.toReal(value) orelse 0;
    return if (std.math.signbit(real)) .negative else .non_negative;
}

fn negateNumber(value: Value) Value {
    return switch (value) {
        .integer => |integer| .{ .integer = -%integer },
        .rational => |rational| .{ .rational = rational.negate() catch unreachable },
        .real => |real| .{ .real = -real },
        else => unreachable,
    };
}

fn appendNumber(allocator: std.mem.Allocator, out: *std.ArrayList(u8), value: Value) std.mem.Allocator.Error!void {
    switch (value) {
        .integer => |integer| {
            var buffer: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "{}", .{integer}) catch unreachable;
            try out.appendSlice(allocator, text);
        },
        .big_integer => |integer| {
            const text = integer.toString(allocator, 10, .lower) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => unreachable,
            };
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
        .rational => |rational| {
            var buffer: [64]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "{}/{}", .{ rational.numerator, rational.denominator }) catch unreachable;
            try out.appendSlice(allocator, text);
        },
        .real => |real| {
            const text = try realfmt.alloc(allocator, real);
            defer allocator.free(text);
            try out.appendSlice(allocator, text);
        },
        else => unreachable,
    }
}

fn appendNumberWithoutLeadingPlus(allocator: std.mem.Allocator, out: *std.ArrayList(u8), value: Value) std.mem.Allocator.Error!void {
    var tmp: std.ArrayList(u8) = .empty;
    try appendNumber(allocator, &tmp, value);
    const text = try tmp.toOwnedSlice(allocator);
    defer allocator.free(text);
    if (text.len > 0 and text[0] == '+') {
        try out.appendSlice(allocator, text[1..]);
    } else {
        try out.appendSlice(allocator, text);
    }
}

fn appendSymbol(allocator: std.mem.Allocator, out: *std.ArrayList(u8), symbol: []const u8) std.mem.Allocator.Error!void {
    if (isPlainSymbol(symbol)) {
        try out.appendSlice(allocator, symbol);
        return;
    }

    try out.append(allocator, '|');
    for (symbol) |ch| {
        if (ch == '\\' or ch == '|') try out.append(allocator, '\\');
        try out.append(allocator, ch);
    }
    try out.append(allocator, '|');
}

fn isPlainSymbol(symbol: []const u8) bool {
    if (symbol.len == 0) return false;
    if (!isSymbolInitial(symbol[0])) return false;
    for (symbol[1..]) |ch| {
        if (!isSymbolSubsequent(ch)) return false;
    }
    return true;
}

fn isSymbolInitial(ch: u8) bool {
    return std.ascii.isAlphabetic(ch) or std.mem.indexOfScalar(u8, "!$%&*/:<=>?^_~", ch) != null;
}

fn isSymbolSubsequent(ch: u8) bool {
    return isSymbolInitial(ch) or std.ascii.isDigit(ch) or std.mem.indexOfScalar(u8, ".+-@", ch) != null;
}

fn appendPair(allocator: std.mem.Allocator, out: *std.ArrayList(u8), value: Value) std.mem.Allocator.Error!void {
    try out.append(allocator, '(');
    var current = value;
    var first = true;
    while (current == .pair) {
        if (!first) try out.append(allocator, ' ');
        try appendValue(allocator, out, current.pair.car);
        current = current.pair.cdr;
        first = false;
    }
    if (current != .nil) {
        try out.appendSlice(allocator, " . ");
        try appendValue(allocator, out, current);
    }
    try out.append(allocator, ')');
}
