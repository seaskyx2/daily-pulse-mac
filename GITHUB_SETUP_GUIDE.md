# DailyPulse 5 分钟上线与使用指南

## 第一步：上传到你的 GitHub 公开仓库
1. 在 GitHub 新建一个名为 `daily-pulse-mac` 的公开空仓库（不勾选 README / License）。
2. 在终端运行：
   ```bash
   ./upload_to_github.sh https://github.com/你的用户名/daily-pulse-mac.git
   ```

## 第二步：配置 AI API Key（可选，推荐免费 NVIDIA NIM）
打开仓库 **Settings → Secrets and variables → Actions → New repository secret**：
- 推荐添加 `NVIDIA_API_KEY`（免费额度，内置 `z-ai/glm-5.3-flash` → `minimaxai/minimax-m3.1-flash` → `nvidia/nemotron-3.5-lightning-30b-a3b` 三级主备链自动切换）；也兼容 `GEMINI_API_KEY` 或 `OPENAI_API_KEY`。
- *如果暂不添加，流水线也会正常运行并使用内置语义关键词引擎与 80×45 像素矩阵兜底。*

## 第三步：手动跑一次首次生成与客户端构建
1. 进入仓库 **Actions** 页面：
   - 点 **Daily Global Theme Generator** → **Run workflow**（约 30 秒生成今日壁纸并创建 `daily-latest` Release）。
   - 点 **Build macOS Client (App + Screensaver)** → **Run workflow**（约 1 分钟编好 Apple Silicon + Intel 通用二进制客户端，或在你的 Mac 上直接运行 `./install_client.sh`）。

## 第四步：在 Mac 上安装并绑定你的仓库
1. 本地运行 `./install_client.sh`（或从 Actions 下载 `DailyPulse-macOS-Universal.zip` 解压后把 `DailyPulse.app` 放进 `/Applications`、`DailyPulse.saver` 放进 `~/Library/Screen Savers/`）。
2. 点击菜单栏右上角 **✦** 图标 → **配置 GitHub 仓库源...** → 输入 `你的用户名/daily-pulse-mac` → 保存并同步。
3. 打开 **系统设置 → 屏幕保护程序 → 其他**，选中 **DailyPulse**。

此后每天早上你的 Mac 壁纸和屏保都会自动焕然一新！
