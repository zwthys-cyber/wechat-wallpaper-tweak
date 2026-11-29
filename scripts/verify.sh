#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DYLIB="$ROOT/build/WXChatWallpaper.dylib"

if [ ! -f "$DYLIB" ]; then
  echo "missing $DYLIB" >&2
  exit 1
fi

echo "== architecture =="
lipo -info "$DYLIB"
lipo -info "$DYLIB" | grep -q "arm64"

echo "== platform =="
otool -l "$DYLIB" | grep -A4 "LC_BUILD_VERSION" | tee /tmp/wx-bv.txt
grep -Eq "platform (IOS|2)" /tmp/wx-bv.txt
grep -q "minos 15.0" /tmp/wx-bv.txt

echo "== code signature =="
codesign --verify --verbose=2 "$DYLIB"

echo "== objc classes =="
NM_OUT="$(nm "$DYLIB")"
for cls in WXWallpaperGalleryViewController WXWallpaperPreviewViewController WXWallpaperBackgroundView WXOptionButton WXWallpaperPageView WXWallpaperConfig WXWallpaperItem WXColorPickerViewController WXMessageHost WXMessageMetadataView WXMessageLayoutResult WXMessageTheme; do
  if ! grep -qF "_OBJC_CLASS_\$_$cls" <<<"$NM_OUT"; then
    echo "missing ObjC class: $cls" >&2
    exit 1
  fi
  echo "  ok $cls"
done

echo "== private framework dependency check =="
if otool -L "$DYLIB" | grep -E "@rpath/(WeChat|TP|MM|owl)" ; then
  echo "unexpected WeChat-private dependency" >&2
  exit 1
fi

echo "verify OK"
