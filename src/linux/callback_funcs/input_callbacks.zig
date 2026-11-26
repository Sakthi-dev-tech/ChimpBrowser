const std = @import("std");
const cef = @import("cef");
const ui = @import("ui");

const Client = @import("../../core/constants.zig").Client;

fn modifiers() u32 {
    const keys = ui.SDL_GetModState();
    const buttons = ui.SDL_GetMouseState(null, null);

    var result: u32 = 0;
    if (keys & ui.SDL_KMOD_SHIFT != 0) result |= cef.EVENTFLAG_SHIFT_DOWN;
    if (keys & ui.SDL_KMOD_CTRL != 0) result |= cef.EVENTFLAG_CONTROL_DOWN;
    if (keys & ui.SDL_KMOD_ALT != 0) result |= cef.EVENTFLAG_ALT_DOWN;
    if (keys & ui.SDL_KMOD_GUI != 0) result |= cef.EVENTFLAG_COMMAND_DOWN;

    if (buttons & ui.SDL_BUTTON_LMASK != 0) result |= cef.EVENTFLAG_LEFT_MOUSE_BUTTON;
    if (buttons & ui.SDL_BUTTON_MMASK != 0) result |= cef.EVENTFLAG_MIDDLE_MOUSE_BUTTON;
    if (buttons & ui.SDL_BUTTON_RMASK != 0) result |= cef.EVENTFLAG_RIGHT_MOUSE_BUTTON;

    return result;
}

pub fn forward(client: *Client, event: *const ui.SDL_Event) void {
    const browser = client.browser orelse return;
    const host = browser.get_host.?(browser);
    defer _ = host.*.base.release.?(&host.*.base);

    var mouse = std.mem.zeroes(cef.cef_mouse_event_t);
    mouse.modifiers = modifiers();

    switch (event.type) {
        ui.SDL_EVENT_MOUSE_MOTION => {
            mouse.x = @intFromFloat(event.motion.x);
            mouse.y = @intFromFloat(event.motion.y);
            host.*.send_mouse_move_event.?(host, &mouse, 0);
        },
        ui.SDL_EVENT_MOUSE_BUTTON_DOWN, ui.SDL_EVENT_MOUSE_BUTTON_UP => {
            mouse.x = @intFromFloat(event.button.x);
            mouse.y = @intFromFloat(event.button.y);

            const button: cef.cef_mouse_button_type_t = switch (event.button.button) {
                ui.SDL_BUTTON_LEFT => cef.MBT_LEFT,
                ui.SDL_BUTTON_MIDDLE => cef.MBT_MIDDLE,
                ui.SDL_BUTTON_RIGHT => cef.MBT_RIGHT,
                else => return,
            };

            if (event.type == ui.SDL_EVENT_MOUSE_BUTTON_DOWN) host.*.set_focus.?(host, 1);
            host.*.send_mouse_click_event.?(host, &mouse, button, @intFromBool(event.type == ui.SDL_EVENT_MOUSE_BUTTON_UP), event.button.clicks);
        },
        ui.SDL_EVENT_MOUSE_WHEEL => {
            mouse.x = @intFromFloat(event.wheel.mouse_x);
            mouse.y = @intFromFloat(event.wheel.mouse_y);

            const direction: f32 = if (event.wheel.direction == ui.SDL_MOUSEWHEEL_FLIPPED) -1 else 1;
            host.*.send_mouse_wheel_event.?(host, &mouse, @intFromFloat(event.wheel.x * 120 * direction), @intFromFloat(event.wheel.y * 120 * direction));
        },
        ui.SDL_EVENT_WINDOW_FOCUS_GAINED, ui.SDL_EVENT_WINDOW_FOCUS_LOST => host.*.set_focus.?(host, @intFromBool(event.type == ui.SDL_EVENT_WINDOW_FOCUS_GAINED)),
        ui.SDL_EVENT_KEY_DOWN, ui.SDL_EVENT_KEY_UP => {
            var key = std.mem.zeroes(cef.cef_key_event_t);
            key.type = if (event.type == ui.SDL_EVENT_KEY_DOWN) cef.KEYEVENT_RAWKEYDOWN else cef.KEYEVENT_KEYUP;
            key.modifiers = modifiers();
            key.windows_key_code = virtualKey(event.key.key);

            // X11 exposes XKB codes; Wayland exposes evdev codes (XKB adds 8).
            const driver = ui.SDL_GetCurrentVideoDriver();
            key.native_key_code = @as(c_int, event.key.raw) + @as(c_int, if (driver != null and std.mem.eql(u8, std.mem.span(driver), "wayland")) 8 else 0);
            host.*.send_key_event.?(host, &key);

            if (event.type == ui.SDL_EVENT_KEY_DOWN and (event.key.key == ui.SDLK_RETURN or event.key.key == ui.SDLK_BACKSPACE or event.key.key == ui.SDLK_TAB)) {
                key.type = cef.KEYEVENT_CHAR;
                key.character = @intCast(event.key.key);
                key.unmodified_character = key.character;
                host.*.send_key_event.?(host, &key);
            }
        },
        ui.SDL_EVENT_TEXT_EDITING => {
            var text = std.mem.zeroes(cef.cef_string_t);
            const utf8 = std.mem.span(event.edit.text);
            if (cef.cef_string_utf8_to_utf16(utf8.ptr, utf8.len, &text) == 0) return;
            defer cef.cef_string_utf16_clear(&text);

            // shortcut: composition selection defaults to its end; map SDL codepoint ranges and CEF caret bounds before advanced IME UI.
            const selection = cef.cef_range_t{ .from = @intCast(text.length), .to = @intCast(text.length) };
            host.*.ime_set_composition.?(host, &text, 0, null, null, &selection);
        },
        ui.SDL_EVENT_TEXT_INPUT => {
            host.*.ime_cancel_composition.?(host);

            const text = std.mem.span(event.text.text);
            const view = std.unicode.Utf8View.init(text) catch return;

            var iterator = view.iterator();
            while (iterator.nextCodepoint()) |cp| {
                var key = std.mem.zeroes(cef.cef_key_event_t);
                key.type = cef.KEYEVENT_CHAR;
                key.modifiers = modifiers();

                if (cp > 0xffff) {
                    key.character = @intCast(0xd800 + ((cp - 0x10000) >> 10));
                    host.*.send_key_event.?(host, &key);
                    key.character = @intCast(0xdc00 + ((cp - 0x10000) & 0x3ff));
                } else key.character = @intCast(cp);

                key.unmodified_character = key.character;
                host.*.send_key_event.?(host, &key);
            }
        },
        else => {},
    }
}

fn virtualKey(key: ui.SDL_Keycode) c_int {
    if (key >= 'a' and key <= 'z') return @intCast(key - 'a' + 'A');
    if (key >= '0' and key <= '9') return @intCast(key);

    return switch (key) {
        ui.SDLK_RETURN => 13,
        ui.SDLK_ESCAPE => 27,
        ui.SDLK_BACKSPACE => 8,
        ui.SDLK_TAB => 9,
        ui.SDLK_SPACE => 32,
        ui.SDLK_LEFT => 37,
        ui.SDLK_UP => 38,
        ui.SDLK_RIGHT => 39,
        ui.SDLK_DOWN => 40,
        ui.SDLK_HOME => 36,
        ui.SDLK_END => 35,
        ui.SDLK_PAGEUP => 33,
        ui.SDLK_PAGEDOWN => 34,
        ui.SDLK_DELETE => 46,
        ui.SDLK_INSERT => 45,
        ui.SDLK_LSHIFT, ui.SDLK_RSHIFT => 16,
        ui.SDLK_LCTRL, ui.SDLK_RCTRL => 17,
        ui.SDLK_LALT, ui.SDLK_RALT => 18,
        ui.SDLK_SEMICOLON => 186,
        ui.SDLK_EQUALS => 187,
        ui.SDLK_COMMA => 188,
        ui.SDLK_MINUS => 189,
        ui.SDLK_PERIOD => 190,
        ui.SDLK_SLASH => 191,
        ui.SDLK_GRAVE => 192,
        ui.SDLK_LEFTBRACKET => 219,
        ui.SDLK_BACKSLASH => 220,
        ui.SDLK_RIGHTBRACKET => 221,
        ui.SDLK_APOSTROPHE => 222,
        else => if (key >= ui.SDLK_F1 and key <= ui.SDLK_F12) @intCast(112 + key - ui.SDLK_F1) else 0,
    };
}

test "CEF virtual keys use Windows codes rather than SDL keycodes" {
    try std.testing.expectEqual(@as(c_int, 65), virtualKey(ui.SDLK_A));
    try std.testing.expectEqual(@as(c_int, 37), virtualKey(ui.SDLK_LEFT));
}
