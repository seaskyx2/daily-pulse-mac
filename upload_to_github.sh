#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
REPO_NAME="daily-pulse-mac"

if [[ ! -d .git ]]; then
  git init -b main
fi
git add .
if ! git diff --cached --quiet; then
  git commit -m "feat: initial DailyPulse cloud generator + macOS menu bar & screensaver client"
fi

if [[ -n "${1:-}" ]]; then
  REMOTE="$1"
elif command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  gh repo create "$REPO_NAME" --public --description "Daily global-trend macOS wallpaper & matching screensaver powered by GitHub Actions" --source=. --remote=origin --push
  exit 0
else
  read -r -p "请输入你在 GitHub 新建的空仓库地址 (HTTPS 或 SSH): " REMOTE
fi

if git remote get-url origin >/dev/null 2>&1; then
  git remote set-url origin "$REMOTE"
else
  git remote add origin "$REMOTE"
fi
git push -u origin main
echo "推送成功！接下来在仓库 Settings -> Secrets 添加 GEMINI_API_KEY（或 OPENAI_API_KEY），再在 Actions 手动触发一次 Daily Theme Generator 即可上线。"
