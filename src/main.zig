const std = @import("std");
const zmatrix = @import("zmatrix");
const vaxis = @import("vaxis");
const vxfw = vaxis.vxfw;

const LoopEvents = union(enum) {
    key_press: vaxis.Key,
    winsize: vaxis.Winsize,
    tick,
};

const LoopT = vaxis.Loop(LoopEvents);

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const allocator = gpa.allocator();

    const stdin = std.fs.File.stdin();
    const mode: zmatrix.Mode = if (!stdin.isTty())
        .{ .message = try stdin.readToEndAlloc(allocator, 1_000_000) }
    else
        .random;

    var tty_buffer: [1024]u8 = undefined;
    var tty = try vaxis.Tty.init(&tty_buffer);
    defer tty.deinit();
    const writer = tty.writer();
    var vx = try vaxis.init(allocator, .{});
    defer vx.deinit(allocator, writer);

    var loop: LoopT = .{ .tty = &tty, .vaxis = &vx };
    try loop.init();
    try loop.start();
    defer loop.stop();
    try vx.enterAltScreen(writer);
    try vx.queryTerminal(writer, 250 * std.time.ns_per_ms);

    var event_arena = std.heap.ArenaAllocator.init(allocator);
    defer event_arena.deinit();

    const window = vx.window();

    const config: zmatrix.Config = .{
        .bg = [3]u8{ 10, 10, 10 },
        .fg = [3]u8{ 150, 250, 150 },
        .ray_length = .{ 10, 30 },
        .ray_speed = .{ 4, 14 },
        .ray_start = .{ -20, 0 },
        .glow = .{
            .glow_range = .{ 40, 95 },
            .spike_probability = 20,
            .spike_range = .{ 10, 40 },
            .smooth_probability = 7,
            .glow_probability = 1,
        },
    };

    const zm = try zmatrix.ZMatrix.init(allocator, window.width, window.height, config, mode);
    defer zm.deinit(allocator);

    _ = try std.Thread.spawn(.{}, ticker, .{ &loop, 16 });

    var paused = false;
    while (true) {
        defer _ = event_arena.reset(.retain_capacity);
        defer writer.flush() catch {};

        // const event_allocator = event_arena.allocator();
        const event = loop.nextEvent();

        var do_tick = false;
        switch (event) {
            .key_press => |key| {
                if (key.matches('q', .{}) or key.matches('c', .{ .ctrl = true })) {
                    break;
                }
                if (key.matches(' ', .{})) {
                    paused = !paused;
                }
            },
            .winsize => |ws| {
                try vx.resize(allocator, writer, ws);
                try zm.resize(allocator, ws.cols, ws.rows);
                zm.clearScreen(vx.window());
            },
            .tick => {
                do_tick = true;
            },
        }

        if (!do_tick or paused) {
            continue;
        }

        try zm.handleTick(vx.window());
        try vx.render(writer);
    }
}

fn ticker(loop: *LoopT, delay: u64) void {
    while (true) {
        std.Thread.sleep(delay * std.time.ns_per_ms);
        _ = loop.tryPostEvent(.tick);
    }
}
