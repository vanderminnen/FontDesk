#!/bin/bash
# Downloads FontForge 2025-10-09 and copies FontForge.app into Resources/.
set -euo pipefail
cd "$(dirname "$0")/.."

FF_VERSION="20251009"
FF_DMG="FontForge-2025-10-09-MacOS.app.dmg"
FF_URL="https://github.com/fontforge/fontforge/releases/download/$FF_VERSION/$FF_DMG"
FF_SHA256="ba9f883389188d822a36cd447e9a9940a2bf4c4254f49f9fa3aa622a69b73110"

if [ -d Resources/FontForge.app ]; then
    echo "FontForge is already in Resources/FontForge.app"
    exit 0
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/fontdesk-fontforge.XXXXXX")"
MOUNT_DIR="$TMP_DIR/mount"
cleanup() {
    hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "Downloading $FF_URL"
curl -fL --retry 3 -o "$TMP_DIR/$FF_DMG" "$FF_URL"

ACTUAL_SHA="$(shasum -a 256 "$TMP_DIR/$FF_DMG" | awk '{print $1}')"
if [ "$ACTUAL_SHA" != "$FF_SHA256" ]; then
    echo "FontForge checksum mismatch: got $ACTUAL_SHA" >&2
    exit 1
fi

mkdir -p "$MOUNT_DIR"
hdiutil attach "$TMP_DIR/$FF_DMG" -nobrowse -readonly -mountpoint "$MOUNT_DIR" >/dev/null
if [ ! -d "$MOUNT_DIR/FontForge.app" ]; then
    echo "FontForge.app was not found in the disk image." >&2
    exit 1
fi

rm -rf Resources/FontForge.app
ditto "$MOUNT_DIR/FontForge.app" Resources/FontForge.app
echo "Installed FontForge in Resources/FontForge.app"
