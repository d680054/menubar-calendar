#!/bin/bash
# Compiles Sources/ScreenshotCore with its assertion runner and runs it.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

swiftc \
    -module-cache-path "$PROJECT_DIR/.build/mc26" \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macos13.0 \
    "$PROJECT_DIR"/Sources/ScreenshotCore/*.swift \
    "$PROJECT_DIR"/Tests/ScreenshotCoreTests/main.swift \
    -o "$OUT/screenshot-tests"

"$OUT/screenshot-tests"
