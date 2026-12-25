//! Native window with a full-size website and a separate HTML address bar.

const std = @import("std");
const cef = @import("cef");

const Client = @import("../constants.zig").Client;
const string = @import("../utils.zig").cef_string_from_utf8;
const refs = @import("ref_count.zig");
const release = refs.releaseRef;
const retain = refs.retainRef;

const WindowRef = refs.RefCounted(Client, "window_delegate", null);

pub fn open(client: *Client) !void {
    const delegate = &client.window_delegate;
    delegate.base.base.base = WindowRef.initBase();
    delegate.on_window_destroyed = destroyed;
    delegate.on_window_bounds_changed = resized;
    delegate.can_close = can_close;

    retain(delegate);
    const window: *cef.cef_window_t = cef.cef_window_create_top_level(delegate) orelse return error.WindowCreationFailed;
    defer release(window);
    errdefer window.close.?(window);

    var title = try string("Chimp Browser");
    defer cef.cef_string_clear(&title);
    window.set_title.?(window, &title);
    window.center_window.?(window, &.{ .width = 1200, .height = 800 });

    var url = try string("https://ziglang.org/documentation/0.16.0/#Slices");
    defer cef.cef_string_clear(&url);

    var settings = std.mem.zeroes(cef.cef_browser_settings_t);
    settings.size = @sizeOf(cef.cef_browser_settings_t);

    retain(&client.client);
    const view: *cef.cef_browser_view_t = cef.cef_browser_view_create(&client.client, &url, &settings, null, null, null) orelse return error.BrowserViewCreationFailed;
    retain(view);
    defer release(view);
    window.base.add_child_view.?(&window.base, &view.base);

    try @import("pill.zig").attach(client, window);
    position(client, window);

    // On macOS the overlay stays hidden if shown before its parent window.
    window.show.?(window);
    client.overlay.?.set_visible.?(client.overlay.?, 1);
    window.activate.?(window);
    view.base.request_focus.?(&view.base);
}

fn position(client: *Client, window: *cef.cef_window_t) void {
    const overlay = client.overlay orelse return;
    const size = window.base.base.get_size.?(&window.base.base);
    const width = @min(500, @max(1, size.width - 48));

    overlay.set_bounds.?(overlay, &.{ .x = @divTrunc(size.width - width, 2), .y = @max(0, size.height - 75), .width = width, .height = 40 });
}

fn resized(self: [*c]cef.cef_window_delegate_t, window: [*c]cef.cef_window_t, _: [*c]const cef.cef_rect_t) callconv(.c) void {
    defer release(window);
    position(WindowRef.getOwner(self), window);
}

fn can_close(self: [*c]cef.cef_window_delegate_t, window: [*c]cef.cef_window_t) callconv(.c) c_int {
    defer release(window);

    const browser = WindowRef.getOwner(self).browser orelse return 1;
    const host = browser.get_host.?(browser);
    defer release(host);

    return host.*.try_close_browser.?(host);
}

fn destroyed(self: [*c]cef.cef_window_delegate_t, window: [*c]cef.cef_window_t) callconv(.c) void {
    defer release(window);

    const client = WindowRef.getOwner(self);
    if (client.overlay) |overlay| release(overlay);
    if (client.pill) |pill| release(pill);

    client.overlay = null;
    client.pill = null;

    cef.cef_quit_message_loop();
}

pub const modifiers = cef.EVENTFLAG_CONTROL_DOWN | cef.EVENTFLAG_ALT_DOWN | cef.EVENTFLAG_SHIFT_DOWN | cef.EVENTFLAG_COMMAND_DOWN;

pub fn key_down(event: *const cef.cef_key_event_t) bool {
    return event.type == cef.KEYEVENT_RAWKEYDOWN or event.type == cef.KEYEVENT_KEYDOWN;
}

pub fn focus_shortcut(event: *const cef.cef_key_event_t) bool {
    const mods = event.modifiers & modifiers;
    return event.windows_key_code == 'L' and (mods == cef.EVENTFLAG_CONTROL_DOWN or mods == cef.EVENTFLAG_COMMAND_DOWN);
}
