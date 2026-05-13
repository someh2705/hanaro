const std = @import("std");
const bigint_mod = @import("bigint.zig");
const value_mod = @import("value.zig");

const Complex = value_mod.Complex;
const Value = value_mod.Value;

pub fn make(allocator: std.mem.Allocator, real: Value, imaginary: Value) std.mem.Allocator.Error!Value {
    if (isExactZero(imaginary)) return real;
    const complex = try allocator.create(Complex);
    complex.* = .{ .real = real, .imaginary = imaginary };
    return .{ .complex = complex };
}

pub fn isExact(value: Value) bool {
    return switch (value) {
        .integer, .big_integer, .rational => true,
        .complex => |complex| isExact(complex.real) and isExact(complex.imaginary),
        else => false,
    };
}

pub fn hasInexactPart(value: Value) bool {
    return switch (value) {
        .real => true,
        .complex => |complex| hasInexactPart(complex.real) or hasInexactPart(complex.imaginary),
        else => false,
    };
}

pub fn isExactZero(value: Value) bool {
    return switch (value) {
        .integer => |integer| integer == 0,
        .big_integer => |integer| integer.eqlZero(),
        .rational => |rational| rational.numerator == 0,
        else => false,
    };
}

pub fn isZero(value: Value) bool {
    return switch (value) {
        .integer => |integer| integer == 0,
        .big_integer => |integer| integer.eqlZero(),
        .rational => |rational| rational.numerator == 0,
        .real => |real| real == 0,
        .complex => |complex| isZero(complex.real) and isZero(complex.imaginary),
        else => false,
    };
}

pub fn isReal(value: Value) bool {
    return switch (value) {
        .integer, .big_integer, .rational, .real => true,
        .complex => |complex| isExactZero(complex.imaginary),
        else => false,
    };
}

pub fn realPart(value: Value) ?Value {
    return switch (value) {
        .integer, .big_integer, .rational, .real => value,
        .complex => |complex| complex.real,
        else => null,
    };
}

pub fn imaginaryPart(value: Value) ?Value {
    return switch (value) {
        .integer, .big_integer, .rational, .real => .{ .integer = 0 },
        .complex => |complex| complex.imaginary,
        else => null,
    };
}

pub const Rectangular = struct {
    real: f64,
    imaginary: f64,
};

pub fn toRectangular(value: Value) ?Rectangular {
    return switch (value) {
        .integer => |integer| .{ .real = @floatFromInt(integer), .imaginary = 0 },
        .big_integer => |integer| .{ .real = bigint_mod.toReal(.{ .big_integer = integer }).?, .imaginary = 0 },
        .rational => |rational| .{ .real = rational.toReal(), .imaginary = 0 },
        .real => |real| .{ .real = real, .imaginary = 0 },
        .complex => |complex| .{
            .real = toReal(complex.real) orelse return null,
            .imaginary = toReal(complex.imaginary) orelse return null,
        },
        else => null,
    };
}

pub fn toReal(value: Value) ?f64 {
    return switch (value) {
        .integer => |integer| @floatFromInt(integer),
        .big_integer => |integer| bigint_mod.toReal(.{ .big_integer = integer }).?,
        .rational => |rational| rational.toReal(),
        .real => |real| real,
        else => null,
    };
}
