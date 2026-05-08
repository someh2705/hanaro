const std = @import("std");

const PT_LOAD = @intFromEnum(std.elf.PT.LOAD);
const SHT_SYMTAB = @intFromEnum(std.elf.SHT.SYMTAB);

pub const Error = error{
    TooSmall,
    BadMagic,
    Not32Bit,
    NotLittleEndian,
    NotRiscV,
    NoLoadSegments,
    Malformed,
};

pub const Elf32 = struct {
    data: []const u8,
    header: std.elf.Header,

    pub fn parse(data: []const u8) Error!Elf32 {
        const header = try readHeader(data);
        if (header.is_64) return error.Not32Bit;
        if (header.endian != .little) return error.NotLittleEndian;
        if (header.machine != .RISCV) return error.NotRiscV;
        return .{ .data = data, .header = header };
    }

    pub fn entryPoint(self: Elf32) u32 {
        return @intCast(self.header.entry);
    }

    pub fn loadRange(self: Elf32) Error!struct { base: u32, size: u32 } {
        var min_addr: u32 = std.math.maxInt(u32);
        var max_addr: u32 = 0;

        var it = self.header.iterateProgramHeadersBuffer(self.data);
        while (it.next() catch return error.Malformed) |ph| {
            if (ph.p_type != PT_LOAD or ph.p_memsz == 0) continue;

            const vaddr = std.math.cast(u32, ph.p_vaddr) orelse return error.Malformed;
            const memsz = std.math.cast(u32, ph.p_memsz) orelse return error.Malformed;
            const end = std.math.add(u32, vaddr, memsz) catch return error.Malformed;

            if (vaddr < min_addr) min_addr = vaddr;
            if (end > max_addr) max_addr = end;
        }

        if (min_addr == std.math.maxInt(u32)) return error.NoLoadSegments;
        return .{ .base = min_addr, .size = max_addr - min_addr };
    }

    pub fn loadSegmentsInto(self: Elf32, dest: []u8, base: u32) Error!void {
        var it = self.header.iterateProgramHeadersBuffer(self.data);
        while (it.next() catch return error.Malformed) |ph| {
            if (ph.p_type != PT_LOAD or ph.p_filesz == 0) continue;

            const vaddr = std.math.cast(u32, ph.p_vaddr) orelse return error.Malformed;
            if (vaddr < base) return error.Malformed;

            const dst = std.math.cast(usize, vaddr - base) orelse return error.Malformed;
            const file_size = std.math.cast(usize, ph.p_filesz) orelse return error.Malformed;
            if (dst > dest.len or file_size > dest.len - dst) return error.Malformed;

            const src = try self.sliceRange(ph.p_offset, ph.p_filesz);
            @memcpy(dest[dst..][0..file_size], src);
        }
    }

    pub fn findSymbol(self: Elf32, name: []const u8) Error!?u32 {
        var it = self.header.iterateSectionHeadersBuffer(self.data);
        while (it.next() catch return error.Malformed) |shdr| {
            if (shdr.sh_type != SHT_SYMTAB) continue;

            const strtab_shdr = (try self.sectionHeaderAt(shdr.sh_link)) orelse return error.Malformed;
            const str_data = try self.sliceRange(strtab_shdr.sh_offset, strtab_shdr.sh_size);
            const sym_data = try self.sliceRange(shdr.sh_offset, shdr.sh_size);

            var sym_reader: std.Io.Reader = .fixed(sym_data);
            const sym_count = shdr.sh_size / @sizeOf(std.elf.Elf32.Sym);
            var i: u64 = 0;
            while (i < sym_count) : (i += 1) {
                const sym = sym_reader.takeStruct(std.elf.Elf32.Sym, self.header.endian) catch return error.Malformed;
                const name_offset = std.math.cast(usize, sym.name) orelse continue;
                if (name_offset >= str_data.len) continue;

                const sym_name = std.mem.sliceTo(str_data[name_offset..], 0);
                if (std.mem.eql(u8, sym_name, name)) return sym.value;
            }
        }

        return null;
    }

    fn sectionHeaderAt(self: Elf32, index: u32) Error!?std.elf.Elf64_Shdr {
        var it = self.header.iterateSectionHeadersBuffer(self.data);
        var current: u32 = 0;
        while (it.next() catch return error.Malformed) |shdr| : (current += 1) {
            if (current == index) return shdr;
        }
        return null;
    }

    fn sliceRange(self: Elf32, offset: u64, size: u64) Error![]const u8 {
        const start = std.math.cast(usize, offset) orelse return error.Malformed;
        const len = std.math.cast(usize, size) orelse return error.Malformed;
        if (start > self.data.len or len > self.data.len - start) return error.Malformed;
        return self.data[start..][0..len];
    }
};

fn readHeader(data: []const u8) Error!std.elf.Header {
    if (data.len < @sizeOf(std.elf.Elf32.Ehdr)) return error.TooSmall;

    var reader: std.Io.Reader = .fixed(data);
    return std.elf.Header.read(&reader) catch |err| switch (err) {
        error.InvalidElfMagic => return error.BadMagic,
        error.InvalidElfVersion => return error.BadMagic,
        error.InvalidElfClass => return error.Not32Bit,
        error.InvalidElfEndian => return error.NotLittleEndian,
        error.EndOfStream => return error.TooSmall,
        error.ReadFailed => return error.Malformed,
    };
}
