#!/bin/bash
# Builds "Kodidock.app", installs it into ~/Applications and launches it.
# Requires Xcode or the Command Line Tools (run `xcode-select --install` once if swiftc is missing).
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install the Command Line Tools with:  xcode-select --install"
  exit 1
fi

APP="Kodidock.app"
ARCH="$(uname -m)"
rm -rf "build/$APP"
mkdir -p "build/$APP/Contents/MacOS" "build/$APP/Contents/Resources"

echo "Compiling…"
swiftc -O -swift-version 5 -parse-as-library \
  -target "${ARCH}-apple-macos12.0" \
  Sources/*.swift \
  -o "build/$APP/Contents/MacOS/Kodidock"

cp Info.plist "build/$APP/Contents/Info.plist"
for d in frames; do
  cp -R "Resources/$d" "build/$APP/Contents/Resources/$d"
done

# App icon (optional — skipped quietly if anything fails)
if command -v iconutil >/dev/null 2>&1 && command -v sips >/dev/null 2>&1; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1 || true
    d=$((s*2))
    sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null 2>&1 || true
  done
  iconutil -c icns "$ICONSET" -o "build/$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
fi

codesign --force --deep --sign - "build/$APP" >/dev/null 2>&1 || true

# Install into ~/Applications (no admin password needed; Spotlight & Launchpad find it there).
DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -x Kodidock 2>/dev/null || true
# Remove the app from before it was renamed, so two dogs don't run at once.
pkill -x DesktopDog 2>/dev/null || true
sleep 0.3
rm -rf "$DEST/Desktop Dog.app" "build/Desktop Dog.app"
rm -rf "$DEST/$APP"
cp -R "build/$APP" "$DEST/$APP"

echo ""
echo "Installed: $DEST/$APP"
echo "Tip: paw icon in the menu bar -> Open at Login, to have the dog greet you every morning."
open "$DEST/$APP"
