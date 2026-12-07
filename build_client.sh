#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "错误：编译 Mac 客户端需要在 macOS 上运行（或推送到 GitHub 由 Actions 自动构建）。"
  exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"
DEPLOY="13.0"
mkdir -p build dist

# Resolve default GitHub repository (env override > git origin remote > placeholder)
DEFAULT_REPO="${DAILYPULSE_DEFAULT_REPO:-}"
if [[ -z "$DEFAULT_REPO" ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  ORIGIN_URL="$(git remote get-url origin 2>/dev/null || true)"
  ORIGIN_URL="${ORIGIN_URL%.git}"
  if [[ "$ORIGIN_URL" =~ github\.com[:/]([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$ ]]; then
    DEFAULT_REPO="${BASH_REMATCH[1]}"
  fi
fi
if [[ -n "$DEFAULT_REPO" ]] && ! [[ "$DEFAULT_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "错误：非法的 DEFAULT_REPO 格式：$DEFAULT_REPO" >&2
  exit 1
fi

echo "==> 1/3 Building DailyPulse.saver (Universal arm64 + x86_64)..."
SAVER="build/DailyPulse.saver"
rm -rf "$SAVER"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"
cp client/ScreenSaver/Info.plist "$SAVER/Contents/Info.plist"
for THUMB in thumbnail.png thumbnail@2x.png; do
  if [[ ! -f "client/ScreenSaver/${THUMB}" ]]; then
    echo "错误：缺少必需的屏保缩略图资源 client/ScreenSaver/${THUMB}" >&2
    exit 1
  fi
  cp "client/ScreenSaver/${THUMB}" "$SAVER/Contents/Resources/${THUMB}"
done

SAVER_COMMON=(-sdk "$SDK" -swift-version 5 -framework ScreenSaver -framework Cocoa -framework Metal -framework QuartzCore -emit-library -Xlinker -bundle -module-name DailyPulseSaver -O)
SAVER_SOURCES=(
  client/Shared/DailyPulseStore.swift
  client/ScreenSaver/PixelMetalRenderer.swift
  client/ScreenSaver/PixelTypographyAndDirector.swift
  client/ScreenSaver/DailyPulseSaverView.swift
)
swiftc -target "arm64-apple-macos${DEPLOY}" "${SAVER_COMMON[@]}" \
  -o "$SAVER/Contents/MacOS/arm64.bin" \
  "${SAVER_SOURCES[@]}"
swiftc -target "x86_64-apple-macos${DEPLOY}" "${SAVER_COMMON[@]}" \
  -o "$SAVER/Contents/MacOS/x86_64.bin" \
  "${SAVER_SOURCES[@]}"
lipo -create "$SAVER/Contents/MacOS/arm64.bin" "$SAVER/Contents/MacOS/x86_64.bin" \
  -output "$SAVER/Contents/MacOS/DailyPulseSaver"
rm -f "$SAVER/Contents/MacOS/arm64.bin" "$SAVER/Contents/MacOS/x86_64.bin"
codesign --force --sign - --timestamp=none "$SAVER"

echo "==> 2/3 Building single-bundle DailyPulse.app (with embedded DailyPulse.saver)..."
APP="build/DailyPulse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp client/MenuBarApp/Info.plist "$APP/Contents/Info.plist"

if [[ -n "$DEFAULT_REPO" ]]; then
  echo "    Injecting DailyPulseDefaultRepo=${DEFAULT_REPO}"
  /usr/libexec/PlistBuddy -c "Set :DailyPulseDefaultRepo ${DEFAULT_REPO}" "$APP/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :DailyPulseDefaultRepo string ${DEFAULT_REPO}" "$APP/Contents/Info.plist"
fi

APP_COMMON=(-sdk "$SDK" -swift-version 5 -parse-as-library -framework Cocoa -framework SwiftUI -framework ServiceManagement -O)
swiftc -target "arm64-apple-macos${DEPLOY}" "${APP_COMMON[@]}" \
  -o "$APP/Contents/MacOS/arm64.bin" \
  client/Shared/DailyPulseStore.swift client/MenuBarApp/DailyPulseApp.swift
swiftc -target "x86_64-apple-macos${DEPLOY}" "${APP_COMMON[@]}" \
  -o "$APP/Contents/MacOS/x86_64.bin" \
  client/Shared/DailyPulseStore.swift client/MenuBarApp/DailyPulseApp.swift
lipo -create "$APP/Contents/MacOS/arm64.bin" "$APP/Contents/MacOS/x86_64.bin" \
  -output "$APP/Contents/MacOS/DailyPulse"
rm -f "$APP/Contents/MacOS/arm64.bin" "$APP/Contents/MacOS/x86_64.bin"

# Embed AppIcon.icns and signed DailyPulse.saver inside DailyPulse.app/Contents/Resources/
if [[ ! -f client/MenuBarApp/AppIcon.icns ]]; then
  echo "错误：缺少必需的应用图标 client/MenuBarApp/AppIcon.icns" >&2
  exit 1
fi
cp client/MenuBarApp/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R "$SAVER" "$APP/Contents/Resources/DailyPulse.saver"
codesign --force --deep --sign - --timestamp=none "$APP"

echo "==> 3/3 Packaging single-bundle distributables (.zip & .dmg)..."
rm -f dist/DailyPulse-macOS-Universal.zip dist/DailyPulse-macOS-Universal.dmg
ditto -c -k --sequesterRsrc --keepParent "$APP" dist/DailyPulse-macOS-Universal.zip

DMG_STAGE="build/dmg-stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP" "$DMG_STAGE/DailyPulse.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "DailyPulse" -srcfolder "$DMG_STAGE" -ov -format UDZO dist/DailyPulse-macOS-Universal.dmg >/dev/null
rm -rf "$DMG_STAGE"

echo ""
echo "编译打包完成（单包分发）："
echo "  - App (内嵌屏保): build/DailyPulse.app"
echo "  - 分发 DMG:       dist/DailyPulse-macOS-Universal.dmg"
echo "  - 分发 ZIP:       dist/DailyPulse-macOS-Universal.zip"
