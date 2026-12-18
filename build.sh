#!/bin/zsh
# Builds Agents.app, installs it in ~/Applications and starts it. It adds itself to login on first start.
set -euo pipefail
cd "${0:A:h}"

APP=build/Agents.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target arm64-apple-macos14 Sources/*.swift -o "$APP/Contents/MacOS/Agents"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Agents</string>
    <key>CFBundleIdentifier</key><string>dev.agents-bar</string>
    <key>CFBundleExecutable</key><string>Agents</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST

codesign --force --sign - "$APP"

pkill -x Agents || true
mkdir -p ~/Applications
rm -rf ~/Applications/Agents.app
cp -R "$APP" ~/Applications/
open ~/Applications/Agents.app
echo "Installed ~/Applications/Agents.app"
