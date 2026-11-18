const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");
const ui = @import("linux/main_ui.zig");
const Io = std.Io;

pub fn main() !void {
    std.debug.print("CEF Settings Size: {d}\n", .{@sizeOf(cef.cef_settings_t)});

    const hash = cef.cef_api_hash(cef.CEF_API_VERSION, 0);
    if (hash == null) return error.CefApiUnavailable;

    std.debug.print("CEF API hash: {s}\n", .{std.mem.span(hash)});
    std.debug.print("CEF API version: {d}\n", .{cef.cef_api_version()});

    std.debug.print("GTK Version: {d}.{d}.{d}", .{
        adw.gtk_get_major_version(),
        adw.gtk_get_minor_version(),
        adw.gtk_get_micro_version(),
    });

    try ui.run();
}
