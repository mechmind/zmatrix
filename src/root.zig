//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const Ray = @import("./ray.zig");
const Surface = @import("./surface.zig");

pub const ZError = error{
    OutOfBounds,
};

pub const Range = struct { i32, i32 };

pub const Config = struct {
    bg: [3]u8,
    fg: [3]u8,
    ray_start: Range,
    ray_length: Range,
    ray_speed: Range,
};

pub const ZMatrix = struct {
    config: Config,
    surface: *Surface,
    rays: []Ray,
    xrand: std.Random.DefaultPrng,
    random: std.Random,

    pub fn init(allocator: std.mem.Allocator, width: u16, height: u16, config: Config) !*ZMatrix {
        var self = try allocator.create(ZMatrix);
        self.config = config;
        self.xrand = std.Random.DefaultPrng.init(@intCast(std.time.milliTimestamp()));
        self.random = self.xrand.random();
        try self.resize_inner(allocator, width, height, false);
        return self;
    }

    pub fn deinit(self: *ZMatrix, allocator: std.mem.Allocator) void {
        allocator.free(self.rays);
        self.surface.deinit(allocator);
        allocator.destroy(self);
    }

    pub fn resize(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16) !void {
        try resize_inner(self, allocator, width, height, true);
    }

    fn resize_inner(self: *ZMatrix, allocator: std.mem.Allocator, width: u16, height: u16, realloc: bool) !void {
        if (realloc) {
            allocator.free(self.rays);
            self.surface.deinit(allocator);
        }

        self.rays = try allocator.alloc(Ray, width);
        for (self.rays) |*ray| {
            ray.* = Ray.init(10, 10, 60, self.random.intRangeAtMost(i32, -10, 0));
        }
        self.surface = try Surface.init(allocator, width, height);
        // TODO move to appropriate place
        try self.randomizeSurface();
        // self.clearScreen();
        self.randomizeRays();
    }

    pub fn handleTick(self: *ZMatrix, window: vaxis.Window) !void {
        for (self.rays, 0..) |*ray, col| {
            ray.tick();
            const visible = try self.renderRay(window, ray, @intCast(col));
            if (!visible) {
                self.resetRay(ray);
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
            const heat = ray.atPos(pos);
            var cell = try self.surface.getCell(row, col);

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
        self.randomizeRay(ray);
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

    fn randomizeRays(self: *ZMatrix) void {
        for (self.rays) |*ray| {
            randomizeRay(self, ray);
        }
    }

    fn randomizeRay(self: *ZMatrix, ray: *Ray) void {
        ray.* = Ray.init(
            self.random.intRangeAtMost(i32, self.config.ray_length[0], self.config.ray_length[1]),
            self.random.intRangeAtMost(i32, self.config.ray_speed[0], self.config.ray_speed[1]),
            60,
            self.random.intRangeAtMost(i32, self.config.ray_start[0], self.config.ray_start[1]),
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
};
