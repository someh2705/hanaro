const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");
const Env = @import("../env.zig");

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("eval", builtinEval);
    try vm.defineBuiltin("environment", builtinEnvironment);
    try vm.defineBuiltin("null-environment", builtinNullEnvironment);
    try vm.defineBuiltin("scheme-report-environment", builtinSchemeReportEnvironment);
    try vm.defineBuiltin("interaction-environment", builtinInteractionEnvironment);
    try vm.defineBuiltin("load", builtinLoad);
}

fn builtinEval(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[1] != .environment) return error.TypeMismatch;
    return vm.eval(args[1].environment, args[0]);
}

fn builtinLoad(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2 or args[0] != .string) return error.TypeMismatch;
    const env = if (args.len == 2) blk: {
        if (args[1] != .environment) return error.TypeMismatch;
        break :blk args[1].environment;
    } else vm.global;
    return vm.loadFile(args[0].string.bytes, env);
}

fn builtinEnvironment(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return error.ArityMismatch;
    return .{ .environment = try vm.environmentFromImports(args) };
}

fn builtinInteractionEnvironment(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return .{ .environment = vm.global };
}

fn builtinSchemeReportEnvironment(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .integer) return error.TypeMismatch;
    return .{ .environment = vm.global };
}

fn builtinNullEnvironment(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .integer) return error.TypeMismatch;
    const env = try vm.allocator.create(Env);
    env.* = Env.init(vm.allocator, null);
    return .{ .environment = env };
}
