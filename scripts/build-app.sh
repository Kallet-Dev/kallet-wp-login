#!/usr/bin/env bash
# Bygger build/Kallet WP Login.app (kräver macOS och Xcode eller Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")/../app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/KalletWPLogin"

APP="../build/Kallet WP Login.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/KalletWPLogin"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>KalletWPLogin</string>
  <key>CFBundleIdentifier</key><string>se.kallet.wp-login</string>
  <key>CFBundleName</key><string>Kallet WP Login</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

codesign --force --sign - "$APP"
echo "Klart: build/Kallet WP Login.app"
