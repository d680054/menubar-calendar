#!/bin/bash
#
# build-app.sh — Build MenubarCalendar.app bundle without Xcode.
# Uses Command Line Tools SDK 26.5 (verified working with Swift 6.4.2).
#

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
APP_NAME="MenubarCalendar"
BUNDLE_ID="com.example.menubar-calendar"  # Replace before App Store submission.
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"

if [[ ! -d "$SDK_PATH" ]]; then
    echo "Error: SDK not found at $SDK_PATH"
    echo "Install Command Line Tools or adjust SDK_PATH."
    exit 1
fi

echo "=== Building $APP_NAME ==="
echo "Project: $PROJECT_DIR"
echo "SDK: $SDK_PATH"

# Clean previous build.
rm -rf "$BUILD_DIR/app"
mkdir -p "$BUILD_DIR/app"

# Compile all sources into executable.
echo "Compiling Swift sources..."
swiftc \
    -parse-as-library \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macos13.0 \
    "$PROJECT_DIR"/Sources/CalendarCore/*.swift \
    "$PROJECT_DIR"/Sources/App/*.swift \
    -o "$BUILD_DIR/app/$APP_NAME"

echo "Binary compiled: $BUILD_DIR/app/$APP_NAME"

# Assemble .app bundle structure.
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

echo "Assembling app bundle..."

# Copy binary.
cp "$BUILD_DIR/app/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/"

# Create Info.plist.
cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>菜单栏日历</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2024. All rights reserved.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Copy resources (Localizable.strings if present).
if [[ -f "$PROJECT_DIR/Resources/Localizable.strings" ]]; then
    cp "$PROJECT_DIR/Resources/Localizable.strings" "$APP_BUNDLE/Contents/Resources/"
fi

# Bundled school-holiday ICS feeds (offline, no network needed).
if [[ -d "$PROJECT_DIR/Resources/SchoolHolidays" ]]; then
    mkdir -p "$APP_BUNDLE/Contents/Resources/SchoolHolidays"
    cp "$PROJECT_DIR"/Resources/SchoolHolidays/*.ics "$APP_BUNDLE/Contents/Resources/SchoolHolidays/"
fi

# Ad-hoc codesign (no distribution signing needed for Debug build).
echo "Codesigning (ad-hoc)..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo ""
echo "=== Build complete ==="
echo "App bundle: $APP_BUNDLE"
echo ""
echo "To run:"
echo "  open \"$APP_BUNDLE\""
echo ""
echo "Note: Replace BUNDLE_ID ($BUNDLE_ID) before App Store submission."
