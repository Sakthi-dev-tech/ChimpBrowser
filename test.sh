# !/bin/bash
bash scripts/cef/fetch.sh
zig build -Dcef-root="$HOME/.local/state/ChimpBrowser/cef/cef_binary_156.0.30+g6028375+chromium-156.0.8078.96_linux64_minimal" test --summary all
