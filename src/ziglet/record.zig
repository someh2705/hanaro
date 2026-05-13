const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");

const Env = @import("env.zig");
const Error = errors.Error;
const Value = value_mod.Value;
const Vm = @import("vm.zig");

pub const make_name = "__ziglet-record-make";
pub const predicate_name = "__ziglet-record?";
pub const ref_name = "__ziglet-record-ref";
pub const set_name = "__ziglet-record-set!";

pub fn newType(allocator: std.mem.Allocator, name: []const u8, field_names: []const []const u8) Error!*value_mod.RecordType {
    const record_type = try allocator.create(value_mod.RecordType);
    record_type.* = .{
        .name = name,
        .fields = field_names,
    };
    return record_type;
}

pub fn installHelpers(env: *Env) Error!void {
    try env.define(make_name, .{ .builtin = .{ .name = make_name, .call = builtinRecordMake } });
    try env.define(predicate_name, .{ .builtin = .{ .name = predicate_name, .call = builtinRecordPredicate } });
    try env.define(ref_name, .{ .builtin = .{ .name = ref_name, .call = builtinRecordRef } });
    try env.define(set_name, .{ .builtin = .{ .name = set_name, .call = builtinRecordSet } });
}

fn builtinRecordMake(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .record_type) return error.TypeMismatch;
    const record_type = args[0].record_type;
    if (args.len - 1 != record_type.fields.len) return error.ArityMismatch;

    const fields = try vm.allocator.alloc(Value, record_type.fields.len);
    @memcpy(fields, args[1..]);

    const instance = try vm.allocator.create(value_mod.RecordInstance);
    instance.* = .{
        .record_type = record_type,
        .fields = fields,
    };
    return .{ .record = instance };
}

fn builtinRecordPredicate(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .record_type) return error.TypeMismatch;
    return .{ .boolean = args[1] == .record and args[1].record.record_type == args[0].record_type };
}

fn builtinRecordRef(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 3 or args[0] != .record_type or args[1] != .record or args[2] != .integer) return error.TypeMismatch;
    const instance = args[1].record;
    if (instance.record_type != args[0].record_type) return error.TypeMismatch;
    const index = recordIndex(args[2].integer, instance.fields.len) catch return error.IndexOutOfBounds;
    return instance.fields[index];
}

fn builtinRecordSet(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 4 or args[0] != .record_type or args[1] != .record or args[2] != .integer) return error.TypeMismatch;
    const instance = args[1].record;
    if (instance.record_type != args[0].record_type) return error.TypeMismatch;
    const index = recordIndex(args[2].integer, instance.fields.len) catch return error.IndexOutOfBounds;
    instance.fields[index] = args[3];
    return .nil;
}

fn recordIndex(raw: i64, len: usize) !usize {
    if (raw < 0) return error.IndexOutOfBounds;
    const index = std.math.cast(usize, raw) orelse return error.IndexOutOfBounds;
    if (index >= len) return error.IndexOutOfBounds;
    return index;
}
