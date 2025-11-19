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
        height: i32,
        width: i32,

        pub fn init(allocator: std.mem.Allocator, height: i32, width: i32) !Self {
            assert(height >= 0);
            assert(width >= 0);
            const size: usize = @intCast(height * width);
            const items = try allocator.alloc(Item, size);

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
            return (x >= 0 and x < self.width and y >= 0 and y < self.height);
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
            const ubound: usize = @intCast(self.height * self.width);
            for (0..ubound) |idx| {
                self.items[idx] = value;
            }
        }

        fn getIdx(self: Self, x: i32, y: i32) usize {
            const result = if (horz)
                self.height * y + x
            else
                self.width * x + y;
            return @intCast(result);
        }
    };
}
