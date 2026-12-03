# DailyPulse — 每日全球热点 macOS 壁纸与配套屏保自动更新系统

**零服务器成本**、以 GitHub 为完整载体的每日主题分发系统：
- **云端（GitHub Actions `ubuntu-latest`）**：每天北京时间早 8:00 自动搜集全球最热话题（Hacker News / Google Trends / Wikimedia），经 LLM 安全过滤（跳过负面灾难）与美学策划后，生成当天专属高清壁纸与 `theme.json`，发布到 GitHub Releases 并刷新 `manifest.json`。
- **Mac 客户端（一次安装，永久自动同步）**：由纯 Swift 编写的**菜单栏常驻小工具（`DailyPulse.app`）** + **数据驱动型原生屏保引擎（`DailyPulse.saver`）**组成。客户端定时拉取最新主题、校验 SHA-256、静默更换全屏桌面壁纸，并将素材镜像至 `/Users/Shared/DailyPulse/current/` 供离线屏保引擎无缝读取。

## 核心亮点

1. **代码与内容彻底分离**：用户只安装一次客户端，日常更新只下发几 MB 壁纸 + JSON，无需重新编译或重装 `.saver`。
2. **零配置也能跑**：配置 `GEMINI_API_KEY`（或 `OPENAI_API_KEY`）即可启用 AI 选题与生图；即使不配 Key，也内置了高颜值过程化几何极光壁纸生成兜底，确保流水线零报错跑通。
3. **绕开 macOS 屏保沙盒坑**：屏保本身完全离线读取 `/Users/Shared/DailyPulse/current/`，零启动白屏、零网络超时。
4. **60 天不断档保活**：每天提交极小的 `manifest.json` 变更，既不膨胀仓库体积，又永久避免公开仓库定时任务被自动暂停。

## 5 分钟上线指南

详见 [GITHUB_SETUP_GUIDE.md](GITHUB_SETUP_GUIDE.md)。

## 内置 30 款大师级圆角像素图腾母版库 (`cloud/totem_library.py`)

涵盖 6 大领域（安全与密码、科技与算力、财经与价值、太空与探索、人文与纪念、自然与盛会），每款母版均基于严格的 `11×11` 对称几何网格、专属高定三色色板与唯一 1 颗呼吸点睛像素（`@`）手工校准：
- 配置 `GEMINI_API_KEY` / `OPENAI_API_KEY` 时：大模型从 30 款母版中精准挑选最契合当日全球热点的图腾，并撰写专属美术馆微铭文；
- 未配置任何 API Key 时：内置语义关键词引擎自动匹配热点词条并渲染 4K 无损圆角像素壁纸，**100% 零翻车、零生图费用**。
- 可随时指定母版测试：`python3 cloud/generate_daily_theme.py --totem-id hourglass_friend`

<!-- DAILYPULSE:GALLERY:START -->
## 最近 7 天全球热点与像素日历档案

| 日期 | 主题作品 | 今日热点出处 | 4K 壁纸 / 屏保预览 |
| :--- | :--- | :--- | :--- |
| `2026-12-04` | **后量子跃迁 · 2027 新防线** | [Cloudflare will be fully post-quantum in 2027](https://blog.cloudflare.com/project-quantum-leap/) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-04-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-04-preview.png) |

> 在线日历展览馆：`https://seaskyx2.github.io/daily-pulse-mac/`
<!-- DAILYPULSE:GALLERY:END -->
