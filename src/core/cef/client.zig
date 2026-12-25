//! Routes main-browser callbacks to the Views UI and Vim commands.

const std = @import("std");
const cef = @import("cef");

const Client = @import("../constants.zig").Client;
const refs = @import("ref_count.zig");
const release = refs.releaseRef;

const commands = @import("../commands.zig");
const views = @import("views.zig");

fn ClientRef(comptime field_name: []const u8) type {
    return refs.RefCounted(Client, field_name, null);
}

pub fn create_client(allocator: std.mem.Allocator) !*Client {
    const client = try allocator.create(Client);

    client.* = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = allocator,
    };

    client.client.base = ClientRef("client").initBase();
    client.client.get_life_span_handler = get_life_span_handler;
    client.client.get_display_handler = get_display_handler;
    client.client.get_keyboard_handler = get_keyboard_handler;
    client.client.on_process_message_received = on_process_message_received;

    client.lifespan_handler.base = ClientRef("lifespan_handler").initBase();
    client.lifespan_handler.on_after_created = on_after_created;
    client.lifespan_handler.on_before_close = on_before_close;

    client.display_handler.base = ClientRef("display_handler").initBase();
    client.display_handler.on_address_change = on_address_change;

    client.keyboard_handler.base = ClientRef("keyboard_handler").initBase();
    client.keyboard_handler.on_pre_key_event = on_pre_key_event;

    return client;
}

fn get_life_span_handler(self: [*c]cef.cef_client_t) callconv(.c) [*c]cef.cef_life_span_handler_t {
    const handler = &ClientRef("client").getOwner(self).lifespan_handler;
    refs.retainRef(handler);
    return handler;
}

fn get_display_handler(self: [*c]cef.cef_client_t) callconv(.c) [*c]cef.cef_display_handler_t {
    const handler = &ClientRef("client").getOwner(self).display_handler;
    refs.retainRef(handler);
    return handler;
}

fn get_keyboard_handler(self: [*c]cef.cef_client_t) callconv(.c) [*c]cef.cef_keyboard_handler_t {
    const handler = &ClientRef("client").getOwner(self).keyboard_handler;
    refs.retainRef(handler);
    return handler;
}

fn on_after_created(self: [*c]cef.cef_life_span_handler_t, browser: [*c]cef.cef_browser_t) callconv(.c) void {
    if (browser.*.is_popup.?(browser) != 0) return release(browser);

    const client = ClientRef("lifespan_handler").getOwner(self);
    std.debug.assert(client.browser == null);
    client.browser = browser; // Adopt the callback reference until on_before_close.
}

fn is_main_browser(client: *Client, browser: *cef.cef_browser_t) bool {
    const main = client.browser orelse return false;
    return main.get_identifier.?(main) == browser.get_identifier.?(browser);
}

fn on_before_close(self: [*c]cef.cef_life_span_handler_t, browser: [*c]cef.cef_browser_t) callconv(.c) void {
    defer release(browser);

    const client = ClientRef("lifespan_handler").getOwner(self);
    if (is_main_browser(client, browser)) {
        release(client.browser.?);
        client.browser = null;
    }
}

fn on_address_change(self: [*c]cef.cef_display_handler_t, browser: [*c]cef.cef_browser_t, frame: [*c]cef.cef_frame_t, _: [*c]const cef.cef_string_t) callconv(.c) void {
    defer release(browser);
    defer release(frame);

    const client = ClientRef("display_handler").getOwner(self);
    if (!is_main_browser(client, browser) or frame.*.is_main.?(frame) == 0) return;

    @import("pill.zig").update(client, false);
}

fn on_pre_key_event(self: [*c]cef.cef_keyboard_handler_t, browser: [*c]cef.cef_browser_t, event: [*c]const cef.cef_key_event_t, _: cef.cef_event_handle_t, _: [*c]c_int) callconv(.c) c_int {
    defer release(browser);

    const client = ClientRef("keyboard_handler").getOwner(self);
    if (!is_main_browser(client, browser) or !views.key_down(event)) return 0;

    if (views.focus_shortcut(event)) {
        @import("pill.zig").update(client, true);
        return 1;
    }

    if (event.*.windows_key_code == 0x1b) {
        commands.cancel(client);
        return 1;
    }

    if (event.*.modifiers & views.modifiers != 0) return 0;
    return @intFromBool(commands.handle_key(client, event.*.unmodified_character));
}

fn on_process_message_received(self: [*c]cef.cef_client_t, browser: [*c]cef.cef_browser_t, frame: [*c]cef.cef_frame_t, source: cef.cef_process_id_t, message: [*c]cef.cef_process_message_t) callconv(.c) c_int {
    defer release(browser);
    defer if (frame != null) release(frame);
    defer if (message != null) release(message);

    const client = ClientRef("client").getOwner(self);
    if (!is_main_browser(client, browser) or source != cef.PID_RENDERER or frame == null or message == null or frame.*.is_main.?(frame) == 0) return 0;

    const name = message.*.get_name.?(message) orelse return 0;
    defer cef.cef_string_userfree_utf16_free(name);
    const ended = std.unicode.utf8ToUtf16LeStringLiteral("chimp.click_ended");
    if (name.*.length != ended.len or !std.mem.eql(u16, name.*.str[0..ended.len], ended)) return 0;

    if (client.browser_current_mode == .click) commands.set_mode(client, .normal);
    return 1;
}
