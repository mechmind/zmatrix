//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const Ray = @import("./ray.zig");
const Renderer = @import("escape_renderer.zig");
const rect = @import("rect.zig");

pub const ZError = error{
    OutOfBounds,
};

pub const Range = struct {
    i32,
    i32,
};

pub fn clamp(self: Range, val: i32) i32 {
    if (val < self[0]) {
        return self[0];
    }
    if (val > self[1]) {
        return self[1];
    }
    return val;
}

pub const GlowConfig = struct {
    spike_range: Range,
    spike_probability: u32,
    smooth_probability: u32,
    glow_range: Range,
    glow_probability: u32,
};

pub const Config = struct {
    bg: [3]u8,
    fg: [3]u8,
    ray_start: Range,
    ray_length: Range,
    ray_speed: Range,
    glow: GlowConfig,
};

pub const Mode = union(enum) {
    random,
    message: []u8,
};

pub const Overlay = rect.VRect(i32);
pub const Surface = rect.VRect(vaxis.Cell);

pub const ZMatrix = struct {
    config: Config,
    mode: Mode,
    surface: Surface,
    message_surface: Surface,
    renderer: ?*Renderer = null,
    overlay: Overlay,
    rays: []Ray,
    xrand: std.Random.DefaultPrng,
    random: std.Random,

    pub fn init(allocator: std.mem.Allocator, width: u16, height: u16, config: Config, mode: Mode) !*ZMatrix {
        var self = try allocator.create(ZMatrix);
        self.config = config;
        self.mode = mode;
        self.xrand = std.Random.DefaultPrng.init(@intCast(std.time.milliTimestamp()));
        self.random = self.xrand.random();
        try self.resize_inner(allocator, width, height, false);
        return self;
    }

    pub fn deinit(self: *ZMatrix, allocator: std.mem.Allocator) void {
        allocator.free(self.rays);
        self.surface.deinit(allocator);
        self.message_surface.deinit(allocator);
        if (self.renderer) |renderer| {
            renderer.deinit(allocator);
        }
        self.overlay.deinit(allocator);

        switch (self.mode) {
            .message => |msg| {
                allocator.free(msg);
            },
            else => {},
        }

        allocator.destroy(self);
    }

    pub fn resize(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16) !void {
        try resize_inner(self, allocator, width, height, true);
    }

    fn resize_inner(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16, realloc: bool) !void {
        if (realloc) {
            allocator.free(self.rays);
            self.surface.deinit(allocator);
            self.message_surface.deinit(allocator);
            if (self.renderer) |renderer| {
                renderer.deinit(allocator);
                self.renderer = null;
            }
            self.overlay.deinit(allocator);
        }

        self.rays = try allocator.alloc(Ray, width);
        for (self.rays) |*ray| {
            randomizeRay(self, ray, true);
        }
        self.surface = try Surface.init(allocator, height, width);
        self.message_surface = try Surface.init(allocator, height, width);
        if (width > 0 and height > 0) {
            self.renderer = try Renderer.init(allocator, width, height);
        } else {
            self.renderer = null;
        }
        self.overlay = try Overlay.init(allocator, height, width);
        // TODO move to appropriate place
        clearSurface(self.surface);
        self.randomizeSurface();
        clearSurface(self.message_surface);
        switch (self.mode) {
            .message => |message| {
                if (width > 0 and height > 0) {
                    try self.renderMessageWithEscapes(allocator, message, width, height);
                }
            },
            else => {},
        }
    }

    pub fn handleTick(self: *ZMatrix, window: vaxis.Window) !void {
        for (self.rays, 0..) |*ray, col| {
            ray.tick();
            const visible = try self.renderRay(window, ray, @intCast(col));
            if (!visible) {
                self.resetRay(ray);
            }
            if (self.random.intRangeAtMostBiased(i32, 0, 10000) < self.config.glow.glow_probability) {
                // try self.applyGlow(window);
            }
        }
    }

    fn renderRay(self: *ZMatrix, window: vaxis.Window, ray: *Ray, col: u16) !bool {
        var iter = ray.iterator();
        var visible: bool = false;
        const x: i32 = @intCast(col);
        while (iter.next()) |y| {
            if (y < 0) {
                // will be visible
                visible = true;
                continue;
            }
            if (!self.surface.isInBounds(x, y)) {
                continue;
            }
            visible = true;
            // simple blend TODO replace
            const blend = self.overlay.get(x, y);
            const heat = @max(ray.atPos(y), blend);

            var cell = if (blend > 0)
                self.message_surface.get(x, y)
            else
                self.surface.get(x, y);

            const color = if (heat > 0)
                vaxis.Color{ .rgb = getColor(heat, self.config.fg, self.config.bg) }
            else
                vaxis.Color{ .rgb = self.config.bg };

            cell.style.fg = color;
            cell.style.bg = vaxis.Color{ .rgb = self.config.bg };
            writeCell(window, x, y, cell);
        }
        return visible;
    }

    fn resetRay(self: *ZMatrix, ray: *Ray) void {
        self.randomizeRay(ray, false);
    }

    fn applyGlow(self: *ZMatrix, window: vaxis.Window) !void {
        // var total_spikes: u32 = 0;
        // var total_smoothes: u32 = 0;
        for (0..self.overlay.width) |ux| {
            for (0..self.overlay.height) |uy| {
                const x: i32 = @intCast(ux);
                const y: i32 = @intCast(uy);
                const blend = self.overlay.get(x, y);
                if (blend < self.config.glow.glow_range[0]) {
                    continue;
                }

                var is_dirty = false;

                if (self.random.intRangeAtMostBiased(u32, 0, 10000) < self.config.glow.spike_probability) {
                    // spike
                    const is_positive = self.random.boolean();
                    var roll = self.random.intRangeAtMost(i32, self.config.glow.spike_range[0], self.config.glow.spike_range[1]);
                    if (!is_positive) {
                        roll = -roll;
                    }
                    const result = clamp(self.config.glow.glow_range, roll + blend);
                    self.overlay.set(x, y, result);
                    is_dirty = true;
                    // total_spikes += 1;
                }

                if (self.random.intRangeAtMostBiased(u32, 0, 10000) < self.config.glow.smooth_probability) {
                    // smooth
                    var total: i32 = 0;
                    var count: i32 = 0;
                    for (0..3) |dx| {
                        for (0..3) |dy| {
                            const ddx: i32 = x + @as(i32, @intCast(dx)) - 1;
                            const ddy: i32 = y + @as(i32, @intCast(dy)) - 1;

                            if (self.overlay.getOrNull(ddx, ddy)) |accBlend| {
                                if (accBlend < self.config.glow.glow_range[0]) {
                                    continue;
                                }
                                total += accBlend;
                                count += 1;
                            }
                        }
                    }

                    if (total > 0) {
                        const result = @divTrunc(total, count);
                        self.overlay.set(x, y, result);

                        is_dirty = true;
                        // total_smoothes += 1;
                    }
                }

                if (is_dirty) {
                    // _ = window;
                    var cell = self.message_surface.get(x, y);
                    const resultBlend = self.overlay.get(x, y);
                    cell.style.fg = .{
                        .rgb = getColor(resultBlend, self.config.fg, self.config.bg),
                    };
                    cell.style.bg = .{
                        .rgb = self.config.bg,
                    };
                    writeCell(window, x, y, cell);
                }
            }
        }

        // std.debug.print("spikes: {d}, smoothes: {d}\n", .{ total_spikes, total_smoothes });
    }

    fn writeCell(window: vaxis.Window, x: i32, y: i32, cell: vaxis.Cell) void {
        window.writeCell(@intCast(x), @intCast(y), cell);
    }

    const randChars = ",.;'/[]?&^%$";
    fn randomizeSurface(self: *ZMatrix) void {
        for (0..self.surface.width) |x| {
            for (0..self.surface.height) |y| {
                const pos = self.random.intRangeAtMost(usize, 0, randChars.len - 1);
                const rune = randChars[pos .. pos + 1];
                setCellRune(self.surface, @intCast(x), @intCast(y), rune);
            }
        }
    }

    pub fn clearScreen(self: *ZMatrix, window: vaxis.Window) void {
        for (0..self.surface.width) |col| {
            for (0..self.surface.height) |row| {
                const cell: vaxis.Cell = .{
                    .style = .{
                        .bg = .{
                            .rgb = self.config.bg,
                        },
                    },
                };
                window.writeCell(@intCast(col), @intCast(row), cell);
            }
        }
    }

    fn randomizeRay(self: *ZMatrix, ray: *Ray, force: bool) void {
        ray.* = Ray.init(
            self.random.intRangeAtMost(i32, self.config.ray_length[0], self.config.ray_length[1]),
            self.random.intRangeAtMost(i32, self.config.ray_speed[0], self.config.ray_speed[1]),
            60,
            self.random.intRangeAtMost(i32, self.config.ray_start[0], self.config.ray_start[1]),
            force,
        );
    }

    fn getColor(heat: i32, start: [3]u8, end: [3]u8) [3]u8 {
        const result = [3]u8{
            getShade(heat, start[0], end[0]),
            getShade(heat, start[1], end[1]),
            getShade(heat, start[2], end[2]),
        };
        return result;
    }

    fn getShade(heat: i32, start: u8, end: u8) u8 {
        const diff = start - end;
        const fresult: f32 = @as(f32, @floatFromInt(heat)) * @as(f32, @floatFromInt(diff)) / @as(f32, 100.0);
        return @intFromFloat(fresult);
    }

    fn clearSurface(surface: Surface) void {
        const emptyCell: vaxis.Cell = .{
            .char = .{
                .grapheme = " ",
            },
        };
        surface.fill(emptyCell);
    }

    fn setCellRune(surface: Surface, x: i32, y: i32, rune: []const u8) void {
        var cell = surface.get(x, y);
        cell.char = .{ .grapheme = rune };
        surface.set(x, y, cell);
    }

    fn renderMessageWithEscapes(self: *ZMatrix, allocator: std.mem.Allocator, message: []u8, width: u16, height: u16) !void {
        const temp_surface = try Surface.init(allocator, height, width);
        defer temp_surface.deinit(allocator);
        clearSurface(temp_surface);

        try self.renderer.?.render(message, temp_surface);
        const x_offset, const y_offset = calculateOffsets(temp_surface);

        for (0..temp_surface.width) |ux| {
            for (0..temp_surface.height) |uy| {
                const x: i32 = @intCast(ux);
                const y: i32 = @intCast(uy);
                const cell = temp_surface.get(x, y);
                const tx = x + x_offset;
                const ty = y + y_offset;
                if (!self.message_surface.isInBounds(tx, ty)) {
                    continue;
                }
                self.message_surface.set(tx, ty, cell);
                if (!isCellEmpty(cell)) {
                    self.overlay.set(tx, ty, 80);
                }
            }
        }
    }

    fn calculateOffsets(surface: Surface) struct { i32, i32 } {
        // count empty rows and cols
        var empty_top_rows: i32 = 0;
        var empty_bottom_rows: i32 = 0;
        var empty_left_cols: i32 = 0;
        var empty_right_cols: i32 = 0;

        for (0..surface.height) |y| {
            if (surface.checkAllInRow(@intCast(y), isCellEmpty)) {
                empty_top_rows += 1;
            } else {
                break;
            }
        }

        if (empty_top_rows == @as(i32, @intCast(surface.width)) - 1) {
            // this whole message is empty
            return .{ 0, 0 };
        }

        for (0..surface.height) |dy| {
            const y = surface.height - 1 - dy;
            if (surface.checkAllInRow(@intCast(y), isCellEmpty)) {
                empty_bottom_rows += 1;
            } else {
                break;
            }
        }

        for (0..surface.width) |x| {
            if (surface.checkAllInColumn(@intCast(x), isCellEmpty)) {
                empty_left_cols += 1;
            } else {
                break;
            }
        }

        for (0..surface.width) |dx| {
            const x = surface.width - dx - 1;
            if (surface.checkAllInColumn(@intCast(x), isCellEmpty)) {
                empty_right_cols += 1;
            } else {
                break;
            }
        }

        const iwidth: i32 = @intCast(surface.width);
        const x_width = iwidth - empty_left_cols - empty_right_cols;
        const x_shift = @divTrunc((iwidth - x_width), 2) - empty_left_cols;

        const iheight: i32 = @intCast(surface.height);
        const y_height = iheight - empty_top_rows - empty_bottom_rows;
        const y_shift = @divTrunc((iheight - y_height), 2) - empty_top_rows;

        return .{ x_shift, y_shift };
    }

    fn isCellEmpty(cell: vaxis.Cell) bool {
        return cell.char.grapheme[0] == ' ';
    }

    fn renderMessage(self: *ZMatrix, allocator: std.mem.Allocator, message: []u8) !void {
        var iterator = std.mem.splitAny(u8, message, "\n");
        var lines = try std.ArrayList([]const u8).initCapacity(allocator, 16);
        defer lines.deinit(allocator);

        while (iterator.next()) |line| {
            try lines.append(allocator, line);
        }

        var max_width: usize = 0;
        for (lines.items) |line| {
            const len = try std.unicode.utf8CountCodepoints(line);
            max_width = @max(max_width, len);
        }

        const max_height = lines.items.len;

        // center message
        const x_offset = @divTrunc(@as(i32, @intCast(self.message_surface.width)) - @as(i32, @intCast(max_width)), 2);
        const y_offset = @divTrunc(@as(i32, @intCast(self.message_surface.height)) - @as(i32, @intCast(max_height)), 2);

        // render message

        clearSurface(self.message_surface);
        self.overlay.fill(0);

        var y: i32 = 0;
        for (lines.items) |line| {
            defer y += 1;
            var iter = (try std.unicode.Utf8View.init(line)).iterator();
            var x: i32 = 0;
            while (iter.nextCodepointSlice()) |grapheme| {
                defer x += 1;
                if (grapheme.len == 1 and grapheme[0] == ' ') {
                    // drop empty spaces
                    continue;
                }
                const xpos = x + x_offset;
                const ypos = y + y_offset;
                if (!self.message_surface.isInBounds(xpos, ypos)) {
                    // drop out of bounds elements
                    continue;
                }

                const cell: vaxis.Cell = .{
                    .char = .{
                        .grapheme = grapheme,
                    },
                };

                self.message_surface.set(xpos, ypos, cell);
                self.overlay.set(xpos, ypos, 80);
            }
        }
    }
};
