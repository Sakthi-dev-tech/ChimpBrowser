const std = @import("std");
const cef = @import("cef");
const utils = @import("utils.zig");

pub fn initialise(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) !void {
    var url = try utils.cef_string_from_utf8("https://www.google.com");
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
