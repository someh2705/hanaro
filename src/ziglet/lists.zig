const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");

const Error = errors.Error;
const Pair = value_mod.Pair;
const Value = value_mod.Value;

pub fn cons(allocator: std.mem.Allocator, car: Value, cdr: Value) Error!Value {
    const pair = try allocator.create(Pair);
    pair.* = .{ .car = car, .cdr = cdr };
    return .{ .pair = pair };
}

pub fn listFromSlice(allocator: std.mem.Allocator, values: []const Value) Error!Value {
    return listWithTail(allocator, values, .nil);
}

pub fn listWithTail(allocator: std.mem.Allocator, values: []const Value, tail: Value) Error!Value {
    var result = tail;
    var i = values.len;
    while (i > 0) {
        i -= 1;
        result = try cons(allocator, values[i], result);
    }
    return result;
}

pub fn listToSlice(allocator: std.mem.Allocator, value: Value) Error![]const Value {
    var values: std.ArrayList(Value) = .empty;
    var seen = std.AutoHashMap(*Pair, void).init(allocator);
    defer seen.deinit();

    var current = value;
    while (current != .nil) {
        if (current != .pair) return error.ExpectedList;
        if (seen.contains(current.pair)) return error.ExpectedList;
        try seen.put(current.pair, {});
        try values.append(allocator, current.pair.car);
        current = current.pair.cdr;
    }
    return values.toOwnedSlice(allocator);
}

pub fn isList(value: Value) bool {
    var slow = value;
    var fast = value;
    while (true) {
        fast = listStep(fast) orelse return false;
        if (fast == .nil) return true;
        fast = listStep(fast) orelse return false;
        if (fast == .nil) return true;

        slow = listStep(slow) orelse return false;
        if (slow == .pair and fast == .pair and slow.pair == fast.pair) return false;
    }
}

fn listStep(value: Value) ?Value {
    return switch (value) {
        .nil => .nil,
        .pair => |pair| pair.cdr,
        else => null,
    };
}

pub fn expectOneList(value: Value) Error!Value {
    if (value != .pair or value.pair.cdr != .nil) return error.ArityMismatch;
    return value.pair.car;
}
