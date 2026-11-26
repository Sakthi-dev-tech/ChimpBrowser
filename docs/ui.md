# UI rendering

The UI stays in Zig:

- `src/linux/screens/pill.zig`: Clay layout and pill design values.
- `src/linux/screens/ui.zig`: SDL geometry and SDL3_ttf renderer text objects.
- `src/linux/main_entry.zig`: window, event routing, and CEF coordination.
- `src/linux/callback_funcs`: browser input translation and lifecycle callbacks.

C bindings are translated into separate Zig modules:

- `bindings/clay.h` → `@import("clay")`
- `bindings/sdl.h` → `@import("sdl")` (SDL3 and SDL3_ttf share SDL types)
- `bindings/fontconfig.h` → `@import("fontconfig")`
- `bindings/cef.h` → `@import("cef")`

Clay's upstream implementation is compiled by `vendor/clay/clay.c` as part of
its binding module.

## Dependencies

Install SDL3 (3.4+), SDL3_ttf (3.2+), and Fontconfig development packages.
`pkg-config --modversion sdl3 sdl3-ttf fontconfig` should find all three.
Fontconfig only locates installed sans-serif/monospace fonts; it does not draw.
Pango and Cairo are no longer UI dependencies.

With the CEF installation expected by `build.zig`:

```sh
zig build run
zig build test
```

If SDL3_ttf is not packaged on your system, install a user-local copy:

```sh
bash scripts/setup-sdl3-ttf.sh
zig build
```

The script needs Git, CMake, a C compiler, pkg-config, and SDL3/FreeType/HarfBuzz
development packages. It installs SDL3_ttf 3.2.2 under
`~/.local/state/ChimpBrowser/sdl3-ttf` without sudo. The build detects this
location and embeds its runtime library path, so no environment overrides are
needed. If present, this local copy takes precedence over the system SDL3_ttf.

For another custom SDL3_ttf installation, add its `lib/pkgconfig` directory to
`PKG_CONFIG_PATH` and its `lib` directory to `LD_LIBRARY_PATH`.

## Non-CEF application bundle

```sh
zig build bundle
./zig-out/bundle/ChimpBrowser
```

`zig build` also produces this bundle. Use `ChimpBrowser`, the launcher, rather
than invoking `ChimpBrowser.bin` directly: it makes transitive libraries resolve
from the bundled `lib/` directory and passes that environment to CEF subprocesses.
The launcher works from any working directory.

The bundle contains SDL3, SDL3_ttf, Fontconfig, their linked non-glibc dependencies,
the three matched pill fonts, available license notices, and a library manifest.
It does not contain CEF. The normal `zig-out/bin` development installation keeps
its existing CEF setup; it is separate from `zig-out/bundle`.

For a local test with your separately downloaded CEF distribution, provide its
runtime files beside the executable using symlinks (set `CEF_ROOT` to its absolute
path first):

```sh
ln -s "$CEF_ROOT"/Release/* "$CEF_ROOT"/Resources/* zig-out/bundle/
./zig-out/bundle/ChimpBrowser
```

Do not include those CEF links when distributing the non-CEF package; recipients
must supply the matching CEF runtime separately. CEF's own host dependencies are
outside the UI bundle's scope.

This is a native Linux runtime bundle, not a universal static executable. It
still uses host glibc/the ELF loader, display/audio services, graphics drivers,
and dynamically loaded platform integration libraries. Build on the oldest
supported Linux distribution for release compatibility. Development headers,
pkg-config, `ldd`, and `fc-match` are required on the build machine, not the
recipient's machine. Packaging uses native Zig build/install steps in
`build/bundle.zig`; Python is not required for building or bundling. The separate
CEF download helper still uses Python. No automatic source fetching is added to
`zig build`.

The Zig packaging steps copy available distro copyright/license notices and
package metadata. Review source-availability obligations (notably LGPL
libraries) before public redistribution.

## Rendering behavior

SDL draws the pill's rounded shapes, outlines, and approximate shadow as triangle
meshes. SDL3_ttf's renderer text engine caches glyphs in textures; application
text objects persist across frames and URL ellipsis updates only on resize.
There is no window-sized CPU UI surface or per-frame UI texture upload.
SDL's selected renderer determines acceleration; a software renderer is still
supported for tests. Font shaping and glyph rasterization still involve CPU work.

The CEF view remains a separate CPU pixel buffer uploaded to an SDL texture.
This change does not implement CEF accelerated off-screen rendering.

The pill retains its placeholder mode, URL, and tab count. Lua, editable command
input, advanced IME positioning, accessibility, and high-DPI integration are not
added by this renderer change. The shadow approximates the old CSS blur; visual
parity should be checked on the target display.
