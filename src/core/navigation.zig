//! Converts address text into URLs or Google searches and navigates the CEF main frame.

const std = @import("std");
const cef = @import("cef");

const Client = @import("constants.zig").Client;
const utils = @import("utils.zig");

fn address_from_text(allocator: std.mem.Allocator, text: []const u8) !?[]u8 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return null;

    if (std.mem.startsWith(u8, trimmed, "https://") or std.mem.startsWith(u8, trimmed, "http://")) {
        return try allocator.dupe(u8, trimmed);
    }

    return try allocator.print("https://google.com/search?q={s}", .{trimmed});
}

/// Returns whether navigation was submitted; the frontend decides where to focus.
pub fn navigate(client: *Client, text: []const u8) !bool {
    const browser = client.browser orelse return false;

    const address = try address_from_text(client.allocator, text) orelse return false;
    defer client.allocator.free(address);

    var url = try utils.cef_string_from_utf8(address);
    defer cef.cef_string_clear(&url);

    const frame = browser.get_main_frame.?(browser) orelse return false;
    defer _ = frame.*.base.release.?(&frame.*.base);

    frame.*.load_url.?(frame, &url);
    return true;
}
