const std = @import("std");

pub const Error = error{
    DivideByZero,
    Overflow,
};

pub const Rational = struct {
    numerator: i64,
    denominator: i64,

    pub fn init(numerator: i64, denominator: i64) Error!Rational {
        return initWide(numerator, denominator);
    }

    pub fn asInteger(self: Rational) ?i64 {
        if (self.denominator == 1) return self.numerator;
        return null;
    }

    pub fn toReal(self: Rational) f64 {
        return @as(f64, @floatFromInt(self.numerator)) / @as(f64, @floatFromInt(self.denominator));
    }

    pub fn negate(self: Rational) Error!Rational {
        return initWide(-@as(i128, self.numerator), self.denominator);
    }

    pub fn abs(self: Rational) Error!Rational {
        if (self.numerator >= 0) return self;
        return self.negate();
    }

    pub fn add(lhs: Rational, rhs: Rational) Error!Rational {
        return initWide(
            @as(i128, lhs.numerator) * rhs.denominator + @as(i128, rhs.numerator) * lhs.denominator,
            @as(i128, lhs.denominator) * rhs.denominator,
        );
    }

    pub fn sub(lhs: Rational, rhs: Rational) Error!Rational {
        return initWide(
            @as(i128, lhs.numerator) * rhs.denominator - @as(i128, rhs.numerator) * lhs.denominator,
            @as(i128, lhs.denominator) * rhs.denominator,
        );
    }

    pub fn mul(lhs: Rational, rhs: Rational) Error!Rational {
        return initWide(
            @as(i128, lhs.numerator) * rhs.numerator,
            @as(i128, lhs.denominator) * rhs.denominator,
        );
    }

    pub fn div(lhs: Rational, rhs: Rational) Error!Rational {
        if (rhs.numerator == 0) return error.DivideByZero;
        return initWide(
            @as(i128, lhs.numerator) * rhs.denominator,
            @as(i128, lhs.denominator) * rhs.numerator,
        );
    }

    pub fn compare(lhs: Rational, rhs: Rational) std.math.Order {
        const left = @as(i128, lhs.numerator) * rhs.denominator;
        const right = @as(i128, rhs.numerator) * lhs.denominator;
        if (left < right) return .lt;
        if (left > right) return .gt;
        return .eq;
    }

    pub fn floor(self: Rational) i64 {
        var quotient = @divTrunc(self.numerator, self.denominator);
        const remainder = @rem(self.numerator, self.denominator);
        if (remainder < 0) quotient -= 1;
        return quotient;
    }

    pub fn ceiling(self: Rational) i64 {
        var quotient = @divTrunc(self.numerator, self.denominator);
        const remainder = @rem(self.numerator, self.denominator);
        if (remainder > 0) quotient += 1;
        return quotient;
    }

    pub fn truncate(self: Rational) i64 {
        return @divTrunc(self.numerator, self.denominator);
    }

    pub fn round(self: Rational) i64 {
        const quotient = @divTrunc(self.numerator, self.denominator);
        const remainder = @rem(self.numerator, self.denominator);
        const twice_abs_remainder = absI128(@as(i128, remainder)) * 2;
        const denominator = @as(i128, self.denominator);
        if (twice_abs_remainder < denominator) return quotient;

        const step: i64 = if (self.numerator >= 0) 1 else -1;
        if (twice_abs_remainder > denominator) return quotient + step;
        if (@mod(quotient, 2) == 0) return quotient;
        return quotient + step;
    }
};

pub fn initWide(numerator_raw: i128, denominator_raw: i128) Error!Rational {
    if (denominator_raw == 0) return error.DivideByZero;

    var numerator = numerator_raw;
    var denominator = denominator_raw;
    if (denominator < 0) {
        numerator = -numerator;
        denominator = -denominator;
    }

    const divisor = gcdAbs(numerator, denominator);
    numerator = @divTrunc(numerator, divisor);
    denominator = @divTrunc(denominator, divisor);

    if (numerator < std.math.minInt(i64) or numerator > std.math.maxInt(i64)) return error.Overflow;
    if (denominator < 1 or denominator > std.math.maxInt(i64)) return error.Overflow;
    return .{
        .numerator = @intCast(numerator),
        .denominator = @intCast(denominator),
    };
}

fn gcdAbs(lhs_raw: i128, rhs_raw: i128) i128 {
    var lhs = absI128(lhs_raw);
    var rhs = absI128(rhs_raw);
    while (rhs != 0) {
        const next = @mod(lhs, rhs);
        lhs = rhs;
        rhs = next;
    }
    return lhs;
}

fn absI128(value: i128) i128 {
    return if (value < 0) -value else value;
}
