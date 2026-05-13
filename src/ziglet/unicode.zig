const std = @import("std");

pub fn lower(ch: u21) u21 {
    if (ch <= std.math.maxInt(u8)) {
        if (ch == 0x00df) return ch;
        if (inRange(ch, 0x00c0, 0x00d6) or inRange(ch, 0x00d8, 0x00de)) return ch + 0x20;
        return std.ascii.toLower(@intCast(ch));
    }

    if (ch == 0x0130) return 'i';
    if (ch == 0x0178) return 0x00ff;
    if (isEvenUpperPair(ch, 0x0100, 0x012e)) return ch + 1;
    if (isEvenUpperPair(ch, 0x0132, 0x0136)) return ch + 1;
    if (isOddUpperPair(ch, 0x0139, 0x0147)) return ch + 1;
    if (isEvenUpperPair(ch, 0x014a, 0x0176)) return ch + 1;
    if (isOddUpperPair(ch, 0x0179, 0x017d)) return ch + 1;

    if (inRange(ch, 0x0391, 0x03a1) or inRange(ch, 0x03a3, 0x03ab)) return ch + 0x20;
    switch (ch) {
        0x0386 => return 0x03ac,
        0x0388...0x038a => return ch + 0x25,
        0x038c => return 0x03cc,
        0x038e...0x038f => return ch + 0x3f,
        else => {},
    }

    if (inRange(ch, 0x0410, 0x042f)) return ch + 0x20;
    if (inRange(ch, 0x0400, 0x040f)) return ch + 0x50;
    if (ch == 0x1e9e) return 0x00df;

    return ch;
}

pub fn upper(ch: u21) u21 {
    if (ch <= std.math.maxInt(u8)) {
        if (ch == 0x00df) return 0x1e9e;
        if (inRange(ch, 0x00e0, 0x00f6) or inRange(ch, 0x00f8, 0x00fe)) return ch - 0x20;
        if (ch == 0x00ff) return 0x0178;
        return std.ascii.toUpper(@intCast(ch));
    }

    if (isOddLowerPair(ch, 0x0101, 0x012f)) return ch - 1;
    if (isOddLowerPair(ch, 0x0133, 0x0137)) return ch - 1;
    if (isEvenLowerPair(ch, 0x013a, 0x0148)) return ch - 1;
    if (isOddLowerPair(ch, 0x014b, 0x0177)) return ch - 1;
    if (isEvenLowerPair(ch, 0x017a, 0x017e)) return ch - 1;
    if (ch == 0x017f) return 'S';
    if (ch == 0x01f0) return 'J';

    if (inRange(ch, 0x03b1, 0x03c1) or inRange(ch, 0x03c3, 0x03cb)) return ch - 0x20;
    switch (ch) {
        0x03c2 => return 0x03a3,
        0x03ac => return 0x0386,
        0x03ad...0x03af => return ch - 0x25,
        0x03cc => return 0x038c,
        0x03cd...0x03ce => return ch - 0x3f,
        else => {},
    }

    if (inRange(ch, 0x0430, 0x044f)) return ch - 0x20;
    if (inRange(ch, 0x0450, 0x045f)) return ch - 0x50;

    return ch;
}

pub fn fold(ch: u21) u21 {
    return switch (ch) {
        0x017f => 's',
        0x03c2 => 0x03c3,
        0x212a => 'k',
        else => lower(ch),
    };
}

pub fn digitValue(ch: u21) ?u4 {
    return digitInRange(ch, '0', '9') orelse
        digitInRange(ch, 0x0660, 0x0669) orelse
        digitInRange(ch, 0x06f0, 0x06f9) orelse
        digitInRange(ch, 0x0966, 0x096f) orelse
        digitInRange(ch, 0x09e6, 0x09ef) orelse
        digitInRange(ch, 0x0ae6, 0x0aef) orelse
        digitInRange(ch, 0x0be6, 0x0bef) orelse
        digitInRange(ch, 0x0e50, 0x0e59) orelse
        digitInRange(ch, 0xff10, 0xff19);
}

pub fn isAlphabetic(ch: u21) bool {
    if (ch <= std.math.maxInt(u8)) {
        return std.ascii.isAlphabetic(@intCast(ch)) or ch == 0x00aa or ch == 0x00b5 or ch == 0x00ba or
            inRange(ch, 0x00c0, 0x00d6) or inRange(ch, 0x00d8, 0x00f6) or inRange(ch, 0x00f8, 0x00ff);
    }

    return inRange(ch, 0x0100, 0x017f) or
        inRange(ch, 0x0370, 0x0373) or
        inRange(ch, 0x0376, 0x0377) or
        inRange(ch, 0x037b, 0x037d) or
        ch == 0x037f or
        ch == 0x0386 or
        inRange(ch, 0x0388, 0x038a) or
        ch == 0x038c or
        inRange(ch, 0x038e, 0x03a1) or
        inRange(ch, 0x03a3, 0x03f5) or
        inRange(ch, 0x03f7, 0x03ff) or
        inRange(ch, 0x0400, 0x052f) or
        ch == 0x1e9e or
        ch == 0x212a;
}

pub fn isWhitespace(ch: u21) bool {
    if (ch <= std.math.maxInt(u8)) return std.ascii.isWhitespace(@intCast(ch)) or ch == 0x00a0;
    return ch == 0x1680 or
        inRange(ch, 0x2000, 0x200a) or
        ch == 0x2028 or
        ch == 0x2029 or
        ch == 0x202f or
        ch == 0x205f or
        ch == 0x3000;
}

pub fn isUpper(ch: u21) bool {
    return isAlphabetic(ch) and lower(ch) != ch;
}

pub fn isLower(ch: u21) bool {
    return isAlphabetic(ch) and upper(ch) != ch;
}

fn digitInRange(ch: u21, first: u21, last: u21) ?u4 {
    if (!inRange(ch, first, last)) return null;
    return @intCast(ch - first);
}

fn inRange(ch: u21, first: u21, last: u21) bool {
    return ch >= first and ch <= last;
}

fn isEvenUpperPair(ch: u21, first: u21, last: u21) bool {
    return inRange(ch, first, last) and ch % 2 == 0;
}

fn isOddUpperPair(ch: u21, first: u21, last: u21) bool {
    return inRange(ch, first, last) and ch % 2 == 1;
}

fn isOddLowerPair(ch: u21, first: u21, last: u21) bool {
    return inRange(ch, first, last) and ch % 2 == 1;
}

fn isEvenLowerPair(ch: u21, first: u21, last: u21) bool {
    return inRange(ch, first, last) and ch % 2 == 0;
}
