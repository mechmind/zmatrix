//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const vxfw = vaxis.vxfw;

pub const Column = struct {
    text: []const u8,
    text_position: i32,
    text_speed: u32,
    progress: u32 = 0,

    fn getText(self: *const Column, alloc: std.mem.Allocator, length: u32) ![]u8 {
        const str = try alloc.alloc(u8, length * 2);
        const ppos = self.progress / self.text_speed;
        //std.debug.print("progress: {d}, ppos: {d}", .{ self.progress, ppos });
        for (0..length) |idx| {
            const chpos = idx * 2;
            const iidx: i32 = @intCast(idx);
            const ipos = iidx - self.text_position;
            const char = if (ipos >= 0 and ipos < self.text.len and ipos < ppos)
                self.text[@intCast(ipos)]
            else
                ' ';
            str[chpos] = char;
            str[chpos + 1] = '\n';
        }
        return str;
    }

    fn handleTick(self: *Column) void {
        // std.debug.print(".{}\r\n", .{self.progress});
        self.progress +%= 1;
    }
};

pub const ZMatrix = struct {
    columns: []Column,

    pub fn widget(self: *ZMatrix) vxfw.Widget {
        return .{
            .userdata = self,
            .eventHandler = ZMatrix.eventHandler,
            .drawFn = ZMatrix.drawFn,
        };
    }

    pub fn init(allocator: std.mem.Allocator, columns: usize) !*ZMatrix {
        var self = try allocator.create(ZMatrix);
        self.columns = try allocator.alloc(Column, columns);

        return self;
    }

    pub fn deinit(self: *ZMatrix, allocator: std.mem.Allocator) void {
        allocator.free(self.columns);
        allocator.destroy(self);
    }

    pub fn setColumn(self: *ZMatrix, pos: usize, text: []const u8, text_speed: u32, position: i32) !void {
        self.columns[pos] = .{
            .text = text,
            .text_position = position,
            .text_speed = text_speed,
            .progress = 0,
        };
    }

    fn eventHandler(
        ptr: *anyopaque,
        ctx: *vxfw.EventContext,
        event: vxfw.Event,
    ) anyerror!void {
        const self: *ZMatrix = @ptrCast(@alignCast(ptr));
        switch (event) {
            .init => {
                try ctx.tick(16, self.widget());
            },
            .tick => {
                self.handleTick();
                ctx.redraw = true;
                try ctx.tick(16, self.widget());
            },
            .key_press => |key| {
                if (key.matches('c', .{ .ctrl = true })) {
                    ctx.quit = true;
                    return;
                }
            },
            else => {},
        }
    }

    fn drawFn(
        ptr: *anyopaque,
        ctx: vxfw.DrawContext,
    ) std.mem.Allocator.Error!vxfw.Surface {
        const self: *ZMatrix = @ptrCast(@alignCast(ptr));

        const max_size = ctx.max.size();
        const children = try ctx.arena.alloc(vxfw.SubSurface, self.columns.len);
        for (self.columns, 0..) |*column, index| {
            const text: vxfw.Text = .{
                .text = try column.getText(ctx.arena, max_size.height),
                .style = .{
                    // .fg = .{ .rgb = .{ 10, 100, 10 } },
                    .fg = .{ .rgb = .{ 10, 100, 10 } },
                },
            };
            const text_surface: vxfw.Surface = try text.draw(ctx);
            const iidx: i17 = @intCast(index);
            const text_child: vxfw.SubSurface = .{
                .origin = .{ .row = 0, .col = iidx },
                .surface = text_surface,
            };
            children[index] = text_child;
        }

        const result: vxfw.Surface = .{
            .size = max_size,
            .widget = self.widget(),
            .buffer = &.{},
            .children = children,
        };

        return result;
    }

    fn handleTick(self: *ZMatrix) void {
        //std.debug.print(".", .{});
        for (self.columns) |*column| {
            column.handleTick();
        }
    }
};
