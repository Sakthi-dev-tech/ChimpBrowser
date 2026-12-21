//! Handles CEF client callbacks for frame capture, browser lifetime, and renderer messages.

const std = @import("std");
const cef = @import("cef");
const assert = @import("std").debug.assert;

const Client = @import("../constants.zig").Client;
const RefCounted = @import("ref_count.zig").RefCounted;
const Constants = @import("../constants.zig");
const Commands = @import("../commands.zig");

fn deinit_client(client: *Client) void {
    client.allocator.free(client.pixels);
}

fn ClientRef(comptime field_name: []const u8) type {
    return RefCounted(Client, field_name, deinit_client);
}

/// Returns pointer to a custom Client struct
pub fn create_client(allocator: std.mem.Allocator) !*Client {
    const client = try allocator.create(Client);

    client.* = .{ .client = std.mem.zeroes(cef.cef_client_t), .ref_count = std.atomic.Value(u32).init(1), .allocator = allocator };

    client.client.base = ClientRef("client").initBase();
    client.client.get_render_handler = get_render_handler;
    client.client.get_life_span_handler = get_life_span_handler;
    client.client.on_process_message_received = on_process_message_received;

    client.render_handler.base = ClientRef("render_handler").initBase();
    client.render_handler.get_view_rect = get_view_rect;
    client.render_handler.on_paint = on_paint;

    client.lifespan_handler.base = ClientRef("lifespan_handler").initBase();
    client.lifespan_handler.on_after_created = on_after_created;
    client.lifespan_handler.on_before_close = on_before_close;

    client.client.get_display_handler = get_display_handler;

    client.display_handler.base = ClientRef("display_handler").initBase();
    client.display_handler.on_address_change = on_address_change;


    return client;
}

// ========================================
// Callback Functions for Client
// ========================================

fn get_render_handler(
    self: [*c]cef.cef_client_t,
) callconv(.c) *cef.cef_render_handler_t {
    const client = ClientRef("client").getOwner(self);
    const handler = &client.render_handler;

    handler.base.add_ref.?(&handler.base);
    return handler;
}

// ========================================
// Callback Functions for Render
// ========================================

fn get_view_rect(handler: [*c]cef.cef_render_handler_t, browser: [*c]cef.cef_browser_t, rect: [*c]cef.cef_rect_t) callconv(.c) void {
    defer release_browser_argument(browser);
    const client = ClientRef("render_handler").getOwner(handler);

    rect.* = .{
        .x = 0,
        .y = 0,
        .width = @max(client.view_width, 1),
        .height = @max(client.view_height, 1),
    };
}

fn on_paint(
    handler: [*c]cef.cef_render_handler_t,
    browser: [*c]cef.cef_browser_t,
    kind: cef.cef_paint_element_type_t,
    _: usize,
    _: [*c]const cef.cef_rect_t,
    buffer: ?*const anyopaque,
    width: c_int,
    height: c_int,
) callconv(.c) void {
    defer release_browser_argument(browser);
    if (kind != cef.PET_VIEW) return;
    if (buffer == null or width <= 0 or height <= 0) return;

    const client = ClientRef("render_handler").getOwner(handler);
    const pixel_count = std.math.mul(usize, @intCast(width), @intCast(height)) catch return;
    const byte_count = std.math.mul(usize, pixel_count, 4) catch return;

    if (client.pixels.len != byte_count) {
        const resized = client.allocator.realloc(client.pixels, byte_count) catch {
            std.debug.print("CEF: Unable to allocate frame buffer\n", .{});
            return;
        };
        client.pixels = resized; // update the buffer in the client struct
    }

    const source: [*]const u8 = @ptrCast(buffer.?);
    @memcpy(client.pixels, source[0..byte_count]); // we are copying the memory as CEF owns the original buffer,
    // and we shld not be retaining it

    client.pixel_height = height;
    client.pixel_width = width;

    if (client.request_redraw) |redraw| {
        redraw(client.redraw_context);
    }
}

// ========================================
// Callback Functions for Lifetime
// ========================================

fn get_life_span_handler(
    self: [*c]cef.cef_client_t,
) callconv(.c) [*c]cef.cef_life_span_handler_t {
    const client = ClientRef("client").getOwner(self);
    const handler = &client.lifespan_handler;

    handler.base.add_ref.?(&handler.base);
    return handler;
}

fn on_process_message_received(self: [*c]cef.cef_client_t, browser: [*c]cef.cef_browser_t, frame: [*c]cef.cef_frame_t, source_process: cef.cef_process_id_t, message: [*c]cef.cef_process_message_t) callconv(.c) c_int {
    defer release_browser_argument(browser);

    defer {
        if (frame != null) {
            _ = frame.*.base.release.?(&frame.*.base);
        }

        if (message != null) {
            _ = message.*.base.release.?(&message.*.base);
        }
    }

    if (source_process != cef.PID_RENDERER) return 0;
    if (frame == null or message == null) return 0;
    if (frame.*.is_main.?(frame) == 0) return 0;

    const name = message.*.get_name.?(message);
    if (name == null) return 0;
    defer cef.cef_string_userfree_utf16_free(name);

    switch (retrieve_callback_message(name)) {
        .clickEnded => {
            const client = ClientRef("client").getOwner(self);
            Commands.set_mode(client, .normal);
        },
        .unknown => {
            return 0;
        }
    }

    return 1;
}

fn on_after_created(self: [*c]cef.cef_life_span_handler_t, browser_ptr: [*c]cef.cef_browser_t) callconv(.c) void {
    const client = ClientRef("lifespan_handler").getOwner(self);
    const browser: *cef.cef_browser_t = browser_ptr;

    assert(client.browser == null);
    assert(client.browser_creation_pending);

    // Adopt the reference transferred by CEF; on_before_close releases it.
    client.browser = browser;

    client.browser_creation_pending = false;

    if (client.close_when_created) {
        client.close_when_created = false;

        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);

        host.*.close_browser.?(host, 0);
    }
}

/// Release browser reference when passed in as an argument
fn release_browser_argument(browser: [*c]cef.cef_browser_t) void {
    // Non-self ref-counted callback arguments transfer a reference to us.
    if (browser != null) {
        _ = browser.*.base.release.?(&browser.*.base);
    }
}

fn on_before_close(self: [*c]cef.cef_life_span_handler_t, browser_arg: [*c]cef.cef_browser_t) callconv(.c) void {
    defer release_browser_argument(browser_arg);
    const client = ClientRef("lifespan_handler").getOwner(self);

    assert(client.browser != null);
    assert(client.browser == browser_arg);
    assert(!client.browser_creation_pending); // Browser should not be creating now

    if (client.browser) |browser| {
        client.browser = null;
        _ = browser.base.release.?(&browser.base);
    }

    if (client.browser_closed) |notify| {
        notify(client.browser_closed_context);
    }
}

fn get_display_handler(
    self: [*c]cef.cef_client_t
    ) callconv(.c) *cef.cef_display_handler_t {
    const client = ClientRef("client").getOwner(self);
    const handler = &client.display_handler;

    handler.base.add_ref.?(&handler.base);
    return handler;
}

fn on_address_change(
    handler: [*c]cef.cef_display_handler_t,
    browser: [*c]cef.cef_browser_t,
    frame: [*c]cef.cef_frame_t,
    url: [*c]const cef.cef_string_t
    ) callconv(.c) void {
    defer release_browser_argument(browser);
    defer _ = frame.*.base.release.?(&frame.*.base);

    // Ignore iframe navigations
    if (frame.*.is_main.?(frame) == 0) return;

    const client = ClientRef("display_handler").getOwner(handler);

    var utf8 = std.mem.zeroes(cef.cef_string_utf8_t);
    if (cef.cef_string_utf16_to_utf8(
            url.*.str,
            url.*.length,
            &utf8
            ) == 0) return;
    defer cef.cef_string_utf8_clear(&utf8);

    if (client.on_url_changed) |callback| {
        callback(client.url_context, utf8.str orelse "");
    }
}

// ========================================
// Misc Functions
// ========================================
fn retrieve_callback_message(received_msg: [*c]cef.cef_string_utf16_t) Constants.BROWSER_CALLBACK_MESSAGES {
    std.debug.assert(received_msg.*.length > 0);

    const click_ended_message = std.unicode.utf8ToUtf16LeStringLiteral("chimp.click_ended");

    if (check_equal_messages(click_ended_message, received_msg)) {
        return Constants.BROWSER_CALLBACK_MESSAGES.clickEnded;
    }

    std.log.info("Unknown callback message received", .{});
    return Constants.BROWSER_CALLBACK_MESSAGES.unknown;
}

fn check_equal_messages(expected: []const u16, received: [*c]cef.cef_string_utf16_t) bool {
    if (received.*.length != expected.len) return false;
    if (!std.mem.eql(u16, received.*.str[0..received.*.length], expected)) return false;

    return true;
}
