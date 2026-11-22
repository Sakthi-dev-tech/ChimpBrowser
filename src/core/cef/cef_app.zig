const std = @import("std");
const cef = @import("cef");

const App = @import("../constants.zig").App;

pub fn create_app(allocator: std.mem.Allocator) !*App {
    const app = try allocator.create(App);

    app.* = .{ .app = std.mem.zeroes(cef.cef_app_t), .ref_count = std.atomic.Value(u32).init(1) };

    // Set size and function pointers for app
    app.app.base.size = @sizeOf(cef.cef_app_t);

    app.app.on_register_custom_schemes = on_register_custom_schemes;

    return app;
}

// ========================================
// Callback Functions for App 
// ========================================

fn on_register_custom_schemes(
    _: [*c]cef.cef_app_t,
    _: [*c]cef.cef_scheme_registrar_t,
) callconv(.c) void {
    // TODO: Register custom URL schemes.
}

pub fn execute_process(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) ?u8 {
    const exit_code = cef.cef_execute_process(args, app, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}
