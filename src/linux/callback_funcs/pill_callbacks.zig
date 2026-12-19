//! Submits GTK URL-entry text for navigation and clears entry focus afterward.
const std = @import("std");
const adw = @import("adw");
const Client = @import("../../core/constants.zig").Client;
const navigation = @import("../../core/navigation.zig");

pub fn url_entry_activated(entry: *adw.GtkEntry, data: adw.gpointer) callconv(.c) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const text = std.mem.span(adw.gtk_editable_get_text(@ptrCast(entry)));
    if (!(navigation.navigate(client, text) catch return)) return;

    const root = adw.gtk_widget_get_root(@ptrCast(entry));
    adw.gtk_window_set_focus(@ptrCast(@alignCast(root)), null);
}
