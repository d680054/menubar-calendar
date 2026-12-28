#!/bin/bash
# Compiles Sources/ScreenshotCore with its assertion runner and runs it.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

# Optimised: the scroll matching cases are far too slow otherwise.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macos13.0 \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "$PROJECT_DIR"/Tests/ScreenshotCoreTests/main.swift \
    -o "$OUT/screenshot-tests"

"$OUT/screenshot-tests"

# The real scrolling-capture session, with a fake stream and keys and no
# windows on screen.
swiftc -O \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macos13.0 \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "$PROJECT_DIR"/Sources/Screenshot/HotKey.swift \
    "$PROJECT_DIR"/Sources/Screenshot/ScrollControls.swift \
    "$PROJECT_DIR"/Sources/Screenshot/ScrollSession.swift \
    "$PROJECT_DIR"/Tests/ScrollSessionTests/main.swift \
    -o "$OUT/scroll-session-tests"

"$OUT/scroll-session-tests"
