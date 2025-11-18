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
    const zm = try zmatrix.ZMatrix.init(allocator, window.width, window.height);
    defer zm.deinit(allocator);
    // try zm.setColumn(0, "Hello", 5, 4);
    // try zm.setColumn(1, "World!", 5, 7);

    _ = try std.Thread.spawn(.{}, ticker, .{ &loop, 16 });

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
            },
            .winsize => |ws| {
                try vx.resize(allocator, writer, ws);
                try zm.resize(allocator, ws.cols, ws.rows);
                try zm.setColumn(0, "Hello", 5, 4);
                try zm.setColumn(1, "World!", 5, 7);
            },
            .tick => {
                do_tick = true;
            },
        }

        if (!do_tick) {
            continue;
        }

        zm.handleTick(vx.window());
        try vx.render(writer);
    }
}

fn ticker(loop: *LoopT, delay: u64) void {
    while (true) {
        std.Thread.sleep(delay * std.time.ns_per_ms);
        _ = loop.tryPostEvent(.tick);
    }
}
