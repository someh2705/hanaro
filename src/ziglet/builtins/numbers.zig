const std = @import("std");
const bigint_mod = @import("../bigint.zig");
const complex_mod = @import("../complex.zig");
const errors = @import("../errors.zig");
const rational_mod = @import("../rational.zig");
const value_mod = @import("../value.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Rational = rational_mod.Rational;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");

const expectInteger = support.expectInteger;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("+", builtinAdd);
    try vm.defineBuiltin("-", builtinSub);
    try vm.defineBuiltin("*", builtinMul);
    try vm.defineBuiltin("/", builtinDiv);
    try vm.defineBuiltin("=", builtinNumEq);
    try vm.defineBuiltin("<", builtinLt);
    try vm.defineBuiltin("<=", builtinLte);
    try vm.defineBuiltin(">", builtinGt);
    try vm.defineBuiltin(">=", builtinGte);
    try vm.defineBuiltin("quotient", builtinQuotient);
    try vm.defineBuiltin("remainder", builtinRemainder);
    try vm.defineBuiltin("modulo", builtinModulo);
    try vm.defineBuiltin("abs", builtinAbs);
    try vm.defineBuiltin("square", builtinSquare);
    try vm.defineBuiltin("expt", builtinExpt);
    try vm.defineBuiltin("max", builtinMax);
    try vm.defineBuiltin("min", builtinMin);
    try vm.defineBuiltin("numerator", builtinNumerator);
    try vm.defineBuiltin("denominator", builtinDenominator);
    try vm.defineBuiltin("gcd", builtinGcd);
    try vm.defineBuiltin("lcm", builtinLcm);
    try vm.defineBuiltin("floor/", builtinFloorSlash);
    try vm.defineBuiltin("floor-quotient", builtinFloorQuotient);
    try vm.defineBuiltin("floor-remainder", builtinFloorRemainder);
    try vm.defineBuiltin("truncate/", builtinTruncateSlash);
    try vm.defineBuiltin("truncate-quotient", builtinTruncateQuotient);
    try vm.defineBuiltin("truncate-remainder", builtinRemainder);
    try vm.defineBuiltin("floor", builtinFloor);
    try vm.defineBuiltin("ceiling", builtinCeiling);
    try vm.defineBuiltin("truncate", builtinTruncate);
    try vm.defineBuiltin("round", builtinRound);
    try vm.defineBuiltin("exact-integer-sqrt", builtinExactIntegerSqrt);
    try vm.defineBuiltin("exact", builtinExact);
    try vm.defineBuiltin("inexact", builtinInexact);
    try vm.defineBuiltin("rationalize", builtinRationalize);
    try vm.defineBuiltin("exp", builtinExp);
    try vm.defineBuiltin("log", builtinLog);
    try vm.defineBuiltin("sin", builtinSin);
    try vm.defineBuiltin("cos", builtinCos);
    try vm.defineBuiltin("tan", builtinTan);
    try vm.defineBuiltin("asin", builtinAsin);
    try vm.defineBuiltin("acos", builtinAcos);
    try vm.defineBuiltin("atan", builtinAtan);
    try vm.defineBuiltin("sqrt", builtinSqrt);
    try vm.defineBuiltin("make-rectangular", builtinMakeRectangular);
    try vm.defineBuiltin("make-polar", builtinMakePolar);
    try vm.defineBuiltin("real-part", builtinRealPart);
    try vm.defineBuiltin("imag-part", builtinImagPart);
    try vm.defineBuiltin("magnitude", builtinMagnitude);
    try vm.defineBuiltin("angle", builtinAngle);
    try vm.defineBuiltin("zero?", builtinZero);
    try vm.defineBuiltin("positive?", builtinPositive);
    try vm.defineBuiltin("negative?", builtinNegative);
    try vm.defineBuiltin("even?", builtinEven);
    try vm.defineBuiltin("odd?", builtinOdd);
    try vm.defineBuiltin("number?", builtinNumberPred);
    try vm.defineBuiltin("integer?", builtinIntegerPred);
    try vm.defineBuiltin("complex?", builtinNumberPred);
    try vm.defineBuiltin("real?", builtinRealPred);
    try vm.defineBuiltin("rational?", builtinRationalPred);
    try vm.defineBuiltin("exact?", builtinExactPred);
    try vm.defineBuiltin("inexact?", builtinInexactPred);
    try vm.defineBuiltin("exact-integer?", builtinExactIntegerPred);
    try vm.defineBuiltin("finite?", builtinFinitePred);
    try vm.defineBuiltin("infinite?", builtinInfinitePred);
    try vm.defineBuiltin("nan?", builtinNanPred);
}

fn isNumber(value: Value) bool {
    return value == .integer or value == .big_integer or value == .rational or value == .real or value == .complex;
}

fn hasBigInteger(args: []const Value) bool {
    for (args) |arg| {
        if (arg == .big_integer) return true;
    }
    return false;
}

fn hasComplex(args: []const Value) bool {
    for (args) |arg| {
        if (arg == .complex) return true;
    }
    return false;
}

fn hasReal(args: []const Value) bool {
    for (args) |arg| {
        if (arg == .real) return true;
    }
    return false;
}

fn hasRational(args: []const Value) bool {
    for (args) |arg| {
        if (arg == .rational) return true;
    }
    return false;
}

fn expectReal(value: Value) Error!f64 {
    return switch (value) {
        .integer => |integer| @floatFromInt(integer),
        .big_integer => |integer| bigint_mod.toReal(.{ .big_integer = integer }) orelse return error.TypeMismatch,
        .rational => |rational| rational.toReal(),
        .real => |real| real,
        .complex => |complex| if (complex_mod.isExactZero(complex.imaginary)) try expectReal(complex.real) else error.TypeMismatch,
        else => error.TypeMismatch,
    };
}

fn expectRational(value: Value) Error!Rational {
    return switch (value) {
        .integer => |integer| Rational.init(integer, 1) catch |err| rationalError(err),
        .big_integer => error.TypeMismatch,
        .rational => |rational| rational,
        else => error.TypeMismatch,
    };
}

fn makeExactNumber(rational: Rational) Value {
    if (rational.asInteger()) |integer| return .{ .integer = integer };
    return .{ .rational = rational };
}

fn rationalError(err: rational_mod.Error) Error {
    return switch (err) {
        error.DivideByZero => error.DivideByZero,
        error.Overflow => error.Overflow,
    };
}

fn expectIntegralI64(value: Value) Error!i64 {
    return switch (value) {
        .integer => |integer| integer,
        .big_integer => |integer| integer.toInt(i64) catch return error.Overflow,
        .rational => |rational| rational.asInteger() orelse error.TypeMismatch,
        .real => |real| {
            if (!std.math.isFinite(real) or @floor(real) != real) return error.TypeMismatch;
            if (real < @as(f64, @floatFromInt(std.math.minInt(i64))) or real > @as(f64, @floatFromInt(std.math.maxInt(i64)))) {
                return error.Overflow;
            }
            return @intFromFloat(real);
        },
        else => error.TypeMismatch,
    };
}

fn builtinNumberPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = isNumber(args[0]) };
}

fn builtinRealPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = complex_mod.isReal(args[0]) };
}

fn builtinIntegerPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = isIntegerNumber(args[0]) };
}

fn isIntegerNumber(value: Value) bool {
    return switch (value) {
        .integer => true,
        .big_integer => true,
        .rational => false,
        .real => |real| std.math.isFinite(real) and @floor(real) == real,
        .complex => |complex| complex_mod.isExactZero(complex.imaginary) and isIntegerNumber(complex.real),
        else => false,
    };
}

fn builtinRationalPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = isRationalNumber(args[0]) };
}

fn isRationalNumber(value: Value) bool {
    return switch (value) {
        .integer => true,
        .big_integer => true,
        .rational => true,
        .real => |real| std.math.isFinite(real),
        .complex => |complex| complex_mod.isExactZero(complex.imaginary) and isRationalNumber(complex.real),
        else => false,
    };
}

fn builtinExactPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (!isNumber(args[0])) return error.TypeMismatch;
    return .{ .boolean = complex_mod.isExact(args[0]) };
}

fn builtinInexactPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (!isNumber(args[0])) return error.TypeMismatch;
    return .{ .boolean = complex_mod.hasInexactPart(args[0]) };
}

fn builtinExactIntegerPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .integer or args[0] == .big_integer };
}

fn builtinFinitePred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => .{ .boolean = true },
        .big_integer => .{ .boolean = true },
        .rational => .{ .boolean = true },
        .real => |real| .{ .boolean = std.math.isFinite(real) },
        .complex => |complex| .{ .boolean = finitePart(complex.real) and finitePart(complex.imaginary) },
        else => error.TypeMismatch,
    };
}

fn builtinInfinitePred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => .{ .boolean = false },
        .big_integer => .{ .boolean = false },
        .rational => .{ .boolean = false },
        .real => |real| .{ .boolean = std.math.isInf(real) },
        .complex => |complex| .{ .boolean = (infinitePart(complex.real) or infinitePart(complex.imaginary)) and !nanPart(complex.real) and !nanPart(complex.imaginary) },
        else => error.TypeMismatch,
    };
}

fn builtinNanPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => .{ .boolean = false },
        .big_integer => .{ .boolean = false },
        .rational => .{ .boolean = false },
        .real => |real| .{ .boolean = std.math.isNan(real) },
        .complex => |complex| .{ .boolean = nanPart(complex.real) or nanPart(complex.imaginary) },
        else => error.TypeMismatch,
    };
}

fn finitePart(value: Value) bool {
    return switch (value) {
        .integer, .big_integer, .rational => true,
        .real => |real| std.math.isFinite(real),
        else => false,
    };
}

fn infinitePart(value: Value) bool {
    return switch (value) {
        .real => |real| std.math.isInf(real),
        else => false,
    };
}

fn nanPart(value: Value) bool {
    return switch (value) {
        .real => |real| std.math.isNan(real),
        else => false,
    };
}

fn builtinSqrt(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .complex) return sqrtComplex(vm, args[0]);
    const value = try expectReal(args[0]);
    if (value < 0) return complex_mod.make(vm.allocator, .{ .real = 0.0 }, .{ .real = @sqrt(-value) });
    return .{ .real = @sqrt(value) };
}

fn sqrtComplex(vm: *Vm, value: Value) Error!Value {
    const z = complex_mod.toRectangular(value) orelse return error.TypeMismatch;
    const magnitude = std.math.hypot(z.real, z.imaginary);
    const real = @sqrt((magnitude + z.real) / 2.0);
    const imaginary_sign: f64 = if (z.imaginary < 0) -1.0 else 1.0;
    const imaginary = imaginary_sign * @sqrt((magnitude - z.real) / 2.0);
    return complex_mod.make(vm.allocator, .{ .real = real }, .{ .real = imaginary });
}

fn mapRealUnary(args: []const Value, comptime f: fn (f64) f64) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .real = f(try expectReal(args[0])) };
}

fn builtinFloor(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .rational => |rational| .{ .integer = rational.floor() },
        .real => |real| .{ .real = @floor(real) },
        else => error.TypeMismatch,
    };
}

fn builtinCeiling(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .rational => |rational| .{ .integer = rational.ceiling() },
        .real => |real| .{ .real = @ceil(real) },
        else => error.TypeMismatch,
    };
}

fn builtinTruncate(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .rational => |rational| .{ .integer = rational.truncate() },
        .real => |real| .{ .real = @trunc(real) },
        else => error.TypeMismatch,
    };
}

fn builtinRound(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .rational => |rational| .{ .integer = rational.round() },
        .real => |real| .{ .real = @round(real) },
        else => error.TypeMismatch,
    };
}

fn builtinExp(_: *Vm, args: []const Value) Error!Value {
    return mapRealUnary(args, struct {
        fn f(value: f64) f64 {
            return @exp(value);
        }
    }.f);
}

fn builtinLog(_: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const value = try expectReal(args[0]);
    if (value <= 0) return error.TypeMismatch;
    if (args.len == 1) return .{ .real = @log(value) };
    const base = try expectReal(args[1]);
    if (base <= 0 or base == 1) return error.TypeMismatch;
    return .{ .real = std.math.log(f64, base, value) };
}

fn builtinCos(_: *Vm, args: []const Value) Error!Value {
    return mapRealUnary(args, struct {
        fn f(value: f64) f64 {
            return std.math.cos(value);
        }
    }.f);
}

fn builtinTan(_: *Vm, args: []const Value) Error!Value {
    return mapRealUnary(args, struct {
        fn f(value: f64) f64 {
            return std.math.tan(value);
        }
    }.f);
}

fn builtinAsin(_: *Vm, args: []const Value) Error!Value {
    return mapRealUnary(args, struct {
        fn f(value: f64) f64 {
            return std.math.asin(value);
        }
    }.f);
}

fn builtinAcos(_: *Vm, args: []const Value) Error!Value {
    return mapRealUnary(args, struct {
        fn f(value: f64) f64 {
            return std.math.acos(value);
        }
    }.f);
}

fn builtinAtan(_: *Vm, args: []const Value) Error!Value {
    if (args.len == 1) return .{ .real = std.math.atan(try expectReal(args[0])) };
    if (args.len == 2) return .{ .real = std.math.atan2(try expectReal(args[0]), try expectReal(args[1])) };
    return error.ArityMismatch;
}

fn builtinMakeRectangular(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (!complex_mod.isReal(args[0]) or !complex_mod.isReal(args[1])) return error.TypeMismatch;
    return complex_mod.make(vm.allocator, args[0], args[1]);
}

fn builtinMakePolar(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const magnitude = try expectReal(args[0]);
    const angle = try expectReal(args[1]);
    return complex_mod.make(vm.allocator, .{ .real = magnitude * std.math.cos(angle) }, .{ .real = magnitude * std.math.sin(angle) });
}

fn builtinRealPart(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return complex_mod.realPart(args[0]) orelse error.TypeMismatch;
}

fn builtinImagPart(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return complex_mod.imaginaryPart(args[0]) orelse error.TypeMismatch;
}

fn builtinMagnitude(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const value = complex_mod.toRectangular(args[0]) orelse return error.TypeMismatch;
    return .{ .real = std.math.hypot(value.real, value.imaginary) };
}

fn builtinAngle(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const value = complex_mod.toRectangular(args[0]) orelse return error.TypeMismatch;
    return .{ .real = std.math.atan2(value.imaginary, value.real) };
}

const ComplexParts = struct {
    real: Value,
    imaginary: Value,
};

fn complexParts(value: Value) Error!ComplexParts {
    return switch (value) {
        .integer, .rational, .real => .{ .real = value, .imaginary = .{ .integer = 0 } },
        .complex => |complex| .{ .real = complex.real, .imaginary = complex.imaginary },
        else => error.TypeMismatch,
    };
}

fn addComplex(vm: *Vm, args: []const Value) Error!Value {
    var real: Value = .{ .integer = 0 };
    var imaginary: Value = .{ .integer = 0 };
    for (args) |arg| {
        const parts = try complexParts(arg);
        real = try addScalar(vm.allocator, real, parts.real);
        imaginary = try addScalar(vm.allocator, imaginary, parts.imaginary);
    }
    return complex_mod.make(vm.allocator, real, imaginary);
}

fn subComplex(vm: *Vm, args: []const Value) Error!Value {
    var parts = try complexParts(args[0]);
    if (args.len == 1) {
        return complex_mod.make(vm.allocator, try negateScalar(vm.allocator, parts.real), try negateScalar(vm.allocator, parts.imaginary));
    }
    for (args[1..]) |arg| {
        const current = try complexParts(arg);
        parts.real = try subScalar(vm.allocator, parts.real, current.real);
        parts.imaginary = try subScalar(vm.allocator, parts.imaginary, current.imaginary);
    }
    return complex_mod.make(vm.allocator, parts.real, parts.imaginary);
}

fn mulComplex(vm: *Vm, args: []const Value) Error!Value {
    var result = ComplexParts{ .real = .{ .integer = 1 }, .imaginary = .{ .integer = 0 } };
    for (args) |arg| {
        const rhs = try complexParts(arg);
        const ac = try mulScalar(vm.allocator, result.real, rhs.real);
        const bd = try mulScalar(vm.allocator, result.imaginary, rhs.imaginary);
        const ad = try mulScalar(vm.allocator, result.real, rhs.imaginary);
        const bc = try mulScalar(vm.allocator, result.imaginary, rhs.real);
        result = .{
            .real = try subScalar(vm.allocator, ac, bd),
            .imaginary = try addScalar(vm.allocator, ad, bc),
        };
    }
    return complex_mod.make(vm.allocator, result.real, result.imaginary);
}

fn divComplex(vm: *Vm, args: []const Value) Error!Value {
    var result = complex_mod.toRectangular(args[0]) orelse return error.TypeMismatch;
    if (args.len == 1) {
        const denominator = result.real * result.real + result.imaginary * result.imaginary;
        if (denominator == 0) return error.DivideByZero;
        return complex_mod.make(vm.allocator, .{ .real = result.real / denominator }, .{ .real = -result.imaginary / denominator });
    }
    for (args[1..]) |arg| {
        const rhs = complex_mod.toRectangular(arg) orelse return error.TypeMismatch;
        const denominator = rhs.real * rhs.real + rhs.imaginary * rhs.imaginary;
        if (denominator == 0) return error.DivideByZero;
        result = .{
            .real = (result.real * rhs.real + result.imaginary * rhs.imaginary) / denominator,
            .imaginary = (result.imaginary * rhs.real - result.real * rhs.imaginary) / denominator,
        };
    }
    return complex_mod.make(vm.allocator, .{ .real = result.real }, .{ .real = result.imaginary });
}

fn addScalar(allocator: std.mem.Allocator, lhs: Value, rhs: Value) Error!Value {
    if (lhs == .real or rhs == .real) return .{ .real = try expectReal(lhs) + try expectReal(rhs) };
    if (lhs == .big_integer or rhs == .big_integer) return bigint_mod.add(allocator, lhs, rhs) catch return error.Overflow;
    if (lhs == .rational or rhs == .rational) {
        return makeExactNumber(Rational.add(try expectRational(lhs), try expectRational(rhs)) catch |err| return rationalError(err));
    }
    return .{ .integer = (try expectInteger(lhs)) +% (try expectInteger(rhs)) };
}

fn subScalar(allocator: std.mem.Allocator, lhs: Value, rhs: Value) Error!Value {
    if (lhs == .real or rhs == .real) return .{ .real = try expectReal(lhs) - try expectReal(rhs) };
    if (lhs == .big_integer or rhs == .big_integer) return bigint_mod.sub(allocator, lhs, rhs) catch return error.Overflow;
    if (lhs == .rational or rhs == .rational) {
        return makeExactNumber(Rational.sub(try expectRational(lhs), try expectRational(rhs)) catch |err| return rationalError(err));
    }
    return .{ .integer = (try expectInteger(lhs)) -% (try expectInteger(rhs)) };
}

fn mulScalar(allocator: std.mem.Allocator, lhs: Value, rhs: Value) Error!Value {
    if (lhs == .real or rhs == .real) return .{ .real = try expectReal(lhs) * try expectReal(rhs) };
    if (lhs == .big_integer or rhs == .big_integer) return bigint_mod.mul(allocator, lhs, rhs) catch return error.Overflow;
    if (lhs == .rational or rhs == .rational) {
        return makeExactNumber(Rational.mul(try expectRational(lhs), try expectRational(rhs)) catch |err| return rationalError(err));
    }
    return .{ .integer = (try expectInteger(lhs)) *% (try expectInteger(rhs)) };
}

fn negateScalar(allocator: std.mem.Allocator, value: Value) Error!Value {
    return switch (value) {
        .integer => |integer| .{ .integer = -%integer },
        .big_integer => bigint_mod.negate(allocator, value) catch return error.Overflow,
        .rational => |rational| makeExactNumber(rational.negate() catch |err| return rationalError(err)),
        .real => |real| .{ .real = -real },
        else => error.TypeMismatch,
    };
}

fn builtinAdd(vm: *Vm, args: []const Value) Error!Value {
    if (hasComplex(args)) return addComplex(vm, args);
    if (hasReal(args)) {
        var result: f64 = 0;
        for (args) |arg| result += try expectReal(arg);
        return .{ .real = result };
    }
    if (hasBigInteger(args)) {
        var result: Value = .{ .integer = 0 };
        for (args) |arg| result = bigint_mod.add(vm.allocator, result, arg) catch return error.Overflow;
        return result;
    }
    if (hasRational(args)) {
        var result = try Rational.init(0, 1);
        for (args) |arg| result = Rational.add(result, try expectRational(arg)) catch |err| return rationalError(err);
        return makeExactNumber(result);
    }
    var result: i64 = 0;
    for (args) |arg| result +%= try expectInteger(arg);
    return .{ .integer = result };
}

fn builtinSub(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return error.ArityMismatch;
    if (hasComplex(args)) return subComplex(vm, args);
    if (hasReal(args)) {
        var result = try expectReal(args[0]);
        if (args.len == 1) return .{ .real = -result };
        for (args[1..]) |arg| result -= try expectReal(arg);
        return .{ .real = result };
    }
    if (hasBigInteger(args)) {
        var result = args[0];
        if (args.len == 1) return bigint_mod.negate(vm.allocator, result) catch return error.Overflow;
        for (args[1..]) |arg| result = bigint_mod.sub(vm.allocator, result, arg) catch return error.Overflow;
        return result;
    }
    if (hasRational(args)) {
        var result = try expectRational(args[0]);
        if (args.len == 1) return makeExactNumber(result.negate() catch |err| return rationalError(err));
        for (args[1..]) |arg| result = Rational.sub(result, try expectRational(arg)) catch |err| return rationalError(err);
        return makeExactNumber(result);
    }
    var result = try expectInteger(args[0]);
    if (args.len == 1) return .{ .integer = -%result };
    for (args[1..]) |arg| result -%= try expectInteger(arg);
    return .{ .integer = result };
}

fn builtinMul(vm: *Vm, args: []const Value) Error!Value {
    if (hasComplex(args)) return mulComplex(vm, args);
    if (hasReal(args)) {
        var result: f64 = 1;
        for (args) |arg| result *= try expectReal(arg);
        return .{ .real = result };
    }
    if (hasBigInteger(args)) {
        var result: Value = .{ .integer = 1 };
        for (args) |arg| result = bigint_mod.mul(vm.allocator, result, arg) catch return error.Overflow;
        return result;
    }
    if (hasRational(args)) {
        var result = try Rational.init(1, 1);
        for (args) |arg| result = Rational.mul(result, try expectRational(arg)) catch |err| return rationalError(err);
        return makeExactNumber(result);
    }
    var result: i64 = 1;
    for (args) |arg| result *%= try expectInteger(arg);
    return .{ .integer = result };
}

fn builtinDiv(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return error.ArityMismatch;
    if (hasComplex(args)) return divComplex(vm, args);
    if (hasReal(args)) {
        var result = try expectReal(args[0]);
        if (args.len == 1) {
            if (result == 0) return error.DivideByZero;
            return .{ .real = 1 / result };
        }
        for (args[1..]) |arg| {
            const divisor = try expectReal(arg);
            if (divisor == 0) return error.DivideByZero;
            result /= divisor;
        }
        return .{ .real = result };
    }
    var result = try expectRational(args[0]);
    if (args.len == 1) {
        return makeExactNumber(Rational.div(try Rational.init(1, 1), result) catch |err| return rationalError(err));
    }
    for (args[1..]) |arg| {
        result = Rational.div(result, try expectRational(arg)) catch |err| return rationalError(err);
    }
    return makeExactNumber(result);
}

fn compareNumbers(args: []const Value, comptime compare_int: fn (i64, i64) bool, comptime compare_real: fn (f64, f64) bool) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    if (hasReal(args)) {
        var previous = try expectReal(args[0]);
        for (args[1..]) |arg| {
            const current = try expectReal(arg);
            if (!compare_real(previous, current)) return .{ .boolean = false };
            previous = current;
        }
        return .{ .boolean = true };
    }
    if (hasBigInteger(args)) {
        var previous = args[0];
        for (args[1..]) |arg| {
            const order = bigint_mod.order(std.heap.page_allocator, previous, arg) catch return error.TypeMismatch;
            if (!compareOrder(order, compare_int)) return .{ .boolean = false };
            previous = arg;
        }
        return .{ .boolean = true };
    }
    if (hasRational(args)) {
        var previous = try expectRational(args[0]);
        for (args[1..]) |arg| {
            const current = try expectRational(arg);
            if (!compareOrder(previous.compare(current), compare_int)) return .{ .boolean = false };
            previous = current;
        }
        return .{ .boolean = true };
    }
    var previous = try expectInteger(args[0]);
    for (args[1..]) |arg| {
        const current = try expectInteger(arg);
        if (!compare_int(previous, current)) return .{ .boolean = false };
        previous = current;
    }
    return .{ .boolean = true };
}

fn compareOrder(order: std.math.Order, comptime compare_int: fn (i64, i64) bool) bool {
    return switch (order) {
        .lt => compare_int(0, 1),
        .eq => compare_int(0, 0),
        .gt => compare_int(1, 0),
    };
}

fn builtinNumEq(_: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    var previous = args[0];
    if (!isNumber(previous)) return error.TypeMismatch;
    for (args[1..]) |arg| {
        if (!try numberEq(previous, arg)) return .{ .boolean = false };
        previous = arg;
    }
    return .{ .boolean = true };
}

fn numberEq(lhs: Value, rhs: Value) Error!bool {
    if (lhs == .complex or rhs == .complex) {
        const left = try complexParts(lhs);
        const right = try complexParts(rhs);
        return (try numberEq(left.real, right.real)) and (try numberEq(left.imaginary, right.imaginary));
    }
    return switch (lhs) {
        .integer => |left| switch (rhs) {
            .integer => |right| left == right,
            .big_integer => |right| bigIntegerEqualsInteger(right, left),
            .rational => |right| (try Rational.init(left, 1)).compare(right) == .eq,
            .real => |right| realEqualsInteger(right, left),
            else => error.TypeMismatch,
        },
        .big_integer => |left| switch (rhs) {
            .integer => |right| bigIntegerEqualsInteger(left, right),
            .big_integer => |right| bigint_mod.eql(left, right),
            .real => false,
            else => error.TypeMismatch,
        },
        .rational => |left| switch (rhs) {
            .integer => |right| left.compare(try Rational.init(right, 1)) == .eq,
            .rational => |right| left.compare(right) == .eq,
            .real => |right| realEqualsRational(right, left),
            else => error.TypeMismatch,
        },
        .real => |left| switch (rhs) {
            .integer => |right| realEqualsInteger(left, right),
            .rational => |right| realEqualsRational(left, right),
            .real => |right| left == right,
            else => error.TypeMismatch,
        },
        else => error.TypeMismatch,
    };
}

fn realEqualsRational(real: f64, rational: Rational) bool {
    if (!std.math.isFinite(real)) return false;
    return real == rational.toReal();
}

fn bigIntegerEqualsInteger(big: *const value_mod.BigInteger, integer: i64) bool {
    return (big.toInt(i64) catch return false) == integer;
}

fn realEqualsInteger(real: f64, integer: i64) bool {
    if (!std.math.isFinite(real) or @floor(real) != real) return false;
    if (real < @as(f64, @floatFromInt(std.math.minInt(i64))) or real > @as(f64, @floatFromInt(std.math.maxInt(i64)))) return false;
    return @as(i64, @intFromFloat(real)) == integer;
}

fn builtinLt(_: *Vm, args: []const Value) Error!Value {
    return compareNumbers(args, struct {
        fn compare(lhs: i64, rhs: i64) bool {
            return lhs < rhs;
        }
    }.compare, struct {
        fn compare(lhs: f64, rhs: f64) bool {
            return lhs < rhs;
        }
    }.compare);
}

fn builtinLte(_: *Vm, args: []const Value) Error!Value {
    return compareNumbers(args, struct {
        fn compare(lhs: i64, rhs: i64) bool {
            return lhs <= rhs;
        }
    }.compare, struct {
        fn compare(lhs: f64, rhs: f64) bool {
            return lhs <= rhs;
        }
    }.compare);
}

fn builtinGt(_: *Vm, args: []const Value) Error!Value {
    return compareNumbers(args, struct {
        fn compare(lhs: i64, rhs: i64) bool {
            return lhs > rhs;
        }
    }.compare, struct {
        fn compare(lhs: f64, rhs: f64) bool {
            return lhs > rhs;
        }
    }.compare);
}

fn builtinGte(_: *Vm, args: []const Value) Error!Value {
    return compareNumbers(args, struct {
        fn compare(lhs: i64, rhs: i64) bool {
            return lhs >= rhs;
        }
    }.compare, struct {
        fn compare(lhs: f64, rhs: f64) bool {
            return lhs >= rhs;
        }
    }.compare);
}

fn builtinQuotient(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const rhs = try expectInteger(args[1]);
    if (rhs == 0) return error.DivideByZero;
    return .{ .integer = @divTrunc(try expectInteger(args[0]), rhs) };
}

fn builtinRemainder(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const lhs = try expectReal(args[0]);
        const rhs = try expectReal(args[1]);
        if (rhs == 0) return error.DivideByZero;
        const quotient = @trunc(lhs / rhs);
        return .{ .real = lhs - quotient * rhs };
    }
    const rhs = try expectInteger(args[1]);
    if (rhs == 0) return error.DivideByZero;
    return .{ .integer = @rem(try expectInteger(args[0]), rhs) };
}

fn builtinModulo(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const lhs = try expectReal(args[0]);
        const rhs = try expectReal(args[1]);
        if (rhs == 0) return error.DivideByZero;
        const quotient = @floor(lhs / rhs);
        return .{ .real = lhs - quotient * rhs };
    }
    const rhs = try expectInteger(args[1]);
    if (rhs == 0) return error.DivideByZero;
    return .{ .integer = @mod(try expectInteger(args[0]), rhs) };
}

fn builtinAbs(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => |value| .{ .integer = if (value < 0) -%value else value },
        .big_integer => |value| blk: {
            var out = bigint_mod.toManaged(vm.allocator, .{ .big_integer = value }) catch return error.Overflow;
            out.abs();
            break :blk bigint_mod.valueFromManaged(vm.allocator, out) catch return error.Overflow;
        },
        .rational => |value| makeExactNumber(value.abs() catch |err| return rationalError(err)),
        .real => |value| .{ .real = if (value < 0) -value else value },
        else => error.TypeMismatch,
    };
}

fn builtinSquare(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .real) return .{ .real = args[0].real * args[0].real };
    if (args[0] == .big_integer) return bigint_mod.mul(vm.allocator, args[0], args[0]) catch return error.Overflow;
    if (args[0] == .rational) return makeExactNumber(Rational.mul(args[0].rational, args[0].rational) catch |err| return rationalError(err));
    const value = try expectInteger(args[0]);
    return .{ .integer = std.math.mul(i64, value, value) catch return error.Overflow };
}

fn builtinExpt(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) return .{ .real = std.math.pow(f64, try expectReal(args[0]), try expectReal(args[1])) };
    if (args[0] == .big_integer) {
        const exponent = try expectIntegralI64(args[1]);
        if (exponent < 0) return error.TypeMismatch;
        const narrowed = std.math.cast(u32, exponent) orelse return error.Overflow;
        return bigint_mod.pow(vm.allocator, args[0], narrowed) catch return error.Overflow;
    }
    const base = try expectInteger(args[0]);
    var exponent = try expectInteger(args[1]);
    if (exponent < 0) return error.TypeMismatch;

    var result: i64 = 1;
    var factor = base;
    while (exponent > 0) : (exponent = @divTrunc(exponent, 2)) {
        if (@mod(exponent, 2) == 1) result = std.math.mul(i64, result, factor) catch {
            const narrowed = std.math.cast(u32, try expectInteger(args[1])) orelse return error.Overflow;
            return bigint_mod.pow(vm.allocator, args[0], narrowed) catch return error.Overflow;
        };
        if (exponent > 1) factor = std.math.mul(i64, factor, factor) catch {
            const narrowed = std.math.cast(u32, try expectInteger(args[1])) orelse return error.Overflow;
            return bigint_mod.pow(vm.allocator, args[0], narrowed) catch return error.Overflow;
        };
    }
    return .{ .integer = result };
}

fn builtinMax(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return error.ArityMismatch;
    if (hasReal(args)) {
        var result = try expectReal(args[0]);
        for (args[1..]) |arg| result = @max(result, try expectReal(arg));
        return .{ .real = result };
    }
    if (hasBigInteger(args)) {
        var result = args[0];
        for (args[1..]) |arg| {
            const order = bigint_mod.order(vm.allocator, result, arg) catch return error.TypeMismatch;
            if (order == .lt) result = arg;
        }
        return result;
    }
    if (hasRational(args)) {
        var result = try expectRational(args[0]);
        for (args[1..]) |arg| {
            const current = try expectRational(arg);
            if (result.compare(current) == .lt) result = current;
        }
        return makeExactNumber(result);
    }
    var result = try expectInteger(args[0]);
    for (args[1..]) |arg| result = @max(result, try expectInteger(arg));
    return .{ .integer = result };
}

fn builtinMin(vm: *Vm, args: []const Value) Error!Value {
    if (args.len == 0) return error.ArityMismatch;
    if (hasReal(args)) {
        var result = try expectReal(args[0]);
        for (args[1..]) |arg| result = @min(result, try expectReal(arg));
        return .{ .real = result };
    }
    if (hasBigInteger(args)) {
        var result = args[0];
        for (args[1..]) |arg| {
            const order = bigint_mod.order(vm.allocator, result, arg) catch return error.TypeMismatch;
            if (order == .gt) result = arg;
        }
        return result;
    }
    if (hasRational(args)) {
        var result = try expectRational(args[0]);
        for (args[1..]) |arg| {
            const current = try expectRational(arg);
            if (result.compare(current) == .gt) result = current;
        }
        return makeExactNumber(result);
    }
    var result = try expectInteger(args[0]);
    for (args[1..]) |arg| result = @min(result, try expectInteger(arg));
    return .{ .integer = result };
}

fn builtinNumerator(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .rational => |rational| .{ .integer = rational.numerator },
        .real => |real| blk: {
            const fraction = try approximateRealFraction(real);
            break :blk .{ .real = @floatFromInt(fraction.numerator) };
        },
        else => error.TypeMismatch,
    };
}

fn builtinDenominator(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => .{ .integer = 1 },
        .rational => |rational| .{ .integer = rational.denominator },
        .real => |real| blk: {
            const fraction = try approximateRealFraction(real);
            break :blk .{ .real = @floatFromInt(fraction.denominator) };
        },
        else => error.TypeMismatch,
    };
}

const FractionParts = struct {
    numerator: i64,
    denominator: i64,
};

fn approximateRealFraction(real: f64) Error!FractionParts {
    if (!std.math.isFinite(real)) return error.TypeMismatch;
    const sign: i64 = if (real < 0) -1 else 1;
    const magnitude = @abs(real);
    var denominator: i64 = 1;
    var scaled = magnitude;
    while (@abs(@round(scaled) - scaled) > 1e-9 and denominator < 1_000_000_000_000) {
        denominator *= 10;
        scaled = magnitude * @as(f64, @floatFromInt(denominator));
    }
    if (scaled > @as(f64, @floatFromInt(std.math.maxInt(i64)))) return error.Overflow;
    var numerator: i64 = @intFromFloat(@round(scaled));
    numerator *= sign;
    const divisor = gcdAbs(numerator, denominator);
    return .{
        .numerator = @divTrunc(numerator, divisor),
        .denominator = @divTrunc(denominator, divisor),
    };
}

fn gcdAbs(lhs_raw: i64, rhs_raw: i64) i64 {
    var lhs = if (lhs_raw < 0) -%lhs_raw else lhs_raw;
    var rhs = if (rhs_raw < 0) -%rhs_raw else rhs_raw;
    while (rhs != 0) {
        const next = @mod(lhs, rhs);
        lhs = rhs;
        rhs = next;
    }
    return lhs;
}

fn builtinGcd(_: *Vm, args: []const Value) Error!Value {
    var result: i64 = 0;
    const inexact = hasReal(args);
    for (args) |arg| result = gcdAbs(result, try expectIntegralI64(arg));
    if (inexact) return .{ .real = @floatFromInt(result) };
    return .{ .integer = result };
}

fn builtinLcm(_: *Vm, args: []const Value) Error!Value {
    var result: i64 = 1;
    const inexact = hasReal(args);
    for (args) |arg| {
        const value = try expectIntegralI64(arg);
        if (result == 0 or value == 0) {
            result = 0;
        } else {
            const divisor = gcdAbs(result, value);
            result = std.math.mul(i64, @divTrunc(result, divisor), value) catch return error.Overflow;
            if (result < 0) result = -%result;
        }
    }
    if (inexact) return .{ .real = @floatFromInt(result) };
    return .{ .integer = result };
}

fn floorDivMod(lhs: i64, rhs: i64) Error!struct { quotient: i64, remainder: i64 } {
    if (rhs == 0) return error.DivideByZero;
    var quotient = @divTrunc(lhs, rhs);
    var remainder = @rem(lhs, rhs);
    if (remainder != 0 and ((remainder > 0) != (rhs > 0))) {
        quotient -= 1;
        remainder += rhs;
    }
    return .{ .quotient = quotient, .remainder = remainder };
}

fn truncateDivMod(lhs: i64, rhs: i64) Error!struct { quotient: i64, remainder: i64 } {
    if (rhs == 0) return error.DivideByZero;
    return .{ .quotient = @divTrunc(lhs, rhs), .remainder = @rem(lhs, rhs) };
}

fn realFloorDivMod(lhs: f64, rhs: f64) Error!struct { quotient: f64, remainder: f64 } {
    if (rhs == 0) return error.DivideByZero;
    const quotient = @floor(lhs / rhs);
    return .{ .quotient = quotient, .remainder = lhs - quotient * rhs };
}

fn realTruncateDivMod(lhs: f64, rhs: f64) Error!struct { quotient: f64, remainder: f64 } {
    if (rhs == 0) return error.DivideByZero;
    const quotient = @trunc(lhs / rhs);
    return .{ .quotient = quotient, .remainder = lhs - quotient * rhs };
}

fn builtinFloorSlash(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const result = try realFloorDivMod(try expectReal(args[0]), try expectReal(args[1]));
        return support.makeValues(vm, &.{ .{ .real = result.quotient }, .{ .real = result.remainder } });
    }
    const result = try floorDivMod(try expectInteger(args[0]), try expectInteger(args[1]));
    return support.makeValues(vm, &.{ .{ .integer = result.quotient }, .{ .integer = result.remainder } });
}

fn builtinFloorQuotient(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const result = try realFloorDivMod(try expectReal(args[0]), try expectReal(args[1]));
        return .{ .real = result.quotient };
    }
    const result = try floorDivMod(try expectInteger(args[0]), try expectInteger(args[1]));
    return .{ .integer = result.quotient };
}

fn builtinFloorRemainder(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const result = try realFloorDivMod(try expectReal(args[0]), try expectReal(args[1]));
        return .{ .real = result.remainder };
    }
    const result = try floorDivMod(try expectInteger(args[0]), try expectInteger(args[1]));
    return .{ .integer = result.remainder };
}

fn builtinTruncateSlash(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const result = try realTruncateDivMod(try expectReal(args[0]), try expectReal(args[1]));
        return support.makeValues(vm, &.{ .{ .real = result.quotient }, .{ .real = result.remainder } });
    }
    const result = try truncateDivMod(try expectInteger(args[0]), try expectInteger(args[1]));
    return support.makeValues(vm, &.{ .{ .integer = result.quotient }, .{ .integer = result.remainder } });
}

fn builtinTruncateQuotient(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    if (hasReal(args)) {
        const result = try realTruncateDivMod(try expectReal(args[0]), try expectReal(args[1]));
        return .{ .real = result.quotient };
    }
    const result = try truncateDivMod(try expectInteger(args[0]), try expectInteger(args[1]));
    return .{ .integer = result.quotient };
}

fn builtinExactIntegerSqrt(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .big_integer) {
        const root = bigint_mod.sqrt(vm.allocator, args[0]) catch return error.Overflow;
        const square = bigint_mod.mul(vm.allocator, root, root) catch return error.Overflow;
        const remainder = bigint_mod.sub(vm.allocator, args[0], square) catch return error.Overflow;
        return support.makeValues(vm, &.{ root, remainder });
    }
    const value = try expectInteger(args[0]);
    if (value < 0) return error.TypeMismatch;

    var low: i64 = 0;
    var high: i64 = 3037000500; // floor(sqrt(maxInt(i64))) + 1
    while (low + 1 < high) {
        const mid = low + @divTrunc(high - low, 2);
        const square = std.math.mul(i64, mid, mid) catch std.math.maxInt(i64);
        if (square <= value) {
            low = mid;
        } else {
            high = mid;
        }
    }

    const root_square = std.math.mul(i64, low, low) catch return error.Overflow;
    return support.makeValues(vm, &.{ .{ .integer = low }, .{ .integer = value - root_square } });
}

fn builtinExact(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => args[0],
        .big_integer => args[0],
        .rational => args[0],
        .real => |real| {
            const fraction = try approximateRealFraction(real);
            return makeExactNumber(Rational.init(fraction.numerator, fraction.denominator) catch |err| return rationalError(err));
        },
        .complex => |complex| complex_mod.make(vm.allocator, try builtinExact(vm, &.{complex.real}), try builtinExact(vm, &.{complex.imaginary})),
        else => error.TypeMismatch,
    };
}

fn builtinRationalize(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2) return error.ArityMismatch;
    const inexact = args[0] == .real or args[1] == .real;
    const value = try exactApproximation(args[0]);
    const tolerance = try exactApproximation(args[1]);
    if (tolerance.numerator < 0) return error.TypeMismatch;
    const result = try rationalize(value, tolerance);
    if (inexact) return .{ .real = result.toReal() };
    return makeExactNumber(result);
}

fn exactApproximation(value: Value) Error!Rational {
    return switch (value) {
        .integer => |integer| Rational.init(integer, 1) catch |err| rationalError(err),
        .big_integer => error.TypeMismatch,
        .rational => |rational| rational,
        .real => |real| blk: {
            const fraction = try approximateRealFraction(real);
            break :blk Rational.init(fraction.numerator, fraction.denominator) catch |err| return rationalError(err);
        },
        else => error.TypeMismatch,
    };
}

fn rationalize(value: Rational, tolerance: Rational) Error!Rational {
    const lower = Rational.sub(value, tolerance) catch |err| return rationalError(err);
    const upper = Rational.add(value, tolerance) catch |err| return rationalError(err);
    return simplestBetween(lower, upper);
}

fn simplestBetween(lower: Rational, upper: Rational) Error!Rational {
    if (lower.compare(upper) == .gt) return error.TypeMismatch;
    const zero = try Rational.init(0, 1);
    if (lower.compare(zero) != .gt and upper.compare(zero) != .lt) return zero;
    if (upper.compare(zero) == .lt) {
        const positive = try simplestPositive(try upper.negate(), try lower.negate());
        return positive.negate() catch |err| return rationalError(err);
    }
    return simplestPositive(lower, upper);
}

fn simplestPositive(lower: Rational, upper: Rational) Error!Rational {
    const candidate_integer = lower.ceiling();
    const candidate = Rational.init(candidate_integer, 1) catch |err| return rationalError(err);
    if (lower.compare(candidate) != .gt and candidate.compare(upper) != .gt) return candidate;

    const floor_lower = lower.floor();
    const whole = Rational.init(floor_lower, 1) catch |err| return rationalError(err);
    const lower_fraction = Rational.sub(lower, whole) catch |err| return rationalError(err);
    const upper_fraction = Rational.sub(upper, whole) catch |err| return rationalError(err);
    const one = try Rational.init(1, 1);
    const inner_lower = Rational.div(one, upper_fraction) catch |err| return rationalError(err);
    const inner_upper = Rational.div(one, lower_fraction) catch |err| return rationalError(err);
    const inner = try simplestPositive(inner_lower, inner_upper);
    const reciprocal = Rational.div(one, inner) catch |err| return rationalError(err);
    return Rational.add(whole, reciprocal) catch |err| return rationalError(err);
}

fn builtinInexact(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .complex) {
        return complex_mod.make(vm.allocator, .{ .real = try expectReal(args[0].complex.real) }, .{ .real = try expectReal(args[0].complex.imaginary) });
    }
    return .{ .real = try expectReal(args[0]) };
}

fn builtinSin(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .real = std.math.sin(try expectReal(args[0])) };
}

fn unaryNumberPredicate(args: []const Value, comptime int_pred: fn (i64) bool, comptime real_pred: fn (f64) bool) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return switch (args[0]) {
        .integer => |value| .{ .boolean = int_pred(value) },
        .big_integer => |value| .{ .boolean = real_pred(bigint_mod.toReal(.{ .big_integer = value }) orelse return error.TypeMismatch) },
        .rational => |value| .{ .boolean = real_pred(value.toReal()) },
        .real => |value| .{ .boolean = real_pred(value) },
        else => error.TypeMismatch,
    };
}

fn unaryIntPredicate(args: []const Value, comptime pred: fn (i64) bool) Error!Value {
    return unaryNumberPredicate(args, pred, struct {
        fn realPred(value: f64) bool {
            return std.math.isFinite(value) and @floor(value) == value and pred(@intFromFloat(value));
        }
    }.realPred);
}

fn builtinZero(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (args[0] == .complex) return .{ .boolean = complex_mod.isZero(args[0]) };
    return unaryNumberPredicate(args, struct {
        fn pred(value: i64) bool {
            return value == 0;
        }
    }.pred, struct {
        fn pred(value: f64) bool {
            return value == 0;
        }
    }.pred);
}

fn builtinPositive(_: *Vm, args: []const Value) Error!Value {
    return unaryNumberPredicate(args, struct {
        fn pred(value: i64) bool {
            return value > 0;
        }
    }.pred, struct {
        fn pred(value: f64) bool {
            return value > 0;
        }
    }.pred);
}

fn builtinNegative(_: *Vm, args: []const Value) Error!Value {
    return unaryNumberPredicate(args, struct {
        fn pred(value: i64) bool {
            return value < 0;
        }
    }.pred, struct {
        fn pred(value: f64) bool {
            return value < 0;
        }
    }.pred);
}

fn builtinEven(_: *Vm, args: []const Value) Error!Value {
    return unaryIntPredicate(args, struct {
        fn pred(value: i64) bool {
            return @mod(value, 2) == 0;
        }
    }.pred);
}

fn builtinOdd(_: *Vm, args: []const Value) Error!Value {
    return unaryIntPredicate(args, struct {
        fn pred(value: i64) bool {
            return @mod(value, 2) != 0;
        }
    }.pred);
}
