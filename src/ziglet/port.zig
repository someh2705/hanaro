const std = @import("std");

pub const PortKind = enum {
    input_string,
    output_string,
    input_file_text,
    output_file_text,
    input_file_binary,
    output_file_binary,
    input_bytevector,
    output_bytevector,
    current_input,
    current_output,
    current_error,
};

pub const Port = struct {
    kind: PortKind,
    open: bool = true,
    position: usize = 0,
    input_text: []const u8 = "",
    input_bytes: []const u8 = "",
    file_path: []const u8 = "",
    output_text: std.ArrayList(u8) = .empty,
    output_bytes: std.ArrayList(u8) = .empty,
};
