const std = @import("std");
const ziglet = @import("ziglet");

const max_reported_failures = 20;

const GroupStats = struct {
    name: []const u8,
    discovered: usize = 0,
    passed: usize = 0,
    failed: usize = 0,
    unsupported: usize = 0,
    parse_errors: usize = 0,
    eval_errors: usize = 0,
};

const Stats = struct {
    suite_groups: usize = 0,
    discovered: usize = 0,
    passed: usize = 0,
    failed: usize = 0,
    unsupported: usize = 0,
    unsupported_explicit: usize = 0,
    parse_errors: usize = 0,
    eval_errors: usize = 0,
    reported_failures: usize = 0,
    reported_unsupported: usize = 0,
    current_group: []const u8 = "top-level",
    current_group_index: ?usize = null,
    groups: std.ArrayList(GroupStats) = .empty,

    fn covered(self: Stats) usize {
        return self.passed + self.failed + self.unsupported;
    }

    fn startGroup(self: *Stats, allocator: std.mem.Allocator, name: []const u8) !void {
        self.suite_groups += 1;
        self.current_group = name;
        try self.groups.append(allocator, .{ .name = name });
        self.current_group_index = self.groups.items.len - 1;
    }

    fn markUnsupported(self: *Stats, count: usize) void {
        self.discovered += count;
        self.unsupported += count;
        if (self.current_group_index) |index| {
            self.groups.items[index].discovered += count;
            self.groups.items[index].unsupported += count;
        }
    }

    fn recordPass(self: *Stats) void {
        self.discovered += 1;
        self.passed += 1;
        if (self.current_group_index) |index| {
            self.groups.items[index].discovered += 1;
            self.groups.items[index].passed += 1;
        }
    }

    fn recordFailure(self: *Stats, comptime fmt: []const u8, args: anytype) void {
        self.discovered += 1;
        self.failed += 1;
        if (self.current_group_index) |index| {
            self.groups.items[index].discovered += 1;
            self.groups.items[index].failed += 1;
        }
        if (self.reported_failures < max_reported_failures) {
            std.debug.print("FAIL [{s}] ", .{self.current_group});
            std.debug.print(fmt, args);
            if (active_form_source) |source| {
                const trimmed = std.mem.trim(u8, source, " \t\r\n");
                std.debug.print("; form: {s}", .{trimmed[0..@min(trimmed.len, 180)]});
            }
            std.debug.print("\n", .{});
            self.reported_failures += 1;
        }
    }

    fn recordUnsupported(self: *Stats, count: usize) void {
        self.unsupported_explicit += count;
        self.markUnsupported(count);
    }

    fn recordParseError(self: *Stats) void {
        self.parse_errors += 1;
        if (self.current_group_index) |index| self.groups.items[index].parse_errors += 1;
    }

    fn recordEvalError(self: *Stats) void {
        self.eval_errors += 1;
        if (self.current_group_index) |index| self.groups.items[index].eval_errors += 1;
    }
};

var active_stats: ?*Stats = null;
var active_form_source: ?[]const u8 = null;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) {
        std.debug.print("usage: ziglet-r7rs-external-runner <r7rs-tests.scm>\n", .{});
        std.process.exit(2);
    }

    const source = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(8 * 1024 * 1024));
    defer init.gpa.free(source);

    var vm = try ziglet.Vm.initWithOptions(init.gpa, .{
        .system_io = init.io,
        .environ_map = init.environ_map,
        .command_line = args,
    });
    defer vm.deinit();
    try installHarness(&vm);

    var stats: Stats = .{};
    defer stats.groups.deinit(vm.allocator);
    active_stats = &stats;
    defer active_stats = null;

    const forms = try splitTopLevelForms(init.gpa, source);
    defer init.gpa.free(forms);

    for (forms) |form_source| {
        active_form_source = form_source;
        defer active_form_source = null;

        const test_count = estimateTests(form_source);
        const before = stats.covered();

        const form = ziglet.readOne(vm.allocator, form_source) catch |err| {
            if (test_count != 0) {
                stats.recordParseError();
                stats.markUnsupported(test_count);
                if (stats.reported_unsupported < max_reported_failures) {
                    reportUnsupported("parse", &stats, err, form_source);
                    stats.reported_unsupported += 1;
                }
            }
            continue;
        };

        runForm(&vm, form, &stats) catch |err| {
            stats.recordEvalError();
            const covered_delta = stats.covered() - before;
            if (test_count > covered_delta) stats.markUnsupported(test_count - covered_delta);
            if (test_count != 0 and stats.reported_unsupported < max_reported_failures) {
                reportUnsupported("eval", &stats, err, form_source);
                stats.reported_unsupported += 1;
            }
            continue;
        };
    }

    const attempted = stats.passed + stats.failed;
    const percent = if (stats.discovered == 0)
        0.0
    else
        (@as(f64, @floatFromInt(stats.passed)) * 100.0) / @as(f64, @floatFromInt(stats.discovered));

    std.debug.print(
        \\ziglet external R7RS suite summary
        \\  source: {s}
        \\  suite groups: {}
        \\  discovered tests: {}
        \\  attempted tests: {}
        \\  passed: {}
        \\  failed: {}
        \\  unsupported: {}
        \\  explicit unsupported tests: {}
        \\  pass percent: {d:.2}%
        \\  parse-error forms with tests: {}
        \\  eval-error forms: {}
        \\
    , .{
        args[1],
        stats.suite_groups,
        stats.discovered,
        attempted,
        stats.passed,
        stats.failed,
        stats.unsupported,
        stats.unsupported_explicit,
        percent,
        stats.parse_errors,
        stats.eval_errors,
    });

    std.debug.print("  by group:\n", .{});
    for (stats.groups.items) |group| {
        if (group.discovered == 0 and group.passed == 0 and group.failed == 0 and group.unsupported == 0) continue;
        const group_percent = if (group.discovered == 0)
            0.0
        else
            (@as(f64, @floatFromInt(group.passed)) * 100.0) / @as(f64, @floatFromInt(group.discovered));
        std.debug.print("    {s}: {}/{} passed ({d:.2}%), failed {}, unsupported {}, parse {}, eval {}\n", .{
            group.name,
            group.passed,
            group.discovered,
            group_percent,
            group.failed,
            group.unsupported,
            group.parse_errors,
            group.eval_errors,
        });
    }

    if (stats.failed != 0 or stats.unsupported != 0) return error.R7RSSuiteIncomplete;
}

fn installHarness(vm: *ziglet.Vm) ziglet.core.Error!void {
    try vm.defineBuiltin("test", builtinTest);
    try vm.defineBuiltin("test-assert", builtinTestAssert);
    try vm.defineBuiltin("test-write-syntax", builtinTestWriteSyntax);
    try vm.defineBuiltin("test-numeric-syntax", builtinTestNumericSyntax);
    try vm.defineBuiltin("test-begin", builtinNoop);
    try vm.defineBuiltin("test-end", builtinNoop);
}

fn runForm(vm: *ziglet.Vm, form: ziglet.Value, stats: *Stats) !void {
    if (callName(form)) |name| {
        if (std.mem.eql(u8, name, "test-begin")) return runTestBegin(vm, form, stats);
        if (std.mem.eql(u8, name, "import") or
            std.mem.eql(u8, name, "test-end") or
            std.mem.eql(u8, name, "define-library"))
        {
            return;
        }
        if (std.mem.eql(u8, name, "test-error")) return runTestError(vm, form, stats);
        if (std.mem.eql(u8, name, "test-values")) return runTestValues(vm, form, stats);
    }

    _ = try vm.eval(vm.global, form);
}

fn runTestBegin(vm: *ziglet.Vm, form: ziglet.Value, stats: *Stats) !void {
    const args = try ziglet.core.listToSlice(vm.allocator, form.pair.cdr);
    if (args.len > 0 and args[0] == .string) {
        try stats.startGroup(vm.allocator, args[0].string.bytes);
    }
}

fn runTestError(vm: *ziglet.Vm, form: ziglet.Value, stats: *Stats) !void {
    const args = try ziglet.core.listToSlice(vm.allocator, form.pair.cdr);
    if (args.len < 1 or args.len > 2) {
        stats.recordFailure("test-error arity mismatch", .{});
        return;
    }

    const expr = args[args.len - 1];
    _ = vm.eval(vm.global, expr) catch {
        stats.recordPass();
        return;
    };
    stats.recordFailure("test-error expected an error", .{});
}

fn runTestValues(vm: *ziglet.Vm, form: ziglet.Value, stats: *Stats) !void {
    const args = try ziglet.core.listToSlice(vm.allocator, form.pair.cdr);
    if (args.len != 2) {
        stats.recordFailure("test-values arity mismatch", .{});
        return;
    }

    const expected = try vm.unpackValues(try vm.eval(vm.global, args[0]));
    const actual = try vm.unpackValues(try vm.eval(vm.global, args[1]));
    if (expected.len != actual.len) {
        stats.recordFailure("test-values length mismatch: expected {}, got {}", .{ expected.len, actual.len });
        return;
    }
    for (expected, actual) |expected_value, actual_value| {
        if (!testEqual(expected_value, actual_value)) {
            const expected_text = ziglet.formatAlloc(vm.allocator, expected_value) catch "<format-error>";
            const actual_text = ziglet.formatAlloc(vm.allocator, actual_value) catch "<format-error>";
            stats.recordFailure("test-values expected {s}, got {s}", .{ expected_text, actual_text });
            return;
        }
    }
    stats.recordPass();
}

fn builtinTest(vm: *ziglet.Vm, args: []const ziglet.Value) ziglet.core.Error!ziglet.Value {
    const stats = active_stats orelse return .nil;
    if (args.len != 2 and args.len != 3) {
        stats.recordFailure("test arity mismatch: {}", .{args.len});
        return .nil;
    }

    const expected = args[args.len - 2];
    const actual = args[args.len - 1];
    if (testEqual(expected, actual)) {
        stats.recordPass();
    } else {
        const expected_text = ziglet.formatAlloc(vm.allocator, expected) catch "<format-error>";
        const actual_text = ziglet.formatAlloc(vm.allocator, actual) catch "<format-error>";
        stats.recordFailure("expected {s}, got {s}", .{ expected_text, actual_text });
    }
    return .nil;
}

fn testEqual(expected: ziglet.Value, actual: ziglet.Value) bool {
    if (ziglet.Value.equal(expected, actual)) return true;
    return switch (expected) {
        .integer => |left| switch (actual) {
            .rational => |right| right.denominator == 1 and right.numerator == left,
            .real => |right| realClose(@floatFromInt(left), right),
            else => false,
        },
        .rational => |left| switch (actual) {
            .integer => |right| left.denominator == 1 and left.numerator == right,
            .rational => |right| left.compare(right) == .eq,
            .real => |right| realClose(left.toReal(), right),
            else => false,
        },
        .real => |left| switch (actual) {
            .integer => |right| realClose(left, @floatFromInt(right)),
            .rational => |right| realClose(left, right.toReal()),
            .real => |right| realClose(left, right),
            else => false,
        },
        .complex => |left| actual == .complex and testEqual(left.real, actual.complex.real) and testEqual(left.imaginary, actual.complex.imaginary),
        .pair => |left| actual == .pair and testEqual(left.car, actual.pair.car) and testEqual(left.cdr, actual.pair.cdr),
        .vector => |left| blk: {
            if (actual != .vector or actual.vector.items.len != left.items.len) break :blk false;
            for (left.items, actual.vector.items) |expected_item, actual_item| {
                if (!testEqual(expected_item, actual_item)) break :blk false;
            }
            break :blk true;
        },
        .values => |left| blk: {
            if (actual != .values or actual.values.len != left.len) break :blk false;
            for (left, actual.values) |expected_item, actual_item| {
                if (!testEqual(expected_item, actual_item)) break :blk false;
            }
            break :blk true;
        },
        else => false,
    };
}

fn realClose(expected: f64, actual: f64) bool {
    if (std.math.isNan(expected) or std.math.isNan(actual)) return std.math.isNan(expected) and std.math.isNan(actual);
    if (expected == actual) return true;
    const tolerance = 1e-6 * @max(1.0, @abs(expected));
    return @abs(expected - actual) <= tolerance;
}

fn builtinTestAssert(_: *ziglet.Vm, args: []const ziglet.Value) ziglet.core.Error!ziglet.Value {
    const stats = active_stats orelse return .nil;
    if (args.len < 1 or args.len > 2) {
        stats.recordFailure("test-assert arity mismatch: {}", .{args.len});
        return .nil;
    }

    const value = args[args.len - 1];
    if (value.isTruthy()) {
        stats.recordPass();
    } else {
        stats.recordFailure("test-assert got #f", .{});
    }
    return .nil;
}

fn builtinTestWriteSyntax(vm: *ziglet.Vm, args: []const ziglet.Value) ziglet.core.Error!ziglet.Value {
    const stats = active_stats orelse return .nil;
    if (args.len != 2 or args[0] != .string) {
        stats.recordFailure("test-write-syntax arity/type mismatch", .{});
        return .nil;
    }

    const actual = ziglet.formatAlloc(vm.allocator, args[1]) catch "<format-error>";
    const expected = args[0].string.bytes;
    if (std.mem.eql(u8, expected, actual)) {
        stats.recordPass();
    } else {
        stats.recordFailure("write syntax expected {s}, got {s}", .{ expected, actual });
    }
    return .nil;
}

fn builtinTestNumericSyntax(vm: *ziglet.Vm, args: []const ziglet.Value) ziglet.core.Error!ziglet.Value {
    const stats = active_stats orelse return .nil;
    if (args.len < 2 or args[0] != .string) {
        stats.recordFailure("test-numeric-syntax arity/type mismatch", .{});
        return .nil;
    }

    const input = args[0].string.bytes;
    const value = ziglet.readOne(vm.allocator, input) catch return error.TypeMismatch;
    if (testEqual(args[1], value)) {
        stats.recordPass();
    } else {
        const expected_text = ziglet.formatAlloc(vm.allocator, args[1]) catch "<format-error>";
        const actual_text = ziglet.formatAlloc(vm.allocator, value) catch "<format-error>";
        stats.recordFailure("numeric syntax expected {s}, got {s}", .{ expected_text, actual_text });
    }

    const rendered = ziglet.formatAlloc(vm.allocator, value) catch "<format-error>";
    if (numericSyntaxOutputMatches(input, rendered, args[2..])) {
        stats.recordPass();
    } else {
        stats.recordFailure("numeric syntax write output {s} not accepted", .{rendered});
    }
    return .nil;
}

fn numericSyntaxOutputMatches(input: []const u8, rendered: []const u8, alternates: []const ziglet.Value) bool {
    if (std.mem.eql(u8, input, rendered)) return true;
    for (alternates) |alternate| {
        if (alternate == .string and std.mem.eql(u8, alternate.string.bytes, rendered)) return true;
    }
    return false;
}

fn builtinNoop(_: *ziglet.Vm, _: []const ziglet.Value) ziglet.core.Error!ziglet.Value {
    return .nil;
}

fn reportUnsupported(kind: []const u8, stats: *const Stats, err: anyerror, source: []const u8) void {
    std.debug.print("UNSUPPORTED [{s}] {s} error: {}; {s}\n", .{
        stats.current_group,
        kind,
        err,
        shortSnippet(source),
    });
}

fn shortSnippet(source: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, source, " \t\r\n");
    if (trimmed.len <= 96) return trimmed;
    return trimmed[0..96];
}

fn callName(value: ziglet.Value) ?[]const u8 {
    if (value != .pair or value.pair.car != .symbol) return null;
    return value.pair.car.symbol;
}

fn splitTopLevelForms(allocator: std.mem.Allocator, source: []const u8) ![]const []const u8 {
    var forms: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    var depth: usize = 0;
    var start: ?usize = null;
    var in_string = false;
    var in_bar_symbol = false;
    var line_comment = false;
    var block_comment_depth: usize = 0;

    while (i < source.len) : (i += 1) {
        const ch = source[i];
        const next = if (i + 1 < source.len) source[i + 1] else 0;

        if (line_comment) {
            if (ch == '\n') line_comment = false;
            continue;
        }
        if (block_comment_depth != 0) {
            if (ch == '#' and next == '|') {
                block_comment_depth += 1;
                i += 1;
            } else if (ch == '|' and next == '#') {
                block_comment_depth -= 1;
                i += 1;
            }
            continue;
        }
        if (in_string) {
            if (ch == '\\') {
                i += 1;
            } else if (ch == '"') {
                in_string = false;
            }
            continue;
        }
        if (in_bar_symbol) {
            if (ch == '\\') {
                i += 1;
            } else if (ch == '|') {
                in_bar_symbol = false;
            }
            continue;
        }

        if (ch == ';') {
            line_comment = true;
            continue;
        }
        if (ch == '#' and next == '|') {
            block_comment_depth = 1;
            i += 1;
            continue;
        }
        if (ch == '"') {
            if (start == null and !std.ascii.isWhitespace(ch)) start = i;
            in_string = true;
            continue;
        }
        if (ch == '|') {
            if (start == null and !std.ascii.isWhitespace(ch)) start = i;
            in_bar_symbol = true;
            continue;
        }
        if (std.ascii.isWhitespace(ch) and start == null) continue;

        if (start == null) start = i;

        if (ch == '(') {
            depth += 1;
        } else if (ch == ')') {
            if (depth != 0) depth -= 1;
            if (depth == 0) {
                try forms.append(allocator, source[start.? .. i + 1]);
                start = null;
            }
        } else if (depth == 0 and isTokenDelimiter(next)) {
            try forms.append(allocator, source[start.? .. i + 1]);
            start = null;
        }
    }

    return forms.toOwnedSlice(allocator);
}

fn estimateTests(source: []const u8) usize {
    const count = countHarnessCalls(source);
    if (count != 0) return count;
    if (topLevelHeadToken(source)) |token| {
        if (std.mem.eql(u8, token, "test-numeric-syntax")) return 2;
        if (std.mem.eql(u8, token, "test-write-syntax")) return 1;
    }
    return 0;
}

fn countHarnessCalls(source: []const u8) usize {
    var count: usize = 0;
    var i: usize = 0;
    var in_string = false;
    var in_bar_symbol = false;
    var line_comment = false;
    var block_comment_depth: usize = 0;

    while (i < source.len) : (i += 1) {
        const ch = source[i];
        const next = if (i + 1 < source.len) source[i + 1] else 0;

        if (line_comment) {
            if (ch == '\n') line_comment = false;
            continue;
        }
        if (block_comment_depth != 0) {
            if (ch == '#' and next == '|') {
                block_comment_depth += 1;
                i += 1;
            } else if (ch == '|' and next == '#') {
                block_comment_depth -= 1;
                i += 1;
            }
            continue;
        }
        if (in_string) {
            if (ch == '\\') {
                i += 1;
            } else if (ch == '"') {
                in_string = false;
            }
            continue;
        }
        if (in_bar_symbol) {
            if (ch == '\\') {
                i += 1;
            } else if (ch == '|') {
                in_bar_symbol = false;
            }
            continue;
        }

        if (ch == ';') {
            line_comment = true;
            continue;
        }
        if (ch == '#' and next == '|') {
            block_comment_depth = 1;
            i += 1;
            continue;
        }
        if (ch == '"') {
            in_string = true;
            continue;
        }
        if (ch == '|') {
            in_bar_symbol = true;
            continue;
        }

        if (ch != '(') continue;
        var token_start = i + 1;
        while (token_start < source.len and std.ascii.isWhitespace(source[token_start])) token_start += 1;
        var token_end = token_start;
        while (token_end < source.len and !isTokenDelimiter(source[token_end])) token_end += 1;
        const token = source[token_start..token_end];
        if (isTestToken(token)) count += 1;
    }

    return count;
}

fn topLevelHeadToken(source: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < source.len and std.ascii.isWhitespace(source[i])) i += 1;
    if (i >= source.len or source[i] != '(') return null;
    i += 1;
    while (i < source.len and std.ascii.isWhitespace(source[i])) i += 1;
    const start = i;
    while (i < source.len and !isTokenDelimiter(source[i])) i += 1;
    if (start == i) return null;
    return source[start..i];
}

fn isTestToken(token: []const u8) bool {
    return std.mem.eql(u8, token, "test") or
        std.mem.eql(u8, token, "test-assert") or
        std.mem.eql(u8, token, "test-error") or
        std.mem.eql(u8, token, "test-values");
}

fn isTokenDelimiter(ch: u8) bool {
    return ch == 0 or std.ascii.isWhitespace(ch) or ch == '(' or ch == ')' or ch == '"' or ch == ';';
}
