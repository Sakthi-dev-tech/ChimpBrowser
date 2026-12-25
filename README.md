# ChimpBrowser

A keyboard-driven browser built with Zig and CEF Views.

## Build and run

Use Zig 0.17 and Python 3. Fetch the pinned CEF distribution once per version:

```sh
bash scripts/cef/fetch.sh          # Linux x86-64
# bash scripts/cef/fetch.sh --macos  # macOS, with Xcode Command Line Tools
zig build
zig build run
```

The Linux executable is `zig-out/bin/ChimpBrowser`; keep the installed CEF libraries and resources beside it. On macOS the bundle is `zig-out/bin/ChimpBrowser.app`. No GTK or libadwaita development packages are required.

## Controls

- **Ctrl+L** or **Cmd+L**: select the address. Enter an HTTP(S) URL or search query and press **Enter**. **Esc** cancels editing.
- **i**: insert mode for typing into the page. **Esc** returns to normal mode.
- **s**, then **1–9**: select a scroll area. **h/j/k/l** scroll left/down/up/right.
- **c**: show click hints. Type a hint to follow it or press **Esc** to cancel.

## Edit the address pill

Open `src/ui/index.html` directly in a browser. Edit `src/ui/style.css` and refresh to preview the colours, typography and focus transition. Click the address or run `updatePill('https://example.org/', 'insert', true)` in DevTools to preview a state. The last argument selects the address; modes are `normal`, `insert`, `scroll`, and `click`.

`src/ui/main.js` handles interactions. `zig build run` embeds the files and opens `chimp://ui/index.html` in the pill BrowserView. Chromium resolves ordinary relative links like `style.css` and `main.js`. Only the pill serves these resources; there is no web server or filesystem fallback.

To add a UI file, put it in `src/ui/`, register its relative path and MIME type in the `assets` list in `src/core/cef/resources.zig`, and reference it from the UI. The content security policy in `index.html` permits same-origin styles and scripts only. Run `zig build test` to check the resource allowlist.

The overlay is 500 × 40, positioned 35 pixels above the bottom. Change its bounds in `src/core/cef/views.zig` if you change the CSS dimensions. The pill BrowserView uses a transparent Chromium background so the page shows through the rounded corners. Effects outside the overlay bounds are clipped.

[GTK reference](docs/screenshots/pill-gtk.png) · [HTML recreation](docs/screenshots/pill-html.png)

## Source layout

- `src/core/cef/views.zig`: native window, browser view, and overlay placement.
- `src/core/cef/pill.zig`: pill BrowserView, navigation restrictions, and address/mode updates.
- `src/core/cef/resources.zig`: `chimp` scheme registration and embedded UI responses.
- `src/core/cef/`: CEF startup, client callbacks, renderer bridge, and reference counting.
- `src/core/commands.zig` and `src/core/navigation.zig`: keyboard modes and navigation.
- `src/assets/`: browser scripts and images.
- `src/macos/`: Cocoa event bridge for CEF.
