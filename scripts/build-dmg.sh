#!/bin/bash
# Builds FontDesk.app and packages it into FontDesk-<version>.dmg in the project folder.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="FontDesk"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
APP_DIR="$PWD/$APP_NAME.app"
DMG_PATH="$PWD/$APP_NAME-$VERSION.dmg"

bash scripts/build-app.sh release
codesign --verify --deep --strict "$APP_DIR"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/fontdesk-dmg.XXXXXX")"
cleanup() {
    rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

ditto "$APP_DIR" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"
cat > "$STAGE_DIR/Read Me.txt" <<EOF
FontDesk $VERSION

Install:
1. Drag FontDesk into the Applications folder.
2. Open FontDesk from the Applications folder.

FontDesk is not notarized by Apple. If macOS blocks FontDesk:
1. Open System Settings.
2. Open Privacy & Security.
3. Scroll down and click "Open Anyway".
4. Click "Open Anyway" again and type your password if asked.

FontDesk needs macOS 14 or later. On an Apple silicon Mac, font conversion
needs Rosetta 2, because the FontForge helper is an Intel app.

Font conversion uses FontForge (GPL license). See Resources/FontForge-COPYING.txt
inside the app for the license text.
EOF

rm -f "$DMG_PATH"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    "$DMG_PATH"
hdiutil verify "$DMG_PATH"

echo "Built $DMG_PATH"
