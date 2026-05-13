const std = @import("std");
const errors = @import("errors.zig");

const Error = errors.Error;

pub const Range = struct {
    start: usize,
    end: usize,
};

pub fn appendCodepoint(allocator: std.mem.Allocator, out: *std.ArrayList(u8), codepoint: u21) Error!void {
    var buffer: [4]u8 = undefined;
    const len = std.unicode.utf8Encode(codepoint, &buffer) catch return error.TypeMismatch;
    try out.appendSlice(allocator, buffer[0..len]);
}

pub fn countCodepoints(bytes: []const u8) usize {
    var index: usize = 0;
    var count: usize = 0;
    while (index < bytes.len) : (count += 1) {
        _ = nextCodepoint(bytes, &index);
    }
    return count;
}

pub fn nthCodepoint(bytes: []const u8, target: usize) ?u21 {
    var index: usize = 0;
    var char_index: usize = 0;
    while (index < bytes.len) : (char_index += 1) {
        const codepoint = nextCodepoint(bytes, &index);
        if (char_index == target) return codepoint;
    }
    return null;
}

pub fn byteIndexForCharIndex(bytes: []const u8, target: usize) ?usize {
    var index: usize = 0;
    var char_index: usize = 0;
    while (char_index < target) : (char_index += 1) {
        if (index >= bytes.len) return null;
        _ = nextCodepoint(bytes, &index);
    }
    return index;
}

pub fn byteRangeForCharRange(bytes: []const u8, start: usize, end: usize) ?Range {
    if (start > end) return null;
    const byte_start = byteIndexForCharIndex(bytes, start) orelse return null;
    const byte_end = byteIndexForCharIndex(bytes, end) orelse return null;
    return .{ .start = byte_start, .end = byte_end };
}

pub fn nextCodepoint(bytes: []const u8, index: *usize) u21 {
    const first = bytes[index.*];
    if (first < 0x80) {
        index.* += 1;
        return first;
    }
    if ((first & 0xe0) == 0xc0 and index.* + 1 < bytes.len) {
        const result: u21 = (@as(u21, first & 0x1f) << 6) | @as(u21, bytes[index.* + 1] & 0x3f);
        index.* += 2;
        return result;
    }
    if ((first & 0xf0) == 0xe0 and index.* + 2 < bytes.len) {
        const result: u21 = (@as(u21, first & 0x0f) << 12) |
            (@as(u21, bytes[index.* + 1] & 0x3f) << 6) |
            @as(u21, bytes[index.* + 2] & 0x3f);
        index.* += 3;
        return result;
    }
    if ((first & 0xf8) == 0xf0 and index.* + 3 < bytes.len) {
        const result: u21 = (@as(u21, first & 0x07) << 18) |
            (@as(u21, bytes[index.* + 1] & 0x3f) << 12) |
            (@as(u21, bytes[index.* + 2] & 0x3f) << 6) |
            @as(u21, bytes[index.* + 3] & 0x3f);
        index.* += 4;
        return result;
    }
    index.* += 1;
    return first;
}
