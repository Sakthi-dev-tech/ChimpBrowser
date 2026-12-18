const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");

pub const App = struct {
    app: cef.cef_app_t,
    ref_count: std.atomic.Value(u32),

    render_process_handler: cef.cef_render_process_handler_t = std.mem.zeroes(cef.cef_render_process_handler_t),
    v8_handler: cef.cef_v8_handler_t = std.mem.zeroes(cef.cef_v8_handler_t),

    allocator: std.mem.Allocator,
};

pub const Client = struct {
    client: cef.cef_client_t,
    render_handler: cef.cef_render_handler_t =
        std.mem.zeroes(cef.cef_render_handler_t),

    lifespan_handler: cef.cef_life_span_handler_t = std.mem.zeroes(cef.cef_life_span_handler_t),

    browser: ?*cef.cef_browser_t = null,
    browser_closed_context: ?*anyopaque = null,
    browser_closed: ?*const fn(?*anyopaque) void = null,
    browser_creation_pending: bool = false,

    close_when_created: bool = false,

    ref_count: std.atomic.Value(u32),
    allocator: std.mem.Allocator,

    // Logical view size; GTK should update these later
    view_width: c_int = 0,
    view_height: c_int = 0,

    // Owned BGRA pixels from latest frame
    pixels: []u8 = &.{},
    pixel_width: c_int = 0,
    pixel_height: c_int = 0,

    // Cursor position
    cursor_x: c_int = 0,
    cursor_y: c_int = 0,

    // GTK will supply these callbacks
    // CEF can notify GTK to refresh
    redraw_context: ?*anyopaque = null,
    request_redraw: ?*const fn (?*anyopaque) void = null,

    // Browser Variables
    browser_current_mode: BROWSER_MODES = BROWSER_MODES.normal,
    input_context: ?InputContext = null
};

pub const BROWSER_MODES = enum {
    normal,
    insert,
    scroll,
    click
};

pub const InputContext = struct {
    url_entry: *adw.GtkWidget,
    mode_label: *adw.GtkLabel
};
