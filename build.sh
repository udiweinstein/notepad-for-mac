#!/bin/bash
# Builds Notepad.app. Requires Xcode or the Command Line Tools (xcode-select --install).
#   ./build.sh            build into build/Notepad.app
#   ./build.sh --install  also copy it to /Applications
#   ./build.sh --notarize notarize with Apple and produce build/Notepad.zip
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Notepad.app"
MIN_OS="12.0"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() {  # $1 = arch
  swiftc -O -swift-version 5 -module-name Notepad \
    -target "$1-apple-macos$MIN_OS" \
    Sources/*.swift -o "build/Notepad-$1"
}

echo "▸ Compiling…"
if compile arm64 && compile x86_64; then
  lipo -create -output "$APP/Contents/MacOS/Notepad" build/Notepad-arm64 build/Notepad-x86_64
else
  echo "  (universal build failed – building for this Mac only)"
  ARCH="$(uname -m)"
  compile "$ARCH"
  cp "build/Notepad-$ARCH" "$APP/Contents/MacOS/Notepad"
fi
rm -f build/Notepad-*

cp Info.plist "$APP/Contents/Info.plist"

echo "▸ Drawing icon…"
if swift Tools/make_icon.swift build/AppIcon.iconset >/dev/null 2>&1 \
   && iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; then
  rm -rf build/AppIcon.iconset
else
  echo "  (icon skipped)"
fi

# Signing: Developer ID (hardened runtime) if a certificate is installed, else ad-hoc.
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)"
if [[ -n "$IDENTITY" ]]; then
  echo "▸ Signing with $IDENTITY…"
  codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
  codesign --verify --deep --strict "$APP"
else
  echo "▸ Signing (ad-hoc)…"
  codesign --force --deep --sign - "$APP"
fi

# Notarization (optional): ./build.sh --notarize
# One-time setup: xcrun notarytool store-credentials notepad-notary --apple-id <id> --team-id <team>
if [[ "${1:-}" == "--notarize" ]]; then
  [[ -n "$IDENTITY" ]] || { echo "Notarization needs a Developer ID certificate"; exit 1; }
  ditto -c -k --keepParent "$APP" build/Notepad.zip
  xcrun notarytool submit build/Notepad.zip --keychain-profile notepad-notary --wait
  xcrun stapler staple "$APP"
  rm -f build/Notepad.zip
  ditto -c -k --keepParent "$APP" build/Notepad.zip
  echo "✓ Notarized: build/Notepad.zip"
fi

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/Notepad.app"
  cp -R "$APP" /Applications/
  echo "✓ Installed to /Applications/Notepad.app"
else
  echo "✓ Built $APP"
fi
