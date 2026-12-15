#!/bin/bash
#
# package-release.sh — Build MenubarCalendar and package a drag-to-install DMG
# for GitHub Releases (no App Store / Developer ID required).
#
# Output:
#   dist/MenubarCalendar.dmg            (constant asset name for /releases/latest/download/)
#   dist/MenubarCalendar.dmg.sha256
#
# Usage:
#   ./scripts/package-release.sh [version]
#   e.g. ./scripts/package-release.sh 1.0.0
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MenubarCalendar"
VERSION="${1:-${APP_VERSION:-1.0.0}}"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$PROJECT_DIR/.build/$APP_NAME.app"
DMG_PATH="$DIST_DIR/$APP_NAME.dmg"

echo "=== Packaging $APP_NAME $VERSION ==="
APP_VERSION="$VERSION" "$PROJECT_DIR/scripts/build-app.sh"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "Error: built app not found at $APP_BUNDLE"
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

( cd "$DIST_DIR" && shasum -a 256 "$APP_NAME.dmg" > "$APP_NAME.dmg.sha256" )

echo ""
echo "=== Release artifact ready ==="
ls -lh "$DMG_PATH" "$DMG_PATH.sha256"
echo "SHA256: $(cut -d' ' -f1 "$DMG_PATH.sha256")"
echo ""
echo "Next steps (GitHub Releases):"
echo "  gh release create v$VERSION \"$DMG_PATH\" \"$DMG_PATH.sha256\" --title \"MenubarCalendar v$VERSION\" --notes '...'"
echo "The download page (docs/index.html) links to:"
echo "  https://github.com/<owner>/<repo>/releases/latest/download/$APP_NAME.dmg"
