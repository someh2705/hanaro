const std = @import("std");
const errors = @import("../errors.zig");
const value_mod = @import("../value.zig");
const lists = @import("../lists.zig");
const exceptions = @import("exceptions.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");

const cons = lists.cons;
const listFromSlice = lists.listFromSlice;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("get-environment-variable", builtinGetEnvironmentVariable);
    try vm.defineBuiltin("get-environment-variables", builtinGetEnvironmentVariables);
    try vm.defineBuiltin("command-line", builtinCommandLine);
    try vm.defineBuiltin("features", builtinFeatures);
    try vm.defineBuiltin("file-exists?", builtinFileExists);
    try vm.defineBuiltin("delete-file", builtinDeleteFile);
    try vm.defineBuiltin("current-second", builtinCurrentSecond);
    try vm.defineBuiltin("current-jiffy", builtinCurrentJiffy);
    try vm.defineBuiltin("jiffies-per-second", builtinJiffiesPerSecond);
}

fn builtinGetEnvironmentVariable(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const map = vm.environ_map orelse return .{ .boolean = false };
    const value = map.get(args[0].string.bytes) orelse return .{ .boolean = false };
    return value_mod.copyString(vm.allocator, value);
}

fn builtinGetEnvironmentVariables(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    const map = vm.environ_map orelse return .nil;
    var out: std.ArrayList(Value) = .empty;
    var it = map.iterator();
    while (it.next()) |entry| {
        const name = try value_mod.copyString(vm.allocator, entry.key_ptr.*);
        const value = try value_mod.copyString(vm.allocator, entry.value_ptr.*);
        try out.append(vm.allocator, try cons(vm.allocator, name, value));
    }
    return listFromSlice(vm.allocator, out.items);
}

fn builtinCommandLine(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    const fallback: []const []const u8 = &.{"ziglet"};
    const raw_args = if (vm.command_line.len == 0) fallback else vm.command_line;
    const values = try vm.allocator.alloc(Value, raw_args.len);
    for (raw_args, values) |arg, *dest| {
        dest.* = try value_mod.copyString(vm.allocator, arg);
    }
    return listFromSlice(vm.allocator, values);
}

fn builtinFeatures(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return listFromSlice(vm.allocator, &.{
        .{ .symbol = "r7rs" },
        .{ .symbol = "ziglet" },
    });
}

fn builtinFileExists(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const io = vm.system_io orelse return .{ .boolean = false };
    std.Io.Dir.cwd().access(io, args[0].string.bytes, .{}) catch return .{ .boolean = false };
    return .{ .boolean = true };
}

fn builtinDeleteFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const io = vm.system_io orelse return raiseFileError(vm, "cannot delete file", &.{args[0]});
    std.Io.Dir.cwd().deleteFile(io, args[0].string.bytes) catch {
        return raiseFileError(vm, "cannot delete file", &.{args[0]});
    };
    return .nil;
}

fn builtinCurrentSecond(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    const io = vm.system_io orelse return .{ .real = 0.0 };
    const ns = std.Io.Timestamp.now(io, .real).toNanoseconds();
    return .{ .real = @as(f64, @floatFromInt(ns)) / @as(f64, @floatFromInt(std.time.ns_per_s)) };
}

fn builtinCurrentJiffy(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    const io = vm.system_io orelse return .{ .integer = 0 };
    const ns = std.Io.Timestamp.now(io, .awake).toNanoseconds();
    return .{ .integer = @intCast(@divTrunc(ns, std.time.ns_per_ms)) };
}

fn builtinJiffiesPerSecond(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return .{ .integer = 1000 };
}

fn raiseFileError(vm: *Vm, message: []const u8, irritants: []const Value) Error!Value {
    return vm.raiseException(.{ .error_object = try exceptions.newErrorObject(vm, message, irritants, true, false) });
}
