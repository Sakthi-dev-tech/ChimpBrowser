const adw = @import("adw");

fn activate(app: *adw.GtkApplication, _: adw.gpointer) callconv(.c) void {
    const window = adw.gtk_application_window_new(app);
    const label = adw.gtk_label_new("Hello World");

    adw.gtk_window_set_title(@ptrCast(window), "Chimp Browser");
    adw.gtk_window_set_default_size(@ptrCast(window), 200, 200);
    adw.gtk_window_set_child(@ptrCast(window), label);
    adw.gtk_window_present(@ptrCast(window));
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
