#!/bin/bash
# Builds FontDesk and wraps it into FontDesk.app in the project folder.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="FontDesk"
CONFIG="${1:-release}"

if [ ! -d Resources/FontForge.app ]; then
    bash scripts/fetch-fontforge.sh
fi

# Build for Intel and Apple silicon, then join the two builds into one app.
swift build -c "$CONFIG" --product "$APP_NAME" --arch x86_64
INTEL_BIN_DIR="$(swift build -c "$CONFIG" --product "$APP_NAME" --arch x86_64 --show-bin-path)"
swift build -c "$CONFIG" --product "$APP_NAME" --arch arm64
APPLE_BIN_DIR="$(swift build -c "$CONFIG" --product "$APP_NAME" --arch arm64 --show-bin-path)"
APP_DIR="$PWD/$APP_NAME.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
lipo -create "$INTEL_BIN_DIR/$APP_NAME" "$APPLE_BIN_DIR/$APP_NAME" -output "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
if [ -d Resources/FontForge.app ]; then
    cp -R Resources/FontForge.app "$APP_DIR/Contents/Resources/FontForge.app"
fi
if [ -f Resources/FontForge-COPYING.txt ]; then
    cp Resources/FontForge-COPYING.txt "$APP_DIR/Contents/Resources/FontForge-COPYING.txt"
fi
if [ -f Resources/FontForge-NOTICE.txt ]; then
    cp Resources/FontForge-NOTICE.txt "$APP_DIR/Contents/Resources/FontForge-NOTICE.txt"
fi

codesign --force --deep --sign - "$APP_DIR"

echo "Built $APP_DIR"
