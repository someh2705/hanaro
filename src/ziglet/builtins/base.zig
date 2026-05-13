const std = @import("std");
const bigint_mod = @import("../bigint.zig");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");

const tagPredicate = support.tagPredicate;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("boolean?", tagPredicate(.boolean));
    try vm.defineBuiltin("boolean=?", builtinBooleanEq);
    try vm.defineBuiltin("not", builtinNot);
    try vm.defineBuiltin("procedure?", builtinProcedurePred);
    try vm.defineBuiltin("eq?", builtinEq);
    try vm.defineBuiltin("eqv?", builtinEq);
    try vm.defineBuiltin("equal?", builtinEqual);
}

fn builtinNot(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = !args[0].isTruthy() };
}

fn builtinBooleanEq(_: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    if (args[0] != .boolean) return error.TypeMismatch;
    const first = args[0].boolean;
    for (args[1..]) |arg| {
        if (arg != .boolean) return error.TypeMismatch;
        if (arg.boolean != first) return .{ .boolean = false };
    }
    return .{ .boolean = true };
}

fn builtinProcedurePred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .builtin or args[0] == .lambda or args[0] == .case_lambda or args[0] == .parameter or args[0] == .continuation };
}

fn builtinEq(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    return .{ .boolean = eqv(args[0], args[1]) };
}

fn builtinEqual(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    return .{ .boolean = Value.equal(args[0], args[1]) };
}

pub fn eqv(lhs: Value, rhs: Value) bool {
    return switch (lhs) {
        .nil => rhs == .nil,
        .boolean => |value| rhs == .boolean and rhs.boolean == value,
        .integer => |value| rhs == .integer and rhs.integer == value,
        .big_integer => |value| rhs == .big_integer and bigint_mod.eql(value, rhs.big_integer),
        .rational => |value| rhs == .rational and value.compare(rhs.rational) == .eq,
        .real => |value| rhs == .real and rhs.real == value,
        .complex => |value| rhs == .complex and Value.equal(value.real, rhs.complex.real) and Value.equal(value.imaginary, rhs.complex.imaginary),
        .char => |value| rhs == .char and rhs.char == value,
        .symbol => |value| rhs == .symbol and std.mem.eql(u8, rhs.symbol, value),
        .pair => |pair| rhs == .pair and rhs.pair == pair,
        .vector => |vector| rhs == .vector and rhs.vector == vector,
        .bytevector => |bytes| rhs == .bytevector and rhs.bytevector.ptr == bytes.ptr,
        .values => |items| rhs == .values and rhs.values.ptr == items.ptr,
        .eof_object => rhs == .eof_object,
        .port => |port| rhs == .port and rhs.port == port,
        .string => |text| rhs == .string and rhs.string == text,
        .builtin => |builtin| rhs == .builtin and rhs.builtin.call == builtin.call,
        .lambda => |lambda| rhs == .lambda and rhs.lambda == lambda,
        .case_lambda => |case_lambda| rhs == .case_lambda and rhs.case_lambda == case_lambda,
        .syntax_rules => |syntax_rules| rhs == .syntax_rules and rhs.syntax_rules == syntax_rules,
        .parameter => |parameter| rhs == .parameter and rhs.parameter == parameter,
        .promise => |promise| rhs == .promise and rhs.promise == promise,
        .environment => |environment| rhs == .environment and rhs.environment == environment,
        .continuation => |continuation| rhs == .continuation and rhs.continuation == continuation,
        .error_object => |error_object| rhs == .error_object and rhs.error_object == error_object,
        .record_type => |record_type| rhs == .record_type and rhs.record_type == record_type,
        .record => |record| rhs == .record and rhs.record == record,
    };
}
