//! Creates the reference-counted CEF app, wires renderer handlers, and runs subprocesses.

const std = @import("std");
const cef = @import("cef");
const builtin = @import("builtin");

const utils = @import("../utils.zig");

pub const mock_keychain = builtin.os.tag == .macos and builtin.mode == .debug;

const renderer = @import("renderer.zig");

const App = @import("../constants.zig").App;
const RefCounted = @import("ref_count.zig").RefCounted;

const AppRef = RefCounted(App, "app", null);

/// Returns a pointer to an initialised App struct
///
/// *Freeing this will be the caller's responsibility*
pub fn create_app(allocator: std.mem.Allocator) !*App {
    const app = try allocator.create(App);

    app.* = .{
        .app = std.mem.zeroes(cef.cef_app_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = allocator,
    };

    app.app.base = AppRef.initBase();
    app.app.get_browser_process_handler = browser_handler;
    app.app.on_register_custom_schemes = @import("resources.zig").register;

    app.browser_process_handler.base = BrowserRef.initBase();
    app.browser_process_handler.on_context_initialized = context_initialized;

    if (mock_keychain) app.app.on_before_command_line_processing = configure_debug_keychain;
    renderer.init(app);

    return app;
}

const BrowserRef = RefCounted(App, "browser_process_handler", null);

fn browser_handler(self: [*c]cef.cef_app_t) callconv(.c) [*c]cef.cef_browser_process_handler_t {
    const handler = &AppRef.getOwner(self).browser_process_handler;
    handler.base.add_ref.?(&handler.base);
    return handler;
}

fn context_initialized(self: [*c]cef.cef_browser_process_handler_t) callconv(.c) void {
    const client = BrowserRef.getOwner(self).ui.?;

    @import("views.zig").open(client) catch |err| {
        client.startup_error = err;
        cef.cef_quit_message_loop();
    };
}

fn configure_debug_keychain(
    _: [*c]cef.cef_app_t,
    _: [*c]const cef.cef_string_t,
    command: [*c]cef.cef_command_line_t,
) callconv(.c) void {
    defer _ = command.*.base.release.?(&command.*.base);

    var name = utils.cef_string_from_utf8("use-mock-keychain") catch return;
    defer cef.cef_string_clear(&name);

    command.*.append_switch.?(command, &name);
}

pub fn execute_process(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) ?u8 {
    // CEF consumes a reference passed across the C API boundary.
    app.base.add_ref.?(&app.base);
    const exit_code = cef.cef_execute_process(args, app, null);

    return if (exit_code >= 0) @intCast(exit_code) else null;
}
