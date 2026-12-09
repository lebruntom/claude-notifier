#!/bin/bash
# Build Claude Notifier.app (universal, macOS 14+).
# Usage: ./build.sh            → installs into ~/Applications
#        OUT=dist ./build.sh   → builds into ./dist (used by release.sh)
set -euo pipefail; cd "$(dirname "$0")"
VERSION=$(cat VERSION)
OUT="${OUT:-$HOME/Applications}"
APP="$OUT/Claude Notifier.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ ! -f AppIcon.icns ] || [ icon.swift -nt AppIcon.icns ]; then
  T=$(mktemp -d); swiftc icon.swift -o "$T/icon" && "$T/icon" AppIcon.png
  rm -rf AppIcon.iconset && mkdir AppIcon.iconset
  for s in 16 32 128 256 512; do
    sips -z $s $s AppIcon.png --out AppIcon.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) AppIcon.png --out AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns AppIcon.iconset -o AppIcon.icns && rm -rf AppIcon.iconset "$T"
fi
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp hook.sh "$APP/Contents/Resources/hook.sh"

T=$(mktemp -d)
swiftc -O main.swift -target arm64-apple-macos14  -o "$T/arm64"
swiftc -O main.swift -target x86_64-apple-macos14 -o "$T/x86_64"
lipo -create "$T/arm64" "$T/x86_64" -output "$APP/Contents/MacOS/ClaudeNotifier"; rm -rf "$T"

cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ClaudeNotifier</string>
<key>CFBundleIdentifier</key><string>local.claude.notifier</string>
<key>CFBundleName</key><string>Claude Notifier</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P

# Stable signature keeps the Accessibility permission across updates.
ID=$(security find-identity -p codesigning 2>/dev/null | awk '/Claude Notifier Local Signing/ {print $2; exit}')
if [ -n "$ID" ] && codesign -s "$ID" --force -i local.claude.notifier "$APP" 2>/dev/null; then :
else echo "⚠️  signature ad-hoc"; codesign -s - --force "$APP"; fi
touch "$APP"
echo "Built $VERSION: $APP"
