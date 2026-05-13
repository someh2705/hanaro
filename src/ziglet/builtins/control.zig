const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");
const Promise = value_mod.Promise;
const Parameter = value_mod.Parameter;

const tagPredicate = support.tagPredicate;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("call-with-current-continuation", builtinCallWithCurrentContinuation);
    try vm.defineBuiltin("call/cc", builtinCallWithCurrentContinuation);
    try vm.defineBuiltin("dynamic-wind", builtinDynamicWind);
    try vm.defineBuiltin("values", builtinValues);
    try vm.defineBuiltin("call-with-values", builtinCallWithValues);
    try vm.defineBuiltin("force", builtinForce);
    try vm.defineBuiltin("make-promise", builtinMakePromise);
    try vm.defineBuiltin("promise?", tagPredicate(.promise));
    try vm.defineBuiltin("make-parameter", builtinMakeParameter);
}

fn builtinCallWithCurrentContinuation(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (vm.takeReplayCallccValue()) |value| return value;
    const continuation = try vm.newContinuation();
    try vm.pushActiveContinuation(continuation.id);
    defer vm.popActiveContinuation(continuation.id);
    return vm.apply(args[0], &.{.{ .continuation = continuation }}) catch |err| switch (err) {
        error.ContinuationJump => vm.takeContinuationJump(continuation) orelse err,
        else => err,
    };
}

fn builtinDynamicWind(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 3) return error.ArityMismatch;
    return vm.runDynamicWind(args[0], args[1], args[2], null, &.{});
}

fn builtinValues(vm: *Vm, args: []const Value) Error!Value {
    return support.makeValues(vm, args);
}

fn builtinCallWithValues(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const produced = try vm.apply(args[0], &.{});
    return vm.apply(args[1], try vm.unpackValues(produced));
}

fn builtinForce(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] != .promise) return args[0];
    return vm.force(args[0].promise);
}

fn builtinMakePromise(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .promise) return args[0];
    const promise = try vm.allocator.create(Promise);
    promise.* = .{
        .forced = true,
        .value = args[0],
        .expr = null,
        .env = null,
    };
    return .{ .promise = promise };
}

fn builtinMakeParameter(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const parameter = try vm.allocator.create(Parameter);
    parameter.* = .{
        .value = args[0],
        .converter = if (args.len == 2) args[1] else null,
    };
    parameter.value = try vm.convertParameter(parameter, args[0]);
    return .{ .parameter = parameter };
}
