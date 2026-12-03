//! Functions that calls required callback functions on trigger of an event from the GTK application

const std = @import("std");
const Browser = @import("../core/cef/browser.zig");

const adw = @import("adw");
const cef = @import("cef");

const RenderCallbacks = @import("callback_funcs/render_callbacks.zig");
const InputCallbacks = @import("callback_funcs/input_callbacks.zig");
const PillCallbacks = @import("callback_funcs/pill_callbacks.zig");

const Client = @import("../core/constants.zig").Client;

fn activate(app: *adw.GtkApplication, data: adw.gpointer) callconv(.c) void {
    if (adw.gtk_application_get_active_window(app)) |window| {
        adw.gtk_window_present(window);
        return;
    }

    const builder = adw.gtk_builder_new_from_file("src/linux/screens/main.xml");
    defer adw.g_object_unref(builder);

    const css = adw.gtk_css_provider_new();
    defer adw.g_object_unref(css);

    adw.gtk_css_provider_load_from_path(
        css,
        "src/linux/screens/styles/main.css"
        );

    adw.gtk_style_context_add_provider_for_display(
        adw.gdk_display_get_default().?,
        @ptrCast(css),
        adw.GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
        );

    const client: *Client = @ptrCast(@alignCast(data.?));

    client.client.base.add_ref.?(&client.client.base);

    const window: *adw.GtkWindow = @ptrCast(
        adw.gtk_builder_get_object(builder, "main_window").?,
    );

    const browser_view: *adw.GtkDrawingArea = @ptrCast(adw.gtk_builder_get_object(builder, "browser_view").?);
    
    // ========================================
    // Browser Callback Functions 
    // ========================================
    
    _ = adw.g_signal_connect_data(
        browser_view,
        "resize",
        adw.G_CALLBACK(RenderCallbacks.resize_browser),
        client,
        null,
        0
        );

    adw.gtk_drawing_area_set_draw_func(
        browser_view,
        RenderCallbacks.draw_browser,
        data,
        RenderCallbacks.disconnect_browser_view
        );

    client.redraw_context = @ptrCast(browser_view);
    client.request_redraw = RenderCallbacks.request_redraw;

    client.browser_closed_context = @ptrCast(window);
    client.browser_closed = RenderCallbacks.browser_closed;

    _ = adw.g_signal_connect_data(
        window,
        "close-request",
        adw.G_CALLBACK(RenderCallbacks.close_requested),
        client,
        null,
        0
    );

    adw.gtk_window_set_application(window, app);
    adw.gtk_window_present(window);

    client.browser_creation_pending = true;
    client.close_when_created = false;

    Browser.create_browser(&client.client) catch |err| {
        client.browser_creation_pending = false;
        std.debug.print("Browser creation failed: {s}\n", .{@errorName(err)});
        adw.gtk_window_destroy(window);
        return;
    };

    // ========================================
    // Input Callback Functions 
    // ========================================

    const click = adw.gtk_gesture_click_new();

    // Zero means listen to every mouse button
    adw.gtk_gesture_single_set_button(@ptrCast(click), 0);

    _ = adw.g_signal_connect_data(
        click,
        "pressed",
        adw.G_CALLBACK(InputCallbacks.mouse_pressed),
        client,
        null,
        0
        );


    _ = adw.g_signal_connect_data(
        click,
        "released",
        adw.G_CALLBACK(InputCallbacks.mouse_released),
        client,
        null,
        0
        );

    // Widget takes ownership of the controller
    adw.gtk_widget_add_controller(
        @ptrCast(browser_view),
        @ptrCast(click),
        );

    const mouse_motion = adw.gtk_event_controller_motion_new();

    _ = adw.g_signal_connect_data(
        mouse_motion,
        "enter",
        adw.G_CALLBACK(InputCallbacks.mouse_moved),
        client,
        null,
        0
        );

    _ = adw.g_signal_connect_data(
        mouse_motion,
        "motion",
        adw.G_CALLBACK(InputCallbacks.mouse_moved),
        client,
        null,
        0
        );

    adw.gtk_widget_add_controller(
        @ptrCast(browser_view),
        mouse_motion
        );

    const scroll_vert = adw.gtk_event_controller_scroll_new(
        adw.GTK_EVENT_CONTROLLER_SCROLL_VERTICAL
        );

    _ = adw.g_signal_connect_data(
        scroll_vert,
        "scroll",
        adw.G_CALLBACK(InputCallbacks.mouse_scrolled_vert),
        client,
        null,
        0
        );

    adw.gtk_widget_add_controller(
        @ptrCast(browser_view),
        scroll_vert
        );

    // ========================================
    // Pill Callback Funtions 
    // ========================================
    const url_entry = adw.gtk_builder_get_object(builder, "url-text").?;
    _ = adw.g_signal_connect_data(
        url_entry,
        "activate", // This is when "ENTER" is pressed when editing the URL
        adw.G_CALLBACK(PillCallbacks.url_entry_activated),
        client,
        null,
        0
        );

    // ========================================
    // Key Pressed Functions 
    // ========================================
    const keys = adw.gtk_event_controller_key_new();
    client.input_context = .{
        .url_entry = @ptrCast(url_entry),
        .mode_label = @ptrCast(adw.gtk_builder_get_object(builder, "mode-label").?)
    };

    adw.gtk_event_controller_set_propagation_phase(
        keys,
        adw.GTK_PHASE_CAPTURE
        );

    _ = adw.g_signal_connect_data(
        keys,
        "key-pressed",
        adw.G_CALLBACK(InputCallbacks.handle_general_keyboard_events),
        client,
        null,
        0
        );

    adw.gtk_widget_add_controller(@ptrCast(window), keys);
}

/// Function to run the GTK Application
pub fn run(client: *Client) !void {
    adw.adw_init();

    const app = adw.gtk_application_new("org.adormantsakthi.chimpbrowser", adw.G_APPLICATION_DEFAULT_FLAGS);
    defer adw.g_object_unref(app);

    // Run the activate function when the GTK application starts up
    _ = adw.g_signal_connect_data(
        app,
        "activate",
        adw.G_CALLBACK(activate),
        client,
        null,
        0
        );

    const pump_id = adw.g_timeout_add(10, RenderCallbacks.pump_cef, null);
    defer _ = adw.g_source_remove(pump_id);

    const status = adw.g_application_run(@ptrCast(app), 0, null);
    if (status != 0) return error.ApplicationFailed;
}
