const std = @import("std");
const builtin = @import("builtin");

const linux_ui = @import("linux/main.zig");

pub fn main() !void {
    // Run the UI
    if (builtin.os.tag == .linux) {
        std.debug.print("Running on Linux", .{});
        try linux_ui.run();
    } else {
        std.debug.print("Unsupported Platform Detected", .{});
    }
}
