const std = @import("std");
const assert = std.debug.assert;

pub fn HRect(comptime Item: type) type {
    return Rect(Item, true);
}

pub fn VRect(comptime Item: type) type {
    return Rect(Item, false);
}

fn Rect(comptime Item: type, comptime horz: bool) type {
    return struct {
        pub const Self = @This();

        items: []Item,
        height: u32,
        width: u32,

        pub fn init(allocator: std.mem.Allocator, height: u32, width: u32) !Self {
            const items = try allocator.alloc(Item, height * width);

            return .{
                .items = items,
                .height = height,
                .width = width,
            };
        }

        pub fn deinit(self: Self, allocator: std.mem.Allocator) void {
            allocator.free(self.items);
        }

        pub fn isInBounds(self: Self, x: i32, y: i32) bool {
            return (x >= 0 and @as(u32, @intCast(x)) < self.width and y >= 0 and @as(u32, @intCast(y)) < self.height);
        }

        pub fn get(self: Self, x: i32, y: i32) Item {
            if (!isInBounds(self, x, y)) {
                @panic("out of bounds");
            }

            return self.items[self.getIdx(x, y)];
        }

        pub fn getOrNull(self: Self, x: i32, y: i32) ?Item {
            if (!isInBounds(self, x, y)) {
                return null;
            }

            return self.items[self.getIdx(x, y)];
        }

        pub fn set(self: Self, x: i32, y: i32, value: Item) void {
            if (!isInBounds(self, x, y)) {
                @panic("out of bounds");
            }

            self.items[self.getIdx(x, y)] = value;
        }

        pub fn setOrIgnore(self: Self, x: i32, y: i32, value: Item) void {
            if (!isInBounds(self, x, y)) {
                return;
            }

            self.items[self.getIdx(x, y)] = value;
        }

        pub fn fill(self: Self, value: Item) void {
            for (0..self.height * self.width) |idx| {
                self.items[idx] = value;
            }
        }

        /// check that `check` is true for all items in row
        pub fn checkAllInRow(self: Self, y: i32, check: fn (Item) bool) bool {
            for (0..self.width) |x| {
                const cell = self.get(@intCast(x), y);
                if (!check(cell)) {
                    return false;
                }
            }

            return true;
        }

        /// check that `check` is true for all items in column
        pub fn checkAllInColumn(self: Self, x: i32, check: fn (Item) bool) bool {
            for (0..self.height) |y| {
                const cell = self.get(x, @intCast(y));
                if (!check(cell)) {
                    return false;
                }
            }

            return true;
        }

        fn getIdx(self: Self, x: i32, y: i32) usize {
            const ux: u32 = @intCast(x);
            const uy: u32 = @intCast(y);
            const result = if (horz)
                self.width * uy + ux
            else
                self.height * ux + uy;
            return @intCast(result);
        }
    };
}
