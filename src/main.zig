const std = @import("std");
const builtin = @import("builtin");
const cef = @import("cef");

const browser = @import("core/browser.zig");
const linux = @import("linux/main.zig");

pub fn main(init: std.process.Init.Minimal) !void {
    const argv = init.args.vector;
    const cef_args: cef.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = @ptrCast(@constCast(argv.ptr)) };

    // Chromium subprocess runs until it finishes
    if (browser.execute_process(&cef_args)) |exit_code| {
        std.process.exit(exit_code);
    }

    // Run the UI
    switch (builtin.os.tag) {
        .linux => {
            std.debug.print("Running on Linux\n", .{});

            try browser.initialise(&cef_args);
            defer browser.shutdown();

            try linux.run();
        },
        else => {
            std.debug.print("Unsupported Platform Detected\n", .{});
        },
    }
}
