import Cocoa
import CryptoKit
import Darwin
import Foundation
import os

public struct DailyPalette: Codable, Equatable {
    public let bg_hex: String
    public let fg_hex: String
    public let accent_hex: String

    public init(bg_hex: String, fg_hex: String, accent_hex: String) {
        self.bg_hex = bg_hex
        self.fg_hex = fg_hex
        self.accent_hex = accent_hex
    }
}

public struct DailySceneLayer: Codable, Equatable {
    public let type: String
    public let style: String?
    public let kind: String?
    public let mode: String?
    public let actor: String?
    public let density: String?
    public let intensity: String?
    public let horizon_row: Int?
    public let base_row: Int?
    public let peak_row: Int?
    public let top_row: Int?
    public let center_row: Int?
    public let min_row: Int?
    public let max_row: Int?
    public let apex_row: Int?
    public let row: Int?
    public let col: Int?
    public let main_col: Int?
    public let col_start: Int?
    public let col_end: Int?
    public let height: Int?
    public let max_height: Int?
    public let arch_height: Int?
    public let peaks: Int?
    public let waves: Int?
    public let count: Int?
    public let towers: Int?
    public let rings: Int?
    public let layers: Int?
    public let span: Int?
    public let lanes: Int?
    public let direction: Int?
    public let cx: Double?
    public let cy: Double?
    public let radius: Double?
    public let outer_radius: Double?
    public let curvature: Double?
    public let sun_offset: Double?
    public let snow_line: Double?
    public let density_num: Double?
    public let speed: Double?
    public let wave_speed: Double?
    public let pulse_speed: Double?
    public let spin_speed: Double?
    public let wind: Double?
    public let beacon: Bool?
    public let train: Bool?
    public let core_glow: Bool?
    public let searchlight: Bool?

    private enum CodingKeys: String, CodingKey {
        case type, style, kind, mode, actor, density, intensity
        case horizon_row, base_row, peak_row, top_row, center_row, min_row, max_row, apex_row, row
        case col, main_col, col_start, col_end, height, max_height, arch_height
        case peaks, waves, count, towers, rings, layers, span, lanes, direction
        case cx, cy, radius, outer_radius, curvature, sun_offset, snow_line
        case density_num
        case speed, wave_speed, pulse_speed, spin_speed, wind
        case beacon, train, core_glow, searchlight
    }

    private static func decodeFiniteDouble(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let d = try? c.decodeIfPresent(Double.self, forKey: key), d.isFinite { return d }
        if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return Double(i) }
        return nil
    }

    private static func decodeRoundedInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return i }
        if let d = try? c.decodeIfPresent(Double.self, forKey: key), d.isFinite, abs(d) < 100_000 {
            return Int(d.rounded())
        }
        return nil
    }

    private static func decodeSafeString(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        guard let s = try? c.decodeIfPresent(String.self, forKey: key) else { return nil }
        return String(s.prefix(48))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = Self.decodeSafeString(c, .type) ?? ""
        self.style = Self.decodeSafeString(c, .style)
        self.kind = Self.decodeSafeString(c, .kind)
        self.mode = Self.decodeSafeString(c, .mode)
        self.actor = Self.decodeSafeString(c, .actor)
        // Note: `density` in `starfield` is String ("sparse|balanced|rich"), while in `city_skyline` it is Double (0.2..0.75)
        if let ds = Self.decodeSafeString(c, .density) {
            self.density = ds
            self.density_num = Self.decodeFiniteDouble(c, .density_num)
        } else {
            self.density = nil
            self.density_num = Self.decodeFiniteDouble(c, .density) ?? Self.decodeFiniteDouble(c, .density_num)
        }
        self.intensity = Self.decodeSafeString(c, .intensity)
        self.horizon_row = Self.decodeRoundedInt(c, .horizon_row)
        self.base_row = Self.decodeRoundedInt(c, .base_row)
        self.peak_row = Self.decodeRoundedInt(c, .peak_row)
        self.top_row = Self.decodeRoundedInt(c, .top_row)
        self.center_row = Self.decodeRoundedInt(c, .center_row)
        self.min_row = Self.decodeRoundedInt(c, .min_row)
        self.max_row = Self.decodeRoundedInt(c, .max_row)
        self.apex_row = Self.decodeRoundedInt(c, .apex_row)
        self.row = Self.decodeRoundedInt(c, .row)
        self.col = Self.decodeRoundedInt(c, .col)
        self.main_col = Self.decodeRoundedInt(c, .main_col)
        self.col_start = Self.decodeRoundedInt(c, .col_start)
        self.col_end = Self.decodeRoundedInt(c, .col_end)
        self.height = Self.decodeRoundedInt(c, .height)
        self.max_height = Self.decodeRoundedInt(c, .max_height)
        self.arch_height = Self.decodeRoundedInt(c, .arch_height)
        self.peaks = Self.decodeRoundedInt(c, .peaks)
        self.waves = Self.decodeRoundedInt(c, .waves)
        self.count = Self.decodeRoundedInt(c, .count)
        self.towers = Self.decodeRoundedInt(c, .towers)
        self.rings = Self.decodeRoundedInt(c, .rings)
        self.layers = Self.decodeRoundedInt(c, .layers)
        self.span = Self.decodeRoundedInt(c, .span)
        self.lanes = Self.decodeRoundedInt(c, .lanes)
        self.direction = Self.decodeRoundedInt(c, .direction)
        self.cx = Self.decodeFiniteDouble(c, .cx)
        self.cy = Self.decodeFiniteDouble(c, .cy)
        self.radius = Self.decodeFiniteDouble(c, .radius)
        self.outer_radius = Self.decodeFiniteDouble(c, .outer_radius)
        self.curvature = Self.decodeFiniteDouble(c, .curvature)
        self.sun_offset = Self.decodeFiniteDouble(c, .sun_offset)
        self.snow_line = Self.decodeFiniteDouble(c, .snow_line)
        self.speed = Self.decodeFiniteDouble(c, .speed)
        self.wave_speed = Self.decodeFiniteDouble(c, .wave_speed)
        self.pulse_speed = Self.decodeFiniteDouble(c, .pulse_speed)
        self.spin_speed = Self.decodeFiniteDouble(c, .spin_speed)
        self.wind = Self.decodeFiniteDouble(c, .wind)
        self.beacon = try? c.decodeIfPresent(Bool.self, forKey: .beacon)
        self.train = try? c.decodeIfPresent(Bool.self, forKey: .train)
        self.core_glow = try? c.decodeIfPresent(Bool.self, forKey: .core_glow)
        self.searchlight = try? c.decodeIfPresent(Bool.self, forKey: .searchlight)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(style, forKey: .style)
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(mode, forKey: .mode)
        try c.encodeIfPresent(actor, forKey: .actor)
        if let d = density {
            try c.encode(d, forKey: .density)
        } else if let dn = density_num {
            try c.encode(dn, forKey: .density)
        }
        try c.encodeIfPresent(intensity, forKey: .intensity)
        try c.encodeIfPresent(horizon_row, forKey: .horizon_row)
        try c.encodeIfPresent(base_row, forKey: .base_row)
        try c.encodeIfPresent(peak_row, forKey: .peak_row)
        try c.encodeIfPresent(top_row, forKey: .top_row)
        try c.encodeIfPresent(center_row, forKey: .center_row)
        try c.encodeIfPresent(min_row, forKey: .min_row)
        try c.encodeIfPresent(max_row, forKey: .max_row)
        try c.encodeIfPresent(apex_row, forKey: .apex_row)
        try c.encodeIfPresent(row, forKey: .row)
        try c.encodeIfPresent(col, forKey: .col)
        try c.encodeIfPresent(main_col, forKey: .main_col)
        try c.encodeIfPresent(col_start, forKey: .col_start)
        try c.encodeIfPresent(col_end, forKey: .col_end)
        try c.encodeIfPresent(height, forKey: .height)
        try c.encodeIfPresent(max_height, forKey: .max_height)
        try c.encodeIfPresent(arch_height, forKey: .arch_height)
        try c.encodeIfPresent(peaks, forKey: .peaks)
        try c.encodeIfPresent(waves, forKey: .waves)
        try c.encodeIfPresent(count, forKey: .count)
        try c.encodeIfPresent(towers, forKey: .towers)
        try c.encodeIfPresent(rings, forKey: .rings)
        try c.encodeIfPresent(layers, forKey: .layers)
        try c.encodeIfPresent(span, forKey: .span)
        try c.encodeIfPresent(lanes, forKey: .lanes)
        try c.encodeIfPresent(direction, forKey: .direction)
        try c.encodeIfPresent(cx, forKey: .cx)
        try c.encodeIfPresent(cy, forKey: .cy)
        try c.encodeIfPresent(radius, forKey: .radius)
        try c.encodeIfPresent(outer_radius, forKey: .outer_radius)
        try c.encodeIfPresent(curvature, forKey: .curvature)
        try c.encodeIfPresent(sun_offset, forKey: .sun_offset)
        try c.encodeIfPresent(snow_line, forKey: .snow_line)
        try c.encodeIfPresent(speed, forKey: .speed)
        try c.encodeIfPresent(wave_speed, forKey: .wave_speed)
        try c.encodeIfPresent(pulse_speed, forKey: .pulse_speed)
        try c.encodeIfPresent(spin_speed, forKey: .spin_speed)
        try c.encodeIfPresent(wind, forKey: .wind)
        try c.encodeIfPresent(beacon, forKey: .beacon)
        try c.encodeIfPresent(train, forKey: .train)
        try c.encodeIfPresent(core_glow, forKey: .core_glow)
        try c.encodeIfPresent(searchlight, forKey: .searchlight)
    }
}

public struct DailySceneSpec: Codable, Equatable {
    public let version: Int?
    public let signature: String?
    public let layers: [DailySceneLayer]

    private struct FailableLayer: Decodable {
        let value: DailySceneLayer?
        init(from decoder: Decoder) {
            self.value = try? DailySceneLayer(from: decoder)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version, signature, layers
    }

    public init(version: Int? = 1, signature: String? = nil, layers: [DailySceneLayer] = []) {
        self.version = version
        self.signature = signature
        self.layers = Array(layers.prefix(12))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try? c.decodeIfPresent(Int.self, forKey: .version)
        self.signature = (try? c.decodeIfPresent(String.self, forKey: .signature)).map { String($0.prefix(128)) }
        var out: [DailySceneLayer] = []
        if var arr = try? c.nestedUnkeyedContainer(forKey: .layers) {
            var scanned = 0
            while !arr.isAtEnd && out.count < 12 && scanned < 24 {
                scanned += 1
                if let item = try? arr.decode(FailableLayer.self).value, !item.type.isEmpty {
                    out.append(item)
                }
            }
        }
        self.layers = out
    }
}

public struct DailyArtDirection: Codable, Equatable {
    public let palette_family: String?
    public let light: String?
    public let composition: String?
    public let density: String?
    public let mirror: Bool?
    public let material_note: String?

    public init(
        palette_family: String? = nil,
        light: String? = nil,
        composition: String? = nil,
        density: String? = nil,
        mirror: Bool? = nil,
        material_note: String? = nil
    ) {
        self.palette_family = palette_family
        self.light = light
        self.composition = composition
        self.density = density
        self.mirror = mirror
        self.material_note = material_note
    }
}

public struct MosaicBoardData: Codable, Equatable {
    public let cols: Int
    public let rows: Int
    public let board_bg: String
    public let palette_hexes: [String]
    public let cells: [[Int]]
    public let lit_rows: [String]
}

public struct DailyTheme: Codable {
    public let date: String
    public let render_mode: String?
    public let scene_id: String?
    public let topic_title_zh: String
    public let topic_title_en: String
    public let kicker: String?
    public let summary_zh: String
    public let event_zh: String?
    public let headline_raw: String?
    public let source_name: String?
    public let source_url: String?
    public let clock_style: String?
    public let palette: DailyPalette
    public let art_direction: DailyArtDirection?
    public let scene_spec: DailySceneSpec?
    public let variation_id: String?
    public let totem_id: String?
    public let totem_rows: [String]?
    public let wallpaper_url: String?
    public let preview_url: String?
    public let theme_url: String?
    public let wallpaper_sha256: String?
    public let theme_sha256: String?
    public let mosaic_board: MosaicBoardData?

    public func asArchiveEntry() -> DailyArchiveEntry {
        DailyArchiveEntry(
            date: date,
            render_mode: render_mode,
            scene_id: scene_id,
            totem_id: totem_id,
            topic_title_zh: topic_title_zh,
            topic_title_en: topic_title_en,
            kicker: kicker,
            summary_zh: summary_zh,
            event_zh: event_zh,
            headline_raw: headline_raw,
            source_name: source_name,
            source_url: source_url,
            clock_style: clock_style,
            palette: palette,
            art_direction: art_direction,
            scene_spec: scene_spec,
            totem_rows: totem_rows,
            wallpaper_url: wallpaper_url,
            preview_url: preview_url,
            theme_url: theme_url,
            wallpaper_sha256: wallpaper_sha256,
            theme_sha256: theme_sha256
        )
    }
}

public struct DailyArchiveEntry: Codable, Identifiable, Equatable {
    public var id: String { date }
    public let date: String
    public let render_mode: String?
    public let scene_id: String?
    public let totem_id: String?
    public let topic_title_zh: String
    public let topic_title_en: String
    public let kicker: String?
    public let summary_zh: String
    public let event_zh: String?
    public let headline_raw: String?
    public let source_name: String?
    public let source_url: String?
    public let clock_style: String?
    public let palette: DailyPalette
    public let art_direction: DailyArtDirection?
    public let scene_spec: DailySceneSpec?
    public let totem_rows: [String]?
    public let wallpaper_url: String?
    public let preview_url: String?
    public let theme_url: String?
    public let wallpaper_sha256: String?
    public let theme_sha256: String?

    public func merged(preferringRemote remote: DailyArchiveEntry) -> DailyArchiveEntry {
        let pickStr: (String?, String?) -> String? = { rem, loc in
            if let r = rem, !r.isEmpty { return r }
            return loc
        }
        return DailyArchiveEntry(
            date: date,
            render_mode: pickStr(remote.render_mode, render_mode),
            scene_id: pickStr(remote.scene_id, scene_id),
            totem_id: pickStr(remote.totem_id, totem_id),
            topic_title_zh: remote.topic_title_zh.isEmpty ? topic_title_zh : remote.topic_title_zh,
            topic_title_en: remote.topic_title_en.isEmpty ? topic_title_en : remote.topic_title_en,
            kicker: pickStr(remote.kicker, kicker),
            summary_zh: remote.summary_zh.isEmpty ? summary_zh : remote.summary_zh,
            event_zh: pickStr(remote.event_zh, event_zh),
            headline_raw: pickStr(remote.headline_raw, headline_raw),
            source_name: pickStr(remote.source_name, source_name),
            source_url: pickStr(remote.source_url, source_url),
            clock_style: pickStr(remote.clock_style, clock_style),
            palette: remote.palette,
            art_direction: remote.art_direction ?? art_direction,
            scene_spec: remote.scene_spec ?? scene_spec,
            totem_rows: remote.totem_rows ?? totem_rows,
            wallpaper_url: pickStr(remote.wallpaper_url, wallpaper_url),
            preview_url: pickStr(remote.preview_url, preview_url),
            theme_url: pickStr(remote.theme_url, theme_url),
            wallpaper_sha256: pickStr(remote.wallpaper_sha256, wallpaper_sha256),
            theme_sha256: pickStr(remote.theme_sha256, theme_sha256)
        )
    }
}

public struct DailyArchiveIndex: Codable {
    public let updated_at: String
    public let repo: String
    public let total_days: Int
    public let months: [String]
    public let entries: [DailyArchiveEntry]

    private struct FailableEntry: Decodable {
        let value: DailyArchiveEntry?
        init(from decoder: Decoder) {
            self.value = try? DailyArchiveEntry(from: decoder)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case updated_at, repo, total_days, months, entries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.updated_at = (try? c.decode(String.self, forKey: .updated_at)) ?? ""
        self.repo = (try? c.decode(String.self, forKey: .repo)) ?? ""
        self.total_days = (try? c.decode(Int.self, forKey: .total_days)) ?? 0
        self.months = (try? c.decode([String].self, forKey: .months)) ?? []
        let rawEntries = (try? c.decode([FailableEntry].self, forKey: .entries)) ?? []
        self.entries = rawEntries.compactMap(\.value).filter { DailyPulseStore.isValidDateKey($0.date) }
    }
}

public struct DailyManifest: Codable {
    public let schema_version: Int
    public let updated_at: String
    public let date: String
    public let latest: DailyTheme
    public let recent: [DailyArchiveEntry]?
}

public struct SaverPrefs: Codable, Equatable {
    public var showClock: Bool
    public var use24Hour: Bool
    public var showCaption: Bool
    public var enableShimmer: Bool

    public init(
        showClock: Bool = true,
        use24Hour: Bool = true,
        showCaption: Bool = true,
        enableShimmer: Bool = true
    ) {
        self.showClock = showClock
        self.use24Hour = use24Hour
        self.showCaption = showCaption
        self.enableShimmer = enableShimmer
    }

    private enum CodingKeys: String, CodingKey {
        case showClock, use24Hour, showCaption, enableShimmer
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.showClock = (try? c.decodeIfPresent(Bool.self, forKey: .showClock)) ?? true
        self.use24Hour = (try? c.decodeIfPresent(Bool.self, forKey: .use24Hour)) ?? true
        self.showCaption = (try? c.decodeIfPresent(Bool.self, forKey: .showCaption)) ?? true
        self.enableShimmer = (try? c.decodeIfPresent(Bool.self, forKey: .enableShimmer)) ?? true
    }
}

public struct DailyAppState: Codable, Equatable {
    public var githubRepo: String
    public var autoUpdateDaily: Bool
    public var syncScreensaver: Bool
    public var pinnedDate: String?
    public var activeDate: String?
    public var favorites: [String]
    public var saverPrefs: SaverPrefs
    public var lastSyncAt: String?

    public static var defaultRepo: String {
        if let injected = Bundle.main.object(forInfoDictionaryKey: "DailyPulseDefaultRepo") as? String {
            let trimmed = injected.trimmingCharacters(in: .whitespacesAndNewlines)
            if DailyPulseStore.isValidRepoSlug(trimmed) {
                return trimmed
            }
        }
        return "your-username/daily-pulse-mac"
    }

    public init(
        githubRepo: String = DailyAppState.defaultRepo,
        autoUpdateDaily: Bool = true,
        syncScreensaver: Bool = true,
        pinnedDate: String? = nil,
        activeDate: String? = nil,
        favorites: [String] = [],
        saverPrefs: SaverPrefs = SaverPrefs(),
        lastSyncAt: String? = nil
    ) {
        self.githubRepo = githubRepo
        self.autoUpdateDaily = autoUpdateDaily
        self.syncScreensaver = syncScreensaver
        self.pinnedDate = pinnedDate
        self.activeDate = activeDate
        self.favorites = favorites
        self.saverPrefs = saverPrefs
        self.lastSyncAt = lastSyncAt
    }

    private enum CodingKeys: String, CodingKey {
        case githubRepo, autoUpdateDaily, syncScreensaver, pinnedDate, activeDate, favorites, saverPrefs, lastSyncAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let repoRaw = (try? c.decodeIfPresent(String.self, forKey: .githubRepo)) ?? DailyAppState.defaultRepo
        self.githubRepo = DailyPulseStore.normalizeRepoSlug(repoRaw) ?? DailyAppState.defaultRepo
        self.autoUpdateDaily = (try? c.decodeIfPresent(Bool.self, forKey: .autoUpdateDaily)) ?? true
        self.syncScreensaver = (try? c.decodeIfPresent(Bool.self, forKey: .syncScreensaver)) ?? true
        let pinRaw = try? c.decodeIfPresent(String.self, forKey: .pinnedDate)
        self.pinnedDate = (pinRaw.flatMap { DailyPulseStore.isValidDateKey($0) ? $0 : nil })
        let activeRaw = try? c.decodeIfPresent(String.self, forKey: .activeDate)
        self.activeDate = (activeRaw.flatMap { DailyPulseStore.isValidDateKey($0) ? $0 : nil })
        self.favorites = ((try? c.decodeIfPresent([String].self, forKey: .favorites)) ?? []).filter {
            DailyPulseStore.isValidDateKey($0)
        }
        self.saverPrefs = (try? c.decodeIfPresent(SaverPrefs.self, forKey: .saverPrefs)) ?? SaverPrefs()
        self.lastSyncAt = try? c.decodeIfPresent(String.self, forKey: .lastSyncAt)
    }
}

public struct SaverPayload {
    public let theme: DailyTheme?
    public let wallpaper: NSImage?
    public let prefs: SaverPrefs
    public let signature: String
}

public extension NSColor {
    static func fromHex(_ hex: String, fallback: NSColor = .white) -> NSColor {
        guard hex.utf8.count <= 32 else { return fallback }
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n\r"))
        guard clean.utf8.count == 6, let val = UInt32(clean, radix: 16) else { return fallback }
        return NSColor(
            srgbRed: CGFloat((val >> 16) & 0xFF) / 255.0,
            green: CGFloat((val >> 8) & 0xFF) / 255.0,
            blue: CGFloat(val & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

public enum DailyPulseStore {
    private static let log = Logger(subsystem: "com.dailypulse.macos", category: "store")

    public enum StoreError: LocalizedError {
        case embeddedSaverMissing
        case invalidDateKey(String)
        case unsafeSharedDirectory(String)

        public var errorDescription: String? {
            switch self {
            case .embeddedSaverMissing:
                return "未在应用包内找到 DailyPulse.saver 组件。"
            case .invalidDateKey(let d):
                return "非法日期格式：\(d)"
            case .unsafeSharedDirectory(let p):
                return "共享屏保目录校验失败：\(p)"
            }
        }
    }

    public static func isValidDateKey(_ date: String) -> Bool {
        guard date.count == 10 else { return false }
        let parts = date.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4,
              parts[1].count == 2,
              parts[2].count == 2 else {
            return false
        }
        return parts.allSatisfy { seg in
            seg.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }

    public static func isValidRepoSlug(_ repo: String) -> Bool {
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
        return parts.allSatisfy { seg in
            !seg.isEmpty && seg != "." && seg != ".." && seg.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }

    public static func normalizeRepoSlug(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://github.com/", "http://github.com/", "git@github.com:"] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
                break
            }
        }
        if s.hasSuffix(".git") {
            s = String(s.dropLast(4))
        }
        while s.hasSuffix("/") {
            s.removeLast()
        }
        return isValidRepoSlug(s) ? s : nil
    }

    public static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("DailyPulse", isDirectory: true)
    }

    public static var archiveRootDir: URL {
        appSupportDir.appendingPathComponent("archive", isDirectory: true)
    }

    public static var stateURL: URL {
        appSupportDir.appendingPathComponent("state.json")
    }

    public static var archiveIndexURL: URL {
        appSupportDir.appendingPathComponent("archive_index.json")
    }

    public static var sharedMirrorRoot: URL {
        URL(fileURLWithPath: "/Users/Shared/DailyPulse-\(getuid())", isDirectory: true)
    }

    public static var sharedActiveDir: URL {
        sharedMirrorRoot.appendingPathComponent("active", isDirectory: true)
    }

    public static var legacySharedCurrentDir: URL {
        URL(fileURLWithPath: "/Users/Shared/DailyPulse/current", isDirectory: true)
    }

    public static func dayDir(for date: String) -> URL? {
        guard isValidDateKey(date) else { return nil }
        let candidate = archiveRootDir.appendingPathComponent(date, isDirectory: true)
        let rootPath = archiveRootDir.standardizedFileURL.path
        let candPath = candidate.standardizedFileURL.path
        guard candPath.hasPrefix(rootPath + "/") else { return nil }
        return candidate
    }

    public static func wallpaperURL(for date: String) -> URL? {
        dayDir(for: date)?.appendingPathComponent("wallpaper.png")
    }

    public static func prepareDesktopWallpaperURL(for date: String, sha256: String?) -> URL? {
        guard let dir = dayDir(for: date),
              let baseWP = wallpaperURL(for: date),
              FileManager.default.fileExists(atPath: baseWP.path) else {
            return nil
        }
        let fm = FileManager.default
        let cleanSha = (sha256 ?? "").filter {
            ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") || ($0 >= "A" && $0 <= "F")
        }
        let shaPrefix = cleanSha.count >= 8 ? String(cleanSha.prefix(8)).lowercased() : ""
        guard !shaPrefix.isEmpty else { return baseWP }

        let targetURL = dir.appendingPathComponent("wallpaper-\(shaPrefix).png")
        if !fm.fileExists(atPath: targetURL.path) {
            do {
                try fm.copyItem(at: baseWP, to: targetURL)
            } catch {
                return baseWP
            }
        }
        return targetURL
    }

    public static func cleanupStaleWallpaperVariants(for date: String, keeping activeURL: URL) {
        guard let dir = dayDir(for: date), !NSScreen.screens.isEmpty else { return }
        let fm = FileManager.default
        let keepPath = activeURL.resolvingSymlinksInPath().standardizedFileURL.path
        let screenPaths = Set(
            NSScreen.screens.compactMap {
                NSWorkspace.shared.desktopImageURL(for: $0)?.resolvingSymlinksInPath().standardizedFileURL.path
            }
        )
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent.hasPrefix("wallpaper-") && f.pathExtension == "png" {
            let fp = f.resolvingSymlinksInPath().standardizedFileURL.path
            if fp != keepPath && !screenPaths.contains(fp) {
                try? fm.removeItem(at: f)
            }
        }
    }

    public static func themeURL(for date: String) -> URL? {
        dayDir(for: date)?.appendingPathComponent("theme.json")
    }

    public static func isDayArchived(_ date: String) -> Bool {
        guard let wp = wallpaperURL(for: date), let th = themeURL(for: date) else { return false }
        let fm = FileManager.default
        return fm.fileExists(atPath: wp.path) && fm.fileExists(atPath: th.path)
    }

    public static func archivedDates() -> [String] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: archiveRootDir.path) else { return [] }
        return items.filter { isDayArchived($0) }.sorted(by: >)
    }

    public static func loadState() -> DailyAppState {
        let fm = FileManager.default
        guard fm.fileExists(atPath: stateURL.path),
              let data = try? Data(contentsOf: stateURL) else {
            return DailyAppState()
        }
        if let st = try? JSONDecoder().decode(DailyAppState.self, from: data) {
            return st
        }
        // Back up incompatible/corrupted state file instead of silently clobbering
        let bak = appSupportDir.appendingPathComponent("state.json.bak")
        try? fm.removeItem(at: bak)
        try? fm.copyItem(at: stateURL, to: bak)
        return DailyAppState()
    }

    public static func saveState(_ state: DailyAppState) {
        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
        do {
            try syncSaverPrefs(state.saverPrefs)
        } catch {
            log.error("Failed to sync saver prefs: \(error.localizedDescription, privacy: .public)")
        }
    }

    public static func loadArchiveIndex() -> DailyArchiveIndex? {
        guard let data = try? Data(contentsOf: archiveIndexURL),
              data.count <= 2 * 1024 * 1024 else { return nil }
        return try? JSONDecoder().decode(DailyArchiveIndex.self, from: data)
    }

    public static func saveArchiveIndex(_ index: DailyArchiveIndex) {
        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: archiveIndexURL, options: .atomic)
        }
    }

    public static func clearArchiveIndexCache() {
        try? FileManager.default.removeItem(at: archiveIndexURL)
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    public static func saveArchivedDay(theme: DailyTheme, wallpaperData: Data) throws -> URL {
        guard let dir = dayDir(for: theme.date),
              let wpURL = wallpaperURL(for: theme.date),
              let thURL = themeURL(for: theme.date) else {
            throw StoreError.invalidDateKey(theme.date)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let themeData = try JSONEncoder().encode(theme)
        try themeData.write(to: thURL, options: .atomic)
        try wallpaperData.write(to: wpURL, options: .atomic)
        return wpURL
    }

    public static func loadArchivedTheme(date: String) -> DailyTheme? {
        guard let tURL = themeURL(for: date),
              let data = try? Data(contentsOf: tURL),
              data.count <= 2 * 1024 * 1024 else { return nil }
        return try? JSONDecoder().decode(DailyTheme.self, from: data)
    }

    public static func loadArchivedEntriesFromDisk() -> [DailyArchiveEntry] {
        archivedDates().compactMap { loadArchivedTheme(date: $0)?.asArchiveEntry() }
    }

    // MARK: - Safe UID-Isolated Shared Mirror (/Users/Shared/DailyPulse-<uid>/active)

    private static func verifyDirectoryOwnedBySelf(_ dir: URL, createIfMissing: Bool) -> Bool {
        let path = dir.path
        var st = stat()
        if lstat(path, &st) == 0 {
            let fmt = st.st_mode & S_IFMT
            return fmt == S_IFDIR && st.st_uid == getuid()
        }
        guard createIfMissing else { return false }
        if mkdir(path, 0o755) != 0 && errno != EEXIST {
            return false
        }
        if lstat(path, &st) == 0 {
            let fmt = st.st_mode & S_IFMT
            return fmt == S_IFDIR && st.st_uid == getuid()
        }
        return false
    }

    private static func ensureSafeSharedActiveDir(createIfMissing: Bool) -> Bool {
        verifyDirectoryOwnedBySelf(sharedMirrorRoot, createIfMissing: createIfMissing)
            && verifyDirectoryOwnedBySelf(sharedActiveDir, createIfMissing: createIfMissing)
    }

    private static func atomicWriteSharedFile(_ data: Data, to dstURL: URL) throws {
        let tmpURL = dstURL.deletingLastPathComponent().appendingPathComponent(".tmp-\(UUID().uuidString)")
        try data.write(to: tmpURL, options: [])
        chmod(tmpURL.path, 0o644)
        if rename(tmpURL.path, dstURL.path) != 0 {
            let err = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            try? FileManager.default.removeItem(at: tmpURL)
            throw err
        }
    }

    private static func fileStamp(_ url: URL) -> String {
        var st = stat()
        guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return "0" }
        let sec = st.st_mtimespec.tv_sec
        let nsec = st.st_mtimespec.tv_nsec
        return "\(sec).\(nsec).\(st.st_size)"
    }

    public static func syncSaverPrefs(_ prefs: SaverPrefs) throws {
        let data = try JSONEncoder().encode(prefs)
        let fallbackCur = appSupportDir.appendingPathComponent("current", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallbackCur, withIntermediateDirectories: true)
        try? data.write(to: fallbackCur.appendingPathComponent("prefs.json"), options: .atomic)

        guard ensureSafeSharedActiveDir(createIfMissing: true) else {
            log.error("Unsafe shared directory ownership at \(sharedActiveDir.path, privacy: .public)")
            throw StoreError.unsafeSharedDirectory(sharedActiveDir.path)
        }
        try atomicWriteSharedFile(data, to: sharedActiveDir.appendingPathComponent("prefs.json"))
    }

    public static func activateForSaver(date: String, prefs: SaverPrefs) throws {
        guard let srcTheme = themeURL(for: date),
              let srcWP = wallpaperURL(for: date) else {
            throw StoreError.invalidDateKey(date)
        }
        let themeData = try Data(contentsOf: srcTheme)
        let wpData = try Data(contentsOf: srcWP)
        let prefsData = try JSONEncoder().encode(prefs)

        // Maintain non-sandbox fallback copy under ~/Library/Application Support/DailyPulse/current
        let fallbackCur = appSupportDir.appendingPathComponent("current", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallbackCur, withIntermediateDirectories: true)
        try? wpData.write(to: fallbackCur.appendingPathComponent("wallpaper.png"), options: .atomic)
        try? themeData.write(to: fallbackCur.appendingPathComponent("theme.json"), options: .atomic)
        try? prefsData.write(to: fallbackCur.appendingPathComponent("prefs.json"), options: .atomic)

        guard ensureSafeSharedActiveDir(createIfMissing: true) else {
            log.error("Unsafe shared directory ownership at \(sharedActiveDir.path, privacy: .public)")
            throw StoreError.unsafeSharedDirectory(sharedActiveDir.path)
        }
        // Write wallpaper first, then theme.json, then prefs.json atomically
        try atomicWriteSharedFile(wpData, to: sharedActiveDir.appendingPathComponent("wallpaper.png"))
        try atomicWriteSharedFile(themeData, to: sharedActiveDir.appendingPathComponent("theme.json"))
        try atomicWriteSharedFile(prefsData, to: sharedActiveDir.appendingPathComponent("prefs.json"))
    }

    public static func loadActiveForSaver() -> SaverPayload {
        var candidates: [URL] = []
        if ensureSafeSharedActiveDir(createIfMissing: false) {
            candidates.append(sharedActiveDir)
        }
        if verifyDirectoryOwnedBySelf(legacySharedCurrentDir, createIfMissing: false) {
            candidates.append(legacySharedCurrentDir)
        }
        candidates.append(appSupportDir.appendingPathComponent("current", isDirectory: true))

        for dir in candidates {
            let tURL = dir.appendingPathComponent("theme.json")
            let pURL = dir.appendingPathComponent("prefs.json")

            var prefs = SaverPrefs()
            if let pData = try? Data(contentsOf: pURL),
               pData.count <= 64 * 1024,
               let decoded = try? JSONDecoder().decode(SaverPrefs.self, from: pData) {
                prefs = decoded
            }

            if let tData = try? Data(contentsOf: tURL),
               tData.count <= 2 * 1024 * 1024,
               let theme = try? JSONDecoder().decode(DailyTheme.self, from: tData) {
                let sig = "\(theme.date)|\(theme.scene_id ?? "")|\(theme.scene_spec?.signature ?? "")|\(fileStamp(tURL))|\(fileStamp(pURL))"
                return SaverPayload(theme: theme, wallpaper: nil, prefs: prefs, signature: sig)
            }
        }
        return SaverPayload(theme: nil, wallpaper: nil, prefs: SaverPrefs(), signature: "empty")
    }

    // MARK: - Embedded Single-Bundle Screensaver Installer

    public static func embeddedScreensaverURL() -> URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("DailyPulse.saver", isDirectory: true),
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    public static func installedScreensaverURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Screen Savers/DailyPulse.saver", isDirectory: true)
    }

    public static func isScreensaverInstalled() -> Bool {
        FileManager.default.fileExists(atPath: installedScreensaverURL().path)
    }

    private static func saverBundleSignature(at bundleURL: URL) -> (id: String, shortVer: String, buildVer: String)? {
        let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        let bid = dict["CFBundleIdentifier"] as? String ?? ""
        let sv = dict["CFBundleShortVersionString"] as? String ?? ""
        let bv = dict["CFBundleVersion"] as? String ?? ""
        guard !bid.isEmpty, !sv.isEmpty, !bv.isEmpty else { return nil }
        return (bid, sv, bv)
    }

    public static func isScreensaverUpToDate() -> Bool {
        let fm = FileManager.default
        let instURL = installedScreensaverURL()
        guard isScreensaverInstalled(),
              let emb = embeddedScreensaverURL(),
              let embVer = saverBundleSignature(at: emb),
              let instVer = saverBundleSignature(at: instURL),
              embVer == instVer,
              instVer.id == "com.dailypulse.macos.saver" else {
            return false
        }
        let requiredPaths = [
            "Contents/MacOS/DailyPulseSaver",
            "Contents/Resources/thumbnail.png",
            "Contents/Resources/thumbnail@2x.png",
        ]
        for rel in requiredPaths {
            if !fm.fileExists(atPath: instURL.appendingPathComponent(rel).path) {
                return false
            }
        }
        if getxattr(instURL.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0 {
            return false
        }
        return true
    }

    @discardableResult
    public static func installEmbeddedScreensaver() throws -> URL {
        guard let src = embeddedScreensaverURL() else {
            throw StoreError.embeddedSaverMissing
        }
        let fm = FileManager.default
        let dst = installedScreensaverURL()
        let parent = dst.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let stageRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("DailyPulseSaverStage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageRoot) }

        let staged = stageRoot.appendingPathComponent("DailyPulse.saver", isDirectory: true)
        try fm.copyItem(at: src, to: staged)

        // Strip com.apple.quarantine so macOS legacyScreenSaver XPC loads ad-hoc/downloaded bundle cleanly
        let xattrTask = Process()
        xattrTask.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattrTask.arguments = ["-dr", "com.apple.quarantine", staged.path]
        xattrTask.standardError = Pipe()
        xattrTask.standardOutput = Pipe()
        try? xattrTask.run()
        xattrTask.waitUntilExit()

        var dstStat = stat()
        if lstat(dst.path, &dstStat) == 0 {
            if (dstStat.st_mode & S_IFMT) == S_IFLNK {
                try fm.removeItem(at: dst)
                try fm.moveItem(at: staged, to: dst)
            } else {
                _ = try fm.replaceItemAt(dst, withItemAt: staged)
            }
        } else {
            try fm.moveItem(at: staged, to: dst)
        }
        return dst
    }
}
