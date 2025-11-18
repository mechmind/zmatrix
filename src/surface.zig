const std = @import("std");
const vaxis = @import("vaxis");

const Surface = @This();

const SurfaceError = error{
    OutOfBounds,
};

cells: []vaxis.Cell,
width: u16,
height: u16,

pub fn init(allocator: std.mem.Allocator, width: u16, height: u16) !*Surface {
    var self = try allocator.create(Surface);
    const cells = try allocator.alloc(vaxis.Cell, width * height);
    for (cells) |*cell| {
        cell.* = .{ .char = .{ .grapheme = " " } };
    }
    self.cells = cells;
    self.width = width;
    self.height = height;

    return self;
}

pub fn deinit(self: *Surface, allocator: std.mem.Allocator) void {
    allocator.free(self.cells);
    allocator.destroy(self);
}

pub fn getCell(self: *Surface, row: u16, col: u16) SurfaceError!vaxis.Cell {
    if (!isInBounds(self, row, col)) {
        return SurfaceError.OutOfBounds;
    }
    const pos = self.getIdx(row, col);
    return self.cells[pos];
}

pub fn setCellRune(self: *Surface, row: u16, col: u16, rune: []const u8) !void {
    if (!isInBounds(self, row, col)) {
        return SurfaceError.OutOfBounds;
    }

    const pos = self.getIdx(row, col);
    self.cells[pos].char = .{ .grapheme = rune };
}

pub fn isInBounds(self: *Surface, row: u16, col: u16) bool {
    return (row < self.height and col < self.width);
}

pub fn fill(self: *Surface, cell: vaxis.Cell) void {
    for (0..self.height * self.width) |idx| {
        self.cells[idx] = cell;
    }
}

pub fn clear(self: *Surface) void {
    const emptyCell: vaxis.Cell = .{
        .char = .{
            .grapheme = " ",
        },
    };

    self.fill(emptyCell);
}

fn getIdx(self: *Surface, row: u16, col: u16) usize {
    return self.width * row + col;
}
