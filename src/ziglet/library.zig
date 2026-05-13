const std = @import("std");
const errors = @import("errors.zig");
const lists = @import("lists.zig");
const value_mod = @import("value.zig");

const Env = @import("env.zig");
const Error = errors.Error;
const Value = value_mod.Value;

pub const Export = struct {
    external: []const u8,
    internal: []const u8,
};

pub const ImportBinding = struct {
    name: []const u8,
    value: Value,
};

pub const Library = struct {
    name: []const u8,
    env: *Env,
    exports: std.StringHashMap([]const u8),
};

pub const Registry = struct {
    allocator: std.mem.Allocator,
    libraries: std.StringHashMap(*Library),

    pub fn init(allocator: std.mem.Allocator) Registry {
        return .{
            .allocator = allocator,
            .libraries = std.StringHashMap(*Library).init(allocator),
        };
    }

    pub fn createLibrary(self: *Registry, key: []const u8, env: *Env) Error!*Library {
        const lib = try self.allocator.create(Library);
        lib.* = .{
            .name = key,
            .env = env,
            .exports = std.StringHashMap([]const u8).init(self.allocator),
        };
        return lib;
    }

    pub fn put(self: *Registry, lib: *Library) Error!void {
        try self.libraries.put(lib.name, lib);
    }

    pub fn get(self: *Registry, key: []const u8) ?*Library {
        return self.libraries.get(key);
    }
};

pub fn installStandardLibraries(registry: *Registry, global: *Env) Error!void {
    try registerStandard(registry, global, &.{ "scheme", "base" }, &scheme_base_exports);
    try registerStandard(registry, global, &.{ "scheme", "case-lambda" }, &scheme_case_lambda_exports);
    try registerStandard(registry, global, &.{ "scheme", "char" }, &scheme_char_exports);
    try registerStandard(registry, global, &.{ "scheme", "complex" }, &scheme_complex_exports);
    try registerStandard(registry, global, &.{ "scheme", "cxr" }, &scheme_cxr_exports);
    try registerStandard(registry, global, &.{ "scheme", "eval" }, &scheme_eval_exports);
    try registerStandard(registry, global, &.{ "scheme", "file" }, &scheme_file_exports);
    try registerStandard(registry, global, &.{ "scheme", "inexact" }, &scheme_inexact_exports);
    try registerStandard(registry, global, &.{ "scheme", "lazy" }, &scheme_lazy_exports);
    try registerStandard(registry, global, &.{ "scheme", "load" }, &scheme_load_exports);
    try registerStandard(registry, global, &.{ "scheme", "process-context" }, &scheme_process_context_exports);
    try registerStandard(registry, global, &.{ "scheme", "read" }, &scheme_read_exports);
    try registerStandard(registry, global, &.{ "scheme", "repl" }, &scheme_repl_exports);
    try registerStandard(registry, global, &.{ "scheme", "time" }, &scheme_time_exports);
    try registerStandard(registry, global, &.{ "scheme", "write" }, &scheme_write_exports);
}

pub fn addExport(lib: *Library, export_spec: Export) Error!void {
    try lib.exports.put(export_spec.external, export_spec.internal);
}

pub fn parseExportSpec(allocator: std.mem.Allocator, spec: Value) Error!Export {
    if (spec == .symbol) return .{ .external = spec.symbol, .internal = spec.symbol };

    const items = try lists.listToSlice(allocator, spec);
    if (items.len == 3 and isSymbol(items[0], "rename") and items[1] == .symbol and items[2] == .symbol) {
        return .{ .external = items[2].symbol, .internal = items[1].symbol };
    }
    return error.InvalidSpecialForm;
}

pub fn importInto(allocator: std.mem.Allocator, registry: *Registry, target: *Env, raw_import_set: Value) Error!void {
    const bindings = try resolveImportSet(allocator, registry, raw_import_set);
    for (bindings) |binding| {
        if (target.bindings.get(binding.name)) |existing| {
            if (!Value.equal(existing, binding.value)) return error.ImportConflict;
        }
        try target.define(binding.name, binding.value);
    }
}

pub fn nameKey(allocator: std.mem.Allocator, library_name: Value) Error![]const u8 {
    const parts = try lists.listToSlice(allocator, library_name);
    if (parts.len == 0) return error.InvalidSpecialForm;

    var out = std.ArrayList(u8).empty;
    for (parts, 0..) |part, index| {
        if (index != 0) try out.append(allocator, '/');
        switch (part) {
            .symbol => |name| try out.appendSlice(allocator, name),
            .integer => |version| {
                if (version < 0) return error.InvalidSpecialForm;
                const rendered = try std.fmt.allocPrint(allocator, "{}", .{version});
                try out.appendSlice(allocator, rendered);
            },
            else => return error.InvalidSpecialForm,
        }
    }
    return out.toOwnedSlice(allocator);
}

fn resolveImportSet(allocator: std.mem.Allocator, registry: *Registry, raw_import_set: Value) Error![]ImportBinding {
    const items = try lists.listToSlice(allocator, raw_import_set);
    if (items.len == 0) return error.InvalidSpecialForm;

    if (items[0] == .symbol and std.mem.eql(u8, items[0].symbol, "only")) {
        if (items.len < 2) return error.InvalidSpecialForm;
        var bindings = try resolveImportSet(allocator, registry, items[1]);
        for (items[2..]) |name| {
            if (name != .symbol) return error.InvalidSpecialForm;
            if (!hasBinding(bindings, name.symbol)) return error.ExportUnavailable;
        }

        var out = std.ArrayList(ImportBinding).empty;
        for (bindings) |binding| {
            if (symbolListContains(items[2..], binding.name)) try out.append(allocator, binding);
        }
        bindings = try out.toOwnedSlice(allocator);
        return bindings;
    }

    if (items[0] == .symbol and std.mem.eql(u8, items[0].symbol, "except")) {
        if (items.len < 2) return error.InvalidSpecialForm;
        const bindings = try resolveImportSet(allocator, registry, items[1]);
        var out = std.ArrayList(ImportBinding).empty;
        for (bindings) |binding| {
            if (!symbolListContains(items[2..], binding.name)) try out.append(allocator, binding);
        }
        return out.toOwnedSlice(allocator);
    }

    if (items[0] == .symbol and std.mem.eql(u8, items[0].symbol, "prefix")) {
        if (items.len != 3 or items[2] != .symbol) return error.InvalidSpecialForm;
        const bindings = try resolveImportSet(allocator, registry, items[1]);
        var out = std.ArrayList(ImportBinding).empty;
        for (bindings) |binding| {
            try out.append(allocator, .{
                .name = try std.fmt.allocPrint(allocator, "{s}{s}", .{ items[2].symbol, binding.name }),
                .value = binding.value,
            });
        }
        return out.toOwnedSlice(allocator);
    }

    if (items[0] == .symbol and std.mem.eql(u8, items[0].symbol, "rename")) {
        if (items.len < 2) return error.InvalidSpecialForm;
        const bindings = try resolveImportSet(allocator, registry, items[1]);
        for (items[2..]) |rename_spec| {
            const rename_items = try lists.listToSlice(allocator, rename_spec);
            if (rename_items.len != 2 or rename_items[0] != .symbol or rename_items[1] != .symbol) return error.InvalidSpecialForm;
            var found = false;
            for (bindings) |*binding| {
                if (std.mem.eql(u8, binding.name, rename_items[0].symbol)) {
                    binding.name = rename_items[1].symbol;
                    found = true;
                    break;
                }
            }
            if (!found) return error.ExportUnavailable;
        }
        return bindings;
    }

    return resolveLibraryName(allocator, registry, raw_import_set);
}

fn resolveLibraryName(allocator: std.mem.Allocator, registry: *Registry, library_name: Value) Error![]ImportBinding {
    const key = try nameKey(allocator, library_name);
    const lib = registry.get(key) orelse return error.UnknownLibrary;

    var out = std.ArrayList(ImportBinding).empty;
    var exports = lib.exports.iterator();
    while (exports.next()) |entry| {
        const internal = entry.value_ptr.*;
        const value = lib.env.get(internal) orelse return error.ExportUnavailable;
        try out.append(allocator, .{
            .name = entry.key_ptr.*,
            .value = value,
        });
    }
    return out.toOwnedSlice(allocator);
}

fn registerStandard(
    registry: *Registry,
    global: *Env,
    comptime name_parts: []const []const u8,
    comptime export_names: []const []const u8,
) Error!void {
    const key = try standardNameKey(registry.allocator, name_parts);
    const lib = try registry.createLibrary(key, global);
    inline for (export_names) |name| {
        if (global.get(name) != null) try addExport(lib, .{ .external = name, .internal = name });
    }
    try registry.put(lib);
}

fn standardNameKey(allocator: std.mem.Allocator, comptime parts: []const []const u8) Error![]const u8 {
    var out = std.ArrayList(u8).empty;
    inline for (parts, 0..) |part, index| {
        if (index != 0) try out.append(allocator, '/');
        try out.appendSlice(allocator, part);
    }
    return out.toOwnedSlice(allocator);
}

fn symbolListContains(values: []const Value, name: []const u8) bool {
    for (values) |value| {
        if (value == .symbol and std.mem.eql(u8, value.symbol, name)) return true;
    }
    return false;
}

fn hasBinding(bindings: []const ImportBinding, name: []const u8) bool {
    for (bindings) |binding| {
        if (std.mem.eql(u8, binding.name, name)) return true;
    }
    return false;
}

fn isSymbol(value: Value, name: []const u8) bool {
    return value == .symbol and std.mem.eql(u8, value.symbol, name);
}

const scheme_base_exports = [_][]const u8{
    "*",              "+",               "-",                "/",              "<",                 "<=",                 "=",                ">",                 ">=",                     "abs",                  "append",            "apply",                          "assoc",                "assq",                  "assv",
    "binary-port?",   "boolean?",        "boolean=?",        "bytevector",     "bytevector-append", "bytevector-copy",    "bytevector-copy!", "bytevector-length", "bytevector-u8-ref",      "bytevector-u8-set!",   "bytevector?",       "call-with-current-continuation", "call-with-input-file", "call-with-output-file", "call-with-values",
    "call/cc",        "car",             "cdr",              "char->integer",  "char-ready?",       "char?",              "close-input-port", "close-output-port", "close-port",             "complex?",             "cons",              "current-error-port",             "current-input-port",   "current-output-port",   "denominator",
    "display",        "dynamic-wind",    "eof-object",       "eof-object?",    "eq?",               "equal?",             "eqv?",             "error",             "error-object-irritants", "error-object-message", "error-object?",     "even?",                          "exact",                "exact-integer-sqrt",    "exact-integer?",
    "exact?",         "expt",            "features",         "file-error?",    "finite?",           "floor",              "floor-quotient",   "floor-remainder",   "floor/",                 "flush-output-port",    "for-each",          "force",                          "gcd",                  "get-output-bytevector", "get-output-string",
    "inexact",        "inexact?",        "input-port-open?", "input-port?",    "integer->char",     "integer?",           "lcm",              "length",            "list",                   "list->string",         "list->vector",      "list-copy",                      "list-ref",             "list-set!",             "list-tail",
    "list?",          "make-bytevector", "make-list",        "make-parameter", "make-promise",      "make-string",        "make-vector",      "map",               "max",                    "member",               "memq",              "memv",                           "min",                  "modulo",                "nan?",
    "negative?",      "newline",         "not",              "null?",          "number->string",    "number?",            "numerator",        "odd?",              "open-input-bytevector",  "open-input-file",      "open-input-string", "open-output-bytevector",         "open-output-file",     "open-output-string",    "output-port-open?",
    "output-port?",   "pair?",           "peek-char",        "peek-u8",        "port?",             "positive?",          "procedure?",       "promise?",          "quotient",               "raise",                "raise-continuable", "rational?",                      "rationalize",          "read-bytevector",       "read-bytevector!",
    "read-char",      "read-error?",     "read-line",        "read-string",    "read-u8",           "real?",              "remainder",        "reverse",           "round",                  "set-car!",             "set-cdr!",          "square",                         "string",               "string->list",          "string->number",
    "string->symbol", "string->utf8",    "string->vector",   "string-append",  "string-copy",       "string-copy!",       "string-fill!",     "string-for-each",   "string-length",          "string-map",           "string-ref",        "string-set!",                    "string?",              "substring",             "symbol->string",
    "symbol=?",       "symbol?",         "textual-port?",    "truncate",       "truncate-quotient", "truncate-remainder", "truncate/",        "u8-ready?",         "utf8->string",           "values",               "vector",            "vector->list",                   "vector->string",       "vector-append",         "vector-copy",
    "vector-copy!",   "vector-fill!",    "vector-for-each",  "vector-length",  "vector-map",        "vector-ref",         "vector-set!",      "vector?",           "with-exception-handler", "write-bytevector",     "write-char",        "write-string",                   "write-u8",             "zero?",
};

const scheme_case_lambda_exports = [_][]const u8{};
const scheme_char_exports = [_][]const u8{
    "char->integer", "char-alphabetic?", "char-ci<=?",       "char-ci<?",     "char-ci=?",   "char-ci>=?",       "char-ci>?",
    "char-downcase", "char-foldcase",    "char-lower-case?", "char-numeric?", "char-upcase", "char-upper-case?", "char-whitespace?",
    "char<=?",       "char<?",           "char=?",           "char>=?",       "char>?",      "digit-value",      "integer->char",
};
const scheme_complex_exports = [_][]const u8{ "angle", "imag-part", "magnitude", "make-polar", "make-rectangular", "real-part" };
const scheme_cxr_exports = [_][]const u8{
    "caar",   "cadr",   "cdar",   "cddr",   "caaar",  "caadr",  "cadar",  "caddr",  "cdaar",  "cdadr",  "cddar",  "cdddr",
    "caaaar", "caaadr", "caadar", "caaddr", "cadaar", "cadadr", "caddar", "cadddr", "cdaaar", "cdaadr", "cdadar", "cdaddr",
    "cddaar", "cddadr", "cdddar", "cddddr",
};
const scheme_eval_exports = [_][]const u8{ "environment", "eval", "interaction-environment", "null-environment", "scheme-report-environment" };
const scheme_file_exports = [_][]const u8{ "call-with-input-file", "call-with-output-file", "delete-file", "file-exists?", "open-binary-input-file", "open-binary-output-file", "open-input-file", "open-output-file" };
const scheme_inexact_exports = [_][]const u8{ "acos", "asin", "atan", "cos", "exp", "finite?", "infinite?", "log", "nan?", "sin", "sqrt", "tan" };
const scheme_lazy_exports = [_][]const u8{ "force", "make-promise", "promise?" };
const scheme_load_exports = [_][]const u8{"load"};
const scheme_process_context_exports = [_][]const u8{ "command-line", "features", "get-environment-variable", "get-environment-variables" };
const scheme_read_exports = [_][]const u8{ "read", "read-bytevector", "read-bytevector!", "read-char", "read-line", "read-string", "read-u8" };
const scheme_repl_exports = [_][]const u8{"interaction-environment"};
const scheme_time_exports = [_][]const u8{ "current-jiffy", "current-second", "jiffies-per-second" };
const scheme_write_exports = [_][]const u8{ "display", "newline", "write", "write-bytevector", "write-char", "write-shared", "write-simple", "write-string", "write-u8" };
