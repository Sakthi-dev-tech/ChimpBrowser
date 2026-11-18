const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");
const ui = @import("linux/main_ui.zig");
const Io = std.Io;

pub fn main() !void {
    // Run the UI
    try ui.run();
}
