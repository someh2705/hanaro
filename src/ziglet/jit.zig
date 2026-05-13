const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");
const lists = @import("lists.zig");
const reader = @import("reader.zig");
const hanaro = @import("hanaro");

const Cpu = hanaro.Cpu;
const Memory = hanaro.Memory;
const encoding = hanaro.isa.encoding;
const Pair = value_mod.Pair;
const Value = value_mod.Value;
const Vm = @import("vm.zig");

const result_reg: u5 = 10;
const scratch_base: u5 = 11;
const scratch_count: u5 = 7;

pub const Error = std.mem.Allocator.Error || errors.Error || reader.Error || Memory.Error || Cpu.RunError || error{
    CodeTooLarge,
    IntegerOutOfRange,
    RegisterExhausted,
    UnsupportedForm,
};

pub const Program = struct {
    words: []const u32,

    pub fn run(self: Program, allocator: std.mem.Allocator) Error!i64 {
        const byte_len = std.math.cast(u32, self.words.len * @sizeOf(u32)) orelse return error.CodeTooLarge;
        var memory = try Memory.init(byte_len, 0, allocator);
        defer memory.deinit();

        for (self.words, 0..) |word, index| {
            try memory.write32(@intCast(index * @sizeOf(u32)), word);
        }

        var cpu = Cpu.init(&memory);
        _ = try cpu.runUntilHalt();
        return @as(i64, @as(i32, @bitCast(cpu.readReg(result_reg))));
    }
};

pub fn evalSource(vm: *Vm, source: []const u8) Error!Value {
    const forms = try reader.readAll(vm.allocator, source);
    var result: Value = .nil;
    for (forms) |form| {
        if (canCompile(form)) {
            const program = try compile(vm, form);
            result = .{ .integer = try program.run(vm.allocator) };
        } else {
            result = try vm.eval(vm.global, form);
        }
    }
    return result;
}

pub fn canCompile(form: Value) bool {
    return switch (form) {
        .integer => true,
        .pair => |pair| blk: {
            if (pair.car != .symbol) break :blk false;
            const op = pair.car.symbol;
            if (!std.mem.eql(u8, op, "+") and !std.mem.eql(u8, op, "-")) break :blk false;
            var current = pair.cdr;
            while (current != .nil) {
                if (current != .pair or !canCompile(current.pair.car)) break :blk false;
                current = current.pair.cdr;
            }
            break :blk true;
        },
        else => false,
    };
}

pub fn compile(vm: *Vm, form: Value) Error!Program {
    var compiler = Compiler{ .allocator = vm.allocator };
    try compiler.compile(form);
    return .{ .words = try compiler.finish() };
}

const Compiler = struct {
    allocator: std.mem.Allocator,
    words: std.ArrayList(u32) = .empty,

    fn compile(self: *Compiler, form: Value) Error!void {
        try self.emitExpr(form, result_reg, 0);
        try self.emit(encoding.ebreak);
    }

    fn finish(self: *Compiler) Error![]const u32 {
        return self.words.toOwnedSlice(self.allocator);
    }

    fn emitExpr(self: *Compiler, form: Value, target: u5, depth: u5) Error!void {
        switch (form) {
            .integer => |value| try self.emitLi(target, value),
            .pair => |pair| try self.emitCall(pair, target, depth),
            else => return error.UnsupportedForm,
        }
    }

    fn emitCall(self: *Compiler, pair: *Pair, target: u5, depth: u5) Error!void {
        if (pair.car != .symbol) return error.UnsupportedForm;
        if (std.mem.eql(u8, pair.car.symbol, "+")) return self.emitAdd(pair.cdr, target, depth);
        if (std.mem.eql(u8, pair.car.symbol, "-")) return self.emitSub(pair.cdr, target, depth);
        return error.UnsupportedForm;
    }

    fn emitAdd(self: *Compiler, raw_args: Value, target: u5, depth: u5) Error!void {
        const args = try lists.listToSlice(self.allocator, raw_args);
        if (args.len == 0) return self.emitLi(target, 0);
        try self.emitExpr(args[0], target, depth);
        for (args[1..]) |arg| {
            const scratch = try scratchReg(depth);
            try self.emitExpr(arg, scratch, depth + 1);
            try self.emit(encoding.add(target, target, scratch));
        }
    }

    fn emitSub(self: *Compiler, raw_args: Value, target: u5, depth: u5) Error!void {
        const args = try lists.listToSlice(self.allocator, raw_args);
        if (args.len == 0) return error.UnsupportedForm;
        if (args.len == 1) {
            const scratch = try scratchReg(depth);
            try self.emitLi(target, 0);
            try self.emitExpr(args[0], scratch, depth + 1);
            try self.emit(encoding.sub(target, target, scratch));
            return;
        }
        try self.emitExpr(args[0], target, depth);
        for (args[1..]) |arg| {
            const scratch = try scratchReg(depth);
            try self.emitExpr(arg, scratch, depth + 1);
            try self.emit(encoding.sub(target, target, scratch));
        }
    }

    fn emitLi(self: *Compiler, rd: u5, value: i64) Error!void {
        const narrowed = std.math.cast(i32, value) orelse return error.IntegerOutOfRange;
        if (fitsI12(narrowed)) {
            try self.emit(encoding.addi(rd, 0, @intCast(narrowed)));
            return;
        }
        const unsigned: u32 = @bitCast(narrowed);
        const upper: u20 = @truncate((unsigned +% 0x800) >> 12);
        const lower: i12 = @bitCast(@as(u12, @truncate(unsigned)));
        try self.emit(encoding.lui(rd, upper));
        if (lower != 0) try self.emit(encoding.addi(rd, rd, lower));
    }

    fn emit(self: *Compiler, word: u32) Error!void {
        try self.words.append(self.allocator, word);
    }
};

fn scratchReg(depth: u5) Error!u5 {
    if (depth >= scratch_count) return error.RegisterExhausted;
    return scratch_base + depth;
}

fn fitsI12(value: i32) bool {
    return value >= -2048 and value <= 2047;
}
