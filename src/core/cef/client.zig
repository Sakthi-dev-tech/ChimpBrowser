const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");
const assert = @import("std").debug.assert;

const Client = @import("../constants.zig").Client;
const RefCounted = @import("ref_count.zig").RefCounted;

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
    @memcpy(client.pixels, source[0..byte_count]); // we are copying the memory as CEF owns the original buffer, and we shld not be retaining it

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

fn on_process_message_received(
    self: [*c]cef.cef_client_t,
    browser: [*c]cef.cef_browser_t,
    frame: [*c]cef.cef_frame_t,
    source_process: cef.cef_process_id_t,
    message: [*c]cef.cef_process_message_t
    ) callconv(.c) c_int {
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

    const expected = std.unicode.utf8ToUtf16LeStringLiteral("chimp.click_ended");

    if (name.*.length != expected.len) return 0;
    if (!std.mem.eql(u16, name.*.str[0..name.*.length], expected)) return 0;

    const client = ClientRef("client").getOwner(self);

    std.log.info("Received click_ended; current mode: {s}", .{@tagName(client.browser_current_mode)});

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

// ========================================
// Client Callback Functions Tests
// ========================================

test "get_render_handler returns an owned reference" {
    const client = try create_client(std.testing.allocator);
    defer _ = client.client.base.release.?(&client.client.base);

    const handler = client.client.get_render_handler.?(&client.client);
    defer _ = handler.*.base.release.?(&handler.*.base);

    try std.testing.expect(handler == &client.render_handler);
    try std.testing.expectEqual(
        @as(u32, 2),
        client.ref_count.load(.acquire),
    );
}

// ========================================
// Render Callback Functions Tests
// ========================================

test "render handler shares client reference count" {
    const client = try create_client(std.testing.allocator);
    const base = &client.render_handler.base;

    try std.testing.expect(ClientRef("render_handler").fromBase(base) == client);
    try std.testing.expectEqual(@as(c_int, 1), base.has_one_ref.?(base));
    base.add_ref.?(base);
    try std.testing.expectEqual(@as(u32, 2), client.ref_count.load(.acquire));
    try std.testing.expectEqual(@as(c_int, 0), base.has_one_ref.?(base));
    try std.testing.expectEqual(@as(c_int, 1), base.has_at_least_one_ref.?(base));
    try std.testing.expectEqual(@as(c_int, 0), client.client.base.release.?(&client.client.base));
    try std.testing.expectEqual(@as(c_int, 1), base.has_one_ref.?(base));
    try std.testing.expectEqual(@as(c_int, 1), base.release.?(base));
}

test "on_paint copies pixels into owned storage" {
    const client = try create_client(std.testing.allocator);
    defer _ = client.client.base.release.?(&client.client.base);

    var source = [_]u8{ 10, 20, 30, 255 };

    on_paint(
        &client.render_handler,
        null,
        cef.PET_VIEW,
        0,
        null,
        @ptrCast(&source),
        1,
        1,
    );

    source[0] = 99;

    try std.testing.expectEqualSlices(
        u8,
        &.{ 10, 20, 30, 255 },
        client.pixels,
    );
    try std.testing.expectEqual(@as(c_int, 1), client.pixel_width);
    try std.testing.expectEqual(@as(c_int, 1), client.pixel_height);
}

// ========================================
// Lifetime Callback Functions Tests
// ========================================

test "browser callback references are consumed including skipped frames" {
    const MockBrowser = struct {
        browser: cef.cef_browser_t = std.mem.zeroes(cef.cef_browser_t),
        references: usize = 5,

        fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
            const base_ptr: *cef.cef_base_ref_counted_t = base;
            const browser: *cef.cef_browser_t = @fieldParentPtr("base", base_ptr);
            const self: *@This() = @fieldParentPtr("browser", browser);
            assert(self.references > 0);
            self.references -= 1;
            return @intFromBool(self.references == 0);
        }
    };
    var mock: MockBrowser = .{};
    mock.browser.base.release = MockBrowser.release;

    const client = try create_client(std.testing.allocator);
    defer _ = client.client.base.release.?(&client.client.base);

    client.browser_creation_pending = true;
    on_after_created(&client.lifespan_handler, &mock.browser);
    try std.testing.expect(!client.browser_creation_pending);
    try std.testing.expect(client.browser == &mock.browser);
    try std.testing.expectEqual(@as(usize, 5), mock.references);

    var rect: cef.cef_rect_t = undefined;
    get_view_rect(&client.render_handler, &mock.browser, &rect);
    try std.testing.expectEqual(@as(usize, 4), mock.references);

    const pixels = [_]u8{ 1, 2, 3, 255 };
    on_paint(&client.render_handler, &mock.browser, cef.PET_VIEW, 0, null, &pixels, 1, 1);
    try std.testing.expectEqual(@as(usize, 3), mock.references);
    on_paint(&client.render_handler, &mock.browser, cef.PET_POPUP, 0, null, null, 0, 0);
    try std.testing.expectEqual(@as(usize, 2), mock.references);

    on_before_close(&client.lifespan_handler, &mock.browser);
    try std.testing.expect(client.browser == null);
    try std.testing.expectEqual(@as(usize, 0), mock.references);
}

test "lifespan handler returns an owned reference" {
    const client = try create_client(std.testing.allocator);
    defer _ = client.client.base.release.?(&client.client.base);

    const handler = client.client.get_life_span_handler.?(&client.client);
    defer _ = handler.*.base.release.?(&handler.*.base);

    try std.testing.expect(handler == &client.lifespan_handler);
    try std.testing.expectEqual(
        @as(u32, 2),
        client.ref_count.load(.acquire),
    );
}
