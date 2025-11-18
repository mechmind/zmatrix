//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const vxfw = vaxis.vxfw;

pub const Column = struct {
    cells: []vaxis.Cell,
    text_position: i32,
    text_speed: u32,
    progress: u32 = 0,

    fn init(self: *Column, allocator: std.mem.Allocator, height: u16) !void {
        self.cells = try allocator.alloc(vaxis.Cell, height);
        self.text_position = 0;
        self.text_speed = 0;
        self.progress = 0;
        for (self.cells) |*cell| {
            cell.* = .{
                .char = .{
                    .grapheme = " ",
                },
            };
        }
    }

    fn deinit(self: *Column, allocator: std.mem.Allocator) void {
        allocator.free(self.cells);
    }

    fn setText(self: *Column, text: []const u8, position: i32, text_speed: u32) !void {
        var iterator = (try std.unicode.Utf8View.init(text)).iterator();
        self.text_position = position;
        self.text_speed = text_speed;

        var current_pos = self.text_position;
        while (iterator.nextCodepointSlice()) |slc| {
            defer current_pos += 1;
            if (current_pos < 0) {
                continue;
            }

            if (current_pos >= self.cells.len) {
                break;
            }

            const upos: usize = @intCast(current_pos);
            self.cells[upos].char.grapheme = slc;
        }
    }

    fn handleTick(self: *Column) void {
        self.progress +%= 1;
    }

    fn renderTo(self: *Column, window: vaxis.Window, colpos: usize) void {
        for (self.cells, 0..) |cell, row| {
            window.writeCell(@intCast(colpos), @intCast(row), cell);
        }
    }
};

pub const ZError = error{
    OutOfBounds,
};

pub const ZMatrix = struct {
    columns: []Column,

    pub fn init(allocator: std.mem.Allocator, width: u16, height: u16) !*ZMatrix {
        var self = try allocator.create(ZMatrix);
        try self.resize_inner(allocator, width, height, false);
        return self;
    }

    pub fn deinit(self: *ZMatrix, allocator: std.mem.Allocator) void {
        for (self.columns) |*column| {
            column.deinit(allocator);
        }
        allocator.free(self.columns);
        allocator.destroy(self);
    }

    pub fn resize(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16) !void {
        try resize_inner(self, allocator, width, height, true);
    }

    fn resize_inner(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16, realloc: bool) !void {
        if (realloc) {
            for (self.columns) |*column| {
                column.deinit(allocator);
            }
            allocator.free(self.columns);
        }

        self.columns = try allocator.alloc(Column, width);
        for (self.columns) |*column| {
            try column.init(allocator, height);
        }
    }

    pub fn setColumn(
        self: *ZMatrix,
        pos: usize,
        text: []const u8,
        position: i32,
        text_speed: u32,
    ) !void {
        if (pos >= self.columns.len) {
            return ZError.OutOfBounds;
        }
        try self.columns[pos].setText(text, position, text_speed);
    }

    pub fn handleTick(self: *ZMatrix, window: vaxis.Window) void {
        for (self.columns, 0..) |*column, colpos| {
            column.handleTick();
            column.renderTo(window, colpos);
        }
    }
};
