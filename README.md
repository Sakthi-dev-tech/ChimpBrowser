# ChimpBrowser
A browser for my Neovim brothers and sisters

## Source layout

- `src/core/commands.zig`: browser modes, keyboard commands, and scroll/click scripts.
- `src/core/navigation.zig`: address interpretation and navigation.
- `src/core/constants.zig`: shared application/client state, with frontend notification callbacks.
- `src/core/cef/`: CEF setup, lifecycle, rendering buffers, and normalized input forwarding.
- `src/linux/`: GTK/libadwaita application, widgets, drawing, focus, native event translation, and message-loop scheduling.
- `src/assets/`: shared images and browser scripts.

Keep GTK/GDK types out of `src/core/`. Frontends translate native events into core operations and update widgets through notification callbacks. The build and application startup are still Linux-specific.

Run `zig build test` for tests and `zig build` to build the application.
