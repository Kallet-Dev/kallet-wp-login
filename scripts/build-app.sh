#!/usr/bin/env bash
# Bygger build/Kallet WP Login.app (kräver macOS och Xcode eller Command Line Tools).
# Versionen hämtas från filen VERSION. UNIVERSAL=1 bygger för både Apple Silicon och Intel (används av GitHub).
set -euo pipefail
cd "$(dirname "$0")/../app"
VERSION="$(tr -d '[:space:]' < ../VERSION)"

ARCHS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then ARCHS=(--arch arm64 --arch x86_64); fi

swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/KalletWPLogin"

APP="../build/Kallet WP Login.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/KalletWPLogin"

# Pluginet följer med i appen, så att det kan laddas upp till nya sajter därifrån.
mkdir -p "$APP/Contents/Resources"
cp ../plugin/kallet-wp-login.php "$APP/Contents/Resources/kallet-wp-login.php"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>KalletWPLogin</string>
  <key>CFBundleIdentifier</key><string>se.kallet.wp-login</string>
  <key>CFBundleName</key><string>Kallet WP Login</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>se.kallet.wp-login</string>
    <key>CFBundleURLSchemes</key><array><string>kalletwplogin</string></array>
  </dict></array>
</dict></plist>
PLIST

codesign --force --sign - "$APP"
echo "Klart: build/Kallet WP Login.app (version $VERSION)"
