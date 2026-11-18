const gtk = @import("gtk");

fn activate(app: *gtk.GtkApplication, _: gtk.gpointer) callconv(.c) void {
    const window: *gtk.GtkWindow = @ptrCast(gtk.gtk_application_window_new(app));

    gtk.gtk_window_set_title(window, "Chimp Browser");
    gtk.gtk_window_set_default_size(window, 200, 200);
    gtk.gtk_window_present(window);
}

/// Function to run the GTK Application
pub fn run() !void {
    const app = gtk.gtk_application_new("org.adormantsakthi.chimpbrowser", gtk.G_APPLICATION_DEFAULT_FLAGS);
    defer gtk.g_object_unref(app);

    _ = gtk.g_signal_connect_data(app, "activate", gtk.G_CALLBACK(activate), null, null, 0);
    const status = gtk.g_application_run(@ptrCast(app), 0, null);
    if (status != 0) return error.ApplicationFailed;
}
