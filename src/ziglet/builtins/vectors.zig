const std = @import("std");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const lists = @import("../lists.zig");
const utf8 = @import("../utf8.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");

const expectByte = support.expectByte;
const expectIndex = support.expectIndex;
const listFromSlice = lists.listFromSlice;
const listToSlice = lists.listToSlice;
const optionalRange = support.optionalRange;
const tagPredicate = support.tagPredicate;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("vector?", tagPredicate(.vector));
    try vm.defineBuiltin("vector", builtinVector);
    try vm.defineBuiltin("make-vector", builtinMakeVector);
    try vm.defineBuiltin("vector-length", builtinVectorLength);
    try vm.defineBuiltin("vector-ref", builtinVectorRef);
    try vm.defineBuiltin("vector-set!", builtinVectorSet);
    try vm.defineBuiltin("vector-copy", builtinVectorCopy);
    try vm.defineBuiltin("vector-copy!", builtinVectorCopySet);
    try vm.defineBuiltin("vector-append", builtinVectorAppend);
    try vm.defineBuiltin("vector-fill!", builtinVectorFill);
    try vm.defineBuiltin("vector-map", builtinVectorMap);
    try vm.defineBuiltin("vector-for-each", builtinVectorForEach);
    try vm.defineBuiltin("list->vector", builtinListToVector);
    try vm.defineBuiltin("vector->list", builtinVectorToList);
    try vm.defineBuiltin("string->vector", builtinStringToVector);
    try vm.defineBuiltin("vector->string", builtinVectorToString);
    try vm.defineBuiltin("bytevector?", tagPredicate(.bytevector));
    try vm.defineBuiltin("make-bytevector", builtinMakeBytevector);
    try vm.defineBuiltin("bytevector", builtinBytevector);
    try vm.defineBuiltin("bytevector-length", builtinBytevectorLength);
    try vm.defineBuiltin("bytevector-u8-ref", builtinBytevectorRef);
    try vm.defineBuiltin("bytevector-u8-set!", builtinBytevectorSet);
    try vm.defineBuiltin("bytevector-copy", builtinBytevectorCopy);
    try vm.defineBuiltin("bytevector-copy!", builtinBytevectorCopySet);
    try vm.defineBuiltin("bytevector-append", builtinBytevectorAppend);
    try vm.defineBuiltin("utf8->string", builtinUtf8ToString);
    try vm.defineBuiltin("string->utf8", builtinStringToUtf8);
}

fn builtinVector(vm: *Vm, args: []const Value) Error!Value {
    const values = try vm.allocator.alloc(Value, args.len);
    @memcpy(values, args);
    return value_mod.ownedVector(vm.allocator, values);
}

fn builtinMakeVector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const len = try expectIndex(args[0]);
    const fill = if (args.len == 2) args[1] else .nil;
    const values = try vm.allocator.alloc(Value, len);
    @memset(values, fill);
    return value_mod.ownedVector(vm.allocator, values);
}

fn builtinVectorLength(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .vector) return error.TypeMismatch;
    return .{ .integer = @intCast(args[0].vector.items.len) };
}

fn builtinVectorRef(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .vector) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    if (index >= args[0].vector.items.len) return error.IndexOutOfBounds;
    return args[0].vector.items[index];
}

fn builtinVectorSet(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 3 or args[0] != .vector) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    if (index >= args[0].vector.items.len) return error.IndexOutOfBounds;
    args[0].vector.items[index] = args[2];
    return .nil;
}

fn builtinVectorCopy(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .vector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].vector.items.len, 1);
    const out = try vm.allocator.alloc(Value, range.end - range.start);
    @memcpy(out, args[0].vector.items[range.start..range.end]);
    return value_mod.ownedVector(vm.allocator, out);
}

fn builtinVectorCopySet(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 3 or args[0] != .vector or args[2] != .vector) return error.TypeMismatch;
    if (args.len > 5) return error.ArityMismatch;
    const at = try expectIndex(args[1]);
    const range = try optionalRange(args, args[2].vector.items.len, 3);
    const count = range.end - range.start;
    if (at > args[0].vector.items.len or at + count > args[0].vector.items.len) return error.IndexOutOfBounds;

    const tmp = try vm.allocator.alloc(Value, count);
    @memcpy(tmp, args[2].vector.items[range.start..range.end]);
    @memcpy(args[0].vector.items[at .. at + count], tmp);
    return .nil;
}

fn builtinVectorAppend(vm: *Vm, args: []const Value) Error!Value {
    var len: usize = 0;
    for (args) |arg| {
        if (arg != .vector) return error.TypeMismatch;
        len += arg.vector.items.len;
    }

    const out = try vm.allocator.alloc(Value, len);
    var offset: usize = 0;
    for (args) |arg| {
        @memcpy(out[offset .. offset + arg.vector.items.len], arg.vector.items);
        offset += arg.vector.items.len;
    }
    return value_mod.ownedVector(vm.allocator, out);
}

fn builtinVectorFill(_: *Vm, args: []const Value) Error!Value {
    if (args.len < 2 or args[0] != .vector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].vector.items.len, 2);
    @memset(args[0].vector.items[range.start..range.end], args[1]);
    return .nil;
}

fn builtinVectorMap(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    if (args[1] != .vector) return error.TypeMismatch;
    var len = args[1].vector.items.len;
    for (args[2..]) |arg| {
        if (arg != .vector) return error.TypeMismatch;
        len = @min(len, arg.vector.items.len);
    }

    const out = try vm.allocator.alloc(Value, len);
    for (out, 0..) |*dest, index| {
        const call_args = try vm.allocator.alloc(Value, args.len - 1);
        for (args[1..], call_args) |vector, *call_arg| {
            call_arg.* = vector.vector.items[index];
        }
        dest.* = try vm.apply(args[0], call_args);
    }
    return value_mod.ownedVector(vm.allocator, out);
}

fn builtinVectorForEach(vm: *Vm, args: []const Value) Error!Value {
    _ = try builtinVectorMap(vm, args);
    return .nil;
}

fn builtinListToVector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const items = try listToSlice(vm.allocator, args[0]);
    const values = try vm.allocator.alloc(Value, items.len);
    @memcpy(values, items);
    return value_mod.ownedVector(vm.allocator, values);
}

fn builtinVectorToList(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .vector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].vector.items.len, 1);
    return listFromSlice(vm.allocator, args[0].vector.items[range.start..range.end]);
}

fn builtinStringToVector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .string) return error.TypeMismatch;
    const text = args[0].string.bytes;
    const range = try optionalRange(args, utf8.countCodepoints(text), 1);
    const out = try vm.allocator.alloc(Value, range.end - range.start);
    var byte_index = utf8.byteIndexForCharIndex(text, range.start) orelse return error.IndexOutOfBounds;
    for (out) |*dest| {
        dest.* = .{ .char = utf8.nextCodepoint(text, &byte_index) };
    }
    return value_mod.ownedVector(vm.allocator, out);
}

fn builtinVectorToString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .vector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].vector.items.len, 1);
    var out: std.ArrayList(u8) = .empty;
    for (args[0].vector.items[range.start..range.end]) |item| {
        try utf8.appendCodepoint(vm.allocator, &out, try expectChar(item));
    }
    return value_mod.ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn expectChar(value: Value) Error!u21 {
    if (value != .char) return error.TypeMismatch;
    return value.char;
}

fn builtinMakeBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const len = try expectIndex(args[0]);
    const fill = if (args.len == 2) try expectByte(args[1]) else 0;
    const out = try vm.allocator.alloc(u8, len);
    @memset(out, fill);
    return .{ .bytevector = out };
}

fn builtinBytevector(vm: *Vm, args: []const Value) Error!Value {
    const out = try vm.allocator.alloc(u8, args.len);
    for (args, out) |arg, *dest| {
        dest.* = try expectByte(arg);
    }
    return .{ .bytevector = out };
}

fn builtinBytevectorLength(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .bytevector) return error.TypeMismatch;
    return .{ .integer = @intCast(args[0].bytevector.len) };
}

fn builtinBytevectorRef(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .bytevector) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    if (index >= args[0].bytevector.len) return error.IndexOutOfBounds;
    return .{ .integer = args[0].bytevector[index] };
}

fn builtinBytevectorSet(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 3 or args[0] != .bytevector) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    if (index >= args[0].bytevector.len) return error.IndexOutOfBounds;
    args[0].bytevector[index] = try expectByte(args[2]);
    return .nil;
}

fn builtinBytevectorCopy(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .bytevector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].bytevector.len, 1);
    return .{ .bytevector = try vm.allocator.dupe(u8, args[0].bytevector[range.start..range.end]) };
}

fn builtinBytevectorCopySet(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 3 or args[0] != .bytevector or args[2] != .bytevector) return error.TypeMismatch;
    if (args.len > 5) return error.ArityMismatch;
    const at = try expectIndex(args[1]);
    const range = try optionalRange(args, args[2].bytevector.len, 3);
    const count = range.end - range.start;
    if (at > args[0].bytevector.len or at + count > args[0].bytevector.len) return error.IndexOutOfBounds;

    const tmp = try vm.allocator.dupe(u8, args[2].bytevector[range.start..range.end]);
    @memcpy(args[0].bytevector[at .. at + count], tmp);
    return .nil;
}

fn builtinBytevectorAppend(vm: *Vm, args: []const Value) Error!Value {
    var len: usize = 0;
    for (args) |arg| {
        if (arg != .bytevector) return error.TypeMismatch;
        len += arg.bytevector.len;
    }

    const out = try vm.allocator.alloc(u8, len);
    var offset: usize = 0;
    for (args) |arg| {
        @memcpy(out[offset .. offset + arg.bytevector.len], arg.bytevector);
        offset += arg.bytevector.len;
    }
    return .{ .bytevector = out };
}

fn builtinUtf8ToString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .bytevector) return error.TypeMismatch;
    const range = try optionalRange(args, args[0].bytevector.len, 1);
    return value_mod.copyString(vm.allocator, args[0].bytevector[range.start..range.end]);
}

fn builtinStringToUtf8(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .string) return error.TypeMismatch;
    const text = args[0].string.bytes;
    const range = try optionalRange(args, text.len, 1);
    return .{ .bytevector = try vm.allocator.dupe(u8, text[range.start..range.end]) };
}
