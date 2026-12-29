#!/bin/bash
# Compiles Sources/ScreenshotCore with its assertion runner and runs it.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
OUT="$(mktemp -d)"
# The other half of the universal app: TEST_ARCH=x86_64 (needs Rosetta on
# Apple silicon).
TEST_ARCH="${TEST_ARCH:-$(uname -m)}"
trap 'rm -rf "$OUT"; defaults delete capture-route-tests >/dev/null 2>&1 || true' EXIT

# Optimised: the scroll matching cases are far too slow otherwise.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "$PROJECT_DIR"/Tests/ScreenshotCoreTests/main.swift \
    -o "$OUT/screenshot-tests"

"$OUT/screenshot-tests"

# The real scrolling-capture session, with a fake stream and keys and no
# windows on screen.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "$PROJECT_DIR"/Sources/Screenshot/HotKey.swift \
    "$PROJECT_DIR"/Sources/Screenshot/ScrollControls.swift \
    "$PROJECT_DIR"/Sources/Screenshot/ScrollSession.swift \
    "$PROJECT_DIR"/Tests/ScrollSessionTests/main.swift \
    -o "$OUT/scroll-session-tests"

"$OUT/scroll-session-tests"

# Every route out of a capture, through the real CaptureSession.
CAPTURE_SOURCES=()
for file in "$PROJECT_DIR"/Sources/Screenshot/*.swift; do
    case "$(basename "$file")" in
        # These need the app around them.
        ScreenshotController.swift|ScreenshotSettingsView.swift|ShortcutRecorder.swift) ;;
        *) CAPTURE_SOURCES+=("$file") ;;
    esac
done
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "${CAPTURE_SOURCES[@]}" \
    "$PROJECT_DIR"/Tests/CaptureRouteTests/main.swift \
    -o "$OUT/capture-route-tests"

"$OUT/capture-route-tests"

# The button hints and their keys, on the real capture screen's views.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "${CAPTURE_SOURCES[@]}" \
    "$PROJECT_DIR"/Tests/HintTests/main.swift \
    -o "$OUT/hint-tests"

"$OUT/hint-tests"
defaults delete hint-tests >/dev/null 2>&1 || true

# Translation: the rules, the states and the window, with a fake translator.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "${CAPTURE_SOURCES[@]}" \
    "$PROJECT_DIR"/Tests/TranslationTests/main.swift \
    -o "$OUT/translation-tests"

"$OUT/translation-tests"
defaults delete translation-tests >/dev/null 2>&1 || true

# Events that arrive after a capture has ended.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "${CAPTURE_SOURCES[@]}" \
    "$PROJECT_DIR"/Tests/AfterCaptureTests/main.swift \
    -o "$OUT/after-capture-tests"

"$OUT/after-capture-tests"
defaults delete after-capture-tests >/dev/null 2>&1 || true

# Opening Settings, through the app delegate. A copy of the sources without the
# app's entry point and with its own data folder, so nothing real is touched.
cp -R "$PROJECT_DIR/Sources" "$OUT/app"
sed -i '' '/^@main$/d' "$OUT/app/App/MenubarCalendarApp.swift"
sed -i '' 's/directoryName: String = "MenubarCalendar"/directoryName: String = "MenubarCalendarSettingsTest"/' \
    "$OUT/app/CalendarCore/EventStore.swift"
grep -q MenubarCalendarSettingsTest "$OUT/app/CalendarCore/EventStore.swift"
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target "$TEST_ARCH-apple-macos13.0" \
    "$OUT"/app/*/*.swift \
    "$PROJECT_DIR"/Tests/SettingsWindowTests/main.swift \
    -o "$OUT/settings-window-tests"

"$OUT/settings-window-tests"
defaults delete settings-window-tests >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/MenubarCalendarSettingsTest"
