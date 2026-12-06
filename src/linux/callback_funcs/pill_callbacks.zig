const adw = @import("adw");
const cef = @import("cef");

const std = @import("std");
const utils = @import("../../core/utils.zig");

const Client = @import("../../core/constants.zig").Client;

pub fn url_entry_activated(
    entry: *adw.GtkEntry,
    data: adw.gpointer,
) callconv(.c) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const browser = client.browser orelse return;

    const text = std.mem.trim(
        u8,
        std.mem.span(adw.gtk_editable_get_text(@ptrCast(entry))),
        " \t\r\n",
    );
    if (text.len == 0) return;

    const address = if (
        std.mem.startsWith(u8, text, "https://") or
        std.mem.startsWith(u8, text, "http://"))
    {
        std.heap.page_allocator.dupe(u8, text);
    } else {
        std.heap.page_allocator.print("https://{s}", .{text});
    };

    const full_url = address catch return;
    defer std.heap.page_allocator.free(full_url);

    var url = utils.cef_string_from_utf8(full_url) catch return;
    defer cef.cef_string_clear(&url);

    const frame = browser.get_main_frame.?(browser) orelse return;
    defer _ = frame.*.base.release.?(&frame.*.base);

    frame.*.load_url.?(frame, &url);

    // Return focus to root
    const root = adw.gtk_widget_get_root(@ptrCast(entry));
    adw.gtk_window_set_focus(@ptrCast(@alignCast(root)), null);
}
