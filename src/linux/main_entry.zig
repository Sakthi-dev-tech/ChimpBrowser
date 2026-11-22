const std = @import("std");
const Browser = @import("../core/cef/browser.zig");

const adw = @import("adw");
const cef = @import("cef");

const Client = @import("../core/constants.zig").Client;

fn draw_browser(
    _: ?*adw.GtkDrawingArea, // GtkDrawingArea to redraw
    cr: ?*adw.cairo_t, // Context to draw to
    _: c_int, // width
    _: c_int, // height
    data: adw.gpointer,
) callconv(.c) void {
    adw.cairo_set_source_rgb(cr, 0.12, 0.12, 0.12);
    adw.cairo_paint(cr);

    const client: *Client = @ptrCast(@alignCast(data.?));
    if (client.pixel_width <= 0 or client.pixel_height <= 0) return;
    if (client.pixels.len == 0) return;

    const surface = adw.cairo_image_surface_create(
        adw.CAIRO_FORMAT_ARGB32,
        client.pixel_width,
        client.pixel_height
        );
    defer adw.cairo_surface_destroy(surface);

    if (adw.cairo_surface_status(surface) != adw.CAIRO_STATUS_SUCCESS) {
        return;
    }

    adw.cairo_surface_flush(surface);

   const destination = adw.cairo_image_surface_get_data(surface);
   const stride: usize = @intCast(adw.cairo_image_surface_get_stride(surface));
   const row_bytes: usize = @as(usize, @intCast(client.pixel_width)) * 4;
   const height: usize = @intCast(client.pixel_height);

   for (0..height) |row| {
    const source_offset = row * row_bytes;
    const destination_offset = row * stride;

    @memcpy(
       destination[destination_offset..][0..row_bytes],
       client.pixels[source_offset..][0..row_bytes] 
    );
   }

   adw.cairo_surface_mark_dirty(surface);

   adw.cairo_save(cr);
   defer adw.cairo_restore(cr);

   adw.cairo_set_source_surface(cr, surface, 0, 0);
   adw.cairo_paint(cr);
}

fn request_redraw(context: ?*anyopaque) void {
   const widget: *adw.GtkWidget = @ptrCast(@alignCast(context.?));
   adw.gtk_widget_queue_draw(widget);
}

fn disconnect_browser_view(data: adw.gpointer) callconv(.c) void {
   const client: *Client = @ptrCast(@alignCast(data.?));

   client.request_redraw = null;
   client.redraw_context = null;

   client.browser_closed = null;
   client.browser_closed_context = null;

   _ = client.client.base.release.?(&client.client.base);
}

fn close_requested(
   _: *adw.GtkWindow,
   data: adw.gpointer,
) callconv(.c) adw.gboolean {
    const client: *Client = @ptrCast(@alignCast(data.?));

    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);

        host.*.close_browser.?(host, 0);
        return 1; // Keep GTK alive while CEF processes closing.
    }

    if (client.browser_creation_pending) {
        client.close_when_created = true;
        return 1; // Keep GTK and the CEF pump alive
    }

    return 0; // No browser: allow normal GTK closing.
}

fn destroy_window_idle(data: adw.gpointer) callconv(.c) adw.gboolean {
   const window: *adw.GtkWindow = @ptrCast(@alignCast(data.?));
   adw.gtk_window_destroy(window);
   return 0; // Run only once.
}

fn release_window(data: adw.gpointer) callconv(.c) void {
   adw.g_object_unref(data);
}


fn resize_browser(
    _: *adw.GtkDrawingArea,
    width: c_int,
    height: c_int,
    data: adw.gpointer
    ) callconv(.c) void {
    const client: *Client = @ptrCast(@alignCast(data.?));

    if (width <= 0 or height <= 0) return;
    if (client.view_width == width and client.view_height == height) return;

    client.view_height = height;
    client.view_width = width;

    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);

        host.*.was_resized.?(host);
    }
}

fn browser_closed(context: ?*anyopaque) void {
   // Keep the window alive until the queued callback finishes.
   _ = adw.g_object_ref(context);

    _ = adw.g_idle_add_full(
       adw.G_PRIORITY_DEFAULT_IDLE,
       destroy_window_idle,
       context,
       release_window,
   );
}

fn pump_cef(_: adw.gpointer) callconv(.c) adw.gboolean {
    cef.cef_do_message_loop_work();
    return 1;
}

fn activate(app: *adw.GtkApplication, data: adw.gpointer) callconv(.c) void {
    if (adw.gtk_application_get_active_window(app)) |window| {
        adw.gtk_window_present(window);
        return;
    }

    const layout = @embedFile("./screens/main.ui");
    const builder = adw.gtk_builder_new_from_string(layout, layout.len);
    defer adw.g_object_unref(builder);

    const client: *Client = @ptrCast(@alignCast(data.?));

    client.client.base.add_ref.?(&client.client.base);

    const window: *adw.GtkWindow = @ptrCast(
        adw.gtk_builder_get_object(builder, "main_window").?,
    );

    const browser_view: *adw.GtkDrawingArea = @ptrCast(adw.gtk_builder_get_object(builder, "browser_view").?);
    _ = adw.g_signal_connect_data(
        browser_view,
        "resize",
        adw.G_CALLBACK(resize_browser),
        client,
        null,
        0
        );

    adw.gtk_drawing_area_set_draw_func(
        browser_view,
        draw_browser,
        data,
        disconnect_browser_view
        );

    client.redraw_context = @ptrCast(browser_view);
    client.request_redraw = request_redraw;

    client.browser_closed_context = @ptrCast(window);
    client.browser_closed = browser_closed;

    _ = adw.g_signal_connect_data(
        window,
        "close-request",
        adw.G_CALLBACK(close_requested),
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

    const pump_id = adw.g_timeout_add(10, pump_cef, null);
    defer _ = adw.g_source_remove(pump_id);

    const status = adw.g_application_run(@ptrCast(app), 0, null);
    if (status != 0) return error.ApplicationFailed;
}
