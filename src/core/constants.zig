//! Shared CEF application and single-window browser state.

const std = @import("std");
const cef = @import("cef");

pub const App = struct {
    app: cef.cef_app_t,
    ref_count: std.atomic.Value(u32),
    allocator: std.mem.Allocator,

    ui: ?*Client = null,
    browser_process_handler: cef.cef_browser_process_handler_t = std.mem.zeroes(cef.cef_browser_process_handler_t),
    render_process_handler: cef.cef_render_process_handler_t = std.mem.zeroes(cef.cef_render_process_handler_t),
    v8_handler: cef.cef_v8_handler_t = std.mem.zeroes(cef.cef_v8_handler_t),
};

pub const Client = struct {
    client: cef.cef_client_t,
    ref_count: std.atomic.Value(u32),
    allocator: std.mem.Allocator,

    lifespan_handler: cef.cef_life_span_handler_t = std.mem.zeroes(cef.cef_life_span_handler_t),
    display_handler: cef.cef_display_handler_t = std.mem.zeroes(cef.cef_display_handler_t),
    keyboard_handler: cef.cef_keyboard_handler_t = std.mem.zeroes(cef.cef_keyboard_handler_t),
    window_delegate: cef.cef_window_delegate_t = std.mem.zeroes(cef.cef_window_delegate_t),

    pill_client: cef.cef_client_t = std.mem.zeroes(cef.cef_client_t),
    pill_delegate: cef.cef_browser_view_delegate_t = std.mem.zeroes(cef.cef_browser_view_delegate_t),
    pill_requests: cef.cef_request_handler_t = std.mem.zeroes(cef.cef_request_handler_t),
    pill_resources: cef.cef_resource_request_handler_t = std.mem.zeroes(cef.cef_resource_request_handler_t),

    startup_error: ?anyerror = null,
    browser: ?*cef.cef_browser_t = null,
    pill: ?*cef.cef_browser_view_t = null,
    overlay: ?*cef.cef_overlay_controller_t = null,

    browser_current_mode: BROWSER_MODES = .normal,
};

pub const BROWSER_MODES = enum { normal, insert, scroll, click };
