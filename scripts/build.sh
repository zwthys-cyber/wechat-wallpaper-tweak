#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build"
mkdir -p "$OUT"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang)"

SOURCES=("$ROOT"/Sources/*.m)
if [ ${#SOURCES[@]} -eq 0 ]; then
  echo "no sources found" >&2
  exit 1
fi

"$CLANG" \
  -arch arm64 \
  -miphoneos-version-min=15.0 \
  -isysroot "$SDK" \
  -dynamiclib \
  -fobjc-arc \
  -fblocks \
  -O2 \
  -g \
  -DNDEBUG \
  -Wno-deprecated-declarations \
  -Wno-unused-parameter \
  -I "$ROOT/Sources" \
  -framework Foundation \
  -framework UIKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework CoreMotion \
  -framework PhotosUI \
  -install_name @rpath/WXChatWallpaper.dylib \
  -compatibility_version 1.0.0 \
  -current_version 1.0.0 \
  -undefined dynamic_lookup \
  -o "$OUT/WXChatWallpaper.dylib" \
  "${SOURCES[@]}"

codesign --force --sign - "$OUT/WXChatWallpaper.dylib" || true

cat > "$OUT/INJECT.txt" <<'EOF'
WXChatWallpaper.dylib

TrollFools:
1. Open TrollFools.
2. Select WeChat.
3. Tap 注入 / Inject.
4. Choose WXChatWallpaper.dylib.
5. Apply and restart WeChat.

Entry:
Settings -> General -> Chat Background -> 聊天壁纸
Fallback: three-finger long press (1s) anywhere in WeChat.
EOF

echo "built:"
ls -l "$OUT/WXChatWallpaper.dylib"
file "$OUT/WXChatWallpaper.dylib"
lipo -info "$OUT/WXChatWallpaper.dylib"
otool -L "$OUT/WXChatWallpaper.dylib"
