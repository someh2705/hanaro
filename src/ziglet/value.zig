const std = @import("std");
const errors = @import("errors.zig");
const bigint_mod = @import("bigint.zig");
const port = @import("port.zig");
const rational_mod = @import("rational.zig");

const Env = @import("env.zig");
const Vm = @import("vm.zig");

pub const Error = errors.Error;
pub const PortKind = port.PortKind;
pub const Port = port.Port;
pub const Rational = rational_mod.Rational;
pub const BigInteger = bigint_mod.Managed;

pub const Pair = struct {
    car: Value,
    cdr: Value,
};

pub const String = struct {
    bytes: []u8,
};

pub const Complex = struct {
    real: Value,
    imaginary: Value,
};

pub const Vector = struct {
    items: []Value,
};

pub const BuiltinFn = *const fn (*Vm, []const Value) Error!Value;

pub const Builtin = struct {
    name: []const u8,
    call: BuiltinFn,
};

pub const Lambda = struct {
    params: []const []const u8,
    rest: ?[]const u8,
    body: []const Value,
    env: *Env,
};

pub const Promise = struct {
    forced: bool,
    value: Value,
    expr: ?Value,
    env: ?*Env,
};

pub const CaseLambda = struct {
    clauses: []const *Lambda,
};

pub const SyntaxRule = struct {
    pattern: Value,
    template: Value,
};

pub const SyntaxRules = struct {
    ellipsis: []const u8,
    literals: []const []const u8,
    clauses: []const SyntaxRule,
    env: *Env,
};

pub const Parameter = struct {
    value: Value,
    converter: ?Value,
};

pub const WindFrame = struct {
    before: Value,
    body: Value,
    after: Value,
    post_env: ?*Env,
    post_body: []const Value,
    parent: ?*WindFrame,
};

pub const Continuation = struct {
    id: usize,
    wind_frame: ?*WindFrame,
};

pub const ErrorObject = struct {
    message: []u8,
    irritants: []const Value,
    file: bool = false,
    read: bool = false,
};

pub const RecordType = struct {
    name: []const u8,
    fields: []const []const u8,
};

pub const RecordInstance = struct {
    record_type: *RecordType,
    fields: []Value,
};

pub const Value = union(enum) {
    nil,
    boolean: bool,
    integer: i64,
    big_integer: *BigInteger,
    rational: Rational,
    real: f64,
    complex: *Complex,
    char: u21,
    string: *String,
    symbol: []const u8,
    pair: *Pair,
    vector: *Vector,
    bytevector: []u8,
    values: []const Value,
    eof_object,
    port: *Port,
    builtin: Builtin,
    lambda: *Lambda,
    case_lambda: *CaseLambda,
    syntax_rules: *SyntaxRules,
    parameter: *Parameter,
    promise: *Promise,
    environment: *Env,
    continuation: *Continuation,
    error_object: *ErrorObject,
    record_type: *RecordType,
    record: *RecordInstance,

    pub fn isTruthy(self: Value) bool {
        return self != .boolean or self.boolean;
    }

    pub fn equal(lhs: Value, rhs: Value) bool {
        return switch (lhs) {
            .nil => rhs == .nil,
            .boolean => |value| rhs == .boolean and rhs.boolean == value,
            .integer => |value| rhs == .integer and rhs.integer == value,
            .big_integer => |value| rhs == .big_integer and bigint_mod.eql(value, rhs.big_integer),
            .rational => |value| rhs == .rational and value.compare(rhs.rational) == .eq,
            .real => |value| rhs == .real and rhs.real == value,
            .complex => |value| rhs == .complex and Value.equal(value.real, rhs.complex.real) and Value.equal(value.imaginary, rhs.complex.imaginary),
            .char => |value| rhs == .char and rhs.char == value,
            .string => |value| rhs == .string and std.mem.eql(u8, rhs.string.bytes, value.bytes),
            .symbol => |value| rhs == .symbol and std.mem.eql(u8, rhs.symbol, value),
            .pair => |pair| rhs == .pair and Value.equal(pair.car, rhs.pair.car) and Value.equal(pair.cdr, rhs.pair.cdr),
            .vector => |vector| blk: {
                if (rhs != .vector or rhs.vector.items.len != vector.items.len) break :blk false;
                for (vector.items, rhs.vector.items) |left, right| {
                    if (!Value.equal(left, right)) break :blk false;
                }
                break :blk true;
            },
            .bytevector => |bytes| rhs == .bytevector and std.mem.eql(u8, rhs.bytevector, bytes),
            .values => |items| blk: {
                if (rhs != .values or rhs.values.len != items.len) break :blk false;
                for (items, rhs.values) |left, right| {
                    if (!Value.equal(left, right)) break :blk false;
                }
                break :blk true;
            },
            .builtin => |builtin| rhs == .builtin and builtin.call == rhs.builtin.call,
            .syntax_rules => |value| rhs == .syntax_rules and rhs.syntax_rules == value,
            .eof_object => rhs == .eof_object,
            .port => |value| rhs == .port and rhs.port == value,
            .lambda => |value| rhs == .lambda and rhs.lambda == value,
            .case_lambda => |value| rhs == .case_lambda and rhs.case_lambda == value,
            .parameter => |value| rhs == .parameter and rhs.parameter == value,
            .promise => |value| rhs == .promise and rhs.promise == value,
            .environment => |value| rhs == .environment and rhs.environment == value,
            .continuation => |value| rhs == .continuation and rhs.continuation == value,
            .error_object => |value| rhs == .error_object and rhs.error_object == value,
            .record_type => |value| rhs == .record_type and rhs.record_type == value,
            .record => |value| rhs == .record and rhs.record == value,
        };
    }
};

pub fn ownedString(allocator: std.mem.Allocator, bytes: []u8) std.mem.Allocator.Error!Value {
    const string = try allocator.create(String);
    string.* = .{ .bytes = bytes };
    return .{ .string = string };
}

pub fn copyString(allocator: std.mem.Allocator, bytes: []const u8) std.mem.Allocator.Error!Value {
    const string = try allocator.create(String);
    errdefer allocator.destroy(string);
    string.* = .{ .bytes = try allocator.dupe(u8, bytes) };
    return .{ .string = string };
}

pub fn ownedVector(allocator: std.mem.Allocator, items: []Value) std.mem.Allocator.Error!Value {
    const vector = try allocator.create(Vector);
    vector.* = .{ .items = items };
    return .{ .vector = vector };
}
