const std = @import("std");
const builtin = @import("builtin");
const cef = @import("cef");

const cef_browser = @import("core/cef/browser.zig");
const cef_app = @import("core/cef/app.zig");
const cef_client = @import("core/cef/client.zig");

const linux = @import("linux/event_dispatcher.zig");

pub fn main(init: std.process.Init.Minimal) !void {
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer _ = safe.deinit();

    const gpa = safe.allocator();

    const argv = init.args.vector;
    const cef_args: cef.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = @ptrCast(@constCast(argv.ptr)) };

    const App = try cef_app.create_app(gpa);
    defer _ = App.app.base.release.?(&App.app.base);

    if (cef.cef_api_hash(cef.CEF_API_VERSION, 0) == null) {
        return error.CefApiVersionUnsupported;
    }

    // Chromium subprocess runs until it finishes
    if (cef_app.execute_process(&cef_args, &App.*.app)) |exit_code| {
        std.process.exit(exit_code);
    }

    const Client = try cef_client.create_client(gpa);
    defer _ = Client.client.base.release.?(&Client.client.base);

    // Run the UI
    switch (builtin.os.tag) {
        .linux => {
            std.debug.print("Running on Linux\n", .{});
            try cef_browser.initialise(&cef_args, &App.app);
            defer cef_browser.shutdown();

            try linux.run(Client);
        },
        else => {
            std.debug.print("Unsupported Platform Detected\n", .{});
        },
    }
}

test "app reference counting" {
    const app = try cef_app.create_app(std.testing.allocator);
    const base = &app.app.base;

    base.add_ref.?(base);
    try std.testing.expectEqual(@as(c_int, 0), base.has_one_ref.?(base));
    try std.testing.expectEqual(@as(c_int, 0), base.release.?(base));
    try std.testing.expectEqual(@as(c_int, 1), base.has_one_ref.?(base));
    try std.testing.expectEqual(@as(c_int, 1), base.release.?(base));
}

test {
    _ = @import("core/cef/client.zig");
    _ = @import("core/cef/browser.zig");
    _ = @import("core/cef/input.zig");
    _ = @import("core/commands.zig");
    _ = @import("core/navigation.zig");
    _ = @import("linux/callback_funcs/input_callbacks.zig");
}
