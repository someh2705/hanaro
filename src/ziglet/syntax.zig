const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");
const lists = @import("lists.zig");

const Error = errors.Error;
const Env = @import("env.zig");
const Vm = @import("vm.zig");
const Pair = value_mod.Pair;
const SyntaxRule = value_mod.SyntaxRule;
const SyntaxRules = value_mod.SyntaxRules;
const Value = value_mod.Value;

const cons = lists.cons;
const listFromSlice = lists.listFromSlice;
const listToSlice = lists.listToSlice;
const listWithTail = lists.listWithTail;

pub fn parseSyntaxRules(vm: *Vm, env: *Env, expr: Value) Error!*SyntaxRules {
    const form = unwrapSyntaxRulesEscape(vm.allocator, expr) catch expr;
    const items = try listToSlice(vm.allocator, form);
    if (items.len < 3 or !isSymbol(items[0], "syntax-rules")) return error.InvalidSpecialForm;

    var index: usize = 1;
    var ellipsis: []const u8 = "...";
    if (items[index] == .symbol) {
        ellipsis = items[index].symbol;
        index += 1;
    }
    if (index >= items.len) return error.InvalidSpecialForm;

    const literal_values = try listToSlice(vm.allocator, items[index]);
    index += 1;

    const literals = try vm.allocator.alloc([]const u8, literal_values.len);
    for (literal_values, literals) |literal, *dest| {
        if (literal != .symbol) return error.InvalidSpecialForm;
        dest.* = literal.symbol;
    }

    if (index >= items.len) return error.InvalidSpecialForm;
    const clauses = try vm.allocator.alloc(SyntaxRule, items.len - index);
    for (items[index..], clauses) |clause, *dest| {
        const parts = try listToSlice(vm.allocator, clause);
        if (parts.len != 2) return error.InvalidSpecialForm;
        dest.* = .{ .pattern = parts[0], .template = parts[1] };
    }

    const rules = try vm.allocator.create(SyntaxRules);
    rules.* = .{
        .ellipsis = ellipsis,
        .literals = literals,
        .clauses = clauses,
        .env = env,
    };
    return rules;
}

pub fn expand(vm: *Vm, invocation_env: *Env, rules: *SyntaxRules, form: Value) Error!Value {
    for (rules.clauses) |clause| {
        var captures = Captures.init(vm.allocator);
        defer captures.deinit();

        if (try matchPattern(vm, rules, invocation_env, clause.pattern, form, &captures, true)) {
            var aliases = AliasStore.init(vm.allocator);
            defer aliases.deinit();
            return expandTemplate(vm, invocation_env, rules, clause.template, &captures, &aliases, null, true);
        }
    }
    return error.NoMatchingSyntaxRule;
}

const Captures = struct {
    allocator: std.mem.Allocator,
    singles: std.StringHashMap(Value),
    repeated: std.StringHashMap(std.ArrayList(Value)),

    fn init(allocator: std.mem.Allocator) Captures {
        return .{
            .allocator = allocator,
            .singles = std.StringHashMap(Value).init(allocator),
            .repeated = std.StringHashMap(std.ArrayList(Value)).init(allocator),
        };
    }

    fn deinit(self: *Captures) void {
        self.singles.deinit();
        self.repeated.deinit();
    }

    fn bindSingle(self: *Captures, name: []const u8, value: Value) Error!bool {
        if (self.singles.get(name)) |existing| return Value.equal(existing, value);
        try self.singles.put(name, value);
        return true;
    }

    fn appendRepeated(self: *Captures, name: []const u8, value: Value) Error!void {
        if (self.repeated.getPtr(name)) |items| {
            try items.append(self.allocator, value);
            return;
        }

        var items: std.ArrayList(Value) = .empty;
        try items.append(self.allocator, value);
        try self.repeated.put(name, items);
    }

    fn repeatedItems(self: *const Captures, name: []const u8) ?[]const Value {
        const items = self.repeated.get(name) orelse return null;
        return items.items;
    }
};

const AliasStore = struct {
    allocator: std.mem.Allocator,
    names: std.StringHashMap([]const u8),

    fn init(allocator: std.mem.Allocator) AliasStore {
        return .{
            .allocator = allocator,
            .names = std.StringHashMap([]const u8).init(allocator),
        };
    }

    fn deinit(self: *AliasStore) void {
        self.names.deinit();
    }

    fn aliasFor(self: *AliasStore, vm: *Vm, env: *Env, name: []const u8, value: Value) Error![]const u8 {
        if (self.names.get(name)) |alias| return alias;
        const alias = try vm.freshSymbol(name);
        try env.define(alias, value);
        try self.names.put(name, alias);
        return alias;
    }
};

const ListParts = struct {
    items: []const Value,
    tail: Value,
};

fn unwrapSyntaxRulesEscape(allocator: std.mem.Allocator, expr: Value) Error!Value {
    if (expr != .pair or !isSymbol(expr.pair.car, "...")) return error.InvalidSpecialForm;
    const items = try listToSlice(allocator, expr.pair.cdr);
    if (items.len != 1) return error.InvalidSpecialForm;
    return items[0];
}

fn matchPattern(vm: *Vm, rules: *const SyntaxRules, use_env: *Env, pattern: Value, datum: Value, captures: *Captures, clause_head: bool) Error!bool {
    return switch (pattern) {
        .symbol => |name| try matchSymbolPattern(vm, rules, use_env, name, datum, captures),
        .pair => try matchListPattern(vm, rules, use_env, pattern, datum, captures, clause_head),
        .vector => |pattern_vector| blk: {
            if (datum != .vector or datum.vector.items.len != pattern_vector.items.len) break :blk false;
            for (pattern_vector.items, datum.vector.items) |pattern_item, datum_item| {
                if (!try matchPattern(vm, rules, use_env, pattern_item, datum_item, captures, false)) break :blk false;
            }
            break :blk true;
        },
        else => Value.equal(pattern, datum),
    };
}

fn matchSymbolPattern(vm: *Vm, rules: *const SyntaxRules, use_env: *Env, name: []const u8, datum: Value, captures: *Captures) Error!bool {
    if (std.mem.eql(u8, name, "_") and !isLiteral(rules, name)) return true;
    if (isLiteral(rules, name) or isEllipsisName(rules, name)) {
        return datum == .symbol and std.mem.eql(u8, datum.symbol, name);
    }
    return captures.bindSingle(name, try protectUseSiteSyntax(vm, use_env, datum));
}

fn matchListPattern(vm: *Vm, rules: *const SyntaxRules, use_env: *Env, pattern: Value, datum: Value, captures: *Captures, clause_head: bool) Error!bool {
    if (datum != .pair and datum != .nil) return false;
    const pattern_parts = try flattenList(vm.allocator, pattern);
    const datum_parts = try flattenList(vm.allocator, datum);

    const ellipsis_index = findPatternEllipsis(rules, pattern_parts.items);
    if (ellipsis_index) |index| {
        return matchListWithEllipsis(vm, rules, use_env, pattern_parts, datum_parts, captures, index, clause_head);
    }

    if (datum_parts.items.len < pattern_parts.items.len) return false;
    if (pattern_parts.tail == .nil and datum_parts.tail != .nil) return false;
    if (pattern_parts.tail == .nil and datum_parts.items.len != pattern_parts.items.len) return false;

    const start: usize = if (clause_head and pattern_parts.items.len != 0) 1 else 0;
    for (pattern_parts.items[start..], start..) |pattern_item, i| {
        if (!try matchPattern(vm, rules, use_env, pattern_item, datum_parts.items[i], captures, false)) return false;
    }

    if (pattern_parts.tail != .nil) {
        const rest = try listWithTail(vm.allocator, datum_parts.items[pattern_parts.items.len..], datum_parts.tail);
        return matchPattern(vm, rules, use_env, pattern_parts.tail, rest, captures, false);
    }
    return true;
}

fn matchListWithEllipsis(
    vm: *Vm,
    rules: *const SyntaxRules,
    use_env: *Env,
    pattern_parts: ListParts,
    datum_parts: ListParts,
    captures: *Captures,
    ellipsis_index: usize,
    clause_head: bool,
) Error!bool {
    const repeated_pattern = pattern_parts.items[ellipsis_index];
    const suffix_start = ellipsis_index + 2;
    const suffix = pattern_parts.items[suffix_start..];
    if (datum_parts.items.len < ellipsis_index + suffix.len) return false;

    const start: usize = if (clause_head and pattern_parts.items.len != 0) 1 else 0;
    for (pattern_parts.items[start..ellipsis_index], start..) |pattern_item, i| {
        if (!try matchPattern(vm, rules, use_env, pattern_item, datum_parts.items[i], captures, false)) return false;
    }

    const repeat_count = datum_parts.items.len - ellipsis_index - suffix.len;
    for (0..repeat_count) |i| {
        var repeated = Captures.init(vm.allocator);
        defer repeated.deinit();
        if (!try matchPattern(vm, rules, use_env, repeated_pattern, datum_parts.items[ellipsis_index + i], &repeated, false)) return false;
        try appendRepeatedCaptures(captures, &repeated);
    }

    const datum_suffix_start = ellipsis_index + repeat_count;
    for (suffix, 0..) |pattern_item, i| {
        if (!try matchPattern(vm, rules, use_env, pattern_item, datum_parts.items[datum_suffix_start + i], captures, false)) return false;
    }

    if (pattern_parts.tail != .nil) {
        return matchPattern(vm, rules, use_env, pattern_parts.tail, datum_parts.tail, captures, false);
    }
    return datum_parts.tail == .nil;
}

fn appendRepeatedCaptures(parent: *Captures, repeated: *const Captures) Error!void {
    var single_it = repeated.singles.iterator();
    while (single_it.next()) |entry| {
        try parent.appendRepeated(entry.key_ptr.*, entry.value_ptr.*);
    }

    var repeated_it = repeated.repeated.iterator();
    while (repeated_it.next()) |entry| {
        for (entry.value_ptr.items) |value| {
            try parent.appendRepeated(entry.key_ptr.*, value);
        }
    }
}

fn expandTemplate(
    vm: *Vm,
    invocation_env: *Env,
    rules: *const SyntaxRules,
    template: Value,
    captures: *const Captures,
    aliases: *AliasStore,
    repeat_index: ?usize,
    ellipsis_enabled: bool,
) Error!Value {
    return switch (template) {
        .symbol => |name| expandTemplateSymbol(vm, invocation_env, rules, name, captures, aliases, repeat_index),
        .pair => expandTemplateList(vm, invocation_env, rules, template, captures, aliases, repeat_index, ellipsis_enabled),
        .vector => |vector| blk: {
            var out: std.ArrayList(Value) = .empty;
            var i: usize = 0;
            while (i < vector.items.len) : (i += 1) {
                if (ellipsis_enabled and i + 1 < vector.items.len and isEllipsisValue(rules, vector.items[i + 1])) {
                    const count = try templateRepeatCount(rules, captures, vector.items[i]);
                    for (0..count) |repeat| {
                        try out.append(vm.allocator, try expandTemplate(vm, invocation_env, rules, vector.items[i], captures, aliases, repeat, ellipsis_enabled));
                    }
                    i += 1;
                } else {
                    try out.append(vm.allocator, try expandTemplate(vm, invocation_env, rules, vector.items[i], captures, aliases, repeat_index, ellipsis_enabled));
                }
            }
            break :blk try value_mod.ownedVector(vm.allocator, try out.toOwnedSlice(vm.allocator));
        },
        else => template,
    };
}

fn expandTemplateSymbol(
    vm: *Vm,
    invocation_env: *Env,
    rules: *const SyntaxRules,
    name: []const u8,
    captures: *const Captures,
    aliases: *AliasStore,
    repeat_index: ?usize,
) Error!Value {
    if (repeat_index) |index| {
        if (captures.repeatedItems(name)) |items| {
            if (index >= items.len) return error.InvalidSpecialForm;
            return items[index];
        }
    } else if (captures.repeatedItems(name) != null) {
        return error.InvalidSpecialForm;
    }

    if (captures.singles.get(name)) |value| return value;
    if (isLiteral(rules, name) or isEllipsisName(rules, name) or isSyntaxKeyword(name)) return .{ .symbol = name };
    if (rules.env.get(name)) |value| {
        return .{ .symbol = try aliases.aliasFor(vm, invocation_env, name, value) };
    }
    return .{ .symbol = name };
}

fn expandTemplateList(
    vm: *Vm,
    invocation_env: *Env,
    rules: *const SyntaxRules,
    template: Value,
    captures: *const Captures,
    aliases: *AliasStore,
    repeat_index: ?usize,
    ellipsis_enabled: bool,
) Error!Value {
    if (ellipsis_enabled and template != .nil and template == .pair and isEllipsisValue(rules, template.pair.car)) {
        const escaped = try listToSlice(vm.allocator, template.pair.cdr);
        if (escaped.len != 1) return error.InvalidSpecialForm;
        return expandTemplate(vm, invocation_env, rules, escaped[0], captures, aliases, repeat_index, false);
    }
    if (template == .pair and isSymbol(template.pair.car, "syntax-rules")) {
        return expandNestedSyntaxRules(vm, invocation_env, rules, template, captures, aliases, repeat_index, ellipsis_enabled);
    }

    const parts = try flattenList(vm.allocator, template);
    var out: std.ArrayList(Value) = .empty;
    var i: usize = 0;
    while (i < parts.items.len) : (i += 1) {
        if (ellipsis_enabled and i + 1 < parts.items.len and isEllipsisValue(rules, parts.items[i + 1])) {
            const count = try templateRepeatCount(rules, captures, parts.items[i]);
            for (0..count) |repeat| {
                try out.append(vm.allocator, try expandTemplate(vm, invocation_env, rules, parts.items[i], captures, aliases, repeat, ellipsis_enabled));
            }
            i += 1;
            continue;
        }
        try out.append(vm.allocator, try expandTemplate(vm, invocation_env, rules, parts.items[i], captures, aliases, repeat_index, ellipsis_enabled));
    }

    const tail = if (parts.tail == .nil)
        @as(Value, .nil)
    else
        try expandTemplate(vm, invocation_env, rules, parts.tail, captures, aliases, repeat_index, ellipsis_enabled);
    return listWithTail(vm.allocator, out.items, tail);
}

fn expandNestedSyntaxRules(
    vm: *Vm,
    invocation_env: *Env,
    outer_rules: *const SyntaxRules,
    template: Value,
    captures: *const Captures,
    aliases: *AliasStore,
    repeat_index: ?usize,
    ellipsis_enabled: bool,
) Error!Value {
    const parts = try listToSlice(vm.allocator, template);
    if (parts.len < 3) return error.InvalidSpecialForm;

    var index: usize = 1;
    var inner_ellipsis: []const u8 = "...";
    if (parts[index] == .symbol) {
        inner_ellipsis = parts[index].symbol;
        index += 1;
    }
    if (index >= parts.len) return error.InvalidSpecialForm;

    const literal_values = try listToSlice(vm.allocator, parts[index]);
    const inner_literals = try vm.allocator.alloc([]const u8, literal_values.len);
    for (literal_values, inner_literals) |literal, *dest| {
        if (literal != .symbol) return error.InvalidSpecialForm;
        dest.* = literal.symbol;
    }
    index += 1;

    var renames = std.StringHashMap([]const u8).init(vm.allocator);
    defer renames.deinit();
    for (parts[index..]) |clause| {
        const clause_parts = try listToSlice(vm.allocator, clause);
        if (clause_parts.len != 2) return error.InvalidSpecialForm;
        try collectInnerPatternVariables(vm, clause_parts[0], inner_literals, inner_ellipsis, &renames, true);
    }

    return expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, template, captures, aliases, &renames, repeat_index, ellipsis_enabled);
}

fn collectInnerPatternVariables(
    vm: *Vm,
    pattern: Value,
    literals: []const []const u8,
    ellipsis: []const u8,
    renames: *std.StringHashMap([]const u8),
    clause_head: bool,
) Error!void {
    switch (pattern) {
        .symbol => |name| try addInnerPatternVariable(vm, name, literals, ellipsis, renames),
        .pair => {
            const parts = try flattenList(vm.allocator, pattern);
            const start: usize = if (clause_head and parts.items.len != 0) 1 else 0;
            var i = start;
            while (i < parts.items.len) : (i += 1) {
                if (i + 1 < parts.items.len and isSymbol(parts.items[i + 1], ellipsis)) {
                    try collectInnerPatternVariables(vm, parts.items[i], literals, ellipsis, renames, false);
                    i += 1;
                    continue;
                }
                try collectInnerPatternVariables(vm, parts.items[i], literals, ellipsis, renames, false);
            }
            if (parts.tail != .nil) try collectInnerPatternVariables(vm, parts.tail, literals, ellipsis, renames, false);
        },
        .vector => |vector| {
            for (vector.items) |item| try collectInnerPatternVariables(vm, item, literals, ellipsis, renames, false);
        },
        else => {},
    }
}

fn addInnerPatternVariable(
    vm: *Vm,
    name: []const u8,
    literals: []const []const u8,
    ellipsis: []const u8,
    renames: *std.StringHashMap([]const u8),
) Error!void {
    if (std.mem.eql(u8, name, "_") or std.mem.eql(u8, name, ellipsis) or literalName(literals, name)) return;
    if (renames.contains(name)) return;
    try renames.put(name, try vm.freshSymbol(name));
}

fn expandNestedSyntaxRulesValue(
    vm: *Vm,
    invocation_env: *Env,
    outer_rules: *const SyntaxRules,
    template: Value,
    captures: *const Captures,
    aliases: *AliasStore,
    renames: *const std.StringHashMap([]const u8),
    repeat_index: ?usize,
    ellipsis_enabled: bool,
) Error!Value {
    return switch (template) {
        .symbol => |name| {
            if (renames.get(name)) |renamed| return .{ .symbol = renamed };
            return expandTemplateSymbol(vm, invocation_env, outer_rules, name, captures, aliases, repeat_index);
        },
        .pair => expandNestedSyntaxRulesList(vm, invocation_env, outer_rules, template, captures, aliases, renames, repeat_index, ellipsis_enabled),
        .vector => |vector| blk: {
            const out = try vm.allocator.alloc(Value, vector.items.len);
            for (vector.items, out) |item, *dest| {
                dest.* = try expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, item, captures, aliases, renames, repeat_index, ellipsis_enabled);
            }
            break :blk try value_mod.ownedVector(vm.allocator, out);
        },
        else => template,
    };
}

fn expandNestedSyntaxRulesList(
    vm: *Vm,
    invocation_env: *Env,
    outer_rules: *const SyntaxRules,
    template: Value,
    captures: *const Captures,
    aliases: *AliasStore,
    renames: *const std.StringHashMap([]const u8),
    repeat_index: ?usize,
    ellipsis_enabled: bool,
) Error!Value {
    if (ellipsis_enabled and template != .nil and template == .pair and isEllipsisValue(outer_rules, template.pair.car)) {
        const escaped = try listToSlice(vm.allocator, template.pair.cdr);
        if (escaped.len != 1) return error.InvalidSpecialForm;
        return expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, escaped[0], captures, aliases, renames, repeat_index, false);
    }

    const parts = try flattenList(vm.allocator, template);
    var out: std.ArrayList(Value) = .empty;
    var i: usize = 0;
    while (i < parts.items.len) : (i += 1) {
        if (ellipsis_enabled and i + 1 < parts.items.len and isEllipsisValue(outer_rules, parts.items[i + 1])) {
            const count = try templateRepeatCount(outer_rules, captures, parts.items[i]);
            for (0..count) |repeat| {
                try out.append(vm.allocator, try expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, parts.items[i], captures, aliases, renames, repeat, ellipsis_enabled));
            }
            i += 1;
            continue;
        }
        try out.append(vm.allocator, try expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, parts.items[i], captures, aliases, renames, repeat_index, ellipsis_enabled));
    }

    const tail = if (parts.tail == .nil)
        @as(Value, .nil)
    else
        try expandNestedSyntaxRulesValue(vm, invocation_env, outer_rules, parts.tail, captures, aliases, renames, repeat_index, ellipsis_enabled);
    return listWithTail(vm.allocator, out.items, tail);
}

fn templateRepeatCount(rules: *const SyntaxRules, captures: *const Captures, template: Value) Error!usize {
    var count: ?usize = null;
    try collectTemplateRepeatCount(rules, captures, template, &count);
    return count orelse 0;
}

fn collectTemplateRepeatCount(rules: *const SyntaxRules, captures: *const Captures, template: Value, count: *?usize) Error!void {
    switch (template) {
        .symbol => |name| {
            if (captures.repeatedItems(name)) |items| try mergeRepeatCount(count, items.len);
        },
        .pair => {
            if (isEllipsisValue(rules, template.pair.car)) return;
            const parts = try flattenList(captures.allocator, template);
            for (parts.items) |item| try collectTemplateRepeatCount(rules, captures, item, count);
            if (parts.tail != .nil) try collectTemplateRepeatCount(rules, captures, parts.tail, count);
        },
        .vector => |vector| {
            for (vector.items) |item| try collectTemplateRepeatCount(rules, captures, item, count);
        },
        else => {},
    }
}

fn mergeRepeatCount(count: *?usize, new_count: usize) Error!void {
    if (count.*) |existing| {
        if (existing != new_count) return error.InvalidSpecialForm;
    } else {
        count.* = new_count;
    }
}

fn protectUseSiteSyntax(vm: *Vm, env: *Env, value: Value) Error!Value {
    var aliases = AliasStore.init(vm.allocator);
    defer aliases.deinit();
    return protectUseSiteSyntaxInner(vm, env, value, &aliases, false);
}

fn protectUseSiteSyntaxInner(vm: *Vm, env: *Env, value: Value, aliases: *AliasStore, protect_symbol: bool) Error!Value {
    return switch (value) {
        .symbol => |name| blk: {
            if (protect_symbol) {
                if (env.get(name)) |bound| break :blk .{ .symbol = try aliases.aliasFor(vm, env, name, bound) };
            }
            break :blk value;
        },
        .pair => |pair| blk: {
            if (isSymbol(pair.car, "quote")) break :blk value;
            const car = if (pair.car == .symbol and isSyntaxKeyword(pair.car.symbol)) car: {
                if (env.get(pair.car.symbol)) |bound| break :car Value{ .symbol = try aliases.aliasFor(vm, env, pair.car.symbol, bound) };
                break :car pair.car;
            } else try protectUseSiteSyntaxInner(vm, env, pair.car, aliases, true);
            const cdr = try protectUseSiteSyntaxInner(vm, env, pair.cdr, aliases, true);
            break :blk try cons(vm.allocator, car, cdr);
        },
        .vector => |vector| blk: {
            const out = try vm.allocator.alloc(Value, vector.items.len);
            for (vector.items, out) |item, *dest| dest.* = try protectUseSiteSyntaxInner(vm, env, item, aliases, true);
            break :blk try value_mod.ownedVector(vm.allocator, out);
        },
        else => value,
    };
}

fn flattenList(allocator: std.mem.Allocator, value: Value) Error!ListParts {
    var items: std.ArrayList(Value) = .empty;
    var current = value;
    while (current == .pair) {
        try items.append(allocator, current.pair.car);
        current = current.pair.cdr;
    }
    return .{ .items = try items.toOwnedSlice(allocator), .tail = current };
}

fn findPatternEllipsis(rules: *const SyntaxRules, items: []const Value) ?usize {
    if (items.len < 2) return null;
    for (items[0 .. items.len - 1], 0..) |_, index| {
        if (isEllipsisValue(rules, items[index + 1])) return index;
    }
    return null;
}

fn isEllipsisValue(rules: *const SyntaxRules, value: Value) bool {
    return value == .symbol and isEllipsisName(rules, value.symbol);
}

fn isEllipsisName(rules: *const SyntaxRules, name: []const u8) bool {
    return std.mem.eql(u8, name, rules.ellipsis) and !isLiteral(rules, name);
}

fn isLiteral(rules: *const SyntaxRules, name: []const u8) bool {
    return literalName(rules.literals, name);
}

fn literalName(literals: []const []const u8, name: []const u8) bool {
    for (literals) |literal| {
        if (std.mem.eql(u8, literal, name)) return true;
    }
    return false;
}

fn isSymbol(value: Value, name: []const u8) bool {
    return value == .symbol and std.mem.eql(u8, value.symbol, name);
}

fn isSyntaxKeyword(name: []const u8) bool {
    const keywords = [_][]const u8{
        "quote",
        "quasiquote",
        "if",
        "begin",
        "define",
        "define-values",
        "define-syntax",
        "set!",
        "lambda",
        "case-lambda",
        "let",
        "let*",
        "letrec",
        "letrec*",
        "let-values",
        "let*-values",
        "let-syntax",
        "letrec-syntax",
        "parameterize",
        "and",
        "or",
        "cond",
        "case",
        "when",
        "unless",
        "guard",
        "define-record-type",
        "do",
        "delay",
        "delay-force",
        "syntax-rules",
    };
    for (keywords) |keyword| {
        if (std.mem.eql(u8, keyword, name)) return true;
    }
    return false;
}
