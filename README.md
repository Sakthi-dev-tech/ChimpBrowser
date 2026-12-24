# ChimpBrowser
A browser for my Neovim brothers and sisters

## Source layout

- `src/core/commands.zig`: browser modes, keyboard commands, and scroll/click scripts.
- `src/core/navigation.zig`: address interpretation and navigation.
- `src/core/constants.zig`: shared application/client state, with frontend notification callbacks.
- `src/core/cef/`: CEF setup, lifecycle, rendering buffers, and normalized input forwarding.
- `src/linux/`: GTK/libadwaita application, widgets, drawing, focus, native event translation, and message-loop scheduling.
- `src/assets/`: shared images and browser scripts.

Keep GTK/GDK types out of `src/core/`. Frontends translate native events into core operations and update widgets through notification callbacks. Linux and macOS share the GTK frontend. `src/macos/` provides the Cocoa event bridge for CEF.

Run `zig build` to build the application.

## macOS development

With Zig 0.17 and Xcode Command Line Tools installed, run from the repository root:

```sh
brew install pkgconf gtk4 libadwaita
bash scripts/cef/fetch-macos.sh  # once per CEF version
zig build run
```

The development bundle is installed at `zig-out/bin/ChimpBrowser.app`. Launch from the repository root because GTK loads the UI and CSS from `src/linux/screens/`. To smoke-test rendering, enter `https://example.org` and check that the page replaces the initial Zig documentation.
