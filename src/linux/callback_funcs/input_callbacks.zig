const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");

const Client = @import("../../core/constants.zig").Client;

// ========================================
// Mouse Click Events 
// ========================================

fn get_mouse_event_modifier(controller: ?*adw.GtkEventController, button: u32, mouse_up: bool) u32 {
    const state = adw.gtk_event_controller_get_current_event_state(
        @ptrCast(controller)
        );

    var modifiers: u32 = 0;

    if (state & adw.GDK_SHIFT_MASK != 0)
       modifiers |= cef.EVENTFLAG_SHIFT_DOWN;
    if (state & adw.GDK_CONTROL_MASK != 0)
       modifiers |= cef.EVENTFLAG_CONTROL_DOWN;
    if (state & adw.GDK_ALT_MASK != 0)
       modifiers |= cef.EVENTFLAG_ALT_DOWN;

    if (state & adw.GDK_BUTTON1_MASK != 0)
       modifiers |= cef.EVENTFLAG_LEFT_MOUSE_BUTTON;
    if (state & adw.GDK_BUTTON2_MASK != 0)
       modifiers |= cef.EVENTFLAG_MIDDLE_MOUSE_BUTTON;
    if (state & adw.GDK_BUTTON3_MASK != 0)
       modifiers |= cef.EVENTFLAG_RIGHT_MOUSE_BUTTON;

    const button_flag: u32 = switch (button) {
        1 => cef.EVENTFLAG_LEFT_MOUSE_BUTTON,
        2 => cef.EVENTFLAG_MIDDLE_MOUSE_BUTTON,
        3 => cef.EVENTFLAG_RIGHT_MOUSE_BUTTON,
        else => unreachable
    };

    if (mouse_up) {
        modifiers &= ~button_flag;
    } else {
        modifiers |= button_flag;
    }

    return modifiers;
}

fn forward_click(
    gesture: *adw.GtkGestureClick,
    count: c_int,
    x: f64,
    y: f64,
    data: adw.gpointer,
    mouse_up: bool
    ) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const browser = client.browser orelse return;

    const button = adw.gtk_gesture_single_get_current_button(
        @ptrCast(gesture)
        );

    const cef_button: cef.cef_mouse_button_type_t = switch (button) {
        1 => cef.MBT_LEFT,
        2 => cef.MBT_MIDDLE,
        3 => cef.MBT_RIGHT,
        else => return
    };

    const modifiers = get_mouse_event_modifier(@ptrCast(gesture), button, mouse_up);

    var event = std.mem.zeroes(cef.cef_mouse_event_t);
    event.x = @intFromFloat(@floor(x));
    event.y = @intFromFloat(@floor(y));
    event.modifiers = modifiers;

    std.debug.print("button={d}, up={}, browser=({d}, {d})\n", .{
           button, mouse_up, event.x, event.y,
    });

    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);

    if (!mouse_up) host.*.set_focus.?(host, 1);

    host.*.send_mouse_click_event.?(
        host,
        &event,
        cef_button,
        @intFromBool(mouse_up),
        count
        );
}

pub fn mouse_pressed(
    gesture: *adw.GtkGestureClick,
    count: c_int,
    x: f64,
    y: f64,
    data: adw.gpointer
    ) callconv(.c) void {
    forward_click(
        gesture,
        count,
        x,
        y,
        data,
        false
        );
}

pub fn mouse_released(
    gesture: *adw.GtkGestureClick,
    count: c_int,
    x: f64,
    y: f64,
    data: adw.gpointer
    ) callconv(.c) void {
    forward_click(
        gesture,
        count,
        x,
        y,
        data,
        true
        );
}

// ========================================
// Mouse Scroll Event 
// ========================================

pub fn mouse_scrolled(
    _: *adw.GtkEventControllerScroll,
    dx: f64,
    dy: f64,
    data: adw.gpointer
    ) callconv(.c) adw.gboolean {
    // Forward to CEF here
    const client: *Client = @ptrCast(@alignCast(data.?));
    defer _ = client;

    std.debug.print("Scroll detected => dx = {d}, dy = {d}\n", .{dx, dy});
    return 1; //  Event handled
}

