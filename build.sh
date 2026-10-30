#!/bin/bash
# Builds Meetings Today and wraps it into a Mac app: build/MeetingsToday.app
set -e
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/MeetingsToday"
APP="build/MeetingsToday.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/MeetingsToday"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Meetings Today</string>
  <key>CFBundleDisplayName</key><string>Meetings Today</string>
  <key>CFBundleIdentifier</key><string>com.meetingstoday.app</string>
  <key>CFBundleExecutable</key><string>MeetingsToday</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
# Install a copy in ~/Applications (a stable place, needed for "Start at login")
mkdir -p "$HOME/Applications"
pkill -x MeetingsToday 2>/dev/null || true
rm -rf "$HOME/Applications/MeetingsToday.app"
cp -R "$APP" "$HOME/Applications/MeetingsToday.app"
echo "Installed ~/Applications/MeetingsToday.app"
