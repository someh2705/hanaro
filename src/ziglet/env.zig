const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");

const Env = @This();
const Error = errors.Error;
const Value = value_mod.Value;

parent: ?*Env,
bindings: std.StringHashMap(Value),

pub fn init(allocator: std.mem.Allocator, parent: ?*Env) Env {
    return .{
        .parent = parent,
        .bindings = std.StringHashMap(Value).init(allocator),
    };
}

pub fn define(self: *Env, name: []const u8, new_value: Value) Error!void {
    try self.bindings.put(name, new_value);
}

pub fn set(self: *Env, name: []const u8, new_value: Value) Error!void {
    if (self.bindings.contains(name)) {
        try self.bindings.put(name, new_value);
        return;
    }
    if (self.parent) |parent| return parent.set(name, new_value);
    return error.UndefinedSymbol;
}

pub fn get(self: *Env, name: []const u8) ?Value {
    if (self.bindings.get(name)) |found| return found;
    if (self.parent) |parent| return parent.get(name);
    return null;
}
