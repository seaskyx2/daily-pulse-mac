# DailyPulse · Antigravity 接手任务书 (Handoff Specification)

> 本工作区已为你准备好完整的云端代码、Mac 客户端代码、GitHub Actions 流水线、视觉参考样片与交互式预览。你可以直接基于本目录继续开发、在 macOS 上编译测试，并推送到 GitHub 上线。

---

## 1. 核心目标（我们要做什么）

打造一个 **零服务器成本、以 GitHub 为载体** 的每日 macOS 壁纸与配套屏保自动更新服务：
1. **云端每日定时任务（GitHub Actions `cron`）**：
   - 每天定时抓取全球最热话题（Hacker News、Google Trends、Wikipedia Top 等）。
   - 经过审美安全过滤（跳过恶性灾难与血腥新闻；重大人物逝世用典雅纪念隐喻），由 LLM（Gemini / OpenAI）提炼今日主题。
   - **视觉引擎**：生成 **80×45 全画幅阳极氧化圆角像素砖镶嵌画（Haute Rounded Pixel-Tile Mosaic）**（参见 `references/*.png` 与 `preview/mosaic_studio.html`）。
   - 输出 `wallpaper.png`（4K `3840×2160`）与 `theme.json`，发布至固定标签 `daily-latest` 的 GitHub Release，并自动提交更新主分支的 `manifest.json`（既供客户端检查更新，又可永久防止公开仓库定时任务 60 天闲置停用）。
2. **Mac 客户端（用户只需安装一次）**：
   - `DailyPulse.app`（`client/MenuBarApp/`）：轻量菜单栏常驻应用，后台定时轮询 `manifest.json`，校验 SHA-256 后自动下载壁纸并调用 `NSWorkspace.shared.setDesktopImageURL` 更新所有屏幕壁纸，同时把 `theme.json` 与 `wallpaper.png` 镜像到 `/Users/Shared/DailyPulse/current/`。
   - `DailyPulse.saver`（`client/ScreenSaver/`）：纯原生 Swift 离线屏保引擎，绕开 macOS 屏保沙盒网络限制，直接读取 `/Users/Shared/DailyPulse/current/`，以同款圆角像素砖实时渲染顶部时钟、微光动效与底部极简铭文。

---

## 2. 已确认的极致审美规范（务必严格遵守）

请先查看 `references/` 下的 3 张高定成片与 `preview/mosaic_studio.html`：
1. **80×45 物理格栅（16:9 整数对齐）**：
   - `3840×2160` 下步长 `pitch = 48px`，砖缝 `gap = 8px`（约 16%），砖宽 `tile = 40px`，圆角 `radius = 24%`（约 `10px`）。
   - 每一颗像素都是带**微立体阳极氧化渐变**（顶部提亮 +13%、底部压暗 -14%、1px 半透明顶缘高光）的独立物理按键，暗部背景也由同格栅的深色砖铺满。
2. **高定色阶与构图留白**：
   - 使用低饱和、克制的高定色阶（例如《密文色散》的黑曜石 + 7 重光谱、《绯霞富士》的浮世普鲁士蓝 + 朱砂晨波、《时间星盘》的古铜浑仪 + 复利金阶）。
   - **顶部第 3–9 行居中必须保持暗调留白**，留给屏保状态的圆角像素时钟（`02:18`）；**底部第 41–44 行**留给半透明胶囊铭文。
   - 严禁廉价霓虹发光、严禁乱码文字、严禁把主题强行画成写实人像。

---

## 3. 当前目录结构与完成度

```text
.
├── ANTIGRAVITY_HANDOFF.md          # 本任务接手文档
├── AGENTS.md                       # AI 编程助手简明指令
├── README.md / GITHUB_SETUP_GUIDE.md
├── .github/workflows/
│   ├── daily-theme.yml             # [已完成] 每日 00:00 UTC 抓取热点并发布 daily-latest Release
│   └── build-client.yml            # [已完成] macos-latest 自动编译 Universal .app & .saver
├── cloud/
│   ├── requirements.txt
│   ├── totem_library.py            # [已完成] 30 款 11x11 极简圆角像素图腾母版库
│   ├── mosaic_board_scenes.py      # [已完成] 80x45 全画幅高定镶嵌画渲染引擎与 3 个标杆场景
│   └── generate_daily_theme.py     # [待升级] 目前默认调用 11x11 图腾渲染，待升级为优先输出 80x45 全画幅镶嵌画
├── client/
│   ├── Shared/DailyPulseStore.swift      # [已完成] manifest 解析、SHA-256 校验、/Users/Shared 镜像与回退
│   ├── MenuBarApp/DailyPulseApp.swift    # [已完成] 菜单栏驻留同步器与壁纸切换
│   └── ScreenSaver/DailyPulseSaverView.swift # [待增强] 目前渲染 11x11 图腾，待升级为支持 80x45 整板动态微光渲染
├── preview/
│   ├── index.html                  # 30 款 11x11 母版预览馆
│   └── mosaic_studio.html          # 80x45 全画幅动态画廊（含用户最新 Canvas 调整）
├── references/                     # 3 张 2560x1440 超采样高定渲染参考图
├── build_client.sh / install_client.sh / upload_to_github.sh
└── manifest.json                   # 初始清单示例
```

---

## 4. 建议 Antigravity 接下来执行的 5 步工作

1. **升级云端 80×45 每日主题生成引擎（`cloud/generate_daily_theme.py` + `cloud/mosaic_board_scenes.py`）**：
   - 把 `mosaic_board_scenes.py` 的 `80×45` 渲染器接入 `generate_daily_theme.py` 作为默认高定壁纸引擎（`3840×2160` 2×超采样输出 `wallpaper.png`）。
   - 扩充 `80×45` 场景库（如科技芯片、深空望远镜、极光地磁、海浪金融周期等 10–15 个模块化程序化场景），并支持 LLM 通过 JSON 参数化控制主色板、主题构图模板、铭文与点睛像素位置；同时把 `80×45` 轻量化网格数据（或压缩后的色块数组）写入 `theme.json` 供屏保做动态微光闪烁。
2. **增强 Mac 原生屏保动效（`client/ScreenSaver/DailyPulseSaverView.swift`）**：
   - 当 `theme.json` 包含 80×45 网格数据时，直接用 CoreGraphics/Metal-friendly 层级渲染整块 80×45 机械像素板：顶部第 3–9 行嵌入实时同步的圆角像素时钟，亮色砖块叠加柔和的正弦呼吸闪烁，底部渲染无边框高定胶囊铭文。
3. **在 macOS 上实测编译与运行（`./build_client.sh` & `./install_client.sh`）**：
   - 当前所有 `.swift` 代码是在 Linux 沙盒生成并通过语法检查的，**尚未在真实 macOS Xcode SDK 下跑过 `swiftc` 编译**。请你在 Mac 上运行 `./build_client.sh`，修复可能出现的 Swift 类型/API 小细节，确保 `DailyPulse.app` 和 `DailyPulse.saver`（Universal `arm64 + x86_64`）零警告编译通过，并在「系统设置 → 屏幕保护程序」实机预览。
4. **增强客户端产品体验（可选进阶）**：
   - 为 `DailyPulse.app` 增加「开机自启（`SMAppService`）」开关、壁纸缓存防 macOS 缓存不刷新机制（每次同步生成带日期后缀的文件名再切换）、以及历史 7 天主题浏览。
5. **推送 GitHub 并跑通线上首秀**：
   - 协助用户创建公开仓库并推送（确保 Token 带 `repo` + `workflow` 权限）。
   - 引导用户在仓库 Secrets 配置 `GEMINI_API_KEY`（或 `OPENAI_API_KEY`），手动触发 `Daily Global Theme Generator` 和 `Build macOS Client` 两个 workflow 验证全链路跑通。
