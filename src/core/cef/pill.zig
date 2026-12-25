//! The address bar runs in its own BrowserView, never in website DOMs.

const std = @import("std");
const cef = @import("cef");

const Client = @import("../constants.zig").Client;
const refs = @import("ref_count.zig");
const retain = refs.retainRef;
const release = refs.releaseRef;
const string = @import("../utils.zig").cef_string_from_utf8;

const PillRef = refs.RefCounted(Client, "pill_client", null);
const RequestRef = refs.RefCounted(Client, "pill_requests", null);

// Inline local assets for the app, keeping the same HTML usable in a browser.
const document = blk: {
    @setEvalBranchQuota(500000);

    const html = @embedFile("../../ui/index.html");
    const css_tag = "<link rel=\"stylesheet\" href=\"style.css\">";
    const js_tag = "<script src=\"main.js\"></script>";

    const style = std.mem.find(u8, html, css_tag) orelse @compileError("Missing pill stylesheet link");
    const script = std.mem.find(u8, html, js_tag) orelse @compileError("Missing pill script tag");
    const page = html[0..style] ++ "<style>" ++ @embedFile("../../ui/style.css") ++ "</style>" ++
        html[style + css_tag.len .. script] ++ "<script>" ++ @embedFile("../../ui/main.js") ++ "</script>" ++ html[script + js_tag.len ..];

    const encoder = std.base64.standard.Encoder;
    var data: [encoder.calcSize(page.len)]u8 = undefined;
    _ = encoder.encode(&data, page);

    break :blk "data:text/html;base64," ++ data;
};

fn trusted(url: [*c]const cef.cef_string_t) bool {
    if (url == null or url.*.length != document.len) return false;

    for (url.*.str[0..document.len], document) |unit, byte| if (unit != byte) return false;
    return true;
}

pub fn is_pill(frame: *cef.cef_frame_t) bool {
    const url = frame.get_url.?(frame) orelse return false;
    defer cef.cef_string_userfree_utf16_free(url);
    return trusted(url);
}

pub fn attach(client: *Client, window: *cef.cef_window_t) !void {
    client.pill_client.base = PillRef.initBase();
    client.pill_client.on_process_message_received = receive;
    client.pill_client.get_request_handler = requests;

    client.pill_requests.base = RequestRef.initBase();
    client.pill_requests.on_before_browse = before_browse;

    client.pill_delegate.base.base = refs.RefCounted(Client, "pill_delegate", null).initBase();
    client.pill_delegate.get_browser_runtime_style = alloy;

    var settings = std.mem.zeroes(cef.cef_browser_settings_t);
    settings.size = @sizeOf(cef.cef_browser_settings_t);

    var url = try string(document);
    defer cef.cef_string_clear(&url);

    retain(&client.pill_client);
    retain(&client.pill_delegate);
    const view: *cef.cef_browser_view_t = cef.cef_browser_view_create(&client.pill_client, &url, &settings, null, null, &client.pill_delegate) orelse return error.PillCreationFailed;
    client.pill = view;

    retain(view);
    client.overlay = window.add_overlay_view.?(window, &view.base, cef.CEF_DOCKING_MODE_CUSTOM, 1) orelse return error.OverlayCreationFailed;
}

fn alloy(_: [*c]cef.cef_browser_view_delegate_t) callconv(.c) cef.cef_runtime_style_t {
    return cef.CEF_RUNTIME_STYLE_ALLOY;
}

fn requests(self: [*c]cef.cef_client_t) callconv(.c) [*c]cef.cef_request_handler_t {
    const handler = &PillRef.getOwner(self).pill_requests;
    retain(handler);
    return handler;
}

fn before_browse(_: [*c]cef.cef_request_handler_t, browser: [*c]cef.cef_browser_t, frame: [*c]cef.cef_frame_t, request: [*c]cef.cef_request_t, _: c_int, _: c_int) callconv(.c) c_int {
    defer release(browser);
    defer release(frame);
    defer release(request);

    const url = request.*.get_url.?(request) orelse return 1;
    defer cef.cef_string_userfree_utf16_free(url);
    return @intFromBool(frame.*.is_main.?(frame) == 0 or !trusted(url));
}

extern fn chimp_focus_window(handle: ?*anyopaque) void;

fn focus_view(view: *cef.cef_browser_view_t, browser: *cef.cef_browser_t) void {
    // macOS gives the overlay a separate key window from the page.
    if (@import("builtin").os.tag == .macos) {
        const host = browser.get_host.?(browser);
        defer release(host);
        chimp_focus_window(host.*.get_window_handle.?(host));
    }
    view.base.request_focus.?(&view.base);
}

pub fn update(client: *Client, focus: bool) void {
    const view = client.pill orelse return;
    const main = client.browser orelse return;

    const browser = view.get_browser.?(view) orelse return;
    defer release(browser);
    const frame = browser.*.get_main_frame.?(browser) orelse return;
    defer release(frame);
    if (!is_pill(frame)) return;

    const page = main.get_main_frame.?(main) orelse return;
    defer release(page);
    const url = page.*.get_url.?(page) orelse return;
    defer cef.cef_string_userfree_utf16_free(url);

    var utf8 = std.mem.zeroes(cef.cef_string_utf8_t);
    if (cef.cef_string_utf16_to_utf8(url.*.str, url.*.length, &utf8) == 0) return;
    defer cef.cef_string_utf8_clear(&utf8);

    const quoted = std.json.Stringify.valueAlloc(client.allocator, utf8.str[0..utf8.length], .{}) catch return;
    defer client.allocator.free(quoted);
    const code = client.allocator.print("window.updatePill?.({s}, '{s}', {})", .{ quoted, @tagName(client.browser_current_mode), focus }) catch return;
    defer client.allocator.free(code);

    var script = string(code) catch return;
    defer cef.cef_string_clear(&script);

    if (focus) focus_view(view, browser);
    frame.*.execute_java_script.?(frame, &script, null, 1);
}

fn receive(self: [*c]cef.cef_client_t, browser: [*c]cef.cef_browser_t, frame: [*c]cef.cef_frame_t, source: cef.cef_process_id_t, message: [*c]cef.cef_process_message_t) callconv(.c) c_int {
    defer release(browser);
    defer release(frame);
    defer release(message);

    const client = PillRef.getOwner(self);
    const view = client.pill orelse return 0;
    const ui = view.get_browser.?(view) orelse return 0;
    defer release(ui);

    if (source != cef.PID_RENDERER or ui.*.get_identifier.?(ui) != browser.*.get_identifier.?(browser) or frame.*.is_main.?(frame) == 0 or !is_pill(frame)) return 0;

    const name = message.*.get_name.?(message) orelse return 0;
    defer cef.cef_string_userfree_utf16_free(name);
    const expected = std.unicode.utf8ToUtf16LeStringLiteral("chimp.submit");
    if (name.*.length != expected.len or !std.mem.eql(u16, name.*.str[0..expected.len], expected)) return 0;

    const args = message.*.get_argument_list.?(message) orelse return 0;
    defer release(args);

    switch (args.*.get_size.?(args)) {
        0 => {
            // A windowed BrowserView paints an opaque canvas under transparent CSS.
            view.base.set_background_color.?(&view.base, 0);
            const host = ui.*.get_host.?(ui);
            defer release(host);

            const transparent =
                \\{"id":1,"method":"Emulation.setDefaultBackgroundColorOverride","params":{"color":{"r":0,"g":0,"b":0,"a":0}}}
            ;
            if (host.*.send_dev_tools_message.?(host, transparent.ptr, transparent.len) == 0)
                std.log.warn("Could not enable pill transparency", .{});

            update(client, false);
            return 1;
        },
        1 => {},
        else => return 0,
    }

    if (args.*.get_type.?(args, 0) != cef.VTYPE_STRING) return 0;
    const text = args.*.get_string.?(args, 0);
    defer if (text != null) cef.cef_string_userfree_utf16_free(text);

    if (text != null and text.*.length != 0) {
        if (text.*.length > 32768) return 0;

        var utf8 = std.mem.zeroes(cef.cef_string_utf8_t);
        if (cef.cef_string_utf16_to_utf8(text.*.str, text.*.length, &utf8) == 0) return 0;
        defer cef.cef_string_utf8_clear(&utf8);

        if (!(@import("../navigation.zig").navigate(client, utf8.str[0..utf8.length]) catch return 0)) return 0;
    }

    @import("../commands.zig").cancel(client);

    const main = client.browser orelse return 1;
    retain(main);
    const content = cef.cef_browser_view_get_for_browser(main) orelse return 1;
    defer release(content);
    focus_view(content, main);
    return 1;
}
