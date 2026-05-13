const std = @import("std");
const hanaro = @import("hanaro");
const ziglet = @import("ziglet");

const Cpu = hanaro.Cpu;
const Memory = hanaro.Memory;
const encoding = hanaro.isa.encoding;

const a0: u5 = 10;
const a1: u5 = 11;
const a7: u5 = 17;
const repl_eval_syscall: u32 = 1;
const memory_size: u32 = 1024;
const result_start: u32 = 0x80;
const source_start: u32 = 0x100;
const max_guest_steps: usize = 128;

const EvalCase = struct {
    source: []const u8,
    expected: i64,
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var vm = try ziglet.Vm.initWithOptions(init.gpa, .{
        .system_io = init.io,
        .environ_map = init.environ_map,
        .command_line = args,
    });
    defer vm.deinit();

    const cases = [_]EvalCase{
        .{ .source = "(+ 40 2)", .expected = 42 },
        .{ .source = "(begin (define repl-smoke 7) (* repl-smoke 6))", .expected = 42 },
        .{ .source = "(+ repl-smoke 35)", .expected = 42 },
    };

    var memory = try Memory.init(memory_size, 0, init.gpa);
    defer memory.deinit();

    var program = std.ArrayList(u32).empty;
    defer program.deinit(init.gpa);
    try buildGuestProgram(init.gpa, &program, &cases);
    try loadProgram(&memory, program.items);
    try loadSources(&memory, &cases);

    var cpu = Cpu.init(&memory);
    var eval_index: usize = 0;
    var halted = false;
    var steps: usize = 0;

    run_loop: while (steps < max_guest_steps) : (steps += 1) {
        const event = cpu.step() catch |err| switch (err) {
            error.Halt => {
                halted = true;
                break :run_loop;
            },
            else => return err,
        };

        switch (event) {
            .none => {},
            .ecall => {
                if (eval_index >= cases.len) return error.UnexpectedEvalRequest;
                try handleEvalRequest(init.gpa, &memory, &cpu, &vm, cases[eval_index]);
                eval_index += 1;
            },
        }
    }

    if (!halted) return error.GuestDidNotHalt;
    if (eval_index != cases.len) return error.IncompleteGuestRun;
    try verifyGuestStoredResults(&memory, &cases);

    std.debug.print("ziglet riscv repl smoke: {} eval requests passed\n", .{eval_index});
}

fn buildGuestProgram(allocator: std.mem.Allocator, program: *std.ArrayList(u32), cases: []const EvalCase) !void {
    var source_cursor: u32 = source_start;
    for (cases, 0..) |case, index| {
        const source_addr = try narrowI12(source_cursor);
        const source_len = std.math.cast(i12, case.source.len) orelse return error.SourceTooLong;
        const result_addr = try narrowI12(result_start + @as(u32, @intCast(index * @sizeOf(u32))));

        try program.append(allocator, encoding.addi(a0, 0, source_addr));
        try program.append(allocator, encoding.addi(a1, 0, source_len));
        try program.append(allocator, encoding.addi(a7, 0, repl_eval_syscall));
        try program.append(allocator, encoding.ecall);
        try program.append(allocator, encoding.sw(a0, 0, result_addr));

        source_cursor += @intCast(case.source.len);
    }

    try program.append(allocator, encoding.ebreak);

    const program_bytes = std.math.cast(u32, program.items.len * @sizeOf(u32)) orelse return error.ProgramTooLarge;
    if (program_bytes > result_start) return error.ProgramOverlapsResults;
}

fn loadProgram(memory: *Memory, program: []const u32) !void {
    for (program, 0..) |word, index| {
        try memory.write32(@intCast(index * @sizeOf(u32)), word);
    }
}

fn loadSources(memory: *Memory, cases: []const EvalCase) !void {
    var cursor: u32 = source_start;
    for (cases) |case| {
        for (case.source, 0..) |byte, index| {
            try memory.write8(cursor + @as(u32, @intCast(index)), byte);
        }
        cursor += @intCast(case.source.len);
    }
    if (cursor > memory_size) return error.SourcesTooLarge;
}

fn handleEvalRequest(
    allocator: std.mem.Allocator,
    memory: *Memory,
    cpu: *Cpu,
    vm: *ziglet.Vm,
    case: EvalCase,
) !void {
    if (cpu.readReg(a7) != repl_eval_syscall) return error.UnexpectedSyscall;

    const source_addr = cpu.readReg(a0);
    const source_len = std.math.cast(usize, cpu.readReg(a1)) orelse return error.SourceTooLong;
    const source = try allocator.alloc(u8, source_len);
    defer allocator.free(source);

    for (source, 0..) |*byte, index| {
        byte.* = try memory.read8(source_addr + @as(u32, @intCast(index)));
    }

    const result = try vm.evalSource(source);
    if (result != .integer or result.integer != case.expected) {
        const rendered = try ziglet.formatAlloc(allocator, result);
        defer allocator.free(rendered);
        std.debug.print("ziglet riscv repl smoke: expected {}, got {s} for {s}\n", .{
            case.expected,
            rendered,
            source,
        });
        return error.UnexpectedEvalResult;
    }

    const narrowed = std.math.cast(i32, result.integer) orelse return error.ReturnValueOutOfRange;
    cpu.writeReg(a0, @as(u32, @bitCast(narrowed)));
}

fn verifyGuestStoredResults(memory: *Memory, cases: []const EvalCase) !void {
    for (cases, 0..) |case, index| {
        const actual = try memory.read32(result_start + @as(u32, @intCast(index * @sizeOf(u32))));
        const expected = try expectedWord(case.expected);
        if (actual != expected) return error.GuestResultMismatch;
    }
}

fn expectedWord(value: i64) !u32 {
    const narrowed = std.math.cast(i32, value) orelse return error.ExpectedValueOutOfRange;
    return @as(u32, @bitCast(narrowed));
}

fn narrowI12(value: u32) !i12 {
    return std.math.cast(i12, value) orelse error.AddressOutOfRange;
}
