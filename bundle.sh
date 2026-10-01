#!/bin/sh
set -eu
cd "$(dirname "$0")"

APP=ResourceBar.app

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ResourceBar "$APP/Contents/MacOS/ResourceBar"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ResourceBar</string>
    <key>CFBundleIdentifier</key><string>local.ResourceBar</string>
    <key>CFBundleName</key><string>Resource Bar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"

# `open` would just reactivate a running copy instead of launching the new build.
pkill -x ResourceBar && echo "Quit the running Resource Bar." || true
echo "Built $APP. Run: open $APP"
