//! Exposes a submit callback to the embedded pill and click completion to pages.

const is_pill = @import("pill.zig").is_pill;

const std = @import("std");
const cef = @import("cef");

const App = @import("../constants.zig").App;
const utils = @import("../utils.zig");
const RefCounted = @import("ref_count.zig").RefCounted;

const AppRef = RefCounted(App, "app", null);
const RendererRef = RefCounted(App, "render_process_handler", null);
const V8Ref = RefCounted(App, "v8_handler", null);

pub fn init(app: *App) void {
    app.app.get_render_process_handler = get_render_process_handler;

    app.render_process_handler.base = RendererRef.initBase();
    app.render_process_handler.on_context_created = on_context_created;

    app.v8_handler.base = V8Ref.initBase();
    app.v8_handler.execute = execute;
}

fn get_render_process_handler(
    self: [*c]cef.cef_app_t,
) callconv(.c) [*c]cef.cef_render_process_handler_t {
    const app = AppRef.getOwner(self);
    const handler = &app.render_process_handler;

    handler.base.add_ref.?(&handler.base);
    return handler;
}

fn on_context_created(
    self: [*c]cef.cef_render_process_handler_t,
    browser: [*c]cef.cef_browser_t,
    frame: [*c]cef.cef_frame_t,
    context: [*c]cef.cef_v8_context_t,
) callconv(.c) void {
    defer _ = browser.*.base.release.?(&browser.*.base);
    defer _ = frame.*.base.release.?(&frame.*.base);
    defer _ = context.*.base.release.?(&context.*.base);

    if (frame.*.is_main.?(frame) == 0) return;

    const app = RendererRef.getOwner(self);

    var name = utils.cef_string_from_utf8(if (is_pill(frame)) "chimpSubmit" else "chimpClickEnded") catch return;
    defer cef.cef_string_clear(&name);

    const global = context.*.get_global.?(context);
    if (global == null) return;
    defer _ = global.*.base.release.?(&global.*.base);

    app.v8_handler.base.add_ref.?(&app.v8_handler.base);
    const function = cef.cef_v8_value_create_function(
        &name,
        &app.v8_handler,
    );
    if (function == null) return;
    defer _ = function.*.base.release.?(&function.*.base);

    function.*.base.add_ref.?(&function.*.base);
    if (global.*.set_value_bykey.?(
        global,
        &name,
        function,
        cef.V8_PROPERTY_ATTRIBUTE_READONLY,
    ) == 0) {
        std.log.err("Could not install Chimp callback", .{});
    }
}

fn execute(
    _: [*c]cef.cef_v8_handler_t,
    _: [*c]const cef.cef_string_t,
    object: [*c]cef.cef_v8_value_t,
    arguments_count: usize,
    arguments: [*c]const [*c]cef.cef_v8_value_t,
    retval: [*c][*c]cef.cef_v8_value_t,
    _: [*c]cef.cef_string_t,
) callconv(.c) c_int {
    defer {
        if (object != null)
            _ = object.*.base.release.?(&object.*.base);

        for (0..arguments_count) |i| {
            const argument = arguments[i];
            if (argument != null)
                _ = argument.*.base.release.?(&argument.*.base);
        }
    }

    if (arguments_count > 1) return 0;

    const context = cef.cef_v8_context_get_current_context();
    if (context == null) return 0;
    defer _ = context.*.base.release.?(&context.*.base);

    const frame = context.*.get_frame.?(context);
    if (frame == null) return 0;
    defer _ = frame.*.base.release.?(&frame.*.base);

    if (frame.*.is_main.?(frame) == 0) return 0;

    const pill = is_pill(frame);
    if (!pill and arguments_count != 0) return 0;

    var name = utils.cef_string_from_utf8(if (pill) "chimp.submit" else "chimp.click_ended") catch return 0;
    defer cef.cef_string_clear(&name);

    const message = cef.cef_process_message_create(&name);
    if (message == null) return 0;
    defer _ = message.*.base.release.?(&message.*.base);

    if (arguments_count == 1) {
        const value = arguments[0] orelse return 0;
        if (value.*.is_string.?(value) == 0) return 0;

        const text = value.*.get_string_value.?(value);
        defer if (text != null) cef.cef_string_userfree_utf16_free(text);

        const args = message.*.get_argument_list.?(message) orelse return 0;
        defer _ = args.*.base.release.?(&args.*.base);
        const empty = std.mem.zeroes(cef.cef_string_t);
        if (args.*.set_string.?(args, 0, text orelse &empty) == 0) return 0;
    }

    message.*.base.add_ref.?(&message.*.base);
    frame.*.send_process_message.?(frame, cef.PID_BROWSER, message);

    retval.* = cef.cef_v8_value_create_undefined();
    return 1;
}
