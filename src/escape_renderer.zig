const std = @import("std");
const vaxis = @import("vaxis");
const Parser = @import("vaxis_reexport/Parser.zig");
const Screen = @import("vaxis_reexport/Screen.zig");
const ansi = @import("vaxis_reexport/ansi.zig");
const ZMatrix = @import("root.zig");
const Overlay = ZMatrix.Overlay;
const Surface = ZMatrix.Surface;

const Renderer = @This();

screen: Screen,
allocator: std.mem.Allocator,

// most of this code was copied from libvaxis terminal widget
// because it's not exported

pub fn init(allocator: std.mem.Allocator, width: u16, height: u16) !*Renderer {
    var self = try allocator.create(Renderer);
    self.screen = try Screen.init(allocator, width, height);
    self.allocator = allocator;

    return self;
}

pub fn deinit(self: *Renderer, allocator: std.mem.Allocator) void {
    self.screen.deinit(allocator);
    allocator.destroy(self);
}

pub fn render(self: *Renderer, content: []const u8, target: Surface) !void {
    const with_feeds = try std.mem.replaceOwned(u8, self.allocator, content, "\n", "\r\n");
    defer self.allocator.free(with_feeds);
    var parser: Parser = .{
        .buf = try .initCapacity(self.allocator, 128),
    };
    defer parser.buf.deinit();

    var reader = std.io.Reader.fixed(with_feeds);

    while (true) {
        const event = parser.parseReader(&reader) catch |err| switch (err) {
            std.io.Reader.Error.EndOfStream => break,
            else => return err,
        };

        switch (event) {
            .print => |str| {
                var iter = vaxis.unicode.graphemeIterator(str);
                while (iter.next()) |grapheme| {
                    const gr = grapheme.bytes(str);
                    // TODO: use actual instead of .unicode
                    const w = vaxis.gwidth.gwidth(gr, .unicode);
                    // try self.screen.print(gr, @truncate(w), self.mode.autowrap);
                    try self.screen.print(gr, @truncate(w), true);
                    // std.debug.print("text print {s}", .{str});
                }
            },
            .c0 => |b| try self.handleC0(b),
            .escape => |esc| {
                const final = esc[esc.len - 1];
                switch (final) {
                    'B' => {}, // TODO: handle charsets
                    // Index
                    'D' => try self.screen.index(),
                    // Next Line
                    'E' => {
                        try self.screen.index();
                        self.carriageReturn();
                    },
                    // Horizontal Tab Set
                    'H' => {
                        // const already_set: bool = for (self.tab_stops.items) |ts| {
                        //     if (ts == self.back_screen.cursor.col) break true;
                        // } else false;
                        // if (already_set) continue;
                        // try self.tab_stops.append(self.allocator, @truncate(self.back_screen.cursor.col));
                        // std.mem.sort(u16, self.tab_stops.items, {}, std.sort.asc(u16));
                    },
                    // Reverse Index
                    'M' => try self.screen.reverseIndex(),
                    // else => log.info("unhandled escape: {s}", .{esc}),
                    else => {},
                }

                // std.debug.print("escape {s}", .{esc});
            },
            .csi => |seq| {
                switch (seq.final) {
                    // Cursor up
                    'A', 'k' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorUp(delta);
                    },
                    // Cursor Down
                    'B' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorDown(delta);
                    },
                    // Cursor Right
                    'C' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorRight(delta);
                    },
                    // Cursor Left
                    'D', 'j' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorLeft(delta);
                    },
                    // Cursor Next Line
                    'E' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorDown(delta);
                        self.carriageReturn();
                    },
                    // Cursor Previous Line
                    'F' => {
                        var iter = seq.iterator(u16);
                        const delta = iter.next() orelse 1;
                        self.screen.cursorUp(delta);
                        self.carriageReturn();
                    },
                    // Horizontal Position Absolute
                    'G', '`' => {
                        var iter = seq.iterator(u16);
                        const col = iter.next() orelse 1;
                        self.screen.cursor.col = col -| 1;
                        if (self.screen.cursor.col < self.screen.scrolling_region.left)
                            self.screen.cursor.col = self.screen.scrolling_region.left;
                        if (self.screen.cursor.col > self.screen.scrolling_region.right)
                            self.screen.cursor.col = self.screen.scrolling_region.right;
                        self.screen.cursor.pending_wrap = false;
                    },
                    // Cursor Absolute Position
                    'H', 'f' => {
                        var iter = seq.iterator(u16);
                        const row = iter.next() orelse 1;
                        const col = iter.next() orelse 1;
                        self.screen.cursor.col = col -| 1;
                        self.screen.cursor.row = row -| 1;
                        self.screen.cursor.pending_wrap = false;
                    },
                    // Cursor Horizontal Tab
                    'I' => {
                        // FIXME
                        // var iter = seq.iterator(u16);
                        // const n = iter.next() orelse 1;
                        // self.horizontalTab(n);
                    },
                    // Erase In Display
                    'J' => {
                        // TODO: selective erase (private_marker == '?')
                        var iter = seq.iterator(u16);
                        const kind = iter.next() orelse 0;
                        switch (kind) {
                            0 => self.screen.eraseBelow(),
                            1 => self.screen.eraseAbove(),
                            2 => self.screen.eraseAll(),
                            3 => {},
                            else => {},
                        }
                    },
                    // Erase in Line
                    'K' => {
                        // TODO: selective erase (private_marker == '?')
                        var iter = seq.iterator(u8);
                        const ps = iter.next() orelse 0;
                        switch (ps) {
                            0 => self.screen.eraseRight(),
                            1 => self.screen.eraseLeft(),
                            2 => self.screen.eraseLine(),
                            else => continue,
                        }
                    },
                    // Insert Lines
                    'L' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        try self.screen.insertLine(n);
                    },
                    // Delete Lines
                    'M' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        try self.screen.deleteLine(n);
                    },
                    // Delete Character
                    'P' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        try self.screen.deleteCharacters(n);
                    },
                    // Scroll Up
                    'S' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        const cur_row = self.screen.cursor.row;
                        const cur_col = self.screen.cursor.col;
                        const wrap = self.screen.cursor.pending_wrap;
                        defer {
                            self.screen.cursor.row = cur_row;
                            self.screen.cursor.col = cur_col;
                            self.screen.cursor.pending_wrap = wrap;
                        }
                        self.screen.cursor.col = self.screen.scrolling_region.left;
                        self.screen.cursor.row = self.screen.scrolling_region.top;
                        try self.screen.deleteLine(n);
                    },
                    // Scroll Down
                    'T' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        try self.screen.scrollDown(n);
                    },
                    // Tab Control
                    'W' => {
                        // FIXME!!!
                        // if (seq.private_marker) |pm| {
                        //     if (pm != '?') continue;
                        //     var iter = seq.iterator(u16);
                        //     const n = iter.next() orelse continue;
                        //     if (n != 5) continue;
                        //     self.tab_stops.clearRetainingCapacity();
                        //     var col: u16 = 0;
                        //     while (col < self.screen.width) : (col += 8) {
                        //         try self.tab_stops.append(self.allocator, col);
                        //     }
                        // }
                    },
                    'X' => {
                        self.screen.cursor.pending_wrap = false;
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        const start = self.screen.cursor.row * self.screen.width + self.screen.cursor.col;
                        const end = @max(
                            self.screen.cursor.row * self.screen.width + self.screen.width,
                            n,
                            1, // In case n == 0
                        );
                        var i: usize = start;
                        while (i < end) : (i += 1) {
                            self.screen.buf[i].erase(self.allocator, self.screen.cursor.style.bg);
                        }
                    },
                    'Z' => {
                        // var iter = seq.iterator(u16);
                        // const n = iter.next() orelse 1;
                        // self.horizontalBackTab(n);
                    },
                    // Cursor Horizontal Position Relative
                    'a' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        self.screen.cursor.pending_wrap = false;
                        // const max_end = if (self.mode.origin)
                        const max_end = if (true)
                            self.screen.scrolling_region.right
                        else
                            self.screen.width - 1;
                        self.screen.cursor.col = @min(
                            self.screen.cursor.col + max_end,
                            self.screen.cursor.col + n,
                        );
                    },
                    // Repeat Previous Character
                    'b' => {
                        // FIXME!!
                        // var iter = seq.iterator(u16);
                        // const n = iter.next() orelse 1;
                        // // TODO: maybe not .unicode
                        // const w = vaxis.gwidth.gwidth(self.last_printed, .unicode);
                        // var i: usize = 0;
                        // while (i < n) : (i += 1) {
                        //     try self.screen.print(self.last_printed, @truncate(w), self.mode.autowrap);
                        // }
                    },
                    // Device Attributes
                    'c' => {
                        // const pty_writer = self.get_pty_writer();
                        // defer pty_writer.flush() catch {};
                        // if (seq.private_marker) |pm| {
                        //     switch (pm) {
                        //         // Secondary
                        //         '>' => try pty_writer.writeAll("\x1B[>1;69;0c"),
                        //         '=' => try pty_writer.writeAll("\x1B[=0000c"),
                        //         else => {},
                        //     }
                        // } else {
                        //     // Primary
                        //     try pty_writer.writeAll("\x1B[?62;22c");
                        // }
                    },
                    // Cursor Vertical Position Absolute
                    'd' => {
                        self.screen.cursor.pending_wrap = false;
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        // const max = if (self.mode.origin)
                        const max = if (true)
                            self.screen.scrolling_region.bottom
                        else
                            self.screen.height -| 1;
                        self.screen.cursor.pending_wrap = false;
                        self.screen.cursor.row = @min(
                            max,
                            n -| 1,
                        );
                    },
                    // Cursor Vertical Position Absolute
                    'e' => {
                        var iter = seq.iterator(u16);
                        const n = iter.next() orelse 1;
                        self.screen.cursor.pending_wrap = false;
                        self.screen.cursor.row = @min(
                            self.screen.width -| 1,
                            n -| 1,
                        );
                    },
                    // Tab Clear
                    'g' => {
                        // var iter = seq.iterator(u16);
                        // const n = iter.next() orelse 0;
                        // switch (n) {
                        //     0 => {
                        //         const current = try self.tab_stops.toOwnedSlice(self.allocator);
                        //         defer self.allocator.free(current);
                        //         self.tab_stops.clearRetainingCapacity();
                        //         for (current) |stop| {
                        //             if (stop == self.screen.cursor.col) continue;
                        //             try self.tab_stops.append(self.allocator, stop);
                        //         }
                        //     },
                        //     3 => self.tab_stops.clearAndFree(self.allocator),
                        //     else => {},
                        // }
                    },
                    'h', 'l' => {
                        // var iter = seq.iterator(u16);
                        // const mode = iter.next() orelse continue;
                        // // There is only one collision (mode = 4), and we don't support the private
                        // // version of it
                        // if (seq.private_marker != null and mode == 4) continue;
                        // self.setMode(mode, seq.final == 'h');
                    },
                    'm' => {
                        if (seq.intermediate == null and seq.private_marker == null) {
                            self.screen.sgr(seq);
                        }
                        // TODO: private marker and intermediates
                    },
                    'n' => {
                        // var iter = seq.iterator(u16);
                        // const ps = iter.next() orelse 0;
                        // if (seq.intermediate == null and seq.private_marker == null) {
                        //     const pty_writer = self.get_pty_writer();
                        //     defer pty_writer.flush() catch {};
                        //     switch (ps) {
                        //         5 => try pty_writer.writeAll("\x1b[0n"),
                        //         6 => try pty_writer.print("\x1b[{d};{d}R", .{
                        //             self.screen.cursor.row + 1,
                        //             self.screen.cursor.col + 1,
                        //         }),
                        //         else => {},
                        //     }
                        // }
                    },
                    'p' => {
                        // var iter = seq.iterator(u16);
                        // const ps = iter.next() orelse 0;
                        // if (seq.intermediate) |int| {
                        //     switch (int) {
                        //         // report mode
                        //         '$' => {
                        //             const pty_writer = self.get_pty_writer();
                        //             defer pty_writer.flush() catch {};
                        //             switch (ps) {
                        //                 2026 => try pty_writer.writeAll("\x1b[?2026;2$p"),
                        //                 else => {
                        //                     try pty_writer.print("\x1b[?{d};0$p", .{ps});
                        //                 },
                        //             }
                        //         },
                        //         else => {},
                        //     }
                        // }
                    },
                    'q' => {
                        // if (seq.intermediate) |int| {
                        //     switch (int) {
                        //         ' ' => {
                        //             var iter = seq.iterator(u8);
                        //             const shape = iter.next() orelse 0;
                        //             self.screen.cursor.shape = @enumFromInt(shape);
                        //         },
                        //         else => {},
                        //     }
                        // }
                        // if (seq.private_marker) |pm| {
                        //     const pty_writer = self.get_pty_writer();
                        //     defer pty_writer.flush() catch {};
                        //     switch (pm) {
                        //         // XTVERSION
                        //         '>' => try pty_writer.print(
                        //             "\x1bP>|libvaxis {s}\x1B\\",
                        //             .{"dev"},
                        //         ),
                        //         else => {},
                        //     }
                        // }
                    },
                    'r' => {
                        if (seq.intermediate) |_| {
                            // TODO: XTRESTORE
                            continue;
                        }
                        if (seq.private_marker) |_| {
                            // TODO: DECCARA
                            continue;
                        }
                        // DECSTBM
                        var iter = seq.iterator(u16);
                        const top = iter.next() orelse 1;
                        const bottom = iter.next() orelse self.screen.height;
                        self.screen.scrolling_region.top = top -| 1;
                        self.screen.scrolling_region.bottom = bottom -| 1;
                        self.screen.cursor.pending_wrap = false;
                        // if (self.mode.origin) {
                        if (true) {
                            self.screen.cursor.col = self.screen.scrolling_region.left;
                            self.screen.cursor.row = self.screen.scrolling_region.top;
                        } else {
                            self.screen.cursor.col = 0;
                            self.screen.cursor.row = 0;
                        }
                    },
                    else => {},
                }
            },
            else => {},
        }
    }

    // std.debug.print("surf size {d}x{d}, screen size {d}x{d}", .{ self.screen.width, self.screen.height, target.width, target.height });
    for (0..self.screen.width) |x| {
        for (0..self.screen.height) |y| {
            if (self.screen.readCell(x, y)) |cell| {
                std.debug.print("cell at {d}x{d}: {s}\n", .{ x, y, cell.char.grapheme });
                const new_cell: vaxis.Cell = .{
                    .char = .{
                        // .grapheme = try self.allocator.dupe(u8, cell.char.grapheme),
                        .grapheme = cell.char.grapheme,
                    },
                };
                target.set(@intCast(x), @intCast(y), new_cell);
                // target.set(@intCast(x), @intCast(y), cell);
            }
        }
    }
}

inline fn handleC0(self: *Renderer, b: ansi.C0) !void {
    switch (b) {
        .NUL, .SOH, .STX => {},
        .EOT => {}, // we send EOT to quit the read thread
        .ENQ => {},
        // .BEL => self.event_queue.push(.bell),
        .BS => self.screen.cursorLeft(1),
        // .HT => self.horizontalTab(1),
        .LF, .VT, .FF => try self.screen.index(),
        .CR => self.carriageReturn(),
        .SO => {}, // TODO: Charset shift out
        .SI => {}, // TODO: Charset shift in
        else => {},
    }
}

pub fn carriageReturn(self: *Renderer) void {
    self.screen.cursor.pending_wrap = false;
    self.screen.cursor.col = if (true)
        self.screen.scrolling_region.left
    else if (self.screen.cursor.col >= self.screen.scrolling_region.left)
        self.screen.scrolling_region.left
    else
        0;
}
