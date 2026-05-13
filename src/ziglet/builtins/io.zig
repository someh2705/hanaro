const std = @import("std");
const errors = @import("../errors.zig");
const port_mod = @import("../port.zig");
const value_mod = @import("../value.zig");
const reader = @import("../reader.zig");
const format = @import("../format.zig");
const exceptions = @import("exceptions.zig");
const support = @import("support.zig");

const Error = errors.Error;
const Value = value_mod.Value;
const Pair = value_mod.Pair;
const Vm = @import("../vm.zig");
const Port = port_mod.Port;
const PortKind = port_mod.PortKind;

const expectByte = support.expectByte;
const expectIndex = support.expectIndex;
const optionalRange = support.optionalRange;
const tagPredicate = support.tagPredicate;

pub fn install(vm: *Vm) Error!void {
    try vm.defineBuiltin("port?", tagPredicate(.port));
    try vm.defineBuiltin("input-port?", builtinInputPortPred);
    try vm.defineBuiltin("output-port?", builtinOutputPortPred);
    try vm.defineBuiltin("textual-port?", builtinTextualPortPred);
    try vm.defineBuiltin("binary-port?", builtinBinaryPortPred);
    try vm.defineBuiltin("input-port-open?", builtinInputPortOpenPred);
    try vm.defineBuiltin("output-port-open?", builtinOutputPortOpenPred);
    try vm.defineBuiltin("current-input-port", builtinCurrentInputPort);
    try vm.defineBuiltin("current-output-port", builtinCurrentOutputPort);
    try vm.defineBuiltin("current-error-port", builtinCurrentErrorPort);
    try vm.defineBuiltin("open-input-string", builtinOpenInputString);
    try vm.defineBuiltin("open-output-string", builtinOpenOutputString);
    try vm.defineBuiltin("get-output-string", builtinGetOutputString);
    try vm.defineBuiltin("open-input-bytevector", builtinOpenInputBytevector);
    try vm.defineBuiltin("open-output-bytevector", builtinOpenOutputBytevector);
    try vm.defineBuiltin("get-output-bytevector", builtinGetOutputBytevector);
    try vm.defineBuiltin("open-input-file", builtinOpenInputFile);
    try vm.defineBuiltin("open-output-file", builtinOpenOutputFile);
    try vm.defineBuiltin("open-binary-input-file", builtinOpenBinaryInputFile);
    try vm.defineBuiltin("open-binary-output-file", builtinOpenBinaryOutputFile);
    try vm.defineBuiltin("call-with-input-file", builtinCallWithInputFile);
    try vm.defineBuiltin("call-with-output-file", builtinCallWithOutputFile);
    try vm.defineBuiltin("close-port", builtinClosePort);
    try vm.defineBuiltin("close-input-port", builtinCloseInputPort);
    try vm.defineBuiltin("close-output-port", builtinCloseOutputPort);
    try vm.defineBuiltin("eof-object", builtinEofObject);
    try vm.defineBuiltin("eof-object?", builtinEofObjectPred);
    try vm.defineBuiltin("char-ready?", builtinCharReady);
    try vm.defineBuiltin("u8-ready?", builtinU8Ready);
    try vm.defineBuiltin("read", builtinRead);
    try vm.defineBuiltin("read-char", builtinReadChar);
    try vm.defineBuiltin("peek-char", builtinPeekChar);
    try vm.defineBuiltin("read-line", builtinReadLine);
    try vm.defineBuiltin("read-string", builtinReadString);
    try vm.defineBuiltin("read-u8", builtinReadU8);
    try vm.defineBuiltin("peek-u8", builtinPeekU8);
    try vm.defineBuiltin("read-bytevector", builtinReadBytevector);
    try vm.defineBuiltin("read-bytevector!", builtinReadBytevectorInto);
    try vm.defineBuiltin("write", builtinWrite);
    try vm.defineBuiltin("write-simple", builtinWrite);
    try vm.defineBuiltin("write-shared", builtinWriteShared);
    try vm.defineBuiltin("display", builtinDisplay);
    try vm.defineBuiltin("newline", builtinNewline);
    try vm.defineBuiltin("write-char", builtinWriteChar);
    try vm.defineBuiltin("write-string", builtinWriteString);
    try vm.defineBuiltin("write-u8", builtinWriteU8);
    try vm.defineBuiltin("write-bytevector", builtinWriteBytevector);
    try vm.defineBuiltin("flush-output-port", builtinFlushOutputPort);
}

fn builtinInputPortPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .port and isInput(args[0].port.kind) };
}

fn builtinOutputPortPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .port and isOutput(args[0].port.kind) };
}

fn builtinTextualPortPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .port and isTextual(args[0].port.kind) };
}

fn builtinBinaryPortPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .port and isBinary(args[0].port.kind) };
}

fn builtinInputPortOpenPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port) return error.TypeMismatch;
    return .{ .boolean = isInput(args[0].port.kind) and args[0].port.open };
}

fn builtinOutputPortOpenPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port) return error.TypeMismatch;
    return .{ .boolean = isOutput(args[0].port.kind) and args[0].port.open };
}

fn builtinCurrentInputPort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return newPort(vm, .current_input);
}

fn builtinCurrentOutputPort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return newPort(vm, .current_output);
}

fn builtinCurrentErrorPort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return newPort(vm, .current_error);
}

fn builtinOpenInputString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const value = try newPort(vm, .input_string);
    value.port.input_text = args[0].string.bytes;
    return value;
}

fn builtinOpenOutputString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return newPort(vm, .output_string);
}

fn builtinGetOutputString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port or args[0].port.kind != .output_string) return error.TypeMismatch;
    return value_mod.copyString(vm.allocator, args[0].port.output_text.items);
}

fn builtinOpenInputBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .bytevector) return error.TypeMismatch;
    const value = try newPort(vm, .input_bytevector);
    value.port.input_bytes = args[0].bytevector;
    return value;
}

fn builtinOpenOutputBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return newPort(vm, .output_bytevector);
}

fn builtinGetOutputBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port or args[0].port.kind != .output_bytevector) return error.TypeMismatch;
    return .{ .bytevector = try vm.allocator.dupe(u8, args[0].port.output_bytes.items) };
}

fn builtinOpenInputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const io = vm.system_io orelse return raiseFileError(vm, "cannot open input file", &.{args[0]});
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, args[0].string.bytes, vm.allocator, .limited(16 * 1024 * 1024)) catch {
        return raiseFileError(vm, "cannot open input file", &.{args[0]});
    };
    const value = try newPort(vm, .input_file_text);
    value.port.input_text = bytes;
    return value;
}

fn builtinOpenOutputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    if (vm.system_io == null) return raiseFileError(vm, "cannot open output file", &.{args[0]});
    const value = try newPort(vm, .output_file_text);
    value.port.file_path = try vm.allocator.dupe(u8, args[0].string.bytes);
    return value;
}

fn builtinOpenBinaryInputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    const io = vm.system_io orelse return raiseFileError(vm, "cannot open binary input file", &.{args[0]});
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, args[0].string.bytes, vm.allocator, .limited(16 * 1024 * 1024)) catch {
        return raiseFileError(vm, "cannot open binary input file", &.{args[0]});
    };
    const value = try newPort(vm, .input_file_binary);
    value.port.input_bytes = bytes;
    return value;
}

fn builtinOpenBinaryOutputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .string) return error.TypeMismatch;
    if (vm.system_io == null) return raiseFileError(vm, "cannot open binary output file", &.{args[0]});
    const value = try newPort(vm, .output_file_binary);
    value.port.file_path = try vm.allocator.dupe(u8, args[0].string.bytes);
    return value;
}

fn builtinCallWithInputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .string) return error.TypeMismatch;
    const port_value = try builtinOpenInputFile(vm, args[0..1]);
    const result = vm.apply(args[1], &.{port_value}) catch |err| {
        _ = closePort(vm, port_value.port) catch {};
        return err;
    };
    try closePort(vm, port_value.port);
    return result;
}

fn builtinCallWithOutputFile(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 2 or args[0] != .string) return error.TypeMismatch;
    const port_value = try builtinOpenOutputFile(vm, args[0..1]);
    const result = vm.apply(args[1], &.{port_value}) catch |err| {
        _ = closePort(vm, port_value.port) catch {};
        return err;
    };
    try closePort(vm, port_value.port);
    return result;
}

fn builtinClosePort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port) return error.TypeMismatch;
    try closePort(vm, args[0].port);
    return .nil;
}

fn builtinCloseInputPort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port or !isInput(args[0].port.kind)) return error.TypeMismatch;
    try closePort(vm, args[0].port);
    return .nil;
}

fn builtinCloseOutputPort(vm: *Vm, args: []const Value) Error!Value {
    if (args.len != 1 or args[0] != .port or !isOutput(args[0].port.kind)) return error.TypeMismatch;
    try closePort(vm, args[0].port);
    return .nil;
}

fn builtinEofObject(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 0) return error.ArityMismatch;
    return .eof_object;
}

fn builtinEofObjectPred(_: *Vm, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    return .{ .boolean = args[0] == .eof_object };
}

fn builtinCharReady(vm: *Vm, args: []const Value) Error!Value {
    const port = try inputPortArg(vm, args, .text);
    if (port.kind == .current_input) return .{ .boolean = false };
    try ensureOpen(vm, port);
    return .{ .boolean = port.position < port.input_text.len };
}

fn builtinU8Ready(vm: *Vm, args: []const Value) Error!Value {
    const port = try inputPortArg(vm, args, .binary);
    try ensureOpen(vm, port);
    return .{ .boolean = port.position < port.input_bytes.len };
}

fn builtinRead(vm: *Vm, args: []const Value) Error!Value {
    const port = try inputPortArg(vm, args, .text);
    try ensureOpen(vm, port);
    if (port.kind == .current_input) return .eof_object;
    const next = reader.readNext(vm.allocator, port.input_text, port.position) catch |err| {
        return raiseReadError(vm, @errorName(err), &.{});
    };
    if (next == null) return .eof_object;
    port.position = next.?.next_index;
    return next.?.value;
}

fn builtinReadChar(vm: *Vm, args: []const Value) Error!Value {
    return readChar(vm, try inputPortArg(vm, args, .text), true);
}

fn builtinPeekChar(vm: *Vm, args: []const Value) Error!Value {
    return readChar(vm, try inputPortArg(vm, args, .text), false);
}

fn builtinReadLine(vm: *Vm, args: []const Value) Error!Value {
    const port = try inputPortArg(vm, args, .text);
    try ensureOpen(vm, port);
    if (port.kind == .current_input or port.position >= port.input_text.len) return .eof_object;
    const start = port.position;
    while (port.position < port.input_text.len and port.input_text[port.position] != '\n') {
        port.position += 1;
    }
    var end = port.position;
    if (end > start and port.input_text[end - 1] == '\r') end -= 1;
    if (port.position < port.input_text.len and port.input_text[port.position] == '\n') port.position += 1;
    return value_mod.copyString(vm.allocator, port.input_text[start..end]);
}

fn builtinReadString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const count = try expectIndex(args[0]);
    const port = try inputPortArg(vm, args[1..], .text);
    try ensureOpen(vm, port);
    if (port.kind == .current_input or port.position >= port.input_text.len) return .eof_object;
    const end = @min(port.position + count, port.input_text.len);
    const text = try vm.allocator.dupe(u8, port.input_text[port.position..end]);
    port.position = end;
    return value_mod.ownedString(vm.allocator, text);
}

fn builtinReadU8(vm: *Vm, args: []const Value) Error!Value {
    return readU8(vm, try inputPortArg(vm, args, .binary), true);
}

fn builtinPeekU8(vm: *Vm, args: []const Value) Error!Value {
    return readU8(vm, try inputPortArg(vm, args, .binary), false);
}

fn builtinReadBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const count = try expectIndex(args[0]);
    const port = try inputPortArg(vm, args[1..], .binary);
    try ensureOpen(vm, port);
    if (port.position >= port.input_bytes.len) return .eof_object;
    const end = @min(port.position + count, port.input_bytes.len);
    const bytes = try vm.allocator.dupe(u8, port.input_bytes[port.position..end]);
    port.position = end;
    return .{ .bytevector = bytes };
}

fn builtinReadBytevectorInto(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 2 or args.len > 4 or args[0] != .bytevector) return error.TypeMismatch;
    const port_value = args[1];
    if (port_value != .port or !isBinary(port_value.port.kind) or !isInput(port_value.port.kind)) return error.TypeMismatch;
    const port = port_value.port;
    try ensureOpen(vm, port);
    if (port.position >= port.input_bytes.len) return .eof_object;
    const range = try optionalRange(args, args[0].bytevector.len, 2);
    const count = @min(range.end - range.start, port.input_bytes.len - port.position);
    @memcpy(args[0].bytevector[range.start .. range.start + count], port.input_bytes[port.position .. port.position + count]);
    port.position += count;
    return .{ .integer = @intCast(count) };
}

fn builtinWrite(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const port = try outputPortArg(vm, args[1..], .text);
    try writeValue(vm, port, args[0], false);
    return .nil;
}

fn builtinWriteShared(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const port = try outputPortArg(vm, args[1..], .text);
    try ensureOpen(vm, port);
    if (port.kind == .current_output or port.kind == .current_error) return .nil;
    if (port.kind != .output_string) return error.TypeMismatch;
    try appendWritableShared(vm, &port.output_text, args[0]);
    return .nil;
}

fn builtinDisplay(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const port = try outputPortArg(vm, args[1..], .text);
    try writeValue(vm, port, args[0], true);
    return .nil;
}

fn builtinNewline(vm: *Vm, args: []const Value) Error!Value {
    const port = try outputPortArg(vm, args, .text);
    try appendOutputText(vm, port, "\n");
    return .nil;
}

fn builtinWriteChar(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2 or args[0] != .char) return error.TypeMismatch;
    const port = try outputPortArg(vm, args[1..], .text);
    var buffer: [4]u8 = undefined;
    const len = std.unicode.utf8Encode(args[0].char, &buffer) catch return error.TypeMismatch;
    try appendOutputText(vm, port, buffer[0..len]);
    return .nil;
}

fn builtinWriteString(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 4 or args[0] != .string) return error.TypeMismatch;
    const port = try outputPortArg(vm, if (args.len >= 2) args[1..2] else &.{}, .text);
    const text = args[0].string.bytes;
    const range = try optionalRange(args, text.len, 2);
    try appendOutputText(vm, port, text[range.start..range.end]);
    return .nil;
}

fn builtinWriteU8(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 2) return error.ArityMismatch;
    const byte = try expectByte(args[0]);
    const port = try outputPortArg(vm, args[1..], .binary);
    try appendOutputByte(vm, port, byte);
    return .nil;
}

fn builtinWriteBytevector(vm: *Vm, args: []const Value) Error!Value {
    if (args.len < 1 or args.len > 4 or args[0] != .bytevector) return error.TypeMismatch;
    const port = try outputPortArg(vm, if (args.len >= 2) args[1..2] else &.{}, .binary);
    const range = try optionalRange(args, args[0].bytevector.len, 2);
    try appendOutputBytes(vm, port, args[0].bytevector[range.start..range.end]);
    return .nil;
}

fn builtinFlushOutputPort(vm: *Vm, args: []const Value) Error!Value {
    const port = try outputPortArg(vm, args, .any);
    try flushOutputPort(vm, port);
    return .nil;
}

const PortMode = enum { any, text, binary };

fn inputPortArg(vm: *Vm, args: []const Value, mode: PortMode) Error!*Port {
    if (args.len == 0) {
        const value = try newPort(vm, .current_input);
        return value.port;
    }
    if (args.len != 1 or args[0] != .port or !isInput(args[0].port.kind)) return error.TypeMismatch;
    if (mode == .text and !isTextual(args[0].port.kind)) return error.TypeMismatch;
    if (mode == .binary and !isBinary(args[0].port.kind)) return error.TypeMismatch;
    return args[0].port;
}

fn outputPortArg(vm: *Vm, args: []const Value, mode: PortMode) Error!*Port {
    if (args.len == 0) {
        const value = try newPort(vm, .current_output);
        return value.port;
    }
    if (args.len != 1 or args[0] != .port or !isOutput(args[0].port.kind)) return error.TypeMismatch;
    if (mode == .text and !isTextual(args[0].port.kind)) return error.TypeMismatch;
    if (mode == .binary and !isBinary(args[0].port.kind)) return error.TypeMismatch;
    return args[0].port;
}

fn readChar(vm: *Vm, port: *Port, advance: bool) Error!Value {
    try ensureOpen(vm, port);
    if (port.kind == .current_input or port.position >= port.input_text.len) return .eof_object;
    const first = port.input_text[port.position];
    const len = std.unicode.utf8ByteSequenceLength(first) catch return raiseReadError(vm, "invalid utf-8", &.{});
    const end = port.position + @as(usize, len);
    if (end > port.input_text.len) return raiseReadError(vm, "invalid utf-8", &.{});
    const codepoint = std.unicode.utf8Decode(port.input_text[port.position..end]) catch return raiseReadError(vm, "invalid utf-8", &.{});
    if (advance) port.position = end;
    return .{ .char = codepoint };
}

fn readU8(vm: *Vm, port: *Port, advance: bool) Error!Value {
    try ensureOpen(vm, port);
    if (port.position >= port.input_bytes.len) return .eof_object;
    const byte = port.input_bytes[port.position];
    if (advance) port.position += 1;
    return .{ .integer = byte };
}

fn writeValue(vm: *Vm, port: *Port, value: Value, display: bool) Error!void {
    try ensureOpen(vm, port);
    if (port.kind == .current_output or port.kind == .current_error) return;
    if (port.kind != .output_string and port.kind != .output_file_text) return error.TypeMismatch;
    if (display and value == .string) {
        try appendOutputText(vm, port, value.string.bytes);
        return;
    }
    if (display and value == .char) {
        var buffer: [4]u8 = undefined;
        const len = std.unicode.utf8Encode(value.char, &buffer) catch return error.TypeMismatch;
        try appendOutputText(vm, port, buffer[0..len]);
        return;
    }
    try appendWritable(vm, &port.output_text, value, display);
}

fn appendWritable(vm: *Vm, out: *std.ArrayList(u8), value: Value, display: bool) Error!void {
    if (value == .pair) {
        try appendPair(vm, out, value.pair, display);
        return;
    }
    const rendered = try format.alloc(vm.allocator, value);
    try out.appendSlice(vm.allocator, rendered);
}

fn appendWritableShared(vm: *Vm, out: *std.ArrayList(u8), value: Value) Error!void {
    var writer = SharedWriter.init(vm, out);
    try writer.analyze(value);
    try writer.assignLabels();
    try writer.append(value);
}

const SharedWriter = struct {
    vm: *Vm,
    out: *std.ArrayList(u8),
    counts: std.AutoHashMap(usize, usize),
    labels: std.AutoHashMap(usize, usize),
    emitted: std.AutoHashMap(usize, void),

    fn init(vm: *Vm, out: *std.ArrayList(u8)) SharedWriter {
        return .{
            .vm = vm,
            .out = out,
            .counts = std.AutoHashMap(usize, usize).init(vm.allocator),
            .labels = std.AutoHashMap(usize, usize).init(vm.allocator),
            .emitted = std.AutoHashMap(usize, void).init(vm.allocator),
        };
    }

    fn analyze(self: *SharedWriter, value: Value) Error!void {
        switch (value) {
            .pair => |pair| {
                const id = pairId(pair);
                const entry = try self.counts.getOrPut(id);
                if (entry.found_existing) {
                    entry.value_ptr.* += 1;
                    return;
                }
                entry.value_ptr.* = 1;
                try self.analyze(pair.car);
                try self.analyze(pair.cdr);
            },
            .vector => |vector| {
                const id = vectorId(vector);
                const entry = try self.counts.getOrPut(id);
                if (entry.found_existing) {
                    entry.value_ptr.* += 1;
                    return;
                }
                entry.value_ptr.* = 1;
                for (vector.items) |item| try self.analyze(item);
            },
            else => {},
        }
    }

    fn assignLabels(self: *SharedWriter) Error!void {
        var next_label: usize = 0;
        var it = self.counts.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.* > 1) {
                try self.labels.put(entry.key_ptr.*, next_label);
                next_label += 1;
            }
        }
    }

    fn append(self: *SharedWriter, value: Value) Error!void {
        switch (value) {
            .pair => |pair| try self.appendObject(.{ .pair = pair }, pairId(pair)),
            .vector => |vector| try self.appendObject(.{ .vector = vector }, vectorId(vector)),
            else => try appendWritable(self.vm, self.out, value, false),
        }
    }

    fn appendObject(self: *SharedWriter, value: Value, id: usize) Error!void {
        if (self.labels.get(id)) |label| {
            if (self.emitted.contains(id)) {
                try self.out.print(self.vm.allocator, "#{}#", .{label});
                return;
            }
            try self.out.print(self.vm.allocator, "#{}=", .{label});
            try self.emitted.put(id, {});
        }

        switch (value) {
            .pair => |pair| try self.appendPair(pair),
            .vector => |vector| try self.appendVector(vector),
            else => unreachable,
        }
    }

    fn appendPair(self: *SharedWriter, pair: *Pair) Error!void {
        try self.out.append(self.vm.allocator, '(');
        var current: Value = .{ .pair = pair };
        var first = true;
        while (current == .pair) {
            if (!first) try self.out.append(self.vm.allocator, ' ');
            try self.append(current.pair.car);
            const tail = current.pair.cdr;
            if (tail == .pair and self.labels.get(pairId(tail.pair)) != null) {
                try self.out.appendSlice(self.vm.allocator, " . ");
                try self.append(tail);
                try self.out.append(self.vm.allocator, ')');
                return;
            }
            current = tail;
            first = false;
        }
        if (current != .nil) {
            try self.out.appendSlice(self.vm.allocator, " . ");
            try self.append(current);
        }
        try self.out.append(self.vm.allocator, ')');
    }

    fn appendVector(self: *SharedWriter, vector: *value_mod.Vector) Error!void {
        try self.out.appendSlice(self.vm.allocator, "#(");
        for (vector.items, 0..) |item, index| {
            if (index != 0) try self.out.append(self.vm.allocator, ' ');
            try self.append(item);
        }
        try self.out.append(self.vm.allocator, ')');
    }
};

fn pairId(pair: *Pair) usize {
    return (@intFromPtr(pair) *% 2) | 0;
}

fn vectorId(vector: *value_mod.Vector) usize {
    return (@intFromPtr(vector) *% 2) | 1;
}

fn appendPair(vm: *Vm, out: *std.ArrayList(u8), pair: *Pair, display: bool) Error!void {
    const cyclic_head = tailContainsPair(pair.cdr, pair);
    if (cyclic_head) try out.appendSlice(vm.allocator, "#0=");
    try out.append(vm.allocator, '(');
    var current: Value = .{ .pair = pair };
    var first = true;
    while (current == .pair) {
        if (cyclic_head and !first and current.pair == pair) {
            try out.appendSlice(vm.allocator, " . #0#");
            try out.append(vm.allocator, ')');
            return;
        }
        if (!first) try out.append(vm.allocator, ' ');
        try appendWritable(vm, out, current.pair.car, display);
        current = current.pair.cdr;
        first = false;
    }
    if (current != .nil) {
        try out.appendSlice(vm.allocator, " . ");
        try appendWritable(vm, out, current, display);
    }
    try out.append(vm.allocator, ')');
}

fn appendOutputText(vm: *Vm, port: *Port, text: []const u8) Error!void {
    try ensureOpen(vm, port);
    if (port.kind == .current_output or port.kind == .current_error) return;
    if (port.kind != .output_string and port.kind != .output_file_text) return error.TypeMismatch;
    try port.output_text.appendSlice(vm.allocator, text);
}

fn appendOutputByte(vm: *Vm, port: *Port, byte: u8) Error!void {
    try ensureOpen(vm, port);
    if (port.kind != .output_bytevector and port.kind != .output_file_binary) return error.TypeMismatch;
    try port.output_bytes.append(vm.allocator, byte);
}

fn appendOutputBytes(vm: *Vm, port: *Port, bytes: []const u8) Error!void {
    try ensureOpen(vm, port);
    if (port.kind != .output_bytevector and port.kind != .output_file_binary) return error.TypeMismatch;
    try port.output_bytes.appendSlice(vm.allocator, bytes);
}

fn ensureOpen(vm: *Vm, port: *Port) Error!void {
    if (!port.open) _ = try raiseRuntimeError(vm, "port is closed", &.{});
}

fn closePort(vm: *Vm, port: *Port) Error!void {
    if (!port.open) return;
    try flushOutputPort(vm, port);
    port.open = false;
}

fn flushOutputPort(vm: *Vm, port: *Port) Error!void {
    if (port.kind != .output_file_text and port.kind != .output_file_binary) return;
    const io = vm.system_io orelse {
        _ = try raiseFileError(vm, "cannot write output file", &.{});
        return;
    };
    const data = switch (port.kind) {
        .output_file_text => port.output_text.items,
        .output_file_binary => port.output_bytes.items,
        else => unreachable,
    };
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = port.file_path, .data = data }) catch {
        _ = try raiseFileError(vm, "cannot write output file", &.{});
        return;
    };
}

fn newPort(vm: *Vm, kind: PortKind) Error!Value {
    const port = try vm.allocator.create(Port);
    port.* = .{ .kind = kind };
    return .{ .port = port };
}

fn raiseRuntimeError(vm: *Vm, message: []const u8, irritants: []const Value) Error!Value {
    return vm.raiseException(.{ .error_object = try exceptions.newErrorObject(vm, message, irritants, false, false) });
}

fn raiseReadError(vm: *Vm, message: []const u8, irritants: []const Value) Error!Value {
    return vm.raiseException(.{ .error_object = try exceptions.newErrorObject(vm, message, irritants, false, true) });
}

fn raiseFileError(vm: *Vm, message: []const u8, irritants: []const Value) Error!Value {
    return vm.raiseException(.{ .error_object = try exceptions.newErrorObject(vm, message, irritants, true, false) });
}

fn isInput(kind: PortKind) bool {
    return switch (kind) {
        .input_string, .input_file_text, .input_file_binary, .input_bytevector, .current_input => true,
        else => false,
    };
}

fn isOutput(kind: PortKind) bool {
    return switch (kind) {
        .output_string, .output_file_text, .output_file_binary, .output_bytevector, .current_output, .current_error => true,
        else => false,
    };
}

fn isTextual(kind: PortKind) bool {
    return switch (kind) {
        .input_string, .input_file_text, .output_string, .output_file_text, .current_input, .current_output, .current_error => true,
        else => false,
    };
}

fn isBinary(kind: PortKind) bool {
    return switch (kind) {
        .input_bytevector, .output_bytevector, .input_file_binary, .output_file_binary => true,
        else => false,
    };
}

fn tailContainsPair(value: Value, target: *Pair) bool {
    var current = value;
    while (current == .pair) {
        if (current.pair == target) return true;
        current = current.pair.cdr;
    }
    return false;
}
