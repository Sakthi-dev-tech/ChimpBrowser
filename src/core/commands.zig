//! Browser commands shared by all frontends.
const std = @import("std");
const cef = @import("cef");
const constants = @import("constants.zig");
const Client = constants.Client;
const BrowserModes = constants.BROWSER_MODES;
const utils = @import("utils.zig");

const scroll_script = @embedFile("../assets/javascript_scripts/scroll_logic.js");
const click_script = @embedFile("../assets/javascript_scripts/click_logic.js");
const scroll_source = "chimp://scripts/scroll_logic.js";

pub const SCROLL_PX = 120.0;

pub const Offset = struct { left: f64, top: f64 };
pub const ScrollDirection = enum {
    left,
    down,
    up,
    right,

    pub fn offset(self: ScrollDirection) Offset {
        return switch (self) {
            .left => .{ .left = -SCROLL_PX, .top = 0 },
            .down => .{ .left = 0, .top = SCROLL_PX },
            .up => .{ .left = 0, .top = -SCROLL_PX },
            .right => .{ .left = SCROLL_PX, .top = 0 },
        };
    }
};

pub fn set_mode(client: *Client, mode: BrowserModes) void {
    const previous = client.browser_current_mode;
    client.browser_current_mode = mode;
    if (client.mode_changed) |notify| {
        notify(client.mode_changed_context, previous, mode);
    }
}

fn execute_script(client: *Client, code: []const u8, source_url: []const u8) !bool {
    const browser = client.browser orelse return false;
    const frame = browser.get_main_frame.?(browser) orelse return false;
    defer _ = frame.*.base.release.?(&frame.*.base);

    var script = try utils.cef_string_from_utf8(code);
    defer cef.cef_string_clear(&script);
    var source = try utils.cef_string_from_utf8(source_url);
    defer cef.cef_string_clear(&source);

    frame.*.execute_java_script.?(frame, &script, &source, 1);
    return true;
}

pub fn choose_scroll_area(client: *Client) bool {
    if (execute_script(client, scroll_script, scroll_source) catch return true) {
        set_mode(client, .scroll);
        return true;
    }
    return false;
}

pub fn choose_click_area(client: *Client) bool {
    if (execute_script(client, click_script, "chimp://scripts/click_logic.js") catch return true) {
        set_mode(client, .click);
    }
    return true;
}

pub fn select_scroll_area(client: *Client, number: u32) void {
    var buffer: [64]u8 = undefined;
    const code = std.fmt.bufPrint(&buffer, "window.chimpScroll?.select({d});", .{number}) catch return;
    _ = execute_script(client, code, scroll_source) catch return;
}

pub fn trigger_scroll(client: *Client, direction: ScrollDirection) void {
    const offset = direction.offset();
    var buffer: [64]u8 = undefined;
    const code = std.fmt.bufPrint(&buffer, "window.chimpScroll?.scrollBy({d}, {d});", .{ offset.left, offset.top }) catch return;
    _ = execute_script(client, code, scroll_source) catch return;
}

/// Handle unmodified Unicode command keys after the frontend checks focus.
pub fn handle_key(client: *Client, key: u21) bool {
    switch (client.browser_current_mode) {
        .normal => switch (key) {
            's' => return choose_scroll_area(client),
            'c' => return choose_click_area(client),
            'h' => trigger_scroll(client, .left),
            'j' => trigger_scroll(client, .down),
            'k' => trigger_scroll(client, .up),
            'l' => trigger_scroll(client, .right),
            else => return false,
        },
        .scroll => {
            if (key < '1' or key > '9') return false;
            set_mode(client, .normal);
            select_scroll_area(client, key - '0');
        },
        else => return false,
    }
    return true;
}

test "mode changes notify the frontend after updating shared state" {
    const Observer = struct {
        client: *Client,
        called: bool = false,

        fn changed(context: ?*anyopaque, previous: BrowserModes, current: BrowserModes) void {
            const self: *@This() = @ptrCast(@alignCast(context.?));
            std.debug.assert(previous == .normal);
            std.debug.assert(current == .scroll);
            std.debug.assert(self.client.browser_current_mode == current);
            self.called = true;
        }
    };
    var client: Client = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = std.testing.allocator,
    };
    var observer: Observer = .{ .client = &client };
    client.mode_changed_context = &observer;
    client.mode_changed = Observer.changed;
    set_mode(&client, .scroll);
    try std.testing.expect(observer.called);
    client.mode_changed = null;
    try std.testing.expect(!handle_key(&client, '0'));
    try std.testing.expect(handle_key(&client, '3'));
    try std.testing.expectEqual(BrowserModes.normal, client.browser_current_mode);
    try std.testing.expect(!handle_key(&client, 'x'));
}

test "scroll offsets preserve direction and distance" {
    try std.testing.expectEqual(Offset{ .left = -120, .top = 0 }, ScrollDirection.left.offset());
    try std.testing.expectEqual(Offset{ .left = 0, .top = 120 }, ScrollDirection.down.offset());
    try std.testing.expectEqual(Offset{ .left = 0, .top = -120 }, ScrollDirection.up.offset());
    try std.testing.expectEqual(Offset{ .left = 120, .top = 0 }, ScrollDirection.right.offset());
}
