//! All callback functions for rendering events

const Browser = @import("../../core/cef/browser.zig");
const Client = @import("../../core/constants.zig").Client;

const assert = @import("std").debug.assert;
const adw = @import("adw");
const cef = @import("cef");

pub fn draw_browser(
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

   assert(destination != null);
   assert(stride >= row_bytes);
   assert(client.pixels.len == row_bytes * height);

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

pub fn request_redraw(context: ?*anyopaque) void {
   const widget: *adw.GtkWidget = @ptrCast(@alignCast(context.?));
   adw.gtk_widget_queue_draw(widget);
}

pub fn disconnect_browser_view(data: adw.gpointer) callconv(.c) void {
   const client: *Client = @ptrCast(@alignCast(data.?));

   client.request_redraw = null;
   client.redraw_context = null;

   client.browser_closed = null;
   client.browser_closed_context = null;

   _ = client.client.base.release.?(&client.client.base);
}

pub fn close_requested(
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


pub fn resize_browser(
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

pub fn browser_closed(context: ?*anyopaque) void {
   // Keep the window alive until the queued callback finishes.
   _ = adw.g_object_ref(context);

    _ = adw.g_idle_add_full(
       adw.G_PRIORITY_DEFAULT_IDLE,
       destroy_window_idle,
       context,
       release_window,
   );
}

pub fn pump_cef(_: adw.gpointer) callconv(.c) adw.gboolean {
    cef.cef_do_message_loop_work();
    return 1;
}

