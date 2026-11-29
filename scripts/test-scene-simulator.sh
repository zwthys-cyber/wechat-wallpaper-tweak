#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/WXSceneChecks.app"
mkdir -p "$APP"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator clang -arch "$(uname -m)" -mios-simulator-version-min=15.0 \
  -isysroot "$SDK" -fobjc-arc -fblocks -I "$ROOT/Sources" \
  -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -framework CoreImage \
  "$ROOT/Tests/SceneSmokeTests.m" "$ROOT/Tests/MessageLayoutTests.m" "$ROOT/Sources/WXCommon.m" \
  "$ROOT/Sources/WXMessageRows.m" "$ROOT/Sources/WXMessageLayout.m" "$ROOT/Sources/WXMessageTheme.m" "$ROOT/Sources/WXMessagePresentation.m" "$ROOT/Sources/WXMessageBubbleHook.m" "$ROOT/Sources/WXMessageTypography.m" "$ROOT/Sources/WXTelegramScene.m" "$ROOT/Sources/WXMessageReadability.m" -o "$APP/WXSceneChecks"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.wxwallpaper.scenechecks</string>
<key>CFBundleExecutable</key><string>WXSceneChecks</string>
<key>CFBundleName</key><string>WXSceneChecks</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>LSRequiresIPhoneOS</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
DEVICE="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(v["udid"] for vs in d["devices"].values() for v in vs if v["name"].startswith("iPhone")))')"
xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl uninstall "$DEVICE" org.wxwallpaper.scenechecks || true
xcrun simctl install "$DEVICE" "$APP"
DATA="$(xcrun simctl get_app_container "$DEVICE" org.wxwallpaper.scenechecks data)"
collect_regressions() {
  mkdir -p "$ROOT/build/scene-regressions"
  for artifact in "$DATA/Documents/"message-regression*; do
    if [ -f "$artifact" ]; then cp "$artifact" "$ROOT/build/scene-regressions/"; fi
  done
}
trap collect_regressions EXIT
xcrun simctl launch --console-pty "$DEVICE" org.wxwallpaper.scenechecks
cat "$DATA/Documents/scene-checks-passed.txt"
