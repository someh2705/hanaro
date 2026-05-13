const std = @import("std");
const bigint_mod = @import("../bigint.zig");
const errors = @import("../errors.zig");
const rational_mod = @import("../rational.zig");
const value_mod = @import("../value.zig");
const realfmt = @import("../realfmt.zig");
const lists = @import("../lists.zig");
const unicode = @import("../unicode.zig");
const utf8 = @import("../utf8.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Rational = rational_mod.Rational;
const Value = value_mod.Value;
const Vm = @import("../vm.zig");

const expectCharByte = support.expectCharByte;
const expectIndex = support.expectIndex;
const expectInteger = support.expectInteger;
const listFromSlice = lists.listFromSlice;
const listToSlice = lists.listToSlice;
const copyString = value_mod.copyString;
const optionalRange = support.optionalRange;
const tagPredicate = support.tagPredicate;
const ownedString = value_mod.ownedString;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("symbol?", tagPredicate(.symbol));
    try vm.defineBuiltin("symbol=?", builtinSymbolEq);
    try vm.defineBuiltin("symbol->string", builtinSymbolToString);
    try vm.defineBuiltin("string->symbol", builtinStringToSymbol);
    try vm.defineBuiltin("number->string", builtinNumberToString);
    try vm.defineBuiltin("string->number", builtinStringToNumber);
    try vm.defineBuiltin("string?", tagPredicate(.string));
    try vm.defineBuiltin("make-string", builtinMakeString);
    try vm.defineBuiltin("string", builtinString);
    try vm.defineBuiltin("string-length", builtinStringLength);
    try vm.defineBuiltin("string-ref", builtinStringRef);
    try vm.defineBuiltin("string-set!", builtinStringSet);
    try vm.defineBuiltin("string=?", builtinStringEq);
    try vm.defineBuiltin("string<?", builtinStringLt);
    try vm.defineBuiltin("string<=?", builtinStringLte);
    try vm.defineBuiltin("string>?", builtinStringGt);
    try vm.defineBuiltin("string>=?", builtinStringGte);
    try vm.defineBuiltin("string-ci=?", builtinStringCiEq);
    try vm.defineBuiltin("string-ci<?", builtinStringCiLt);
    try vm.defineBuiltin("string-ci<=?", builtinStringCiLte);
    try vm.defineBuiltin("string-ci>?", builtinStringCiGt);
    try vm.defineBuiltin("string-ci>=?", builtinStringCiGte);
    try vm.defineBuiltin("substring", builtinSubstring);
    try vm.defineBuiltin("string-append", builtinStringAppend);
    try vm.defineBuiltin("string->list", builtinStringToList);
    try vm.defineBuiltin("list->string", builtinListToString);
    try vm.defineBuiltin("string-copy", builtinStringCopy);
    try vm.defineBuiltin("string-copy!", builtinStringCopySet);
    try vm.defineBuiltin("string-fill!", builtinStringFill);
    try vm.defineBuiltin("string-map", builtinStringMap);
    try vm.defineBuiltin("string-for-each", builtinStringForEach);
    try vm.defineBuiltin("string-upcase", builtinStringUpcase);
    try vm.defineBuiltin("string-downcase", builtinStringDowncase);
    try vm.defineBuiltin("string-foldcase", builtinStringFoldcase);
    try vm.defineBuiltin("char?", tagPredicate(.char));
    try vm.defineBuiltin("char=?", builtinCharEq);
    try vm.defineBuiltin("char<?", builtinCharLt);
    try vm.defineBuiltin("char<=?", builtinCharLte);
    try vm.defineBuiltin("char>?", builtinCharGt);
    try vm.defineBuiltin("char>=?", builtinCharGte);
    try vm.defineBuiltin("char-ci=?", builtinCharCiEq);
    try vm.defineBuiltin("char-ci<?", builtinCharCiLt);
    try vm.defineBuiltin("char-ci<=?", builtinCharCiLte);
    try vm.defineBuiltin("char-ci>?", builtinCharCiGt);
    try vm.defineBuiltin("char-ci>=?", builtinCharCiGte);
    try vm.defineBuiltin("char-alphabetic?", builtinCharAlphabetic);
    try vm.defineBuiltin("char-numeric?", builtinCharNumeric);
    try vm.defineBuiltin("char-whitespace?", builtinCharWhitespace);
    try vm.defineBuiltin("char-upper-case?", builtinCharUpper);
    try vm.defineBuiltin("char-lower-case?", builtinCharLower);
    try vm.defineBuiltin("digit-value", builtinDigitValue);
    try vm.defineBuiltin("char-upcase", builtinCharUpcase);
    try vm.defineBuiltin("char-downcase", builtinCharDowncase);
    try vm.defineBuiltin("char-foldcase", builtinCharFoldcase);
    try vm.defineBuiltin("char->integer", builtinCharToInteger);
    try vm.defineBuiltin("integer->char", builtinIntegerToChar);
}

fn builtinSymbolToString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .symbol) return error.TypeMismatch;
    return copyString(vm.allocator, args[0].symbol);
}

fn builtinSymbolEq(_: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    if (args[0] != .symbol) return error.TypeMismatch;
    const first = args[0].symbol;
    for (args[1..]) |arg| {
        if (arg != .symbol) return error.TypeMismatch;
        if (!std.mem.eql(u8, first, arg.symbol)) return .{ .boolean = false };
    }
    return .{ .boolean = true };
}

fn builtinStringToSymbol(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    return .{ .symbol = args[0].string.bytes };
}

fn builtinNumberToString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const radix = if (args.len == 2) try expectInteger(args[1]) else 10;
    if (radix < 2 or radix > 16) return error.TypeMismatch;

    return switch (args[0]) {
        .integer => |value| ownedString(vm.allocator, try integerToString(vm.allocator, value, @intCast(radix))),
        .big_integer => |value| {
            const text = value.toString(vm.allocator, @intCast(radix), .lower) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return error.TypeMismatch,
            };
            return ownedString(vm.allocator, text);
        },
        .rational => |value| ownedString(vm.allocator, try rationalToString(vm.allocator, value, @intCast(radix))),
        .real => |value| {
            if (radix != 10) return error.TypeMismatch;
            return ownedString(vm.allocator, try realToString(vm.allocator, value));
        },
        else => error.TypeMismatch,
    };
}

fn builtinStringToNumber(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2 or args[0] != .string) return error.TypeMismatch;
    const radix = if (args.len == 2) try expectInteger(args[1]) else 10;
    if (radix < 2 or radix > 16) return error.TypeMismatch;
    const text = args[0].string.bytes;
    if (radix == 10) {
        if (std.mem.eql(u8, text, "+inf.0")) return .{ .real = std.math.inf(f64) };
        if (std.mem.eql(u8, text, "-inf.0")) return .{ .real = -std.math.inf(f64) };
        if (std.mem.eql(u8, text, "+nan.0") or std.mem.eql(u8, text, "-nan.0")) return .{ .real = std.math.nan(f64) };
    }
    if (radix == 10 and std.mem.indexOfAny(u8, text, ".eE") != null) {
        const value = std.fmt.parseFloat(f64, text) catch return .{ .boolean = false };
        return .{ .real = value };
    }
    if (std.mem.indexOfScalar(u8, text, '/')) |slash| {
        if (slash == 0 or slash + 1 >= text.len) return .{ .boolean = false };
        if (std.mem.indexOfScalarPos(u8, text, slash + 1, '/') != null) return .{ .boolean = false };
        const numerator = std.fmt.parseInt(i64, text[0..slash], @intCast(radix)) catch return .{ .boolean = false };
        const denominator = std.fmt.parseInt(i64, text[slash + 1 ..], @intCast(radix)) catch return .{ .boolean = false };
        const rational = Rational.init(numerator, denominator) catch return .{ .boolean = false };
        if (rational.asInteger()) |integer| return .{ .integer = integer };
        return .{ .rational = rational };
    }
    const value = std.fmt.parseInt(i64, text, @intCast(radix)) catch {
        return bigint_mod.parse(vm.allocator, text, @intCast(radix)) catch .{ .boolean = false };
    };
    return .{ .integer = value };
}

fn realToString(allocator: std.mem.Allocator, value: f64) Error![]u8 {
    return realfmt.alloc(allocator, value);
}

fn integerToString(allocator: std.mem.Allocator, value: i64, radix: u8) Error![]u8 {
    const digits = "0123456789abcdef";
    var buffer: [66]u8 = undefined;
    var index = buffer.len;

    var magnitude: u64 = if (value < 0)
        @as(u64, @intCast(-(value + 1))) + 1
    else
        @intCast(value);

    if (magnitude == 0) {
        index -= 1;
        buffer[index] = '0';
    } else {
        while (magnitude != 0) {
            const digit: usize = @intCast(magnitude % radix);
            magnitude /= radix;
            index -= 1;
            buffer[index] = digits[digit];
        }
    }

    if (value < 0) {
        index -= 1;
        buffer[index] = '-';
    }

    return allocator.dupe(u8, buffer[index..]);
}

fn rationalToString(allocator: std.mem.Allocator, value: Rational, radix: u8) Error![]u8 {
    const numerator = try integerToString(allocator, value.numerator, radix);
    defer allocator.free(numerator);
    const denominator = try integerToString(allocator, value.denominator, radix);
    defer allocator.free(denominator);

    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(allocator, numerator);
    try out.append(allocator, '/');
    try out.appendSlice(allocator, denominator);
    return out.toOwnedSlice(allocator);
}

fn builtinMakeString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const len = try expectIndex(args[0]);
    const fill = if (args.len == 2) try expectChar(args[1]) else 0;
    var out: std.ArrayList(u8) = .empty;
    for (0..len) |_| try utf8.appendCodepoint(vm.allocator, &out, fill);
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn builtinString(vm: *Vm, args: []const Value) Error!Value {
    var out: std.ArrayList(u8) = .empty;
    for (args) |arg| {
        try utf8.appendCodepoint(vm.allocator, &out, try expectChar(arg));
    }
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn builtinStringLength(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    return .{ .integer = @intCast(utf8.countCodepoints(args[0].string.bytes)) };
}

fn builtinStringRef(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .string) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    return .{ .char = utf8.nthCodepoint(args[0].string.bytes, index) orelse return error.IndexOutOfBounds };
}

fn builtinStringSet(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 3 or args[0] != .string) return error.TypeMismatch;
    const index = try expectIndex(args[1]);
    const string = args[0].string;
    const range = utf8.byteRangeForCharRange(string.bytes, index, index + 1) orelse return error.IndexOutOfBounds;
    var replacement: std.ArrayList(u8) = .empty;
    try utf8.appendCodepoint(vm.allocator, &replacement, try expectChar(args[2]));
    try replaceStringByteRange(vm, string, range, replacement.items);
    return .nil;
}

fn compareStrings(args: []const Value, comptime accept: fn (std.math.Order) bool) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    if (args[0] != .string) return error.TypeMismatch;
    var previous = args[0].string.bytes;
    for (args[1..]) |arg| {
        if (arg != .string) return error.TypeMismatch;
        const order = std.mem.order(u8, previous, arg.string.bytes);
        if (!accept(order)) return .{ .boolean = false };
        previous = arg.string.bytes;
    }
    return .{ .boolean = true };
}

fn builtinStringEq(_: *Vm, args: []const Value) Error!Value {
    return compareStrings(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .eq;
        }
    }.accept);
}

fn builtinStringLt(_: *Vm, args: []const Value) Error!Value {
    return compareStrings(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .lt;
        }
    }.accept);
}

fn builtinStringLte(_: *Vm, args: []const Value) Error!Value {
    return compareStrings(args, struct {
        fn accept(order: std.math.Order) bool {
            return order != .gt;
        }
    }.accept);
}

fn builtinStringGt(_: *Vm, args: []const Value) Error!Value {
    return compareStrings(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .gt;
        }
    }.accept);
}

fn builtinStringGte(_: *Vm, args: []const Value) Error!Value {
    return compareStrings(args, struct {
        fn accept(order: std.math.Order) bool {
            return order != .lt;
        }
    }.accept);
}

fn compareStringsFolded(args: []const Value, comptime accept: fn (std.math.Order) bool) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    if (args[0] != .string) return error.TypeMismatch;
    var previous = args[0].string.bytes;
    for (args[1..]) |arg| {
        if (arg != .string) return error.TypeMismatch;
        const order = foldedStringOrder(previous, arg.string.bytes);
        if (!accept(order)) return .{ .boolean = false };
        previous = arg.string.bytes;
    }
    return .{ .boolean = true };
}

fn builtinStringCiEq(_: *Vm, args: []const Value) Error!Value {
    return compareStringsFolded(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .eq;
        }
    }.accept);
}

fn builtinStringCiLt(_: *Vm, args: []const Value) Error!Value {
    return compareStringsFolded(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .lt;
        }
    }.accept);
}

fn builtinStringCiLte(_: *Vm, args: []const Value) Error!Value {
    return compareStringsFolded(args, struct {
        fn accept(order: std.math.Order) bool {
            return order != .gt;
        }
    }.accept);
}

fn builtinStringCiGt(_: *Vm, args: []const Value) Error!Value {
    return compareStringsFolded(args, struct {
        fn accept(order: std.math.Order) bool {
            return order == .gt;
        }
    }.accept);
}

fn builtinStringCiGte(_: *Vm, args: []const Value) Error!Value {
    return compareStringsFolded(args, struct {
        fn accept(order: std.math.Order) bool {
            return order != .lt;
        }
    }.accept);
}

fn foldedStringOrder(lhs: []const u8, rhs: []const u8) std.math.Order {
    var lhs_index: usize = 0;
    var rhs_index: usize = 0;
    while (lhs_index < lhs.len and rhs_index < rhs.len) {
        const left = unicode.fold(utf8.nextCodepoint(lhs, &lhs_index));
        const right = unicode.fold(utf8.nextCodepoint(rhs, &rhs_index));
        if (left < right) return .lt;
        if (left > right) return .gt;
    }
    if (lhs_index == lhs.len and rhs_index == rhs.len) return .eq;
    return if (lhs_index == lhs.len) .lt else .gt;
}

fn builtinSubstring(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 3 or args[0] != .string) return error.TypeMismatch;
    const start = try expectIndex(args[1]);
    const end = try expectIndex(args[2]);
    const text = args[0].string.bytes;
    const range = utf8.byteRangeForCharRange(text, start, end) orelse return error.IndexOutOfBounds;
    return copyString(vm.allocator, text[range.start..range.end]);
}

fn builtinStringAppend(vm: *Vm, args: []const Value) Error!Value {
    var out: std.ArrayList(u8) = .empty;
    for (args) |arg| {
        if (arg != .string) return error.TypeMismatch;
        try out.appendSlice(vm.allocator, arg.string.bytes);
    }
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn builtinStringToList(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .string) return error.TypeMismatch;
    const text = args[0].string.bytes;
    const char_count = utf8.countCodepoints(text);
    const range = try optionalRange(args, char_count, 1);
    const out = try vm.allocator.alloc(Value, range.end - range.start);
    var byte_index = utf8.byteIndexForCharIndex(text, range.start) orelse return error.IndexOutOfBounds;
    for (out) |*dest| {
        dest.* = .{ .char = utf8.nextCodepoint(text, &byte_index) };
    }
    return listFromSlice(vm.allocator, out);
}

fn builtinListToString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const items = try listToSlice(vm.allocator, args[0]);
    var out: std.ArrayList(u8) = .empty;
    for (items) |item| {
        try utf8.appendCodepoint(vm.allocator, &out, try expectChar(item));
    }
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn builtinStringCopy(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args[0] != .string) return error.TypeMismatch;
    const text = args[0].string.bytes;
    const range = try optionalRange(args, utf8.countCodepoints(text), 1);
    const bytes = utf8.byteRangeForCharRange(text, range.start, range.end) orelse return error.IndexOutOfBounds;
    return copyString(vm.allocator, text[bytes.start..bytes.end]);
}

fn builtinStringCopySet(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 3 or args[0] != .string or args[2] != .string) return error.TypeMismatch;
    if (args.len > 5) return error.ArityMismatch;
    const at = try expectIndex(args[1]);
    const dest = args[0].string;
    const source = args[2].string.bytes;
    const source_range = try optionalRange(args, utf8.countCodepoints(source), 3);
    const source_bytes = utf8.byteRangeForCharRange(source, source_range.start, source_range.end) orelse return error.IndexOutOfBounds;
    const dest_bytes = utf8.byteRangeForCharRange(dest.bytes, at, at + (source_range.end - source_range.start)) orelse return error.IndexOutOfBounds;
    const tmp = try vm.allocator.dupe(u8, source[source_bytes.start..source_bytes.end]);
    try replaceStringByteRange(vm, dest, dest_bytes, tmp);
    return .nil;
}

fn builtinStringFill(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2 or args[0] != .string) return error.TypeMismatch;
    const fill = try expectChar(args[1]);
    const text = args[0].string.bytes;
    const range = try optionalRange(args, utf8.countCodepoints(text), 2);
    const bytes = utf8.byteRangeForCharRange(text, range.start, range.end) orelse return error.IndexOutOfBounds;
    var replacement: std.ArrayList(u8) = .empty;
    for (0..range.end - range.start) |_| try utf8.appendCodepoint(vm.allocator, &replacement, fill);
    try replaceStringByteRange(vm, args[0].string, bytes, replacement.items);
    return .nil;
}

fn builtinStringMap(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    if (args[1] != .string) return error.TypeMismatch;
    var len = utf8.countCodepoints(args[1].string.bytes);
    for (args[2..]) |arg| {
        if (arg != .string) return error.TypeMismatch;
        len = @min(len, utf8.countCodepoints(arg.string.bytes));
    }

    var out: std.ArrayList(u8) = .empty;
    const indexes = try vm.allocator.alloc(usize, args.len - 1);
    @memset(indexes, 0);
    for (0..len) |_| {
        const call_args = try vm.allocator.alloc(Value, args.len - 1);
        for (args[1..], call_args, indexes) |string, *call_arg, *byte_index| {
            call_arg.* = .{ .char = utf8.nextCodepoint(string.string.bytes, byte_index) };
        }
        try utf8.appendCodepoint(vm.allocator, &out, try expectChar(try vm.apply(args[0], call_args)));
    }
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn builtinStringForEach(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2) return error.ArityMismatch;
    if (args[1] != .string) return error.TypeMismatch;
    var len = utf8.countCodepoints(args[1].string.bytes);
    for (args[2..]) |arg| {
        if (arg != .string) return error.TypeMismatch;
        len = @min(len, utf8.countCodepoints(arg.string.bytes));
    }

    const indexes = try vm.allocator.alloc(usize, args.len - 1);
    @memset(indexes, 0);
    for (0..len) |_| {
        const call_args = try vm.allocator.alloc(Value, args.len - 1);
        for (args[1..], call_args, indexes) |string, *call_arg, *byte_index| {
            call_arg.* = .{ .char = utf8.nextCodepoint(string.string.bytes, byte_index) };
        }
        _ = try vm.apply(args[0], call_args);
    }
    return .nil;
}

const CaseMode = enum { upper, lower, fold };

fn builtinStringUpcase(vm: *Vm, args: []const Value) Error!Value {
    return mapStringCase(vm, args, .upper);
}

fn builtinStringDowncase(vm: *Vm, args: []const Value) Error!Value {
    return mapStringCase(vm, args, .lower);
}

fn builtinStringFoldcase(vm: *Vm, args: []const Value) Error!Value {
    return mapStringCase(vm, args, .fold);
}

fn mapStringCase(vm: *Vm, args: []const Value, mode: CaseMode) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const text = args[0].string.bytes;
    var out: std.ArrayList(u8) = .empty;
    var index: usize = 0;
    while (index < text.len) {
        try appendCaseMapped(vm.allocator, &out, utf8.nextCodepoint(text, &index), mode);
    }
    return ownedString(vm.allocator, try out.toOwnedSlice(vm.allocator));
}

fn expectChar(value: Value) Error!u21 {
    if (value != .char) return error.TypeMismatch;
    return value.char;
}

fn replaceStringByteRange(vm: *Vm, string: *value_mod.String, range: utf8.Range, replacement: []const u8) Error!void {
    if (replacement.len == range.end - range.start) {
        @memcpy(string.bytes[range.start..range.end], replacement);
        return;
    }

    const old = string.bytes;
    const out = try vm.allocator.alloc(u8, old.len - (range.end - range.start) + replacement.len);
    @memcpy(out[0..range.start], old[0..range.start]);
    @memcpy(out[range.start .. range.start + replacement.len], replacement);
    @memcpy(out[range.start + replacement.len ..], old[range.end..]);
    string.bytes = out;
}

fn appendCaseMapped(allocator: std.mem.Allocator, out: *std.ArrayList(u8), ch: u21, mode: CaseMode) Error!void {
    switch (mode) {
        .upper => {
            if (ch == 0x00df) {
                try out.appendSlice(allocator, "SS");
                return;
            }
            if (ch == 0x01f0) {
                try out.append(allocator, 'J');
                try utf8.appendCodepoint(allocator, out, 0x030c);
                return;
            }
            try utf8.appendCodepoint(allocator, out, unicode.upper(ch));
        },
        .lower => {
            if (ch == 0x0130) {
                try out.append(allocator, 'i');
                try utf8.appendCodepoint(allocator, out, 0x0307);
                return;
            }
            try utf8.appendCodepoint(allocator, out, unicode.lower(ch));
        },
        .fold => {
            if (ch == 0x00df) {
                try out.appendSlice(allocator, "ss");
                return;
            }
            if (ch == 0x017f) {
                try out.append(allocator, 's');
                return;
            }
            if (ch == 0x0130) {
                try out.append(allocator, 'i');
                try utf8.appendCodepoint(allocator, out, 0x0307);
                return;
            }
            try utf8.appendCodepoint(allocator, out, unicode.fold(ch));
        },
    }
}

fn compareChars(args: []const Value, comptime fold: bool, comptime compare: fn (u21, u21) bool) Error!Value {
    if (args.len < 2) return .{ .boolean = true };
    var previous = try expectChar(args[0]);
    if (fold) previous = unicode.fold(previous);
    for (args[1..]) |arg| {
        var current = try expectChar(arg);
        if (fold) current = unicode.fold(current);
        if (!compare(previous, current)) return .{ .boolean = false };
        previous = current;
    }
    return .{ .boolean = true };
}

fn builtinCharEq(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, false, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs == rhs;
        }
    }.compare);
}

fn builtinCharLt(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, false, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs < rhs;
        }
    }.compare);
}

fn builtinCharLte(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, false, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs <= rhs;
        }
    }.compare);
}

fn builtinCharGt(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, false, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs > rhs;
        }
    }.compare);
}

fn builtinCharGte(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, false, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs >= rhs;
        }
    }.compare);
}

fn builtinCharCiEq(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, true, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs == rhs;
        }
    }.compare);
}

fn builtinCharCiLt(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, true, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs < rhs;
        }
    }.compare);
}

fn builtinCharCiLte(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, true, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs <= rhs;
        }
    }.compare);
}

fn builtinCharCiGt(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, true, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs > rhs;
        }
    }.compare);
}

fn builtinCharCiGte(_: *Vm, args: []const Value) Error!Value {
    return compareChars(args, true, struct {
        fn compare(lhs: u21, rhs: u21) bool {
            return lhs >= rhs;
        }
    }.compare);
}

fn builtinCharAlphabetic(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .boolean = unicode.isAlphabetic(ch) };
}

fn builtinCharNumeric(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .boolean = unicode.digitValue(ch) != null };
}

fn builtinCharWhitespace(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .boolean = unicode.isWhitespace(ch) };
}

fn builtinCharUpper(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .boolean = unicode.isUpper(ch) };
}

fn builtinCharLower(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .boolean = unicode.isLower(ch) };
}

fn builtinDigitValue(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    if (unicode.digitValue(ch)) |digit| return .{ .integer = digit };
    return .{ .boolean = false };
}

fn builtinCharUpcase(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .char = unicode.upper(ch) };
}

fn builtinCharDowncase(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .char = unicode.lower(ch) };
}

fn builtinCharFoldcase(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const ch = try expectChar(args[0]);
    return .{ .char = unicode.fold(ch) };
}

fn builtinCharToInteger(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .char) return error.TypeMismatch;
    return .{ .integer = @intCast(args[0].char) };
}

fn builtinIntegerToChar(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    const value = try expectInteger(args[0]);
    if (value < 0) return error.TypeMismatch;
    return .{ .char = @intCast(value) };
}
