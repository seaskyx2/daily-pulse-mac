#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

if [[ "${1:-}" != "--skip-build" ]]; then
  ./build_client.sh
elif [[ ! -d build/DailyPulse.app ]]; then
  ./build_client.sh
fi

echo "==> Stopping running DailyPulse & screensaver host instances..."
killall DailyPulse 2>/dev/null || true
killall legacyScreenSaver legacyScreenSaver-x86_64 WallpaperLegacyExtension 2>/dev/null || true

echo "==> Installing single-bundle DailyPulse.app -> /Applications/"
rm -rf /Applications/DailyPulse.app
cp -R build/DailyPulse.app /Applications/DailyPulse.app
xattr -dr com.apple.quarantine /Applications/DailyPulse.app 2>/dev/null || true

if [[ -d /Applications/DailyPulse.app/Contents/Resources/DailyPulse.saver ]]; then
  DEST="$HOME/Library/Screen Savers"
  mkdir -p "$DEST"
  echo "==> Syncing embedded DailyPulse.saver -> $DEST/"
  rm -rf "$DEST/DailyPulse.saver"
  cp -R /Applications/DailyPulse.app/Contents/Resources/DailyPulse.saver "$DEST/DailyPulse.saver"
  xattr -dr com.apple.quarantine "$DEST/DailyPulse.saver" 2>/dev/null || true
  killall legacyScreenSaver legacyScreenSaver-x86_64 WallpaperLegacyExtension 2>/dev/null || true
fi

open /Applications/DailyPulse.app

echo ""
echo "安装并启动完成！"
echo "1. 点击菜单栏右上角「✦」即可打开 DailyPulse 日历画廊。"
echo "2. 在「系统设置 → 墙纸 → 屏幕保护程序 → 其他」（macOS 13–15 为「屏幕保护程序 → 其他」）选择 DailyPulse 即可启用屏保。"
