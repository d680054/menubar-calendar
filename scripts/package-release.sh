#!/bin/bash
#
# package-release.sh — Build MenubarCalendar and package a drag-to-install DMG
# for GitHub Releases (no App Store / Developer ID required).
#
# Output:
#   dist/MenubarCalendar.dmg            (constant asset name for /releases/latest/download/)
#   dist/MenubarCalendar.dmg.sha256
#   Both are universal: Apple silicon and Intel.
#
# Usage:
#   ./scripts/package-release.sh [version]
#   e.g. ./scripts/package-release.sh 1.2.0
#   DMG_NAME=MenubarCalendar-1.2.0.dmg keeps an earlier DMG in dist/; upload a
#   release under the default name, which the download page links to.
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MenubarCalendar"
VERSION="${1:-${APP_VERSION:-1.2.0}}"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$PROJECT_DIR/.build/$APP_NAME.app"
DMG_NAME="${DMG_NAME:-$APP_NAME.dmg}"
DMG_PATH="$DIST_DIR/$DMG_NAME"

echo "=== Packaging $APP_NAME $VERSION ==="
APP_VERSION="$VERSION" BUILD_ARCHS="arm64 x86_64" "$PROJECT_DIR/scripts/build-app.sh"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "Error: built app not found at $APP_BUNDLE"
    exit 1
fi

# A release must run on both kinds of Mac.
# (One architecture per call: this lipo rejects a list.)
BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
if ! { lipo "$BINARY" -verify_arch arm64 && lipo "$BINARY" -verify_arch x86_64; }; then
    echo "Error: $APP_BUNDLE is not universal (arm64 and x86_64); not packaging it."
    exit 1
fi

# Stage the DMG contents: the app plus an Applications shortcut so users can
# drag it in one gesture.
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP_BUNDLE" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$DMG_PATH.sha256"

echo "Creating DMG..."
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$DMG_PATH" >/dev/null

( cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256" )

echo ""
echo "=== Release artifact ready ==="
ls -lh "$DMG_PATH" "$DMG_PATH.sha256"
echo "SHA256: $(cut -d' ' -f1 "$DMG_PATH.sha256")"
echo ""
echo "Next steps (GitHub Releases):"
echo "  gh release create v$VERSION \"$DMG_PATH\" \"$DMG_PATH.sha256\" --title \"MenubarCalendar v$VERSION\" --notes '...'"
echo "The download page (docs/index.html) links to:"
echo "  https://github.com/<owner>/<repo>/releases/latest/download/$APP_NAME.dmg"
