const std = @import("std");

memory: [256]u8,

const Memory = @This();

pub const Error = error{OutOfBounds};

pub fn init() Memory {
    return .{ .memory = [_]u8{0} ** 256 };
}

pub fn read8(self: *const Memory, addr: u32) Error!u8 {
    const start = try self.index(addr, 1);
    return self.memory[start];
}

pub fn read16(self: *const Memory, addr: u32) Error!u16 {
    const start = try self.index(addr, 2);

    // zig fmt: off
    return (@as(u16, self.memory[start])) |
           (@as(u16, self.memory[start + 1]) << 8);
    // zig fmt: on
}

pub fn read32(self: *const Memory, addr: u32) Error!u32 {
    const start = try self.index(addr, 4);

    // zig fmt: off
    return (@as(u32, self.memory[start])) |
           (@as(u32, self.memory[start + 1]) << 8) |
           (@as(u32, self.memory[start + 2]) << 16) |
           (@as(u32, self.memory[start + 3]) << 24);
    // zig fmt: on
}

pub fn write8(self: *Memory, addr: u32, value: u8) Error!void {
    const start = try self.index(addr, 1);
    self.memory[start] = value;
}

pub fn write16(self: *Memory, addr: u32, value: u16) Error!void {
    const start = try self.index(addr, 2);

    self.memory[start] = @truncate(value);
    self.memory[start + 1] = @truncate(value >> 8);
}

pub fn write32(self: *Memory, addr: u32, value: u32) Error!void {
    const start = try self.index(addr, 4);

    self.memory[start] = @truncate(value);
    self.memory[start + 1] = @truncate(value >> 8);
    self.memory[start + 2] = @truncate(value >> 16);
    self.memory[start + 3] = @truncate(value >> 24);
}

fn index(self: *const Memory, addr: u32, len: usize) Error!usize {
    const start = std.math.cast(usize, addr) orelse return Error.OutOfBounds;
    if (start > self.memory.len or len > self.memory.len - start) {
        return Error.OutOfBounds;
    }
    return start;
}
