# Displaying CEF in your GTK4 application

## Current status

ChimpBrowser uses Zig, CEF's C API, GTK4 and libadwaita. It does **not yet embed a working browser in GTK**. This document is an implementation guide, not instructions for an already working widget.

The latest commit removes an empty `child` property from `main.ui`; that is harmless, but does not connect the browser to the window.

Current blockers:

- `src/main.zig` calls `cef_run_message_loop()` before `linux.run()`. GTK cannot start until CEF's blocking loop exits.
- `src/core/cef_browser.zig` enables windowless rendering, but `cef_client.zig` does not supply `get_render_handler`. CEF has nowhere to deliver frames.
- `cef_app.zig` does not initialize the required reference-count callbacks on `cef_app_t.base`.
- `main.ui` contains only a window, with no drawing widget.

## Recommended approach: off-screen rendering

Keep the existing CEF engine and windowless mode. Render CEF's pixels into a GTK4 `GtkDrawingArea`. This avoids trying to reparent a native Chromium window, which is not a portable GTK4/Wayland embedding strategy.

```text
GTK main loop -> cef_do_message_loop_work()
CEF on_paint -> copy BGRA pixels -> gtk_widget_queue_draw()
GtkDrawingArea draw callback -> paint saved pixels with Cairo
GTK input controllers -> cef_browser_host_t input methods
```

### 1. Give GTK ownership of the main loop

Keep `cef_execute_process()` before GTK initialization so Chromium child processes exit through the subprocess path. Initialize CEF on the main thread, then run the GTK application on that same thread. Do not also call `cef_run_message_loop()`.

For the first implementation, add a GLib timeout (for example, every 10 ms) that calls `cef_do_message_loop_work()` and returns `G_SOURCE_CONTINUE`. Leave CEF's multithreaded message loop disabled. Keep the source ID and remove it before `cef_shutdown()`.

A periodic timer is a simple starting point, not an optimal idle-power strategy. A later implementation can use `external_message_pump` and the browser-process handler's `on_schedule_message_pump_work` to schedule GLib work when CEF requests it. Do not enable that setting without implementing its callback.

Create the browser once CEF's context is initialized and the drawing widget has a usable allocation; coordinate these two readiness conditions. A browser-process handler's `on_context_initialized` is the explicit CEF readiness notification.

### 2. Add the GTK drawing widget

In `src/linux/screens/main.ui`, place this inside `main_window`:

```xml
<property name="child">
  <object class="GtkDrawingArea" id="browser_view">
    <property name="hexpand">true</property>
    <property name="vexpand">true</property>
    <property name="focusable">true</property>
  </object>
</property>
```

In `src/linux/main_entry.zig`, retrieve `browser_view` from the builder and call `gtk_drawing_area_set_draw_func()`. Pass your browser state as callback data and keep it alive until the callbacks are disconnected. Pass that state into `linux.run()` rather than creating an unrelated second browser there.

### 3. Implement the CEF render handler

Reuse the fields already in `_my_client_t` in `src/core/constants.zig`:

- Initialize `render_handler.base.size` and all reference-count callbacks. The client and embedded handler can share ownership, but each callback must recover the correct containing object; do not use the client's base-pointer conversion unchanged for the handler.
- Set `client.get_render_handler`; return the handler with the reference required by the CEF API.
- Implement `get_view_rect` with the drawing area's logical dimensions, clamped to at least 1 × 1.
- Implement `on_paint`. For `PET_VIEW`, copy `width * height * 4` bytes into owned storage, updating `pixel_width` and `pixel_height`. Validate dimensions and allocation arithmetic; handle allocation failures without unwinding through C.
- CEF owns the callback buffer. Never retain its pointer after `on_paint` returns.
- Queue a GTK redraw after copying. In the single-threaded design above, both UI callbacks run on the main thread. If you change threading, marshal GTK calls to its main context and synchronize pixel access.

Use a Cairo image surface over the saved pixels. On the project's little-endian Linux64 target, premultiplied BGRA bytes match Cairo `CAIRO_FORMAT_ARGB32` memory layout. Respect Cairo's stride requirements and keep the backing storage alive while its surface exists. Recreate or destroy the surface before reallocating that storage.

For HiDPI, distinguish logical GTK dimensions from pixel-buffer dimensions. Report the device scale through the render handler's screen information; scale the Cairo drawing accordingly. Notify CEF with `was_resized()` after allocation changes and `notify_screen_info_changed()` when display scale changes.

CEF also sends `PET_POPUP` frames for popup widgets such as select menus. Handle `on_popup_show`, `on_popup_size`, and popup compositing for a usable browser; treating popup frames as the main view will corrupt the display.

### 4. Retain the browser and forward input

Implement a life-span handler and store a retained browser reference in `on_after_created`. Browser creation is asynchronous: a successful `cef_browser_host_create_browser()` only means the request was accepted.

Use GTK4 event controllers to forward:

| GTK event | CEF host operation |
| --- | --- |
| Motion and pointer leave | `send_mouse_move_event` |
| Button press/release | `send_mouse_click_event` |
| Scrolling | `send_mouse_wheel_event` |
| Focus changes | `set_focus` |
| Keyboard input | `send_key_event` |

Convert coordinates to CEF view coordinates and map modifiers, key codes, click counts and scroll units explicitly. Grab GTK focus on click. Text input/IME requires GTK input-method integration and CEF's IME operations; forwarding raw key presses alone does not support all languages. Accessibility also needs explicit integration; a drawing area exposes pixels, not the page's accessible controls.

### 5. Close asynchronously, then shut down

Intercept window close and request `browser.get_host().close_browser(0)`. Keep GTK and the CEF pump running while Chromium processes the request, including pages that cancel closing. Complete cleanup in the life-span handler's `on_before_close` after all browsers close.

Only then release stored browser references, remove the pump source, allow the GTK application to exit, and call `cef_shutdown()` on the initialization thread. Keep the app/client/handler state alive while CEF can still call it. Supply real reference counting for the app; the comment in `main.zig` about ownership is not a replacement for the C API's callbacks.

## Build and runtime checks

The existing scripts pin a CEF distribution and download it from the official build index:

```sh
bash build.sh
bash run.sh
```

These commands build/run the **current scaffold**, not the integration described above. They require a Zig version compatible with `build.zig.zon`, GTK4/libadwaita development packages, pkg-config, Python 3, tar, and CEF's Linux runtime dependencies.

`build.zig` adds `$ORIGIN` as a runtime library path but installs only the executable. A distributable application must also stage the CEF runtime: `libcef.so`, its companion libraries, resource packs, ICU data, locales, and any files required by the pinned distribution's README. Alternatively configure explicit library/resource/locales paths for development. Follow the distribution's sandbox setup rather than guessing permissions.

The fetch script supports `CHIMP_CEF_CACHE`, but `build.sh` and `run.sh` still hard-code the default directory. With a custom cache, pass the extracted path directly:

```sh
zig build -Dcef-root=/absolute/path/to/extracted-cef
zig build -Dcef-root=/absolute/path/to/extracted-cef test
```

Before shipping, replace `/home/sakthi/.cache/ChimpBrowser` with a per-user absolute cache directory and free the allocated CEF settings strings after initialization. `settings.no_sandbox = 1` disables Chromium sandboxing: do not treat this scaffold as safe for untrusted browsing.

## Acceptance checks after implementation

- GTK appears without waiting for a Chromium window to close.
- A local HTML fixture paints, resizes, scrolls and accepts clicks and typing.
- Select menus render correctly; HiDPI does not blur or offset input.
- Closing with an active page completes without hanging or callbacks into freed state.
- A page that cancels closing leaves the browser functional.
- Test pixel-buffer ownership with a changed/freed source buffer, plus resize and allocation-failure cases.
- Test the supported X11 and Wayland environments explicitly.

## References

Use the headers in your **pinned CEF distribution** as the authority for exact Zig-translated signatures and ownership rules:

- `include/capi/cef_render_handler_capi.h`
- `include/capi/cef_life_span_handler_capi.h`
- `include/capi/cef_browser_process_handler_capi.h`
- `include/capi/cef_app_capi.h`
- [CEF general usage and off-screen rendering](https://github.com/chromiumembedded/cef/wiki/GeneralUsage#off-screen-rendering)
- [GTK4 DrawingArea](https://docs.gtk.org/gtk4/class.DrawingArea.html)
- [GTK4 event controllers](https://docs.gtk.org/gtk4/class.EventController.html)
- [GLib timeout_add](https://docs.gtk.org/glib/func.timeout_add.html)

If you only need a web widget and do not require Chromium/CEF, WebKitGTK's GTK4 `WebKitWebView` is an alternative that handles much of this integration. It replaces the engine; it does not embed the existing CEF browser.
