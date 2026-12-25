#!/bin/bash
set -euo pipefail

exe=$1
release=$2
contents=$3/Contents
frameworks=$contents/Frameworks

mkdir -p "$frameworks"
rsync -a "$release/Chromium Embedded Framework.framework" "$frameworks/"

# CEF locates its subprocesses by bundle and executable name.
install_app() {
    local dir=$1 name=$2 suffix=$3 helper=$4

    mkdir -p "$dir/MacOS"
    cp -p "$exe" "$dir/MacOS/$name"

    cat > "$dir/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleIdentifier</key><string>org.adormantsakthi.chimpbrowser$suffix</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><$helper/>
</dict></plist>
EOF

    plutil -lint -s "$dir/Info.plist"
    test -x "$dir/MacOS/$name"
}

install_app "$contents" ChimpBrowser '' false
for kind in '' GPU Renderer Plugin; do
    name="ChimpBrowser Helper${kind:+ ($kind)}"
    install_app "$frameworks/$name.app/Contents" "$name" ".helper${kind:+.$kind}" true
done
