const std = @import("std");
const builtin = @import("builtin");
const cef = @import("cef");

const cef_browser = @import("core/cef/cef_browser.zig");
const cef_app = @import("core/cef/cef_app.zig");
const cef_client = @import("core/cef/cef_client.zig");

const linux = @import("linux/main_entry.zig");

pub fn main(init: std.process.Init.Minimal) !void {
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});
    defer _ = safe.deinit();

    const gpa = safe.allocator();

    const argv = init.args.vector;
    const cef_args: cef.cef_main_args_t = .{ .argc = @intCast(argv.len), .argv = @ptrCast(@constCast(argv.ptr)) };

    const app_struct = try cef_app.create_app(gpa);
    defer gpa.destroy(app_struct);

    const client_struct = try cef_client.create_client(gpa);
    defer _ =  client_struct.client.base.release.?(&client_struct.client.base);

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
            try linux.run(client_struct);

            // // NOTE: Ownership of the app reference is taken by cef_initialize and we do not have to release it
            // try cef_browser.initialise(&cef_args, &app_struct.*.app);
            // defer cef_browser.shutdown();
            //
            // _ = try cef_browser.create_browser(&client_struct.client);
            //
            // cef.cef_run_message_loop();
            //
            // // TODO: Current problem is the shutdown is not graceful when the 
            // // Chromium window is closed, and thus the following lines are never run
            // try linux.run(client_struct);
        },
        else => {
            std.debug.print("Unsupported Platform Detected\n", .{});
        },
    }
}
