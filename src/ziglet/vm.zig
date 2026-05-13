const std = @import("std");
const errors = @import("errors.zig");
const value_mod = @import("value.zig");
const reader = @import("reader.zig");
const builtins = @import("builtins.zig");
const library = @import("library.zig");
const record_mod = @import("record.zig");
const lists = @import("lists.zig");
const syntax = @import("syntax.zig");

const Vm = @This();
const Error = errors.Error;
const Value = value_mod.Value;
const Env = @import("env.zig");
const Pair = value_mod.Pair;
const BuiltinFn = value_mod.BuiltinFn;
const Lambda = value_mod.Lambda;
const Promise = value_mod.Promise;
const CaseLambda = value_mod.CaseLambda;
const Parameter = value_mod.Parameter;
const WindFrame = value_mod.WindFrame;
const Continuation = value_mod.Continuation;
const SyntaxRules = value_mod.SyntaxRules;

const listFromSlice = lists.listFromSlice;
const listWithTail = lists.listWithTail;
const listToSlice = lists.listToSlice;
const expectOneList = lists.expectOneList;

backing_allocator: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
allocator: std.mem.Allocator,
global: *Env,
system_io: ?std.Io,
environ_map: ?*std.process.Environ.Map,
command_line: []const []const u8,
exception_handler: ?Value,
pending_exception: ?Value,
next_continuation_id: usize,
pending_continuation_id: ?usize,
pending_continuation_value: Value,
active_continuations: std.ArrayList(usize),
current_wind_frame: ?*WindFrame,
replay_callcc_value: ?Value,
next_gensym_id: usize,
libraries: library.Registry,

pub const Options = struct {
    system_io: ?std.Io = null,
    environ_map: ?*std.process.Environ.Map = null,
    command_line: []const []const u8 = &.{},
};

pub fn init(backing_allocator: std.mem.Allocator) !Vm {
    return initWithOptions(backing_allocator, .{});
}

pub fn initWithOptions(backing_allocator: std.mem.Allocator, options: Options) !Vm {
    const arena = try backing_allocator.create(std.heap.ArenaAllocator);
    arena.* = std.heap.ArenaAllocator.init(backing_allocator);
    errdefer {
        arena.deinit();
        backing_allocator.destroy(arena);
    }

    const allocator = arena.allocator();
    const global = try allocator.create(Env);
    global.* = Env.init(allocator, null);

    var vm = Vm{
        .backing_allocator = backing_allocator,
        .arena = arena,
        .allocator = allocator,
        .global = global,
        .system_io = options.system_io,
        .environ_map = options.environ_map,
        .command_line = options.command_line,
        .exception_handler = null,
        .pending_exception = null,
        .next_continuation_id = 1,
        .pending_continuation_id = null,
        .pending_continuation_value = .nil,
        .active_continuations = .empty,
        .current_wind_frame = null,
        .replay_callcc_value = null,
        .next_gensym_id = 1,
        .libraries = library.Registry.init(allocator),
    };
    try builtins.install(&vm);
    try library.installStandardLibraries(&vm.libraries, vm.global);
    return vm;
}

pub fn deinit(self: *Vm) void {
    self.arena.deinit();
    self.backing_allocator.destroy(self.arena);
    self.* = undefined;
}

pub fn evalSource(self: *Vm, source: []const u8) (reader.Error || Error)!Value {
    const forms = try reader.readAll(self.allocator, source);
    var result: Value = .nil;
    for (forms) |form| {
        result = try self.eval(self.global, form);
    }
    return result;
}

pub fn loadFile(self: *Vm, path: []const u8, env: *Env) Error!Value {
    const source = try self.readSourceFile(path);
    const forms = reader.readAll(self.allocator, source) catch return error.InvalidSpecialForm;
    return self.evalBody(env, forms);
}

pub fn defineBuiltin(self: *Vm, name: []const u8, call: BuiltinFn) Error!void {
    try self.global.define(name, .{ .builtin = .{ .name = name, .call = call } });
}

pub fn eval(self: *Vm, env: *Env, value: Value) Error!Value {
    return switch (value) {
        .nil, .boolean, .integer, .big_integer, .rational, .real, .complex, .char, .string, .vector, .bytevector, .values, .eof_object, .port, .builtin, .lambda, .case_lambda, .syntax_rules, .parameter, .promise, .environment, .continuation, .error_object, .record_type, .record => value,
        .symbol => |name| env.get(name) orelse error.UndefinedSymbol,
        .pair => |pair| self.evalCombination(env, pair),
    };
}

fn evalVector(self: *Vm, env: *Env, items: []Value) Error!Value {
    const evaluated = try self.allocator.alloc(Value, items.len);
    for (items, evaluated) |item, *dest| {
        dest.* = try self.eval(env, item);
    }
    return value_mod.ownedVector(self.allocator, evaluated);
}

fn evalCombination(self: *Vm, env: *Env, pair: *Pair) Error!Value {
    if (pair.car == .symbol) {
        const name = pair.car.symbol;
        const args = pair.cdr;
        if (std.mem.eql(u8, name, "quote")) return expectOneList(args);
        if (std.mem.eql(u8, name, "quasiquote")) return self.evalQuasiquote(env, try expectOneList(args), 1);
        if (std.mem.eql(u8, name, "if")) return self.evalIf(env, args);
        if (std.mem.eql(u8, name, "begin")) return self.evalBody(env, try listToSlice(self.allocator, args));
        if (std.mem.eql(u8, name, "include")) return self.evalInclude(env, args, false);
        if (std.mem.eql(u8, name, "include-ci")) return self.evalInclude(env, args, true);
        if (std.mem.eql(u8, name, "import")) return self.evalImport(env, args);
        if (std.mem.eql(u8, name, "define-library")) return self.evalDefineLibrary(args);
        if (std.mem.eql(u8, name, "define")) return self.evalDefine(env, args);
        if (std.mem.eql(u8, name, "define-values")) return self.evalDefineValues(env, args);
        if (std.mem.eql(u8, name, "define-syntax")) return self.evalDefineSyntax(env, args);
        if (std.mem.eql(u8, name, "set!")) return self.evalSet(env, args);
        if (std.mem.eql(u8, name, "lambda")) return self.evalLambda(env, args);
        if (std.mem.eql(u8, name, "case-lambda")) return self.evalCaseLambda(env, args);
        if (std.mem.eql(u8, name, "let-syntax")) return self.evalLetSyntax(env, args, false);
        if (std.mem.eql(u8, name, "letrec-syntax")) return self.evalLetSyntax(env, args, true);
        if (std.mem.eql(u8, name, "let")) return self.evalLet(env, args, .parallel);
        if (std.mem.eql(u8, name, "let*")) return self.evalLet(env, args, .sequential);
        if (std.mem.eql(u8, name, "letrec")) return self.evalLet(env, args, .recursive);
        if (std.mem.eql(u8, name, "letrec*")) return self.evalLet(env, args, .recursive);
        if (std.mem.eql(u8, name, "let-values")) return self.evalLetValues(env, args, false);
        if (std.mem.eql(u8, name, "let*-values")) return self.evalLetValues(env, args, true);
        if (std.mem.eql(u8, name, "parameterize")) return self.evalParameterize(env, args);
        if (std.mem.eql(u8, name, "and")) return self.evalAnd(env, args);
        if (std.mem.eql(u8, name, "or")) return self.evalOr(env, args);
        if (std.mem.eql(u8, name, "cond")) return self.evalCond(env, args);
        if (std.mem.eql(u8, name, "case")) return self.evalCase(env, args);
        if (std.mem.eql(u8, name, "when")) return self.evalWhen(env, args, true);
        if (std.mem.eql(u8, name, "unless")) return self.evalWhen(env, args, false);
        if (std.mem.eql(u8, name, "guard")) return self.evalGuard(env, args);
        if (std.mem.eql(u8, name, "cond-expand")) return self.evalCondExpand(env, args);
        if (std.mem.eql(u8, name, "define-record-type")) return self.evalDefineRecordType(env, args);
        if (std.mem.eql(u8, name, "do")) return self.evalDo(env, args);
        if (std.mem.eql(u8, name, "delay")) return self.evalDelay(env, args);
        if (std.mem.eql(u8, name, "delay-force")) return self.evalDelay(env, args);

        if (env.get(name)) |bound| {
            if (bound == .syntax_rules) {
                return self.eval(env, try syntax.expand(self, env, bound.syntax_rules, .{ .pair = pair }));
            }
        }
    }

    const items = try listToSlice(self.allocator, .{ .pair = pair });
    if (items.len == 0) return error.InvalidSpecialForm;
    const callee = try self.eval(env, items[0]);
    const args = try self.allocator.alloc(Value, items.len - 1);
    for (items[1..], args) |arg, *dest| {
        dest.* = try self.eval(env, arg);
    }
    return self.apply(callee, args);
}

fn isDynamicWindBinding(env: *Env) bool {
    const bound = env.get("dynamic-wind") orelse return false;
    return bound == .builtin and std.mem.eql(u8, bound.builtin.name, "dynamic-wind");
}

fn evalIf(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2 or args.len > 3) return error.ArityMismatch;
    const condition = try self.eval(env, args[0]);
    if (condition.isTruthy()) return self.eval(env, args[1]);
    if (args.len == 3) return self.eval(env, args[2]);
    return .nil;
}

fn evalDefine(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    if (args[0] == .symbol) {
        const value = try self.eval(env, args[1]);
        try env.define(args[0].symbol, value);
        return .nil;
    }
    if (args[0] == .pair and args[0].pair.car == .symbol) {
        const params = args[0].pair.cdr;
        const lambda = try self.newLambda(env, params, args[1..]);
        try env.define(args[0].pair.car.symbol, .{ .lambda = lambda });
        return .nil;
    }
    return error.InvalidSpecialForm;
}

fn evalDefineValues(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len != 2) return error.InvalidSpecialForm;
    const result = try self.eval(env, args[1]);
    try self.bindFormals(env, args[0], try self.unpackValues(result));
    return .nil;
}

fn evalDefineSyntax(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len != 2 or args[0] != .symbol) return error.InvalidSpecialForm;
    const rules = try syntax.parseSyntaxRules(self, env, args[1]);
    try env.define(args[0].symbol, .{ .syntax_rules = rules });
    return .nil;
}

fn evalImport(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const import_sets = try listToSlice(self.allocator, raw_args);
    if (import_sets.len == 0) return error.InvalidSpecialForm;
    for (import_sets) |import_set| {
        try library.importInto(self.allocator, &self.libraries, env, import_set);
    }
    return .nil;
}

fn evalDefineLibrary(self: *Vm, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 1) return error.InvalidSpecialForm;

    const key = try library.nameKey(self.allocator, args[0]);
    const lib_env = try self.newRootEnv();
    const lib = try self.libraries.createLibrary(key, lib_env);

    for (args[1..]) |declaration| {
        try self.evalLibraryDeclaration(lib, declaration);
    }

    try self.libraries.put(lib);
    return .nil;
}

fn evalLibraryDeclaration(self: *Vm, lib: *library.Library, declaration: Value) Error!void {
    const parts = try listToSlice(self.allocator, declaration);
    if (parts.len == 0 or parts[0] != .symbol) return error.InvalidSpecialForm;

    if (std.mem.eql(u8, parts[0].symbol, "export")) {
        for (parts[1..]) |export_spec| {
            try library.addExport(lib, try library.parseExportSpec(self.allocator, export_spec));
        }
    } else if (std.mem.eql(u8, parts[0].symbol, "import")) {
        for (parts[1..]) |import_set| {
            try library.importInto(self.allocator, &self.libraries, lib.env, import_set);
        }
    } else if (std.mem.eql(u8, parts[0].symbol, "begin")) {
        _ = try self.evalBody(lib.env, parts[1..]);
    } else if (std.mem.eql(u8, parts[0].symbol, "include")) {
        for (parts[1..]) |path| {
            _ = try self.evalBody(lib.env, try self.readIncludedForms(path, false));
        }
    } else if (std.mem.eql(u8, parts[0].symbol, "include-ci")) {
        for (parts[1..]) |path| {
            _ = try self.evalBody(lib.env, try self.readIncludedForms(path, true));
        }
    } else if (std.mem.eql(u8, parts[0].symbol, "include-library-declarations")) {
        for (parts[1..]) |path| {
            for (try self.readIncludedForms(path, false)) |included_declaration| {
                try self.evalLibraryDeclaration(lib, included_declaration);
            }
        }
    } else if (std.mem.eql(u8, parts[0].symbol, "cond-expand")) {
        if (try self.selectCondExpandBody(parts[1..])) |selected| {
            for (selected) |selected_declaration| {
                try self.evalLibraryDeclaration(lib, selected_declaration);
            }
        }
    } else {
        return error.InvalidSpecialForm;
    }
}

fn evalInclude(self: *Vm, env: *Env, raw_args: Value, fold_case: bool) Error!Value {
    const paths = try listToSlice(self.allocator, raw_args);
    if (paths.len == 0) return error.InvalidSpecialForm;

    var result: Value = .nil;
    for (paths) |path| {
        result = try self.evalBody(env, try self.readIncludedForms(path, fold_case));
    }
    return result;
}

fn readIncludedForms(self: *Vm, path: Value, fold_case: bool) Error![]const Value {
    if (path != .string) return error.TypeMismatch;
    const source = try self.readSourceFile(path.string.bytes);
    const effective_source = if (fold_case)
        try std.fmt.allocPrint(self.allocator, "#!fold-case\n{s}", .{source})
    else
        source;
    return reader.readAll(self.allocator, effective_source) catch return error.InvalidSpecialForm;
}

fn readSourceFile(self: *Vm, path: []const u8) Error![]const u8 {
    const io = self.system_io orelse return error.InvalidSpecialForm;
    return std.Io.Dir.cwd().readFileAlloc(io, path, self.allocator, .limited(2 * 1024 * 1024)) catch return error.InvalidSpecialForm;
}

fn evalDefineRecordType(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 3 or args[0] != .symbol or args[2] != .symbol) return error.InvalidSpecialForm;

    const constructor_spec = try listToSlice(self.allocator, args[1]);
    if (constructor_spec.len == 0 or constructor_spec[0] != .symbol) return error.InvalidSpecialForm;
    for (constructor_spec[1..]) |param| {
        if (param != .symbol) return error.InvalidParameterList;
    }

    const fields = try self.parseRecordFields(args[3..]);
    for (constructor_spec[1..]) |param| {
        if (!recordFieldExists(fields, param.symbol)) return error.InvalidBinding;
    }
    const field_names = try self.allocator.alloc([]const u8, fields.len);
    for (fields, field_names) |field, *dest| dest.* = field.name;
    const record_type = try record_mod.newType(self.allocator, args[0].symbol, field_names);
    const type_binding = try self.freshSymbol("record_type");

    try record_mod.installHelpers(env);
    try env.define(type_binding, .{ .record_type = record_type });

    try self.defineRecordConstructor(env, type_binding, constructor_spec[0].symbol, constructor_spec[1..], fields);
    try self.defineRecordPredicate(env, type_binding, args[2].symbol);
    for (fields, 0..) |field, index| {
        try self.defineRecordAccessor(env, type_binding, field.accessor, index);
        if (field.mutator) |mutator| try self.defineRecordMutator(env, type_binding, mutator, index);
    }
    return .nil;
}

fn evalSet(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len != 2 or args[0] != .symbol) return error.InvalidSpecialForm;
    const value = try self.eval(env, args[1]);
    try env.set(args[0].symbol, value);
    return .nil;
}

fn evalLambda(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    return .{ .lambda = try self.newLambda(env, args[0], args[1..]) };
}

fn evalCaseLambda(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const clauses = try listToSlice(self.allocator, raw_args);
    if (clauses.len == 0) return error.InvalidSpecialForm;
    const lambdas = try self.allocator.alloc(*Lambda, clauses.len);
    for (clauses, lambdas) |clause, *dest| {
        const parts = try listToSlice(self.allocator, clause);
        if (parts.len < 2) return error.InvalidSpecialForm;
        dest.* = try self.newLambda(env, parts[0], parts[1..]);
    }
    const case_lambda = try self.allocator.create(CaseLambda);
    case_lambda.* = .{ .clauses = lambdas };
    return .{ .case_lambda = case_lambda };
}

fn evalLetSyntax(self: *Vm, env: *Env, raw_args: Value, recursive: bool) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    const bindings = try listToSlice(self.allocator, args[0]);
    const child = try self.newEnv(env);

    for (bindings) |binding| {
        const parts = try listToSlice(self.allocator, binding);
        if (parts.len != 2 or parts[0] != .symbol) return error.InvalidBinding;
        const macro_env = if (recursive) child else env;
        const rules = try syntax.parseSyntaxRules(self, macro_env, parts[1]);
        try child.define(parts[0].symbol, .{ .syntax_rules = rules });
    }

    return self.evalBody(child, args[1..]);
}

const LetMode = enum {
    parallel,
    sequential,
    recursive,
};

fn evalLet(self: *Vm, env: *Env, raw_args: Value, mode: LetMode) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    if (mode == .parallel and args[0] == .symbol) return self.evalNamedLet(env, args);
    const bindings = try listToSlice(self.allocator, args[0]);
    const child = try self.newEnv(env);

    if (mode == .recursive) {
        for (bindings) |binding| {
            const pair = try bindingPair(self.allocator, binding);
            try child.define(pair.name, .nil);
        }
    }

    for (bindings) |binding| {
        const pair = try bindingPair(self.allocator, binding);
        const value = switch (mode) {
            .parallel => try self.eval(env, pair.value),
            .sequential, .recursive => try self.eval(child, pair.value),
        };
        if (mode == .recursive) {
            try child.set(pair.name, value);
        } else {
            try child.define(pair.name, value);
        }
    }

    return self.evalBody(child, args[1..]);
}

fn evalLetValues(self: *Vm, env: *Env, raw_args: Value, sequential: bool) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    const bindings = try listToSlice(self.allocator, args[0]);
    const child = try self.newEnv(env);

    if (sequential) {
        for (bindings) |binding| {
            const parts = try listToSlice(self.allocator, binding);
            if (parts.len != 2) return error.InvalidBinding;
            const result = try self.eval(child, parts[1]);
            try self.bindFormals(child, parts[0], try self.unpackValues(result));
        }
    } else {
        const results = try self.allocator.alloc(Value, bindings.len);
        for (bindings, results) |binding, *dest| {
            const parts = try listToSlice(self.allocator, binding);
            if (parts.len != 2) return error.InvalidBinding;
            dest.* = try self.eval(env, parts[1]);
        }
        for (bindings, results) |binding, result| {
            const parts = try listToSlice(self.allocator, binding);
            try self.bindFormals(child, parts[0], try self.unpackValues(result));
        }
    }

    return self.evalBody(child, args[1..]);
}

fn evalParameterize(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    const bindings = try listToSlice(self.allocator, args[0]);

    const saved = try self.allocator.alloc(ParameterSave, bindings.len);
    for (bindings, saved) |binding, *slot| {
        const parts = try listToSlice(self.allocator, binding);
        if (parts.len != 2) return error.InvalidBinding;
        const parameter_value = try self.eval(env, parts[0]);
        if (parameter_value != .parameter) return error.TypeMismatch;
        const parameter = parameter_value.parameter;
        slot.* = .{ .parameter = parameter, .old_value = parameter.value };
        parameter.value = try self.convertParameter(parameter, try self.eval(env, parts[1]));
    }

    const result = self.evalBody(env, args[1..]);
    var i = saved.len;
    while (i > 0) {
        i -= 1;
        saved[i].parameter.value = saved[i].old_value;
    }
    return result;
}

fn evalNamedLet(self: *Vm, env: *Env, args: []const Value) Error!Value {
    if (args.len < 3 or args[0] != .symbol) return error.InvalidSpecialForm;

    const bindings = try listToSlice(self.allocator, args[1]);
    var params: std.ArrayList([]const u8) = .empty;
    var init_exprs: std.ArrayList(Value) = .empty;
    for (bindings) |binding| {
        const pair = try bindingPair(self.allocator, binding);
        try params.append(self.allocator, pair.name);
        try init_exprs.append(self.allocator, pair.value);
    }

    const child = try self.newEnv(env);
    try child.define(args[0].symbol, .nil);

    const lambda = try self.allocator.create(Lambda);
    lambda.* = .{
        .params = try params.toOwnedSlice(self.allocator),
        .rest = null,
        .body = args[2..],
        .env = child,
    };
    try child.set(args[0].symbol, .{ .lambda = lambda });

    const call_args = try self.allocator.alloc(Value, init_exprs.items.len);
    for (init_exprs.items, call_args) |expr, *dest| {
        dest.* = try self.eval(env, expr);
    }
    return self.apply(.{ .lambda = lambda }, call_args);
}

fn evalAnd(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    var result: Value = .{ .boolean = true };
    for (args) |arg| {
        result = try self.eval(env, arg);
        if (!result.isTruthy()) return result;
    }
    return result;
}

fn evalOr(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    for (args) |arg| {
        const result = try self.eval(env, arg);
        if (result.isTruthy()) return result;
    }
    return .{ .boolean = false };
}

fn evalCond(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const clauses = try listToSlice(self.allocator, raw_args);
    for (clauses) |clause| {
        const parts = try listToSlice(self.allocator, clause);
        if (parts.len == 0) return error.InvalidSpecialForm;
        if (isSyntaxSymbol(env, parts[0], "else")) {
            return self.evalBody(env, parts[1..]);
        }
        const condition = try self.eval(env, parts[0]);
        if (condition.isTruthy()) {
            if (parts.len == 1) return condition;
            if (parts.len == 3 and isSyntaxSymbol(env, parts[1], "=>")) {
                const receiver = try self.eval(env, parts[2]);
                return self.apply(receiver, &.{condition});
            }
            return self.evalBody(env, parts[1..]);
        }
    }
    return .nil;
}

fn evalCondExpand(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const clauses = try listToSlice(self.allocator, raw_args);
    if (try self.selectCondExpandBody(clauses)) |body| {
        return self.evalBody(env, body);
    }
    return .nil;
}

fn selectCondExpandBody(self: *Vm, clauses: []const Value) Error!?[]const Value {
    for (clauses) |clause| {
        const parts = try listToSlice(self.allocator, clause);
        if (parts.len == 0) return error.InvalidSpecialForm;
        if (isSymbol(parts[0], "else")) return parts[1..];
        if (try self.featureRequirementSatisfied(parts[0])) return parts[1..];
    }
    return null;
}

fn featureRequirementSatisfied(self: *Vm, requirement: Value) Error!bool {
    if (requirement == .symbol) return isFeature(requirement.symbol);
    const parts = try listToSlice(self.allocator, requirement);
    if (parts.len == 0 or parts[0] != .symbol) return error.InvalidSpecialForm;

    if (std.mem.eql(u8, parts[0].symbol, "library")) {
        if (parts.len != 2) return error.InvalidSpecialForm;
        const key = try library.nameKey(self.allocator, parts[1]);
        return self.libraries.get(key) != null;
    }
    if (std.mem.eql(u8, parts[0].symbol, "and")) {
        for (parts[1..]) |part| {
            if (!try self.featureRequirementSatisfied(part)) return false;
        }
        return true;
    }
    if (std.mem.eql(u8, parts[0].symbol, "or")) {
        for (parts[1..]) |part| {
            if (try self.featureRequirementSatisfied(part)) return true;
        }
        return false;
    }
    if (std.mem.eql(u8, parts[0].symbol, "not")) {
        if (parts.len != 2) return error.InvalidSpecialForm;
        return !try self.featureRequirementSatisfied(parts[1]);
    }
    return error.InvalidSpecialForm;
}

fn evalCase(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 1) return error.InvalidSpecialForm;
    const key = try self.eval(env, args[0]);

    for (args[1..]) |clause| {
        const parts = try listToSlice(self.allocator, clause);
        if (parts.len == 0) return error.InvalidSpecialForm;

        const matched = blk: {
            if (isSyntaxSymbol(env, parts[0], "else")) break :blk true;
            for (try listToSlice(self.allocator, parts[0])) |datum| {
                if (builtins.eqv(key, datum)) break :blk true;
            }
            break :blk false;
        };

        if (matched) {
            if (parts.len == 1) return .nil;
            if (parts.len == 3 and isSyntaxSymbol(env, parts[1], "=>")) {
                const receiver = try self.eval(env, parts[2]);
                return self.apply(receiver, &.{key});
            }
            return self.evalBody(env, parts[1..]);
        }
    }
    return .nil;
}

fn evalWhen(self: *Vm, env: *Env, raw_args: Value, comptime expected_truth: bool) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 1) return error.InvalidSpecialForm;
    const condition = try self.eval(env, args[0]);
    if (condition.isTruthy() == expected_truth) return self.evalBody(env, args[1..]);
    return .nil;
}

fn evalGuard(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    const guard_spec = try listToSlice(self.allocator, args[0]);
    if (guard_spec.len < 1 or guard_spec[0] != .symbol) return error.InvalidSpecialForm;

    return self.evalBody(env, args[1..]) catch |err| switch (err) {
        error.SchemeRaised => {
            const condition = self.takePendingException() orelse return err;
            const child = try self.newEnv(env);
            try child.define(guard_spec[0].symbol, condition);
            return self.evalGuardClauses(child, condition, guard_spec[1..]);
        },
        else => err,
    };
}

fn evalGuardClauses(self: *Vm, env: *Env, condition: Value, clauses: []const Value) Error!Value {
    for (clauses) |clause| {
        const parts = try listToSlice(self.allocator, clause);
        if (parts.len == 0) return error.InvalidSpecialForm;
        if (isSyntaxSymbol(env, parts[0], "else")) return self.evalBody(env, parts[1..]);

        const test_value = try self.eval(env, parts[0]);
        if (test_value.isTruthy()) {
            if (parts.len == 1) return test_value;
            if (parts.len == 3 and isSyntaxSymbol(env, parts[1], "=>")) {
                const receiver = try self.eval(env, parts[2]);
                return self.apply(receiver, &.{test_value});
            }
            return self.evalBody(env, parts[1..]);
        }
    }
    return self.raiseException(condition);
}

fn evalDo(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len < 2) return error.InvalidSpecialForm;
    const specs = try listToSlice(self.allocator, args[0]);
    const test_clause = try listToSlice(self.allocator, args[1]);
    if (test_clause.len == 0) return error.InvalidSpecialForm;

    const bindings = try self.allocator.alloc(DoBinding, specs.len);
    for (specs, bindings) |spec, *binding| {
        const parts = try listToSlice(self.allocator, spec);
        if (parts.len < 2 or parts.len > 3 or parts[0] != .symbol) return error.InvalidBinding;
        binding.* = .{
            .name = parts[0].symbol,
            .init = parts[1],
            .step = if (parts.len == 3) parts[2] else parts[0],
        };
    }

    const child = try self.newEnv(env);
    for (bindings) |binding| {
        try child.define(binding.name, try self.eval(env, binding.init));
    }

    while (true) {
        const done = try self.eval(child, test_clause[0]);
        if (done.isTruthy()) return self.evalBody(child, test_clause[1..]);
        _ = try self.evalBody(child, args[2..]);

        const next_values = try self.allocator.alloc(Value, bindings.len);
        for (bindings, next_values) |binding, *dest| {
            dest.* = try self.eval(child, binding.step);
        }
        for (bindings, next_values) |binding, value| {
            try child.set(binding.name, value);
        }
    }
}

fn evalDelay(self: *Vm, env: *Env, raw_args: Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len != 1) return error.ArityMismatch;
    const promise = try self.allocator.create(Promise);
    promise.* = .{
        .forced = false,
        .value = .nil,
        .expr = args[0],
        .env = env,
    };
    return .{ .promise = promise };
}

pub fn force(self: *Vm, promise: *Promise) Error!Value {
    if (!promise.forced) {
        const expr = promise.expr orelse return promise.value;
        const env = promise.env orelse self.global;
        var value = try self.eval(env, expr);
        if (value == .promise) value = try self.force(value.promise);
        promise.value = value;
        promise.expr = null;
        promise.env = null;
        promise.forced = true;
    }
    return promise.value;
}

fn evalQuasiquote(self: *Vm, env: *Env, value: Value, depth: usize) Error!Value {
    return switch (value) {
        .pair => |pair| blk: {
            if (isSymbol(pair.car, "unquote")) {
                const args = try listToSlice(self.allocator, pair.cdr);
                if (args.len != 1) return error.InvalidSpecialForm;
                if (depth == 1) break :blk try self.eval(env, args[0]);
                const nested = try self.evalQuasiquote(env, args[0], depth - 1);
                break :blk try listFromSlice(self.allocator, &.{
                    .{ .symbol = "unquote" },
                    nested,
                });
            }
            if (isSymbol(pair.car, "unquote-splicing")) {
                const args = try listToSlice(self.allocator, pair.cdr);
                if (args.len != 1 or depth == 1) return error.InvalidSpecialForm;
                const nested = try self.evalQuasiquote(env, args[0], depth - 1);
                break :blk try listFromSlice(self.allocator, &.{
                    .{ .symbol = "unquote-splicing" },
                    nested,
                });
            }
            if (isSymbol(pair.car, "quasiquote")) {
                const args = try listToSlice(self.allocator, pair.cdr);
                if (args.len != 1) return error.InvalidSpecialForm;
                const nested = try self.evalQuasiquote(env, args[0], depth + 1);
                break :blk try listFromSlice(self.allocator, &.{
                    .{ .symbol = "quasiquote" },
                    nested,
                });
            }
            break :blk try self.evalQuasiquoteList(env, .{ .pair = pair }, depth);
        },
        .vector => |vector| blk: {
            var out: std.ArrayList(Value) = .empty;
            for (vector.items) |item| {
                if (try taggedSingleArg(self.allocator, item, "unquote-splicing")) |spliced_expr| {
                    if (depth == 1) {
                        const spliced = try self.eval(env, spliced_expr);
                        for (try listToSlice(self.allocator, spliced)) |spliced_item| {
                            try out.append(self.allocator, spliced_item);
                        }
                        continue;
                    }
                }
                try out.append(self.allocator, try self.evalQuasiquote(env, item, depth));
            }
            break :blk try value_mod.ownedVector(self.allocator, try out.toOwnedSlice(self.allocator));
        },
        else => value,
    };
}

fn evalQuasiquoteList(self: *Vm, env: *Env, value: Value, depth: usize) Error!Value {
    var out: std.ArrayList(Value) = .empty;
    var current = value;
    while (current == .pair) {
        const item = current.pair.car;
        if (try taggedSingleArg(self.allocator, item, "unquote-splicing")) |spliced_expr| {
            if (depth == 1) {
                const spliced = try self.eval(env, spliced_expr);
                for (try listToSlice(self.allocator, spliced)) |spliced_item| {
                    try out.append(self.allocator, spliced_item);
                }
                current = current.pair.cdr;
                continue;
            }
        }
        try out.append(self.allocator, try self.evalQuasiquote(env, item, depth));
        current = current.pair.cdr;
    }

    const tail = if (current == .nil) .nil else try self.evalQuasiquote(env, current, depth);
    return listWithTail(self.allocator, out.items, tail);
}

fn evalBody(self: *Vm, env: *Env, body: []const Value) Error!Value {
    var result: Value = .nil;
    for (body, 0..) |form, index| {
        if (form == .pair and form.pair.car == .symbol and std.mem.eql(u8, form.pair.car.symbol, "dynamic-wind") and isDynamicWindBinding(env)) {
            return self.evalDynamicWindForm(env, form.pair.cdr, body[index + 1 ..]);
        }
        result = try self.eval(env, form);
    }
    return result;
}

fn evalDynamicWindForm(self: *Vm, env: *Env, raw_args: Value, post_body: []const Value) Error!Value {
    const args = try listToSlice(self.allocator, raw_args);
    if (args.len != 3) return error.ArityMismatch;
    const before = try self.eval(env, args[0]);
    const body = try self.eval(env, args[1]);
    const after = try self.eval(env, args[2]);
    return self.runDynamicWind(before, body, after, env, post_body);
}

pub fn apply(self: *Vm, callee: Value, args: []const Value) Error!Value {
    return switch (callee) {
        .builtin => |builtin| builtin.call(self, args),
        .lambda => |lambda| self.applyLambda(lambda, args),
        .case_lambda => |case_lambda| self.applyCaseLambda(case_lambda, args),
        .parameter => |parameter| self.applyParameter(parameter, args),
        .continuation => |continuation| self.applyContinuation(continuation, args),
        else => error.NotCallable,
    };
}

fn applyContinuation(self: *Vm, continuation: *Continuation, args: []const Value) Error!Value {
    if (args.len != 1) return error.ArityMismatch;
    if (!self.isActiveContinuation(continuation.id)) {
        if (continuation.wind_frame) |frame| {
            return self.resumeWindContinuation(frame, args[0]);
        }
    }
    self.pending_continuation_id = continuation.id;
    self.pending_continuation_value = args[0];
    return error.ContinuationJump;
}

fn applyParameter(self: *Vm, parameter: *Parameter, args: []const Value) Error!Value {
    if (args.len == 0) return parameter.value;
    if (args.len != 1) return error.ArityMismatch;
    parameter.value = try self.convertParameter(parameter, args[0]);
    return .nil;
}

pub fn convertParameter(self: *Vm, parameter: *Parameter, value: Value) Error!Value {
    if (parameter.converter) |converter| return self.apply(converter, &.{value});
    return value;
}

fn applyCaseLambda(self: *Vm, case_lambda: *CaseLambda, args: []const Value) Error!Value {
    for (case_lambda.clauses) |lambda| {
        if (lambda.rest == null and lambda.params.len == args.len) return self.applyLambda(lambda, args);
        if (lambda.rest != null and args.len >= lambda.params.len) return self.applyLambda(lambda, args);
    }
    return error.ArityMismatch;
}

fn applyLambda(self: *Vm, lambda: *Lambda, args: []const Value) Error!Value {
    if (lambda.rest == null and lambda.params.len != args.len) return error.ArityMismatch;
    if (lambda.rest != null and args.len < lambda.params.len) return error.ArityMismatch;
    const child = try self.newEnv(lambda.env);
    for (lambda.params, args[0..lambda.params.len]) |param, arg| {
        try child.define(param, arg);
    }
    if (lambda.rest) |rest| {
        try child.define(rest, try listFromSlice(self.allocator, args[lambda.params.len..]));
    }
    return self.evalBody(child, lambda.body);
}

pub fn unpackValues(self: *Vm, value: Value) Error![]const Value {
    if (value == .values) return value.values;
    const values = try self.allocator.alloc(Value, 1);
    values[0] = value;
    return values;
}

fn bindFormals(self: *Vm, env: *Env, formals: Value, values: []const Value) Error!void {
    if (formals == .symbol) {
        try env.define(formals.symbol, try listFromSlice(self.allocator, values));
        return;
    }

    var current = formals;
    var index: usize = 0;
    while (current != .nil) {
        switch (current) {
            .pair => |pair| {
                if (pair.car != .symbol) return error.InvalidParameterList;
                if (index >= values.len) return error.ArityMismatch;
                try env.define(pair.car.symbol, values[index]);
                index += 1;
                current = pair.cdr;
            },
            .symbol => |name| {
                try env.define(name, try listFromSlice(self.allocator, values[index..]));
                return;
            },
            else => return error.InvalidParameterList,
        }
    }
    if (index != values.len) return error.ArityMismatch;
}

fn newEnv(self: *Vm, parent: *Env) Error!*Env {
    const env = try self.allocator.create(Env);
    env.* = Env.init(self.allocator, parent);
    return env;
}

fn newRootEnv(self: *Vm) Error!*Env {
    const env = try self.allocator.create(Env);
    env.* = Env.init(self.allocator, null);
    return env;
}

pub fn environmentFromImports(self: *Vm, import_sets: []const Value) Error!*Env {
    const env = try self.newRootEnv();
    for (import_sets) |import_set| {
        try library.importInto(self.allocator, &self.libraries, env, import_set);
    }
    return env;
}

pub fn newContinuation(self: *Vm) Error!*Continuation {
    const continuation = try self.allocator.create(Continuation);
    continuation.* = .{
        .id = self.next_continuation_id,
        .wind_frame = self.current_wind_frame,
    };
    self.next_continuation_id += 1;
    return continuation;
}

pub fn pushActiveContinuation(self: *Vm, id: usize) Error!void {
    try self.active_continuations.append(self.allocator, id);
}

pub fn popActiveContinuation(self: *Vm, id: usize) void {
    if (self.active_continuations.items.len == 0) return;
    const last = self.active_continuations.items.len - 1;
    if (self.active_continuations.items[last] == id) {
        _ = self.active_continuations.pop();
    }
}

fn isActiveContinuation(self: *const Vm, id: usize) bool {
    for (self.active_continuations.items) |active_id| {
        if (active_id == id) return true;
    }
    return false;
}

pub fn takeReplayCallccValue(self: *Vm) ?Value {
    const value = self.replay_callcc_value;
    self.replay_callcc_value = null;
    return value;
}

pub fn runDynamicWind(self: *Vm, before: Value, body: Value, after: Value, post_env: ?*Env, post_body: []const Value) Error!Value {
    _ = try self.apply(before, &.{});

    const frame = try self.allocator.create(WindFrame);
    frame.* = .{
        .before = before,
        .body = body,
        .after = after,
        .post_env = post_env,
        .post_body = post_body,
        .parent = self.current_wind_frame,
    };

    const previous = self.current_wind_frame;
    self.current_wind_frame = frame;
    const body_result = self.apply(body, &.{}) catch |err| {
        self.current_wind_frame = previous;
        _ = try self.apply(after, &.{});
        return err;
    };
    self.current_wind_frame = previous;
    _ = try self.apply(after, &.{});

    if (post_env) |env| {
        if (post_body.len != 0) return self.evalBody(env, post_body);
    }
    return body_result;
}

fn resumeWindContinuation(self: *Vm, frame: *WindFrame, value: Value) Error!Value {
    _ = try self.apply(frame.before, &.{});

    const previous_frame = self.current_wind_frame;
    const previous_replay = self.replay_callcc_value;
    self.current_wind_frame = frame;
    self.replay_callcc_value = value;
    const body_result = self.apply(frame.body, &.{}) catch |err| {
        self.current_wind_frame = previous_frame;
        self.replay_callcc_value = previous_replay;
        _ = try self.apply(frame.after, &.{});
        return err;
    };
    self.current_wind_frame = previous_frame;
    self.replay_callcc_value = previous_replay;
    _ = try self.apply(frame.after, &.{});

    if (frame.post_env) |env| {
        if (frame.post_body.len != 0) return self.evalBody(env, frame.post_body);
    }
    return body_result;
}

pub fn freshSymbol(self: *Vm, base: []const u8) Error![]const u8 {
    const id = self.next_gensym_id;
    self.next_gensym_id += 1;
    return std.fmt.allocPrint(self.allocator, "__ziglet_{s}_{}", .{ base, id });
}

pub fn takeContinuationJump(self: *Vm, continuation: *Continuation) ?Value {
    if (self.pending_continuation_id == null or self.pending_continuation_id.? != continuation.id) return null;
    self.pending_continuation_id = null;
    return self.pending_continuation_value;
}

pub fn pushExceptionHandler(self: *Vm, handler: Value) ?Value {
    const previous = self.exception_handler;
    self.exception_handler = handler;
    return previous;
}

pub fn restoreExceptionHandler(self: *Vm, previous: ?Value) void {
    self.exception_handler = previous;
}

pub fn currentExceptionHandler(self: *Vm) ?Value {
    return self.exception_handler;
}

pub fn raiseException(self: *Vm, condition: Value) Error!Value {
    self.pending_exception = condition;
    return error.SchemeRaised;
}

pub fn takePendingException(self: *Vm) ?Value {
    const condition = self.pending_exception;
    self.pending_exception = null;
    return condition;
}

fn newLambda(self: *Vm, env: *Env, params_value: Value, body: []const Value) Error!*Lambda {
    var rest: ?[]const u8 = null;
    var params: std.ArrayList([]const u8) = .empty;
    var current = params_value;
    while (current != .nil) {
        switch (current) {
            .symbol => |name| {
                rest = name;
                break;
            },
            .pair => |pair| {
                if (pair.car != .symbol) return error.InvalidParameterList;
                try params.append(self.allocator, pair.car.symbol);
                current = pair.cdr;
            },
            else => return error.InvalidParameterList,
        }
    }

    const lambda = try self.allocator.create(Lambda);
    lambda.* = .{
        .params = try params.toOwnedSlice(self.allocator),
        .rest = rest,
        .body = body,
        .env = env,
    };
    return lambda;
}

fn parseRecordFields(self: *Vm, specs: []const Value) Error![]const RecordField {
    const fields = try self.allocator.alloc(RecordField, specs.len);
    for (specs, fields) |spec, *field| {
        const parts = try listToSlice(self.allocator, spec);
        if (parts.len < 2 or parts.len > 3 or parts[0] != .symbol or parts[1] != .symbol) return error.InvalidSpecialForm;
        if (parts.len == 3 and parts[2] != .symbol) return error.InvalidSpecialForm;
        field.* = .{
            .name = parts[0].symbol,
            .accessor = parts[1].symbol,
            .mutator = if (parts.len == 3) parts[2].symbol else null,
        };
    }
    return fields;
}

fn defineRecordConstructor(
    self: *Vm,
    env: *Env,
    type_binding: []const u8,
    constructor_name: []const u8,
    constructor_params: []const Value,
    fields: []const RecordField,
) Error!void {
    var body_items: std.ArrayList(Value) = .empty;
    try body_items.append(self.allocator, .{ .symbol = record_mod.make_name });
    try body_items.append(self.allocator, .{ .symbol = type_binding });
    for (fields) |field| {
        try body_items.append(self.allocator, if (recordConstructorHasParam(constructor_params, field.name))
            .{ .symbol = field.name }
        else
            .nil);
    }
    try self.defineLambda(env, constructor_name, constructor_params, try listFromSlice(self.allocator, body_items.items));
}

fn defineRecordPredicate(self: *Vm, env: *Env, type_binding: []const u8, predicate_name: []const u8) Error!void {
    const record = Value{ .symbol = "__record" };
    const body = try listFromSlice(self.allocator, &.{
        .{ .symbol = record_mod.predicate_name },
        .{ .symbol = type_binding },
        record,
    });
    try self.defineLambda(env, predicate_name, &.{record}, body);
}

fn defineRecordAccessor(self: *Vm, env: *Env, type_binding: []const u8, accessor_name: []const u8, field_index: usize) Error!void {
    const record = Value{ .symbol = "__record" };
    const body = try listFromSlice(self.allocator, &.{
        .{ .symbol = record_mod.ref_name },
        .{ .symbol = type_binding },
        record,
        .{ .integer = @intCast(field_index) },
    });
    try self.defineLambda(env, accessor_name, &.{record}, body);
}

fn defineRecordMutator(self: *Vm, env: *Env, type_binding: []const u8, mutator_name: []const u8, field_index: usize) Error!void {
    const record = Value{ .symbol = "__record" };
    const new_value = Value{ .symbol = "__value" };
    const body = try listFromSlice(self.allocator, &.{
        .{ .symbol = record_mod.set_name },
        .{ .symbol = type_binding },
        record,
        .{ .integer = @intCast(field_index) },
        new_value,
    });
    try self.defineLambda(env, mutator_name, &.{ record, new_value }, body);
}

fn defineLambda(self: *Vm, env: *Env, name: []const u8, params: []const Value, body_expr: Value) Error!void {
    const body = try self.allocator.alloc(Value, 1);
    body[0] = body_expr;
    const lambda = try self.newLambda(env, try listFromSlice(self.allocator, params), body);
    try env.define(name, .{ .lambda = lambda });
}

fn quoteSymbol(self: *Vm, name: []const u8) Error!Value {
    return listFromSlice(self.allocator, &.{ .{ .symbol = "quote" }, .{ .symbol = name } });
}

const Binding = struct {
    name: []const u8,
    value: Value,
};

const DoBinding = struct {
    name: []const u8,
    init: Value,
    step: Value,
};

const ParameterSave = struct {
    parameter: *Parameter,
    old_value: Value,
};

const RecordField = struct {
    name: []const u8,
    accessor: []const u8,
    mutator: ?[]const u8,
};

fn bindingPair(allocator: std.mem.Allocator, binding: Value) Error!Binding {
    const items = try listToSlice(allocator, binding);
    if (items.len != 2 or items[0] != .symbol) return error.InvalidBinding;
    return .{ .name = items[0].symbol, .value = items[1] };
}

fn isSymbol(value: Value, name: []const u8) bool {
    return value == .symbol and std.mem.eql(u8, value.symbol, name);
}

fn isFeature(name: []const u8) bool {
    return std.mem.eql(u8, name, "r7rs") or std.mem.eql(u8, name, "ziglet");
}

fn isSyntaxSymbol(env: *Env, value: Value, name: []const u8) bool {
    return isSymbol(value, name) and env.get(name) == null;
}

fn taggedSingleArg(allocator: std.mem.Allocator, value: Value, name: []const u8) Error!?Value {
    if (value != .pair or !isSymbol(value.pair.car, name)) return null;
    const args = try listToSlice(allocator, value.pair.cdr);
    if (args.len != 1) return error.InvalidSpecialForm;
    return args[0];
}

fn recordConstructorHasParam(params: []const Value, name: []const u8) bool {
    for (params) |param| {
        if (param == .symbol and std.mem.eql(u8, param.symbol, name)) return true;
    }
    return false;
}

fn recordFieldExists(fields: []const RecordField, name: []const u8) bool {
    for (fields) |field| {
        if (std.mem.eql(u8, field.name, name)) return true;
    }
    return false;
}
