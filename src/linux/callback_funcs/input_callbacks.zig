//! Routes GTK input to browser commands or CEF, manages URL focus, and updates the mode label.
const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");
const Client = @import("../../core/constants.zig").Client;
const BrowserModes = @import("../../core/constants.zig").BROWSER_MODES;
const commands = @import("../../core/commands.zig");
const input = @import("../../core/cef/input.zig");

fn get_base_modifiers(state: c_uint) u32 {
    var modifiers: u32 = 0;
    if (state & adw.GDK_SHIFT_MASK != 0) modifiers |= cef.EVENTFLAG_SHIFT_DOWN;
    if (state & adw.GDK_CONTROL_MASK != 0) modifiers |= cef.EVENTFLAG_CONTROL_DOWN;
    if (state & adw.GDK_ALT_MASK != 0) modifiers |= cef.EVENTFLAG_ALT_DOWN;
    if (state & adw.GDK_BUTTON1_MASK != 0) modifiers |= cef.EVENTFLAG_LEFT_MOUSE_BUTTON;
    if (state & adw.GDK_BUTTON2_MASK != 0) modifiers |= cef.EVENTFLAG_MIDDLE_MOUSE_BUTTON;
    if (state & adw.GDK_BUTTON3_MASK != 0) modifiers |= cef.EVENTFLAG_RIGHT_MOUSE_BUTTON;
    return modifiers;
}

fn get_mouse_event_modifier(state: c_uint, button: c_uint, mouse_up: bool) u32 {
    var modifiers = get_base_modifiers(state);
    const button_flag: u32 = switch (button) {
        1 => cef.EVENTFLAG_LEFT_MOUSE_BUTTON,
        2 => cef.EVENTFLAG_MIDDLE_MOUSE_BUTTON,
        3 => cef.EVENTFLAG_RIGHT_MOUSE_BUTTON,
        else => unreachable,
    };
    if (mouse_up) {
        modifiers &= ~button_flag;
    } else {
        modifiers |= button_flag;
    }
    return modifiers;
}

fn forward_click(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer, mouse_up: bool) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const button = adw.gtk_gesture_single_get_current_button(@ptrCast(gesture));
    const cef_button: cef.cef_mouse_button_type_t = switch (button) {
        1 => cef.MBT_LEFT,
        2 => cef.MBT_MIDDLE,
        3 => cef.MBT_RIGHT,
        else => return,
    };
    const state = adw.gtk_event_controller_get_current_event_state(@ptrCast(gesture));
    const event: cef.cef_mouse_event_t = .{
        .x = @intFromFloat(@floor(x)),
        .y = @intFromFloat(@floor(y)),
        .modifiers = get_mouse_event_modifier(state, button, mouse_up),
    };
    input.mouse_click(client, &event, cef_button, mouse_up, count);
}

pub fn mouse_pressed(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    forward_click(gesture, count, x, y, data, false);
}

pub fn mouse_released(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    forward_click(gesture, count, x, y, data, true);
}

pub fn mouse_moved(controller: *adw.GtkEventControllerMotion, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const state = adw.gtk_event_controller_get_current_event_state(@ptrCast(controller));
    input.mouse_move(client, @intFromFloat(@floor(x)), @intFromFloat(@floor(y)), get_base_modifiers(state));
}

pub fn mouse_scrolled_vert(_: *adw.GtkEventControllerScroll, dx: f64, dy: f64, data: adw.gpointer) callconv(.c) adw.gboolean {
    const client: *Client = @ptrCast(@alignCast(data.?));
    if (client.browser == null) return 0;
    // GTK and CEF use opposite scroll directions.
    const wheel_dx: c_int = @intFromFloat(-dx * commands.SCROLL_PX);
    const wheel_dy: c_int = @intFromFloat(-dy * commands.SCROLL_PX);
    return @intFromBool(input.mouse_wheel(client, wheel_dx, wheel_dy));
}

pub fn handle_general_keyboard_events(
    controller: *adw.GtkEventControllerKey,
    keyval: adw.guint,
    keycode: adw.guint,
    state: adw.GdkModifierType,
    data: adw.gpointer,
) callconv(.c) adw.gboolean {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const entry: *adw.GtkWidget = @ptrCast(@alignCast(adw.g_object_get_data(@ptrCast(@alignCast(controller)), "url-entry").?));
    const shortcut_modifiers = state & (adw.GDK_CONTROL_MASK | adw.GDK_ALT_MASK | adw.GDK_SUPER_MASK | adw.GDK_SHIFT_MASK | adw.GDK_META_MASK | adw.GDK_HYPER_MASK);

    if (shortcut_modifiers == adw.GDK_CONTROL_MASK and keyval == adw.GDK_KEY_l) {
        _ = adw.gtk_widget_grab_focus(entry);
        adw.gtk_editable_select_region(@ptrCast(entry), 0, -1);
        return 1;
    }

    const widget = adw.gtk_event_controller_get_widget(@ptrCast(controller));
    const root = adw.gtk_widget_get_root(widget) orelse return 0;
    if (adw.gtk_root_get_focus(root)) |focus| {
        if (focus == entry or adw.gtk_widget_is_ancestor(focus, entry) != 0) return 0;
    }

    // Escape takes precedence over other keybindings outside the URL entry.
    if (keyval == adw.GDK_KEY_Escape) {
        commands.set_mode(client, .normal);
        return 1;
    }
    switch (client.browser_current_mode) {
        .insert => return handle_keydown_during_insert_mode(client, keyval, keycode, state),
        .click => return handle_keydown_during_click_mode(client, keyval, keycode, state),
        else => {},
    }
    if (shortcut_modifiers != 0) return 0;
    return @intFromBool(commands.handle_key(client, @intCast(adw.gdk_keyval_to_unicode(keyval))));
}

fn handle_keydown_during_click_mode(client: *Client, keyval: adw.guint, keycode: adw.guint, state: adw.GdkModifierType) adw.gboolean {
    if (client.browser == null) return 1;
    const virtual_key: c_int = switch (keyval) {
        adw.GDK_KEY_a...adw.GDK_KEY_z => @as(c_int, @intCast(keyval - adw.GDK_KEY_a + 'A')),
        adw.GDK_KEY_A...adw.GDK_KEY_Z => @as(c_int, @intCast(keyval - adw.GDK_KEY_A + 'A')),
        adw.GDK_KEY_Escape => 0x1B,
        adw.GDK_KEY_BackSpace => 0x08,
        else => return 1,
    };
    var event = std.mem.zeroes(cef.cef_key_event_t);
    event.size = @sizeOf(cef.cef_key_event_t);
    event.type = cef.KEYEVENT_RAWKEYDOWN;
    event.windows_key_code = virtual_key;
    event.native_key_code = @intCast(keycode);
    event.modifiers = get_base_modifiers(state);
    event.character = switch (keyval) {
        adw.GDK_KEY_Escape => 0x1B,
        adw.GDK_KEY_BackSpace => 0x08,
        else => @intCast(keyval),
    };
    event.unmodified_character = event.character;
    input.key_down(client, &event);
    return 1;
}

fn handle_keydown_during_insert_mode(client: *Client, keyval: adw.guint, keycode: adw.guint, state: adw.GdkModifierType) adw.gboolean {
    if (client.browser == null) return 1;

    const char: u32 = switch (keyval) {
        adw.GDK_KEY_BackSpace => 0x08,
        adw.GDK_KEY_Tab, adw.GDK_KEY_ISO_Left_Tab => 0x09,
        adw.GDK_KEY_Return, adw.GDK_KEY_KP_Enter => 0x0D,
        else => blk: {
            const unicode = adw.gdk_keyval_to_unicode(keyval);
            if (unicode < 32 or unicode > 126) return 1;
            break :blk unicode;
        },
    };

    var event = std.mem.zeroes(cef.cef_key_event_t);
    event.size = @sizeOf(cef.cef_key_event_t);
    event.type = cef.KEYEVENT_RAWKEYDOWN;
    event.windows_key_code = @intCast(adw.gdk_keyval_to_upper(char));
    event.native_key_code = @intCast(keycode);
    event.modifiers = get_base_modifiers(state);
    event.character = @intCast(char);
    event.unmodified_character = event.character;

    input.key_down(client, &event);

    event.type = cef.KEYEVENT_CHAR;
    event.windows_key_code = @intCast(char);
    input.key_down(client, &event);

    return 1;
}

pub fn mode_changed(context: ?*anyopaque, previous: BrowserModes, current: BrowserModes) void {
    const label: *adw.GtkLabel = @ptrCast(@alignCast(context.?));
    const widget: *adw.GtkWidget = @ptrCast(@alignCast(label));
    adw.gtk_widget_remove_css_class(widget, @tagName(previous));
    adw.gtk_label_set_text(label, switch (current) {
        .normal => "NORMAL",
        .insert => "INSERT",
        .scroll => "SCROLL",
        .click => "CLICK",
    });
    adw.gtk_widget_add_css_class(widget, @tagName(current));
}
