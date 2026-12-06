import Cocoa
import QuartzCore
import ScreenSaver

@objc(DailyPulseSaverView)
public final class DailyPulseSaverView: ScreenSaverView {
    private static let cols = 80
    private static let rows = 45

    private struct RGB: Equatable {
        var r: Int
        var g: Int
        var b: Int

        init(_ r: Int, _ g: Int, _ b: Int) {
            self.r = max(0, min(255, r))
            self.g = max(0, min(255, g))
            self.b = max(0, min(255, b))
        }

        static func hex(_ raw: String, fallback: RGB = RGB(11, 15, 23)) -> RGB {
            let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n\r"))
            guard s.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
            return RGB(Int((v >> 16) & 0xFF), Int((v >> 8) & 0xFF), Int(v & 0xFF))
        }

        func mixed(with other: RGB, t: Double) -> RGB {
            let k = max(0.0, min(1.0, t))
            let inv = 1.0 - k
            return RGB(
                Int((Double(r) * inv + Double(other.r) * k).rounded()),
                Int((Double(g) * inv + Double(other.g) * k).rounded()),
                Int((Double(b) * inv + Double(other.b) * k).rounded())
            )
        }

        var luminance: Double {
            (0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)) / 255.0
        }

        func nsColor(alpha: CGFloat = 1.0) -> NSColor {
            NSColor(
                srgbRed: CGFloat(r) / 255.0,
                green: CGFloat(g) / 255.0,
                blue: CGFloat(b) / 255.0,
                alpha: alpha
            )
        }
    }

    private struct PaletteFamilySpec {
        let bg: RGB
        let tint: RGB
        let accent: RGB
        let fg: RGB
        let strength: Double
    }

    private struct ResolvedArtDirection {
        let paletteFamily: String
        let light: String
        let composition: String
        let density: String
        let mirror: Bool
    }

    private struct PixelCanvas {
        var grid: [[RGB]]
        var lit: [[Double]]
        var boardBg: RGB
        var fg: RGB
        var acc: RGB

        init(bg: RGB, fg: RGB = RGB(238, 244, 255), acc: RGB = RGB(230, 95, 92)) {
            self.grid = Array(repeating: Array(repeating: bg, count: DailyPulseSaverView.cols), count: DailyPulseSaverView.rows)
            self.lit = Array(repeating: Array(repeating: 0.0, count: DailyPulseSaverView.cols), count: DailyPulseSaverView.rows)
            self.boardBg = bg
            self.fg = fg
            self.acc = acc
        }

        mutating func set(_ r: Int, _ c: Int, _ color: RGB, _ l: Double) {
            guard r >= 0, r < DailyPulseSaverView.rows, c >= 0, c < DailyPulseSaverView.cols else { return }
            grid[r][c] = color
            lit[r][c] = max(0.0, min(1.0, l))
        }

        mutating func blend(_ r: Int, _ c: Int, _ color: RGB, t: Double, lit l: Double) {
            guard r >= 0, r < DailyPulseSaverView.rows, c >= 0, c < DailyPulseSaverView.cols else { return }
            grid[r][c] = grid[r][c].mixed(with: color, t: t)
            lit[r][c] = max(lit[r][c], max(0.0, min(1.0, l)))
        }
    }

    private static let paletteFamilies: [String: PaletteFamilySpec] = [
        "ink_jade": PaletteFamilySpec(bg: .hex("#0A1412"), tint: RGB(110, 196, 170), accent: .hex("#6FD3B8"), fg: .hex("#EAF5F1"), strength: 0.56),
        "nocturne_indigo": PaletteFamilySpec(bg: .hex("#0A0F1E"), tint: RGB(124, 152, 228), accent: .hex("#8FB4FF"), fg: .hex("#EEF2FF"), strength: 0.54),
        "dusk_amber": PaletteFamilySpec(bg: .hex("#15100C"), tint: RGB(230, 170, 104), accent: .hex("#F0A854"), fg: .hex("#F7EFE4"), strength: 0.56),
        "porcelain_celadon": PaletteFamilySpec(bg: .hex("#0E1617"), tint: RGB(160, 205, 200), accent: .hex("#9ED9CF"), fg: .hex("#F1F7F6"), strength: 0.58),
        "vermilion_lacquer": PaletteFamilySpec(bg: .hex("#160C0C"), tint: RGB(214, 112, 92), accent: .hex("#E8644A"), fg: .hex("#F8EEEA"), strength: 0.52),
        "bronze_patina": PaletteFamilySpec(bg: .hex("#12110D"), tint: RGB(196, 170, 112), accent: .hex("#D9B36A"), fg: .hex("#F4EFE3"), strength: 0.56),
        "glacier_mist": PaletteFamilySpec(bg: .hex("#0D1216"), tint: RGB(184, 204, 220), accent: .hex("#BFD8EA"), fg: .hex("#F3F7FA"), strength: 0.54),
        "plum_twilight": PaletteFamilySpec(bg: .hex("#120D17"), tint: RGB(176, 142, 210), accent: .hex("#C79BF0"), fg: .hex("#F4EFF8"), strength: 0.52),
        "gallery_original": PaletteFamilySpec(bg: .hex("#0B0F17"), tint: RGB(0, 0, 0), accent: .hex("#E65F5C"), fg: .hex("#EEF4FF"), strength: 0.0),
    ]

    private static let floatingScenes: Set<String> = [
        "prism_cipher", "quantum_vault", "neural_lattice", "silicon_wafer", "golden_astrolabe",
    ]

    private static let skyScenes: Set<String> = [
        "orbital_horizon", "aurora_magnetosphere", "tidal_cycle", "golden_astrolabe", "fuji_dawn", "monolith_vigil",
    ]

    private static let tintCap: [String: Double] = [
        "prism_cipher": 0.45,
        "fuji_dawn": 0.70,
        "aurora_magnetosphere": 0.75,
        "neural_lattice": 1.50,
        "quantum_vault": 1.35,
        "silicon_wafer": 1.35,
    ]

    private static let digits: [Character: [String]] = [
        "0": ["1111", "1001", "1001", "1001", "1001", "1001", "1111"],
        "1": ["0010", "0110", "0010", "0010", "0010", "0010", "0111"],
        "2": ["1111", "0001", "0001", "1111", "1000", "1000", "1111"],
        "3": ["1111", "0001", "0001", "0111", "0001", "0001", "1111"],
        "4": ["1001", "1001", "1001", "1111", "0001", "0001", "0001"],
        "5": ["1111", "1000", "1000", "1111", "0001", "0001", "1111"],
        "6": ["1111", "1000", "1000", "1111", "1001", "1001", "1111"],
        "7": ["1111", "0001", "0001", "0010", "0010", "0010", "0010"],
        "8": ["1111", "1001", "1001", "1111", "1001", "1001", "1111"],
        "9": ["1111", "1001", "1001", "1111", "0001", "0001", "1111"],
        ":": ["0", "0", "1", "0", "1", "0", "0"],
    ]

    private static let fallbackTotem: [String] = [
        "....###....",
        "...#####...",
        "..#######..",
        ".###.@.###.",
        "###.###.###",
        "###.###.###",
        ".###.#.###.",
        "..#######..",
        "...#####...",
        "....###....",
        ".....#.....",
    ]

    private var payload: SaverPayload = SaverPayload(theme: nil, wallpaper: nil, prefs: SaverPrefs(), signature: "")
    private var elapsed: Double = 0
    private var lastFrameMono: CFTimeInterval = 0
    private var lastReload: TimeInterval = 0

    // Minute transition state for crisp top-to-bottom pixel wipe on changed digits
    private var prevTimeChars: [Character] = []
    private var activeTimeChars: [Character] = []
    private var minuteTransitionStart: Double = -10.0

    // Pre-sanitized caption strings cached on payload reload (zero per-frame scalar allocation)
    private var cachedPoemLine: String = ""
    private var cachedMetaLine: String = ""

    // Two-generation active-matrix rounded-pixel sprite caches (eliminates full-flush frame spikes)
    private var spriteTilePx: Int = 0
    private var spriteGapPx: Int = 0
    private var tileSprites: [UInt32: CGImage] = [:]
    private var warmTileSprites: [UInt32: CGImage] = [:]
    private var glowSprites: [UInt32: CGImage] = [:]
    private var warmGlowSprites: [UInt32: CGImage] = [:]
    private let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        self.animationTimeInterval = 1.0 / 30.0
        reloadCacheIfNeeded(force: true)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.animationTimeInterval = 1.0 / 30.0
        reloadCacheIfNeeded(force: true)
    }

    public override func startAnimation() {
        super.startAnimation()
        lastFrameMono = CACurrentMediaTime()
        reloadCacheIfNeeded(force: true)
    }

    public override func stopAnimation() {
        super.stopAnimation()
        lastFrameMono = 0
        tileSprites.removeAll(keepingCapacity: false)
        warmTileSprites.removeAll(keepingCapacity: false)
        glowSprites.removeAll(keepingCapacity: false)
        warmGlowSprites.removeAll(keepingCapacity: false)
        spriteTilePx = 0
        spriteGapPx = 0
    }

    private func rebuildCachedCaptionLines() {
        guard let theme = payload.theme else {
            cachedPoemLine = ""
            cachedMetaLine = ""
            return
        }
        let poem = cleanDisplayText(theme.summary_zh, fallback: "", maxChars: 64)
        let title = cleanDisplayText(theme.topic_title_zh, fallback: "", maxChars: 28)
        let evDirect = cleanDisplayText(theme.event_zh, fallback: "", maxChars: 44)
        let evFallback = cleanDisplayText(theme.headline_raw, fallback: "", maxChars: 44)
        let eventRaw = evDirect.isEmpty ? evFallback : evDirect

        cachedPoemLine = poem.isEmpty ? title : poem
        var metaParts: [String] = []
        if !title.isEmpty && title != cachedPoemLine {
            metaParts.append(title)
        }
        if !eventRaw.isEmpty && eventRaw != cachedPoemLine && eventRaw != title {
            metaParts.append("今日 · \(eventRaw)")
        }
        cachedMetaLine = metaParts.joined(separator: "   ·   ")
    }

    private func reloadCacheIfNeeded(force: Bool) {
        let now = Date().timeIntervalSince1970
        if !force && (now - lastReload) < 30 { return }
        lastReload = now
        let next = DailyPulseStore.loadActiveForSaver()
        if next.signature != payload.signature || force {
            payload = next
            rebuildCachedCaptionLines()
            let desiredInterval = payload.prefs.enableShimmer ? (1.0 / 30.0) : 1.0
            if abs(self.animationTimeInterval - desiredInterval) > 0.01 {
                self.animationTimeInterval = desiredInterval
            }
        }
    }

    public override func animateOneFrame() {
        let nowMono = CACurrentMediaTime()
        let dt = lastFrameMono > 0 ? (nowMono - lastFrameMono) : animationTimeInterval
        lastFrameMono = nowMono
        if dt >= 0.005 && dt <= 0.5 {
            elapsed += dt
        } else {
            elapsed += animationTimeInterval
        }
        reloadCacheIfNeeded(force: false)
        needsDisplay = true
    }

    // MARK: - Math & Sanitization Helpers

    private func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        Swift.max(minVal, Swift.min(maxVal, value))
    }

    private func easeInOutSine(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return -(cos(.pi * t) - 1.0) * 0.5
    }

    private func posMod(_ a: Double, _ m: Double) -> Double {
        guard m > 0 else { return 0 }
        let r = fmod(a, m)
        return r < 0 ? r + m : r
    }

    private func quantizeMix(_ hexes: [String], _ t: Double) -> RGB {
        guard !hexes.isEmpty else { return RGB(11, 15, 23) }
        let clamped = max(0.0, min(0.9999, t))
        let idx = min(hexes.count - 1, Int(clamped * Double(hexes.count)))
        return RGB.hex(hexes[idx])
    }

    private func hashUnit(_ seed: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        x = x ^ (x >> 31)
        return Double(x & 0xFFFF) / 65535.0
    }

    private func cleanDisplayText(_ raw: String?, fallback: String = "", maxChars: Int) -> String {
        guard let raw = raw else { return fallback }
        let bounded = String(raw.unicodeScalars.prefix(max(256, maxChars * 6)))
        let scalars = bounded.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
        let collapsed = scalars.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.isEmpty { return fallback }
        if collapsed.count <= maxChars { return collapsed }
        return String(collapsed.prefix(max(1, maxChars - 1))) + "…"
    }

    private func isValidBoard(_ board: MosaicBoardData) -> Bool {
        board.cols >= 1 && board.cols <= 256
            && board.rows >= 1 && board.rows <= 256
            && board.palette_hexes.count <= 4096
            && board.cells.count <= 256
            && board.lit_rows.count <= 256
            && board.cells.allSatisfy { $0.count <= 256 }
            && board.lit_rows.allSatisfy { $0.utf8.count <= 256 }
    }

    private func isValidTotemRows(_ rows: [String]) -> Bool {
        !rows.isEmpty && rows.count <= 64 && rows.contains(where: { !$0.isEmpty }) && rows.allSatisfy { $0.count <= 64 }
    }

    // MARK: - Art Direction Resolution & Application

    private func inferPaletteFamily(from palette: DailyPalette?) -> String {
        guard let p = palette else { return "gallery_original" }
        let accUpper = p.accent_hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let bgUpper = p.bg_hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let accentMap: [String: String] = [
            "#6FD3B8": "ink_jade",
            "#8FB4FF": "nocturne_indigo",
            "#F0A854": "dusk_amber",
            "#9ED9CF": "porcelain_celadon",
            "#E8644A": "vermilion_lacquer",
            "#D9B36A": "bronze_patina",
            "#BFD8EA": "glacier_mist",
            "#C79BF0": "plum_twilight",
        ]
        if let f = accentMap[accUpper] { return f }
        let bgMap: [String: String] = [
            "#0A1412": "ink_jade",
            "#0A0F1E": "nocturne_indigo",
            "#15100C": "dusk_amber",
            "#0E1617": "porcelain_celadon",
            "#160C0C": "vermilion_lacquer",
            "#12110D": "bronze_patina",
            "#0D1216": "glacier_mist",
            "#120D17": "plum_twilight",
        ]
        return bgMap[bgUpper] ?? "gallery_original"
    }

    private func resolveArtDirection(for theme: DailyTheme?) -> ResolvedArtDirection {
        let raw = theme?.art_direction
        let inferredFamily = inferPaletteFamily(from: theme?.palette)
        let pf = (raw?.palette_family).flatMap { Self.paletteFamilies[$0] != nil ? $0 : nil } ?? inferredFamily
        let validLights: Set<String> = ["dawn", "dusk", "moonlit", "mist", "clear"]
        let lt = (raw?.light).flatMap { validLights.contains($0) ? $0 : nil } ?? (pf == "gallery_original" ? "clear" : "moonlit")
        let validComps: Set<String> = ["center", "left_third", "right_third"]
        let cp = (raw?.composition).flatMap { validComps.contains($0) ? $0 : nil } ?? "center"
        let validDensities: Set<String> = ["sparse", "balanced", "rich"]
        let dn = (raw?.density).flatMap { validDensities.contains($0) ? $0 : nil } ?? "balanced"
        let mr = raw?.mirror ?? (theme?.variation_id?.hasSuffix("_m1") ?? false)
        return ResolvedArtDirection(paletteFamily: pf, light: lt, composition: cp, density: dn, mirror: mr)
    }

    private func matchLuminance(tint: RGB, targetLum: Double, fg: RGB) -> RGB {
        let lt = tint.luminance
        if lt < 1e-3 { return tint }
        let k = targetLum / lt
        var scaled = RGB(
            min(255, Int((Double(tint.r) * k).rounded())),
            min(255, Int((Double(tint.g) * k).rounded())),
            min(255, Int((Double(tint.b) * k).rounded()))
        )
        let deficit = targetLum - scaled.luminance
        if deficit > 0.01 {
            scaled = scaled.mixed(with: fg, t: min(1.0, deficit * 2.5))
        }
        return scaled
    }

    private func lightBackground(bg: RGB, light: String, r: Int, c: Int, t: Double) -> RGB {
        let rowNorm = Double(r) / Double(Self.rows - 1)
        let breath = 1.0 + 0.06 * sin(t * 0.45)
        let radial = min(1.0, hypot((Double(c) - 39.5) / 46.0, (Double(r) - 22.0) / 28.0))
        let base = bg.mixed(with: RGB(0, 0, 0), t: 0.30 * radial)
        switch light {
        case "dawn":
            return base.mixed(with: RGB(0, 0, 0), t: 0.18 * (1.0 - rowNorm))
                .mixed(with: RGB(236, 170, 122), t: min(0.22, 0.13 * pow(rowNorm, 1.8) * breath))
        case "dusk":
            let u = (Double(r) - 31.0) / 7.5
            let band = exp(-(u * u))
            return base.mixed(with: RGB(226, 138, 98), t: min(0.20, 0.12 * band * breath))
        case "moonlit":
            return base.mixed(with: RGB(150, 176, 222), t: min(0.14, 0.08 * pow(1.0 - rowNorm, 1.4) * breath))
        case "mist":
            return base.mixed(with: RGB(150, 160, 172), t: 0.07 + 0.05 * rowNorm)
        default:
            return base
        }
    }

    private func shiftCanvas(_ canvas: inout PixelCanvas, dr: Int, dc: Int, fill: RGB) {
        if dr == 0 && dc == 0 { return }
        let srcG = canvas.grid
        let srcL = canvas.lit
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let sr = r - dr
                let sc = c - dc
                if sr >= 0 && sr < Self.rows && sc >= 0 && sc < Self.cols {
                    canvas.grid[r][c] = srcG[sr][sc]
                    canvas.lit[r][c] = srcL[sr][sc]
                } else {
                    canvas.grid[r][c] = fill
                    canvas.lit[r][c] = 0.0
                }
            }
        }
    }

    private func applyArtDirection(
        to canvas: inout PixelCanvas,
        sceneId: String,
        ad: ResolvedArtDirection,
        dateSeed: Int,
        t: Double,
        showClock: Bool
    ) {
        let origBg = canvas.boardBg
        let family = Self.paletteFamilies[ad.paletteFamily] ?? Self.paletteFamilies["gallery_original"]!

        // 1. Mirror before composition shift (matches cloud/art_direction.py)
        if ad.mirror {
            for r in 0..<Self.rows {
                canvas.grid[r].reverse()
                canvas.lit[r].reverse()
            }
        }

        // 2. Vertical centering only when top pixel clock is hidden (when showClock is true,
        //    all scenes already preserve rows 2..10 clearance for the live rounded-pixel clock)
        if !showClock && Self.floatingScenes.contains(sceneId) {
            let rCenters: [String: Double] = [
                "golden_astrolabe": 25.5,
                "neural_lattice": 25.0,
                "quantum_vault": 25.5,
                "silicon_wafer": 25.0,
                "prism_cipher": 23.0,
            ]
            if let rc = rCenters[sceneId] {
                let dr = max(-6, min(6, Int((21.5 - rc).rounded())))
                shiftCanvas(&canvas, dr: dr, dc: 0, fill: origBg)
            }
        }

        // 3. Luminance-preserving house palette retint + atmospheric light field
        if family.strength > 0 {
            let strength = min(0.88, family.strength * (Self.tintCap[sceneId] ?? 1.0))
            let isMist = (ad.light == "mist")
            for r in 0..<Self.rows {
                for c in 0..<Self.cols {
                    let lv = canvas.lit[r][c]
                    let bgLight = lightBackground(bg: family.bg, light: ad.light, r: r, c: c, t: t)
                    if lv < 0.12 {
                        canvas.grid[r][c] = bgLight
                        continue
                    }
                    let rgb = canvas.grid[r][c]
                    let target = matchLuminance(tint: family.tint, targetLum: rgb.luminance, fg: family.fg)
                    var out = rgb.mixed(with: target, t: strength * (0.60 + 0.40 * min(1.0, lv)))
                    if lv < 0.22 {
                        out = out.mixed(with: bgLight.mixed(with: out, t: 0.35), t: 0.50)
                    }
                    if isMist {
                        out = out.mixed(with: lightBackground(bg: family.bg, light: "mist", r: r, c: c, t: t), t: 0.10)
                    }
                    canvas.grid[r][c] = out
                }
            }
            canvas.boardBg = family.bg.mixed(with: RGB(0, 0, 0), t: 0.35)
            canvas.acc = family.accent
            canvas.fg = family.fg
        } else {
            for r in 0..<Self.rows {
                for c in 0..<Self.cols where canvas.lit[r][c] < 0.12 {
                    canvas.grid[r][c] = lightBackground(bg: origBg.mixed(with: canvas.grid[r][c], t: 0.60), light: ad.light, r: r, c: c, t: t)
                }
            }
        }

        // 4. Twinkling seeded starlight for sky scenes
        if Self.skyScenes.contains(sceneId) {
            let count = ad.density == "sparse" ? 6 : (ad.density == "rich" ? 20 : 12)
            let skyLimit = sceneId == "golden_astrolabe" ? 42 : 23
            var added = 0
            var step = 0
            while added < count && step < count * 8 {
                let h1 = hashUnit(dateSeed &+ step &* 131 &+ 17)
                let h2 = hashUnit(dateSeed &+ step &* 257 &+ 53)
                let h3 = hashUnit(dateSeed &+ step &* 389 &+ 97)
                step += 1
                let r = 2 + Int(h1 * Double(max(1, skyLimit - 2)))
                let c = 2 + Int(h2 * Double(Self.cols - 4))
                if r >= 2 && r <= 10 && c >= 24 && c <= 55 { continue }
                if r >= 41 && c >= 12 && c <= 67 { continue }
                if canvas.lit[r][c] > 0.16 { continue }

                let twinkle = 0.5 + 0.5 * sin(t * (1.1 + h3 * 1.9) + Double(step) * 2.1)
                let warm = (step % 5 == 0)
                let baseStar = warm ? canvas.acc.mixed(with: canvas.fg, t: 0.45) : canvas.fg
                let starMix = (0.34 + 0.56 * twinkle) * (0.65 + 0.35 * h3)
                canvas.grid[r][c] = canvas.grid[r][c].mixed(with: baseStar, t: starMix)
                canvas.lit[r][c] = max(canvas.lit[r][c], 0.35 + 0.60 * twinkle * h3)
                added += 1
            }
        }
    }

    // MARK: - 10 Living Procedural 80x45 Scenes

    private func drawShootingStar(in canvas: inout PixelCanvas, t: Double, period: Double, seedOffset: Int, maxRow: Int) {
        let cycle = floor(t / period)
        let local = t - cycle * period
        let activeDur = 1.35
        guard local >= 0, local <= activeDur else { return }

        let idx = Int(cycle) &+ seedOffset
        let u1 = hashUnit(idx &* 977 &+ 13)
        let u2 = hashUnit(idx &* 613 &+ 41)
        let dir: Double = (u2 > 0.5) ? 1.0 : -1.0
        let startC = dir > 0 ? (8.0 + u1 * 38.0) : (34.0 + u1 * 38.0)
        let startR = 3.0 + u2 * Double(max(3, maxRow - 9))
        let progress = local / activeDur
        let headC = startC + dir * progress * 18.0
        let headR = startR + progress * 6.5

        for tail in 0..<5 {
            let tc = Int((headC - dir * Double(tail) * 1.05).rounded())
            let tr = Int((headR - Double(tail) * 0.38).rounded())
            guard tr >= 1, tr < maxRow, tc >= 1, tc < Self.cols - 1 else { continue }
            if canvas.lit[tr][tc] > 0.45 { continue }
            let fade = (1.0 - Double(tail) / 5.0) * sin(progress * .pi)
            if fade <= 0.08 { continue }
            let col = tail == 0 ? RGB(255, 250, 235) : canvas.acc.mixed(with: canvas.fg, t: 0.6)
            canvas.blend(tr, tc, col, t: min(1.0, fade * 0.95), lit: tail == 0 ? 0.96 * fade : 0.72 * fade)
        }
    }

    // 1. 深空弧光 · Orbital Horizon (Spacecraft cruising arc + rotating limb glow + meteors)
    private func buildOrbitalHorizon(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#05070D"), fg: .hex("#F1F5F9"), acc: .hex(accentHex ?? "#F59E0B"))
        let bgRamp = ["#070A12", "#0B101D", "#101729"]
        for r in 0..<Self.rows {
            let rowCol = quantizeMix(bgRamp, min(1.0, Double(r) / 38.0))
            for c in 0..<Self.cols { cv.grid[r][c] = rowCol }
        }

        // Deep-space parallax starlight
        let baseStars: [(Int, Int, String, Double)] = [
            (13, 10, "#94A3B8", 0.55), (16, 18, "#E2E8F0", 0.80), (12, 66, "#CBD5E1", 0.70),
            (15, 72, "#94A3B8", 0.50), (20, 12, "#FDE68A", 0.88), (19, 63, "#E2E8F0", 0.78),
            (23, 7, "#64748B", 0.45), (26, 73, "#93C5FD", 0.75), (14, 21, "#94A3B8", 0.48),
            (11, 14, "#CBD5E1", 0.62), (18, 70, "#FDE68A", 0.72),
        ]
        for (idx, st) in baseStars.enumerated() {
            let tw = 0.55 + 0.45 * sin(t * 1.6 + Double(idx) * 1.3)
            cv.set(st.0, st.1, RGB.hex(st.2), st.3 * tw)
        }
        drawShootingStar(in: &cv, t: t, period: 7.5, seedOffset: 11, maxRow: 21)

        // Planetary limb curving across rows 21..42 with drifting sunlit crest & rotating night-side aurora bands
        let pcx = 39.5, pcy = 62.0, pr = 39.2
        let sunApexC = 39.5 + 10.5 * sin(t * 0.32)
        for r in 21..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot(Double(c) - pcx, Double(r) - pcy)
                if abs(d - pr) <= 1.25 {
                    let angFade = max(0.0, 1.0 - abs(Double(c) - sunApexC) / 38.0)
                    let shimmer = 0.90 + 0.10 * sin(Double(c) * 0.35 - t * 2.1)
                    if d < pr {
                        cv.set(r, c, RGB.hex("#224C7A").mixed(with: .hex("#9EE0FF"), t: angFade * shimmer), angFade > 0.42 ? 0.92 : 0.58)
                    } else {
                        cv.set(r, c, RGB.hex("#14263D").mixed(with: .hex("#3B82C4"), t: angFade), 0.52)
                    }
                } else if d < pr - 1.25 {
                    let depth = min(1.0, (pr - d) / 14.0)
                    var body = RGB.hex("#142742").mixed(with: .hex("#080D16"), t: depth)
                    var bodyLit = 0.20
                    // Rotating continental night-glow / atmospheric cloud bands across planet
                    let rotLon = Double(c) * 0.22 - t * 0.65 + Double(r) * 0.14
                    let band = sin(rotLon) * cos(Double(r) * 0.31 - t * 0.22)
                    if band > 0.68 && depth < 0.78 {
                        let glowT = (band - 0.68) / 0.32
                        body = body.mixed(with: .hex("#3882A8"), t: 0.48 * glowT)
                        bodyLit = 0.28 + 0.28 * glowT
                    }
                    cv.set(r, c, body, bodyLit)
                }
            }
        }

        // Sunburst flare gliding along planetary apex
        let apexCol = Int(sunApexC.rounded())
        for dc in -3...3 {
            let cc = apexCol + dc
            guard cc >= 2 && cc < Self.cols - 2 else { continue }
            let d = hypot(Double(cc) - pcx, 23.0 - pcy)
            let limbR = Int((pcy - sqrt(max(1.0, pr * pr - (Double(cc) - pcx) * (Double(cc) - pcx)))).rounded())
            let w = 1.0 - Double(abs(dc)) / 4.0
            cv.blend(limbR, cc, abs(dc) <= 1 ? .hex("#FFF9E6") : .hex("#BAE6FD"), t: 0.85 * w, lit: 0.96)
            if d > 0 && abs(dc) <= 1 {
                cv.blend(limbR - 1, cc, .hex("#BAE6FD"), t: 0.45 * (0.6 + 0.4 * sin(t * 2.8)), lit: 0.68)
            }
        }

        // Orbital trajectory arc + live cruising Gaia / orbital telescope probe
        let arcStartC = 14.0
        let arcSpan = 52.0
        let probeProg = posMod(t * 0.052, 1.0) // Full orbital pass every ~19.2 seconds
        let probeC = arcStartC + probeProg * arcSpan

        for c in Int(arcStartC)...Int(arcStartC + arcSpan) {
            let u = (Double(c) - arcStartC) / arcSpan
            let arcY = Int((24.2 - 9.0 * sin(u * .pi)).rounded())
            guard arcY >= 12 && arcY <= 28 else { continue }
            let trailDist = probeC - Double(c)
            if trailDist >= 0 && trailDist <= 11.0 {
                let k = 1.0 - trailDist / 11.0
                cv.set(arcY, c, RGB.hex("#64748B").mixed(with: .hex("#FBBF24"), t: k), 0.45 + 0.50 * k)
            } else if c % 2 == 0 {
                cv.set(arcY, c, .hex("#475569"), 0.34)
            }
        }

        let pCol = Int(probeC.rounded())
        let pU = (Double(pCol) - arcStartC) / arcSpan
        let pRow = Int((24.2 - 9.0 * sin(pU * .pi)).rounded())
        let wingOffsets = [(-1, -1), (-1, 1), (0, -2), (0, -1), (0, 0), (0, 1), (0, 2), (1, 0)]
        for (dr, dc) in wingOffsets {
            let rr = pRow + dr, cc = pCol + dc
            let isCore = (dr == 0 && dc == 0)
            let beacon = isCore ? (0.85 + 0.15 * sin(t * 5.0)) : 0.84
            cv.set(rr, cc, isCore ? .hex("#FFF6CC") : .hex("#E2E8F0"), beacon)
        }
        // Subtle downward observation scan pulse from telescope toward planet limb
        let scanPulse = 0.5 + 0.5 * sin(t * 3.2)
        if scanPulse > 0.55 {
            for sr in (pRow + 2)..<min(Self.rows - 6, pRow + 7) where sr % 2 == Int(floor(t * 6.0)) % 2 {
                cv.blend(sr, pCol, .hex("#7DD3FC"), t: 0.42 * scanPulse, lit: 0.56)
            }
        }

        return cv
    }

    // 2. 绯霞富士 · Vermilion Dawn (Drifting layered clouds + shimmering lake waves + gliding birds)
    private func buildFujiDawn(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#070B12"), fg: .hex("#F7F3EA"), acc: .hex(accentHex ?? "#EE7B4D"))
        let horizon = 33
        let glowRamp = ["#141C30", "#1E2440", "#2E2A48", "#46324E", "#64404F"]

        for r in 0..<horizon {
            for c in 0..<Self.cols {
                if r < 12 {
                    cv.set(r, c, RGB.hex("#0B1220").mixed(with: .hex("#121A2D"), t: Double(r) / 12.0), 0.13)
                } else {
                    let u = Double(r - 12) / Double(horizon - 12)
                    cv.set(r, c, RGB.hex("#121A2D").mixed(with: quantizeMix(glowRamp, u), t: min(1.0, u * 1.6)), 0.14 + 0.06 * u)
                }
            }
        }

        // Background high cloud ribbons drifting slowly behind Fuji & sun
        let backClouds: [(row: Int, speed: Double, len: Int, offset: Double)] = [
            (15, 1.15, 16, 8.0),
            (19, 0.85, 22, 46.0),
            (26, 1.45, 18, 22.0),
        ]
        for cl in backClouds {
            let baseX = posMod(cl.offset + t * cl.speed, Double(Self.cols + cl.len)) - Double(cl.len)
            for k in 0..<cl.len {
                let cc = Int((baseX + Double(k)).rounded())
                guard cc >= 0 && cc < Self.cols else { continue }
                let arch = sin(Double(k) / Double(max(1, cl.len - 1)) * .pi)
                cv.blend(cl.row, cc, .hex("#8D6B7C"), t: 0.42 * arch, lit: 0.34 * arch)
                if arch > 0.62 {
                    cv.blend(cl.row - 1, cc, .hex("#B88B8E"), t: 0.30 * arch, lit: 0.28)
                }
            }
        }

        // Vermilion sun + living corona shimmer
        let sunCx = 57.5, sunCy = 22.0 + 0.35 * sin(t * 0.4), sunR = 5.6
        let sunRings = ["#FCE6BA", "#F6B56E", "#EE7B4D", "#D65138"]
        let coronaPulse = 0.6 + 0.4 * sin(t * 1.9)
        for r in 13..<horizon {
            for c in 47..<69 {
                let d = hypot(Double(c) - sunCx, Double(r) - sunCy)
                if d <= sunR {
                    cv.set(r, c, quantizeMix(sunRings, d / sunR), 0.96)
                } else if d <= sunR + 1.8 && (r + c + Int(floor(t * 2.5))) % 2 == 0 {
                    cv.blend(r, c, .hex("#E07A56"), t: 0.42 * coronaPulse, lit: 0.45)
                }
            }
        }

        // Mount Fuji silhouette & snow crown
        let peakX = 30.0, peakY = 11
        for r in peakY..<horizon {
            let dy = Double(r - peakY)
            let halfW = 1.6 + 0.78 * dy + 0.012 * dy * dy
            let lx = max(0, Int(floor(peakX - halfW)))
            let rx = min(Self.cols - 1, Int(ceil(peakX + halfW)))
            for c in lx...rx {
                let relX = (Double(c) - peakX) / max(1.0, halfW)
                let snowLine = 5.2 + 1.4 * sin(Double(c) * 0.9) + 0.8 * cos(Double(c) * 1.9)
                if dy <= snowLine {
                    let snowHex = relX > 0.2 ? "#FFF6E8" : (relX > -0.3 ? "#E6ECF4" : "#A9BACD")
                    cv.set(r, c, .hex(snowHex), 0.92)
                } else if relX > 0.86 {
                    cv.set(r, c, .hex("#56405A"), 0.56)
                } else if relX > 0.1 {
                    cv.set(r, c, .hex("#1E2A4C"), 0.50)
                } else {
                    cv.set(r, c, .hex("#151E38"), 0.46)
                }
            }
        }

        // Foreground foothill mist wisp drifting past Fuji's base
        let mistX = posMod(12.0 + t * 1.75, Double(Self.cols + 20)) - 20.0
        for k in 0..<20 {
            let cc = Int((mistX + Double(k)).rounded())
            let env = sin(Double(k) / 19.0 * .pi)
            cv.blend(30, cc, .hex("#6C6A8A"), t: 0.45 * env, lit: 0.42)
            if env > 0.55 {
                cv.blend(31, cc + 1, .hex("#525474"), t: 0.35 * env, lit: 0.36)
            }
        }

        // Pair of pixel birds gliding gently across the dawn sky
        let birdX = Int(posMod(t * 2.2, Double(Self.cols + 18)).rounded()) - 9
        let birdY = 16 + Int((1.2 * sin(t * 0.8)).rounded())
        let wingUp = Int(floor(t * 4.5)) % 2 == 0
        for ( idx, bx ) in [birdX, birdX - 5].enumerated() {
            let by = birdY + idx * 2
            cv.set(by, bx, .hex("#241B2F"), 0.38)
            cv.set(wingUp ? by - 1 : by, bx - 1, .hex("#241B2F"), 0.35)
            cv.set(wingUp ? by - 1 : by, bx + 1, .hex("#241B2F"), 0.35)
        }

        // Shoreline
        for c in 0..<Self.cols { cv.set(horizon, c, .hex("#2A2F45"), 0.42) }

        // Living lake water: rolling horizontal ripples + dancing golden sun reflection
        for r in (horizon + 1)..<Self.rows {
            let depth = Double(r - horizon)
            for c in 0..<Self.cols {
                var water = RGB.hex("#0F1828").mixed(with: .hex("#0A111D"), t: depth / 11.0)
                let wave = sin(Double(c) * 0.45 - t * 2.6 + depth * 0.9)
                if wave > 0.72 {
                    water = water.mixed(with: .hex("#243654"), t: (wave - 0.72) * 1.6)
                }
                cv.set(r, c, water, 0.16)
            }
            let mirrorDy = depth + 3.0
            let rem = Double(horizon - peakY) - mirrorDy
            if rem > 0 {
                let halfW = 1.6 + 0.78 * rem + 0.012 * rem * rem
                let ripShift = 0.8 * sin(t * 2.2 + depth * 0.8)
                let lx = max(0, Int((peakX + ripShift - halfW).rounded()))
                let rx = min(Self.cols - 1, Int((peakX + ripShift + halfW).rounded()))
                if lx <= rx {
                    for c in lx...rx where (r + c + Int(floor(t * 2.0))) % 3 != 0 {
                        cv.set(r, c, .hex("#16223B"), 0.25)
                    }
                }
            }
            let sway = 1.4 * sin(t * 2.4 + depth * 0.75)
            let spread = max(0.8, 4.6 - depth * 0.32)
            let c0 = max(0, Int((sunCx + sway - spread).rounded()))
            let c1 = min(Self.cols - 1, Int((sunCx + sway + spread).rounded()))
            if c0 <= c1 {
                for c in c0...c1 {
                    let spark = sin(Double(c) * 1.3 - t * 3.8 + depth * 1.5)
                    if spark > -0.25 {
                        let isCore = abs(Double(c) - (sunCx + sway)) < 1.7
                        cv.set(r, c, .hex(isCore ? "#F9B872" : "#D45D3F"), isCore ? 0.90 : 0.72)
                    }
                }
            }
        }
        return cv
    }

    // 3. 极光磁幕 · Aurora Magnetosphere (Rippling silk curtains + substorm waves + lit ridge)
    private func buildAurora(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#050A0C"), fg: .hex("#E8FAF3"), acc: .hex(accentHex ?? "#56D1AF"))
        for r in 0..<Self.rows {
            let rowC = RGB.hex("#050A0C").mixed(with: .hex("#08121A"), t: Double(r) / Double(Self.rows))
            for c in 0..<Self.cols { cv.grid[r][c] = rowC }
        }
        drawShootingStar(in: &cv, t: t, period: 9.0, seedOffset: 29, maxRow: 18)

        let hemRamp = ["#D4FBE8", "#7EE6BD", "#36B992", "#24806F", "#2A5A78", "#33456E"]
        var colBrightness = Array(repeating: 0.0, count: Self.cols)

        for c in 2..<(Self.cols - 2) {
            let cd = Double(c)
            let hem = 21.5
                + 4.0 * sin(cd * 0.11 - t * 0.85 + 0.6)
                + 1.9 * sin(cd * 0.27 + t * 1.35 + 2.1)
            let substorm = 0.5 + 0.5 * sin(cd * 0.14 - t * 1.55 + 1.1)
            let strength = 0.48 + 0.52 * substorm
            colBrightness[c] = strength
            let height = Int((6.0 + 9.0 * strength).rounded())
            let bottom = Int(hem.rounded())
            let edgeFade = min(1.0, Double(min(c - 2, Self.cols - 3 - c)) / 8.0)
            let rayShift = sin(cd * 0.9 - t * 2.4)

            for k in 0..<height {
                let rr = bottom - k
                if rr < 2 { break }
                let u = Double(k) / Double(max(1, height - 1))
                if u > 0.42 && rayShift < -0.15 { continue }
                if u > 0.74 && sin(cd * 1.7 + t * 3.1) < 0.1 { continue }
                let col = quantizeMix(hemRamp, u)
                let lv = max(0.22, (0.96 - 0.58 * u) * (0.62 + 0.38 * strength) * (0.52 + 0.48 * edgeFade))
                cv.set(rr, c, col, lv)
            }
        }

        // Mountain ridge silhouette reflecting overhead aurora substorm glow
        for c in 0..<Self.cols {
            let cd = Double(c)
            let ridge = Int((35.5 - 4.5 * abs(sin(cd * 0.065 + 0.4)) - 1.6 * sin(cd * 0.23)).rounded())
            let reflect = colBrightness[c]
            for r in max(0, ridge)..<Self.rows {
                if r == ridge {
                    let crest = RGB.hex("#4D6870").mixed(with: .hex("#8BE8CB"), t: 0.45 * reflect)
                    cv.set(r, c, crest, 0.46 + 0.32 * reflect)
                } else {
                    let body = RGB.hex("#13222A").mixed(with: .hex("#0B141A"), t: Double(r - ridge) / 10.0)
                    cv.set(r, c, body, 0.26)
                }
            }
        }
        return cv
    }

    // 4. 潮汐波律 · Tidal Harmonic Cycle (Advancing ocean wave crests + dancing moonlit glitter)
    private func buildTidalCycle(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#060B13"), fg: .hex("#EBF6FC"), acc: .hex(accentHex ?? "#F4C27A"))
        let horizon = 24
        for r in 0..<horizon {
            let sky = RGB.hex("#060B13").mixed(with: .hex("#0B1626"), t: Double(r) / Double(horizon))
            for c in 0..<Self.cols { cv.grid[r][c] = sky }
        }

        // Crescent moon with soft breathing halo
        let mcx = 59.5, mcy = 8.5, mr = 3.8
        let haloPulse = 0.5 + 0.5 * sin(t * 1.2)
        for r in 3..<15 {
            for c in 52..<68 {
                let d1 = hypot(Double(c) - mcx, Double(r) - mcy)
                let d2 = hypot(Double(c) - (mcx + 1.9), Double(r) - (mcy - 1.0))
                if d1 <= mr && d2 > mr * 0.92 {
                    cv.set(r, c, .hex(d1 < mr - 0.8 ? "#F5E9CC" : "#CDBE9C"), 0.96)
                } else if d1 <= mr + 1.4 && d2 > mr * 0.85 {
                    cv.blend(r, c, .hex("#475E7A"), t: 0.30 * haloPulse, lit: 0.28)
                }
            }
        }

        // Drifting night clouds near horizon
        let cloudX = posMod(10.0 + t * 0.95, Double(Self.cols + 22)) - 22.0
        for k in 0..<20 {
            let cc = Int((cloudX + Double(k)).rounded())
            let env = sin(Double(k) / 19.0 * .pi)
            cv.blend(20, cc, .hex("#1E324C"), t: 0.50 * env, lit: 0.26)
        }

        for c in 0..<Self.cols { cv.set(horizon, c, .hex("#2B4762"), 0.48) }
        for r in (horizon + 1)..<Self.rows {
            let sea = RGB.hex("#0D1A2B").mixed(with: .hex("#08111E"), t: Double(r - horizon) / 20.0)
            for c in 0..<Self.cols { cv.set(r, c, sea, 0.14) }
        }

        // 7 perspective wave crests rolling steadily from horizon toward viewer
        let waveFlow = posMod(t * 0.48, 1.0)
        for k in 0..<7 {
            let kf = Double(k) + waveFlow
            let base = Double(horizon) + 1.6 + kf * 1.15 + kf * kf * 0.31
            if base > Double(Self.rows - 1) { continue }
            let near = min(1.0, kf / 6.5)
            let fadeEdge = kf < 0.7 ? (kf / 0.7) : (kf > 6.3 ? max(0.0, (7.0 - kf) / 0.7) : 1.0)
            let amp = 0.35 + kf * 0.22
            let freq = 0.42 - kf * 0.035
            let phase = Double(k) * 1.7 - t * (1.5 + near * 0.9)
            let crestCol = RGB.hex("#6D93B5").mixed(with: .hex("#DCEFF9"), t: near)
            let bodyCol = RGB.hex("#1E3550").mixed(with: .hex("#35597C"), t: near)

            for c in 0..<Self.cols {
                if kf < 1.6 && (c * 3 + k + Int(floor(t * 2.0))) % 4 == 0 { continue }
                let y = Int((base + amp * sin(Double(c) * freq + phase)).rounded())
                if y > horizon && y < Self.rows {
                    cv.blend(y, c, crestCol, t: fadeEdge, lit: (0.52 + 0.40 * near) * fadeEdge)
                    if y + 1 < Self.rows && kf >= 1.8 {
                        cv.blend(y + 1, c, bodyCol, t: 0.85 * fadeEdge, lit: 0.36 * fadeEdge)
                    }
                }
            }
        }

        // Shimmering moonlit water glitter path
        for r in (horizon + 1)..<Self.rows {
            let depth = Double(r - horizon)
            let half = 0.7 + depth * 0.24
            let sway = 0.9 * sin(t * 2.1 + depth * 0.6)
            let c0 = max(0, Int((mcx + sway - half).rounded()))
            let c1 = min(Self.cols - 1, Int((mcx + sway + half).rounded()))
            if c0 <= c1 {
                for c in c0...c1 {
                    let glint = sin(Double(c) * 1.9 + Double(r) * 1.3 - t * 4.2)
                    if glint > 0.18 {
                        let hot = glint > 0.75
                        cv.set(r, c, .hex(hot ? "#FFF5D6" : "#E8D9B0"), hot ? 0.94 : 0.78)
                    }
                }
            }
        }
        return cv
    }

    // 5. 密文色散 · Cipher Dispersion (Pulsing laser + 7 high-speed streaming spectral bit lanes)
    private func buildPrismCipher(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#06080D"), fg: .hex("#EEF4FF"), acc: .hex(accentHex ?? "#E65F5C"))
        let bgRamp = ["#0C111B", "#111826", "#0E131F", "#0B0F17"]
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let radial = hypot((Double(c) - 40.0) / 44.0, (Double(r) - 22.0) / 24.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, radial))
            }
        }

        // Glass slab (cols 28..34, rows 12..33) with sweeping internal caustic reflection
        let sc0 = 28, sc1 = 34, sr0 = 12, sr1 = 33
        let causticShift = posMod(t * 3.2, 16.0)
        for r in sr0...sr1 {
            for c in sc0...sc1 {
                if c == sc0 {
                    cv.set(r, c, .hex("#DCE8FA"), 0.90)
                } else if c == sc1 {
                    cv.set(r, c, .hex("#4F74A8"), 0.78)
                } else if r == sr0 || r == sr1 {
                    cv.set(r, c, .hex("#8EA6C8"), 0.70)
                } else {
                    cv.set(r, c, .hex(c < 31 ? "#172338" : "#121C2E"), 0.40)
                }
            }
        }
        for i in 0..<8 {
            let rr = sr0 + 2 + Int(posMod(Double(i) + causticShift, Double(sr1 - sr0 - 3)))
            let cc = sc0 + 1 + (i % 5)
            cv.blend(rr, cc, .hex("#7FA4D4"), t: 0.65, lit: 0.68)
        }

        // Incident white laser beam with racing photon pulses
        let enterR = 23
        let pulsePos = posMod(t * 18.0, 26.0) + 2.0
        for c in 2..<sc0 {
            let rr = Int((29.0 - Double(c - 2) * Double(29 - enterR) / Double(sc0 - 2)).rounded())
            let dist = abs(Double(c) - pulsePos)
            let isPulse = dist < 2.2
            cv.set(rr, c, .hex(isPulse ? "#FFFFFF" : "#E2E8F0"), isPulse ? 1.0 : 0.78)
            if isPulse {
                cv.blend(rr - 1, c, .hex("#BAE6FD"), t: 0.45, lit: 0.55)
            }
        }
        for c in (sc0 + 1)..<sc1 {
            let glow = 0.80 + 0.20 * sin(t * 6.0 - Double(c) * 0.8)
            cv.set(enterR, c, .hex("#E6F0FF"), glow)
        }

        // 7 parallel spectral cipher streams firing bit-packets rightward at distinct velocities
        let spectrum = ["#E65F5C", "#F28F3B", "#F5CB5C", "#52B788", "#38BDF8", "#5E60CE", "#9D4EDD"]
        let speeds: [Double] = [7.8, 5.6, 9.2, 6.4, 8.5, 5.1, 7.1]
        let baseLengths = [34, 29, 39, 26, 36, 24, 32]

        for i in 0..<spectrum.count {
            let rr = 17 + i * 2
            let sCol = RGB.hex(spectrum[i])
            let stepDir = rr >= enterR ? 1 : -1
            var fr = enterR
            while fr != rr {
                cv.set(fr, sc1 + 1, sCol.mixed(with: .hex("#FFFFFF"), t: 0.28), 0.74)
                fr += stepDir
            }
            cv.set(rr, sc1 + 1, sCol.mixed(with: .hex("#FFFFFF"), t: 0.35), 0.84)

            let dynLen = baseLengths[i] + Int((3.0 * sin(t * 1.3 + Double(i))).rounded())
            let streamOffset = t * speeds[i] + Double(i) * 3.7
            let packetHead = Int(posMod(streamOffset * 1.15, Double(max(12, dynLen))))

            for k in 0..<dynLen {
                let c = sc1 + 2 + k
                if c >= Self.cols - 2 { break }
                // Moving binary cipher gaps
                let bitSlot = Int(floor(Double(k) - streamOffset))
                let bitOn = ((bitSlot &* 7 &+ i &* 5) & 7) != 0 && !(k > dynLen / 2 && (bitSlot & 3) == 0)
                if !bitOn { continue }

                let isHead = abs(k - packetHead) <= 1
                let col = isHead ? sCol.mixed(with: .hex("#FFFFFF"), t: 0.62) : sCol
                let lv = isHead ? 0.98 : (k < dynLen * 2 / 3 ? 0.88 : 0.68)
                cv.set(rr, c, col, lv)
            }
        }
        return cv
    }

    // 6. 智核晶格 · Neural Reasoning Lattice (Propagating synaptic token pulses + firing nodes)
    private func buildNeuralLattice(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#060B12"), fg: .hex("#E8F3FA"), acc: .hex(accentHex ?? "#F4B95A"))
        let bgRamp = ["#0A111A", "#111E2E", "#0D1724", "#0A111A"]
        let cx0 = 39.5, cy0 = 25.0
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - cx0) / 40.0, (Double(r) - cy0) / 22.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, d))
            }
        }

        let layerCols = [12, 24, 39, 55, 67]
        let layerRows: [[Int]] = [
            [18, 25, 32],
            [15, 21, 29, 35],
            [14, 20, 25, 30, 36],
            [15, 21, 29, 35],
            [18, 25, 32],
        ]

        // Forward inference wave sweeping across layers 0 -> 4 every 3.6 seconds
        let waveLayerPos = posMod(t * 1.15, 4.6)

        for li in 0..<(layerCols.count - 1) {
            let x1 = layerCols[li], x2 = layerCols[li + 1]
            let segProg = waveLayerPos - Double(li)
            for y1 in layerRows[li] {
                for y2 in layerRows[li + 1] where abs(y1 - y2) <= 9 {
                    let isPrimary = (y1 == 25 || y2 == 25) || ((y1 + y2) % 2 == 0)
                    let steps = max(1, x2 - x1)
                    for step in 1..<steps {
                        let u = Double(step) / Double(steps)
                        let gx = x1 + step
                        let gy = Int((Double(y1) * (1.0 - u) + Double(y2) * u).rounded())
                        guard gy >= 12 && gy <= 38 else { continue }

                        var col = RGB.hex(isPrimary ? (li == 0 || li == 3 ? "#265673" : "#3885A3") : "#182C40")
                        var lv = isPrimary ? 0.50 : 0.24

                        // Traveling synaptic signal packet along pathway
                        let pulseDist = abs(u - segProg)
                        if isPrimary && pulseDist < 0.22 {
                            let boost = 1.0 - pulseDist / 0.22
                            let packetCol = (li == 1 || li == 2) ? RGB.hex("#FDE68A") : RGB.hex("#7DD3FC")
                            col = col.mixed(with: packetCol, t: 0.85 * boost)
                            lv = max(lv, 0.55 + 0.43 * boost)
                        }
                        cv.set(gy, gx, col, lv)
                    }
                }
            }
        }

        // Expanding reasoning halo around singularity core (39, 25)
        let ringR = 2.2 + posMod(t * 2.4, 7.5)
        let ringFade = max(0.0, 1.0 - (ringR - 2.2) / 7.5)
        for r in 16...34 {
            for c in 30...48 {
                let d = hypot(Double(c - 39), Double(r - 25))
                if abs(d - ringR) < 0.65 && ringFade > 0.15 {
                    cv.blend(r, c, .hex("#F4B95A"), t: 0.36 * ringFade, lit: 0.52 * ringFade)
                }
            }
        }

        // Sculpted node clusters flaring as inference wave arrives at each layer
        for (li, lx) in layerCols.enumerated() {
            let layerFire = max(0.0, 1.0 - abs(waveLayerPos - Double(li)) * 1.4)
            for ly in layerRows[li] {
                let isCore = (li == 2 && ly == 25)
                let isMid = (li == 2) || (ly == 25)
                for dr in -1...1 {
                    for dc in -1...1 {
                        if !isCore && (abs(dr) + abs(dc) > 1) { continue }
                        let rr = ly + dr, cc = lx + dc
                        if isCore {
                            let corePulse = 0.88 + 0.12 * sin(t * 4.0)
                            if dr == 0 && dc == 0 {
                                cv.set(rr, cc, .hex("#FFF8DE"), 1.0)
                            } else {
                                let cHex = abs(dr) + abs(dc) == 1 ? "#F4B95A" : "#82D1E8"
                                cv.set(rr, cc, .hex(cHex), 0.94 * corePulse)
                            }
                        } else if isMid {
                            let base = RGB.hex(dr == 0 && dc == 0 ? "#CBEBF7" : "#4DA3C4")
                            let fired = base.mixed(with: .hex("#FFE8A3"), t: 0.65 * layerFire)
                            cv.set(rr, cc, fired, (dr == 0 && dc == 0 ? 0.88 : 0.68) + 0.12 * layerFire)
                        } else {
                            let base = RGB.hex(dr == 0 && dc == 0 ? "#82B3CE" : "#2B4F6B")
                            let fired = base.mixed(with: .hex("#BAE6FD"), t: 0.70 * layerFire)
                            cv.set(rr, cc, fired, (dr == 0 && dc == 0 ? 0.70 : 0.44) + 0.25 * layerFire)
                        }
                    }
                }
            }
        }
        return cv
    }

    // 7. 光刻晶圆 · Silicon Lithography Wafer (High-speed bus packets + EUV lithography scan + live cores)
    private func buildSiliconWafer(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#070A0F"), fg: .hex("#F1F5F9"), acc: .hex(accentHex ?? "#E09F3E"))
        let bgRamp = ["#0D131E", "#141D2D", "#101622", "#0C1018"]
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - 39.5) / 40.0, (Double(r) - 25.0) / 22.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, d))
            }
        }

        // Horizontal copper micro-buses with racing golden data packets
        let busRows = [18, 22, 28, 32]
        for (bi, r) in busRows.enumerated() {
            let speed = 12.0 + Double(bi) * 2.5
            let leftPacket = 8 + Int(posMod(t * speed + Double(bi) * 5.0, 21.0))
            let rightPacket = 52 + Int(posMod(t * speed + Double(bi) * 4.0, 21.0))

            for c in 8..<29 {
                let isPkt = abs(c - leftPacket) <= 1
                cv.set(r, c, .hex(isPkt ? "#FFF3B0" : (c < 21 ? "#5A4A2E" : "#9C7A3C")), isPkt ? 0.98 : (c < 21 ? 0.42 : 0.66))
            }
            for c in 51..<72 {
                let isPkt = abs(c - rightPacket) <= 1
                cv.set(r, c, .hex(isPkt ? "#FFF3B0" : (c < 59 ? "#9C7A3C" : "#5A4A2E")), isPkt ? 0.98 : (c < 59 ? 0.66 : 0.42))
            }
        }

        // Vertical lower I/O pin traces (rows 36..41)
        for (vi, vc) in [34, 39, 45].enumerated() {
            let pktR = 36 + Int(posMod(t * 7.0 + Double(vi) * 2.0, 5.0))
            for r in 36...40 {
                let hot = (r == pktR)
                cv.set(r, vc, .hex(hot ? "#FDE68A" : "#6E5831"), hot ? 0.92 : 0.44)
            }
        }

        // Precision 22x21 silicon die (rows 15..35, cols 29..50) + sweeping EUV scanner bar
        let scanCol = 30.0 + 19.0 * (0.5 + 0.5 * sin(t * 1.15))
        let sheenHexes = ["#2A4D69", "#3B6E8C", "#4B86A8", "#5FA8C4"]

        for r in 15...35 {
            for c in 29...50 {
                let inBorder = (r == 15 || r == 35 || c == 29 || c == 50)
                if inBorder {
                    cv.set(r, c, .hex("#94A3B8"), 0.74)
                    continue
                }
                let isStreet = ((r - 16) % 5 == 4) || ((c - 30) % 5 == 4)
                if isStreet {
                    cv.set(r, c, .hex("#1E293B"), 0.30)
                    continue
                }
                let ir = (r - 16) / 5
                let ic = (c - 30) / 5
                var tileCol: RGB
                var tileLit: Double
                if (ir == 1 || ir == 2) && (ic == 1 || ic == 2) {
                    let subPulse = 0.5 + 0.5 * sin(t * 3.6 + Double(r * 3 + c * 5))
                    let isHot = subPulse > 0.62
                    tileCol = RGB.hex(isHot ? "#FFF0A8" : "#E09F3E")
                    tileLit = isHot ? 0.98 : 0.80
                } else {
                    let activeCell = Int(floor(t * 2.8)) % 12 == (ir * 4 + ic) % 12
                    tileCol = RGB.hex(sheenHexes[(ir + ic) % 4])
                    if activeCell {
                        tileCol = tileCol.mixed(with: .hex("#93E2FA"), t: 0.55)
                    }
                    tileLit = activeCell ? 0.86 : 0.64
                }

                // EUV lithography scan line highlight
                let scanDist = abs(Double(c) - scanCol)
                if scanDist < 1.3 {
                    let s = 1.0 - scanDist / 1.3
                    tileCol = tileCol.mixed(with: .hex("#E0F2FE"), t: 0.48 * s)
                    tileLit = max(tileLit, 0.88 * s)
                }
                cv.set(r, c, tileCol, tileLit)
            }
        }
        return cv
    }

    // 8. 量子晶盾 · Quantum Lattice Vault (Streaming cipher blocks + perimeter shield pulse + core rings)
    private func buildQuantumVault(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#060B0F"), fg: .hex("#E8F7F9"), acc: .hex(accentHex ?? "#F59E0B"))
        let bgRamp = ["#0B141B", "#11202B", "#0D1820", "#0A1217"]
        let cx0 = 39.5, cy0 = 25.0
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - cx0) / 40.0, (Double(r) - cy0) / 22.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, d))
            }
        }

        // Flanking encrypted data streams flowing inward toward the shield
        let streamRows = [19, 23, 27, 31]
        for (si, r) in streamRows.enumerated() {
            let shift = Int(floor(t * (7.0 + Double(si) * 1.4)))
            let pktL = 6 + Int(posMod(t * 10.0 + Double(si) * 5.0, 21.0))
            let pktR = 73 - Int(posMod(t * 10.0 + Double(si) * 5.0 + 3.0, 21.0))
            for c in 6..<27 {
                if (c - shift + r) % 3 != 0 {
                    let hot = abs(c - pktL) <= 1
                    cv.set(r, c, .hex(hot ? "#A5F3FC" : (c < 20 ? "#1E4E5F" : "#2E7D8C")), hot ? 0.95 : (c < 20 ? 0.42 : 0.70))
                }
            }
            for c in 53..<74 {
                if (c + shift + r) % 3 != 0 {
                    let hot = abs(c - pktR) <= 1
                    cv.set(r, c, .hex(hot ? "#A5F3FC" : (c < 60 ? "#2E7D8C" : "#1E4E5F")), hot ? 0.95 : (c < 60 ? 0.70 : 0.42))
                }
            }
        }

        // Sculpted hexagonal crystal shield with orbiting perimeter pulse & breathing golden key core
        let orbitAng = posMod(t * 1.8, .pi * 2.0) - .pi
        let coreRing = 2.0 + 3.8 * (0.5 + 0.5 * sin(t * 2.2))

        for r in 14..<38 {
            let dy = Double(r - 14)
            let halfW = dy <= 11.0 ? 10.5 : 10.5 * (1.0 - pow((dy - 11.0) / 13.0, 1.15))
            let lx = Int((cx0 - halfW).rounded())
            let rx = Int((cx0 + halfW).rounded())
            guard lx <= rx else { continue }
            for c in lx...rx {
                let isBorder = (r == 14 || r == 15 || c <= lx + 1 || c >= rx - 1)
                if isBorder {
                    let ang = atan2(Double(r) - 24.5, Double(c) - cx0)
                    var dAng = abs(ang - orbitAng)
                    if dAng > .pi { dAng = 2.0 * .pi - dAng }
                    let rimBoost = max(0.0, 1.0 - dAng / 0.75)
                    let base = RGB.hex(Double(c) <= cx0 ? "#A5E8EE" : "#56B4C4")
                    cv.set(r, c, base.mixed(with: .hex("#FFFFFF"), t: 0.65 * rimBoost), 0.86 + 0.14 * rimBoost)
                } else {
                    let innerD = hypot(Double(c) - cx0, Double(r) - 24.5)
                    if innerD <= 2.3 {
                        let pulse = 0.85 + 0.15 * sin(t * 4.2)
                        cv.set(r, c, .hex(innerD < 1.25 ? "#FFF6D6" : "#F59E0B"), pulse)
                    } else if abs(innerD - coreRing) < 0.75 {
                        cv.set(r, c, .hex("#67E8F9"), 0.82)
                    } else if innerD <= 5.6 && (abs(Double(c) - cx0) <= 1.2 || abs(Double(r) - 24.5) <= 1.0) {
                        cv.set(r, c, .hex("#3898A8"), 0.72)
                    } else {
                        cv.set(r, c, .hex(Double(c) < cx0 ? "#16313E" : "#112630"), 0.40)
                    }
                }
            }
        }
        return cv
    }

    // 9. 时间星盘 · The Compounding Astrolabe (Rotating celestial rings + falling sand + bar wave)
    private func buildGoldenAstrolabe(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#0A0908"), fg: .hex("#F5ECE0"), acc: .hex(accentHex ?? "#E8B656"))
        let bgRamp = ["#1F1A15", "#1A1612", "#161310", "#12100E"]
        let cx0 = 39.5, cy0 = 25.5
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - cx0) / 38.0, (Double(r) - cy0) / 22.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, d))
            }
        }

        // Astrolabe brass rings + counter-rotating inner ticks
        let outerRot = t * 0.24
        let innerRot = -t * 0.42
        for r in 11..<40 {
            for c in 24..<56 {
                let d = hypot(Double(c) - cx0, Double(r) - cy0)
                if d >= 11.8 && d <= 12.6 {
                    cv.set(r, c, .hex("#735329"), 0.58)
                } else if d >= 9.1 && d <= 9.7 {
                    let ang = atan2(Double(r) - cy0, Double(c) - cx0) - innerRot
                    if Int(floor(posMod(ang, .pi * 2.0) * 6.0)) % 2 == 0 {
                        cv.set(r, c, .hex("#6E5029"), 0.46)
                    }
                }
            }
        }

        // 12 rotating golden degree beads on outer ring + 1 bright orbital pointer
        for i in 0..<12 {
            let rad = Double(i) * (.pi / 6.0) + outerRot
            let tx = Int((cx0 + cos(rad) * 12.2).rounded())
            let ty = Int((cy0 + sin(rad) * 12.2).rounded())
            let isNorth = (i == 0)
            cv.set(ty, tx, .hex(isNorth ? "#FFF5CC" : "#EBBF6E"), isNorth ? 0.98 : 0.88)
        }

        // Flanking compounding wing bars with ascending golden harmonic wave
        let wingBars: [(bx: Int, bot: Int, top: Int, hex: String)] = [
            (9, 38, 36, "#382D20"), (12, 38, 35, "#4A3A27"), (15, 38, 33, "#614B2F"),
            (18, 38, 30, "#806138"), (21, 38, 27, "#9C7540"), (57, 38, 27, "#9C7540"),
            (60, 38, 24, "#B88946"), (63, 38, 21, "#D4A04D"), (66, 38, 18, "#EBB858"),
            (69, 38, 14, "#F7D98C"),
        ]
        let activeBar = posMod(t * 1.6, Double(wingBars.count + 3))
        for (bi, bar) in wingBars.enumerated() {
            let glow = max(0.0, 1.0 - abs(Double(bi) - activeBar) * 0.75)
            for r in bar.top...bar.bot {
                for w in 0..<2 {
                    let isCrest = (r == bar.top)
                    var col = RGB.hex(isCrest && bar.bx >= 63 ? "#FFF0BE" : bar.hex)
                    if isCrest && glow > 0.1 {
                        col = col.mixed(with: .hex("#FFF8D6"), t: 0.75 * glow)
                    } else if glow > 0.1 {
                        col = col.mixed(with: .hex("#F0B85A"), t: 0.32 * glow)
                    }
                    let baseLit = bar.bx >= 60 ? 0.86 : 0.52
                    cv.set(r, bar.bx + w, col, min(1.0, baseLit + 0.35 * glow))
                }
            }
        }

        // Central pixel hourglass with continuously trickling golden sand grains
        let hg = [
            "CCCCCCCCCC",
            ".BBBBBBBB.",
            ".bLGGGGgb.",
            "..bLgSHb..",
            "...bLHb...",
            "....b@b...",
            "....bHb...",
            "...bLgGb..",
            "..bLgSHgb.",
            ".bLSSHHSSb",
            ".BBBBBBBB.",
            "CCCCCCCCCC",
        ]
        let hgMap: [Character: String] = [
            "C": "#F6DFAA", "B": "#C49144", "b": "#785527", "L": "#9BB2C7",
            "G": "#364352", "g": "#242D38", "S": "#F0A832", "H": "#FFE89E", "@": "#FFF5CC",
        ]
        let hsx = 35, hsy = 19
        for (r, row) in hg.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                if let hx = hgMap[ch] {
                    cv.set(hsy + r, hsx + c, .hex(hx), 0.94)
                }
            }
        }
        // Falling sand stream in hourglass neck & lower chamber (col 39..40, rows 24..28)
        let grainPhase = Int(floor(t * 9.0))
        for sr in 24...28 {
            let litGrain = ((sr + grainPhase) % 2 == 0)
            cv.set(sr, 39, .hex(litGrain ? "#FFF7D6" : "#D99228"), litGrain ? 0.98 : 0.72)
        }
        return cv
    }

    // 10. 静默纪念碑 · Silent Monolith Vigil (Dancing vigil flame + rising embers + rippling pool)
    private func buildMonolithVigil(t: Double, accentHex: String?) -> PixelCanvas {
        var cv = PixelCanvas(bg: .hex("#0A090C"), fg: .hex("#F2EFF7"), acc: .hex(accentHex ?? "#F59E0B"))
        let bgRamp = ["#121115", "#1B1920", "#151419", "#100F12"]
        let cx0 = 39.5, cy0 = 25.0
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - cx0) / 38.0, (Double(r) - cy0) / 22.0)
                cv.grid[r][c] = quantizeMix(bgRamp, min(1.0, d))
            }
        }

        // Basalt monolith spire (rows 14..35, cols 36..43)
        for r in 14..<36 {
            for c in 36..<44 {
                if c == 36 {
                    cv.set(r, c, .hex("#8C8794"), 0.62)
                } else if c == 43 {
                    cv.set(r, c, .hex("#2A2830"), 0.30)
                } else if r == 14 {
                    cv.set(r, c, .hex("#D6D2DC"), 0.85)
                } else {
                    cv.set(r, c, RGB.hex("#5A5663").mixed(with: .hex("#35323B"), t: Double(c - 36) / 7.0), 0.45)
                }
            }
        }

        // Organic flickering vigil flame + warm halo on surrounding basalt
        let flickerA = 0.5 + 0.5 * sin(t * 5.2 + sin(t * 2.3))
        let flickerB = 0.5 + 0.5 * cos(t * 6.4)
        cv.set(20, 39, RGB.hex("#FCE7B2").mixed(with: .hex("#FFFFFF"), t: 0.35 * flickerA), 0.98)
        cv.set(20, 40, RGB.hex("#F59E0B").mixed(with: .hex("#FDE68A"), t: 0.45 * flickerB), 0.95)
        cv.set(21, 39, .hex("#FFF7DC"), 1.0)
        cv.set(21, 40, RGB.hex("#FBBF24").mixed(with: .hex("#FFF3C4"), t: 0.40 * flickerA), 0.96)
        if flickerA > 0.55 {
            cv.blend(19, 39 + (flickerB > 0.5 ? 0 : 1), .hex("#F59E0B"), t: 0.55 * flickerA, lit: 0.78)
        }

        // Rising golden sky-lantern embers floating upward from monolith
        for idx in 0..<5 {
            let period = 7.0 + Double(idx) * 1.1
            let u = posMod(t + Double(idx) * 1.9, period) / period
            let er = Int((18.0 - u * 14.0).rounded())
            let sway = 2.6 * sin(u * 4.5 + Double(idx) * 2.0)
            let ec = Int((39.5 + sway + Double(idx - 2) * 1.8).rounded())
            let fade = sin(u * .pi)
            if er >= 3 && er < 19 && fade > 0.15 {
                cv.blend(er, ec, .hex("#FCD34D"), t: 0.82 * fade, lit: 0.88 * fade)
            }
        }

        // Stepped podium + flanking breathing lanterns
        for c in 28..<52 { cv.set(36, c, .hex("#686370"), 0.52) }
        for c in 22..<58 { cv.set(37, c, .hex("#48444F"), 0.38) }
        for c in 16..<64 { cv.set(38, c, .hex("#2E2B33"), 0.26) }

        let lanternBreath = 0.72 + 0.28 * sin(t * 2.4)
        for lx in [24, 55] {
            cv.set(35, lx, .hex("#FBBF24"), 0.94 * lanternBreath)
            cv.blend(34, lx, .hex("#F59E0B"), t: 0.35 * lanternBreath, lit: 0.48)
        }

        // Rippling reflection pool beneath podium (rows 39..43)
        for r in 39...43 {
            let depth = Double(r - 38)
            for c in 18..<62 {
                let ripple = sin(Double(c) * 0.55 - t * 2.3 + depth * 1.2)
                if abs(c - 39) <= 2 && ripple > -0.1 {
                    cv.blend(r, c, .hex("#D97706"), t: 0.42 * (1.0 - depth / 6.5), lit: 0.52)
                } else if (abs(c - 24) <= 1 || abs(c - 55) <= 1) && ripple > 0.1 {
                    cv.blend(r, c, .hex("#B45309"), t: 0.36 * (1.0 - depth / 6.5), lit: 0.42)
                } else if ripple > 0.65 {
                    cv.blend(r, c, .hex("#2E2C38"), t: 0.40, lit: 0.20)
                }
            }
        }
        return cv
    }

    // Fallback: static mosaic_board + live starlight & wave, or full-screen living 80x45 totem field
    private func buildFallbackCanvas(theme: DailyTheme?, t: Double) -> PixelCanvas {
        let bg = RGB.hex(theme?.palette.bg_hex ?? theme?.mosaic_board?.board_bg ?? "#080D16")
        let fg = RGB.hex(theme?.palette.fg_hex ?? "#EEF4FF")
        let acc = RGB.hex(theme?.palette.accent_hex ?? "#6FD3B8")
        var cv = PixelCanvas(bg: bg, fg: fg, acc: acc)

        if let board = theme?.mosaic_board, isValidBoard(board) {
            let pal = board.palette_hexes.prefix(4096).map { RGB.hex($0, fallback: bg) }
            let maxR = min(Self.rows, board.cells.count)
            for r in 0..<maxR {
                let row = board.cells[r]
                let maxC = min(Self.cols, row.count)
                let litBytes = r < board.lit_rows.count ? Array(board.lit_rows[r].utf8.prefix(maxC)) : []
                for c in 0..<maxC {
                    let idx = row[c]
                    let col = (idx >= 0 && idx < pal.count) ? pal[idx] : bg
                    let byte = c < litBytes.count ? litBytes[c] : 48
                    let lv = (byte >= 48 && byte <= 57) ? Double(byte - 48) / 9.0 : 0.0
                    let wave = 0.5 + 0.5 * sin(Double(c) * 0.16 - t * 1.8 + Double(r) * 0.12)
                    let boosted = lv >= 0.4 ? col.mixed(with: fg, t: 0.14 * wave) : col
                    cv.set(r, c, boosted, min(1.0, lv + (lv >= 0.4 ? 0.15 * wave : 0.0)))
                }
            }
            drawShootingStar(in: &cv, t: t, period: 8.0, seedOffset: 5, maxRow: 20)
            return cv
        }

        // Full-screen 80x45 living starfield + centered 2x-scaled 11x11 totem
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                let d = hypot((Double(c) - 39.5) / 42.0, (Double(r) - 22.0) / 24.0)
                cv.grid[r][c] = bg.mixed(with: RGB(0, 0, 0), t: 0.35 * min(1.0, d))
            }
        }
        let rawRows = theme?.totem_rows
        let tRows = (rawRows != nil && isValidTotemRows(rawRows!)) ? rawRows! : Self.fallbackTotem
        let th = tRows.count
        let tw = tRows.map(\.count).max() ?? 11
        let startR = max(11, (Self.rows - th * 2) / 2 + 1)
        let startC = max(4, (Self.cols - tw * 2) / 2)
        let pulse = 0.5 + 0.5 * sin(t * 2.2)

        for (r, row) in tRows.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                let isKey = (ch == "@" || ch == "*")
                let col = isKey ? acc.mixed(with: .hex("#FFFFFF"), t: 0.25 * pulse) : fg.mixed(with: acc, t: 0.20)
                let lv = isKey ? 0.98 : 0.80
                for dr in 0..<2 {
                    for dc in 0..<2 {
                        cv.set(startR + r * 2 + dr, startC + c * 2 + dc, col, lv)
                    }
                }
            }
        }
        drawShootingStar(in: &cv, t: t, period: 7.0, seedOffset: 3, maxRow: 20)
        return cv
    }

    private func buildLivingScene(theme: DailyTheme?, t: Double, showClock: Bool) -> PixelCanvas {
        let sid = theme?.scene_id ?? ""
        let accHex = theme?.palette.accent_hex
        var canvas: PixelCanvas
        switch sid {
        case "orbital_horizon":
            canvas = buildOrbitalHorizon(t: t, accentHex: accHex)
        case "fuji_dawn":
            canvas = buildFujiDawn(t: t, accentHex: accHex)
        case "aurora_magnetosphere":
            canvas = buildAurora(t: t, accentHex: accHex)
        case "tidal_cycle":
            canvas = buildTidalCycle(t: t, accentHex: accHex)
        case "prism_cipher":
            canvas = buildPrismCipher(t: t, accentHex: accHex)
        case "neural_lattice":
            canvas = buildNeuralLattice(t: t, accentHex: accHex)
        case "silicon_wafer":
            canvas = buildSiliconWafer(t: t, accentHex: accHex)
        case "quantum_vault":
            canvas = buildQuantumVault(t: t, accentHex: accHex)
        case "golden_astrolabe":
            canvas = buildGoldenAstrolabe(t: t, accentHex: accHex)
        case "monolith_vigil":
            canvas = buildMonolithVigil(t: t, accentHex: accHex)
        default:
            return buildFallbackCanvas(theme: theme, t: t)
        }

        let dateStr = theme?.date ?? "2026-12-06"
        let seed = dateStr.unicodeScalars.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1.value) }
        let ad = resolveArtDirection(for: theme)
        applyArtDirection(to: &canvas, sceneId: sid, ad: ad, dateSeed: seed, t: t, showClock: showClock)
        return canvas
    }

    // MARK: - Live Rounded-Pixel Clock on the 80x45 Grid

    private func stampLiveClock(on canvas: inout PixelCanvas, t: Double, animated: Bool) {
        let now = Date()
        let comps = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        var hour = comps.hour ?? 0
        if !payload.prefs.use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let minute = comps.minute ?? 0
        let secFrac = Double(comps.nanosecond ?? 0) / 1_000_000_000.0 + Double((comps.second ?? 0) % 2)
        let currentChars = Array(String(format: "%02d:%02d", hour, minute))

        if activeTimeChars.isEmpty {
            activeTimeChars = currentChars
            prevTimeChars = currentChars
        } else if currentChars != activeTimeChars {
            prevTimeChars = activeTimeChars
            activeTimeChars = currentChars
            minuteTransitionStart = t
        }

        let wipeProgress = animated ? min(1.0, max(0.0, (t - minuteTransitionStart) / 0.45)) : 1.0
        let startRow = 3

        // Gently calm any bright background pixels directly under the clock zone so digits stay effortless to read
        for r in 2...10 {
            for c in 25...54 where canvas.lit[r][c] > 0.30 {
                let bgSample = canvas.grid[1][c]
                canvas.grid[r][c] = canvas.grid[r][c].mixed(with: bgSample, t: 0.72)
                canvas.lit[r][c] = 0.16
            }
        }

        let widths = currentChars.compactMap { Self.digits[$0]?.first?.count }
        guard widths.count == currentChars.count else { return }
        let totalW = widths.reduce(0, +) + (currentChars.count - 1) * 2
        var cx = (Self.cols - totalW) / 2
        let colonPulse = animated ? (0.42 + 0.58 * (0.5 + 0.5 * cos(secFrac * .pi))) : 0.92

        for (idx, ch) in currentChars.enumerated() {
            guard let mat = Self.digits[ch], let w = mat.first?.count else { continue }
            let prevCh = idx < prevTimeChars.count ? prevTimeChars[idx] : ch
            let prevMat = Self.digits[prevCh] ?? mat
            let changed = (prevCh != ch && wipeProgress < 1.0)

            for r in 0..<mat.count {
                let useNew = !changed || (Double(r) / Double(mat.count) <= wipeProgress)
                let rowStr = Array(useNew ? mat[r] : prevMat[r])
                for c in 0..<min(w, rowStr.count) where rowStr[c] == "1" {
                    let gx = cx + c
                    let gy = startRow + r
                    if ch == ":" {
                        let col = canvas.grid[gy][gx].mixed(with: canvas.acc, t: colonPulse)
                        canvas.set(gy, gx, col, 0.35 + 0.63 * colonPulse)
                    } else {
                        let isWipeEdge = changed && abs(Double(r) / Double(mat.count) - wipeProgress) < 0.18
                        let col = isWipeEdge ? canvas.acc.mixed(with: canvas.fg, t: 0.5) : canvas.fg
                        canvas.set(gy, gx, col, 0.94)
                    }
                }
            }
            cx += w + 2
        }
    }

    // MARK: - Crisp Active-Matrix Rounded-Pixel Sprite Renderer

    private func ensureSpriteResolution(tilePx: Int, gapPx: Int) {
        if tilePx != spriteTilePx || gapPx != spriteGapPx {
            spriteTilePx = tilePx
            spriteGapPx = gapPx
            tileSprites.removeAll(keepingCapacity: true)
            warmTileSprites.removeAll(keepingCapacity: true)
            glowSprites.removeAll(keepingCapacity: true)
            warmGlowSprites.removeAll(keepingCapacity: true)
        } else {
            if tileSprites.count > 4096 {
                warmTileSprites = tileSprites
                tileSprites.removeAll(keepingCapacity: true)
            }
            if glowSprites.count > 512 {
                warmGlowSprites = glowSprites
                glowSprites.removeAll(keepingCapacity: true)
            }
        }
    }

    private func tileSprite(for rgb: RGB, tier: Int) -> CGImage? {
        let rq = UInt32(rgb.r >> 3)
        let gq = UInt32(rgb.g >> 3)
        let bq = UInt32(rgb.b >> 3)
        let key = (rq << 12) | (gq << 7) | (bq << 2) | UInt32(tier & 0x3)
        if let cached = tileSprites[key] { return cached }
        if let warm = warmTileSprites[key] {
            tileSprites[key] = warm
            return warm
        }

        let tPx = max(3, spriteTilePx)
        let shadowDrop = max(1, min(4, spriteGapPx / 2))
        let hPx = tPx + shadowDrop
        guard let ctx = CGContext(
            data: nil,
            width: tPx,
            height: hPx,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgbSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let qRGB = RGB(Int(rq << 3) | 4, Int(gq << 3) | 4, Int(bq << 3) | 4)
        let topLift = tier == 2 ? 0.17 : (tier == 1 ? 0.13 : 0.05)
        let botShade = tier == 2 ? 0.11 : (tier == 1 ? 0.14 : 0.08)
        let topCol = qRGB.mixed(with: RGB(255, 255, 255), t: topLift).nsColor().cgColor
        let botCol = qRGB.mixed(with: RGB(0, 0, 0), t: botShade).nsColor().cgColor

        let tileRect = CGRect(x: 0, y: CGFloat(shadowDrop), width: CGFloat(tPx), height: CGFloat(tPx))
        let radius = max(0.8, CGFloat(tPx) * 0.24)

        // Active-matrix recessed groove shadow
        let shadowRect = CGRect(x: 0, y: 0, width: CGFloat(tPx), height: CGFloat(tPx))
        ctx.setFillColor(NSColor.black.withAlphaComponent(tier >= 1 ? 0.42 : 0.26).cgColor)
        ctx.addPath(CGPath(roundedRect: shadowRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()

        // Anodized vertical tile face gradient
        let tilePath = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()
        if let grad = CGGradient(colorsSpace: srgbSpace, colors: [botCol, topCol] as CFArray, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: tileRect.minY),
                end: CGPoint(x: 0, y: tileRect.maxY),
                options: []
            )
        }
        ctx.restoreGState()

        // Crisp inner bevel specular rim
        if tPx >= 6 {
            let lw = max(0.75, CGFloat(tPx) * 0.035)
            let rimRect = tileRect.insetBy(dx: lw * 0.6, dy: lw * 0.6)
            let rimAlpha: CGFloat = tier == 2 ? 0.26 : (tier == 1 ? 0.18 : 0.06)
            ctx.addPath(CGPath(roundedRect: rimRect, cornerWidth: max(0.5, radius - lw * 0.6), cornerHeight: max(0.5, radius - lw * 0.6), transform: nil))
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(rimAlpha).cgColor)
            ctx.setLineWidth(lw)
            ctx.strokePath()
        }

        let img = ctx.makeImage()
        if let img = img { tileSprites[key] = img }
        return img
    }

    private func glowSprite(for rgb: RGB) -> CGImage? {
        let rq = UInt32(rgb.r >> 4)
        let gq = UInt32(rgb.g >> 4)
        let bq = UInt32(rgb.b >> 4)
        let key = (rq << 8) | (gq << 4) | bq
        if let cached = glowSprites[key] { return cached }
        if let warm = warmGlowSprites[key] {
            glowSprites[key] = warm
            return warm
        }

        let dim = 32
        guard let ctx = CGContext(
            data: nil,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgbSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let c = RGB(Int(rq << 4) | 8, Int(gq << 4) | 8, Int(bq << 4) | 8)
        let center = CGPoint(x: CGFloat(dim) * 0.5, y: CGFloat(dim) * 0.5)
        if let grad = CGGradient(
            colorsSpace: srgbSpace,
            colors: [
                c.nsColor(alpha: 0.26).cgColor,
                c.nsColor(alpha: 0.0).cgColor,
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(dim) * 0.5, options: [])
        }
        let img = ctx.makeImage()
        if let img = img { glowSprites[key] = img }
        return img
    }

    private func drawFullScreenPixelCanvas(in ctx: CGContext, canvas: PixelCanvas) {
        ctx.setFillColor(canvas.boardBg.nsColor().cgColor)
        ctx.fill(bounds)

        // Full-bleed square rounded pixels across 16:9, 16:10, ultrawide, and preview thumbnails
        let fitPitch = min(bounds.width / CGFloat(Self.cols), bounds.height / CGFloat(Self.rows))
        let fillPitch = max(bounds.width / CGFloat(Self.cols), bounds.height / CGFloat(Self.rows))
        let pitch = max(1.5, min(fillPitch, fitPitch * 1.18))
        let gap = max(0.35, pitch * (16.0 / 96.0))
        let tile = max(1.0, pitch - gap)

        let backing = min(3.0, max(1.0, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0))
        let tilePx = max(3, min(64, Int((tile * backing).rounded())))
        let gapPx = max(1, min(14, Int((gap * backing).rounded())))
        let shadowDropPt = CGFloat(max(1, min(4, gapPx / 2))) / CGFloat(tilePx) * tile
        ensureSpriteResolution(tilePx: tilePx, gapPx: gapPx)

        let gridW = CGFloat(Self.cols) * pitch
        let gridH = CGFloat(Self.rows) * pitch
        let originX = bounds.midX - gridW * 0.5
        let topY = bounds.midY + gridH * 0.5

        // Cover ultrawide/portrait margins seamlessly with matching physical dark rounded tiles
        let extraC = max(0, Int(ceil((bounds.width - gridW) * 0.5 / pitch)))
        let extraR = max(0, Int(ceil((bounds.height - gridH) * 0.5 / pitch)))

        var radiantCells: [(x: CGFloat, y: CGFloat, rgb: RGB)] = []
        radiantCells.reserveCapacity(160)

        for r in (-extraR)..<(Self.rows + extraR) {
            let yTile = topY - CGFloat(r + 1) * pitch + gap * 0.5
            if yTile + tile < bounds.minY || yTile - shadowDropPt > bounds.maxY { continue }

            let clampedR = max(0, min(Self.rows - 1, r))
            for c in (-extraC)..<(Self.cols + extraC) {
                let xTile = originX + CGFloat(c) * pitch + gap * 0.5
                if xTile + tile < bounds.minX || xTile > bounds.maxX { continue }

                let rgb: RGB
                let tier: Int
                if r >= 0 && r < Self.rows && c >= 0 && c < Self.cols {
                    rgb = canvas.grid[r][c]
                    let lv = canvas.lit[r][c]
                    tier = lv >= 0.84 ? 2 : (lv >= 0.28 ? 1 : 0)
                } else {
                    let edgeCol = c < 0 ? 0 : (c >= Self.cols ? Self.cols - 1 : c)
                    rgb = canvas.grid[clampedR][edgeCol].mixed(with: canvas.boardBg, t: 0.45)
                    tier = 0
                }

                if let spr = tileSprite(for: rgb, tier: tier) {
                    ctx.draw(spr, in: CGRect(x: xTile, y: yTile - shadowDropPt, width: tile, height: tile + shadowDropPt))
                }
                if tier == 2 {
                    radiantCells.append((xTile, yTile, rgb))
                }
            }
        }

        // Optical bloom pass for radiant pixels (stars, probes, sun glints, photon heads, clock colon)
        if tile >= 3.0 && !radiantCells.isEmpty {
            let haloRadius = tile * 1.15
            for item in radiantCells {
                if let gSpr = glowSprite(for: item.rgb) {
                    let cx = item.x + tile * 0.5
                    let cy = item.y + tile * 0.5
                    ctx.draw(gSpr, in: CGRect(x: cx - haloRadius, y: cy - haloRadius, width: haloRadius * 2.0, height: haloRadius * 2.0))
                }
            }
        }
    }

    // MARK: - Whisper-Quiet Breathing Editorial Inscription

    private func poeticSerifFont(size: CGFloat) -> NSFont {
        for name in ["STSongti-SC-Regular", "STSongti-SC-Light", "PingFangSC-Regular"] {
            if let f = NSFont(name: name, size: size) { return f }
        }
        return NSFont.systemFont(ofSize: size, weight: .light)
    }

    private func drawBreathingCaption(in ctx: CGContext, accent: RGB, t: Double, animated: Bool) {
        guard payload.prefs.showCaption, bounds.height >= 240, !cachedPoemLine.isEmpty else { return }

        // Breathing presence: visible on initial 9s, then softly surfaces for 10s every 26s cycle
        let alpha: CGFloat
        if !animated {
            alpha = 0.88
        } else if t < 9.5 {
            let fadeIn = easeInOutSine(min(1.0, t / 1.4))
            let fadeOut = easeInOutSine(min(1.0, max(0.0, (9.5 - t) / 1.8)))
            alpha = CGFloat(min(fadeIn, fadeOut))
        } else {
            let cycle = posMod(t - 9.5, 26.0)
            if cycle < 14.0 {
                alpha = 0.0
            } else {
                let u = cycle - 14.0 // 0..12s window
                let fadeIn = easeInOutSine(min(1.0, u / 2.0))
                let fadeOut = easeInOutSine(min(1.0, max(0.0, (12.0 - u) / 2.0)))
                alpha = CGFloat(min(fadeIn, fadeOut))
            }
        }
        guard alpha > 0.015 else { return }

        ctx.saveGState()
        ctx.setAlpha(alpha)

        // Whisper-soft bottom gradient veil (no boxed pill border, preserving full-bleed pixel aesthetic)
        let veilH = min(bounds.height * 0.16, 130.0)
        if let veil = CGGradient(
            colorsSpace: srgbSpace,
            colors: [
                NSColor.black.withAlphaComponent(0.46).cgColor,
                NSColor.black.withAlphaComponent(0.0).cgColor,
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                veil,
                start: CGPoint(x: bounds.midX, y: bounds.minY),
                end: CGPoint(x: bounds.midX, y: bounds.minY + veilH),
                options: []
            )
        }

        let poemSize = clamp(bounds.height * 0.019, min: 13.5, max: 22.0)
        let metaSize = clamp(bounds.height * 0.0125, min: 10.5, max: 14.5)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.75)
        shadow.shadowBlurRadius = 6.0
        shadow.shadowOffset = NSSize(width: 0, height: -1)

        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineBreakMode = .byTruncatingTail

        let boxW = min(bounds.width * 0.86, 980.0)
        let bottomPad = clamp(bounds.height * 0.026, min: 14.0, max: 28.0)

        let metaLine = cachedMetaLine
        let metaH = metaLine.isEmpty ? 0.0 : ceil(metaSize * 1.45)
        let poemH = ceil(poemSize * 1.48)

        if !metaLine.isEmpty {
            let metaAttr = NSAttributedString(
                string: metaLine,
                attributes: [
                    .font: NSFont.systemFont(ofSize: metaSize, weight: .regular),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.66),
                    .kern: 1.0,
                    .paragraphStyle: pStyle,
                    .shadow: shadow,
                ]
            )
            metaAttr.draw(
                with: CGRect(x: bounds.midX - boxW * 0.5, y: bounds.minY + bottomPad, width: boxW, height: metaH),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
        }

        let poemY = bounds.minY + bottomPad + (metaH > 0 ? metaH + max(4.0, bounds.height * 0.005) : 0)
        let poemCol = RGB(255, 255, 255).mixed(with: accent, t: 0.10).nsColor(alpha: 0.92)
        let poemAttr = NSAttributedString(
            string: cachedPoemLine,
            attributes: [
                .font: poeticSerifFont(size: poemSize),
                .foregroundColor: poemCol,
                .kern: 2.2,
                .paragraphStyle: pStyle,
                .shadow: shadow,
            ]
        )
        poemAttr.draw(
            with: CGRect(x: bounds.midX - boxW * 0.5, y: poemY, width: boxW, height: poemH),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )

        ctx.restoreGState()
    }

    // MARK: - Main Draw Entry

    public override func draw(_ rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }

        let anim = payload.prefs.enableShimmer
        let showClock = payload.prefs.showClock
        let sceneTime = anim ? elapsed : 0.0

        var canvas = buildLivingScene(theme: payload.theme, t: sceneTime, showClock: showClock)
        if showClock {
            stampLiveClock(on: &canvas, t: elapsed, animated: anim)
        }

        drawFullScreenPixelCanvas(in: ctx, canvas: canvas)
        drawBreathingCaption(in: ctx, accent: canvas.acc, t: elapsed, animated: anim)
    }
}
