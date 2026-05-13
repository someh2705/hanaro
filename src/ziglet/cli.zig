const std = @import("std");
const ziglet = @import("ziglet");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var use_jit = false;
    var repl = false;
    var source: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--jit")) {
            use_jit = true;
        } else if (std.mem.eql(u8, arg, "--repl")) {
            repl = true;
        } else {
            source = arg;
        }
    }

    var vm = try ziglet.Vm.initWithOptions(init.gpa, .{
        .system_io = init.io,
        .environ_map = init.environ_map,
        .command_line = args,
    });
    defer vm.deinit();

    if (repl or source == null) {
        return runRepl(init, &vm, use_jit);
    }

    const result = if (use_jit)
        try ziglet.jit.evalSource(&vm, source.?)
    else
        try vm.evalSource(source.?);
    try printValue(init, result);
}

fn runRepl(init: std.process.Init, vm: *ziglet.Vm, use_jit: bool) !void {
    var stdin_buffer: [4096]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().reader(init.io, &stdin_buffer);
    const stdin = &stdin_reader.interface;

    var stdout_buffer: [512]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    const stdout = &stdout_writer.interface;

    var line_buffer: [4096]u8 = undefined;
    while (true) {
        try stdout.print("ziglet> ", .{});
        try stdout.flush();
        const line = (try stdin.takeDelimiter('\n')) orelse break;
        const trimmed = std.mem.trim(u8, line, " \t\r\n");
        if (trimmed.len == 0) continue;
        if (std.mem.eql(u8, trimmed, ",q")) break;
        if (trimmed.len > line_buffer.len) return error.StreamTooLong;
        @memcpy(line_buffer[0..trimmed.len], trimmed);
        const result = if (use_jit)
            ziglet.jit.evalSource(vm, line_buffer[0..trimmed.len])
        else
            vm.evalSource(line_buffer[0..trimmed.len]);
        const value = result catch |err| {
            try stdout.print("error: {}\n", .{err});
            try stdout.flush();
            continue;
        };
        const rendered = try ziglet.formatAlloc(init.gpa, value);
        defer init.gpa.free(rendered);
        try stdout.print("{s}\n", .{rendered});
        try stdout.flush();
    }
}

fn printValue(init: std.process.Init, value: ziglet.Value) !void {
    const rendered = try ziglet.formatAlloc(init.gpa, value);
    defer init.gpa.free(rendered);

    var buffer: [512]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &buffer);
    const stdout = &stdout_writer.interface;
    try stdout.print("{s}\n", .{rendered});
    try stdout.flush();
}
