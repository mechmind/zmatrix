//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const Ray = @import("./ray.zig");
const Surface = @import("./surface.zig");
const Overlay = @import("./overlay.zig");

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

pub const ZMatrix = struct {
    config: Config,
    mode: Mode,
    surface: *Surface,
    message_surface: *Surface,
    overlay: *Overlay,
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
            self.overlay.deinit(allocator);
        }

        self.rays = try allocator.alloc(Ray, width);
        for (self.rays) |*ray| {
            randomizeRay(self, ray, true);
        }
        self.surface = try Surface.init(allocator, width, height);
        self.message_surface = try Surface.init(allocator, width, height);
        self.overlay = try Overlay.init(allocator, width, height);
        // TODO move to appropriate place
        try self.randomizeSurface();
        // self.clearScreen();
        switch (self.mode) {
            .message => |message| {
                try self.renderMessage(allocator, message);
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
        while (iter.next()) |pos| {
            if (pos < 0) {
                // will be visible
                visible = true;
                continue;
            }
            const row: u16 = @intCast(pos);
            if (!self.surface.isInBounds(@intCast(pos), @intCast(col))) {
                continue;
            }
            visible = true;
            // simple blend TODO replace
            const blend = self.overlay.get(@intCast(pos), @intCast(col));
            const heat = @max(ray.atPos(pos), blend);

            var cell = if (blend > 0)
                try self.message_surface.getCell(row, col)
            else
                try self.surface.getCell(row, col);

            const color = if (heat > 0)
                vaxis.Color{ .rgb = getColor(heat, self.config.fg, self.config.bg) }
            else
                vaxis.Color{ .rgb = self.config.bg };

            cell.style.fg = color;
            cell.style.bg = vaxis.Color{ .rgb = self.config.bg };
            window.writeCell(col, row, cell);
        }
        return visible;
    }

    fn resetRay(self: *ZMatrix, ray: *Ray) void {
        self.randomizeRay(ray, false);
    }

    fn applyGlow(self: *ZMatrix, window: vaxis.Window) !void {
        // var total_spikes: u32 = 0;
        // var total_smoothes: u32 = 0;
        for (0..self.overlay.width) |x| {
            for (0..self.overlay.height) |y| {
                const row: u16 = @intCast(y);
                const col: u16 = @intCast(x);
                const blend = self.overlay.get(row, col);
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
                    self.overlay.set(row, col, result);
                    is_dirty = true;
                    // total_spikes += 1;
                }

                if (self.random.intRangeAtMostBiased(u32, 0, 10000) < self.config.glow.smooth_probability) {
                    // smooth
                    var total: i32 = 0;
                    var count: i32 = 0;
                    for (0..3) |dx| {
                        for (0..3) |dy| {
                            const ddx: i32 = @as(i32, @intCast(x)) + @as(i32, @intCast(dx)) - 1;
                            const ddy: i32 = @as(i32, @intCast(y)) + @as(i32, @intCast(dy)) - 1;
                            if (ddx < 0 or ddy < 0) {
                                continue;
                            }

                            const dcol: u16 = @intCast(ddy);
                            const drow: u16 = @intCast(ddy);

                            if (self.overlay.isInBounds(drow, dcol)) {
                                const accBlend = self.overlay.get(drow, dcol);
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
                        self.overlay.set(row, col, result);

                        is_dirty = true;
                        // total_smoothes += 1;
                    }
                }

                if (is_dirty) {
                    // _ = window;
                    var cell = self.message_surface.getCell(row, col) catch unreachable;
                    const resultBlend = self.overlay.get(row, col);
                    cell.style.fg = .{
                        .rgb = getColor(resultBlend, self.config.fg, self.config.bg),
                    };
                    cell.style.bg = .{
                        .rgb = self.config.bg,
                    };
                    window.writeCell(col, row, cell);
                }
            }
        }

        // std.debug.print("spikes: {d}, smoothes: {d}\n", .{ total_spikes, total_smoothes });
    }

    const randChars = ",.;'/[]?&^%$";
    fn randomizeSurface(self: *ZMatrix) !void {
        for (0..self.surface.width) |col| {
            for (0..self.surface.height) |row| {
                const pos = self.random.intRangeAtMost(usize, 0, randChars.len - 1);
                const rune = randChars[pos .. pos + 1];
                try self.surface.setCellRune(@intCast(row), @intCast(col), rune);
            }
        }
    }

    pub fn clearScreen(self: *ZMatrix, window: vaxis.Window) void {
        for (0..self.surface.width) |col| {
            for (0..self.surface.height) |row| {
                const cell: vaxis.Cell = .{ .style = .{ .bg = .{
                    .rgb = self.config.bg,
                } } };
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
        const x_offset = @divTrunc(@as(i32, self.message_surface.width) - @as(i32, @intCast(max_width)), 2);
        const y_offset = @divTrunc(@as(i32, self.message_surface.height) - @as(i32, @intCast(max_height)), 2);

        // render message

        self.message_surface.clear();
        self.overlay.clear();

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
                if (xpos < 0 or ypos < 0) {
                    continue;
                }
                if (!self.message_surface.isInBounds(@intCast(ypos), @intCast(xpos))) {
                    // drop out of bounds elements
                    continue;
                }

                try self.message_surface.setCellRune(@intCast(ypos), @intCast(xpos), grapheme);
                self.overlay.set(@intCast(ypos), @intCast(xpos), 80);
            }
        }

        // self.overlay.createOutline(2);
    }
};
