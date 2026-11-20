const std = @import("std");
const builtin = @import("builtin");
const cef = @import("cef");

const browser = @import("core/cef_browser.zig");
const cef_app = @import("core/cef_app.zig");
const linux = @import("linux/main_entry.zig");

pub fn main(init: std.process.Init.Minimal) !void {
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer _ = safe.deinit();

    const gpa = safe.allocator();

    const argv = init.args.vector;
    const cef_args: cef.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = @ptrCast(@constCast(argv.ptr)) };

    const app_struct = try cef_app.create_my_app(gpa);
    defer gpa.destroy(app_struct);

    if (cef.cef_api_hash(cef.CEF_API_VERSION, 0) == null) {
        return error.CefApiVersionUnsupported;
    }

    // Chromium subprocess runs until it finishes
    if (cef_app.execute_process(&cef_args, &app_struct.*.app)) |exit_code| {
        std.process.exit(exit_code);
    }

    // Run the UI
    switch (builtin.os.tag) {
        .linux => {
            std.debug.print("Running on Linux\n", .{});

            try browser.initialise(&cef_args, &app_struct.*.app);
            defer browser.shutdown();

            try linux.run();
        },
        else => {
            std.debug.print("Unsupported Platform Detected\n", .{});
        },
    }
}
