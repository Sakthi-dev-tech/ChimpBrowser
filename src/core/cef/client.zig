const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");
const assert = @import("std").debug.assert;

const Client = @import("../constants.zig").Client;

/// Returns pointer to a custom Client struct
pub fn create_client(allocator: std.mem.Allocator) !*Client {
    const client = try allocator.create(Client);

    client.* = .{ .client = std.mem.zeroes(cef.cef_client_t), .ref_count = std.atomic.Value(u32).init(1), .allocator = allocator };

    client.client.base = .{
        .size = @sizeOf(cef.cef_client_t),
        .add_ref = add_ref,
        .release = release,
        .has_one_ref = has_one_ref,
        .has_at_least_one_ref = has_at_least_one_ref,
    };
    client.client.get_render_handler = get_render_handler;
    client.client.get_life_span_handler = get_life_span_handler;

    client.render_handler.base = .{
        .size = @sizeOf(cef.cef_render_handler_t),
        .add_ref = render_add_ref,
        .release = render_release,
        .has_one_ref = render_has_one_ref,
        .has_at_least_one_ref = render_has_at_least_one_ref,
    };
    client.render_handler.get_view_rect = get_view_rect;
    client.render_handler.on_paint = on_paint;

    client.lifespan_handler.base = .{
        .size = @sizeOf(cef.cef_life_span_handler_t),
        .add_ref = lifespan_add_ref,
        .release = lifespan_release,
        .has_one_ref = lifespan_has_one_ref,
        .has_at_least_one_ref = lifespan_has_at_least_one_ref
    };
    client.lifespan_handler.on_after_created = on_after_created;
    client.lifespan_handler.on_before_close = on_before_close;

    return client;
}

// ========================================
// Callback Functions for Client
// ========================================

fn owner(base: [*c]cef.cef_base_ref_counted_t) *Client {
    const base_ptr: *cef.cef_base_ref_counted_t = base;
    const client: *cef.cef_client_t = @fieldParentPtr("base", base_ptr);
    return @fieldParentPtr("client", client);
}

fn add_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
    const previous = owner(base).ref_count.fetchAdd(1, .monotonic);
    assert(previous > 0 and previous < std.math.maxInt(u32));
}

fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    const client = owner(base);

    const previous = client.ref_count.fetchSub(1, .acq_rel);
    assert(previous > 0);
    if (previous == 1) {
        const allocator = client.allocator;
        allocator.free(client.pixels);
        allocator.destroy(client);
        return 1;
    }
    return 0;
}

fn has_one_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    return @intFromBool(owner(base).ref_count.load(.acquire) == 1);
}

fn has_at_least_one_ref(
    base: [*c]cef.cef_base_ref_counted_t,
) callconv(.c) c_int {
    return @intFromBool(owner(base).ref_count.load(.acquire) >= 1);
}

fn get_render_handler(
    self: [*c]cef.cef_client_t,
    ) callconv(.c) *cef.cef_render_handler_t {
    const client = owner(&self.*.base);
    const handler = &client.render_handler;

    handler.base.add_ref.?(&handler.base);
    return handler;
}

// ========================================
// Callback Functions for Render 
// ========================================

fn render_owner(base: [*c]cef.cef_base_ref_counted_t) *Client {
    const base_ptr: *cef.cef_base_ref_counted_t = base;
    const handler: *cef.cef_render_handler_t = @fieldParentPtr("base", base_ptr);
    return @fieldParentPtr("render_handler", handler);
}

fn render_add_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
    const client = render_owner(base);
    add_ref(&client.client.base);
}

fn render_release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    const client = render_owner(base);
    return release(&client.client.base);
}

fn render_has_one_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    const client = render_owner(base);
    return has_one_ref(&client.client.base);
}

fn render_has_at_least_one_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    const client = render_owner(base);
    return has_at_least_one_ref(&client.client.base);
}

fn get_view_rect(handler: [*c]cef.cef_render_handler_t, browser: [*c]cef.cef_browser_t, rect: [*c]cef.cef_rect_t) callconv(.c) void {
    defer release_browser_argument(browser);
    const handler_ptr: *cef.cef_render_handler_t = handler;
    const client: *Client = @fieldParentPtr("render_handler", handler_ptr);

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

    const client = render_owner(&handler.*.base);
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

fn lifespan_base_owner(
   base: [*c]cef.cef_base_ref_counted_t,
) *Client {
   const base_ptr: *cef.cef_base_ref_counted_t = base;
   const handler: *cef.cef_life_span_handler_t =
       @fieldParentPtr("base", base_ptr);
   return lifespan_owner(handler);
}

fn lifespan_add_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
   const client = lifespan_base_owner(base);
   add_ref(&client.client.base);
}

fn lifespan_release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
   const client = lifespan_base_owner(base);
   return release(&client.client.base);
}

fn lifespan_has_one_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
   const client = lifespan_base_owner(base);
   return has_one_ref(&client.client.base);
}

fn lifespan_has_at_least_one_ref(
   base: [*c]cef.cef_base_ref_counted_t,
) callconv(.c) c_int {
   const client = lifespan_base_owner(base);
   return has_at_least_one_ref(&client.client.base);
}

fn get_life_span_handler(
   self: [*c]cef.cef_client_t,
) callconv(.c) [*c]cef.cef_life_span_handler_t {
   const client = owner(&self.*.base);
   const handler = &client.lifespan_handler;

   handler.base.add_ref.?(&handler.base);
   return handler;
}

fn lifespan_owner(
    self: [*c]cef.cef_life_span_handler_t
    ) *Client {
    const handler: *cef.cef_life_span_handler_t = self;
    const client: *Client = @fieldParentPtr("lifespan_handler", handler);
    return client;
}

fn on_after_created(
    self: [*c]cef.cef_life_span_handler_t,
    browser_ptr: [*c]cef.cef_browser_t
    ) callconv(.c) void {
    const handler: *cef.cef_life_span_handler_t = self;

    const client = lifespan_owner(handler);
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

fn release_browser_argument(browser: [*c]cef.cef_browser_t) void {
    // Non-self ref-counted callback arguments transfer a reference to us.
    if (browser != null) {
        _ = browser.*.base.release.?(&browser.*.base);
    }
}

fn on_before_close (
    self: [*c]cef.cef_life_span_handler_t,
    browser_arg: [*c]cef.cef_browser_t
    ) callconv(.c) void {
    defer release_browser_argument(browser_arg);
    const handler: *cef.cef_life_span_handler_t = self;

    const client = lifespan_owner(handler);
    assert(client.browser != null);
    assert(client.browser == browser_arg);
    assert(!client.browser_creation_pending);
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

    try std.testing.expect(render_owner(base) == client);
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

