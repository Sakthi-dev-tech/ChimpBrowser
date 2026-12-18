const std = @import("std");
const cef = @import("cef");
const renderer = @import("renderer.zig");

const App = @import("../constants.zig").App;
const RefCounted = @import("ref_count.zig").RefCounted;

const AppRef = RefCounted(App, "app", null);

/// Returns a pointer to an initialised App struct
///
/// *Freeing this will be the caller's responsibility*
pub fn create_app(allocator: std.mem.Allocator) !*App {
    const app = try allocator.create(App);

    app.* = .{
        .app = std.mem.zeroes(cef.cef_app_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = allocator,
    };

    app.app.base = AppRef.initBase();
    app.app.on_register_custom_schemes = on_register_custom_schemes;
    renderer.init(app);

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
    // CEF consumes a reference passed across the C API boundary.
    app.base.add_ref.?(&app.base);
    const exit_code = cef.cef_execute_process(args, app, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}

test "execute_process preserves the caller app reference" {
    try std.testing.expect(cef.cef_api_hash(cef.CEF_API_VERSION, 0) != null);
    const app = try create_app(std.testing.allocator);
    defer _ = app.app.base.release.?(&app.app.base);

    var argv = [_][*c]u8{ @constCast(@ptrCast("ChimpBrowser")), null };
    const args: cef.cef_main_args_t = .{ .argc = 1, .argv = &argv };
    try std.testing.expect(execute_process(&args, &app.app) == null);
    try std.testing.expectEqual(@sizeOf(cef.cef_app_t), app.app.base.size);
    try std.testing.expectEqual(@as(u32, 1), app.ref_count.load(.acquire));
}
