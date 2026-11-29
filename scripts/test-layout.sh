#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/build"
xcrun clang -fobjc-arc -fmodules -framework Foundation -framework CoreGraphics \
  -I "$ROOT/Sources" "$ROOT/Sources/WXTelegramBubbleLayout.m" \
  "$ROOT/Tests/TelegramBubbleLayoutTests.m" -o "$ROOT/build/telegram-layout-tests"
"$ROOT/build/telegram-layout-tests"
