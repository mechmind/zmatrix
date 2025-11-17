const std = @import("std");
const zmatrix = @import("zmatrix");
const vaxis = @import("vaxis");
const vxfw = vaxis.vxfw;

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const allocator = gpa.allocator();

    var app = try vxfw.App.init(allocator);
    defer app.deinit();

    const root = try zmatrix.ZMatrix.init(allocator, 2);
    defer root.deinit(allocator);

    try root.setColumn(0, "Hello", 5, 4);
    try root.setColumn(1, "World!", 5, 7);

    try app.run(root.widget(), .{
        .framerate = 30,
    });
}
