const std = @import("std");
const cef = @import("cef");

const _my_app_t = struct { app: cef.cef_app_t, ref_count: std.atomic.Value(u32) };

fn cef_string_from_utf8(s: []const u8) !cef.cef_string_t {
    var res: cef.cef_string_t = std.mem.zeroes(cef.cef_string_t);
    if (cef.cef_string_utf8_to_utf16(s.ptr, s.len, &res) == 0) {
        cef.cef_string_clear(&res);
        return error.CefStringConversionFailed;
    }

    return res;
}

pub fn create_my_app(allocator: std.mem.Allocator) !*_my_app_t {
    const app = try allocator.create(_my_app_t);

    app.* = .{ .app = std.mem.zeroes(cef.cef_app_t), .ref_count = std.atomic.Value(u32).init(1) };

    // Set size and function pointers for app
    app.app.base.size = @sizeOf(cef.cef_app_t);

    // TODO: Add required callbacks

    return app;
}

pub fn execute_process(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) ?u8 {
    const exit_code = cef.cef_execute_process(args, app, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}

pub fn initialise(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) !void {
    var url = try cef_string_from_utf8("https://www.google.com");
    defer cef.cef_string_clear(&url);

    var settings = std.mem.zeroes(cef.cef_settings_t);
    settings.size = @sizeOf(cef.cef_settings_t);
    settings.windowless_rendering_enabled = 1;

    if (cef.cef_initialize(args, &settings, app, null) == 0) {
        return error.CefInitialisationFailed;
    }
}

pub fn shutdown() void {
    cef.cef_shutdown();
}
