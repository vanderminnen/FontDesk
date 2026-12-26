#!/bin/bash
# Builds FontDesk and wraps it into FontDesk.app in the project folder.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="FontDesk"
CONFIG="${1:-release}"

if [ ! -d Resources/FontForge.app ]; then
    bash scripts/fetch-fontforge.sh
fi

swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP_DIR="$PWD/$APP_NAME.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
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
