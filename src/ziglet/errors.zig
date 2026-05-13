const std = @import("std");

pub const Error = std.mem.Allocator.Error || error{
    ArityMismatch,
    DivideByZero,
    ExpectedList,
    IndexOutOfBounds,
    InvalidBinding,
    InvalidParameterList,
    InvalidSpecialForm,
    ExportUnavailable,
    ImportConflict,
    NoMatchingSyntaxRule,
    NotCallable,
    Overflow,
    ContinuationJump,
    SchemeRaised,
    TypeMismatch,
    UnknownLibrary,
    UndefinedSymbol,
};
