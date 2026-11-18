const ui = @import("linux/main_ui.zig");

pub fn main() !void {
    // Run the UI
    try ui.run();
}
