//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
const vaxis = @import("vaxis");
const Ray = @import("./ray.zig");
const Surface = @import("./surface.zig");

pub const ZError = error{
    OutOfBounds,
};

pub const ZMatrix = struct {
    surface: *Surface,
    rays: []Ray,
    xrand: std.Random.DefaultPrng,
    random: std.Random,

    pub fn init(allocator: std.mem.Allocator, width: u16, height: u16) !*ZMatrix {
        var self = try allocator.create(ZMatrix);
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
        //self.randomizeRays();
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
            const val = ray.atPos(pos);
            var cell = try self.surface.getCell(row, col);

            const color = if (val > 0)
                vaxis.Color{ .rgb = [3]u8{ 10, 100, 10 } }
            else
                vaxis.Color{ .rgb = [3]u8{ 10, 10, 10 } };

            cell.style.fg = color;
            window.writeCell(col, row, cell);
        }
        return visible;
    }

    fn resetRay(self: *ZMatrix, ray: *Ray) void {
        _ = self;
        ray.position = 0;
    }

    const randChars = ",.;'/[]?&^%$";
    fn randomizeSurface(self: *ZMatrix) !void {
        for (0..self.surface.width) |col| {
            for (0..self.surface.height) |row| {
                const pos = self.random.intRangeAtMost(usize, 0, randChars.len - 1);
                std.debug.print("{d}x{d} pos: {d}\n", .{ row, col, pos });
                const rune = randChars[pos .. pos + 1];
                try self.surface.setCellRune(@intCast(row), @intCast(col), rune);
            }
        }
    }

    fn randomizeRays(self: *ZMatrix) void {
        for (self.rays) |*ray| {
            ray.position = self.random.intRangeAtMost(i32, -55, 0);
        }
    }
};
