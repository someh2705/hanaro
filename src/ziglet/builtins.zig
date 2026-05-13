const errors = @import("errors.zig");

const base = @import("builtins/base.zig");
const control = @import("builtins/control.zig");
const evaluation = @import("builtins/evaluation.zig");
const exceptions = @import("builtins/exceptions.zig");
const io = @import("builtins/io.zig");
const numbers = @import("builtins/numbers.zig");
const pairs = @import("builtins/pairs.zig");
const system = @import("builtins/system.zig");
const text = @import("builtins/text.zig");
const vectors = @import("builtins/vectors.zig");

const Error = errors.Error;
const Vm = @import("vm.zig");

pub const eqv = base.eqv;

pub fn install(vm: *Vm) Error!void {
    try numbers.install(vm);
    try base.install(vm);
    try pairs.install(vm);
    try control.install(vm);
    try evaluation.install(vm);
    try exceptions.install(vm);
    try io.install(vm);
    try text.install(vm);
    try vectors.install(vm);
    try system.install(vm);
}
