//! All callback functions for any input events

const std = @import("std");
const cef = @import("cef");
const adw = @import("adw");

const Client = @import("../../core/constants.zig").Client;
const BrowserModes = @import("../../core/constants.zig").BROWSER_MODES;
const utils = @import("../../core/utils.zig");

const scroll_script = @embedFile("../../assets/javascript_scripts/scroll_logic.js");
const click_script = @embedFile("../../assets/javascript_scripts/click_logic.js");

const SCROLL_PX = 120.0;

// ========================================
// Base Modifiers Getter Functions
// ========================================

/// Returns modifier for SHIFT/CTRL/ALT/MOUSE BTN 1-3
fn get_base_modifiers(state: c_uint) u32 {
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

    return modifiers;
}

fn get_mouse_event_modifier(state: c_uint, button: c_uint, mouse_up: bool) u32 {
    var modifiers: u32 = get_base_modifiers(state);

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

// ========================================
// Mouse Events
// ========================================

fn forward_click(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer, mouse_up: bool) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const browser = client.browser orelse return;

    const button = adw.gtk_gesture_single_get_current_button(@ptrCast(gesture));

    const cef_button: cef.cef_mouse_button_type_t = switch (button) {
        1 => cef.MBT_LEFT,
        2 => cef.MBT_MIDDLE,
        3 => cef.MBT_RIGHT,
        else => return,
    };

    const state = adw.gtk_event_controller_get_current_event_state(@ptrCast(gesture));

    const modifiers: u32 = get_mouse_event_modifier(state, button, mouse_up);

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

    host.*.send_mouse_click_event.?(host, &event, cef_button, @intFromBool(mouse_up), count);
}

pub fn mouse_pressed(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    forward_click(gesture, count, x, y, data, false);
}

pub fn mouse_released(gesture: *adw.GtkGestureClick, count: c_int, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    forward_click(gesture, count, x, y, data, true);
}

pub fn mouse_moved(controller: *adw.GtkEventControllerMotion, x: f64, y: f64, data: adw.gpointer) callconv(.c) void {
    const client: *Client = @ptrCast(@alignCast(data.?));
    client.cursor_x = @intFromFloat(@floor(x));
    client.cursor_y = @intFromFloat(@floor(y));

    const browser = client.browser orelse return;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);

    const state = adw.gtk_event_controller_get_current_event_state(@ptrCast(controller));
    const event: cef.cef_mouse_event_t = .{ .x = client.cursor_x, .y = client.cursor_y, .modifiers = get_base_modifiers(state) };

    host.*.send_mouse_move_event.?(host, &event, 0);
}

pub fn mouse_scrolled_vert(_: *adw.GtkEventControllerScroll, dx: f64, dy: f64, data: adw.gpointer) callconv(.c) adw.gboolean {
    const client: *Client = @ptrCast(@alignCast(data.?));
    const browser = client.browser orelse return 0;

    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);

    const mouse_event: cef.cef_mouse_event_t = .{ .x = client.cursor_x, .y = client.cursor_y, .modifiers = 0 };

    // Negative for dx and dy as cef and GTK handles the scroll direction differently
    const wheel_dx: c_int = @intFromFloat(-dx * SCROLL_PX);
    const wheel_dy: c_int = @intFromFloat(-dy * SCROLL_PX);

    host.*.send_mouse_wheel_event.?(host, &mouse_event, wheel_dx, wheel_dy);

    return 1;
}

// ========================================
// Keyboard Events
// ========================================

pub fn handle_general_keyboard_events(
    controller: *adw.GtkEventControllerKey,
    keyval: adw.guint,
    keycode: adw.guint,
    state: adw.GdkModifierType,
    data: adw.gpointer,
) callconv(.c) adw.gboolean {
    const client: *Client = @ptrCast(@alignCast(data.?));

    const shortcut_modifiers = state & (adw.GDK_CONTROL_MASK | adw.GDK_ALT_MASK | adw.GDK_SUPER_MASK | adw.GDK_SHIFT_MASK | adw.GDK_META_MASK | adw.GDK_HYPER_MASK);

    if (shortcut_modifiers == adw.GDK_CONTROL_MASK and keyval == adw.GDK_KEY_l) {
        return handle_jump_to_edit_url(client.input_context.?.url_entry);
    }

    const widget = adw.gtk_event_controller_get_widget(@ptrCast(controller));
    const root = adw.gtk_widget_get_root(widget) orelse return 0;

    if (adw.gtk_root_get_focus(root)) |focus| {
        const entry = client.input_context.?.url_entry;
        if (focus == entry or adw.gtk_widget_is_ancestor(focus, entry) != 0) {
            return 0;
        }
    }

    if (client.browser_current_mode == .click) {
        return handle_keydown_during_click_mode(client, keyval, keycode, state);
    }

    // If some shortcut modifier is pressed, we return not handled as it might be used by GTK
    if (shortcut_modifiers != 0) return 0;

    switch (client.browser_current_mode) {
        .normal => {
            switch (keyval) {
                adw.GDK_KEY_s => return handle_choose_scroll_area(client),
                adw.GDK_KEY_c => return handle_choose_click_area(client),
                adw.GDK_KEY_h => return trigger_scroll(client, ScrollDirection.left),
                adw.GDK_KEY_j => return trigger_scroll(client, ScrollDirection.down),
                adw.GDK_KEY_k => return trigger_scroll(client, ScrollDirection.up),
                adw.GDK_KEY_l => return trigger_scroll(client, ScrollDirection.right),
                else => return 0,
            }
        },

        .scroll => {
            if (keyval >= adw.GDK_KEY_1 and keyval <= adw.GDK_KEY_9) {
                // User chose a scroll section
                const number = keyval - adw.GDK_KEY_0;

                set_mode(client, .normal);
                return handle_select_scroll_area(client, number);
            }
        },

        .click => {
            if (keyval == adw.GDK_KEY_Escape) {
                set_mode(client, .normal);
            }
        },

        else => {},
    }

    if (keyval == adw.GDK_KEY_Escape) {
        // reset mode to normal
        set_mode(client, .normal);
        return 1;
    }

    return 0; // None of our cases handled the input, let GTK handle it
}

/// This function allows the user to jump to the URL to edit it
fn handle_jump_to_edit_url(entry: *adw.GtkWidget) callconv(.c) adw.gboolean {
    _ = adw.gtk_widget_grab_focus(entry);
    adw.gtk_editable_select_region(@ptrCast(entry), 0, -1);

    return 1; // Consume the shortcut instead of forwarding it.
}

/// Draws on the DOM scrollable elements for the user to choose from
fn handle_choose_scroll_area(client: *Client) callconv(.c) adw.gboolean {
    const browser = client.browser orelse return 0;
    const frame = browser.get_main_frame.?(browser) orelse return 0;
    defer _ = frame.*.base.release.?(&frame.*.base);

    var script = utils.cef_string_from_utf8(scroll_script) catch return 1;
    defer cef.cef_string_clear(&script);

    var source = utils.cef_string_from_utf8("chimp://scripts/scroll_logic.js") catch return 1;
    defer cef.cef_string_clear(&source);

    frame.*.execute_java_script.?(frame, &script, &source, 1);

    set_mode(client, .scroll);
    return 1;
}

/// Run the JS script for click overlay
fn handle_choose_click_area(client: *Client) adw.gboolean {
    const browser = client.browser orelse return 1;
    const frame = browser.get_main_frame.?(browser) orelse return 1;
    defer _ = frame.*.base.release.?(&frame.*.base);

    var script = utils.cef_string_from_utf8(click_script) catch return 1;
    defer cef.cef_string_clear(&script);

    var source = utils.cef_string_from_utf8("chimp://scripts/click_logic.js") catch return 1;
    defer cef.cef_string_clear(&source);

    frame.*.execute_java_script.?(frame, &script, &source, 1);

    set_mode(client, .click);
    return 1;
}

/// Allows user to select the scroll area they want to scroll on the browser
fn handle_select_scroll_area(client: *Client, number: u32) adw.gboolean {
    const browser = client.browser orelse return 1;
    const frame = browser.get_main_frame.?(browser) orelse return 1;
    defer _ = frame.*.base.release.?(&frame.*.base);

    var buffer: [64]u8 = undefined;
    const code = std.fmt.bufPrint(&buffer, "window.chimpScroll?.select({d});", .{number}) catch return 1;

    var script = utils.cef_string_from_utf8(code) catch return 1;
    defer cef.cef_string_clear(&script);

    var source = utils.cef_string_from_utf8("chimp://scripts/scroll_logic.js") catch return 1;
    defer cef.cef_string_clear(&source);

    frame.*.execute_java_script.?(frame, &script, &source, 1);

    return 1;
}

/// Handle keydown events during click mode
fn handle_keydown_during_click_mode(client: *Client, keyval: adw.guint, keycode: adw.guint, state: adw.GdkModifierType) adw.gboolean {
    std.debug.print("CLICK keyval={d} keycode={d}\n", .{keyval, keycode});
    const browser = client.browser orelse return 1;

    const virtual_key: c_int = switch (keyval) {
        adw.GDK_KEY_a...adw.GDK_KEY_z => @as(c_int, @intCast(keyval - adw.GDK_KEY_a + 'A')),
        adw.GDK_KEY_A...adw.GDK_KEY_Z => @as(c_int, @intCast(keyval - adw.GDK_KEY_A + 'A')),

        adw.GDK_KEY_Escape => 0x1B,
        adw.GDK_KEY_BackSpace => 0x08,

        else => return 1,
    };

    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);

    host.*.set_focus.?(host, 1);

   var event = std.mem.zeroes(cef.cef_key_event_t);
   event.size = @sizeOf(cef.cef_key_event_t);
   event.type = cef.KEYEVENT_RAWKEYDOWN;
   event.windows_key_code = virtual_key;
   event.native_key_code = @intCast(keycode);
   event.modifiers = get_base_modifiers(state);

   // This handler accepts only ASCII letters, Escape, and Backspace.
   const character: u16 = switch (keyval) {
       adw.GDK_KEY_Escape => 0x1B,
       adw.GDK_KEY_BackSpace => 0x08,
       else => @intCast(keyval),
   };

   event.character = character;
   event.unmodified_character = character;

   host.*.send_key_event.?(host, &event);

    return 1;
}

fn trigger_scroll(client: *Client, scroll_dir: ScrollDirection) adw.gboolean {
    const browser = client.browser orelse return 1;
    const frame = browser.get_main_frame.?(browser) orelse return 1;
    defer _ = frame.*.base.release.?(&frame.*.base);

    const offset: Offset = scroll_dir.offset();

    var buffer: [64]u8 = undefined;
    const code = std.fmt.bufPrint(&buffer, "window.chimpScroll?.scrollBy({d}, {d});", .{ offset.left, offset.top }) catch return 1;

    var script = utils.cef_string_from_utf8(code) catch return 1;
    defer cef.cef_string_clear(&script);

    var source = utils.cef_string_from_utf8("chimp://scripts/scroll_logic.js") catch return 1;
    defer cef.cef_string_clear(&source);

    frame.*.execute_java_script.?(frame, &script, &source, 1);

    return 1;
}

/// Set mode of ChimpBrowser
///
/// @param client Pointer to a Client struct
/// @param n_mode The new mode to set Chimp to using the enum BrowserModes
fn set_mode(client: *Client, n_mode: BrowserModes) void {
    const label = client.input_context.?.mode_label;
    const widget: *adw.GtkWidget = @ptrCast(@alignCast(label));

    adw.gtk_widget_remove_css_class(widget, @tagName(client.browser_current_mode));

    client.browser_current_mode = n_mode;

    adw.gtk_label_set_text(label, switch (n_mode) {
        .normal => "NORMAL",
        .insert => "INSERT",
        .scroll => "SCROLL",
        .click => "CLICK",
    });
    adw.gtk_widget_add_css_class(widget, @tagName(n_mode));
}

// ========================================
// Constant Declarations for this File
// ========================================

const Offset = struct {
    left: f64,
    top: f64,
};

const ScrollDirection = enum {
    left,
    down,
    up,
    right,

    fn offset(self: ScrollDirection) Offset {
        return switch (self) {
            .left => .{ .left = -SCROLL_PX, .top = 0 },
            .down => .{ .left = 0, .top = SCROLL_PX },
            .up => .{ .left = 0, .top = -SCROLL_PX },
            .right => .{ .left = SCROLL_PX, .top = 0 },
        };
    }
};
