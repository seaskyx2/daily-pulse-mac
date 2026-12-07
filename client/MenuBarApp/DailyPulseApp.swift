import Cocoa
import ServiceManagement
import SwiftUI

private final class CancellableDownloadHandle {
    private let lock = NSLock()
    private var currentTask: URLSessionDataTask?
    private var cancelled = false

    func setTask(_ task: URLSessionDataTask?) {
        lock.lock()
        let shouldCancel = cancelled
        currentTask = task
        lock.unlock()
        if shouldCancel {
            task?.cancel()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = currentTask
        lock.unlock()
        task?.cancel()
    }
}

private final class DailyPulseSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if DailyPulseViewModel.isAllowedDownloadURL(request.url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}

final class DailyPulseViewModel: ObservableObject {
    @Published var state: DailyAppState
    @Published var entries: [DailyArchiveEntry] = []
    @Published var archivedCount: Int = 0
    @Published var selectedDate: String = ""
    @Published var displayedMonth: Date = Date()
    @Published var isSyncing: Bool = false
    @Published var isDownloadingDay: String? = nil
    @Published var statusMessage: String = "准备就绪"
    @Published var previewImage: NSImage? = nil
    @Published var screensaverInstalled: Bool = DailyPulseStore.isScreensaverUpToDate()
    @Published var launchAtLoginEnabled: Bool = false
    @Published var launchRequiresApproval: Bool = false

    private var syncTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private let sessionDelegate = DailyPulseSessionDelegate()
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 20
        return URLSession(configuration: cfg, delegate: sessionDelegate, delegateQueue: nil)
    }()

    private let ioQueue = DispatchQueue(label: "com.dailypulse.io", qos: .userInitiated)
    private var syncGeneration: Int = 0
    private var applyGeneration: Int = 0
    private var manifestTask: URLSessionDataTask?
    private var indexTask: URLSessionDataTask?
    private var syncDownloadHandle: CancellableDownloadHandle?
    private var applyHandle: CancellableDownloadHandle?
    private var isInstallingScreensaver: Bool = false
    private var didAlignInitialMonth: Bool = false

    private static let gregorian: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        return cal
    }()

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = DailyPulseViewModel.gregorian
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = DailyPulseViewModel.gregorian
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func isAllowedDownloadURL(_ url: URL?) -> Bool {
        guard let url = url,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "raw.githubusercontent.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    static func isValidSha256Hex(_ hex: String?) -> Bool {
        guard let hex = hex, hex.count == 64 else { return false }
        return hex.unicodeScalars.allSatisfy {
            ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") || ($0 >= "A" && $0 <= "F")
        }
    }

    init() {
        self.state = DailyPulseStore.loadState()
        _ = self.session
        refreshLaunchAtLoginStatus()
        if !DailyPulseStore.isScreensaverUpToDate(), DailyPulseStore.embeddedScreensaverURL() != nil {
            runScreensaverInstall(openSettings: false, userInitiated: false)
        }
        loadLocalCatalog(alignMonth: true)
        setupTriggers()
        syncNow(userInitiated: false)
    }

    deinit {
        syncTimer?.invalidate()
        manifestTask?.cancel()
        indexTask?.cancel()
        syncDownloadHandle?.cancel()
        applyHandle?.cancel()
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    var selectedEntry: DailyArchiveEntry? {
        entries.first { $0.date == selectedDate } ?? entries.first
    }

    var favoriteEntries: [DailyArchiveEntry] {
        entries.filter { state.favorites.contains($0.date) || state.pinnedDate == $0.date }
    }

    var statusPillText: String {
        if let pin = state.pinnedDate {
            return "已锁定 \(pin.replacingOccurrences(of: "-", with: "."))"
        }
        return state.autoUpdateDaily ? "每日自动" : "手动模式"
    }

    func refreshLaunchAtLoginStatus() {
        let st = SMAppService.mainApp.status
        launchAtLoginEnabled = (st == .enabled)
        launchRequiresApproval = (st == .requiresApproval)
    }

    func loadLocalCatalog(alignMonth: Bool = false) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            var map: [String: DailyArchiveEntry] = [:]
            for e in DailyPulseStore.loadArchivedEntriesFromDisk() where DailyPulseStore.isValidDateKey(e.date) {
                map[e.date] = e
            }
            if let idx = DailyPulseStore.loadArchiveIndex() {
                for e in idx.entries where DailyPulseStore.isValidDateKey(e.date) {
                    if let existing = map[e.date] {
                        map[e.date] = existing.merged(preferringRemote: e)
                    } else {
                        map[e.date] = e
                    }
                }
            }
            let sorted = map.values.sorted { $0.date > $1.date }
            let count = DailyPulseStore.archivedDates().count

            DispatchQueue.main.async {
                self.entries = sorted
                self.archivedCount = count
                if self.selectedDate.isEmpty || !map.keys.contains(self.selectedDate) {
                    self.selectedDate = self.state.pinnedDate ?? self.state.activeDate ?? sorted.first?.date ?? ""
                }
                if (alignMonth || !self.didAlignInitialMonth),
                   let sel = self.selectedEntry,
                   let d = Self.dayFormatter.date(from: sel.date) {
                    self.displayedMonth = d
                    self.didAlignInitialMonth = true
                }
                self.refreshPreviewImage()
            }
        }
    }

    func selectDate(_ date: String) {
        guard DailyPulseStore.isValidDateKey(date) else { return }
        selectedDate = date
        refreshPreviewImage()
    }

    func refreshPreviewImage() {
        guard let entry = selectedEntry else {
            previewImage = nil
            return
        }
        let targetDate = entry.date
        if let localWP = DailyPulseStore.wallpaperURL(for: targetDate),
           FileManager.default.fileExists(atPath: localWP.path) {
            ioQueue.async { [weak self] in
                guard let self = self, let img = NSImage(contentsOf: localWP) else { return }
                DispatchQueue.main.async {
                    if self.selectedDate == targetDate {
                        self.previewImage = img
                    }
                }
            }
            return
        }

        previewImage = nil
        let remoteStr = entry.preview_url ?? entry.wallpaper_url
        guard let urlStr = remoteStr,
              let url = URL(string: urlStr),
              Self.isAllowedDownloadURL(url) else {
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data = data,
                  data.count <= 25 * 1024 * 1024,
                  let img = NSImage(data: data) else {
                return
            }
            DispatchQueue.main.async {
                if self.selectedDate == targetDate {
                    self.previewImage = img
                }
            }
        }.resume()
    }

    func toggleFavorite(_ date: String) {
        guard DailyPulseStore.isValidDateKey(date) else { return }
        if let idx = state.favorites.firstIndex(of: date) {
            state.favorites.remove(at: idx)
        } else {
            state.favorites.append(date)
        }
        DailyPulseStore.saveState(state)
    }

    func togglePin(_ date: String) {
        guard DailyPulseStore.isValidDateKey(date) else { return }
        if state.pinnedDate == date {
            state.pinnedDate = nil
            statusMessage = "已解除锁定，恢复每日自动"
            DailyPulseStore.saveState(state)
            syncNow(userInitiated: false)
        } else if state.activeDate == date && isLocalDayCompleteByDate(date) {
            state.pinnedDate = date
            statusMessage = "已锁定一直使用 \(date)"
            DailyPulseStore.saveState(state)
        } else {
            applyEntry(date: date, pinOnSuccess: true, updateStatus: "已锁定一直使用 \(date)")
        }
    }

    func applyEntry(date: String, pinOnSuccess: Bool = false, updateStatus: String? = nil) {
        guard let entry = entries.first(where: { $0.date == date }) else { return }
        applyGeneration += 1
        let gen = applyGeneration
        applyHandle?.cancel()
        applyHandle = nil
        isDownloadingDay = nil

        if isLocalDayComplete(entry) {
            _ = activateDay(date: date, pinOnSuccess: pinOnSuccess, updateStatus: updateStatus ?? "已设为当前主题 (\(date))")
            return
        }

        isDownloadingDay = date
        statusMessage = "正在拉取 \(date) 高清素材..."
        applyHandle = downloadAndArchive(entry: entry) { [weak self] result in
            guard let self = self, gen == self.applyGeneration else { return }
            self.isDownloadingDay = nil
            switch result {
            case .success:
                self.loadLocalCatalog(alignMonth: false)
                _ = self.activateDay(
                    date: date,
                    pinOnSuccess: pinOnSuccess,
                    updateStatus: updateStatus ?? "已下载并应用 \(date)"
                )
            case .failure(let err):
                self.statusMessage = "拉取失败：\(err.localizedDescription)"
            }
        }
    }

    @discardableResult
    private func activateDay(date: String, pinOnSuccess: Bool = false, updateStatus: String) -> Bool {
        let localSha = DailyPulseStore.loadArchivedTheme(date: date)?.wallpaper_sha256
        guard let wpURL = DailyPulseStore.prepareDesktopWallpaperURL(for: date, sha256: localSha),
              FileManager.default.fileExists(atPath: wpURL.path) else {
            statusMessage = "本地壁纸文件不存在"
            return false
        }

        var wallError: Error?
        for screen in NSScreen.screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(wpURL, for: screen, options: [:])
            } catch {
                wallError = error
            }
        }
        if let wallError = wallError {
            statusMessage = "桌面壁纸切换失败：\(wallError.localizedDescription)"
            return false
        }
        DailyPulseStore.cleanupStaleWallpaperVariants(for: date, keeping: wpURL)

        if state.syncScreensaver {
            do {
                try DailyPulseStore.activateForSaver(date: date, prefs: state.saverPrefs)
            } catch {
                statusMessage = "壁纸已更新，但屏保同步失败：\(error.localizedDescription)"
                return false
            }
        }

        state.activeDate = date
        if pinOnSuccess {
            state.pinnedDate = date
        }
        DailyPulseStore.saveState(state)
        statusMessage = updateStatus
        refreshPreviewImage()
        return true
    }

    private func isLocalDayCompleteByDate(_ date: String) -> Bool {
        guard let entry = entries.first(where: { $0.date == date }) else {
            return DailyPulseStore.isDayArchived(date)
        }
        return isLocalDayComplete(entry)
    }

    private func isLocalDayComplete(_ entry: DailyArchiveEntry) -> Bool {
        guard DailyPulseStore.isDayArchived(entry.date),
              let local = DailyPulseStore.loadArchivedTheme(date: entry.date) else {
            return false
        }
        if let remoteSha = entry.wallpaper_sha256, !remoteSha.isEmpty {
            if local.wallpaper_sha256?.lowercased() != remoteSha.lowercased() {
                return false
            }
        }
        if entry.render_mode == "mosaic_80x45" && local.mosaic_board == nil {
            return false
        }
        if let rSha = entry.theme_sha256, !rSha.isEmpty {
            if let thURL = DailyPulseStore.themeURL(for: entry.date),
               let rawData = try? Data(contentsOf: thURL) {
                // Note: saveArchivedDay re-encodes DailyTheme, so compare semantic fields directly
                _ = rawData
            }
        }
        if let rad = entry.art_direction, local.art_direction != rad {
            return false
        }
        if let rSpec = entry.scene_spec, local.scene_spec != rSpec {
            return false
        }
        if !entry.topic_title_zh.isEmpty && local.topic_title_zh != entry.topic_title_zh {
            return false
        }
        if !entry.summary_zh.isEmpty && local.summary_zh != entry.summary_zh {
            return false
        }
        if let rev = entry.event_zh, !rev.isEmpty, local.event_zh != rev {
            return false
        }
        return true
    }

    func updateSaverPrefs(_ mutate: (inout SaverPrefs) -> Void) {
        mutate(&state.saverPrefs)
        DailyPulseStore.saveState(state)
        do {
            try DailyPulseStore.syncSaverPrefs(state.saverPrefs)
        } catch {
            statusMessage = "屏保设置同步失败：\(error.localizedDescription)"
        }
    }

    func setAutoUpdateDaily(_ enabled: Bool) {
        state.autoUpdateDaily = enabled
        DailyPulseStore.saveState(state)
        if enabled && state.pinnedDate == nil {
            syncNow(userInitiated: false)
        }
    }

    func setSyncScreensaver(_ enabled: Bool) {
        state.syncScreensaver = enabled
        DailyPulseStore.saveState(state)
        if enabled, let active = state.activeDate, DailyPulseStore.isDayArchived(active) {
            do {
                try DailyPulseStore.activateForSaver(date: active, prefs: state.saverPrefs)
            } catch {
                statusMessage = "屏保同步失败：\(error.localizedDescription)"
            }
        }
    }

    func setGithubRepo(_ raw: String) {
        guard let normalized = DailyPulseStore.normalizeRepoSlug(raw) else {
            statusMessage = "仓库格式无效，请输入 用户名/仓库名"
            return
        }
        if normalized != state.githubRepo {
            DailyPulseStore.clearArchiveIndexCache()
            state.githubRepo = normalized
            DailyPulseStore.saveState(state)
            loadLocalCatalog(alignMonth: true)
        }
        syncNow(userInitiated: true)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            if launchRequiresApproval {
                statusMessage = "请在「系统设置 → 登录项」允许 DailyPulse"
                SMAppService.openSystemSettingsLoginItems()
            } else {
                statusMessage = launchAtLoginEnabled ? "已开启登录自动启动" : "已关闭登录自动启动"
            }
        } catch {
            refreshLaunchAtLoginStatus()
            statusMessage = "自启动设置失败：请确保 DailyPulse.app 位于 /Applications"
        }
    }

    func installScreensaverAndOpenSettings(openSettings: Bool) {
        runScreensaverInstall(openSettings: openSettings, userInitiated: true)
    }

    private func terminateScreensaverHosts() {
        for proc in ["legacyScreenSaver", "legacyScreenSaver-x86_64", "WallpaperLegacyExtension"] {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            task.arguments = [proc]
            task.standardOutput = Pipe()
            task.standardError = Pipe()
            try? task.run()
            task.waitUntilExit()
        }
    }

    private func screensaverSettingsDestination() -> (url: URL, mergedInWallpaper: Bool)? {
        let fm = FileManager.default
        if fm.fileExists(atPath: "/System/Library/ExtensionKit/Extensions/ScreenSaver.appex"),
           let url = URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension") {
            return (url, false)
        }
        if fm.fileExists(atPath: "/System/Library/ExtensionKit/Extensions/Wallpaper.appex"),
           let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            return (url, true)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.desktopscreeneffect?ScreenSaverPref") {
            return (url, false)
        }
        return nil
    }

    @discardableResult
    private func openScreensaverSettings() -> Bool {
        guard let dest = screensaverSettingsDestination() else { return false }
        NSWorkspace.shared.open(dest.url)
        return dest.mergedInWallpaper
    }

    private func runScreensaverInstall(openSettings: Bool, userInitiated: Bool) {
        if userInitiated {
            statusMessage = "正在安装内置屏保..."
        }
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.isInstallingScreensaver {
                if openSettings {
                    DispatchQueue.main.async { _ = self.openScreensaverSettings() }
                }
                return
            }
            self.isInstallingScreensaver = true
            defer { self.isInstallingScreensaver = false }

            do {
                self.terminateScreensaverHosts()
                try DailyPulseStore.installEmbeddedScreensaver()
                self.terminateScreensaverHosts()

                DispatchQueue.main.async {
                    self.screensaverInstalled = DailyPulseStore.isScreensaverUpToDate()
                    if self.state.syncScreensaver,
                       let active = self.state.activeDate ?? self.entries.first?.date,
                       DailyPulseStore.isDayArchived(active) {
                        try? DailyPulseStore.activateForSaver(date: active, prefs: self.state.saverPrefs)
                    } else {
                        try? DailyPulseStore.syncSaverPrefs(self.state.saverPrefs)
                    }
                    let mergedInWallpaper = self.screensaverSettingsDestination()?.mergedInWallpaper ?? false
                    if userInitiated {
                        self.statusMessage = mergedInWallpaper
                            ? "已更新内置屏保，请在「墙纸 → 屏幕保护程序」选择 DailyPulse"
                            : "已更新内置屏保，请在「屏幕保护程序 → 其他」选择 DailyPulse"
                    }
                    if openSettings {
                        _ = self.openScreensaverSettings()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.screensaverInstalled = DailyPulseStore.isScreensaverUpToDate()
                    self.statusMessage = "屏保安装失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func openOnlineGallery() {
        guard DailyPulseStore.isValidRepoSlug(state.githubRepo) else { return }
        let parts = state.githubRepo.split(separator: "/").map(String.init)
        guard parts.count == 2,
              let url = URL(string: "https://\(parts[0]).github.io/\(parts[1])/") else { return }
        NSWorkspace.shared.open(url)
    }

    func openLocalArchiveFolder() {
        try? FileManager.default.createDirectory(at: DailyPulseStore.archiveRootDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(DailyPulseStore.archiveRootDir)
    }

    func openSourceURL(for entry: DailyArchiveEntry?) {
        guard let str = entry?.source_url,
              let url = URL(string: str),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Cloud Sync & Silent Archiving

    private func setupTriggers() {
        syncTimer?.invalidate()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 7200, repeats: true) { [weak self] _ in
            self?.syncNow(userInitiated: false)
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                self?.syncNow(userInitiated: false)
            }
        }
    }

    func syncNow(userInitiated: Bool) {
        if isSyncing && !userInitiated { return }

        guard let repo = DailyPulseStore.normalizeRepoSlug(state.githubRepo),
              repo != "your-username/daily-pulse-mac" else {
            statusMessage = entries.isEmpty ? "请先在 ⚙ 填入 GitHub 仓库源" : "本地日历模式（未绑定云端仓库）"
            return
        }
        guard let manifestURL = URL(string: "https://raw.githubusercontent.com/\(repo)/main/manifest.json"),
              Self.isAllowedDownloadURL(manifestURL) else {
            statusMessage = "仓库地址无效"
            return
        }

        syncGeneration += 1
        let gen = syncGeneration
        manifestTask?.cancel()
        indexTask?.cancel()
        syncDownloadHandle?.cancel()

        isSyncing = true
        statusMessage = "正在同步 GitHub 今日脉搏..."

        if let indexURL = URL(string: "https://raw.githubusercontent.com/\(repo)/main/archive/index.json"),
           Self.isAllowedDownloadURL(indexURL) {
            let idxTask = session.dataTask(with: indexURL) { [weak self] data, response, _ in
                guard let self = self,
                      let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let data = data,
                      data.count <= 2 * 1024 * 1024,
                      let idx = try? JSONDecoder().decode(DailyArchiveIndex.self, from: data) else {
                    return
                }
                DispatchQueue.main.async {
                    guard gen == self.syncGeneration else { return }
                    DailyPulseStore.saveArchiveIndex(idx)
                    self.loadLocalCatalog(alignMonth: false)
                }
            }
            indexTask = idxTask
            idxTask.resume()
        }

        let mTask = session.dataTask(with: manifestURL) { [weak self] data, response, err in
            guard let self = self else { return }
            if let err = err {
                if (err as NSError).code == NSURLErrorCancelled { return }
                DispatchQueue.main.async {
                    guard gen == self.syncGeneration else { return }
                    self.isSyncing = false
                    self.statusMessage = "同步失败：\(err.localizedDescription)"
                }
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                DispatchQueue.main.async {
                    guard gen == self.syncGeneration else { return }
                    self.isSyncing = false
                    self.statusMessage = "清单拉取失败 (HTTP \(http.statusCode))"
                }
                return
            }
            guard let data = data,
                  data.count <= 2 * 1024 * 1024,
                  let manifest = try? JSONDecoder().decode(DailyManifest.self, from: data),
                  DailyPulseStore.isValidDateKey(manifest.latest.date) else {
                DispatchQueue.main.async {
                    guard gen == self.syncGeneration else { return }
                    self.isSyncing = false
                    self.statusMessage = "manifest.json 解析失败"
                }
                return
            }

            let latest = manifest.latest
            let latestEntry = latest.asArchiveEntry()

            DispatchQueue.main.async { [weak self] in
                guard let self = self, gen == self.syncGeneration else { return }
                self.mergeRecentManifest(latest: latestEntry, recent: manifest.recent ?? [])
                self.state.lastSyncAt = Self.nowHHMM()
                DailyPulseStore.saveState(self.state)

                if self.isLocalDayComplete(latestEntry) {
                    self.isSyncing = false
                    if self.state.autoUpdateDaily && self.state.pinnedDate == nil && self.state.activeDate != latest.date {
                        self.selectedDate = latest.date
                        _ = self.activateDay(date: latest.date, updateStatus: "已同步今日：\(latest.date)")
                    } else {
                        self.statusMessage = "已是最新 (\(latest.date))"
                    }
                    return
                }

                self.syncDownloadHandle = self.downloadAndArchive(entry: latestEntry, fallbackTheme: latest) { [weak self] result in
                    guard let self = self, gen == self.syncGeneration else { return }
                    self.isSyncing = false
                    switch result {
                    case .success:
                        self.loadLocalCatalog(alignMonth: false)
                        if self.state.autoUpdateDaily && self.state.pinnedDate == nil {
                            self.selectedDate = latest.date
                            _ = self.activateDay(date: latest.date, updateStatus: "已更新今日主题：\(latest.date)")
                        } else {
                            if self.state.syncScreensaver && self.state.activeDate == latest.date {
                                try? DailyPulseStore.activateForSaver(date: latest.date, prefs: self.state.saverPrefs)
                            }
                            self.statusMessage = "已静默归档新主题 (\(latest.date))"
                        }
                    case .failure(let dlErr):
                        self.statusMessage = "归档失败：\(dlErr.localizedDescription)"
                    }
                }
            }
        }
        manifestTask = mTask
        mTask.resume()
    }

    private func mergeRecentManifest(latest: DailyArchiveEntry, recent: [DailyArchiveEntry]) {
        var map: [String: DailyArchiveEntry] = Dictionary(entries.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
        if DailyPulseStore.isValidDateKey(latest.date) {
            map[latest.date] = map[latest.date]?.merged(preferringRemote: latest) ?? latest
        }
        for r in recent where DailyPulseStore.isValidDateKey(r.date) {
            map[r.date] = map[r.date]?.merged(preferringRemote: r) ?? r
        }
        entries = map.values.sorted { $0.date > $1.date }
        if selectedDate.isEmpty {
            selectedDate = entries.first?.date ?? ""
            refreshPreviewImage()
        }
    }

    @discardableResult
    private func downloadAndArchive(
        entry: DailyArchiveEntry,
        fallbackTheme: DailyTheme? = nil,
        completion: @escaping (Result<Void, Error>) -> Void
    ) -> CancellableDownloadHandle? {
        func fail(_ code: Int, _ msg: String) {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "DailyPulse", code: code, userInfo: [NSLocalizedDescriptionKey: msg])))
            }
        }

        guard DailyPulseStore.isValidDateKey(entry.date) else {
            fail(10, "日期格式非法")
            return nil
        }
        guard let wpStr = entry.wallpaper_url,
              let wpURL = URL(string: wpStr),
              Self.isAllowedDownloadURL(wpURL) else {
            fail(1, "壁纸链接无效或不受信任")
            return nil
        }
        guard Self.isValidSha256Hex(entry.wallpaper_sha256), let expectedWPSha = entry.wallpaper_sha256 else {
            fail(3, "缺少有效的壁纸 SHA-256 校验值")
            return nil
        }

        let handle = CancellableDownloadHandle()
        let wpTask = session.dataTask(with: wpURL) { [weak self] wpData, wpResp, wpErr in
            guard let self = self else { return }
            if let wpErr = wpErr {
                if (wpErr as NSError).code != NSURLErrorCancelled {
                    DispatchQueue.main.async { completion(.failure(wpErr)) }
                }
                return
            }
            if let http = wpResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                fail(http.statusCode, "壁纸下载失败 (HTTP \(http.statusCode))")
                return
            }
            guard let wpData = wpData, !wpData.isEmpty, wpData.count <= 25 * 1024 * 1024 else {
                fail(2, "壁纸文件为空或超出大小限制")
                return
            }
            let actualWPSha = DailyPulseStore.sha256Hex(of: wpData)
            guard actualWPSha.lowercased() == expectedWPSha.lowercased() else {
                fail(4, "壁纸 SHA-256 校验未通过")
                return
            }
            guard NSImage(data: wpData) != nil else {
                fail(5, "下载内容不是有效图像")
                return
            }

            let finishWithTheme: (DailyTheme) -> Void = { theme in
                guard theme.date == entry.date, DailyPulseStore.isValidDateKey(theme.date) else {
                    fail(6, "theme.json 日期与清单不一致")
                    return
                }
                if entry.render_mode == "mosaic_80x45" && theme.mosaic_board == nil {
                    fail(7, "缺少 80×45 像素板数据，已取消残缺落盘")
                    return
                }
                do {
                    try DailyPulseStore.saveArchivedDay(theme: theme, wallpaperData: wpData)
                    DispatchQueue.main.async { completion(.success(())) }
                } catch {
                    DispatchQueue.main.async { completion(.failure(error)) }
                }
            }

            if let fb = fallbackTheme,
               (entry.render_mode != "mosaic_80x45" || fb.mosaic_board != nil) {
                finishWithTheme(fb)
                return
            }

            guard let tStr = entry.theme_url,
                  let tURL = URL(string: tStr),
                  Self.isAllowedDownloadURL(tURL) else {
                if let fb = fallbackTheme, entry.render_mode != "mosaic_80x45" {
                    finishWithTheme(fb)
                } else {
                    fail(8, "缺少受信任的 theme.json 地址")
                }
                return
            }

            let tTask = self.session.dataTask(with: tURL) { tData, tResp, tErr in
                if let tErr = tErr {
                    if (tErr as NSError).code != NSURLErrorCancelled {
                        DispatchQueue.main.async { completion(.failure(tErr)) }
                    }
                    return
                }
                if let http = tResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    fail(http.statusCode, "theme.json 下载失败 (HTTP \(http.statusCode))")
                    return
                }
                guard let tData = tData, !tData.isEmpty, tData.count <= 2 * 1024 * 1024 else {
                    fail(9, "theme.json 为空或超出大小限制")
                    return
                }
                if let expectedTSha = entry.theme_sha256, Self.isValidSha256Hex(expectedTSha) {
                    let actualTSha = DailyPulseStore.sha256Hex(of: tData)
                    if actualTSha.lowercased() != expectedTSha.lowercased() {
                        fail(11, "theme.json SHA-256 校验未通过")
                        return
                    }
                }
                guard let decoded = try? JSONDecoder().decode(DailyTheme.self, from: tData) else {
                    fail(12, "theme.json 解码失败")
                    return
                }
                finishWithTheme(decoded)
            }
            handle.setTask(tTask)
            tTask.resume()
        }
        handle.setTask(wpTask)
        wpTask.resume()
        return handle
    }

    private static func nowHHMM() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }

    func shiftDisplayedMonth(_ delta: Int) {
        if let next = Self.gregorian.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    func monthTitle() -> String {
        let f = DateFormatter()
        f.calendar = Self.gregorian
        f.dateFormat = "yyyy 年 M 月"
        return f.string(from: displayedMonth)
    }

    func calendarDaysForDisplayedMonth() -> [Int?] {
        let comps = Self.gregorian.dateComponents([.year, .month], from: displayedMonth)
        guard let firstOfMonth = Self.gregorian.date(from: comps),
              let range = Self.gregorian.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }
        let weekday = Self.gregorian.component(.weekday, from: firstOfMonth)
        let offset = (weekday + 5) % 7
        var cells: [Int?] = Array(repeating: nil, count: offset)
        for day in range {
            cells.append(day)
        }
        return cells
    }

    func dateString(forDay day: Int) -> String {
        let ym = Self.monthFormatter.string(from: displayedMonth)
        return String(format: "%@-%02d", ym, day)
    }
}

// MARK: - SwiftUI High-Craft Menu Bar Gallery UI

private enum GalleryTab: String, CaseIterable {
    case calendar = "日历档案"
    case favorites = "我的收藏"
}

struct DailyPulsePopoverView: View {
    @ObservedObject var vm: DailyPulseViewModel
    @State private var activeTab: GalleryTab = .calendar
    @State private var showSettings: Bool = false
    @State private var repoInput: String = ""
    @State private var showRepoEditor: Bool = false

    private let bgColor = Color(red: 0.043, green: 0.055, blue: 0.086)
    private let cardColor = Color(red: 0.070, green: 0.090, blue: 0.137)

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().background(Color.white.opacity(0.08))

            if showSettings {
                settingsView
            } else {
                galleryView
            }

            Divider().background(Color.white.opacity(0.08))
            bottomBar
        }
        .frame(width: 380, height: 560)
        .background(bgColor)
        .preferredColorScheme(.dark)
        .onAppear {
            repoInput = vm.state.githubRepo
            vm.screensaverInstalled = DailyPulseStore.isScreensaverUpToDate()
            vm.refreshLaunchAtLoginStatus()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(accentSwiftColor)
                    .frame(width: 10, height: 10)
                    .shadow(color: accentSwiftColor.opacity(0.55), radius: 4)
                Text("DailyPulse")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }

            Text(vm.statusPillText)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))

            Spacer()

            Button(action: { vm.syncNow(userInitiated: true) }) {
                Image(systemName: vm.isSyncing ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white.opacity(vm.isSyncing ? 0.45 : 0.82))
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .disabled(vm.isSyncing)
            .help("立即检查同步")

            Button(action: {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showSettings.toggle()
                }
            }) {
                Image(systemName: showSettings ? "xmark" : "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(showSettings ? accentSwiftColor : .white.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help(showSettings ? "返回画廊" : "偏好设置")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var galleryView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                featuredCard
                segmentedTabs
                if activeTab == .calendar {
                    calendarSection
                } else {
                    favoritesSection
                }
            }
            .padding(14)
        }
    }

    private var featuredCard: some View {
        let entry = vm.selectedEntry
        let isPinned = (entry != nil && vm.state.pinnedDate == entry?.date)
        let isFav = (entry != nil && vm.state.favorites.contains(entry!.date))
        let isActive = (entry != nil && vm.state.activeDate == entry?.date)

        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                if let img = vm.previewImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 196)
                        .clipped()
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(nsColor: NSColor.fromHex(entry?.palette.bg_hex ?? "#0B0F17")))
                        .frame(height: 196)
                        .overlay(
                            VStack(spacing: 8) {
                                Image(systemName: "square.grid.3x3.topleft.filled")
                                    .font(.system(size: 22))
                                    .foregroundColor(accentSwiftColor)
                                Text(entry?.topic_title_en ?? "等待同步今日主题")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.65))
                            }
                        )
                }

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry?.kicker ?? entry?.date ?? "DAILY PULSE")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(1.2)
                        .foregroundColor(accentSwiftColor)
                    Text(entry?.topic_title_zh ?? "尚无归档作品")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                }
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.10), lineWidth: 1))

            if let entry = entry {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.summary_zh)
                            .font(.system(size: 12.5))
                            .foregroundColor(.white.opacity(0.80))
                            .lineLimit(2)
                        if let ev = entry.event_zh?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !ev.isEmpty,
                           ev != entry.summary_zh {
                            Text("今日 · \(ev)")
                                .font(.system(size: 10.5))
                                .foregroundColor(.white.opacity(0.48))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if let src = entry.source_url,
                       let u = URL(string: src),
                       let scheme = u.scheme?.lowercased(),
                       (scheme == "https" || scheme == "http"),
                       u.host != nil {
                        Button(action: { vm.openSourceURL(for: entry) }) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 12.5))
                                .foregroundColor(.white.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                        .help(entry.headline_raw ?? "查看热点出处")
                    }
                }

                HStack(spacing: 8) {
                    Button(action: { vm.applyEntry(date: entry.date) }) {
                        HStack(spacing: 5) {
                            if vm.isDownloadingDay == entry.date {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: isActive ? "checkmark.circle.fill" : "desktopcomputer")
                                    .font(.system(size: 12.5))
                            }
                            Text(isActive ? "使用中" : "应用到桌面")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isActive ? Color.white.opacity(0.12) : accentSwiftColor)
                        )
                        .foregroundColor(isActive ? .white : .black)
                    }
                    .buttonStyle(.plain)

                    Button(action: { vm.togglePin(entry.date) }) {
                        HStack(spacing: 4) {
                            Image(systemName: isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5))
                            Text(isPinned ? "已锁定" : "一直用")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isPinned ? accentSwiftColor.opacity(0.22) : Color.white.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isPinned ? accentSwiftColor.opacity(0.8) : Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .foregroundColor(isPinned ? accentSwiftColor : .white.opacity(0.9))
                    }
                    .buttonStyle(.plain)

                    Button(action: { vm.toggleFavorite(entry.date) }) {
                        Image(systemName: isFav ? "heart.fill" : "heart")
                            .font(.system(size: 12.5))
                            .foregroundColor(isFav ? Color(red: 0.96, green: 0.36, blue: 0.42) : .white.opacity(0.75))
                            .frame(width: 34, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(cardColor))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var segmentedTabs: some View {
        HStack(spacing: 4) {
            ForEach(GalleryTab.allCases, id: \.self) { tab in
                Button(action: { activeTab = tab }) {
                    Text(tab.rawValue)
                        .font(.system(size: 12.5, weight: activeTab == tab ? .semibold : .regular))
                        .foregroundColor(activeTab == tab ? .white : .white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(activeTab == tab ? Color.white.opacity(0.11) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 9).fill(cardColor))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private var calendarSection: some View {
        let entryMap = Dictionary(vm.entries.map { ($0.date, $0) }, uniquingKeysWith: { _, new in new })
        let days = vm.calendarDaysForDisplayedMonth()
        let cols = Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)

        return VStack(spacing: 10) {
            HStack {
                Button(action: { vm.shiftDisplayedMonth(-1) }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)

                Spacer()
                Text(vm.monthTitle())
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Spacer()

                Button(action: { vm.shiftDisplayedMonth(1) }) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }

            HStack {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w)
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: cols, spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, dayOpt in
                    if let day = dayOpt {
                        let ds = vm.dateString(forDay: day)
                        let entry = entryMap[ds]
                        let isSel = (ds == vm.selectedDate)
                        let isFav = vm.state.favorites.contains(ds)
                        let dotColor = entry.map { Color(nsColor: NSColor.fromHex($0.palette.accent_hex)) } ?? .clear

                        Button(action: {
                            if entry != nil { vm.selectDate(ds) }
                        }) {
                            VStack(spacing: 2) {
                                Text("\(day)")
                                    .font(.system(size: 12.5, weight: entry != nil ? .medium : .regular))
                                    .foregroundColor(entry != nil ? .white : .white.opacity(0.28))
                                Circle()
                                    .fill(entry != nil ? dotColor : Color.clear)
                                    .frame(width: 5, height: 5)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isSel ? Color.white.opacity(0.14) : (entry != nil ? Color.white.opacity(0.04) : Color.clear))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(isSel ? accentSwiftColor : Color.clear, lineWidth: 1.2)
                            )
                            .overlay(alignment: .topTrailing) {
                                if isFav {
                                    Circle()
                                        .fill(Color(red: 0.96, green: 0.36, blue: 0.42))
                                        .frame(width: 4, height: 4)
                                        .padding(3)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(entry == nil)
                    } else {
                        Color.clear.frame(height: 32)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(cardColor))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var favoritesSection: some View {
        VStack(spacing: 8) {
            if vm.favoriteEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "heart")
                        .font(.system(size: 22))
                        .foregroundColor(.white.opacity(0.35))
                    Text("还没有收藏的作品")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.65))
                    Text("在上方作品卡点击 ♡ 或 📌 一直用，即可沉淀到此处")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(RoundedRectangle(cornerRadius: 14).fill(cardColor))
            } else {
                ForEach(vm.favoriteEntries) { item in
                    let isPinned = (vm.state.pinnedDate == item.date)
                    Button(action: { vm.selectDate(item.date) }) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(nsColor: NSColor.fromHex(item.palette.accent_hex)))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.topic_title_zh)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white)
                                Text(item.date + (isPinned ? " · 已锁定一直用" : ""))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(isPinned ? accentSwiftColor : .white.opacity(0.5))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5))
                                .foregroundColor(.white.opacity(0.4))
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(cardColor))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var settingsView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    toggleRow(
                        title: "每天自动更新为今日主题",
                        subtitle: "休眠唤醒与后台定期拉取新图并存档",
                        isOn: Binding(
                            get: { vm.state.autoUpdateDaily },
                            set: { vm.setAutoUpdateDaily($0) }
                        )
                    )
                    Divider().background(Color.white.opacity(0.06))
                    toggleRow(
                        title: "同步更新屏保画面",
                        subtitle: "切换桌面主题时同步刷新 DailyPulse 屏保",
                        isOn: Binding(
                            get: { vm.state.syncScreensaver },
                            set: { vm.setSyncScreensaver($0) }
                        )
                    )
                    Divider().background(Color.white.opacity(0.06))
                    toggleRow(
                        title: "屏保显示时钟与今日题签",
                        subtitle: "像素时钟 + Macintosh 风格逐字打印手稿与光标反选",
                        isOn: Binding(
                            get: { vm.state.saverPrefs.showClock && vm.state.saverPrefs.showCaption },
                            set: { v in
                                vm.updateSaverPrefs { p in
                                    p.showClock = v
                                    p.showCaption = v
                                }
                            }
                        )
                    )
                    Divider().background(Color.white.opacity(0.06))
                    toggleRow(
                        title: "全屏圆角像素场景灵动演绎",
                        subtitle: "60fps Metal 2.5D 镜头推拉漫游、方向色波流转与动态像素舞台",
                        isOn: Binding(
                            get: { vm.state.saverPrefs.enableShimmer },
                            set: { v in vm.updateSaverPrefs { $0.enableShimmer = v } }
                        )
                    )
                    Divider().background(Color.white.opacity(0.06))
                    toggleRow(
                        title: "开机登录自动启动",
                        subtitle: vm.launchRequiresApproval ? "需要在系统设置 → 登录项中允许" : "在系统登录后静默驻留菜单栏",
                        isOn: Binding(
                            get: { vm.launchAtLoginEnabled || vm.launchRequiresApproval },
                            set: { vm.setLaunchAtLogin($0) }
                        )
                    )
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(cardColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))

                VStack(spacing: 8) {
                    actionRow(icon: "sparkles.tv", title: vm.screensaverInstalled ? "更新内置屏保并打开屏保设置" : "一键安装内置屏保") {
                        vm.installScreensaverAndOpenSettings(openSettings: true)
                    }
                    actionRow(icon: "globe", title: "打开 GitHub 在线日历展览馆") {
                        vm.openOnlineGallery()
                    }
                    actionRow(icon: "folder", title: "打开本地永久图库文件夹") {
                        vm.openLocalArchiveFolder()
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Button(action: { showRepoEditor.toggle() }) {
                        HStack {
                            Text("GitHub 主题仓库源")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                            Text(vm.state.githubRepo)
                                .font(.system(size: 10.5))
                                .foregroundColor(.white.opacity(0.5))
                                .lineLimit(1)
                            Image(systemName: showRepoEditor ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10.5))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                    .buttonStyle(.plain)

                    if showRepoEditor {
                        HStack(spacing: 8) {
                            TextField("用户名/daily-pulse-mac", text: $repoInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5))
                            Button("保存") {
                                vm.setGithubRepo(repoInput)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(cardColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))

                Button(action: { NSApp.terminate(nil) }) {
                    Text("退出 DailyPulse")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Color(red: 0.96, green: 0.42, blue: 0.42))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.48))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func actionRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12.5))
                    .foregroundColor(accentSwiftColor)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(cardColor))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Text(vm.statusMessage)
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.55))
                .lineLimit(1)
            Spacer()
            if !vm.screensaverInstalled && DailyPulseStore.embeddedScreensaverURL() != nil {
                Button("启用屏保 →") {
                    vm.installScreensaverAndOpenSettings(openSettings: true)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(accentSwiftColor)
                .buttonStyle(.plain)
            } else {
                Text("已归档 \(vm.archivedCount) 天")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var accentSwiftColor: Color {
        let hex = vm.selectedEntry?.palette.accent_hex ?? "#E65F5C"
        return Color(nsColor: NSColor.fromHex(hex))
    }
}

final class DailyPulseAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var viewModel: DailyPulseViewModel!

    private static func makeMenuBarTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let pitch: CGFloat = 4.6
            let tile: CGFloat = 3.6
            let radius: CGFloat = 0.9
            let start = (18.0 - (3.0 * pitch - (pitch - tile))) * 0.5

            // 3x3 rounded pixel pulse diamond (4 cardinal tiles + subtle center core tile)
            let coords: [(Int, Int, CGFloat)] = [
                (1, 2, 1.0), // top
                (0, 1, 1.0), // left
                (2, 1, 1.0), // right
                (1, 0, 1.0), // bottom
                (1, 1, 0.42), // center punctum cue
            ]
            for (c, r, alpha) in coords {
                let x = start + CGFloat(c) * pitch
                let y = start + CGFloat(r) * pitch
                NSColor.black.withAlphaComponent(alpha).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: tile, height: tile), xRadius: radius, yRadius: radius).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel = DailyPulseViewModel()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = Self.makeMenuBarTemplateIcon()
            btn.imagePosition = .imageOnly
            btn.toolTip = "DailyPulse · 每日热点壁纸与屏保"
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }

        let hosting = NSHostingController(rootView: DailyPulsePopoverView(vm: viewModel))
        popover = NSPopover()
        popover.contentSize = NSSize(width: 380, height: 560)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hosting
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            viewModel.loadLocalCatalog(alignMonth: false)
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

@main
enum DailyPulseMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = DailyPulseAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
