# DailyPulse · 每日全球热点 macOS 壁纸与屏保

> **零服务器成本 · 80×45 阳极氧化圆角像素画 · 每天自动随全球热点焕新**

[![下载 macOS 单包 .dmg](https://img.shields.io/badge/下载_macOS_通用版-.dmg_单包安装-E65F5C?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/seaskyx2/daily-pulse-mac/releases/latest)
[![在线像素日历展览馆](https://img.shields.io/badge/在线像素日历展览馆-GitHub_Pages-182740?style=for-the-badge)](https://seaskyx2.github.io/daily-pulse-mac/)
[![自建部署指南](https://img.shields.io/badge/Fork_自建指南-5_分钟上线-0D1522?style=for-the-badge)](GITHUB_SETUP_GUIDE.md)

<p align="center">
  <img src="https://github.com/seaskyx2/daily-pulse-mac/releases/download/daily-latest/preview.png" alt="DailyPulse 今日自动生成屏保预览" width="100%" />
</p>

每天北京时间 **07:17**，GitHub Actions 云端自动抓取全球科技与人文热点（Hacker News / Google Trends），经安全过滤与 AI 美学策展，生成当日专属 **4K（3840×2160）80×45 阳极氧化圆角像素镶嵌画**；Mac 端单包应用自动静默拉取并永久归档每一天的作品，桌面壁纸与原生动态屏保同步焕然一新。

---

## 30 秒极简安装与使用（Mac 用户开箱即用）

无需命令行、无需配 Python、无需自己编译——**只需下载 1 个 `.dmg` 安装包**（Apple Silicon 与 Intel 通用，已内置屏保组件并默认绑定官方每日主题源）：

1. **下载安装包**：前往 [Releases 最新版本](https://github.com/seaskyx2/daily-pulse-mac/releases/latest) 下载 **`DailyPulse-macOS-Universal.dmg`**。
2. **拖入应用程序**：双击打开 `.dmg`，将 **`DailyPulse.app`** 拖进 **Applications（应用程序）** 文件夹。
3. **首次打开放行（因未购买 Apple 开发者公证签名）**：
   - 如双击打开时系统提示“无法验证开发者 / 已损坏”，在「终端」复制执行下面这一行命令即可放行并启动：
     ```bash
     xattr -dr com.apple.quarantine /Applications/DailyPulse.app && open /Applications/DailyPulse.app
     ```
4. **启用屏保与开机自启**：
   - 启动后屏幕右上角菜单栏出现 **`✦`** 图标，后台会自动拉取今日 4K 壁纸并**静默把内置 `DailyPulse.saver` 装入你的个人屏保目录**；
   - 打开 **系统设置 → 墙纸 → 屏幕保护程序 → 其他**（macOS 13–15 为 **系统设置 → 屏幕保护程序 → 其他**），选中 **DailyPulse**（或在菜单栏 `✦ → ⚙` 直接点「更新内置屏保并打开屏保设置」，程序会自动按当前 macOS 版本直达对应设置页）；
   - 在 `✦ → ⚙` 打开 **「开机登录自动启动」**，之后每天掀开电脑自动更新。

---

## 核心特性与设计逻辑

| 模块 | 设计与实现 |
| :--- | :--- |
| **菜单栏高定画廊 (`DailyPulse.app`)** | SwiftUI 暗色磨砂悬浮面板，提供 **月历档案**、**我的收藏 `♡`**、**`一直用` 锁定**（锁定后后台照常每日存档新图，不打扰当前桌面）、**一键切回历史任意天**。 |
| **原生 4 幕动态装置屏保 (`DailyPulse.saver`)** | 内嵌于 `.app` 内部，采用大留白暗调展墙空间与 14 秒/幕舒缓 4 幕轮播（机械翻牌时刻 → 居中图腾登场 → 大字宋体诗意独白 → 挂墙 80×45 像素画框，配安静角落时钟）；通过按 UID 隔离的共享目录离线读取，零启动白屏。 |
| **三重自动同步 + 永久不丢旧图** | 启动时、Mac 休眠唤醒 10 秒后、以及每 2 小时自动检查 `manifest.json`（HTTPS 白名单 + SHA-256 严格校验）；历史壁纸与 `theme.json` 永久归档于 `~/Library/Application Support/DailyPulse/archive/YYYY-MM-DD/`。 |
| **10 款场景 + 冷却防重与每日变奏** | 内置 `prism_cipher`（密文色散）、`fuji_dawn`（绯霞富士）、`golden_astrolabe`（时间星盘）、`neural_lattice`（智核晶格）、`orbital_horizon`（深空弧光）、`aurora_magnetosphere`（极光磁幕）、`quantum_vault`（量子晶盾）、`tidal_cycle`（潮汐波律）、`monolith_vigil`（静默纪念碑）、`silicon_wafer`（光刻晶圆），并兼容 30 款 `11×11` 图腾母版；内置 **5 天场景冷却防重** 与 **4 套克制氛围调色盘 / 水平镜像 / 微星确定性每日变奏**，天天呈现不重样构图。 |
| **云端永久归档 & 在线日历馆** | 按月发布至 `archive-YYYY-MM` Release（永不覆盖历史日期）并更新 `daily-latest`；同步刷新仓库 `archive/`、`docs/data/` 与 [GitHub Pages 在线展览馆](https://seaskyx2.github.io/daily-pulse-mac/)。 |
| **免费 AI 策展 + 零 Key 兜底** | 云端优先调用免费 **NVIDIA NIM**（`z-ai/glm-5.3-flash` → `minimaxai/minimax-m3.1-flash` → `nvidia/nemotron-3.5-lightning-30b-a3b` 三级主备链），同时兼容 `GEMINI_API_KEY` / `OPENAI_API_KEY` 与纯本地词边界语义引擎。 |

---

## 高定 80×45 视觉标杆样片 (`references/`)

| 《密文色散》`prism_cipher` | 《绯霞富士》`fuji_dawn` | 《时间星盘》`golden_astrolabe` |
| :---: | :---: | :---: |
| ![密文色散](references/mosaic-prism-cipher.png) | ![绯霞富士](references/mosaic-hokusai-dawn.png) | ![时间星盘](references/mosaic-golden-astrolabe.png) |

---

## 从源码自建 / Fork 专属每日频道

如果你想拥有自己的独立仓库、自定义 AI Key 或修改场景库，5 分钟即可完成部署，详见 [**GITHUB_SETUP_GUIDE.md**](GITHUB_SETUP_GUIDE.md)。

<!-- DAILYPULSE:GALLERY:START -->
## 最近 7 天全球热点与像素日历档案

| 日期 | 主题作品 | 今日热点出处 | 4K 壁纸 / 屏保预览 |
| :--- | :--- | :--- | :--- |
| `2026-12-27` | **烛影长桥** | [UK scientists use worm-neural-network to control robotic arm for precise manipulation](https://www.lesswrong.com/posts/iq55dAWX7m2EYP6SZ/is-buffer-overflow-detection-already-clean-in-qwen3-32b) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-27-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-27-preview.png) |
| `2026-12-26` | **烛影长夜** | [Astronauts conduct Christmas Eve spacewalk to repair ISS](https://www.washingtonpost.com/world/2026/12/24/astronauts-conduct-christmas-eve-spacewalk-repair-iss/) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-26-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-26-preview.png) |
| `2026-12-25` | **砚雪** | [Open-source AI backers are organizing for a Washington fight](https://www.semafor.com/article/12/23/2026/open-source-ai-backers-are-organizing-for-a-washington-fight) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-25-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-25-preview.png) |
| `2026-12-24` | **汀洲踏雪** | [A Sonnet for Another Machine](https://openai.com/index/surprising-agent-behavior-in-eim1/) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-24-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-24-preview.png) |
| `2026-12-23` | **晨钟逾雪** | [SpaceX Starship caught by launch tower arms after sixteenth flight](https://www.space.com/news/live/spacex-starship-flight-16-live-updates-december-22-2026-starship-launch-double-landing-attempt) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-23-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-23-preview.png) |
| `2026-12-22` | **星渡寒桥** | [Opus 5.6 can't write a tokenizer](https://claude.ai/share/0d902ed2-54a7-4197-9558-4317fb8ca8b1) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-22-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-22-preview.png) |
| `2026-12-21` | **玄武雪晓** | [Japan's smartphone act at one year: app fees fall, 4% switched browser or search](https://tokyobrief.com/articles/japan-smartphone-act-one-year-app-fees-choice-screens) (Hacker News) | [4K 壁纸](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-21-wallpaper.png) · [屏保预览](https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-21-preview.png) |

> 在线日历展览馆：`https://seaskyx2.github.io/daily-pulse-mac/`
<!-- DAILYPULSE:GALLERY:END -->
