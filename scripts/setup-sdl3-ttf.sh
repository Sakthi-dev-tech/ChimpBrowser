#!/usr/bin/env bash
set -euo pipefail

# Match the user-local dependency location in build.zig; no sudo required.
prefix="$HOME/.local/state/ChimpBrowser/sdl3-ttf"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pkg-config --exists sdl3 freetype2 harfbuzz

git clone --depth 1 --branch release-3.2.2 \
    https://github.com/libsdl-org/SDL_ttf.git "$work/SDL_ttf"
cmake -S "$work/SDL_ttf" -B "$work/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DSDLTTF_SAMPLES=OFF \
    -DSDLTTF_VENDORED=OFF
cmake --build "$work/build" --parallel 2
cmake --install "$work/build"

printf '\nSDL3_ttf installed to %s. Run zig build.\n' "$prefix"
