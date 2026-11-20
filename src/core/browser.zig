const std = @import("std");
const cef = @import("cef");

fn cef_string_from_utf8(s: []const u8) !cef.cef_string_t {
    var res: cef.cef_string_t = std.mem.zeroes(cef.cef_string_t);
    if (cef.cef_string_utf8_to_utf16(s.ptr, s.len, &res) == 0) {
        cef.cef_string_clear(&res);
        return error.CefStringConversionFailed;
    }

    return res;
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
