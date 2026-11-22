const adw = @import("adw");
const Client = @import("../core/constants.zig").Client;

fn draw_browser(
    _: ?*adw.GtkDrawingArea, // GtkDrawingArea to redraw
    cr: ?*adw.cairo_t, // Context to draw to
    _: c_int, // width
    _: c_int, // height
    _: adw.gpointer,
) callconv(.c) void {
    adw.cairo_set_source_rgb(cr, 0.12, 0.12, 0.12);
    adw.cairo_paint(cr);
}

fn activate(app: *adw.GtkApplication, data: adw.gpointer) callconv(.c) void {
    const layout = @embedFile("./screens/main.ui");
    const builder = adw.gtk_builder_new_from_string(layout, layout.len);
    defer adw.g_object_unref(builder);

    const window: *adw.GtkWindow = @ptrCast(
        adw.gtk_builder_get_object(builder, "main_window").?,
    );

    const browser_view: *adw.GtkDrawingArea = @ptrCast(adw.gtk_builder_get_object(builder, "browser_view").?);
    adw.gtk_drawing_area_set_draw_func(browser_view, draw_browser, data, null);

    adw.gtk_window_set_application(window, app);
    adw.gtk_window_present(window);
}

/// Function to run the GTK Application
pub fn run(client: *Client) !void {
    adw.adw_init();

    const app = adw.gtk_application_new("org.adormantsakthi.chimpbrowser", adw.G_APPLICATION_DEFAULT_FLAGS);
    defer adw.g_object_unref(app);

    // Run the activate function when the GTK application starts up
    _ = adw.g_signal_connect_data(app, "activate", adw.G_CALLBACK(activate), client, null, 0);
    const status = adw.g_application_run(@ptrCast(app), 0, null);
    if (status != 0) return error.ApplicationFailed;
}
