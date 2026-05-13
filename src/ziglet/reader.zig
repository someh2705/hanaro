const std = @import("std");
const bigint_mod = @import("bigint.zig");
const complex_mod = @import("complex.zig");
const rational_mod = @import("rational.zig");
const value_mod = @import("value.zig");

const Pair = value_mod.Pair;
const Rational = rational_mod.Rational;
const Value = value_mod.Value;

pub const Error = std.mem.Allocator.Error || error{
    InvalidCharLiteral,
    InvalidNumber,
    InvalidStringEscape,
    TrailingInput,
    UnterminatedBlockComment,
    UnexpectedEof,
    UnexpectedToken,
};

pub fn readOne(allocator: std.mem.Allocator, source: []const u8) Error!Value {
    var state = State.init(allocator, source);
    defer state.deinit();
    const value = try state.readValue();
    try state.skipIgnored();
    if (!state.isEof()) return error.TrailingInput;
    return value;
}

pub fn readAll(allocator: std.mem.Allocator, source: []const u8) Error![]const Value {
    var state = State.init(allocator, source);
    defer state.deinit();
    var values: std.ArrayList(Value) = .empty;
    while (true) {
        try state.skipIgnored();
        if (state.isEof()) break;
        try values.append(allocator, try state.readValue());
    }
    return values.toOwnedSlice(allocator);
}

pub const Next = struct {
    value: Value,
    next_index: usize,
};

pub fn readNext(allocator: std.mem.Allocator, source: []const u8, start_index: usize) Error!?Next {
    var state = State.init(allocator, source);
    defer state.deinit();
    state.index = start_index;
    try state.skipIgnored();
    if (state.isEof()) return null;
    const value = try state.readValue();
    return .{ .value = value, .next_index = state.index };
}

const State = struct {
    allocator: std.mem.Allocator,
    source: []const u8,
    index: usize = 0,
    fold_case: bool = false,
    labels: std.AutoHashMap(usize, Value),

    fn init(allocator: std.mem.Allocator, source: []const u8) State {
        return .{
            .allocator = allocator,
            .source = source,
            .labels = std.AutoHashMap(usize, Value).init(allocator),
        };
    }

    fn deinit(self: *State) void {
        self.labels.deinit();
    }

    fn isEof(self: State) bool {
        return self.index >= self.source.len;
    }

    fn peek(self: State) ?u8 {
        if (self.index >= self.source.len) return null;
        return self.source[self.index];
    }

    fn peekAt(self: State, offset: usize) ?u8 {
        const target = self.index + offset;
        if (target >= self.source.len) return null;
        return self.source[target];
    }

    fn advance(self: *State) ?u8 {
        const ch = self.peek() orelse return null;
        self.index += 1;
        return ch;
    }

    fn skipIgnored(self: *State) Error!void {
        while (self.peek()) |ch| {
            if (std.ascii.isWhitespace(ch)) {
                _ = self.advance();
                continue;
            }
            if (try self.skipDirective()) continue;
            if (ch == ';') {
                while (self.peek()) |comment_ch| {
                    _ = self.advance();
                    if (comment_ch == '\n') break;
                }
                continue;
            }
            if (ch == '#' and self.peekAt(1) == '|') {
                self.index += 2;
                try self.skipBlockComment();
                continue;
            }
            if (ch == '#' and self.peekAt(1) == ';') {
                self.index += 2;
                _ = try self.readValue();
                continue;
            }
            break;
        }
    }

    fn skipDirective(self: *State) Error!bool {
        if (self.peek() != '#' or self.peekAt(1) != '!') return false;
        if (self.consumeDirective("#!fold-case")) {
            self.fold_case = true;
            return true;
        }
        if (self.consumeDirective("#!no-fold-case")) {
            self.fold_case = false;
            return true;
        }
        return error.UnexpectedToken;
    }

    fn consumeDirective(self: *State, directive: []const u8) bool {
        if (!std.mem.startsWith(u8, self.source[self.index..], directive)) return false;
        const end = self.index + directive.len;
        if (end < self.source.len and !isDelimiter(self.source[end])) return false;
        self.index = end;
        return true;
    }

    fn skipBlockComment(self: *State) Error!void {
        var depth: usize = 1;
        while (self.peek()) |ch| {
            if (ch == '#' and self.peekAt(1) == '|') {
                self.index += 2;
                depth += 1;
                continue;
            }
            if (ch == '|' and self.peekAt(1) == '#') {
                self.index += 2;
                depth -= 1;
                if (depth == 0) return;
                continue;
            }
            _ = self.advance();
        }
        return error.UnterminatedBlockComment;
    }

    fn readValue(self: *State) Error!Value {
        try self.skipIgnored();
        const ch = self.advance() orelse return error.UnexpectedEof;
        return switch (ch) {
            '(' => self.readList(),
            '\'' => self.readQuote(),
            '`' => self.readPrefixed("quasiquote"),
            ',' => self.readComma(),
            '"' => self.readString(),
            '#' => self.readHash(),
            '|' => self.readEscapedSymbol(),
            else => if (isAtomStart(ch)) self.readAtom(ch) else error.UnexpectedToken,
        };
    }

    fn readList(self: *State) Error!Value {
        return self.readListWithLabel(null);
    }

    fn readListWithLabel(self: *State, label: ?usize) Error!Value {
        var placeholder: ?*Pair = null;
        if (label) |id| {
            const pair = try self.allocator.create(Pair);
            pair.* = .{ .car = .nil, .cdr = .nil };
            try self.labels.put(id, .{ .pair = pair });
            placeholder = pair;
        }

        var head: ?*Pair = null;
        var tail: ?*Pair = null;
        var used_placeholder = false;
        while (true) {
            try self.skipIgnored();
            const ch = self.peek() orelse return error.UnexpectedEof;
            if (ch == ')') {
                _ = self.advance();
                if (head) |pair| return .{ .pair = pair };
                if (label) |id| try self.labels.put(id, .nil);
                return .nil;
            }
            if (ch == '.' and (self.peekAt(1) == null or isDelimiter(self.peekAt(1).?))) {
                if (tail == null) return error.UnexpectedToken;
                _ = self.advance();
                const tail_value = try self.readValue();
                try self.skipIgnored();
                if (self.advance() != ')') return error.UnexpectedToken;
                tail.?.cdr = tail_value;
                return .{ .pair = head.? };
            }

            const item = try self.readValue();
            const pair = if (!used_placeholder and placeholder != null) blk: {
                used_placeholder = true;
                break :blk placeholder.?;
            } else try self.allocator.create(Pair);
            pair.* = .{ .car = item, .cdr = .nil };

            if (head == null) {
                head = pair;
            } else {
                tail.?.cdr = .{ .pair = pair };
            }
            tail = pair;
        }
    }

    fn readQuote(self: *State) Error!Value {
        return self.readPrefixed("quote");
    }

    fn readComma(self: *State) Error!Value {
        if (self.peek() == '@') {
            _ = self.advance();
            return self.readPrefixed("unquote-splicing");
        }
        return self.readPrefixed("unquote");
    }

    fn readPrefixed(self: *State, name: []const u8) Error!Value {
        const quoted = try self.readValue();
        return listFromSlice(self.allocator, &.{
            .{ .symbol = name },
            quoted,
        });
    }

    fn readString(self: *State) Error!Value {
        var out: std.ArrayList(u8) = .empty;
        while (true) {
            const ch = self.advance() orelse return error.UnexpectedEof;
            if (ch == '"') return value_mod.ownedString(self.allocator, try out.toOwnedSlice(self.allocator));
            if (ch == '\\') {
                const escaped = self.advance() orelse return error.UnexpectedEof;
                if (escaped == 'x') {
                    const codepoint = try self.readHexScalarUntilSemicolon();
                    var buffer: [4]u8 = undefined;
                    const len = std.unicode.utf8Encode(codepoint, &buffer) catch return error.InvalidStringEscape;
                    try out.appendSlice(self.allocator, buffer[0..len]);
                } else if (try self.skipStringLineContinuation(escaped)) {
                    continue;
                } else {
                    try out.append(self.allocator, switch (escaped) {
                        'a' => 7,
                        'b' => 8,
                        'n' => '\n',
                        'r' => '\r',
                        't' => '\t',
                        '"' => '"',
                        '|' => '|',
                        '\\' => '\\',
                        else => return error.InvalidStringEscape,
                    });
                }
            } else {
                try out.append(self.allocator, ch);
            }
        }
    }

    fn skipStringLineContinuation(self: *State, escaped: u8) Error!bool {
        switch (escaped) {
            '\n' => {
                self.skipIntralineWhitespace();
                return true;
            },
            '\r' => {
                if (self.peek() == '\n') _ = self.advance();
                self.skipIntralineWhitespace();
                return true;
            },
            ' ', '\t' => {
                self.skipIntralineWhitespace();
                const newline = self.advance() orelse return error.UnexpectedEof;
                switch (newline) {
                    '\n' => {},
                    '\r' => {
                        if (self.peek() == '\n') _ = self.advance();
                    },
                    else => return error.InvalidStringEscape,
                }
                self.skipIntralineWhitespace();
                return true;
            },
            else => return false,
        }
    }

    fn skipIntralineWhitespace(self: *State) void {
        while (self.peek()) |ch| {
            if (ch != ' ' and ch != '\t') return;
            _ = self.advance();
        }
    }

    fn readHash(self: *State) Error!Value {
        const ch = self.advance() orelse return error.UnexpectedEof;
        return switch (ch) {
            't', 'f' => self.readBoolean(ch),
            '\\' => self.readChar(),
            '(' => self.readVector(null),
            'u' => self.readBytevector(),
            'x', 'X' => self.readNumberWithPrefixes(.{ .base = 16 }),
            'd', 'D' => self.readNumberWithPrefixes(.{ .base = 10 }),
            'o', 'O' => self.readNumberWithPrefixes(.{ .base = 8 }),
            'b', 'B' => self.readNumberWithPrefixes(.{ .base = 2 }),
            'e', 'E' => self.readNumberWithPrefixes(.{ .exactness = .exact }),
            'i', 'I' => self.readNumberWithPrefixes(.{ .exactness = .inexact }),
            else => if (std.ascii.isDigit(ch)) self.readLabel(ch) else error.UnexpectedToken,
        };
    }

    fn readNumberWithPrefixes(self: *State, initial: NumberSyntax) Error!Value {
        var syntax = initial;
        while (self.peek() == '#') {
            _ = self.advance();
            const prefix = self.advance() orelse return error.UnexpectedEof;
            switch (prefix) {
                'x', 'X' => syntax.base = 16,
                'd', 'D' => syntax.base = 10,
                'o', 'O' => syntax.base = 8,
                'b', 'B' => syntax.base = 2,
                'e', 'E' => syntax.exactness = .exact,
                'i', 'I' => syntax.exactness = .inexact,
                else => return error.InvalidNumber,
            }
        }
        return parseNumberToken(self.allocator, try self.readTokenFromCurrent(), syntax);
    }

    fn readLabel(self: *State, first: u8) Error!Value {
        var label: usize = first - '0';
        while (self.peek()) |ch| {
            if (!std.ascii.isDigit(ch)) break;
            label = label * 10 + (ch - '0');
            _ = self.advance();
        }

        const suffix = self.advance() orelse return error.UnexpectedEof;
        return switch (suffix) {
            '#' => self.labels.get(label) orelse error.UnexpectedToken,
            '=' => self.readLabelDefinition(label),
            else => error.UnexpectedToken,
        };
    }

    fn readLabelDefinition(self: *State, label: usize) Error!Value {
        if (self.peek() == '(') {
            _ = self.advance();
            return self.readListWithLabel(label);
        }
        if (self.peek() == '#' and self.peekAt(1) == '(') {
            self.index += 2;
            return self.readVector(label);
        }
        const value = try self.readValue();
        try self.labels.put(label, value);
        return value;
    }

    fn readBoolean(self: *State, first: u8) Error!Value {
        const rest = self.readTokenRemainder();
        if (first == 't' and (rest.len == 0 or std.mem.eql(u8, rest, "rue"))) {
            return .{ .boolean = true };
        }
        if (first == 'f' and (rest.len == 0 or std.mem.eql(u8, rest, "alse"))) {
            return .{ .boolean = false };
        }
        return error.UnexpectedToken;
    }

    fn readChar(self: *State) Error!Value {
        const token = try self.readTokenFromCurrent();
        if (std.mem.eql(u8, token, "space")) return .{ .char = ' ' };
        if (std.mem.eql(u8, token, "newline")) return .{ .char = '\n' };
        if (std.mem.eql(u8, token, "tab")) return .{ .char = '\t' };
        if (std.mem.eql(u8, token, "return")) return .{ .char = '\r' };
        if (std.mem.eql(u8, token, "null")) return .{ .char = 0 };
        if (std.mem.eql(u8, token, "alarm")) return .{ .char = 7 };
        if (std.mem.eql(u8, token, "backspace")) return .{ .char = 8 };
        if (std.mem.eql(u8, token, "escape")) return .{ .char = 27 };
        if (std.mem.eql(u8, token, "delete")) return .{ .char = 127 };
        if (std.mem.startsWith(u8, token, "x") and token.len > 1) {
            const codepoint = std.fmt.parseInt(u21, token[1..], 16) catch return error.InvalidCharLiteral;
            return .{ .char = codepoint };
        }
        if (token.len == 1) return .{ .char = token[0] };
        const codepoint = std.unicode.utf8Decode(token) catch return error.InvalidCharLiteral;
        return .{ .char = codepoint };
    }

    fn readVector(self: *State, label: ?usize) Error!Value {
        const vector = try self.allocator.create(value_mod.Vector);
        vector.* = .{ .items = &.{} };
        if (label) |id| try self.labels.put(id, .{ .vector = vector });

        var values: std.ArrayList(Value) = .empty;
        while (true) {
            try self.skipIgnored();
            const ch = self.peek() orelse return error.UnexpectedEof;
            if (ch == ')') {
                _ = self.advance();
                vector.items = try values.toOwnedSlice(self.allocator);
                return .{ .vector = vector };
            }
            try values.append(self.allocator, try self.readValue());
        }
    }

    fn readBytevector(self: *State) Error!Value {
        if (self.advance() != '8') return error.UnexpectedToken;
        try self.skipIgnored();
        if (self.advance() != '(') return error.UnexpectedToken;

        var bytes: std.ArrayList(u8) = .empty;
        while (true) {
            try self.skipIgnored();
            const ch = self.peek() orelse return error.UnexpectedEof;
            if (ch == ')') {
                _ = self.advance();
                return .{ .bytevector = try bytes.toOwnedSlice(self.allocator) };
            }
            const value = try self.readValue();
            if (value != .integer or value.integer < 0 or value.integer > 255) return error.InvalidNumber;
            try bytes.append(self.allocator, @intCast(value.integer));
        }
    }

    fn readAtom(self: *State, first: u8) Error!Value {
        const start = self.index - 1;
        while (self.peek()) |ch| {
            if (isDelimiter(ch)) break;
            self.index += 1;
        }
        const token = self.source[start..self.index];
        if (readSpecialReal(token)) |real| return .{ .real = real };
        if (std.mem.eql(u8, token, ".")) return error.UnexpectedToken;
        if (looksLikeNumber(token, first)) {
            return parseNumberToken(self.allocator, token, .{});
        }
        if (!self.fold_case) return .{ .symbol = try self.allocator.dupe(u8, token) };
        const symbol = try self.allocator.dupe(u8, token);
        for (symbol) |*ch| ch.* = std.ascii.toLower(ch.*);
        return .{ .symbol = symbol };
    }

    fn readEscapedSymbol(self: *State) Error!Value {
        var out: std.ArrayList(u8) = .empty;
        while (true) {
            const ch = self.advance() orelse return error.UnexpectedEof;
            if (ch == '|') return .{ .symbol = try out.toOwnedSlice(self.allocator) };
            if (ch == '\\') {
                const escaped = self.advance() orelse return error.UnexpectedEof;
                if (escaped == 'x') {
                    const codepoint = try self.readHexScalarUntilSemicolon();
                    var buffer: [4]u8 = undefined;
                    const len = std.unicode.utf8Encode(codepoint, &buffer) catch return error.InvalidCharLiteral;
                    try out.appendSlice(self.allocator, buffer[0..len]);
                } else {
                    try out.append(self.allocator, escaped);
                }
            } else {
                try out.append(self.allocator, ch);
            }
        }
    }

    fn readHexScalarUntilSemicolon(self: *State) Error!u21 {
        const start = self.index;
        while (self.peek()) |ch| {
            if (ch == ';') {
                const digits = self.source[start..self.index];
                _ = self.advance();
                if (digits.len == 0) return error.InvalidCharLiteral;
                return std.fmt.parseInt(u21, digits, 16) catch error.InvalidCharLiteral;
            }
            self.index += 1;
        }
        return error.UnexpectedEof;
    }

    fn readTokenFromCurrent(self: *State) Error![]const u8 {
        const start = self.index;
        while (self.peek()) |ch| {
            if (isDelimiter(ch)) break;
            self.index += 1;
        }
        if (start == self.index) return error.UnexpectedToken;
        return self.source[start..self.index];
    }

    fn readTokenRemainder(self: *State) []const u8 {
        const start = self.index;
        while (self.peek()) |ch| {
            if (isDelimiter(ch)) break;
            self.index += 1;
        }
        return self.source[start..self.index];
    }
};

fn listWithTail(allocator: std.mem.Allocator, values: []const Value, tail: Value) Error!Value {
    var result = tail;
    var i = values.len;
    while (i > 0) {
        i -= 1;
        result = try cons(allocator, values[i], result);
    }
    return result;
}

fn listFromSlice(allocator: std.mem.Allocator, values: []const Value) Error!Value {
    return listWithTail(allocator, values, .nil);
}

fn cons(allocator: std.mem.Allocator, car: Value, cdr: Value) Error!Value {
    const pair = try allocator.create(Pair);
    pair.* = .{ .car = car, .cdr = cdr };
    return .{ .pair = pair };
}

fn isDelimiter(ch: u8) bool {
    return std.ascii.isWhitespace(ch) or ch == '(' or ch == ')' or ch == '"' or ch == ';' or ch == '\'' or ch == '`' or ch == ',';
}

fn isAtomStart(ch: u8) bool {
    return !isDelimiter(ch);
}

const Exactness = enum {
    exact,
    inexact,
};

const NumberSyntax = struct {
    base: u8 = 10,
    exactness: ?Exactness = null,
};

fn parseNumberToken(allocator: std.mem.Allocator, token: []const u8, syntax: NumberSyntax) Error!Value {
    if (token.len == 0) return error.InvalidNumber;
    if (isComplexToken(token)) return parseComplexToken(allocator, token, syntax);
    return parseRealNumberToken(allocator, token, syntax);
}

fn parseRealNumberToken(allocator: std.mem.Allocator, token: []const u8, syntax: NumberSyntax) Error!Value {
    if (readSpecialReal(token)) |real| {
        if (syntax.exactness == .exact) return error.InvalidNumber;
        return .{ .real = real };
    }
    if (std.mem.indexOfScalar(u8, token, '/')) |slash| {
        return parseFractionToken(token, syntax, slash);
    }
    if (syntax.base != 10) {
        const integer = std.fmt.parseInt(i64, token, syntax.base) catch {
            const big = bigint_mod.parse(allocator, token, syntax.base) catch return error.InvalidNumber;
            if (syntax.exactness == .inexact) return .{ .real = bigint_mod.toReal(big) orelse return error.InvalidNumber };
            return big;
        };
        if (syntax.exactness == .inexact) return .{ .real = @floatFromInt(integer) };
        return .{ .integer = integer };
    }
    if (hasDecimalMarker(token)) {
        const normalized = try normalizeDecimalToken(allocator, token);
        const real = std.fmt.parseFloat(f64, normalized) catch return error.InvalidNumber;
        if (syntax.exactness == .exact) return exactIntegerFromReal(real);
        return .{ .real = real };
    }
    const integer = std.fmt.parseInt(i64, token, 10) catch {
        const big = bigint_mod.parse(allocator, token, 10) catch return error.InvalidNumber;
        if (syntax.exactness == .inexact) return .{ .real = bigint_mod.toReal(big) orelse return error.InvalidNumber };
        return big;
    };
    if (syntax.exactness == .inexact) return .{ .real = @floatFromInt(integer) };
    return .{ .integer = integer };
}

fn isComplexToken(token: []const u8) bool {
    return token.len > 0 and (token[token.len - 1] == 'i' or token[token.len - 1] == 'I');
}

fn parseComplexToken(allocator: std.mem.Allocator, token: []const u8, syntax: NumberSyntax) Error!Value {
    const body = token[0 .. token.len - 1];
    if (body.len == 0) return error.InvalidNumber;

    const zero: Value = .{ .integer = 0 };
    if (findComplexSplit(body)) |split| {
        const real = try parseRealNumberToken(allocator, body[0..split], syntax);
        const imaginary = try parseImaginaryCoefficient(allocator, body[split..], syntax);
        return complex_mod.make(allocator, real, imaginary);
    }

    const imaginary = try parseImaginaryCoefficient(allocator, body, syntax);
    return complex_mod.make(allocator, zero, imaginary);
}

fn parseImaginaryCoefficient(allocator: std.mem.Allocator, token: []const u8, syntax: NumberSyntax) Error!Value {
    if (std.mem.eql(u8, token, "+")) return if (syntax.exactness == .inexact) .{ .real = 1.0 } else .{ .integer = 1 };
    if (std.mem.eql(u8, token, "-")) return if (syntax.exactness == .inexact) .{ .real = -1.0 } else .{ .integer = -1 };
    return parseRealNumberToken(allocator, token, syntax);
}

fn findComplexSplit(body: []const u8) ?usize {
    var index = body.len;
    while (index > 1) {
        index -= 1;
        const ch = body[index];
        if ((ch == '+' or ch == '-') and !isExponentSign(body, index)) return index;
    }
    return null;
}

fn isExponentSign(token: []const u8, index: usize) bool {
    if (index == 0) return false;
    return switch (token[index - 1]) {
        'e', 'E', 's', 'S', 'f', 'F', 'd', 'D', 'l', 'L' => true,
        else => false,
    };
}

fn parseFractionToken(token: []const u8, syntax: NumberSyntax, slash: usize) Error!Value {
    if (std.mem.indexOfScalarPos(u8, token, slash + 1, '/') != null) return error.InvalidNumber;
    if (slash == 0 or slash + 1 >= token.len) return error.InvalidNumber;
    const numerator = std.fmt.parseInt(i64, token[0..slash], syntax.base) catch return error.InvalidNumber;
    const denominator = std.fmt.parseInt(i64, token[slash + 1 ..], syntax.base) catch return error.InvalidNumber;
    if (denominator == 0) return error.InvalidNumber;
    if (syntax.exactness == .inexact) return .{ .real = @as(f64, @floatFromInt(numerator)) / @as(f64, @floatFromInt(denominator)) };
    const rational = Rational.init(numerator, denominator) catch return error.InvalidNumber;
    return exactNumberValue(rational);
}

fn exactNumberValue(rational: Rational) Value {
    if (rational.asInteger()) |integer| return .{ .integer = integer };
    return .{ .rational = rational };
}

fn exactIntegerFromReal(real: f64) Error!Value {
    if (!std.math.isFinite(real) or @floor(real) != real) return error.InvalidNumber;
    if (real < @as(f64, @floatFromInt(std.math.minInt(i64))) or real > @as(f64, @floatFromInt(std.math.maxInt(i64)))) {
        return error.InvalidNumber;
    }
    return .{ .integer = @intFromFloat(real) };
}

fn hasDecimalMarker(token: []const u8) bool {
    return std.mem.indexOfAny(u8, token, ".eEsSfFdDlL") != null;
}

fn normalizeDecimalToken(allocator: std.mem.Allocator, token: []const u8) Error![]const u8 {
    const normalized = try allocator.dupe(u8, token);
    for (normalized) |*ch| {
        switch (ch.*) {
            's', 'S', 'f', 'F', 'd', 'D', 'l', 'L' => ch.* = 'e',
            else => {},
        }
    }
    return normalized;
}

fn looksLikeNumber(token: []const u8, first: u8) bool {
    if (std.ascii.isDigit(first)) return true;
    if (first == '.' and token.len > 1 and std.ascii.isDigit(token[1])) return true;
    if ((first == '-' or first == '+') and isComplexToken(token)) return true;
    return (first == '-' or first == '+') and token.len > 1 and
        (std.ascii.isDigit(token[1]) or (token[1] == '.' and token.len > 2 and std.ascii.isDigit(token[2])));
}

fn readSpecialReal(token: []const u8) ?f64 {
    if (std.ascii.eqlIgnoreCase(token, "+inf.0")) return std.math.inf(f64);
    if (std.ascii.eqlIgnoreCase(token, "-inf.0")) return -std.math.inf(f64);
    if (std.ascii.eqlIgnoreCase(token, "+nan.0") or std.ascii.eqlIgnoreCase(token, "-nan.0")) return std.math.nan(f64);
    return null;
}
