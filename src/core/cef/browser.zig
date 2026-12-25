//! Initializes CEF with the platform's persistent profile.

const std = @import("std");
const cef = @import("cef");

const utils = @import("../utils.zig");

pub fn initialise(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) !void {
    var settings = std.mem.zeroes(cef.cef_settings_t);
    settings.size = @sizeOf(cef.cef_settings_t);

    const home = std.mem.span(std.c.getenv("HOME") orelse return error.MissingHome);

    // Keep mock-encrypted data separate from the real Keychain profile.
    const cache = switch (@import("builtin").os.tag) {
        .macos => if (@import("app.zig").mock_keychain) "Library/Caches/ChimpBrowser-Debug" else "Library/Caches/ChimpBrowser",
        else => ".cache/ChimpBrowser",
    };

    const path = try std.fs.path.join(std.heap.page_allocator, &.{ home, cache });
    defer std.heap.page_allocator.free(path);
    settings.root_cache_path = try utils.cef_string_from_utf8(path);
    defer cef.cef_string_clear(&settings.root_cache_path);

    app.base.add_ref.?(&app.base);

    if (cef.cef_initialize(args, &settings, app, null) == 0) {
        const exit_code = cef.cef_get_exit_code();
        std.debug.print("CEF Initialisation Exit Code: {d}\n", .{exit_code});
        return error.CefInitialisationFailed;
    }
}

pub fn shutdown() void {
    cef.cef_shutdown();
}
