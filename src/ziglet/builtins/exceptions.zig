const std = @import("std");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const lists = @import("../lists.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");
const ErrorObject = value_mod.ErrorObject;

const listFromSlice = lists.listFromSlice;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("with-exception-handler", builtinWithExceptionHandler);
    try vm.defineBuiltin("raise", builtinRaise);
    try vm.defineBuiltin("raise-continuable", builtinRaiseContinuable);
    try vm.defineBuiltin("error", builtinError);
    try vm.defineBuiltin("error-object?", builtinErrorObjectPred);
    try vm.defineBuiltin("error-object-message", builtinErrorObjectMessage);
    try vm.defineBuiltin("error-object-irritants", builtinErrorObjectIrritants);
    try vm.defineBuiltin("file-error?", builtinFileErrorPred);
    try vm.defineBuiltin("read-error?", builtinReadErrorPred);
}

fn builtinWithExceptionHandler(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const previous = vm.pushExceptionHandler(args[0]);
    defer vm.restoreExceptionHandler(previous);

    return vm.apply(args[1], &.{}) catch |err| switch (err) {
        error.SchemeRaised => {
            const condition = vm.takePendingException() orelse return err;
            const handled = try vm.apply(args[0], &.{condition});
            return vm.raiseException(handled);
        },
        else => err,
    };
}

fn builtinRaise(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return vm.raiseException(args[0]);
}

fn builtinRaiseContinuable(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const handler = vm.currentExceptionHandler() orelse return vm.raiseException(args[0]);
    return vm.apply(handler, &.{args[0]});
}

fn builtinError(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .string) return error.TypeMismatch;
    return vm.raiseException(.{ .error_object = try newErrorObject(vm, args[0].string.bytes, args[1..], false, false) });
}

fn builtinErrorObjectPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .error_object };
}

fn builtinErrorObjectMessage(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .error_object) return error.TypeMismatch;
    return value_mod.copyString(vm.allocator, args[0].error_object.message);
}

fn builtinErrorObjectIrritants(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .error_object) return error.TypeMismatch;
    return listFromSlice(vm.allocator, args[0].error_object.irritants);
}

fn builtinFileErrorPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .error_object and args[0].error_object.file };
}

fn builtinReadErrorPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .error_object and args[0].error_object.read };
}

pub fn newErrorObject(vm: *Vm, message: []const u8, irritants: []const Value, file: bool, read: bool) Error!*ErrorObject {
    const object = try vm.allocator.create(ErrorObject);
    const copied_irritants = try vm.allocator.alloc(Value, irritants.len);
    @memcpy(copied_irritants, irritants);
    object.* = .{
        .message = try vm.allocator.dupe(u8, message),
        .irritants = copied_irritants,
        .file = file,
        .read = read,
    };
    return object;
}
