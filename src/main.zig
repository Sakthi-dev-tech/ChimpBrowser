//! Starts CEF subprocesses or the platform UI and manages application shutdown.

const std = @import("std");
const builtin = @import("builtin");
const cef = @import("cef");

const cef_browser = @import("core/cef/browser.zig");
const cef_app = @import("core/cef/app.zig");
const cef_client = @import("core/cef/client.zig");

extern fn chimp_init_macos(argc: c_int, argv: [*c][*c]u8) bool;

test {
    _ = @import("core/cef/resources.zig");
}

pub fn main(init: std.process.Init.Minimal) !u8 {
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer _ = safe.deinit();

    const gpa = safe.allocator();

    const argv = init.args.vector;
    const cef_args: cef.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = @ptrCast(@constCast(argv.ptr)) };

    if (builtin.os.tag == .macos and !chimp_init_macos(cef_args.argc, cef_args.argv)) {
        return error.MacCefStartupFailed;
    }

    const App = try cef_app.create_app(gpa);
    defer _ = App.app.base.release.?(&App.app.base);

    if (cef.cef_api_hash(cef.CEF_API_VERSION, 0) == null) {
        return error.CefApiVersionUnsupported;
    }

    // Chromium subprocess runs until it finishes
    if (cef_app.execute_process(&cef_args, &App.app)) |exit_code| return exit_code;

    const Client = try cef_client.create_client(gpa);
    defer _ = Client.client.base.release.?(&Client.client.base);

    App.ui = Client;

    try cef_browser.initialise(&cef_args, &App.app);
    defer cef_browser.shutdown();

    cef.cef_run_message_loop();
    if (Client.startup_error) |err| return err;

    return 0;
}
