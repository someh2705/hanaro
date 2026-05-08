const std = @import("std");
const elf_mod = @import("elf.zig");

base: u32,
data: []u8,
allocator: std.mem.Allocator,
tohost_addr: ?u32 = null,
tohost_value: u32 = 0,

const Memory = @This();

pub const Error = error{OutOfBounds};

pub fn init(size: u32, base: u32, allocator: std.mem.Allocator) !Memory {
    const data = try allocator.alloc(u8, size);
    @memset(data, 0);
    return .{ .base = base, .data = data, .allocator = allocator };
}

pub fn initFromElf(elf: elf_mod.Elf32, allocator: std.mem.Allocator) !Memory {
    const range = try elf.loadRange();

    var memory = try init(range.size, range.base, allocator);
    memory.tohost_addr = try elf.findSymbol("tohost");
    try elf.loadSegmentsInto(memory.data, range.base);

    return memory;
}

pub fn deinit(self: *Memory) void {
    self.allocator.free(self.data);
}

pub fn read8(self: *const Memory, addr: u32) Error!u8 {
    const start = try self.index(addr, 1);
    return self.data[start];
}

pub fn read16(self: *const Memory, addr: u32) Error!u16 {
    const start = try self.index(addr, 2);

    // zig fmt: off
    return (@as(u16, self.data[start])) |
           (@as(u16, self.data[start + 1]) << 8);
    // zig fmt: on
}

pub fn read32(self: *const Memory, addr: u32) Error!u32 {
    const start = try self.index(addr, 4);

    // zig fmt: off
    return (@as(u32, self.data[start])) |
           (@as(u32, self.data[start + 1]) << 8) |
           (@as(u32, self.data[start + 2]) << 16) |
           (@as(u32, self.data[start + 3]) << 24);
    // zig fmt: on
}

pub fn write8(self: *Memory, addr: u32, value: u8) Error!void {
    const start = try self.index(addr, 1);
    self.data[start] = value;
}

pub fn write16(self: *Memory, addr: u32, value: u16) Error!void {
    const start = try self.index(addr, 2);

    self.data[start] = @truncate(value);
    self.data[start + 1] = @truncate(value >> 8);
}

pub fn write32(self: *Memory, addr: u32, value: u32) Error!void {
    const start = try self.index(addr, 4);

    self.data[start] = @truncate(value);
    self.data[start + 1] = @truncate(value >> 8);
    self.data[start + 2] = @truncate(value >> 16);
    self.data[start + 3] = @truncate(value >> 24);
    if (self.tohost_addr) |tohost_addr| {
        if (addr == tohost_addr) self.tohost_value = value;
    }
}

fn index(self: *const Memory, addr: u32, len: usize) Error!usize {
    if (addr < self.base) return Error.OutOfBounds;
    const offset = addr - self.base;
    const start = std.math.cast(usize, offset) orelse return Error.OutOfBounds;
    if (start > self.data.len or len > self.data.len - start) {
        return Error.OutOfBounds;
    }
    return start;
}
