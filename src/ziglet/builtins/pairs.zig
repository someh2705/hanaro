const std = @import("std");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const lists = @import("../lists.zig");
const base = @import("base.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");
const BuiltinFn = value_mod.BuiltinFn;

const cons = lists.cons;
const listFromSlice = lists.listFromSlice;
const listWithTail = lists.listWithTail;
const listToSlice = lists.listToSlice;
const isList = lists.isList;
const expectIndex = support.expectIndex;
const tagPredicate = support.tagPredicate;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("cons", builtinCons);
    try vm.defineBuiltin("car", builtinCar);
    try vm.defineBuiltin("cdr", builtinCdr);
    try vm.defineBuiltin("set-car!", builtinSetCar);
    try vm.defineBuiltin("set-cdr!", builtinSetCdr);
    try vm.defineBuiltin("caar", accessor("aa"));
    try vm.defineBuiltin("cadr", accessor("ad"));
    try vm.defineBuiltin("cdar", accessor("da"));
    try vm.defineBuiltin("cddr", accessor("dd"));
    try vm.defineBuiltin("caaar", accessor("aaa"));
    try vm.defineBuiltin("caadr", accessor("aad"));
    try vm.defineBuiltin("cadar", accessor("ada"));
    try vm.defineBuiltin("caddr", accessor("add"));
    try vm.defineBuiltin("cdaar", accessor("daa"));
    try vm.defineBuiltin("cdadr", accessor("dad"));
    try vm.defineBuiltin("cddar", accessor("dda"));
    try vm.defineBuiltin("cdddr", accessor("ddd"));
    try vm.defineBuiltin("caaaar", accessor("aaaa"));
    try vm.defineBuiltin("caaadr", accessor("aaad"));
    try vm.defineBuiltin("caadar", accessor("aada"));
    try vm.defineBuiltin("caaddr", accessor("aadd"));
    try vm.defineBuiltin("cadaar", accessor("adaa"));
    try vm.defineBuiltin("cadadr", accessor("adad"));
    try vm.defineBuiltin("caddar", accessor("adda"));
    try vm.defineBuiltin("cadddr", accessor("addd"));
    try vm.defineBuiltin("cdaaar", accessor("daaa"));
    try vm.defineBuiltin("cdaadr", accessor("daad"));
    try vm.defineBuiltin("cdadar", accessor("dada"));
    try vm.defineBuiltin("cdaddr", accessor("dadd"));
    try vm.defineBuiltin("cddaar", accessor("ddaa"));
    try vm.defineBuiltin("cddadr", accessor("ddad"));
    try vm.defineBuiltin("cdddar", accessor("ddda"));
    try vm.defineBuiltin("cddddr", accessor("dddd"));
    try vm.defineBuiltin("pair?", tagPredicate(.pair));
    try vm.defineBuiltin("null?", tagPredicate(.nil));
    try vm.defineBuiltin("list?", builtinListPred);
    try vm.defineBuiltin("list", builtinList);
    try vm.defineBuiltin("make-list", builtinMakeList);
    try vm.defineBuiltin("length", builtinLength);
    try vm.defineBuiltin("append", builtinAppend);
    try vm.defineBuiltin("reverse", builtinReverse);
    try vm.defineBuiltin("list-ref", builtinListRef);
    try vm.defineBuiltin("list-tail", builtinListTail);
    try vm.defineBuiltin("list-set!", builtinListSet);
    try vm.defineBuiltin("list-copy", builtinListCopy);
    try vm.defineBuiltin("memq", builtinMemq);
    try vm.defineBuiltin("memv", builtinMemv);
    try vm.defineBuiltin("member", builtinMember);
    try vm.defineBuiltin("assq", builtinAssq);
    try vm.defineBuiltin("assv", builtinAssv);
    try vm.defineBuiltin("assoc", builtinAssoc);
    try vm.defineBuiltin("map", builtinMap);
    try vm.defineBuiltin("for-each", builtinForEach);
    try vm.defineBuiltin("apply", builtinApply);
}

fn builtinCons(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    return cons(vm.allocator, args[0], args[1]);
}

fn builtinCar(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .pair) return error.TypeMismatch;
    return args[0].pair.car;
}

fn builtinCdr(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .pair) return error.TypeMismatch;
    return args[0].pair.cdr;
}

fn builtinSetCar(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .pair) return error.TypeMismatch;
    args[0].pair.car = args[1];
    return .nil;
}

fn builtinSetCdr(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .pair) return error.TypeMismatch;
    args[0].pair.cdr = args[1];
    return .nil;
}

fn accessor(comptime pattern: []const u8) BuiltinFn {
    return struct {
        fn call(_: *Vm, args: []const Value) Error!Value {
            if (args.len != 1) return error.ArityMismatch;
            var result = args[0];
            var index = pattern.len;
            while (index > 0) {
                index -= 1;
                if (result != .pair) return error.TypeMismatch;
                result = switch (pattern[index]) {
                    'a' => result.pair.car,
                    'd' => result.pair.cdr,
                    else => unreachable,
                };
            }
            return result;
        }
    }.call;
}

fn builtinListPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = isList(args[0]) };
}

fn builtinList(vm: *Vm, args: []const Value) Error!Value {
    return listFromSlice(vm.allocator, args);
}

fn builtinMakeList(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const len = try expectIndex(args[0]);
    const fill = if (args.len == 2) args[1] else .nil;
    const values = try vm.allocator.alloc(Value, len);
    @memset(values, fill);
    return listFromSlice(vm.allocator, values);
}

fn builtinLength(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .integer = @intCast((try listToSlice(vm.allocator, args[0])).len) };
}

fn builtinAppend(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return .nil;
    var values: std.ArrayList(Value) = .empty;
    for (args[0 .. args.len - 1]) |arg| {
        for (try listToSlice(vm.allocator, arg)) |item| {
            try values.append(vm.allocator, item);
        }
    }
    var result = args[args.len - 1];
    var i = values.items.len;
    while (i > 0) {
        i -= 1;
        result = try cons(vm.allocator, values.items[i], result);
    }
    return result;
}

fn builtinReverse(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    var result: Value = .nil;
    for (try listToSlice(vm.allocator, args[0])) |item| {
        result = try cons(vm.allocator, item, result);
    }
    return result;
}

fn builtinListRef(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const items = try listToSlice(vm.allocator, args[0]);
    const index = try expectIndex(args[1]);
    if (index >= items.len) return error.IndexOutOfBounds;
    return items[index];
}

fn builtinListTail(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    var current = args[0];
    var count = try expectIndex(args[1]);
    while (count > 0) : (count -= 1) {
        if (current != .pair) return error.IndexOutOfBounds;
        current = current.pair.cdr;
    }
    return current;
}

fn builtinListSet(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 3) return error.ArityMismatch;
    var current = args[0];
    var index = try expectIndex(args[1]);
    while (index > 0) : (index -= 1) {
        if (current != .pair) return error.IndexOutOfBounds;
        current = current.pair.cdr;
    }
    if (current != .pair) return error.IndexOutOfBounds;
    current.pair.car = args[2];
    return .nil;
}

fn builtinListCopy(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    var values: std.ArrayList(Value) = .empty;
    var current = args[0];
    while (current == .pair) {
        try values.append(vm.allocator, current.pair.car);
        current = current.pair.cdr;
    }
    return listWithTail(vm.allocator, values.items, current);
}

const MatchMode = enum {
    eqv,
    equal,
};

fn matches(mode: MatchMode, lhs: Value, rhs: Value) bool {
    return switch (mode) {
        .eqv => base.eqv(lhs, rhs),
        .equal => Value.equal(lhs, rhs),
    };
}

fn memberImpl(vm: ?*Vm, args: []const Value, mode: MatchMode) Error!Value {
    if (args.len < 2 or args.len > 3) return error.ArityMismatch;
    var current = args[1];
    while (current == .pair) {
        const matched = if (args.len == 3) blk: {
            const machine = vm orelse return error.ArityMismatch;
            break :blk (try machine.apply(args[2], &.{ args[0], current.pair.car })).isTruthy();
        } else matches(mode, args[0], current.pair.car);
        if (matched) return current;
        current = current.pair.cdr;
    }
    if (current != .nil) return error.ExpectedList;
    return .{ .boolean = false };
}

fn assocImpl(vm: ?*Vm, args: []const Value, mode: MatchMode) Error!Value {
    if (args.len < 2 or args.len > 3) return error.ArityMismatch;
    var current = args[1];
    while (current == .pair) {
        const entry = current.pair.car;
        if (entry == .pair) {
            const matched = if (args.len == 3) blk: {
                const machine = vm orelse return error.ArityMismatch;
                break :blk (try machine.apply(args[2], &.{ args[0], entry.pair.car })).isTruthy();
            } else matches(mode, args[0], entry.pair.car);
            if (matched) return entry;
        }
        current = current.pair.cdr;
    }
    if (current != .nil) return error.ExpectedList;
    return .{ .boolean = false };
}

fn builtinMemq(_: *Vm, args: []const Value) Error!Value {
    return memberImpl(null, args, .eqv);
}

fn builtinMemv(_: *Vm, args: []const Value) Error!Value {
    return memberImpl(null, args, .eqv);
}

fn builtinMember(vm: *Vm, args: []const Value) Error!Value {
    return memberImpl(vm, args, .equal);
}

fn builtinAssq(_: *Vm, args: []const Value) Error!Value {
    return assocImpl(null, args, .eqv);
}

fn builtinAssv(_: *Vm, args: []const Value) Error!Value {
    return assocImpl(null, args, .eqv);
}

fn builtinAssoc(vm: *Vm, args: []const Value) Error!Value {
    return assocImpl(vm, args, .equal);
}

fn builtinMap(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    const cursors = try vm.allocator.alloc(Value, args.len - 1);
    @memcpy(cursors, args[1..]);

    var out: std.ArrayList(Value) = .empty;
    while (true) {
        for (cursors) |cursor| {
            if (cursor == .nil) return listFromSlice(vm.allocator, out.items);
            if (cursor != .pair) return error.ExpectedList;
        }

        const call_args = try vm.allocator.alloc(Value, args.len - 1);
        for (cursors, call_args) |cursor, *call_arg| {
            call_arg.* = cursor.pair.car;
        }
        try out.append(vm.allocator, try vm.apply(args[0], call_args));

        for (cursors) |*cursor| {
            cursor.* = cursor.pair.cdr;
        }
    }
}

fn builtinForEach(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    const cursors = try vm.allocator.alloc(Value, args.len - 1);
    @memcpy(cursors, args[1..]);

    while (true) {
        for (cursors) |cursor| {
            if (cursor == .nil) return .nil;
            if (cursor != .pair) return error.ExpectedList;
        }

        const call_args = try vm.allocator.alloc(Value, args.len - 1);
        for (cursors, call_args) |cursor, *call_arg| {
            call_arg.* = cursor.pair.car;
        }
        _ = try vm.apply(args[0], call_args);

        for (cursors) |*cursor| {
            cursor.* = cursor.pair.cdr;
        }
    }
    return .nil;
}

fn builtinApply(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    const tail = try listToSlice(vm.allocator, args[args.len - 1]);
    const call_args = try vm.allocator.alloc(Value, args.len - 2 + tail.len);
    @memcpy(call_args[0 .. args.len - 2], args[1 .. args.len - 1]);
    @memcpy(call_args[args.len - 2 ..], tail);
    return vm.apply(args[0], call_args);
}
