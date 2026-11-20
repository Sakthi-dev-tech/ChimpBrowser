const adw = @import("adw");

fn activate(app: *adw.GtkApplication, _: adw.gpointer) callconv(.c) void {
    const layout = @embedFile("./screens/main.ui");
    const builder = adw.gtk_builder_new_from_string(layout, layout.len);
    defer adw.g_object_unref(builder);

    const window: *adw.GtkWindow = @ptrCast(
        adw.gtk_builder_get_object(builder, "main_window").?,
    );

    adw.gtk_window_set_application(window, app);
    adw.gtk_window_present(window);
}

/// Function to run the GTK Application
pub fn run() !void {
    adw.adw_init();

    const app = adw.gtk_application_new("org.adormantsakthi.chimpbrowser", adw.G_APPLICATION_DEFAULT_FLAGS);
    defer adw.g_object_unref(app);

    _ = adw.g_signal_connect_data(app, "activate", adw.G_CALLBACK(activate), null, null, 0);
    const status = adw.g_application_run(@ptrCast(app), 0, null);
    if (status != 0) return error.ApplicationFailed;
}
