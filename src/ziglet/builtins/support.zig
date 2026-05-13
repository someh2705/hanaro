const std = @import("std");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");
const BuiltinFn = value_mod.BuiltinFn;

pub fn tagPredicate(comptime tag: std.meta.Tag(Value)) BuiltinFn {
    return struct {
        fn call(_: *Vm, args: []const Value) Error!Value {
            if (args.len != 1) return error.ArityMismatch;
            return .{ .boolean = std.meta.activeTag(args[0]) == tag };
        }
    }.call;
}

pub fn alwaysFalse(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = false };
}

pub fn expectInteger(value: Value) Error!i64 {
    if (value != .integer) return error.TypeMismatch;
    return value.integer;
}

pub fn expectIndex(value: Value) Error!usize {
    const index = try expectInteger(value);
    if (index < 0) return error.IndexOutOfBounds;
    return std.math.cast(usize, index) orelse error.IndexOutOfBounds;
}

pub fn expectCharByte(value: Value) Error!u8 {
    if (value != .char or value.char > std.math.maxInt(u8)) return error.TypeMismatch;
    return @intCast(value.char);
}

pub fn expectByte(value: Value) Error!u8 {
    const byte = try expectInteger(value);
    if (byte < 0 or byte > 255) return error.IndexOutOfBounds;
    return @intCast(byte);
}

pub const Range = struct {
    start: usize,
    end: usize,
};

pub fn optionalRange(args: []const Value, len: usize, first_optional: usize) Error!Range {
    if (args.len > first_optional + 2) return error.ArityMismatch;
    var range = Range{ .start = 0, .end = len };
    if (args.len > first_optional) range.start = try expectIndex(args[first_optional]);
    if (args.len > first_optional + 1) range.end = try expectIndex(args[first_optional + 1]);
    if (range.start > range.end or range.end > len) return error.IndexOutOfBounds;
    return range;
}

pub fn makeValues(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 1) return args[0];
    const out = try vm.allocator.alloc(Value, args.len);
    @memcpy(out, args);
    return .{ .values = out };
}
