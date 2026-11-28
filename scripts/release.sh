#!/usr/bin/env bash
# Build build/FocusIsland-<version>.dmg (app + Applications shortcut, app icon as volume icon).
# Requires the "FocusIsland Release" signing certificate in the login keychain.
# Usage: scripts/release.sh            then publish with: gh release create v<version> build/FocusIsland-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

if ! security find-identity -p codesigning 2>/dev/null | grep -q '"FocusIsland Release"'; then
    echo "error: \"FocusIsland Release\" certificate not found; releases must keep the same signature" >&2
    exit 1
fi

./build.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
DMG="build/FocusIsland-$VERSION.dmg"

WORK="$(mktemp -d)"
trap 'hdiutil detach -quiet "$WORK/mnt" 2>/dev/null || true; rm -rf "$WORK"' EXIT
STAGE="$WORK/stage"
mkdir -p "$STAGE"
ditto build/FocusIsland.app "$STAGE/FocusIsland.app"
ln -s /Applications "$STAGE/Applications"
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"

hdiutil create -quiet -volname "FocusIsland $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/rw.dmg"
mkdir "$WORK/mnt"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$WORK/mnt" "$WORK/rw.dmg"
SetFile -a C "$WORK/mnt"          # show .VolumeIcon.icns as the mounted volume's icon
hdiutil detach -quiet "$WORK/mnt"

rm -f "$DMG"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
codesign --force --timestamp=none --sign "$(security find-identity -p codesigning | awk 'index($0, "\"FocusIsland Release\"") { print $2; exit }')" "$DMG"
shasum -a 256 "$DMG"
