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

test "normalized input and lifecycle operations release each acquired host" {
    const std = @import("std");
    const Browser = @import("browser.zig");
    const Mock = struct {
        browser: cef.cef_browser_t = std.mem.zeroes(cef.cef_browser_t),
        host: cef.cef_browser_host_t = std.mem.zeroes(cef.cef_browser_host_t),
        references: usize = 0,
        clicks: usize = 0,
        moves: usize = 0,
        wheels: usize = 0,
        keys: usize = 0,
        resizes: usize = 0,
        closes: usize = 0,
        focuses: usize = 0,

        fn owner(host: [*c]cef.cef_browser_host_t) *@This() {
            const ptr: *cef.cef_browser_host_t = host;
            return @fieldParentPtr("host", ptr);
        }
        fn get_host(browser: [*c]cef.cef_browser_t) callconv(.c) [*c]cef.cef_browser_host_t {
            const ptr: *cef.cef_browser_t = browser;
            const self: *@This() = @fieldParentPtr("browser", ptr);
            self.references += 1;
            return &self.host;
        }
        fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
            const ptr: *cef.cef_base_ref_counted_t = base;
            const host: *cef.cef_browser_host_t = @fieldParentPtr("base", ptr);
            const self = owner(host);
            std.debug.assert(self.references > 0);
            self.references -= 1;
            return @intFromBool(self.references == 0);
        }
        fn focus(host: [*c]cef.cef_browser_host_t, focused: c_int) callconv(.c) void {
            std.debug.assert(focused == 1);
            owner(host).focuses += 1;
        }
        fn click(host: [*c]cef.cef_browser_host_t, event: [*c]const cef.cef_mouse_event_t, button: cef.cef_mouse_button_type_t, up: c_int, count: c_int) callconv(.c) void {
            std.debug.assert(event.*.x == 10 and event.*.y == 20);
            std.debug.assert(button == cef.MBT_LEFT and count == 2);
            std.debug.assert(up == @as(c_int, @intCast(owner(host).clicks)));
            owner(host).clicks += 1;
        }
        fn move(host: [*c]cef.cef_browser_host_t, event: [*c]const cef.cef_mouse_event_t, leave: c_int) callconv(.c) void {
            std.debug.assert(event.*.x == 10 and event.*.y == 20);
            std.debug.assert(event.*.modifiers == cef.EVENTFLAG_SHIFT_DOWN and leave == 0);
            owner(host).moves += 1;
        }
        fn wheel(host: [*c]cef.cef_browser_host_t, event: [*c]const cef.cef_mouse_event_t, dx: c_int, dy: c_int) callconv(.c) void {
            std.debug.assert(event.*.x == 10 and event.*.y == 20);
            std.debug.assert(dx == 0 and dy == -120);
            owner(host).wheels += 1;
        }
        fn key(host: [*c]cef.cef_browser_host_t, event: [*c]const cef.cef_key_event_t) callconv(.c) void {
            std.debug.assert(event.*.windows_key_code == 'A');
            owner(host).keys += 1;
        }
        fn resize(host: [*c]cef.cef_browser_host_t) callconv(.c) void {
            owner(host).resizes += 1;
        }
        fn close(host: [*c]cef.cef_browser_host_t, force: c_int) callconv(.c) void {
            std.debug.assert(force == 0);
            owner(host).closes += 1;
        }
    };
    var mock: Mock = .{};
    mock.browser.get_host = Mock.get_host;
    mock.host.base.release = Mock.release;
    mock.host.set_focus = Mock.focus;
    mock.host.send_mouse_click_event = Mock.click;
    mock.host.send_mouse_move_event = Mock.move;
    mock.host.send_mouse_wheel_event = Mock.wheel;
    mock.host.send_key_event = Mock.key;
    mock.host.was_resized = Mock.resize;
    mock.host.close_browser = Mock.close;
    var client: Client = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = std.testing.allocator,
    };
    mouse_move(&client, 10, 20, 0);
    try std.testing.expectEqual(@as(c_int, 10), client.cursor_x);
    try std.testing.expect(!mouse_wheel(&client, 0, -120));
    client.browser = &mock.browser;
    const event: cef.cef_mouse_event_t = .{ .x = 10, .y = 20, .modifiers = 0 };
    mouse_click(&client, &event, cef.MBT_LEFT, false, 2);
    mouse_click(&client, &event, cef.MBT_LEFT, true, 2);
    mouse_move(&client, 10, 20, cef.EVENTFLAG_SHIFT_DOWN);
    try std.testing.expect(mouse_wheel(&client, 0, -120));
    var key_event = std.mem.zeroes(cef.cef_key_event_t);
    key_event.windows_key_code = 'A';
    key_down(&client, &key_event);
    Browser.resize(&client, 640, 480);
    Browser.resize(&client, 640, 480);
    try std.testing.expect(Browser.request_close(&client));
    try std.testing.expectEqual(@as(usize, 0), mock.references);
    try std.testing.expectEqual(@as(usize, 2), mock.clicks);
    try std.testing.expectEqual(@as(usize, 2), mock.focuses);
    inline for (.{ "moves", "wheels", "keys", "resizes", "closes" }) |field| {
        try std.testing.expectEqual(@as(usize, 1), @field(mock, field));
    }
}
