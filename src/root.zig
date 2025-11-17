//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const vxfw = vaxis.vxfw;

pub const Model = struct {
    count: u32 = 0,
    button: vxfw.Button,

    pub fn widget(self: *Model) vxfw.Widget {
        return .{
            .userdata = self,
            .eventHandler = Model.typeErasedEventHandler,
            .drawFn = Model.typeErasedDrawFn,
        };
    }

    fn typeErasedEventHandler(
        ptr: *anyopaque,
        ctx: *vxfw.EventContext,
        event: vxfw.Event,
    ) anyerror!void {
        const self: *Model = @ptrCast(@alignCast(ptr));
        switch (event) {
            .init => return ctx.requestFocus(self.button.widget()),
            .key_press => |key| {
                if (key.matches('c', .{ .ctrl = true })) {
                    ctx.quit = true;
                    return;
                }
            },
            .focus_in => return ctx.requestFocus(self.button.widget()),
            else => {},
        }
    }

    fn typeErasedDrawFn(
        ptr: *anyopaque,
        ctx: vxfw.DrawContext,
    ) std.mem.Allocator.Error!vxfw.Surface {
        const self: *Model = @ptrCast(@alignCast(ptr));
        const max_size = ctx.max.size();
        const count_text = try std.fmt.allocPrint(ctx.arena, "{d}", .{self.count});
        const text: vxfw.Text = .{ .text = count_text };
        const text_child: vxfw.SubSurface = .{
            .origin = .{ .row = 0, .col = 0 },
            .surface = try text.draw(ctx),
        };

        const button_child: vxfw.SubSurface = .{
            .origin = .{ .row = 0, .col = 2 },
            .surface = try self.button.draw(ctx.withConstraints(
                ctx.min,
                .{ .width = 16, .height = 3 },
            )),
        };

        const children = try ctx.arena.alloc(vxfw.SubSurface, 2);
        children[0] = text_child;
        children[1] = button_child;

        const result: vxfw.Surface = .{
            .size = max_size,
            .widget = self.widget(),
            .buffer = &.{},
            .children = children,
        };

        return result;
    }

    pub fn onClick(maybe_ptr: ?*anyopaque, ctx: *vxfw.EventContext) anyerror!void {
        const ptr = maybe_ptr orelse return;
        const self: *Model = @ptrCast(@alignCast(ptr));
        self.count +|= 1;
        return ctx.consumeAndRedraw();
    }
};

pub const Column = struct {
    text: []const u8,
    text_position: i32,
    progress: i32,

    fn getText(self: *const Column, alloc: std.mem.Allocator, length: u32) ![]u8 {
        std.debug.print("my text: {s}\n", .{self.text});
        const str = try alloc.alloc(u8, length * 2);
        for (0..length) |idx| {
            const chpos = idx * 2;
            const iidx: i32 = @intCast(idx);
            const ipos = iidx - self.text_position;
            const char = if (ipos >= 0 and ipos < self.text.len)
                self.text[@intCast(ipos)]
            else
                ' ';
            str[chpos] = char;
            str[chpos + 1] = '\n';
        }
        return str;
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

    pub fn setColumn(self: *ZMatrix, pos: usize, text: []const u8, position: i32) !void {
        self.columns[pos] = .{
            .text = text,
            .text_position = position,
            .progress = 0,
        };
    }

    fn eventHandler(
        ptr: *anyopaque,
        ctx: *vxfw.EventContext,
        event: vxfw.Event,
    ) anyerror!void {
        _ = ptr;
        switch (event) {
            //.init => return ctx.requestFocus(self.button.widget()),
            .key_press => |key| {
                if (key.matches('c', .{ .ctrl = true })) {
                    ctx.quit = true;
                    return;
                }
            },
            //.focus_in => return ctx.requestFocus(self.button.widget()),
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
        for (self.columns, 0..) |column, index| {
            const text: vxfw.Text = .{ .text = try column.getText(ctx.arena, max_size.height) };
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
};
