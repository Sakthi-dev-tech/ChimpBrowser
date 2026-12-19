//! Forward normalized input to CEF. Native event decoding belongs to the frontend.
const cef = @import("cef");
const Client = @import("../constants.zig").Client;

pub fn mouse_click(client: *Client, event: *const cef.cef_mouse_event_t, button: cef.cef_mouse_button_type_t, mouse_up: bool, count: c_int) void {
    const browser = client.browser orelse return;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);
    if (!mouse_up) host.*.set_focus.?(host, 1);
    host.*.send_mouse_click_event.?(host, event, button, @intFromBool(mouse_up), count);
}

pub fn mouse_move(client: *Client, x: c_int, y: c_int, modifiers: u32) void {
    client.cursor_x = x;
    client.cursor_y = y;
    const browser = client.browser orelse return;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);
    const event: cef.cef_mouse_event_t = .{ .x = x, .y = y, .modifiers = modifiers };
    host.*.send_mouse_move_event.?(host, &event, 0);
}

pub fn mouse_wheel(client: *Client, dx: c_int, dy: c_int) bool {
    const browser = client.browser orelse return false;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);
    const event: cef.cef_mouse_event_t = .{ .x = client.cursor_x, .y = client.cursor_y, .modifiers = 0 };
    host.*.send_mouse_wheel_event.?(host, &event, dx, dy);
    return true;
}

pub fn key_down(client: *Client, event: *const cef.cef_key_event_t) void {
    const browser = client.browser orelse return;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);
    host.*.set_focus.?(host, 1);
    host.*.send_key_event.?(host, event);
}
