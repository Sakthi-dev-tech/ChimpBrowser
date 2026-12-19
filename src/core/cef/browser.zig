const std = @import("std");
const cef = @import("cef");
const utils = @import("../utils.zig");
const Client = @import("../constants.zig").Client;

pub fn create_browser(client: *cef.cef_client_t) !void {
    var window_info = std.mem.zeroes(cef.cef_window_info_t);

    window_info.size = @sizeOf(cef.cef_window_info_t);
    window_info.bounds.width = 800;
    window_info.bounds.height = 600;
    window_info.windowless_rendering_enabled = 1;

    var browser_settings = std.mem.zeroes(cef.cef_browser_settings_t);
    browser_settings.size = @sizeOf(cef.cef_browser_settings_t);

    const url_text = "https://ziglang.org/documentation/0.16.0/#Slices";
    var url = std.mem.zeroes(cef.cef_string_t);
    if (cef.cef_string_from_ascii(url_text.ptr, url_text.len, &url) == 0) {
        return error.StringConversionFailed;
    }
    defer cef.cef_string_clear(&url);

    // CEF consumes this reference; keep the caller's reference intact.
    client.base.add_ref.?(&client.base);
    if (cef.cef_browser_host_create_browser(&window_info, client, &url, &browser_settings, null, // extra info
        null // request context
    ) == 0) {
        return error.CefBrowserHostCreationFailed;
    }
}

pub fn initialise(
    args: *const cef.cef_main_args_t,
    app: *cef.cef_app_t,
) !void {
    var settings = std.mem.zeroes(cef.cef_settings_t);
    settings.size = @sizeOf(cef.cef_settings_t);
    settings.windowless_rendering_enabled = 1;
    settings.root_cache_path = try utils.cef_string_from_utf8("/home/sakthi/.cache/ChimpBrowser" // TODO: Need to use a dynamic path with path validity check
    );
    defer cef.cef_string_clear(&settings.root_cache_path);

    // CEF consumes this reference; keep the caller's reference intact.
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

pub fn resize(client: *Client, width: c_int, height: c_int) void {
    if (width <= 0 or height <= 0) return;
    if (client.view_width == width and client.view_height == height) return;
    client.view_width = width;
    client.view_height = height;
    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);
        host.*.was_resized.?(host);
    }
}

/// Returns true while the frontend must wait for asynchronous browser closing.
pub fn request_close(client: *Client) bool {
    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);
        host.*.close_browser.?(host, 0);
        return true;
    }
    if (client.browser_creation_pending) {
        client.close_when_created = true;
        return true;
    }
    return false;
}

test "resize ignores invalid dimensions and close waits for browser creation" {
    var client: Client = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = std.testing.allocator,
    };
    resize(&client, 640, 480);
    resize(&client, 0, 600);
    resize(&client, 800, -1);
    try std.testing.expectEqual(@as(c_int, 640), client.view_width);
    try std.testing.expectEqual(@as(c_int, 480), client.view_height);
    try std.testing.expect(!request_close(&client));
    client.browser_creation_pending = true;
    try std.testing.expect(request_close(&client));
    try std.testing.expect(client.close_when_created);
}
