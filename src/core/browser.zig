const std = @import("std");
const cef = @import("cef");

pub fn execute_process(args: *const cef.cef_main_args_t) ?u8 {
    const exit_code = cef.cef_execute_process(args, null, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}

pub fn initialise(args: *const cef.cef_main_args_t) !void {
    var settings = std.mem.zeroes(cef.cef_settings_t);
    settings.size = @sizeOf(cef.cef_settings_t);
    settings.windowless_rendering_enabled = 1;

    if (cef.cef_initialize(args, &settings, null, null) == 0) {
        return error.CefInitialisationFailed;
    }
}

pub fn shutdown() void {
    cef.cef_shutdown();
}
