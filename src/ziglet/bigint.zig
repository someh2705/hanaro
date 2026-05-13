const std = @import("std");
const value_mod = @import("value.zig");

pub const Managed = std.math.big.int.Managed;
const Value = value_mod.Value;

pub fn parse(allocator: std.mem.Allocator, text: []const u8, base: u8) !Value {
    var integer = try Managed.init(allocator);
    try integer.setString(base, text);
    return valueFromManaged(allocator, integer);
}

pub fn init(allocator: std.mem.Allocator, value: anytype) !Value {
    const integer = try Managed.initSet(allocator, value);
    return valueFromManaged(allocator, integer);
}

pub fn valueFromManaged(allocator: std.mem.Allocator, integer: Managed) !Value {
    if (integer.toInt(i64)) |small| {
        return .{ .integer = small };
    } else |_| {
        const out = try allocator.create(Managed);
        out.* = integer;
        return .{ .big_integer = out };
    }
}

pub fn toManaged(allocator: std.mem.Allocator, value: Value) !Managed {
    return switch (value) {
        .integer => |integer| Managed.initSet(allocator, integer),
        .big_integer => |integer| blk: {
            var out = try Managed.init(allocator);
            try out.copy(integer.toConst());
            break :blk out;
        },
        else => error.TypeMismatch,
    };
}

pub fn toReal(value: Value) ?f64 {
    return switch (value) {
        .integer => |integer| @floatFromInt(integer),
        .big_integer => |integer| integer.toFloat(f64, .nearest_even)[0],
        else => null,
    };
}

pub fn add(allocator: std.mem.Allocator, lhs: Value, rhs: Value) !Value {
    var a = try toManaged(allocator, lhs);
    var b = try toManaged(allocator, rhs);
    var result = try Managed.init(allocator);
    try result.add(&a, &b);
    return valueFromManaged(allocator, result);
}

pub fn sub(allocator: std.mem.Allocator, lhs: Value, rhs: Value) !Value {
    var a = try toManaged(allocator, lhs);
    var b = try toManaged(allocator, rhs);
    var result = try Managed.init(allocator);
    try result.sub(&a, &b);
    return valueFromManaged(allocator, result);
}

pub fn mul(allocator: std.mem.Allocator, lhs: Value, rhs: Value) !Value {
    var a = try toManaged(allocator, lhs);
    var b = try toManaged(allocator, rhs);
    var result = try Managed.init(allocator);
    try result.mul(&a, &b);
    return valueFromManaged(allocator, result);
}

pub fn negate(allocator: std.mem.Allocator, value: Value) !Value {
    var result = try toManaged(allocator, value);
    result.negate();
    return valueFromManaged(allocator, result);
}

pub fn pow(allocator: std.mem.Allocator, base: Value, exponent: u32) !Value {
    var a = try toManaged(allocator, base);
    var result = try Managed.init(allocator);
    try result.pow(&a, exponent);
    return valueFromManaged(allocator, result);
}

pub fn sqrt(allocator: std.mem.Allocator, value: Value) !Value {
    var a = try toManaged(allocator, value);
    var result = try Managed.init(allocator);
    try result.sqrt(&a);
    return valueFromManaged(allocator, result);
}

pub fn order(allocator: std.mem.Allocator, lhs: Value, rhs: Value) !std.math.Order {
    var a = try toManaged(allocator, lhs);
    defer a.deinit();
    var b = try toManaged(allocator, rhs);
    defer b.deinit();
    return a.order(b);
}

pub fn eql(lhs: *const Managed, rhs: *const Managed) bool {
    return Managed.eql(lhs.*, rhs.*);
}
