# DailyPulse 5 分钟自建上线指南

如果你想拥有完全属于自己的 DailyPulse 每日主题仓库，按以下 4 步即可零成本上线：

## 第一步：Fork 或推送到你的公开仓库
1. 直接 Fork 本仓库，或在 GitHub 新建一个名为 `daily-pulse-mac` 的公开空仓库后在本地运行：
   ```bash
   ./upload_to_github.sh https://github.com/你的用户名/daily-pulse-mac.git
   ```

## 第二步：配置免费 AI API Key（可选，推荐 NVIDIA NIM）
打开你的仓库 **Settings → Secrets and variables → Actions → New repository secret**：
- 推荐添加 `NVIDIA_API_KEY`（免费额度，内置 `z-ai/glm-5.3-flash` → `minimaxai/minimax-m3.1-flash` → `nvidia/nemotron-3.5-lightning-30b-a3b` 三级主备链自动切换）；
- 也完全兼容 `GEMINI_API_KEY` 或 `OPENAI_API_KEY`；
- *若暂不配置任何 Key，云端流水线依然每天正常运行，使用内置词边界语义匹配引擎自动配对 80×45 场景。*

## 第三步：开启在线像素日历展览馆（GitHub Pages）
1. 打开仓库 **Settings → Pages**；
2. **Build and deployment → Source** 选择 **`Deploy from a branch`**；
3. 分支选 **`main`**、目录选 **`/docs`** → 点击 **Save**。
4. 稍候 1 分钟即可访问 `https://你的用户名.github.io/daily-pulse-mac/`。

## 第四步：触发出图与打包你的专属单包客户端
1. **触发首次云端出图**：进入 **Actions → Daily Global Theme Generator → Run workflow**（此后每天北京时间 `07:17` 自动运行并按月归档到 `archive-YYYY-MM` Release）。
2. **构建你的专属单包 `.dmg`**：
   - 云端构建：推送任意 `v*` 版本标签（例如 `git tag -a v1.0.0 -m "release" && git push origin v1.0.0`），`Build macOS Client (Single-Bundle App)` 会自动把 `你的用户名/daily-pulse-mac` 注入客户端 `Info.plist` 并发布包含 `DailyPulse-macOS-Universal.dmg` 的 Release；
   - 或在你的 Mac 上直接运行 `./install_client.sh` 本地编译安装。
3. 把 `DailyPulse.app` 拖入 `/Applications` 并首次放行后，所有订阅用户都会**开箱即自动连上你的仓库**，无需手动填写仓库地址。
