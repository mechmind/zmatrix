const std = @import("std");
const Rect = @import("rect.zig");

const Overlay = @This();

blend: []i32,
width: u16,
height: u16,

pub fn init(allocator: std.mem.Allocator, width: u16, height: u16) !*Overlay {
    const self = try allocator.create(Overlay);
    const blend = try allocator.alloc(i32, width * height);
    self.* = .{
        .blend = blend,
        .width = width,
        .height = height,
    };

    return self;
}

pub fn deinit(self: *Overlay, allocator: std.mem.Allocator) void {
    allocator.free(self.blend);
    allocator.destroy(self);
}

pub fn isInBounds(self: *Overlay, row: u16, col: u16) bool {
    return (row < self.height and col < self.width);
}

fn getIdx(self: *Overlay, row: u16, col: u16) usize {
    return self.width * row + col;
}

pub fn set(self: *Overlay, row: u16, col: u16, value: i32) void {
    self.blend[self.getIdx(row, col)] = value;
}

pub fn get(self: *Overlay, row: u16, col: u16) i32 {
    return self.blend[self.getIdx(row, col)];
}

pub fn fill(self: *Overlay, value: i32) void {
    for (0..self.height * self.width) |idx| {
        self.blend[idx] = value;
    }
}

pub fn clear(self: *Overlay) void {
    self.fill(0);
}

// pub fn createOutline(self: *Overlay, thickness: usize) void {
//     _ = thickness;
//     for (0..self.width) |x| {
//         for (0..self.height) |y| {
//             if (self.blend[self.getIdx(@intCast(y), @intCast(x))] == 100) {
//                 continue;
//             }
//         }
//     }
// }
