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
            guard raw.utf8.count <= 32 else { return fallback }
            let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n\r"))
            guard s.utf8.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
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

    private static let galleryPalettes: [String: GalleryPaletteSpec] = [
        "ink_jade": GalleryPaletteSpec(bg: .hex("#0A1412"), tint: PixelRGB(110, 196, 170), accent: .hex("#6FD3B8"), fg: .hex("#EAF5F1"), strength: 0.56),
        "nocturne_indigo": GalleryPaletteSpec(bg: .hex("#0A0F1E"), tint: PixelRGB(124, 152, 228), accent: .hex("#8FB4FF"), fg: .hex("#EEF2FF"), strength: 0.54),
        "dusk_amber": GalleryPaletteSpec(bg: .hex("#15100C"), tint: PixelRGB(230, 170, 104), accent: .hex("#F0A854"), fg: .hex("#F7EFE4"), strength: 0.56),
        "porcelain_celadon": GalleryPaletteSpec(bg: .hex("#0E1617"), tint: PixelRGB(160, 205, 200), accent: .hex("#9ED9CF"), fg: .hex("#F1F7F6"), strength: 0.58),
        "vermilion_lacquer": GalleryPaletteSpec(bg: .hex("#160C0C"), tint: PixelRGB(214, 112, 92), accent: .hex("#E8644A"), fg: .hex("#F8EEEA"), strength: 0.52),
        "bronze_patina": GalleryPaletteSpec(bg: .hex("#12110D"), tint: PixelRGB(196, 170, 112), accent: .hex("#D9B36A"), fg: .hex("#F4EFE3"), strength: 0.56),
        "glacier_mist": GalleryPaletteSpec(bg: .hex("#0D1216"), tint: PixelRGB(184, 204, 220), accent: .hex("#BFD8EA"), fg: .hex("#F3F7FA"), strength: 0.54),
        "plum_twilight": GalleryPaletteSpec(bg: .hex("#120D17"), tint: PixelRGB(176, 142, 210), accent: .hex("#C79BF0"), fg: .hex("#F4EFF8"), strength: 0.52),
        "gallery_original": GalleryPaletteSpec(bg: .hex("#0B0F17"), tint: PixelRGB(0, 0, 0), accent: .hex("#E65F5C"), fg: .hex("#EEF4FF"), strength: 0.0),
    ]

    private static let digits160: [Character: [String]] = [
        "0": [".11111.", "11...11", "11...11", "11...11", "11...11", "11...11", "11...11", "11...11", "11...11", "11...11", ".11111."],
        "1": ["...11..", ".1111..", "...11..", "...11..", "...11..", "...11..", "...11..", "...11..", "...11..", "...11..", ".111111"],
        "2": [".11111.", "11...11", ".....11", ".....11", "....11.", "..111..", ".11....", "11.....", "11.....", "11...11", "1111111"],
        "3": [".11111.", "11...11", ".....11", ".....11", "..1111.", ".....11", ".....11", ".....11", ".....11", "11...11", ".11111."],
        "4": ["11...11", "11...11", "11...11", "11...11", "11...11", "1111111", ".....11", ".....11", ".....11", ".....11", ".....11"],
        "5": ["1111111", "11.....", "11.....", "11.....", "111111.", ".....11", ".....11", ".....11", ".....11", "11...11", ".11111."],
        "6": [".11111.", "11...11", "11.....", "11.....", "111111.", "11...11", "11...11", "11...11", "11...11", "11...11", ".11111."],
        "7": ["1111111", "11...11", ".....11", "....11.", "....11.", "...11..", "...11..", "..11...", "..11...", "..11...", "..11..."],
        "8": [".11111.", "11...11", "11...11", "11...11", ".11111.", "11...11", "11...11", "11...11", "11...11", "11...11", ".11111."],
        "9": [".11111.", "11...11", "11...11", "11...11", "11...11", ".111111", ".....11", ".....11", ".....11", "11...11", ".11111."],
        ":": ["...", "...", ".1.", "111", ".1.", "...", ".1.", "111", ".1.", "...", "..."],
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

    private enum ComposedPrimitive {
        case skyGradient(style: String, horizonRow: Int)
        case radialField(cx: Double, cy: Double, radius: Double)
        case starfield(density: String, maxRow: Int)
        case celestialBody(kind: String, cx: Double, cy: Double, radius: Double)
        case auroraCurtain(baseRow: Int, height: Int, waves: Int, speed: Double)
        case cloudBands(count: Int, minRow: Int, maxRow: Int, speed: Double)
        case planetaryLimb(cx: Double, apexRow: Int, curvature: Double, sunOffset: Double)
        case mountainRange(style: String, peaks: Int, mainCol: Int, peakRow: Int, baseRow: Int, snowLine: Double)
        case citySkyline(colStart: Int, colEnd: Int, baseRow: Int, maxHeight: Int, density: Double)
        case monolithStructure(kind: String, col: Int, topRow: Int, baseRow: Int, beacon: Bool)
        case bridgeSpan(row: Int, colStart: Int, colEnd: Int, towers: Int, train: Bool)
        case perspectiveGrid(horizonRow: Int, pulseSpeed: Double)
        case waterPlane(horizonRow: Int, style: String, waveSpeed: Double)
        case orbitArc(colStart: Int, colEnd: Int, baseRow: Int, archHeight: Int, actor: String)
        case concentricRings(cx: Double, cy: Double, rings: Int, outerRadius: Double, spinSpeed: Double, coreGlow: Bool)
        case networkGraph(layers: Int, span: Int, centerRow: Int, pulseSpeed: Double)
        case dataStreams(mode: String, centerRow: Int, lanes: Int, speed: Double)
        case driftingVessel(kind: String, row: Int, direction: Int, searchlight: Bool)
        case weatherParticles(kind: String, intensity: String, wind: Double)
        case flockingBirds(row: Int, count: Int, direction: Int)

        var zBand: Int {
            switch self {
            case .skyGradient, .radialField: return 0
            case .starfield, .celestialBody, .auroraCurtain, .cloudBands, .planetaryLimb: return 1
            case .mountainRange, .citySkyline, .monolithStructure, .bridgeSpan, .perspectiveGrid: return 2
            case .waterPlane: return 3
            case .orbitArc, .concentricRings, .networkGraph, .dataStreams, .driftingVessel: return 4
            case .weatherParticles, .flockingBirds: return 5
            }
        }

        var typeKey: String {
            switch self {
            case .skyGradient: return "sky_gradient"
            case .radialField: return "radial_field"
            case .starfield: return "starfield"
            case .celestialBody: return "celestial_body"
            case .auroraCurtain: return "aurora_curtain"
            case .cloudBands: return "cloud_bands"
            case .planetaryLimb: return "planetary_limb"
            case .mountainRange: return "mountain_range"
            case .citySkyline: return "city_skyline"
            case .monolithStructure: return "monolith_structure"
            case .bridgeSpan: return "bridge_span"
            case .perspectiveGrid: return "perspective_grid"
            case .waterPlane: return "water_plane"
            case .orbitArc: return "orbit_arc"
            case .concentricRings: return "concentric_rings"
            case .networkGraph: return "network_graph"
            case .dataStreams: return "data_streams"
            case .driftingVessel: return "drifting_vessel"
            case .weatherParticles: return "weather_particles"
            case .flockingBirds: return "flocking_birds"
            }
        }
    }

    // Pre-sanitized caption strings, pre-parsed palette/art-direction & validated composed stage cached on payload reload
    private var cachedTitleLine: String = ""
    private var cachedPoemLine: String = ""
    private var cachedEventLine: String = ""
    private var cachedDateStr: String = ""
    private var cachedComposedLayers: [ComposedPrimitive] = []
    private var cachedComposedSeed: Int = 5381
    private var cachedArtDirection = ResolvedArtDirection(paletteFamily: "ink_jade", light: "moonlit", composition: "center", density: "balanced", mirror: false)
    private var cachedDateSeed: Int = 5381
    private var cachedBaseBg = PixelRGB.hex("#0A1412")
    private var cachedBaseFg = PixelRGB.hex("#EAF5F1")
    private var cachedBaseAcc = PixelRGB.hex("#6FD3B8")
    private var cachedAccentHex: String? = nil
    private var cachedBoardPalette: [RGB] = []

    // 60 FPS Metal 2.5D Rounded-Pixel SDF Engine + Macintosh Director Rig
    private let metalRenderer = PixelMetalRenderer()
    private let director = MacintoshDirectorRig()
    private var metalLayer: CAMetalLayer?
    private var rgbaBuffer: [UInt8] = [UInt8](repeating: 0, count: VirtualPixelCanvas.cellCount * 4)
    private let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private var metalRuntimeFailed: Bool = false
    private var isDisplayAsleep: Bool = false
    private var transientDropBackoffUntil: CFTimeInterval = 0
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    internal private(set) var livePresentedFrameCount: Int = 0
    internal private(set) var lastLiveRenderOutcome: PixelMetalRenderer.LiveRenderOutcome?

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        self.wantsLayer = true
        self.animationTimeInterval = 1.0 / 60.0
        reloadCacheIfNeeded(force: true)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.wantsLayer = true
        self.animationTimeInterval = 1.0 / 60.0
        reloadCacheIfNeeded(force: true)
    }

    deinit {
        unregisterSleepObservers()
    }

    public override var wantsUpdateLayer: Bool {
        metalRenderer.isAvailable && !metalRuntimeFailed
    }

    public override func updateLayer() {
        guard window != nil,
              !isHiddenOrHasHiddenAncestor,
              !isDisplayAsleep,
              metalRenderer.isAvailable,
              !metalRuntimeFailed,
              let mLayer = metalLayer else { return }
        _ = presentToMetalLayer(mLayer)
    }

    private func registerSleepObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        if sleepObserver == nil {
            sleepObserver = nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.isDisplayAsleep = true
            }
        }
        if wakeObserver == nil {
            wakeObserver = nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.isDisplayAsleep = false
                self.transientDropBackoffUntil = 0
                self.lastFrameMono = CACurrentMediaTime()
            }
        }
    }

    private func unregisterSleepObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        if let obs = sleepObserver {
            nc.removeObserver(obs)
            sleepObserver = nil
        }
        if let obs = wakeObserver {
            nc.removeObserver(obs)
            wakeObserver = nil
        }
    }

    private func teardownMetalLayer() {
        metalLayer?.removeFromSuperlayer()
        metalLayer = nil
        metalRenderer.releaseTransientResources()
        transientDropBackoffUntil = 0
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            _ = ensureMetalLayerConfigured()
        } else {
            teardownMetalLayer()
        }
    }

    public override func layout() {
        super.layout()
        if window != nil {
            let hadLayer = (metalLayer != nil)
            if ensureMetalLayerConfigured() != nil && !hadLayer && !isHiddenOrHasHiddenAncestor && !isDisplayAsleep {
                _ = renderLiveMetalFrame()
            }
        }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if window != nil {
            let hadLayer = (metalLayer != nil)
            if ensureMetalLayerConfigured() != nil && !hadLayer && !isHiddenOrHasHiddenAncestor && !isDisplayAsleep {
                _ = renderLiveMetalFrame()
            }
        }
    }

    public override func startAnimation() {
        super.startAnimation()
        isDisplayAsleep = (CGDisplayIsAsleep(CGMainDisplayID()) != 0)
        transientDropBackoffUntil = 0
        lastFrameMono = CACurrentMediaTime()
        registerSleepObservers()
        reloadCacheIfNeeded(force: true)
        if window != nil {
            _ = ensureMetalLayerConfigured()
            if !isHiddenOrHasHiddenAncestor && !isDisplayAsleep {
                _ = renderLiveMetalFrame()
            }
        }
    }

    public override func stopAnimation() {
        super.stopAnimation()
        unregisterSleepObservers()
        lastFrameMono = 0
        teardownMetalLayer()
    }

    private func ensureMetalLayerConfigured() -> CAMetalLayer? {
        guard metalRenderer.isAvailable,
              !metalRuntimeFailed,
              let dev = metalRenderer.device,
              bounds.width.isFinite,
              bounds.height.isFinite,
              bounds.width > 1.0,
              bounds.height > 1.0 else {
            metalLayer?.isHidden = true
            return nil
        }
        if !wantsLayer {
            wantsLayer = true
        }
        guard let hostLayer = self.layer else { return nil }

        let mLayer: CAMetalLayer
        if let existing = metalLayer {
            mLayer = existing
        } else {
            let created = CAMetalLayer()
            created.device = dev
            created.pixelFormat = .bgra8Unorm
            created.framebufferOnly = true
            created.isOpaque = true
            created.presentsWithTransaction = false
            created.allowsNextDrawableTimeout = true
            created.colorspace = srgbSpace
            created.contentsGravity = .resize
            created.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            self.metalLayer = created
            mLayer = created
        }

        if mLayer.superlayer !== hostLayer {
            hostLayer.addSublayer(mLayer)
        }
        mLayer.isHidden = false

        let scaleFactor = min(3.0, max(1.0, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0))
        let clampedBoundsW = min(16384.0, max(16.0, bounds.width * scaleFactor))
        let clampedBoundsH = min(16384.0, max(9.0, bounds.height * scaleFactor))
        let downscale = min(1.0, min(3840.0 / clampedBoundsW, 2160.0 / clampedBoundsH))
        let rawW = max(16.0, (clampedBoundsW * downscale).rounded())
        let rawH = max(9.0, (clampedBoundsH * downscale).rounded())

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if mLayer.frame != bounds {
            mLayer.frame = bounds
        }
        if abs(mLayer.contentsScale - scaleFactor) > 0.01 {
            mLayer.contentsScale = scaleFactor
        }
        let targetDrawable = CGSize(width: rawW, height: rawH)
        if abs(mLayer.drawableSize.width - targetDrawable.width) > 0.5 ||
           abs(mLayer.drawableSize.height - targetDrawable.height) > 0.5 {
            mLayer.drawableSize = targetDrawable
        }
        CATransaction.commit()
        return mLayer
    }

    private func rebuildCachedPayloadMetadata() {
        let theme = payload.theme
        cachedArtDirection = resolveArtDirection(for: theme)
        let boundedDate = String((theme?.date ?? "2026-12-06").unicodeScalars.prefix(32))
        cachedDateSeed = djb2Seed(boundedDate)
        cachedBaseBg = PixelRGB.hex(theme?.palette.bg_hex ?? "#0A1412")
        cachedBaseFg = PixelRGB.hex(theme?.palette.fg_hex ?? "#EAF5F1")
        cachedBaseAcc = PixelRGB.hex(theme?.palette.accent_hex ?? "#6FD3B8")
        if let rawAcc = theme?.palette.accent_hex, rawAcc.utf8.count <= 32 {
            cachedAccentHex = rawAcc
        } else {
            cachedAccentHex = nil
        }

        if let board = theme?.mosaic_board, isValidBoard(board) {
            let fallbackBg = RGB(cachedBaseBg.r, cachedBaseBg.g, cachedBaseBg.b)
            cachedBoardPalette = board.palette_hexes.prefix(4096).map { RGB.hex($0, fallback: fallbackBg) }
        } else {
            cachedBoardPalette = []
        }

        guard let theme = theme else {
            cachedTitleLine = ""
            cachedPoemLine = ""
            cachedEventLine = ""
            cachedDateStr = ""
            return
        }
        let poem = cleanDisplayText(theme.summary_zh, fallback: "", maxChars: 64)
        let title = cleanDisplayText(theme.topic_title_zh, fallback: "", maxChars: 24)
        let evDirect = cleanDisplayText(theme.event_zh, fallback: "", maxChars: 48)
        let evFallback = cleanDisplayText(theme.headline_raw, fallback: "", maxChars: 48)
        let eventRaw = evDirect.isEmpty ? evFallback : evDirect

        cachedTitleLine = title
        cachedPoemLine = (poem == title) ? "" : poem
        cachedEventLine = (eventRaw != poem && eventRaw != title) ? eventRaw : ""
        cachedDateStr = cleanDisplayText(theme.date, fallback: "", maxChars: 16)
    }

    private func reloadCacheIfNeeded(force: Bool) {
        let now = Date().timeIntervalSince1970
        if !force && (now - lastReload) < 30 { return }
        lastReload = now
        let next = DailyPulseStore.loadActiveForSaver()
        if next.signature != payload.signature || force {
            payload = next
            rebuildCachedPayloadMetadata()
            rebuildCachedComposedStage()
            let desiredInterval = payload.prefs.enableShimmer ? (1.0 / 60.0) : 1.0
            if abs(self.animationTimeInterval - desiredInterval) > 0.004 {
                self.animationTimeInterval = desiredInterval
            }
        }
    }

    public override func animateOneFrame() {
        let nowMono = CACurrentMediaTime()
        let dt = lastFrameMono > 0 ? (nowMono - lastFrameMono) : animationTimeInterval
        lastFrameMono = nowMono
        if dt >= 0.004 && dt <= 0.5 {
            elapsed += dt
        } else {
            elapsed += animationTimeInterval
        }
        reloadCacheIfNeeded(force: false)

        if let win = window {
            if isHiddenOrHasHiddenAncestor || isDisplayAsleep || win.isMiniaturized {
                return
            }
            if transientDropBackoffUntil > 0 && nowMono < transientDropBackoffUntil {
                return
            }
            switch renderLiveMetalFrame() {
            case .presented, .droppedTransient:
                return
            case .unavailable:
                break
            }
        }
        needsDisplay = true
    }

    // MARK: - Math & Sanitization Helpers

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
            && board.board_bg.utf8.count <= 32
            && board.palette_hexes.count <= 4096
            && board.cells.count <= 256
            && board.lit_rows.count <= 256
            && board.palette_hexes.allSatisfy { $0.utf8.count <= 32 }
            && board.cells.allSatisfy { $0.count <= 256 }
            && board.lit_rows.allSatisfy { $0.utf8.count <= 256 }
    }

    private func isValidTotemRows(_ rows: [String]) -> Bool {
        !rows.isEmpty && rows.count <= 64 && rows.contains(where: { !$0.isEmpty }) && rows.allSatisfy { $0.count <= 64 }
    }

    // MARK: - Art Direction Resolution

    private func inferPaletteFamily(from palette: DailyPalette?) -> String {
        guard let p = palette else { return "gallery_original" }
        let accUpper = p.accent_hex.utf8.count <= 32 ? p.accent_hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() : ""
        let bgUpper = p.bg_hex.utf8.count <= 32 ? p.bg_hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() : ""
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
        let pf = (raw?.palette_family).flatMap { $0.utf8.count <= 32 && Self.galleryPalettes[$0] != nil ? $0 : nil } ?? inferredFamily
        let validLights: Set<String> = ["dawn", "dusk", "moonlit", "mist", "clear"]
        let lt = (raw?.light).flatMap { $0.utf8.count <= 16 && validLights.contains($0) ? $0 : nil } ?? (pf == "gallery_original" ? "clear" : "moonlit")
        let validComps: Set<String> = ["center", "left_third", "right_third"]
        let cp = (raw?.composition).flatMap { $0.utf8.count <= 16 && validComps.contains($0) ? $0 : nil } ?? "center"
        let validDensities: Set<String> = ["sparse", "balanced", "rich"]
        let dn = (raw?.density).flatMap { $0.utf8.count <= 16 && validDensities.contains($0) ? $0 : nil } ?? "balanced"
        let mr = raw?.mirror ?? ((theme?.variation_id?.utf8.count ?? 0) <= 64 && (theme?.variation_id?.hasSuffix("_m1") ?? false))
        return ResolvedArtDirection(paletteFamily: pf, light: lt, composition: cp, density: dn, mirror: mr)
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
    private func buildFallbackCanvas(theme: DailyTheme?, t: Double) -> (canvas: PixelCanvas, hasBakedBoard: Bool) {
        let boardBg = (theme?.mosaic_board?.board_bg).flatMap { $0.utf8.count <= 32 ? RGB.hex($0) : nil }
        let bg = theme?.palette != nil ? RGB(cachedBaseBg.r, cachedBaseBg.g, cachedBaseBg.b) : (boardBg ?? RGB(8, 13, 22))
        let fg = RGB(cachedBaseFg.r, cachedBaseFg.g, cachedBaseFg.b)
        let acc = RGB(cachedBaseAcc.r, cachedBaseAcc.g, cachedBaseAcc.b)
        var cv = PixelCanvas(bg: bg, fg: fg, acc: acc)

        if let board = theme?.mosaic_board, !cachedBoardPalette.isEmpty {
            let pal = cachedBoardPalette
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
            return (cv, true)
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
        return (cv, false)
    }

    // MARK: - Composable 20-Primitive Kinetic Stage Engine (v1.1+ Zero-Preset-Template DSL)

    private func clampI(_ val: Int?, _ def: Int, _ lo: Int, _ hi: Int) -> Int {
        guard let v = val else { return def }
        return max(lo, min(hi, v))
    }

    private func clampD(_ val: Double?, _ def: Double, _ lo: Double, _ hi: Double) -> Double {
        guard let v = val, v.isFinite else { return def }
        return max(lo, min(hi, v))
    }

    private func clampEnum(_ val: String?, _ allowed: [String], _ def: String) -> String {
        guard let v = val, allowed.contains(v) else { return def }
        return v
    }

    private func djb2Seed(_ text: String) -> Int {
        var h = 5381
        for sc in text.unicodeScalars {
            h = (((h << 5) &+ h) &+ Int(sc.value)) & 0x7FFFFFFF
        }
        return h
    }

    private func sanitizeLayer(_ raw: DailySceneLayer) -> ComposedPrimitive? {
        switch raw.type {
        case "sky_gradient":
            return .skyGradient(
                style: clampEnum(raw.style, ["night", "dawn", "dusk", "abyss", "zenith"], "night"),
                horizonRow: clampI(raw.horizon_row, 31, 20, 38)
            )
        case "radial_field":
            return .radialField(
                cx: clampD(raw.cx, 39.5, 18.0, 62.0),
                cy: clampD(raw.cy, 24.0, 15.0, 32.0),
                radius: clampD(raw.radius, 34.0, 18.0, 46.0)
            )
        case "starfield":
            return .starfield(
                density: clampEnum(raw.density, ["sparse", "balanced", "rich"], "balanced"),
                maxRow: clampI(raw.max_row, 26, 14, 42)
            )
        case "celestial_body":
            let kind = clampEnum(raw.kind, ["sun", "crescent_moon", "full_moon", "eclipse", "ringed_planet"], "crescent_moon")
            let rad = clampD(raw.radius, kind == "ringed_planet" ? 4.6 : 4.2, 2.6, 6.8)
            var cx = clampD(raw.cx, 58.0, 12.0, 68.0)
            var cy = clampD(raw.cy, 15.0, 7.5, 25.0)
            let reach = rad * (kind == "ringed_planet" ? 2.25 : 1.25)
            if cy - rad < 11.8 && cx >= (23.0 - reach) && cx <= (56.0 + reach) {
                let leftMax = 23.0 - reach - 0.5
                let rightMin = 56.0 + reach + 0.5
                if cy < 15.5 && leftMax >= 12.0 && cx < 39.5 {
                    cx = min(cx, leftMax)
                } else if cy < 15.5 && rightMin <= 68.0 && cx >= 39.5 {
                    cx = max(cx, rightMin)
                } else {
                    cy = max(cy, 12.2 + rad)
                }
            }
            return .celestialBody(kind: kind, cx: cx, cy: cy, radius: rad)
        case "aurora_curtain":
            return .auroraCurtain(
                baseRow: clampI(raw.base_row, 21, 16, 26),
                height: clampI(raw.height, 9, 5, 13),
                waves: clampI(raw.waves, 2, 1, 3),
                speed: clampD(raw.speed, 1.0, 0.4, 1.8)
            )
        case "cloud_bands":
            let minR = clampI(raw.min_row, 14, 12, 24)
            let maxR = clampI(raw.max_row, 25, minR + 3, 33)
            return .cloudBands(
                count: clampI(raw.count, 3, 2, 4),
                minRow: minR,
                maxRow: maxR,
                speed: clampD(raw.speed, 1.1, 0.5, 2.0)
            )
        case "planetary_limb":
            return .planetaryLimb(
                cx: clampD(raw.cx, 39.5, 20.0, 60.0),
                apexRow: clampI(raw.apex_row, 24, 21, 32),
                curvature: clampD(raw.curvature, 39.5, 30.0, 52.0),
                sunOffset: clampD(raw.sun_offset, 0.0, -18.0, 18.0)
            )
        case "mountain_range":
            let style = clampEnum(raw.style, ["fuji", "alpine", "jagged_ice", "rolling"], "alpine")
            let mc = clampI(raw.main_col, 30, 16, 64)
            var pr = clampI(raw.peak_row, 14, 11, 25)
            if mc >= 24 && mc <= 55 && pr < 12 { pr = 12 }
            let br = clampI(raw.base_row, 33, max(pr + 6, 25), 40)
            return .mountainRange(
                style: style,
                peaks: clampI(raw.peaks, style == "fuji" ? 1 : 3, 1, 4),
                mainCol: mc,
                peakRow: pr,
                baseRow: br,
                snowLine: clampD(raw.snow_line, 0.28, 0.0, 0.45)
            )
        case "city_skyline":
            let c0 = clampI(raw.col_start, 8, 2, 30)
            let c1 = clampI(raw.col_end, 72, max(c0 + 20, 48), 78)
            return .citySkyline(
                colStart: c0,
                colEnd: c1,
                baseRow: clampI(raw.base_row, 33, 26, 39),
                maxHeight: clampI(raw.max_height, 10, 5, 14),
                density: clampD(raw.density_num, 0.48, 0.2, 0.75)
            )
        case "monolith_structure":
            let kind = clampEnum(raw.kind, ["lighthouse", "obelisk", "launch_tower", "torii_gate"], "lighthouse")
            let tr = clampI(raw.top_row, 15, 13, 23)
            let br = clampI(raw.base_row, 34, max(tr + 8, 27), 39)
            return .monolithStructure(
                kind: kind,
                col: clampI(raw.col, 24, 14, 66),
                topRow: tr,
                baseRow: br,
                beacon: raw.beacon ?? (kind == "lighthouse" || kind == "launch_tower")
            )
        case "bridge_span":
            let c0 = clampI(raw.col_start, 6, 0, 22)
            let c1 = clampI(raw.col_end, 74, max(c0 + 28, 56), 79)
            return .bridgeSpan(
                row: clampI(raw.row, 29, 22, 36),
                colStart: c0,
                colEnd: c1,
                towers: clampI(raw.towers, 2, 1, 2),
                train: raw.train ?? true
            )
        case "perspective_grid":
            return .perspectiveGrid(
                horizonRow: clampI(raw.horizon_row, 30, 25, 36),
                pulseSpeed: clampD(raw.pulse_speed, 1.0, 0.4, 2.0)
            )
        case "water_plane":
            return .waterPlane(
                horizonRow: clampI(raw.horizon_row, 31, 24, 37),
                style: clampEnum(raw.style, ["still_lake", "ocean_waves", "ice_floes"], "ocean_waves"),
                waveSpeed: clampD(raw.wave_speed, 1.0, 0.4, 1.8)
            )
        case "orbit_arc":
            let c0 = clampI(raw.col_start, 14, 6, 32)
            let c1 = clampI(raw.col_end, 66, max(c0 + 22, 48), 74)
            let br = clampI(raw.base_row, 25, 19, 36)
            return .orbitArc(
                colStart: c0,
                colEnd: c1,
                baseRow: br,
                archHeight: clampI(raw.arch_height, 9, 4, max(4, min(14, br - 12))),
                actor: clampEnum(raw.actor, ["probe", "comet", "landing_booster"], "probe")
            )
        case "concentric_rings":
            let cy = clampD(raw.cy, 25.0, 20.0, 29.0)
            let maxR = max(7.0, min(12.4, cy - 11.8))
            return .concentricRings(
                cx: clampD(raw.cx, 39.5, 22.0, 58.0),
                cy: cy,
                rings: clampI(raw.rings, 3, 2, 3),
                outerRadius: clampD(raw.outer_radius, 10.5, 6.5, maxR),
                spinSpeed: clampD(raw.spin_speed, 0.55, 0.2, 1.4),
                coreGlow: raw.core_glow ?? true
            )
        case "network_graph":
            return .networkGraph(
                layers: clampI(raw.layers, 4, 3, 5),
                span: clampI(raw.span, 50, 32, 60),
                centerRow: clampI(raw.center_row, 25, 22, 28),
                pulseSpeed: clampD(raw.pulse_speed, 1.15, 0.5, 2.0)
            )
        case "data_streams":
            return .dataStreams(
                mode: clampEnum(raw.mode, ["prism_dispersion", "inward_beams", "horizontal_lanes", "vertical_matrix"], "prism_dispersion"),
                centerRow: clampI(raw.center_row, 24, 20, 29),
                lanes: clampI(raw.lanes, 5, 3, 7),
                speed: clampD(raw.speed, 6.8, 3.5, 10.0)
            )
        case "drifting_vessel":
            let d = (raw.direction ?? 1) < 0 ? -1 : 1
            return .driftingVessel(
                kind: clampEnum(raw.kind, ["sailboat", "icebreaker", "cargo"], "sailboat"),
                row: clampI(raw.row, 34, 26, 39),
                direction: d,
                searchlight: raw.searchlight ?? false
            )
        case "weather_particles":
            return .weatherParticles(
                kind: clampEnum(raw.kind, ["rain", "snow", "rising_embers", "fireflies", "shooting_stars"], "shooting_stars"),
                intensity: clampEnum(raw.intensity, ["light", "medium", "rich"], "medium"),
                wind: clampD(raw.wind, 0.2, -0.8, 0.8)
            )
        case "flocking_birds":
            let d = (raw.direction ?? 1) < 0 ? -1 : 1
            return .flockingBirds(
                row: clampI(raw.row, 16, 13, 23),
                count: clampI(raw.count, 3, 2, 4),
                direction: d
            )
        default:
            return nil
        }
    }

    private func rebuildCachedComposedStage() {
        cachedComposedLayers = []
        guard let theme = payload.theme, let spec = theme.scene_spec, !spec.layers.isEmpty else { return }

        let sid = theme.scene_id ?? "composed_stage"
        cachedComposedSeed = djb2Seed("\(theme.date):\(sid)")
        let ad = resolveArtDirection(for: theme)

        var cleaned: [ComposedPrimitive] = []
        var seen: Set<String> = []
        var hasBackdrop = false
        var nonBackdropCount = 0

        for item in spec.layers.prefix(12) {
            guard let prim = sanitizeLayer(item) else { continue }
            let tk = prim.typeKey
            if seen.contains(tk) { continue }
            let isBg = (prim.zBand == 0)
            if isBg {
                if hasBackdrop { continue }
            } else {
                if nonBackdropCount >= 6 { continue }
            }
            if tk == "perspective_grid" && seen.contains("water_plane") { continue }
            if tk == "water_plane" && seen.contains("perspective_grid") { continue }
            if tk == "planetary_limb" && (seen.contains("water_plane") || seen.contains("mountain_range") || seen.contains("drifting_vessel")) { continue }
            if (tk == "water_plane" || tk == "mountain_range" || tk == "drifting_vessel") && seen.contains("planetary_limb") { continue }

            if isBg { hasBackdrop = true } else { nonBackdropCount += 1 }
            seen.insert(tk)
            cleaned.append(prim)
        }

        if seen.contains("drifting_vessel") && !seen.contains("water_plane") {
            cleaned.removeAll { $0.typeKey == "drifting_vessel" }
            seen.remove("drifting_vessel")
        }

        // Forward-compatibility guard: if future cloud specs contain only unknown primitives,
        // leave cachedComposedLayers empty so buildLivingScene falls back to mosaic_board!
        guard cleaned.contains(where: { $0.zBand >= 1 }) else { return }

        if !hasBackdrop {
            let abstractOnly = (!seen.isDisjoint(with: ["concentric_rings", "network_graph", "data_streams"]))
                && seen.isDisjoint(with: ["water_plane", "mountain_range", "city_skyline", "aurora_curtain", "planetary_limb"])
            if abstractOnly {
                cleaned.insert(.radialField(cx: 39.5, cy: 24.0, radius: 36.0), at: 0)
            } else {
                let st = ad.light == "dawn" ? "dawn" : (ad.light == "dusk" ? "dusk" : "night")
                cleaned.insert(.skyGradient(style: st, horizonRow: 31), at: 0)
            }
        }

        // Spatial World Coherence (matches cloud/scene_composer.py)
        let landscapeSet: Set<String> = ["water_plane", "mountain_range", "city_skyline", "bridge_span", "drifting_vessel", "monolith_structure"]
        let instrumentSet: Set<String> = ["concentric_rings", "network_graph", "data_streams"]
        if !seen.isDisjoint(with: landscapeSet) && !seen.isDisjoint(with: instrumentSet) {
            let firstLand = cleaned.firstIndex(where: { landscapeSet.contains($0.typeKey) }) ?? 999
            let firstInst = cleaned.firstIndex(where: { instrumentSet.contains($0.typeKey) }) ?? 999
            let dropGroup = firstLand <= firstInst ? instrumentSet : landscapeSet
            cleaned.removeAll { dropGroup.contains($0.typeKey) }
            seen.subtract(dropGroup)
        }

        let focal = seen.subtracting(["sky_gradient", "radial_field", "starfield", "weather_particles", "cloud_bands", "flocking_birds"])
        if focal.isEmpty {
            cleaned.append(.celestialBody(kind: "crescent_moon", cx: 58.5, cy: 14.0, radius: 3.8))
            cleaned.append(.mountainRange(style: "alpine", peaks: 3, mainCol: 30, peakRow: 15, baseRow: 31, snowLine: 0.28))
            cleaned.append(.waterPlane(horizonRow: 31, style: "ocean_waves", waveSpeed: 1.0))
        }

        var sharedHorizon: Int? = nil
        for p in cleaned {
            if case .waterPlane(let hz, _, _) = p { sharedHorizon = hz; break }
            if case .perspectiveGrid(let hz, _) = p { sharedHorizon = hz }
        }

        if let hz = sharedHorizon {
            cleaned = cleaned.map { p in
                switch p {
                case .skyGradient(let st, _):
                    return .skyGradient(style: st, horizonRow: hz)
                case .mountainRange(let st, let pk, let mc, let pr, _, let sl):
                    return .mountainRange(style: st, peaks: pk, mainCol: mc, peakRow: min(pr, hz - 7), baseRow: hz, snowLine: sl)
                case .citySkyline(let c0, let c1, _, let mh, let dn):
                    return .citySkyline(colStart: c0, colEnd: c1, baseRow: hz, maxHeight: mh, density: dn)
                case .monolithStructure(let kd, let c, let tr, _, let bc):
                    return .monolithStructure(kind: kd, col: c, topRow: min(tr, hz - 9), baseRow: hz, beacon: bc)
                case .bridgeSpan(let r, let c0, let c1, let tw, let trn):
                    return .bridgeSpan(row: max(20, min(r, hz - 3)), colStart: c0, colEnd: c1, towers: tw, train: trn)
                case .driftingVessel(let kd, let r, let dir, let sl):
                    return .driftingVessel(kind: kd, row: min(Self.rows - 4, max(hz + 2, r)), direction: dir, searchlight: sl)
                case .starfield(let dn, let mr):
                    return .starfield(density: dn, maxRow: min(mr, hz - 1))
                default:
                    return p
                }
            }
        }

        // Spatial de-confliction: monolith vs mountain / bridge
        var mtnMainCol: Int? = nil
        for p in cleaned {
            if case .mountainRange(_, _, let mc, _, _, _) = p { mtnMainCol = mc; break }
        }
        var monoCol: Int? = nil
        if let mCol = mtnMainCol {
            cleaned = cleaned.map { p in
                if case .monolithStructure(let kd, let c, let tr, let br, let bc) = p {
                    let fixedC = abs(c - mCol) < 18 ? (mCol < 40 ? 58 : 22) : c
                    monoCol = fixedC
                    return .monolithStructure(kind: kd, col: fixedC, topRow: tr, baseRow: br, beacon: bc)
                }
                return p
            }
        } else {
            for p in cleaned {
                if case .monolithStructure(_, let c, _, _, _) = p { monoCol = c; break }
            }
        }
        if let mc = monoCol {
            cleaned = cleaned.map { p in
                if case .bridgeSpan(let r, let c0, let c1, let tw, let trn) = p, mc >= c0 - 3 && mc <= c1 + 3 {
                    if mc < 40 {
                        return .bridgeSpan(row: r, colStart: min(42, max(c0, mc + 5)), colEnd: c1, towers: tw, train: trn)
                    } else {
                        return .bridgeSpan(row: r, colStart: c0, colEnd: max(38, min(c1, mc - 5)), towers: tw, train: trn)
                    }
                }
                return p
            }
        }

        cleaned.sort { $0.zBand < $1.zBand }

        // One-time density guard at t=0 matching cloud/scene_composer.py
        var probe = PixelCanvas(bg: RGB(8, 12, 20))
        for p in cleaned { drawComposedPrimitive(p, in: &probe, seed: cachedComposedSeed, t: 0.0) }
        var litCount = probe.lit.reduce(0) { $0 + $1.filter { $0 >= 0.26 }.count }
        while litCount > Int(Double(Self.cols * Self.rows) * 0.46) && cleaned.count > 3 {
            var dropIdx = cleaned.lastIndex(where: { $0.zBand >= 4 || $0.typeKey == "cloud_bands" })
            if dropIdx == nil && litCount > Int(Double(Self.cols * Self.rows) * 0.48) {
                let band1 = cleaned.indices.filter { cleaned[$0].typeKey == "aurora_curtain" || cleaned[$0].typeKey == "celestial_body" }
                if band1.count >= 2 { dropIdx = band1.last }
            }
            if let idx = dropIdx {
                cleaned.remove(at: idx)
                probe = PixelCanvas(bg: RGB(8, 12, 20))
                for p in cleaned { drawComposedPrimitive(p, in: &probe, seed: cachedComposedSeed, t: 0.0) }
                litCount = probe.lit.reduce(0) { $0 + $1.filter { $0 >= 0.26 }.count }
            } else {
                break
            }
        }

        cachedComposedLayers = cleaned
    }

    private func drawComposedPrimitive(_ prim: ComposedPrimitive, in cv: inout PixelCanvas, seed: Int, t: Double) {
        switch prim {
        case .skyGradient(let style, let horizon):
            let pair: (String, String)
            switch style {
            case "dawn": pair = ("#0B1220", "#5C3D4E")
            case "dusk": pair = ("#0D1021", "#543449")
            case "abyss": pair = ("#04070D", "#0A1422")
            case "zenith": pair = ("#081119", "#132836")
            default: pair = ("#060A13", "#0E1A2F")
            }
            let topC = RGB.hex(pair.0), botC = RGB.hex(pair.1)
            cv.boardBg = topC.mixed(with: RGB(0, 0, 0), t: 0.35)
            for r in 0..<Self.rows {
                let u = min(1.0, Double(r) / Double(max(1, horizon)))
                let rowCol = topC.mixed(with: botC, t: pow(u, 1.35))
                let lv = r <= horizon ? (0.08 + 0.09 * u) : 0.06
                for c in 0..<Self.cols { cv.set(r, c, rowCol, lv) }
            }

        case .radialField(let cx, let cy, let rad):
            let inner = RGB.hex("#131E2E"), outer = RGB.hex("#080C14")
            cv.boardBg = RGB.hex("#05080E")
            for r in 0..<Self.rows {
                for c in 0..<Self.cols {
                    let d = min(1.0, hypot((Double(c) - cx) / rad, (Double(r) - cy) / (rad * 0.58)))
                    cv.set(r, c, inner.mixed(with: outer, t: d), 0.10 * (1.0 - d))
                }
            }

        case .starfield(let density, let maxRow):
            let target = density == "sparse" ? 10 : (density == "rich" ? 32 : 20)
            var added = 0, step = 0
            while added < target && step < target * 6 {
                let h1 = hashUnit(seed &+ step &* 137 &+ 19)
                let h2 = hashUnit(seed &+ step &* 269 &+ 57)
                let h3 = hashUnit(seed &+ step &* 401 &+ 91)
                step += 1
                let r = 2 + Int(h1 * Double(max(1, maxRow - 2)))
                let c = 1 + Int(h2 * Double(Self.cols - 2))
                if r >= 1 && r <= 10 && c >= 24 && c <= 55 { continue }
                if cv.lit[r][c] > 0.22 { continue }
                let tw = 0.5 + 0.5 * sin(t * (1.2 + h3 * 2.0) + Double(step) * 1.9)
                let col = RGB.hex(step % 6 == 0 ? "#FDE68A" : "#E2E8F0")
                cv.blend(r, c, col, t: 0.35 + 0.55 * tw * h3, lit: 0.38 + 0.55 * tw * h3)
                added += 1
            }

        case .celestialBody(let kind, let cx, let cy, let rad):
            let pulse = 0.5 + 0.5 * sin(t * 1.6)
            let r0 = max(1, Int(floor(cy - rad - 3.0)))
            let r1 = min(Self.rows - 1, Int(ceil(cy + rad + 3.0)))
            let c0 = max(1, Int(floor(cx - rad * 2.2 - 2.0)))
            let c1 = min(Self.cols - 1, Int(ceil(cx + rad * 2.2 + 2.0)))
            guard r0 <= r1, c0 <= c1 else { break }
            for r in r0...r1 {
                for c in c0...c1 {
                    let dx = Double(c) - cx, dy = Double(r) - cy
                    let d = hypot(dx, dy)
                    switch kind {
                    case "sun":
                        if d <= rad {
                            cv.set(r, c, quantizeMix(["#FFF3C4", "#F7B96D", "#EC7D4E", "#D4523A"], d / max(0.5, rad)), 0.96)
                        } else if d <= rad + 1.6 && (r + c + Int(floor(t * 2.5))) % 2 == 0 {
                            cv.blend(r, c, .hex("#E07A56"), t: 0.38 * (0.6 + 0.4 * pulse), lit: 0.45)
                        }
                    case "full_moon":
                        if d <= rad {
                            let crater = sin(Double(c) * 0.9 + Double(r) * 0.7) > 0.55
                            cv.set(r, c, .hex(crater ? "#D8D2C5" : "#F5EFE0"), 0.94)
                        } else if d <= rad + 1.5 {
                            cv.blend(r, c, .hex("#64748B"), t: 0.26 * pulse, lit: 0.28)
                        }
                    case "eclipse":
                        if d >= rad - 0.85 && d <= rad + 0.65 {
                            let flare = 0.75 + 0.25 * sin(atan2(dy, dx) * 3.0 - t * 1.8)
                            cv.set(r, c, RGB.hex("#F59E0B").mixed(with: .hex("#FFF8DC"), t: flare), 0.98)
                        } else if d < rad - 0.85 {
                            cv.set(r, c, .hex("#07090E"), 0.14)
                        }
                    case "ringed_planet":
                        let rx = dx * 0.92 + dy * 0.38
                        let ry = (-dx * 0.38 + dy * 0.92) * 2.6
                        let ringD = hypot(rx, ry)
                        let inRing = ringD >= rad * 1.32 && ringD <= rad * 2.05
                        if d <= rad {
                            let band = 0.5 + 0.5 * sin(dy * 1.6 - t * 0.8)
                            cv.set(r, c, RGB.hex("#3B6E8C").mixed(with: .hex("#93D5EE"), t: band * 0.7), 0.86)
                        }
                        if inRing && (dy >= 0 || d > rad) {
                            let glint = 0.7 + 0.3 * sin(rx * 0.5 - t * 2.0)
                            cv.set(r, c, RGB.hex("#94A3B8").mixed(with: .hex("#FDE68A"), t: glint), 0.88)
                        }
                    default: // crescent_moon
                        let dCut = hypot(dx - rad * 0.48, dy + rad * 0.24)
                        if d <= rad && dCut > rad * 0.88 {
                            cv.set(r, c, .hex(d < rad - 0.7 ? "#F5E9CC" : "#CDBE9C"), 0.95)
                        }
                    }
                }
            }

        case .auroraCurtain(let baseRow, let hBase, let waves, let spd):
            let ramp = ["#D4FBE8", "#7EE6BD", "#36B992", "#24806F", "#2A5A78", "#33456E"]
            for c in 2..<(Self.cols - 2) {
                let cd = Double(c)
                let hem = Double(baseRow) + 3.6 * sin(cd * 0.09 * Double(waves) - t * 0.85 * spd + 0.6) + 1.6 * sin(cd * 0.25 + t * 1.3 * spd)
                let substorm = 0.5 + 0.5 * sin(cd * 0.14 - t * 1.5 * spd + 1.1)
                let strength = 0.48 + 0.52 * substorm
                let hCol = Int((Double(hBase) * (0.55 + 0.55 * strength)).rounded())
                let bottom = Int(hem.rounded())
                let edgeFade = min(1.0, Double(min(c - 2, Self.cols - 3 - c)) / 8.0)
                let rayShift = sin(cd * 0.9 - t * 2.3 * spd)
                let clockCeil = (c >= 23 && c <= 56) ? 11 : ((c >= 20 && c <= 59) ? 9 : 2)
                for k in 0..<max(1, hCol) {
                    let rr = bottom - k
                    if rr < clockCeil { break }
                    let u = Double(k) / Double(max(1, hCol - 1))
                    if u > 0.42 && rayShift < -0.15 { continue }
                    if u > 0.74 && sin(cd * 1.7 + t * 3.0 * spd) < 0.1 { continue }
                    let lv = max(0.22, (0.95 - 0.58 * u) * (0.62 + 0.38 * strength) * (0.52 + 0.48 * edgeFade))
                    cv.set(rr, c, quantizeMix(ramp, u), lv)
                }
            }

        case .cloudBands(let cnt, let minR, let maxR, let spd):
            for i in 0..<cnt {
                let u = Double(i) / Double(max(1, cnt - 1))
                let row = Int((Double(minR) + u * Double(maxR - minR)).rounded())
                let clen = 14 + (i * 5) % 11
                let vel = spd * (0.75 + 0.35 * Double(i))
                let baseX = posMod(hashUnit(seed &+ i &* 71) * 70.0 + t * vel, Double(Self.cols + clen)) - Double(clen)
                for k in 0..<clen {
                    let cc = Int((baseX + Double(k)).rounded())
                    if cc >= 0 && cc < Self.cols {
                        let arch = sin(Double(k) / Double(max(1, clen - 1)) * .pi)
                        cv.blend(row, cc, .hex("#7A8299"), t: 0.38 * arch, lit: 0.32 * arch)
                        if arch > 0.62 {
                            cv.blend(row - 1, cc, .hex("#A3ADC2"), t: 0.28 * arch, lit: 0.26)
                        }
                    }
                }
            }

        case .planetaryLimb(let pcx, let apexRow, let pr, let sunOff):
            let pcy = Double(apexRow) + pr
            let sunC = pcx + sunOff + 9.5 * sin(t * 0.32)
            for r in max(14, apexRow - 2)..<Self.rows {
                for c in 0..<Self.cols {
                    let d = hypot(Double(c) - pcx, Double(r) - pcy)
                    if abs(d - pr) <= 1.25 {
                        let angFade = max(0.0, 1.0 - abs(Double(c) - sunC) / 38.0)
                        if d < pr {
                            cv.set(r, c, RGB.hex("#224C7A").mixed(with: .hex("#9EE0FF"), t: angFade), angFade > 0.42 ? 0.90 : 0.56)
                        } else {
                            cv.set(r, c, RGB.hex("#14263D").mixed(with: .hex("#3B82C4"), t: angFade), 0.50)
                        }
                    } else if d < pr - 1.25 {
                        let depth = min(1.0, (pr - d) / 14.0)
                        var body = RGB.hex("#142742").mixed(with: .hex("#080D16"), t: depth)
                        let band = sin(Double(c) * 0.22 - t * 0.65 + Double(r) * 0.14) * cos(Double(r) * 0.31 - t * 0.22)
                        var lv = 0.20
                        if band > 0.68 && depth < 0.78 {
                            let gt = (band - 0.68) / 0.32
                            body = body.mixed(with: .hex("#3882A8"), t: 0.48 * gt)
                            lv = 0.28 + 0.28 * gt
                        }
                        cv.set(r, c, body, lv)
                    }
                }
            }

        case .mountainRange(let style, let peaks, let mainCol, let peakRow, let baseRow, let snowRatio):
            let spanH = max(6, baseRow - peakRow)
            if style == "fuji" && peaks == 1 {
                for r in peakRow..<baseRow {
                    let dy = Double(r - peakRow)
                    let halfW = 1.6 + 0.78 * dy + 0.012 * dy * dy
                    let c0 = max(0, Int(floor(Double(mainCol) - halfW)))
                    let c1 = min(Self.cols - 1, Int(ceil(Double(mainCol) + halfW)))
                    if c0 <= c1 {
                        for c in c0...c1 {
                            let rel = (Double(c - mainCol)) / max(1.0, halfW)
                            let snowD = Double(spanH) * snowRatio + 1.2 * sin(Double(c) * 0.9)
                            if dy <= snowD && snowRatio > 0.05 {
                                cv.set(r, c, .hex(rel > 0.15 ? "#FFF6E8" : "#CBD5E1"), 0.90)
                            } else {
                                cv.set(r, c, .hex(rel > 0 ? "#263452" : "#182238"), 0.48)
                            }
                        }
                    }
                }
            } else {
                for c in 0..<Self.cols {
                    var elev = 0.0
                    for p in 0..<peaks {
                        let jitter = Int(hashUnit(seed &+ p &* 31) * 9.0 - 4.0)
                        let rawPc = mainCol + (p - peaks / 2) * 19 + jitter
                        let pc = ((rawPc % Self.cols) + Self.cols) % Self.cols
                        let ph = Double(spanH) * (p == 0 ? 1.0 : (0.62 + 0.28 * hashUnit(seed &+ p &* 59)))
                        let dist = Double(abs(c - pc))
                        let slope = style == "jagged_ice" ? 0.55 : (style == "rolling" ? 0.36 : 0.44)
                        let hHere = max(0.0, ph - dist * slope * (1.0 + 0.18 * sin(Double(c) * 0.7 + Double(p))))
                        elev = max(elev, hHere)
                    }
                    if style == "rolling" {
                        elev = max(elev, Double(spanH) * (0.32 + 0.16 * sin(Double(c) * 0.09 + 0.8)))
                    }
                    let topR = Int((Double(baseRow) - elev).rounded())
                    if max(11, topR) < baseRow {
                        for r in max(11, topR)..<baseRow {
                            let dy = Double(r - topR)
                            let snowLim = elev * snowRatio + 0.8 * sin(Double(c) * 1.1)
                            if dy <= snowLim && elev >= Double(spanH) * 0.45 && snowRatio > 0.05 {
                                cv.set(r, c, .hex(style == "jagged_ice" ? "#E2F1F8" : "#F1F5F9"), 0.88)
                            } else if r == topR {
                                cv.set(r, c, .hex("#4B6478"), 0.54)
                            } else {
                                let shade = RGB.hex("#1E2D3D").mixed(with: .hex("#101924"), t: min(1.0, dy / Double(max(4, spanH))))
                                cv.set(r, c, shade, 0.36)
                            }
                        }
                    }
                }
            }

        case .citySkyline(let c0, let c1, let baseR, let maxH, let winD):
            var c = c0, bIdx = 0
            while c < c1 {
                let bw = 3 + Int(hashUnit(seed &+ bIdx &* 43) * 3.5)
                let actualBw = min(c1, c + bw) - c
                if actualBw < 2 { break }
                let bh = 3 + Int(hashUnit(seed &+ bIdx &* 89 &+ 7) * Double(maxH))
                let topR = max(13, baseR - bh)
                for rr in topR..<baseR {
                    for cc in c..<(c + actualBw) {
                        let isEdge = (cc == c || rr == topR)
                        cv.set(rr, cc, .hex(isEdge ? "#243044" : "#141C2B"), isEdge ? 0.38 : 0.26)
                        if rr > topR && cc > c && cc < c + actualBw - 1 && (rr - topR) % 2 == 1 {
                            let wh = hashUnit(seed &+ rr &* 97 &+ cc &* 31)
                            if wh < winD {
                                let flick = 0.5 + 0.5 * sin(t * (0.6 + wh * 1.8) + Double(rr + cc))
                                if flick > 0.25 {
                                    cv.set(rr, cc, .hex(wh < winD * 0.6 ? "#FDE68A" : "#7DD3FC"), 0.65 + 0.30 * flick)
                                }
                            }
                        }
                    }
                }
                if bh >= maxH - 2 && bIdx % 2 == 0 {
                    let blink = 0.5 + 0.5 * sin(t * 3.4 + Double(bIdx))
                    cv.set(topR - 1, c + actualBw / 2, .hex("#FB7185"), 0.55 + 0.42 * blink)
                }
                c += bw + 1
                bIdx += 1
            }

        case .monolithStructure(let kind, let col, let topR, let baseR, let beacon):
            switch kind {
            case "obelisk":
                for r in topR..<baseR {
                    let hw = r < topR + 3 ? 1 : 2
                    for cc in (col - hw)...(col + hw) {
                        let sh = cc == col - hw ? "#94A3B8" : (cc == col + hw ? "#2A2E39" : "#525866")
                        cv.set(r, cc, .hex(sh), cc == col - hw ? 0.56 : 0.40)
                    }
                }
                if beacon {
                    let fl = 0.75 + 0.25 * sin(t * 4.5)
                    cv.set(topR + 4, col, .hex("#FFF7D6"), 0.98 * fl)
                    cv.set(topR + 5, col, .hex("#F59E0B"), 0.92 * fl)
                }
            case "launch_tower":
                for r in topR..<baseR {
                    cv.set(r, col - 2, .hex("#64748B"), 0.58)
                    if (r - topR) % 2 == 0 { cv.set(r, col - 1, .hex("#475569"), 0.45) }
                    if r >= topR + 3 { cv.set(r, col + 1, .hex("#F8FAFC"), 0.90) }
                }
                cv.set(topR + 2, col + 1, .hex("#EF4444"), 0.88)
                if beacon {
                    let glow = 0.65 + 0.35 * sin(t * 5.0)
                    for dc in -2...3 {
                        cv.blend(baseR - 1, col + dc, .hex("#FDE68A"), t: 0.75 * glow, lit: 0.94 * glow)
                    }
                }
            case "torii_gate":
                let span = 6
                for cc in (col - span)...(col + span) {
                    cv.set(topR, cc, .hex("#D9534F"), 0.86)
                    if abs(cc - col) <= span - 1 { cv.set(topR + 2, cc, .hex("#B53F3B"), 0.76) }
                }
                for r in (topR + 1)..<baseR {
                    cv.set(r, col - span + 2, .hex("#C94A46"), 0.80)
                    cv.set(r, col + span - 2, .hex("#9E3532"), 0.72)
                }
            default: // lighthouse with sweeping searchlight cone
                for r in (topR + 2)..<baseR {
                    let u = Double(r - topR) / Double(max(1, baseR - topR))
                    let hw = u < 0.55 ? 1 : 2
                    let stripe = ((r - topR) / 3) % 2 == 0
                    for cc in (col - hw)...(col + hw) {
                        cv.set(r, cc, .hex(stripe ? "#E2E8F0" : "#C85A48"), stripe ? 0.78 : 0.64)
                    }
                }
                for cc in (col - 1)...(col + 1) { cv.set(topR + 1, cc, .hex("#FFF7D6"), 0.98) }
                cv.set(topR, col, .hex("#475569"), 0.58)
                if beacon {
                    let sweep = sin(t * 1.25)
                    let dirSign = sweep >= 0 ? 1 : -1
                    let reach = Int((6.0 + 22.0 * abs(sweep)).rounded())
                    if reach > 2 {
                        for step in 2..<reach {
                            let bc = col + dirSign * step
                            let br = topR + 1 - step / 7
                            let fade = (1.0 - Double(step) / Double(max(3, reach))) * abs(sweep)
                            cv.blend(br, bc, .hex("#FEF3C7"), t: 0.52 * fade, lit: 0.78 * fade)
                            if step > 6 {
                                cv.blend(br + 1, bc, .hex("#FDE68A"), t: 0.32 * fade, lit: 0.55 * fade)
                            }
                        }
                    }
                }
            }

        case .bridgeSpan(let row, let c0, let c1, let towers, let train):
            for c in c0...c1 { cv.set(row, c, .hex("#64748B"), 0.62) }
            let tCols = towers == 1 ? [c0 + (c1 - c0) / 2] : [c0 + (c1 - c0) / 3, c0 + 2 * (c1 - c0) / 3]
            for tc in tCols {
                for r in max(13, row - 8)..<min(Self.rows - 2, row + 6) {
                    cv.set(r, tc, .hex("#94A3B8"), 0.74)
                }
                cv.set(max(13, row - 8), tc, .hex("#F59E0B"), 0.90)
            }
            var c = c0
            while c <= c1 {
                let nearest = tCols.map { abs(c - $0) }.min() ?? 10
                let sag = min(6, Int((Double(nearest) * 0.32).rounded()))
                let cr = max(14, row - 7 + sag)
                if cr < row { cv.set(cr, c, .hex("#475569"), 0.44) }
                c += 2
            }
            if train {
                let spanLen = max(12, c1 - c0)
                let head = c0 + Int(posMod(t * 9.5, Double(spanLen + 12))) - 6
                for k in 0..<7 {
                    let tc = head - k
                    if tc >= c0 && tc <= c1 {
                        cv.set(row - 1, tc, .hex(k == 0 ? "#FFF7D6" : "#7DD3FC"), k == 0 ? 0.98 : 0.86)
                    }
                }
            }

        case .perspectiveGrid(let hz, let spd):
            for c in 0..<Self.cols { cv.set(hz, c, .hex("#386682"), 0.62) }
            for r in (hz + 1)..<Self.rows {
                let depth = Double(r - hz) / Double(max(1, Self.rows - 1 - hz))
                let rowBg = RGB.hex("#0A1320").mixed(with: .hex("#060A12"), t: depth)
                for c in 0..<Self.cols { cv.set(r, c, rowBg, 0.12) }
                let scan = posMod(sqrt(depth) * 5.0 - t * spd * 0.65, 1.0)
                if scan < 0.18 {
                    for c in 0..<Self.cols { cv.blend(r, c, .hex("#2C5875"), t: 0.55, lit: 0.42) }
                }
            }
            for beam in -6...6 {
                for r in (hz + 1)..<Self.rows {
                    let depth = Double(r - hz) / Double(max(1, Self.rows - 1 - hz))
                    let cc = Int((39.5 + Double(beam) * (3.2 + depth * 9.5)).rounded())
                    if cc >= 0 && cc < Self.cols {
                        let isPulse = abs(posMod(depth * 3.0 - t * spd + Double(abs(beam)) * 0.2, 1.0) - 0.5) < 0.14
                        cv.set(r, cc, .hex(isPulse ? "#7DD3FC" : "#1E3F58"), isPulse ? 0.88 : 0.40)
                    }
                }
            }

        case .waterPlane(let hz, let style, let wspd):
            let snapG = cv.grid
            let snapL = cv.lit
            for c in 0..<Self.cols { cv.set(hz, c, .hex("#2E4A66"), 0.50) }
            for r in (hz + 1)..<Self.rows {
                let dy = r - hz
                let depth = Double(dy) / Double(max(1, Self.rows - 1 - hz))
                let mirrorR = max(1, hz - dy)
                let ripShift = Int((1.1 * sin(t * 2.2 * wspd + Double(dy) * 0.85)).rounded())
                for c in 0..<Self.cols {
                    let baseSea = RGB.hex("#0E1C2E").mixed(with: .hex("#07101C"), t: depth)
                    let sc = max(0, min(Self.cols - 1, c + ripShift))
                    let aboveC = snapG[mirrorR][sc]
                    let aboveL = snapL[mirrorR][sc]
                    var col = baseSea.mixed(with: aboveC, t: 0.36 * (1.0 - 0.45 * depth))
                    var lv = 0.15 + 0.35 * aboveL * (1.0 - 0.5 * depth)
                    if aboveL >= 0.82 && sin(Double(c) * 1.7 + Double(r) * 1.3 - t * 4.0 * wspd) > -0.15 {
                        col = col.mixed(with: aboveC, t: 0.72)
                        lv = max(lv, 0.82 * (1.0 - 0.3 * depth))
                    }
                    cv.set(r, c, col, lv)
                }
            }
            if style == "ocean_waves" {
                let flow = posMod(t * 0.46 * wspd, 1.0)
                for k in 0..<6 {
                    let kf = Double(k) + flow
                    let baseY = Double(hz) + 1.5 + kf * 1.1 + kf * kf * 0.28
                    if baseY >= Double(Self.rows) { continue }
                    let near = min(1.0, kf / 5.5)
                    let fade = kf < 0.7 ? (kf / 0.7) : (kf > 5.3 ? max(0.0, (6.0 - kf) / 0.7) : 1.0)
                    let crest = RGB.hex("#5D87A8").mixed(with: .hex("#D6EEF8"), t: near)
                    for c in 0..<Self.cols {
                        let segMask = sin(Double(c) * 0.17 + Double(k) * 2.3 - t * 0.6 * wspd)
                        if segMask < (kf >= 2.0 ? -0.10 : 0.12) { continue }
                        let wy = Int((baseY + (0.28 + kf * 0.18) * sin(Double(c) * (0.38 - kf * 0.03) + Double(k) * 1.7 - t * 1.6 * wspd)).rounded())
                        if wy > hz && wy < Self.rows {
                            cv.blend(wy, c, crest, t: 0.72 * fade, lit: (0.48 + 0.36 * near) * fade)
                        }
                    }
                }
            } else if style == "ice_floes" {
                for idx in 0..<7 {
                    let floeW = 4 + (idx % 4) * 2
                    let fy = hz + 2 + Int(hashUnit(seed &+ idx &* 61) * Double(max(2, Self.rows - hz - 4)))
                    let dir = idx % 2 == 0 ? 1.0 : -1.0
                    let fx = Int(posMod(hashUnit(seed &+ idx &* 103) * Double(Self.cols) + t * 0.55 * wspd * dir, Double(Self.cols)))
                    for k in 0..<floeW {
                        cv.set(fy, (fx + k) % Self.cols, .hex(k < floeW - 1 ? "#D8ECF4" : "#8FB4C9"), 0.80)
                    }
                }
            }

        case .orbitArc(let c0, let c1, let baseR, let archH, let actor):
            let span = max(12.0, Double(c1 - c0))
            let prog = posMod(t * 0.065, 1.0)
            let headC = Double(c0) + prog * span
            for c in c0...c1 {
                let u = Double(c - c0) / span
                let ay = Int((Double(baseR) - Double(archH) * sin(u * .pi)).rounded())
                if ay >= 11 && ay < Self.rows {
                    let trail = headC - Double(c)
                    if trail >= 0 && trail <= 10.0 {
                        let k = 1.0 - trail / 10.0
                        cv.set(ay, c, RGB.hex("#64748B").mixed(with: .hex("#FBBF24"), t: k), 0.45 + 0.50 * k)
                    } else if c % 2 == 0 {
                        cv.set(ay, c, .hex("#475569"), 0.34)
                    }
                }
            }
            let pc = Int(headC.rounded())
            let pu = max(0.0, min(1.0, Double(pc - c0) / span))
            let prRow = Int((Double(baseR) - Double(archH) * sin(pu * .pi)).rounded())
            switch actor {
            case "comet":
                for dr in -1...1 {
                    for dc in -1...1 where abs(dr) + abs(dc) <= 1 {
                        cv.set(prRow + dr, pc + dc, .hex(dr == 0 && dc == 0 ? "#FFF9E6" : "#7DD3FC"), 0.96)
                    }
                }
            case "landing_booster":
                cv.set(prRow - 1, pc, .hex("#F8FAFC"), 0.90)
                cv.set(prRow, pc, .hex("#E2E8F0"), 0.92)
                cv.set(prRow + 1, pc, .hex("#FFF3B0"), 0.98)
                cv.blend(prRow + 2, pc, .hex("#F97316"), t: 0.85, lit: 0.90)
            default:
                for (dr, dc) in [(-1, -1), (-1, 1), (0, -2), (0, -1), (0, 0), (0, 1), (0, 2), (1, 0)] {
                    let core = (dr == 0 && dc == 0)
                    cv.set(prRow + dr, pc + dc, .hex(core ? "#FFF6CC" : "#E2E8F0"), core ? 1.0 : 0.85)
                }
            }

        case .concentricRings(let cx, let cy, let rings, let outerR, let spd, let coreGlow):
            for idx in 0..<rings {
                let rad = outerR * (1.0 - Double(idx) * 0.27)
                let rot = t * spd * (idx % 2 == 0 ? 1.0 : -1.4)
                let r0 = max(11, Int(cy - rad - 1.0)), r1 = min(Self.rows - 1, Int(cy + rad + 1.0))
                let c0 = max(1, Int(cx - rad - 1.0)), c1 = min(Self.cols - 1, Int(cx + rad + 1.0))
                if r0 <= r1 && c0 <= c1 {
                    for r in r0...r1 {
                        for c in c0...c1 {
                            let d = hypot(Double(c) - cx, Double(r) - cy)
                            if abs(d - rad) <= 0.48 {
                                let ang = atan2(Double(r) - cy, Double(c) - cx) - rot
                                if idx == 0 || Int(floor(posMod(ang, .pi * 2.0) * 5.0)) % 2 == 0 {
                                    cv.set(r, c, .hex(idx == 0 ? "#8B6E42" : "#4A7C94"), 0.58)
                                }
                            }
                        }
                    }
                }
                let beads = idx == 0 ? 12 : 6
                for b in 0..<beads {
                    let ang = Double(b) * (2.0 * .pi / Double(beads)) + rot
                    let bx = Int((cx + cos(ang) * rad).rounded())
                    let by = Int((cy + sin(ang) * rad).rounded())
                    if by >= 11 {
                        cv.set(by, bx, .hex(b == 0 ? "#FFF5CC" : "#EBBF6E"), b == 0 ? 0.96 : 0.86)
                    }
                }
            }
            if coreGlow {
                let pulse = 0.82 + 0.18 * sin(t * 3.6)
                let icx = Int(cx.rounded()), icy = Int(cy.rounded())
                for dr in -1...1 {
                    for dc in -1...1 where abs(dr) + abs(dc) <= 1 {
                        cv.set(icy + dr, icx + dc, .hex(dr == 0 && dc == 0 ? "#FFF8DE" : "#F4B95A"), pulse)
                    }
                }
            }

        case .networkGraph(let lcnt, let span, let crow, let spd):
            let startC = (Self.cols - span) / 2
            let lcols = (0..<lcnt).map { startC + Int((Double($0 * span) / Double(max(1, lcnt - 1))).rounded()) }
            let lrows: [[Int]] = (0..<lcnt).map { i in
                let nNodes = (i % 2 == 1) ? 4 : 3
                return (0..<nNodes).map { k in crow + Int(((Double(k) - Double(nNodes - 1) / 2.0) * 5.0).rounded()) }
            }
            let wave = posMod(t * spd, Double(lcnt) + 0.6)
            for li in 0..<(lcnt - 1) {
                let x1 = lcols[li], x2 = lcols[li + 1]
                let seg = wave - Double(li)
                let steps = max(1, x2 - x1)
                for y1 in lrows[li] {
                    for y2 in lrows[li + 1] where abs(y1 - y2) <= 8 {
                        for st in 1..<steps {
                            let u = Double(st) / Double(steps)
                            let gx = x1 + st, gy = Int((Double(y1) * (1.0 - u) + Double(y2) * u).rounded())
                            var col = RGB.hex("#2C6485")
                            var lv = 0.44
                            if abs(u - seg) < 0.24 {
                                let boost = 1.0 - abs(u - seg) / 0.24
                                col = col.mixed(with: .hex("#FDE68A"), t: 0.85 * boost)
                                lv = 0.55 + 0.42 * boost
                            }
                            cv.set(gy, gx, col, lv)
                        }
                    }
                }
            }
            for (li, lx) in lcols.enumerated() {
                let fire = max(0.0, 1.0 - abs(wave - Double(li)) * 1.3)
                for ly in lrows[li] {
                    for (dr, dc) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let core = (dr == 0 && dc == 0)
                        let base = RGB.hex(core ? "#FFF6D6" : "#5BA8C9")
                        cv.set(ly + dr, lx + dc, base.mixed(with: .hex("#FFE89E"), t: 0.5 * fire), (core ? 0.94 : 0.68) + 0.06 * fire)
                    }
                }
            }

        case .dataStreams(let mode, let crow, let lanes, let spd):
            let spectrum = ["#E65F5C", "#F28F3B", "#F5CB5C", "#52B788", "#38BDF8", "#5E60CE", "#9D4EDD"]
            switch mode {
            case "inward_beams":
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) * 2 + i * 4
                    guard rr >= 12 && rr <= Self.rows - 5 else { continue }
                    let pktL = 6 + Int(posMod(t * spd + Double(i) * 4.0, 22.0))
                    let pktR = 73 - Int(posMod(t * spd + Double(i) * 4.0 + 2.0, 22.0))
                    for c in 6..<28 where (c + i) % 3 != 0 {
                        let hot = abs(c - pktL) <= 1
                        cv.set(rr, c, .hex(hot ? "#FFF3B0" : "#3885A3"), hot ? 0.96 : 0.62)
                    }
                    for c in 52..<74 where (c + i) % 3 != 0 {
                        let hot = abs(c - pktR) <= 1
                        cv.set(rr, c, .hex(hot ? "#FFF3B0" : "#3885A3"), hot ? 0.96 : 0.62)
                    }
                }
            case "horizontal_lanes":
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) * 2 + i * 4
                    guard rr >= 12 && rr <= Self.rows - 5 else { continue }
                    let sCol = RGB.hex(spectrum[(i * 2) % spectrum.count])
                    let head = 6 + Int(posMod(t * (spd + Double(i) * 0.9) + Double(i) * 9.0, 68.0))
                    for c in 6..<74 {
                        let dist = posMod(Double(head - c), 68.0)
                        if dist < 18.0 {
                            let fade = 1.0 - dist / 18.0
                            cv.blend(rr, c, sCol.mixed(with: RGB(255, 255, 255), t: dist < 2.0 ? 0.55 : 0.0), t: 0.85 * fade, lit: 0.94 * fade)
                        }
                    }
                }
            case "vertical_matrix":
                let stepC = max(6, 56 / max(1, lanes))
                for i in 0..<lanes {
                    let cc = 12 + i * stepC
                    if cc >= Self.cols - 8 { break }
                    let headR = 12 + Int(posMod(t * (spd * 0.7 + Double(i) * 0.4) + Double(i) * 5.0, 28.0))
                    for r in 12..<40 {
                        let dist = posMod(Double(headR - r), 28.0)
                        if dist < 9.0 {
                            let fade = 1.0 - dist / 9.0
                            cv.blend(r, cc, .hex(dist < 1.5 ? "#CCFBF1" : "#34D399"), t: 0.82 * fade, lit: 0.92 * fade)
                        }
                    }
                }
            default: // prism_dispersion
                let sc0 = 28, sc1 = 34
                for r in (crow - 9)...(crow + 9) {
                    for c in sc0...sc1 {
                        let edge = (c == sc0 || c == sc1 || r == crow - 9 || r == crow + 9)
                        cv.set(r, c, .hex(c == sc0 ? "#CFE2F8" : (edge ? "#6D8EB8" : "#162236")), c == sc0 ? 0.86 : (edge ? 0.68 : 0.38))
                    }
                }
                let pulseC = 3.0 + posMod(t * spd * 2.2, Double(sc0 - 3))
                for c in 3..<sc0 {
                    let rr = Int((Double(crow + 5) - Double(c - 3) * 5.0 / Double(sc0 - 3)).rounded())
                    let hot = abs(Double(c) - pulseC) < 2.0
                    cv.set(rr, c, .hex(hot ? "#FFFFFF" : "#E2E8F0"), hot ? 1.0 : 0.78)
                }
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) + i * 2
                    let sCol = RGB.hex(spectrum[i % spectrum.count])
                    let dynLen = 28 + (i * 5) % 13
                    let off = t * (spd + Double(i) * 0.6) + Double(i) * 3.1
                    let head = Int(posMod(off, Double(dynLen)))
                    for k in 0..<dynLen {
                        let cc = sc1 + 2 + k
                        if cc >= Self.cols - 2 { break }
                        let slot = Int(floor(Double(k) - off))
                        if ((slot &* 7 &+ i &* 3) % 5 == 0) && k > dynLen / 2 { continue }
                        let isH = abs(k - head) <= 1
                        cv.set(rr, cc, sCol.mixed(with: RGB(255, 255, 255), t: isH ? 0.6 : 0.0), isH ? 0.98 : 0.82)
                    }
                }
            }

        case .driftingVessel(let kind, let row, let dSign, let searchlight):
            let cx = Int((posMod(20.0 + t * 1.15 * Double(dSign), Double(Self.cols + 16)) - 8.0).rounded())
            let hullW = kind == "sailboat" ? 3 : 5
            for dc in (-hullW)...hullW {
                cv.set(row, cx + dc, .hex(kind == "icebreaker" ? "#D97706" : "#CBD5E1"), 0.80)
            }
            if kind == "sailboat" {
                for dr in 1...4 {
                    for dc in 0..<max(1, 4 - dr) {
                        cv.set(row - dr, cx - dc * dSign, .hex("#F8FAFC"), 0.92)
                    }
                }
            } else {
                cv.set(row - 1, cx - dSign, .hex("#E2E8F0"), 0.84)
                cv.set(row - 2, cx - dSign, .hex("#FBBF24"), 0.94)
            }
            if searchlight {
                for step in 1...10 {
                    let bc = cx + dSign * (hullW + step)
                    let br = row - 1 - step / 5
                    let fade = 1.0 - Double(step) / 11.0
                    cv.blend(br, bc, .hex("#FEF3C7"), t: 0.48 * fade, lit: 0.72 * fade)
                }
            }

        case .weatherParticles(let kind, let intensity, let wind):
            if kind == "shooting_stars" {
                let nMeteors = intensity == "light" ? 1 : 2
                for m in 0..<nMeteors {
                    let period = 6.5 + Double(m) * 3.2
                    let cyc = floor((t + Double(m) * 2.7) / period)
                    let loc = (t + Double(m) * 2.7) - cyc * period
                    if loc >= 0 && loc <= 1.35 {
                        let u1 = hashUnit(seed &+ Int(cyc) &* 977 &+ m &* 31)
                        let u2 = hashUnit(seed &+ Int(cyc) &* 613 &+ m &* 73)
                        let dDir = u2 >= 0.5 ? 1.0 : -1.0
                        let sc = dDir > 0 ? (10.0 + u1 * 36.0) : (34.0 + u1 * 36.0)
                        let sr = 3.0 + u2 * 11.0
                        let prog = loc / 1.35
                        let hc = sc + dDir * prog * 17.0, hr = sr + prog * 6.0
                        for tail in 0..<5 {
                            let tc = Int((hc - dDir * Double(tail)).rounded())
                            let tr = Int((hr - Double(tail) * 0.36).rounded())
                            if tr >= 1 && tr <= 22 && tc >= 1 && tc < Self.cols - 1 && cv.lit[tr][tc] < 0.45 {
                                let fade = (1.0 - Double(tail) / 5.0) * sin(prog * .pi)
                                if fade > 0.1 {
                                    cv.blend(tr, tc, .hex(tail == 0 ? "#FFF9E6" : "#93C5FD"), t: 0.90 * fade, lit: 0.95 * fade)
                                }
                            }
                        }
                    }
                }
            } else {
                let cnt = intensity == "light" ? 8 : (intensity == "rich" ? 26 : 16)
                for i in 0..<cnt {
                    let h1 = hashUnit(seed &+ i &* 173 &+ 11)
                    let h2 = hashUnit(seed &+ i &* 311 &+ 47)
                    switch kind {
                    case "rain":
                        let spd = 16.0 + h2 * 8.0
                        let ry = posMod(h1 * Double(Self.rows) + t * spd, Double(Self.rows))
                        let rx = posMod(h2 * Double(Self.cols) + t * wind * 8.0, Double(Self.cols))
                        let ir = Int(ry), ic = Int(rx)
                        if !(ir >= 2 && ir <= 10 && ic >= 24 && ic <= 55) {
                            cv.blend(ir, ic, .hex("#93C5FD"), t: 0.55, lit: 0.62)
                            cv.blend(ir - 1, Int(rx - wind * 0.5), .hex("#60A5FA"), t: 0.32, lit: 0.40)
                        }
                    case "snow":
                        let spd = 3.2 + h2 * 2.2
                        let ry = posMod(h1 * Double(Self.rows) + t * spd, Double(Self.rows))
                        let sway = 1.8 * sin(t * 1.4 + Double(i))
                        let rx = posMod(h2 * Double(Self.cols) + sway + t * wind * 3.0, Double(Self.cols))
                        let ir = Int(ry), ic = Int(rx)
                        if !(ir >= 2 && ir <= 10 && ic >= 24 && ic <= 55) {
                            cv.blend(ir, ic, .hex("#F1F5F9"), t: 0.72, lit: 0.80)
                        }
                    case "rising_embers":
                        let period = 6.5 + h2 * 3.5
                        let u = posMod(t * 0.85 + h1 * period, period) / period
                        let ir = Int((39.0 - u * 26.0).rounded())
                        let ic = Int(posMod(14.0 + h2 * 52.0 + 2.4 * sin(u * 5.0 + Double(i)) + u * wind * 8.0, Double(Self.cols)).rounded())
                        let fade = sin(u * .pi)
                        if ir >= 11 && ir < Self.rows && fade > 0.15 {
                            cv.blend(ir, ic, .hex("#FCD34D"), t: 0.78 * fade, lit: 0.88 * fade)
                        }
                    default: // fireflies
                        let ir = 14 + Int(h1 * 24.0 + 1.8 * sin(t * 0.9 + Double(i)))
                        let ic = Int(posMod(h2 * Double(Self.cols) + 2.5 * cos(t * 0.7 + Double(i) * 1.7), Double(Self.cols)))
                        let glow = max(0.0, sin(t * (1.8 + h2 * 1.5) + Double(i) * 2.3))
                        if glow > 0.25 {
                            cv.blend(ir, ic, .hex("#FDE68A"), t: 0.80 * glow, lit: 0.90 * glow)
                        }
                    }
                }
            }

        case .flockingBirds(let baseR, let cnt, let dSign):
            let leadX = Int((posMod(15.0 + t * 2.3 * Double(dSign), Double(Self.cols + 20)) - 10.0).rounded())
            let leadY = baseR + Int((1.1 * sin(t * 0.85)).rounded())
            for idx in 0..<cnt {
                let bx = leadX - idx * 4 * dSign
                let by = leadY + (idx % 2) * 2
                let wingUp = Int(floor(t * 4.6 + Double(idx))) % 2 == 0
                if by >= 11 && by < Self.rows - 6 {
                    cv.blend(by, bx, .hex("#CBD5E1"), t: 0.65, lit: 0.60)
                    let wy = wingUp ? by - 1 : by
                    cv.blend(wy, bx - 1, .hex("#94A3B8"), t: 0.55, lit: 0.50)
                    cv.blend(wy, bx + 1, .hex("#94A3B8"), t: 0.55, lit: 0.50)
                }
            }
        }
    }

    // MARK: - v1.2 160x90 Virtual Pixel World, Color Ramps, Clock & Metal Presentation

    private func quantizeMixPx(_ hexes: [String], _ t: Double) -> PixelRGB {
        guard !hexes.isEmpty else { return PixelRGB(11, 15, 23) }
        let clamped = max(0.0, min(0.9999, t))
        let idx = min(hexes.count - 1, Int(clamped * Double(hexes.count)))
        return PixelRGB.hex(hexes[idx])
    }

    private func matchLuminancePx(tint: PixelRGB, targetLum: Double, fg: PixelRGB) -> PixelRGB {
        let lt = tint.luminance
        if lt < 1e-3 { return tint }
        let k = targetLum / lt
        var scaled = PixelRGB(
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

    private func lightBackground160(bg: PixelRGB, light: String, r: Int, c: Int, t: Double) -> PixelRGB {
        let rowNorm = Double(r) / Double(VirtualPixelCanvas.rows - 1)
        let breath = 1.0 + 0.06 * sin(t * 0.45)
        let radial = min(1.0, hypot((Double(c) - 79.5) / 92.0, (Double(r) - 44.5) / 56.0))
        let base = bg.mixed(with: PixelRGB(0, 0, 0), t: 0.30 * radial)
        switch light {
        case "dawn":
            return base.mixed(with: PixelRGB(0, 0, 0), t: 0.18 * (1.0 - rowNorm))
                .mixed(with: PixelRGB(236, 170, 122), t: min(0.22, 0.13 * pow(rowNorm, 1.8) * breath))
        case "dusk":
            let u = (Double(r) - 62.0) / 15.0
            let band = exp(-(u * u))
            return base.mixed(with: PixelRGB(226, 138, 98), t: min(0.20, 0.12 * band * breath))
        case "moonlit":
            return base.mixed(with: PixelRGB(150, 176, 222), t: min(0.14, 0.08 * pow(1.0 - rowNorm, 1.4) * breath))
        case "mist":
            return base.mixed(with: PixelRGB(150, 160, 172), t: 0.07 + 0.05 * rowNorm)
        default:
            return base
        }
    }

    private func upscaleCanvasToVirtual(_ src: PixelCanvas) -> VirtualPixelCanvas {
        let toPx: (RGB) -> PixelRGB = { PixelRGB($0.r, $0.g, $0.b) }
        var dst = VirtualPixelCanvas(bg: toPx(src.boardBg), fg: toPx(src.fg), acc: toPx(src.acc))

        let approxEqual: (RGB, Double, RGB, Double) -> Bool = { c1, l1, c2, l2 in
            (abs(c1.r - c2.r) + abs(c1.g - c2.g) + abs(c1.b - c2.b)) <= 42 && abs(l1 - l2) <= 0.20
        }

        for r in 0..<Self.rows {
            let rUp = max(0, r - 1)
            let rDn = min(Self.rows - 1, r + 1)
            for c in 0..<Self.cols {
                let cLt = max(0, c - 1)
                let cRt = min(Self.cols - 1, c + 1)

                let pC = src.grid[r][c], pL = src.lit[r][c]
                let aC = src.grid[rUp][c], aL = src.lit[rUp][c]
                let bC = src.grid[r][cRt], bL = src.lit[r][cRt]
                let cC = src.grid[r][cLt], cL = src.lit[r][cLt]
                let dC = src.grid[rDn][c], dL = src.lit[rDn][c]

                let pPx = toPx(pC)
                let adDiff = !approxEqual(aC, aL, dC, dL)
                let cbDiff = !approxEqual(cC, cL, bC, bL)

                var e0C = pPx, e0L = pL
                var e1C = pPx, e1L = pL
                var e2C = pPx, e2L = pL
                var e3C = pPx, e3L = pL

                if adDiff && cbDiff {
                    if approxEqual(cC, cL, aC, aL) {
                        e0C = pPx.mixed(with: toPx(aC), t: 0.45)
                        e0L = max(pL, aL * 0.92)
                    }
                    if approxEqual(aC, aL, bC, bL) {
                        e1C = pPx.mixed(with: toPx(bC), t: 0.45)
                        e1L = max(pL, bL * 0.92)
                    }
                    if approxEqual(dC, dL, cC, cL) {
                        e2C = pPx.mixed(with: toPx(cC), t: 0.45)
                        e2L = max(pL, cL * 0.92)
                    }
                    if approxEqual(bC, bL, dC, dL) {
                        e3C = pPx.mixed(with: toPx(bC), t: 0.45)
                        e3L = max(pL, bL * 0.92)
                    }
                }

                dst.set(r * 2, c * 2, e0C, e0L)
                dst.set(r * 2, c * 2 + 1, e1C, e1L)
                dst.set(r * 2 + 1, c * 2, e2C, e2L)
                dst.set(r * 2 + 1, c * 2 + 1, e3C, e3L)
            }
        }
        return dst
    }

    private func applyArtDirectionAndColorRamp160(
        to cv: inout VirtualPixelCanvas,
        sceneId: String,
        ad: ResolvedArtDirection,
        dateSeed: Int,
        t: Double,
        elapsed: Double,
        animated: Bool,
        showClock: Bool,
        tintCapOverride: Double? = nil,
        alreadyBaseTinted: Bool = false
    ) {
        if ad.mirror {
            cv.mirrorHorizontally()
        }

        let ramp = director.colorRampState(
            primaryFamily: ad.paletteFamily,
            palettes: Self.galleryPalettes,
            elapsed: elapsed,
            animated: animated
        )
        let centerPal = director.blendedPaletteAtCell(r: 45, c: 80, ramp: ramp)
        let cap = tintCapOverride ?? (Self.tintCap[sceneId] ?? 1.0)
        let isMist = (ad.light == "mist")
        let fallbackFamily = GalleryPaletteSpec(bg: .hex("#0A1412"), tint: PixelRGB(110, 196, 170), accent: .hex("#6FD3B8"), fg: .hex("#EAF5F1"), strength: 0.56)
        let baseFamily = Self.galleryPalettes[ad.paletteFamily] ?? fallbackFamily

        for r in 0..<VirtualPixelCanvas.rows {
            let rowBase = r * VirtualPixelCanvas.cols
            for c in 0..<VirtualPixelCanvas.cols {
                let idx = rowBase + c
                let lv = cv.lit[idx]
                let pal = director.blendedPaletteAtCell(r: r, c: c, ramp: ramp)

                if alreadyBaseTinted {
                    // Smooth chromatic distance from today's baked baseFamily: 0.0 when on fam0, 1.0 on shifted ramp palettes
                    let accDiff = Double(abs(pal.accent.r - baseFamily.accent.r) + abs(pal.accent.g - baseFamily.accent.g) + abs(pal.accent.b - baseFamily.accent.b))
                    let shiftT = min(1.0, accDiff / 95.0)
                    if shiftT < 0.005 && pal.crestGlow < 0.005 {
                        continue
                    }
                    let effShift = min(0.82, pal.strength * cap * shiftT)
                    var bgLight = lightBackground160(bg: pal.bg, light: ad.light, r: r, c: c, t: t)
                    if pal.crestGlow > 0.01 {
                        bgLight = bgLight.mixed(with: pal.accent, t: 0.09 * pal.crestGlow)
                    }
                    if lv < 0.12 {
                        cv.grid[idx] = cv.grid[idx].mixed(with: bgLight, t: shiftT)
                        if pal.crestGlow > 0.05 {
                            cv.lit[idx] = max(cv.lit[idx], 0.14 * pal.crestGlow)
                        }
                    } else if effShift > 0 || pal.crestGlow > 0.01 {
                        let rgb = cv.grid[idx]
                        let target = matchLuminancePx(tint: pal.tint, targetLum: rgb.luminance, fg: pal.fg)
                        var out = rgb.mixed(with: target, t: effShift * (0.60 + 0.40 * min(1.0, lv)))
                        if pal.crestGlow > 0.01 {
                            out = out.mixed(with: pal.accent.mixed(with: pal.fg, t: 0.35), t: 0.22 * pal.crestGlow)
                            cv.lit[idx] = min(1.0, lv + 0.12 * pal.crestGlow)
                        }
                        cv.grid[idx] = out
                    }
                    continue
                }

                let effStrength = min(0.88, pal.strength * cap)
                var bgLight = lightBackground160(bg: pal.bg, light: ad.light, r: r, c: c, t: t)
                if pal.crestGlow > 0.01 {
                    bgLight = bgLight.mixed(with: pal.accent, t: 0.09 * pal.crestGlow)
                }

                if lv < 0.12 {
                    cv.grid[idx] = effStrength > 0 ? bgLight : lightBackground160(bg: cv.boardBg.mixed(with: cv.grid[idx], t: 0.60), light: ad.light, r: r, c: c, t: t)
                    if pal.crestGlow > 0.05 {
                        cv.lit[idx] = max(cv.lit[idx], 0.14 * pal.crestGlow)
                    }
                    continue
                }

                if effStrength > 0 {
                    let rgb = cv.grid[idx]
                    let target = matchLuminancePx(tint: pal.tint, targetLum: rgb.luminance, fg: pal.fg)
                    var out = rgb.mixed(with: target, t: effStrength * (0.60 + 0.40 * min(1.0, lv)))
                    if lv < 0.22 {
                        out = out.mixed(with: bgLight.mixed(with: out, t: 0.35), t: 0.50)
                    }
                    if isMist {
                        out = out.mixed(with: lightBackground160(bg: pal.bg, light: "mist", r: r, c: c, t: t), t: 0.10)
                    }
                    if pal.crestGlow > 0.01 {
                        out = out.mixed(with: pal.accent.mixed(with: pal.fg, t: 0.35), t: 0.24 * pal.crestGlow)
                        cv.lit[idx] = min(1.0, lv + 0.12 * pal.crestGlow)
                    }
                    cv.grid[idx] = out
                }
            }
        }

        if centerPal.strength > 0 {
            cv.boardBg = centerPal.bg.mixed(with: PixelRGB(0, 0, 0), t: 0.35)
            cv.acc = centerPal.accent
            cv.fg = centerPal.fg
        }

        if Self.skyScenes.contains(sceneId) {
            let count = ad.density == "sparse" ? 10 : (ad.density == "rich" ? 32 : 20)
            let skyLimit = (sceneId == "golden_astrolabe" ? 42 : 23) * 2
            var added = 0
            var step = 0
            while added < count && step < count * 8 {
                let h1 = hashUnit(dateSeed &+ step &* 131 &+ 17)
                let h2 = hashUnit(dateSeed &+ step &* 257 &+ 53)
                let h3 = hashUnit(dateSeed &+ step &* 389 &+ 97)
                step += 1
                let r = 4 + Int(h1 * Double(max(1, skyLimit - 4)))
                let c = 3 + Int(h2 * Double(VirtualPixelCanvas.cols - 6))
                if showClock && r >= 4 && r <= 19 && c >= 52 && c <= 107 { continue }
                if cv.litAt(r, c) > 0.16 { continue }

                let twinkle = 0.5 + 0.5 * sin(t * (1.1 + h3 * 1.9) + Double(step) * 2.1)
                let warm = (step % 5 == 0)
                let baseStar = warm ? cv.acc.mixed(with: cv.fg, t: 0.45) : cv.fg
                let starMix = (0.34 + 0.56 * twinkle) * (0.65 + 0.35 * h3)
                cv.blend(r, c, baseStar, t: starMix, lit: 0.35 + 0.60 * twinkle * h3)
                added += 1
            }
        }
    }

    // Native 160x90 (2x precision) Composed Primitive Renderer
    private func drawComposedPrimitive160(_ prim: ComposedPrimitive, in cv: inout VirtualPixelCanvas, seed: Int, t: Double, showClock: Bool) {
        let VC = VirtualPixelCanvas.cols
        let VR = VirtualPixelCanvas.rows

        switch prim {
        case .skyGradient(let style, let horizon80):
            let horizon = horizon80 * 2
            let pair: (String, String)
            switch style {
            case "dawn": pair = ("#0B1220", "#5C3D4E")
            case "dusk": pair = ("#0D1021", "#543449")
            case "abyss": pair = ("#04070D", "#0A1422")
            case "zenith": pair = ("#081119", "#132836")
            default: pair = ("#060A13", "#0E1A2F")
            }
            let topC = PixelRGB.hex(pair.0), botC = PixelRGB.hex(pair.1)
            cv.boardBg = topC.mixed(with: PixelRGB(0, 0, 0), t: 0.35)
            for r in 0..<VR {
                let u = min(1.0, Double(r) / Double(max(1, horizon)))
                let rowCol = topC.mixed(with: botC, t: pow(u, 1.35))
                let lv = r <= horizon ? (0.08 + 0.09 * u) : 0.06
                for c in 0..<VC { cv.set(r, c, rowCol, lv) }
            }

        case .radialField(let cx80, let cy80, let rad80):
            let cx = cx80 * 2.0, cy = cy80 * 2.0, rad = rad80 * 2.0
            let inner = PixelRGB.hex("#131E2E"), outer = PixelRGB.hex("#080C14")
            cv.boardBg = PixelRGB.hex("#05080E")
            for r in 0..<VR {
                for c in 0..<VC {
                    let d = min(1.0, hypot((Double(c) - cx) / rad, (Double(r) - cy) / (rad * 0.58)))
                    cv.set(r, c, inner.mixed(with: outer, t: d), 0.10 * (1.0 - d))
                }
            }

        case .starfield(let density, let maxRow80):
            let maxRow = maxRow80 * 2
            let target = density == "sparse" ? 20 : (density == "rich" ? 60 : 38)
            var added = 0, step = 0
            while added < target && step < target * 6 {
                let h1 = hashUnit(seed &+ step &* 137 &+ 19)
                let h2 = hashUnit(seed &+ step &* 269 &+ 57)
                let h3 = hashUnit(seed &+ step &* 401 &+ 91)
                step += 1
                let r = 3 + Int(h1 * Double(max(1, maxRow - 3)))
                let c = 2 + Int(h2 * Double(VC - 4))
                if showClock && r >= 4 && r <= 19 && c >= 52 && c <= 107 { continue }
                if cv.litAt(r, c) > 0.22 { continue }
                let tw = 0.5 + 0.5 * sin(t * (1.2 + h3 * 2.0) + Double(step) * 1.9)
                let col = PixelRGB.hex(step % 6 == 0 ? "#FDE68A" : "#E2E8F0")
                let starLit = 0.38 + 0.58 * tw * h3
                cv.blend(r, c, col, t: 0.38 + 0.56 * tw * h3, lit: starLit)
                // Occasional 4-point cross glint on brightest beacon stars
                if step % 13 == 0 && tw > 0.72 {
                    for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where cv.litAt(r + dr, c + dc) < 0.20 {
                        cv.blend(r + dr, c + dc, col, t: 0.28 * tw, lit: 0.32 * tw)
                    }
                }
                added += 1
            }

        case .celestialBody(let kind, let cx80, let cy80, let rad80):
            let cx = cx80 * 2.0, cy = cy80 * 2.0, rad = rad80 * 2.0
            let pulse = 0.5 + 0.5 * sin(t * 1.6)
            let r0 = max(2, Int(floor(cy - rad - 5.0)))
            let r1 = min(VR - 1, Int(ceil(cy + rad + 5.0)))
            let c0 = max(2, Int(floor(cx - rad * 2.25 - 4.0)))
            let c1 = min(VC - 1, Int(ceil(cx + rad * 2.25 + 4.0)))
            guard r0 <= r1, c0 <= c1 else { break }
            for r in r0...r1 {
                for c in c0...c1 {
                    let dx = Double(c) - cx, dy = Double(r) - cy
                    let d = hypot(dx, dy)
                    switch kind {
                    case "sun":
                        if d <= rad {
                            cv.set(r, c, quantizeMixPx(["#FFF3C4", "#F7B96D", "#EC7D4E", "#D4523A"], d / max(1.0, rad)), 0.96)
                        } else if d <= rad + 2.8 && (r + c + Int(floor(t * 2.5))) % 2 == 0 {
                            cv.blend(r, c, .hex("#E07A56"), t: 0.38 * (0.6 + 0.4 * pulse), lit: 0.45)
                        }
                    case "full_moon":
                        if d <= rad {
                            let crater = sin(Double(c) * 0.45 + Double(r) * 0.35) > 0.55
                            cv.set(r, c, .hex(crater ? "#D8D2C5" : "#F5EFE0"), 0.94)
                        } else if d <= rad + 2.6 {
                            let halo = max(0.0, 1.0 - (d - rad) / 2.6)
                            cv.blend(r, c, .hex("#64748B"), t: 0.28 * pulse * halo, lit: 0.30 * halo)
                        }
                    case "eclipse":
                        if d >= rad - 1.45 && d <= rad + 1.15 {
                            let flare = 0.75 + 0.25 * sin(atan2(dy, dx) * 3.0 - t * 1.8)
                            cv.set(r, c, PixelRGB.hex("#F59E0B").mixed(with: .hex("#FFF8DC"), t: flare), 0.98)
                        } else if d < rad - 1.45 {
                            cv.set(r, c, .hex("#07090E"), 0.14)
                        } else if d <= rad + 3.0 {
                            let halo = max(0.0, 1.0 - (d - rad - 1.15) / 1.85)
                            cv.blend(r, c, .hex("#D97706"), t: 0.32 * halo, lit: 0.42 * halo)
                        }
                    case "ringed_planet":
                        let rx = dx * 0.92 + dy * 0.38
                        let ry = (-dx * 0.38 + dy * 0.92) * 2.6
                        let ringD = hypot(rx, ry)
                        let inRing = ringD >= rad * 1.32 && ringD <= rad * 2.05
                        if d <= rad {
                            let band = 0.5 + 0.5 * sin(dy * 0.8 - t * 0.8)
                            cv.set(r, c, PixelRGB.hex("#3B6E8C").mixed(with: .hex("#93D5EE"), t: band * 0.7), 0.86)
                        }
                        if inRing && (dy >= 0 || d > rad) {
                            let glint = 0.7 + 0.3 * sin(rx * 0.28 - t * 2.0)
                            cv.set(r, c, PixelRGB.hex("#94A3B8").mixed(with: .hex("#FDE68A"), t: glint), 0.88)
                        }
                    default: // crescent_moon
                        let dCut = hypot(dx - rad * 0.48, dy + rad * 0.24)
                        if d <= rad && dCut > rad * 0.88 {
                            cv.set(r, c, .hex(d < rad - 1.1 ? "#F5E9CC" : "#CDBE9C"), 0.95)
                        }
                    }
                }
            }

        case .auroraCurtain(let baseRow80, let hBase80, let waves, let spd):
            let baseRow = baseRow80 * 2
            let hBase = hBase80 * 2
            let ramp = ["#D4FBE8", "#7EE6BD", "#36B992", "#24806F", "#2A5A78", "#33456E"]
            for c in 4..<(VC - 4) {
                let cd = Double(c) * 0.5
                let hem = Double(baseRow) + 7.2 * sin(cd * 0.09 * Double(waves) - t * 0.85 * spd + 0.6) + 3.2 * sin(cd * 0.25 + t * 1.3 * spd)
                let substorm = 0.5 + 0.5 * sin(cd * 0.14 - t * 1.5 * spd + 1.1)
                let strength = 0.48 + 0.52 * substorm
                let hCol = Int((Double(hBase) * (0.55 + 0.55 * strength)).rounded())
                let bottom = Int(hem.rounded())
                let edgeFade = min(1.0, Double(min(c - 4, VC - 5 - c)) / 16.0)
                let rayShift = sin(Double(c) * 0.46 - t * 2.3 * spd)
                let clockCeil = showClock ? ((c >= 50 && c <= 109) ? 21 : ((c >= 44 && c <= 115) ? 17 : 4)) : 4
                for k in 0..<max(1, hCol) {
                    let rr = bottom - k
                    if rr < clockCeil { break }
                    let u = Double(k) / Double(max(1, hCol - 1))
                    if u > 0.44 && rayShift < -0.15 { continue }
                    if u > 0.76 && sin(Double(c) * 0.88 + t * 3.0 * spd) < 0.1 { continue }
                    let lv = max(0.22, (0.95 - 0.58 * u) * (0.62 + 0.38 * strength) * (0.52 + 0.48 * edgeFade))
                    cv.set(rr, c, quantizeMixPx(ramp, u), lv)
                }
            }

        case .cloudBands(let cnt, let minR80, let maxR80, let spd):
            let minR = minR80 * 2, maxR = maxR80 * 2
            for i in 0..<cnt {
                let u = Double(i) / Double(max(1, cnt - 1))
                let row = Int((Double(minR) + u * Double(maxR - minR)).rounded())
                let clen = (14 + (i * 5) % 11) * 2
                let vel = spd * 2.0 * (0.75 + 0.35 * Double(i))
                let baseX = posMod(hashUnit(seed &+ i &* 71) * 140.0 + t * vel, Double(VC + clen)) - Double(clen)
                for k in 0..<clen {
                    let cc = Int((baseX + Double(k)).rounded())
                    if cc >= 0 && cc < VC {
                        let arch = sin(Double(k) / Double(max(1, clen - 1)) * .pi)
                        cv.blend(row, cc, .hex("#7A8299"), t: 0.38 * arch, lit: 0.32 * arch)
                        if arch > 0.45 {
                            cv.blend(row - 1, cc, .hex("#949FB6"), t: 0.32 * arch, lit: 0.28 * arch)
                        }
                        if arch > 0.72 {
                            cv.blend(row - 2, cc, .hex("#B2BCD1"), t: 0.24 * arch, lit: 0.24 * arch)
                        }
                    }
                }
            }

        case .planetaryLimb(let pcx80, let apexRow80, let pr80, let sunOff80):
            let pcx = pcx80 * 2.0, apexRow = apexRow80 * 2, pr = pr80 * 2.0
            let pcy = Double(apexRow) + pr
            let sunC = pcx + sunOff80 * 2.0 + 19.0 * sin(t * 0.32)
            for r in max(26, apexRow - 4)..<VR {
                for c in 0..<VC {
                    let d = hypot(Double(c) - pcx, Double(r) - pcy)
                    if abs(d - pr) <= 2.1 {
                        let angFade = max(0.0, 1.0 - abs(Double(c) - sunC) / 76.0)
                        if d < pr {
                            cv.set(r, c, PixelRGB.hex("#224C7A").mixed(with: .hex("#9EE0FF"), t: angFade), angFade > 0.42 ? 0.92 : 0.58)
                        } else {
                            let rim = max(0.0, 1.0 - (d - pr) / 2.1)
                            cv.blend(r, c, PixelRGB.hex("#14263D").mixed(with: .hex("#3B82C4"), t: angFade), t: 0.85 * rim, lit: 0.52 * rim)
                        }
                    } else if d < pr - 2.1 {
                        let depth = min(1.0, (pr - d) / 28.0)
                        var body = PixelRGB.hex("#142742").mixed(with: .hex("#080D16"), t: depth)
                        let band = sin(Double(c) * 0.11 - t * 0.65 + Double(r) * 0.07) * cos(Double(r) * 0.155 - t * 0.22)
                        var lv = 0.20
                        if band > 0.66 && depth < 0.80 {
                            let gt = (band - 0.66) / 0.34
                            body = body.mixed(with: .hex("#3882A8"), t: 0.48 * gt)
                            lv = 0.28 + 0.28 * gt
                        }
                        cv.set(r, c, body, lv)
                    }
                }
            }

        case .mountainRange(let style, let peaks, let mainCol80, let peakRow80, let baseRow80, let snowRatio):
            let mainCol = mainCol80 * 2, peakRow = peakRow80 * 2, baseRow = baseRow80 * 2
            let spanH = max(12, baseRow - peakRow)
            if style == "fuji" && peaks == 1 {
                for r in peakRow..<baseRow {
                    let dy = Double(r - peakRow)
                    let halfW = 3.0 + 0.78 * dy + 0.006 * dy * dy
                    let c0 = max(0, Int(floor(Double(mainCol) - halfW)))
                    let c1 = min(VC - 1, Int(ceil(Double(mainCol) + halfW)))
                    if c0 <= c1 {
                        for c in c0...c1 {
                            let rel = Double(c - mainCol) / max(1.0, halfW)
                            let snowD = Double(spanH) * snowRatio + 2.2 * sin(Double(c) * 0.45)
                            if dy <= snowD && snowRatio > 0.05 {
                                cv.set(r, c, .hex(rel > 0.15 ? "#FFF6E8" : "#CBD5E1"), 0.90)
                            } else {
                                cv.set(r, c, .hex(rel > 0 ? "#263452" : "#182238"), 0.48)
                            }
                        }
                    }
                }
            } else {
                for c in 0..<VC {
                    var elev = 0.0
                    for p in 0..<peaks {
                        let jitter = Int(hashUnit(seed &+ p &* 31) * 18.0 - 8.0)
                        let rawPc = mainCol + (p - peaks / 2) * 38 + jitter
                        let pc = ((rawPc % VC) + VC) % VC
                        let ph = Double(spanH) * (p == 0 ? 1.0 : (0.62 + 0.28 * hashUnit(seed &+ p &* 59)))
                        let dist = Double(abs(c - pc))
                        let slope = style == "jagged_ice" ? 0.55 : (style == "rolling" ? 0.36 : 0.44)
                        let hHere = max(0.0, ph - dist * slope * (1.0 + 0.16 * sin(Double(c) * 0.35 + Double(p))))
                        elev = max(elev, hHere)
                    }
                    if style == "rolling" {
                        elev = max(elev, Double(spanH) * (0.32 + 0.16 * sin(Double(c) * 0.045 + 0.8)))
                    }
                    let topR = Int((Double(baseRow) - elev).rounded())
                    if max(22, topR) < baseRow {
                        for r in max(22, topR)..<baseRow {
                            let dy = Double(r - topR)
                            let snowLim = elev * snowRatio + 1.5 * sin(Double(c) * 0.55)
                            if dy <= snowLim && elev >= Double(spanH) * 0.45 && snowRatio > 0.05 {
                                cv.set(r, c, .hex(style == "jagged_ice" ? "#E2F1F8" : "#F1F5F9"), 0.88)
                            } else if r <= topR + 1 {
                                cv.set(r, c, .hex("#4B6478"), 0.54)
                            } else {
                                let shade = PixelRGB.hex("#1E2D3D").mixed(with: .hex("#101924"), t: min(1.0, dy / Double(max(8, spanH))))
                                cv.set(r, c, shade, 0.36)
                            }
                        }
                    }
                }
            }

        case .citySkyline(let c0_80, let c1_80, let baseR80, let maxH80, let winD):
            let c0 = c0_80 * 2, c1 = c1_80 * 2, baseR = baseR80 * 2, maxH = maxH80 * 2
            var c = c0, bIdx = 0
            while c < c1 {
                let bw = 5 + Int(hashUnit(seed &+ bIdx &* 43) * 6.5)
                let actualBw = min(c1, c + bw) - c
                if actualBw < 4 { break }
                let bh = 6 + Int(hashUnit(seed &+ bIdx &* 89 &+ 7) * Double(maxH))
                let topR = max(24, baseR - bh)
                for rr in topR..<baseR {
                    for cc in c..<(c + actualBw) {
                        let isEdge = (cc == c || rr == topR)
                        cv.set(rr, cc, .hex(isEdge ? "#243044" : "#141C2B"), isEdge ? 0.38 : 0.26)
                        if rr > topR + 1 && cc > c && cc < c + actualBw - 1 && (rr - topR) % 3 == 1 && (cc - c) % 2 == 1 {
                            let wh = hashUnit(seed &+ rr &* 97 &+ cc &* 31)
                            if wh < winD {
                                let flick = 0.5 + 0.5 * sin(t * (0.6 + wh * 1.8) + Double(rr + cc))
                                if flick > 0.25 {
                                    cv.set(rr, cc, .hex(wh < winD * 0.6 ? "#FDE68A" : "#7DD3FC"), 0.65 + 0.30 * flick)
                                }
                            }
                        }
                    }
                }
                if bh >= maxH - 4 && bIdx % 2 == 0 {
                    let blink = 0.5 + 0.5 * sin(t * 3.4 + Double(bIdx))
                    cv.set(topR - 1, c + actualBw / 2, .hex("#FB7185"), 0.55 + 0.42 * blink)
                }
                c += bw + 2
                bIdx += 1
            }

        case .monolithStructure(let kind, let col80, let topR80, let baseR80, let beacon):
            let col = col80 * 2, topR = topR80 * 2, baseR = baseR80 * 2
            switch kind {
            case "obelisk":
                for r in topR..<baseR {
                    let hw = r < topR + 6 ? 2 : 3
                    for cc in (col - hw)...(col + hw) {
                        let sh = cc == col - hw ? "#94A3B8" : (cc == col + hw ? "#2A2E39" : "#525866")
                        cv.set(r, cc, .hex(sh), cc == col - hw ? 0.56 : 0.40)
                    }
                }
                if beacon {
                    let fl = 0.75 + 0.25 * sin(t * 4.5)
                    for dr in 7...9 {
                        cv.set(topR + dr, col, .hex(dr == 8 ? "#FFF7D6" : "#F59E0B"), 0.96 * fl)
                    }
                }
            case "launch_tower":
                for r in topR..<baseR {
                    cv.set(r, col - 4, .hex("#64748B"), 0.58)
                    cv.set(r, col - 3, .hex("#475569"), 0.48)
                    if (r - topR) % 3 == 0 {
                        cv.set(r, col - 2, .hex("#475569"), 0.45)
                        cv.set(r, col - 1, .hex("#475569"), 0.45)
                    }
                    if r >= topR + 6 {
                        cv.set(r, col + 1, .hex("#F8FAFC"), 0.92)
                        cv.set(r, col + 2, .hex("#CBD5E1"), 0.84)
                    }
                }
                for dr in 4...5 { cv.set(topR + dr, col + 1, .hex("#EF4444"), 0.90) }
                if beacon {
                    let glow = 0.65 + 0.35 * sin(t * 5.0)
                    for dc in -4...5 {
                        cv.blend(baseR - 1, col + dc, .hex("#FDE68A"), t: 0.75 * glow, lit: 0.94 * glow)
                    }
                }
            case "torii_gate":
                let span = 12
                for cc in (col - span)...(col + span) {
                    cv.set(topR, cc, .hex("#D9534F"), 0.88)
                    cv.set(topR + 1, cc, .hex("#C94A46"), 0.82)
                    if abs(cc - col) <= span - 2 {
                        cv.set(topR + 4, cc, .hex("#B53F3B"), 0.78)
                    }
                }
                for r in (topR + 2)..<baseR {
                    for dc in 0...1 {
                        cv.set(r, col - span + 4 + dc, .hex("#C94A46"), 0.80)
                        cv.set(r, col + span - 5 + dc, .hex("#9E3532"), 0.72)
                    }
                }
            default: // lighthouse with sweeping searchlight cone
                for r in (topR + 4)..<baseR {
                    let u = Double(r - topR) / Double(max(1, baseR - topR))
                    let hw = u < 0.45 ? 2 : (u < 0.78 ? 3 : 4)
                    let stripe = ((r - topR) / 6) % 2 == 0
                    for cc in (col - hw)...(col + hw) {
                        cv.set(r, cc, .hex(stripe ? "#E2E8F0" : "#C85A48"), stripe ? 0.78 : 0.64)
                    }
                }
                for dr in 2...3 {
                    for cc in (col - 2)...(col + 2) { cv.set(topR + dr, cc, .hex("#FFF7D6"), 0.98) }
                }
                for cc in (col - 1)...(col + 1) { cv.set(topR + 1, cc, .hex("#475569"), 0.58) }
                if beacon {
                    let sweep = sin(t * 1.25)
                    let dirSign = sweep >= 0 ? 1 : -1
                    let reach = Int((12.0 + 44.0 * abs(sweep)).rounded())
                    if reach > 4 {
                        for step in 3..<reach {
                            let bc = col + dirSign * step
                            let br = topR + 2 - step / 14
                            let fade = (1.0 - Double(step) / Double(max(5, reach))) * abs(sweep)
                            let halfCone = 1 + step / 16
                            for dr in 0...halfCone {
                                let w = fade * (1.0 - Double(dr) / Double(halfCone + 2))
                                cv.blend(br + dr, bc, .hex(dr == 0 ? "#FEF3C7" : "#FDE68A"), t: 0.48 * w, lit: 0.76 * w)
                            }
                        }
                    }
                }
            }

        case .bridgeSpan(let row80, let c0_80, let c1_80, let towers, let train):
            let row = row80 * 2, c0 = c0_80 * 2, c1 = c1_80 * 2
            for c in c0...c1 {
                cv.set(row, c, .hex("#64748B"), 0.64)
                if c % 3 == 0 { cv.set(row + 1, c, .hex("#334155"), 0.40) }
            }
            let tCols = towers == 1 ? [c0 + (c1 - c0) / 2] : [c0 + (c1 - c0) / 3, c0 + 2 * (c1 - c0) / 3]
            for tc in tCols {
                for r in max(24, row - 16)..<min(VR - 4, row + 12) {
                    cv.set(r, tc, .hex("#94A3B8"), 0.74)
                    cv.set(r, tc + 1, .hex("#64748B"), 0.62)
                }
                cv.set(max(24, row - 16), tc, .hex("#F59E0B"), 0.92)
            }
            var c = c0
            while c <= c1 {
                let nearest = tCols.map { abs(c - $0) }.min() ?? 20
                let sag = min(12, Int((Double(nearest) * 0.32).rounded()))
                let cr = max(26, row - 14 + sag)
                if cr < row { cv.set(cr, c, .hex("#475569"), 0.44) }
                c += 2
            }
            if train {
                let spanLen = max(24, c1 - c0)
                let head = c0 + Int(posMod(t * 19.0, Double(spanLen + 24))) - 12
                for k in 0..<14 {
                    let tc = head - k
                    if tc >= c0 && tc <= c1 {
                        cv.set(row - 1, tc, .hex(k <= 1 ? "#FFF7D6" : "#7DD3FC"), k <= 1 ? 0.98 : 0.86)
                    }
                }
            }

        case .perspectiveGrid(let hz80, let spd):
            let hz = hz80 * 2
            for c in 0..<VC { cv.set(hz, c, .hex("#386682"), 0.62) }
            for r in (hz + 1)..<VR {
                let depth = Double(r - hz) / Double(max(1, VR - 1 - hz))
                let rowBg = PixelRGB.hex("#0A1320").mixed(with: .hex("#060A12"), t: depth)
                for c in 0..<VC { cv.set(r, c, rowBg, 0.12) }
                let scan = posMod(sqrt(depth) * 6.0 - t * spd * 0.65, 1.0)
                if scan < 0.14 {
                    for c in 0..<VC { cv.blend(r, c, .hex("#2C5875"), t: 0.55, lit: 0.42) }
                }
            }
            for beam in -8...8 {
                for r in (hz + 1)..<VR {
                    let depth = Double(r - hz) / Double(max(1, VR - 1 - hz))
                    let cc = Int((79.5 + Double(beam) * (5.2 + depth * 16.0)).rounded())
                    if cc >= 0 && cc < VC {
                        let isPulse = abs(posMod(depth * 3.0 - t * spd + Double(abs(beam)) * 0.2, 1.0) - 0.5) < 0.14
                        cv.set(r, cc, .hex(isPulse ? "#7DD3FC" : "#1E3F58"), isPulse ? 0.88 : 0.40)
                    }
                }
            }

        case .waterPlane(let hz80, let style, let wspd):
            let hz = hz80 * 2
            let snapG = cv.grid
            let snapL = cv.lit
            for c in 0..<VC { cv.set(hz, c, .hex("#2E4A66"), 0.50) }
            for r in (hz + 1)..<VR {
                let dy = r - hz
                let depth = Double(dy) / Double(max(1, VR - 1 - hz))
                let mirrorR = max(2, hz - dy)
                let ripShift = Int((2.2 * sin(t * 2.2 * wspd + Double(dy) * 0.45)).rounded())
                for c in 0..<VC {
                    let baseSea = PixelRGB.hex("#0E1C2E").mixed(with: .hex("#07101C"), t: depth)
                    let sc = max(0, min(VC - 1, c + ripShift))
                    let sIdx = mirrorR * VC + sc
                    let aboveC = snapG[sIdx]
                    let aboveL = snapL[sIdx]
                    var col = baseSea.mixed(with: aboveC, t: 0.36 * (1.0 - 0.45 * depth))
                    var lv = 0.15 + 0.35 * aboveL * (1.0 - 0.5 * depth)
                    if aboveL >= 0.82 && sin(Double(c) * 0.9 + Double(r) * 0.7 - t * 4.0 * wspd) > -0.15 {
                        col = col.mixed(with: aboveC, t: 0.72)
                        lv = max(lv, 0.82 * (1.0 - 0.3 * depth))
                    }
                    cv.set(r, c, col, lv)
                }
            }
            if style == "ocean_waves" {
                let flow = posMod(t * 0.46 * wspd, 1.0)
                for k in 0..<8 {
                    let kf = Double(k) + flow
                    let baseY = Double(hz) + 2.4 + kf * 1.8 + kf * kf * 0.38
                    if baseY >= Double(VR) { continue }
                    let near = min(1.0, kf / 7.5)
                    let fade = kf < 0.7 ? (kf / 0.7) : (kf > 7.2 ? max(0.0, (8.0 - kf) / 0.8) : 1.0)
                    let crest = PixelRGB.hex("#5D87A8").mixed(with: .hex("#D6EEF8"), t: near)
                    for c in 0..<VC {
                        let segMask = sin(Double(c) * 0.09 + Double(k) * 2.3 - t * 0.6 * wspd)
                        if segMask < (kf >= 2.5 ? -0.10 : 0.12) { continue }
                        let wy = Int((baseY + (0.5 + kf * 0.28) * sin(Double(c) * (0.20 - kf * 0.012) + Double(k) * 1.7 - t * 1.6 * wspd)).rounded())
                        if wy > hz && wy < VR {
                            cv.blend(wy, c, crest, t: 0.72 * fade, lit: (0.48 + 0.36 * near) * fade)
                        }
                    }
                }
            } else if style == "ice_floes" {
                for idx in 0..<10 {
                    let floeW = 7 + (idx % 4) * 4
                    let fy = hz + 3 + Int(hashUnit(seed &+ idx &* 61) * Double(max(3, VR - hz - 6)))
                    let dir = idx % 2 == 0 ? 1.0 : -1.0
                    let fx = Int(posMod(hashUnit(seed &+ idx &* 103) * Double(VC) + t * 1.1 * wspd * dir, Double(VC)))
                    for k in 0..<floeW {
                        cv.set(fy, (fx + k) % VC, .hex(k < floeW - 2 ? "#D8ECF4" : "#8FB4C9"), 0.80)
                    }
                }
            }

        case .orbitArc(let c0_80, let c1_80, let baseR80, let archH80, let actor):
            let c0 = c0_80 * 2, c1 = c1_80 * 2, baseR = baseR80 * 2, archH = archH80 * 2
            let span = max(24.0, Double(c1 - c0))
            let prog = posMod(t * 0.065, 1.0)
            let headC = Double(c0) + prog * span
            for c in c0...c1 {
                let u = Double(c - c0) / span
                let ay = Int((Double(baseR) - Double(archH) * sin(u * .pi)).rounded())
                if ay >= 20 && ay < VR {
                    let trail = headC - Double(c)
                    if trail >= 0 && trail <= 20.0 {
                        let k = 1.0 - trail / 20.0
                        cv.set(ay, c, PixelRGB.hex("#64748B").mixed(with: .hex("#FBBF24"), t: k), 0.45 + 0.50 * k)
                    } else if c % 3 == 0 {
                        cv.set(ay, c, .hex("#475569"), 0.34)
                    }
                }
            }
            let pc = Int(headC.rounded())
            let pu = max(0.0, min(1.0, Double(pc - c0) / span))
            let prRow = Int((Double(baseR) - Double(archH) * sin(pu * .pi)).rounded())
            switch actor {
            case "comet":
                for dr in -2...2 {
                    for dc in -2...2 where abs(dr) + abs(dc) <= 2 {
                        let core = (dr == 0 && dc == 0)
                        cv.set(prRow + dr, pc + dc, .hex(core ? "#FFF9E6" : "#7DD3FC"), core ? 1.0 : 0.88)
                    }
                }
            case "landing_booster":
                for dr in -2...0 { cv.set(prRow + dr, pc, .hex("#F8FAFC"), 0.92) }
                cv.set(prRow + 1, pc, .hex("#FFF3B0"), 0.98)
                cv.blend(prRow + 2, pc, .hex("#F97316"), t: 0.88, lit: 0.92)
                cv.blend(prRow + 3, pc, .hex("#EA580C"), t: 0.65, lit: 0.78)
            default:
                let craft: [(Int, Int, Bool)] = [
                    (0, 0, true), (-1, 0, false), (1, 0, false),
                    (0, -1, false), (0, -2, false), (0, -3, false),
                    (0, 1, false), (0, 2, false), (0, 3, false),
                    (-1, -2, false), (-1, 2, false),
                ]
                for (dr, dc, core) in craft {
                    cv.set(prRow + dr, pc + dc, .hex(core ? "#FFF6CC" : "#E2E8F0"), core ? 1.0 : 0.85)
                }
            }

        case .concentricRings(let cx80, let cy80, let rings, let outerR80, let spd, let coreGlow):
            let cx = cx80 * 2.0, cy = cy80 * 2.0, outerR = outerR80 * 2.0
            let topBound = showClock ? 21 : 6
            for idx in 0..<rings {
                let rad = outerR * (1.0 - Double(idx) * 0.27)
                let rot = t * spd * (idx % 2 == 0 ? 1.0 : -1.4)
                let r0 = max(topBound, Int(cy - rad - 2.0)), r1 = min(VR - 1, Int(cy + rad + 2.0))
                let c0 = max(2, Int(cx - rad - 2.0)), c1 = min(VC - 1, Int(cx + rad + 2.0))
                if r0 <= r1 && c0 <= c1 {
                    for r in r0...r1 {
                        for c in c0...c1 {
                            let d = hypot(Double(c) - cx, Double(r) - cy)
                            if abs(d - rad) <= 0.65 {
                                let ang = atan2(Double(r) - cy, Double(c) - cx) - rot
                                if idx == 0 || Int(floor(posMod(ang, .pi * 2.0) * 6.0)) % 2 == 0 {
                                    cv.set(r, c, .hex(idx == 0 ? "#8B6E42" : "#4A7C94"), 0.60)
                                }
                            }
                        }
                    }
                }
                let beads = idx == 0 ? 16 : 8
                for b in 0..<beads {
                    let ang = Double(b) * (2.0 * .pi / Double(beads)) + rot
                    let bx = Int((cx + cos(ang) * rad).rounded())
                    let by = Int((cy + sin(ang) * rad).rounded())
                    if by >= topBound {
                        cv.set(by, bx, .hex(b == 0 ? "#FFF5CC" : "#EBBF6E"), b == 0 ? 0.98 : 0.88)
                        if b == 0 {
                            for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where by + dr >= topBound {
                                cv.blend(by + dr, bx + dc, .hex("#FDE68A"), t: 0.45, lit: 0.62)
                            }
                        }
                    }
                }
            }
            if coreGlow {
                let pulse = 0.82 + 0.18 * sin(t * 3.6)
                let icx = Int(cx.rounded()), icy = Int(cy.rounded())
                for dr in -2...2 {
                    for dc in -2...2 {
                        let dist = hypot(Double(dc), Double(dr))
                        if dist <= 2.1 {
                            let core = dist < 0.8
                            cv.set(icy + dr, icx + dc, .hex(core ? "#FFF8DE" : "#F4B95A"), core ? pulse : 0.78 * pulse)
                        }
                    }
                }
            }

        case .networkGraph(let lcnt, let span80, let crow80, let spd):
            let span = span80 * 2, crow = crow80 * 2
            let startC = (VC - span) / 2
            let lcols = (0..<lcnt).map { startC + Int((Double($0 * span) / Double(max(1, lcnt - 1))).rounded()) }
            let lrows: [[Int]] = (0..<lcnt).map { i in
                let nNodes = (i % 2 == 1) ? 4 : 3
                return (0..<nNodes).map { k in crow + Int(((Double(k) - Double(nNodes - 1) / 2.0) * 10.0).rounded()) }
            }
            let wave = posMod(t * spd, Double(lcnt) + 0.6)
            for li in 0..<(lcnt - 1) {
                let x1 = lcols[li], x2 = lcols[li + 1]
                let seg = wave - Double(li)
                let steps = max(1, x2 - x1)
                for y1 in lrows[li] {
                    for y2 in lrows[li + 1] where abs(y1 - y2) <= 16 {
                        for st in 1..<steps {
                            let u = Double(st) / Double(steps)
                            let gx = x1 + st, gy = Int((Double(y1) * (1.0 - u) + Double(y2) * u).rounded())
                            var col = PixelRGB.hex("#2C6485")
                            var lv = 0.44
                            if abs(u - seg) < 0.22 {
                                let boost = 1.0 - abs(u - seg) / 0.22
                                col = col.mixed(with: .hex("#FDE68A"), t: 0.85 * boost)
                                lv = 0.55 + 0.42 * boost
                            }
                            cv.set(gy, gx, col, lv)
                        }
                    }
                }
            }
            for (li, lx) in lcols.enumerated() {
                let fire = max(0.0, 1.0 - abs(wave - Double(li)) * 1.3)
                for ly in lrows[li] {
                    for dr in -2...2 {
                        for dc in -2...2 where hypot(Double(dc), Double(dr)) <= 2.1 {
                            let core = (abs(dr) + abs(dc) <= 1)
                            let base = PixelRGB.hex(core ? "#FFF6D6" : "#5BA8C9")
                            cv.set(ly + dr, lx + dc, base.mixed(with: .hex("#FFE89E"), t: 0.5 * fire), (core ? 0.94 : 0.68) + 0.06 * fire)
                        }
                    }
                }
            }

        case .dataStreams(let mode, let crow80, let lanes, let spd):
            let crow = crow80 * 2
            let spectrum = ["#E65F5C", "#F28F3B", "#F5CB5C", "#52B788", "#38BDF8", "#5E60CE", "#9D4EDD"]
            switch mode {
            case "inward_beams":
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) * 4 + i * 8
                    guard rr >= 24 && rr <= VR - 10 else { continue }
                    let pktL = 12 + Int(posMod(t * spd * 2.0 + Double(i) * 8.0, 44.0))
                    let pktR = 146 - Int(posMod(t * spd * 2.0 + Double(i) * 8.0 + 4.0, 44.0))
                    for c in 12..<56 where (c + i) % 3 != 0 {
                        let hot = abs(c - pktL) <= 2
                        cv.set(rr, c, .hex(hot ? "#FFF3B0" : "#3885A3"), hot ? 0.96 : 0.62)
                    }
                    for c in 104..<148 where (c + i) % 3 != 0 {
                        let hot = abs(c - pktR) <= 2
                        cv.set(rr, c, .hex(hot ? "#FFF3B0" : "#3885A3"), hot ? 0.96 : 0.62)
                    }
                }
            case "horizontal_lanes":
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) * 4 + i * 8
                    guard rr >= 24 && rr <= VR - 10 else { continue }
                    let sCol = PixelRGB.hex(spectrum[(i * 2) % spectrum.count])
                    let head = 12 + Int(posMod(t * (spd + Double(i) * 0.9) * 2.0 + Double(i) * 18.0, 136.0))
                    for c in 12..<148 {
                        let dist = posMod(Double(head - c), 136.0)
                        if dist < 36.0 {
                            let fade = 1.0 - dist / 36.0
                            cv.blend(rr, c, sCol.mixed(with: PixelRGB(255, 255, 255), t: dist < 3.5 ? 0.55 : 0.0), t: 0.85 * fade, lit: 0.94 * fade)
                        }
                    }
                }
            case "vertical_matrix":
                let stepC = max(12, 112 / max(1, lanes))
                for i in 0..<lanes {
                    let cc = 24 + i * stepC
                    if cc >= VC - 16 { break }
                    let headR = 24 + Int(posMod(t * (spd * 0.7 + Double(i) * 0.4) * 2.0 + Double(i) * 10.0, 56.0))
                    for r in 24..<80 {
                        let dist = posMod(Double(headR - r), 56.0)
                        if dist < 18.0 {
                            let fade = 1.0 - dist / 18.0
                            cv.blend(r, cc, .hex(dist < 3.0 ? "#CCFBF1" : "#34D399"), t: 0.82 * fade, lit: 0.92 * fade)
                        }
                    }
                }
            default: // prism_dispersion
                let sc0 = 56, sc1 = 68
                for r in (crow - 18)...(crow + 18) {
                    for c in sc0...sc1 {
                        let edge = (c == sc0 || c == sc1 || r == crow - 18 || r == crow + 18)
                        cv.set(r, c, .hex(c == sc0 ? "#CFE2F8" : (edge ? "#6D8EB8" : "#162236")), c == sc0 ? 0.86 : (edge ? 0.68 : 0.38))
                    }
                }
                let pulseC = 6.0 + posMod(t * spd * 4.4, Double(sc0 - 6))
                for c in 6..<sc0 {
                    let rr = Int((Double(crow + 10) - Double(c - 6) * 10.0 / Double(sc0 - 6)).rounded())
                    let hot = abs(Double(c) - pulseC) < 3.5
                    cv.set(rr, c, .hex(hot ? "#FFFFFF" : "#E2E8F0"), hot ? 1.0 : 0.78)
                }
                for i in 0..<lanes {
                    let rr = crow - (lanes - 1) * 2 + i * 4
                    let sCol = PixelRGB.hex(spectrum[i % spectrum.count])
                    let dynLen = (28 + (i * 5) % 13) * 2
                    let off = t * (spd + Double(i) * 0.6) * 2.0 + Double(i) * 6.2
                    let head = Int(posMod(off, Double(dynLen)))
                    for k in 0..<dynLen {
                        let cc = sc1 + 4 + k
                        if cc >= VC - 4 { break }
                        let slot = Int(floor(Double(k) - off))
                        if ((slot &* 7 &+ i &* 3) % 5 == 0) && k > dynLen / 2 { continue }
                        let isH = abs(k - head) <= 2
                        cv.set(rr, cc, sCol.mixed(with: PixelRGB(255, 255, 255), t: isH ? 0.6 : 0.0), isH ? 0.98 : 0.82)
                    }
                }
            }

        case .driftingVessel(let kind, let row80, let dSign, let searchlight):
            let row = row80 * 2
            let cx = Int((posMod(40.0 + t * 2.3 * Double(dSign), Double(VC + 32)) - 16.0).rounded())
            let hullW = kind == "sailboat" ? 6 : 10
            for dr in 0...1 {
                let w = hullW - dr
                for dc in (-w)...w {
                    cv.set(row + dr, cx + dc, .hex(kind == "icebreaker" ? "#D97706" : "#CBD5E1"), 0.82)
                }
            }
            if kind == "sailboat" {
                for dr in 1...8 {
                    let span = max(1, (9 - dr) / 2)
                    for dc in 0..<span {
                        cv.set(row - dr, cx - dc * dSign, .hex("#F8FAFC"), 0.92)
                    }
                }
            } else {
                for dr in 1...2 { cv.set(row - dr, cx - dSign * 2, .hex("#E2E8F0"), 0.84) }
                cv.set(row - 3, cx - dSign * 2, .hex("#FBBF24"), 0.94)
            }
            if searchlight {
                for step in 2...20 {
                    let bc = cx + dSign * (hullW + step)
                    let br = row - 1 - step / 9
                    let fade = 1.0 - Double(step) / 21.0
                    cv.blend(br, bc, .hex("#FEF3C7"), t: 0.48 * fade, lit: 0.72 * fade)
                }
            }

        case .weatherParticles(let kind, let intensity, let wind):
            if kind == "shooting_stars" {
                let nMeteors = intensity == "light" ? 1 : 2
                for m in 0..<nMeteors {
                    let period = 6.5 + Double(m) * 3.2
                    let cyc = floor((t + Double(m) * 2.7) / period)
                    let loc = (t + Double(m) * 2.7) - cyc * period
                    if loc >= 0 && loc <= 1.35 {
                        let u1 = hashUnit(seed &+ Int(cyc) &* 977 &+ m &* 31)
                        let u2 = hashUnit(seed &+ Int(cyc) &* 613 &+ m &* 73)
                        let dDir = u2 >= 0.5 ? 1.0 : -1.0
                        let sc = dDir > 0 ? (20.0 + u1 * 72.0) : (68.0 + u1 * 72.0)
                        let sr = 6.0 + u2 * 22.0
                        let prog = loc / 1.35
                        let hc = sc + dDir * prog * 34.0, hr = sr + prog * 12.0
                        for tail in 0..<9 {
                            let tc = Int((hc - dDir * Double(tail)).rounded())
                            let tr = Int((hr - Double(tail) * 0.36).rounded())
                            if tr >= 2 && tr <= 44 && tc >= 2 && tc < VC - 2 && cv.litAt(tr, tc) < 0.45 {
                                let fade = (1.0 - Double(tail) / 9.0) * sin(prog * .pi)
                                if fade > 0.1 {
                                    cv.blend(tr, tc, .hex(tail <= 1 ? "#FFF9E6" : "#93C5FD"), t: 0.90 * fade, lit: 0.95 * fade)
                                }
                            }
                        }
                    }
                }
            } else {
                let cnt = intensity == "light" ? 14 : (intensity == "rich" ? 44 : 28)
                for i in 0..<cnt {
                    let h1 = hashUnit(seed &+ i &* 173 &+ 11)
                    let h2 = hashUnit(seed &+ i &* 311 &+ 47)
                    switch kind {
                    case "rain":
                        let spd = 32.0 + h2 * 16.0
                        let ry = posMod(h1 * Double(VR) + t * spd, Double(VR))
                        let rx = posMod(h2 * Double(VC) + t * wind * 16.0, Double(VC))
                        let ir = Int(ry), ic = Int(rx)
                        if !(showClock && ir >= 4 && ir <= 19 && ic >= 52 && ic <= 107) {
                            cv.blend(ir, ic, .hex("#93C5FD"), t: 0.55, lit: 0.62)
                            cv.blend(ir - 1, Int(rx - wind * 0.6), .hex("#60A5FA"), t: 0.36, lit: 0.44)
                        }
                    case "snow":
                        let spd = 6.4 + h2 * 4.4
                        let ry = posMod(h1 * Double(VR) + t * spd, Double(VR))
                        let sway = 3.2 * sin(t * 1.4 + Double(i))
                        let rx = posMod(h2 * Double(VC) + sway + t * wind * 6.0, Double(VC))
                        let ir = Int(ry), ic = Int(rx)
                        if !(showClock && ir >= 4 && ir <= 19 && ic >= 52 && ic <= 107) {
                            cv.blend(ir, ic, .hex("#F1F5F9"), t: 0.72, lit: 0.80)
                        }
                    case "rising_embers":
                        let period = 6.5 + h2 * 3.5
                        let u = posMod(t * 0.85 + h1 * period, period) / period
                        let ir = Int((78.0 - u * 52.0).rounded())
                        let ic = Int(posMod(28.0 + h2 * 104.0 + 4.8 * sin(u * 5.0 + Double(i)) + u * wind * 16.0, Double(VC)).rounded())
                        let fade = sin(u * .pi)
                        if ir >= 20 && ir < VR && fade > 0.15 {
                            cv.blend(ir, ic, .hex("#FCD34D"), t: 0.78 * fade, lit: 0.88 * fade)
                        }
                    default: // fireflies
                        let ir = 26 + Int(h1 * 48.0 + 3.6 * sin(t * 0.9 + Double(i)))
                        let ic = Int(posMod(h2 * Double(VC) + 5.0 * cos(t * 0.7 + Double(i) * 1.7), Double(VC)))
                        let glow = max(0.0, sin(t * (1.8 + h2 * 1.5) + Double(i) * 2.3))
                        if glow > 0.25 {
                            cv.blend(ir, ic, .hex("#FDE68A"), t: 0.80 * glow, lit: 0.90 * glow)
                        }
                    }
                }
            }

        case .flockingBirds(let baseR80, let cnt, let dSign):
            let baseR = baseR80 * 2
            let leadX = Int((posMod(30.0 + t * 4.6 * Double(dSign), Double(VC + 40)) - 20.0).rounded())
            let leadY = baseR + Int((2.2 * sin(t * 0.85)).rounded())
            for idx in 0..<cnt {
                let bx = leadX - idx * 8 * dSign
                let by = leadY + (idx % 2) * 3
                let wingUp = Int(floor(t * 4.6 + Double(idx))) % 2 == 0
                if by >= 20 && by < VR - 12 {
                    cv.blend(by, bx, .hex("#CBD5E1"), t: 0.70, lit: 0.64)
                    let wy = wingUp ? by - 1 : by + 1
                    for dx in [-2, -1, 1, 2] {
                        cv.blend(abs(dx) == 2 ? wy : by, bx + dx, .hex("#94A3B8"), t: 0.55, lit: 0.50)
                    }
                }
            }
        }
    }

    private func buildLivingVirtualScene(
        theme: DailyTheme?,
        t: Double,
        elapsed: Double,
        animated: Bool,
        showClock: Bool
    ) -> VirtualPixelCanvas {
        if !cachedComposedLayers.isEmpty {
            var vCanvas = VirtualPixelCanvas(bg: cachedBaseBg, fg: cachedBaseFg, acc: cachedBaseAcc)
            var hasPrism = false
            for prim in cachedComposedLayers {
                if case .dataStreams(let mode, _, _, _) = prim, mode == "prism_dispersion" {
                    hasPrism = true
                }
                drawComposedPrimitive160(prim, in: &vCanvas, seed: cachedComposedSeed, t: t, showClock: showClock)
            }
            let rawAd = cachedArtDirection
            let stageAd = ResolvedArtDirection(
                paletteFamily: rawAd.paletteFamily,
                light: rawAd.light,
                composition: rawAd.composition,
                density: rawAd.density,
                mirror: false
            )
            applyArtDirectionAndColorRamp160(
                to: &vCanvas,
                sceneId: "composed_stage",
                ad: stageAd,
                dateSeed: cachedComposedSeed,
                t: t,
                elapsed: elapsed,
                animated: animated,
                showClock: showClock,
                tintCapOverride: hasPrism ? 0.50 : 1.05,
                alreadyBaseTinted: false
            )
            return vCanvas
        }

        let sid = theme?.scene_id ?? ""
        let accHex = cachedAccentHex
        var raw80: PixelCanvas
        var isAlreadyTinted = false
        var hasBakedBoard = false
        switch sid {
        case "orbital_horizon": raw80 = buildOrbitalHorizon(t: t, accentHex: accHex)
        case "fuji_dawn": raw80 = buildFujiDawn(t: t, accentHex: accHex)
        case "aurora_magnetosphere": raw80 = buildAurora(t: t, accentHex: accHex)
        case "tidal_cycle": raw80 = buildTidalCycle(t: t, accentHex: accHex)
        case "prism_cipher": raw80 = buildPrismCipher(t: t, accentHex: accHex)
        case "neural_lattice": raw80 = buildNeuralLattice(t: t, accentHex: accHex)
        case "silicon_wafer": raw80 = buildSiliconWafer(t: t, accentHex: accHex)
        case "quantum_vault": raw80 = buildQuantumVault(t: t, accentHex: accHex)
        case "golden_astrolabe": raw80 = buildGoldenAstrolabe(t: t, accentHex: accHex)
        case "monolith_vigil": raw80 = buildMonolithVigil(t: t, accentHex: accHex)
        default:
            let fb = buildFallbackCanvas(theme: theme, t: t)
            raw80 = fb.canvas
            hasBakedBoard = fb.hasBakedBoard
            isAlreadyTinted = true
        }

        if !showClock && Self.floatingScenes.contains(sid) {
            let rCenters: [String: Double] = [
                "golden_astrolabe": 25.5,
                "neural_lattice": 25.0,
                "quantum_vault": 25.5,
                "silicon_wafer": 25.0,
                "prism_cipher": 23.0,
            ]
            if let rc = rCenters[sid] {
                let dr = max(-6, min(6, Int((21.5 - rc).rounded())))
                shiftCanvas(&raw80, dr: dr, dc: 0, fill: raw80.boardBg)
            }
        }

        var vCanvas = upscaleCanvasToVirtual(raw80)
        let rawAd = cachedArtDirection
        let effectiveAd = ResolvedArtDirection(
            paletteFamily: rawAd.paletteFamily,
            light: rawAd.light,
            composition: rawAd.composition,
            density: rawAd.density,
            mirror: hasBakedBoard ? false : rawAd.mirror
        )
        applyArtDirectionAndColorRamp160(
            to: &vCanvas,
            sceneId: sid,
            ad: effectiveAd,
            dateSeed: cachedDateSeed,
            t: t,
            elapsed: elapsed,
            animated: animated,
            showClock: showClock,
            alreadyBaseTinted: isAlreadyTinted
        )
        return vCanvas
    }

    // MARK: - Live Chamfered 7x11 Sky Clock on 160x90 Grid

    private func currentFormattedTime(from now: Date, use24Hour: Bool) -> (timeStr: String, secFrac: Double) {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        var hour = comps.hour ?? 0
        if !use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let minute = comps.minute ?? 0
        let secFrac = Double(comps.nanosecond ?? 0) / 1_000_000_000.0 + Double((comps.second ?? 0) % 2)
        return (String(format: "%02d:%02d", hour, minute), secFrac)
    }

    private func stampLiveClock160(
        on canvas: inout VirtualPixelCanvas,
        timeChars: [Character],
        secFrac: Double,
        alpha: Double,
        t: Double,
        animated: Bool
    ) {
        let fade = max(0.0, min(1.0, alpha))
        guard fade > 0.02 else { return }

        if activeTimeChars.isEmpty {
            activeTimeChars = timeChars
            prevTimeChars = timeChars
        } else if timeChars != activeTimeChars {
            prevTimeChars = activeTimeChars
            activeTimeChars = timeChars
            minuteTransitionStart = t
        }

        let wipeProgress = animated ? min(1.0, max(0.0, (t - minuteTransitionStart) / 0.45)) : 1.0
        let startRow = 6

        for r in 4...18 {
            for c in 53...106 where canvas.litAt(r, c) > 0.28 {
                let bgSample = canvas.colorAt(2, c)
                let cur = canvas.colorAt(r, c)
                let curL = canvas.litAt(r, c)
                canvas.set(r, c, cur.mixed(with: bgSample, t: 0.72 * fade), curL * (1.0 - 0.80 * fade) + 0.14 * fade)
            }
        }

        let widths = timeChars.compactMap { Self.digits160[$0]?.first?.count }
        guard widths.count == timeChars.count else { return }
        let gap = 3
        let totalW = widths.reduce(0, +) + (timeChars.count - 1) * gap
        var cx = (VirtualPixelCanvas.cols - totalW) / 2
        let colonPulse = animated ? (0.42 + 0.58 * (0.5 + 0.5 * cos(secFrac * .pi))) : 0.92

        for (idx, ch) in timeChars.enumerated() {
            guard let mat = Self.digits160[ch], let w = mat.first?.count else { continue }
            let prevCh = idx < prevTimeChars.count ? prevTimeChars[idx] : ch
            let prevMat = Self.digits160[prevCh] ?? mat
            let changed = (prevCh != ch && wipeProgress < 1.0)

            for r in 0..<mat.count {
                let useNew = !changed || (Double(r) / Double(mat.count) <= wipeProgress)
                let rowStr = Array(useNew ? mat[r] : prevMat[r])
                for c in 0..<min(w, rowStr.count) where rowStr[c] == "1" {
                    let gx = cx + c
                    let gy = startRow + r
                    if ch == ":" {
                        let pulse = colonPulse * fade
                        canvas.blend(gy, gx, canvas.acc, t: pulse, lit: 0.22 + 0.74 * pulse)
                    } else {
                        let isWipeEdge = changed && abs(Double(r) / Double(mat.count) - wipeProgress) < 0.18
                        let col = isWipeEdge ? canvas.acc.mixed(with: canvas.fg, t: 0.5) : canvas.fg
                        canvas.blend(gy, gx, col, t: fade, lit: 0.18 + 0.78 * fade)
                    }
                }
            }
            cx += w + gap
        }
    }

    // MARK: - Unified 160x90 Frame Composition + Metal / Offscreen / CPU Presentation

    private func composeVirtualFrame(
        at simElapsed: Double,
        now: Date = Date()
    ) -> (canvas: VirtualPixelCanvas, pose: PixelCameraPose) {
        let anim = payload.prefs.enableShimmer
        let showClock = payload.prefs.showClock
        let showCaption = payload.prefs.showCaption
        let hasText = (!cachedTitleLine.isEmpty || !cachedPoemLine.isEmpty)

        let pose = director.cameraPose(
            at: simElapsed,
            showCaption: showCaption,
            hasText: hasText,
            animated: anim
        )
        let sceneTime = anim ? simElapsed : 0.0
        var vCanvas = buildLivingVirtualScene(
            theme: payload.theme,
            t: sceneTime,
            elapsed: simElapsed,
            animated: anim,
            showClock: showClock
        )

        let (timeStr, secFrac) = currentFormattedTime(from: now, use24Hour: payload.prefs.use24Hour)
        if showClock && pose.clockAlpha > 0.03 {
            stampLiveClock160(
                on: &vCanvas,
                timeChars: Array(timeStr),
                secFrac: secFrac,
                alpha: pose.clockAlpha,
                t: simElapsed,
                animated: anim
            )
        }

        if showCaption {
            director.overlayManuscriptIfActive(
                on: &vCanvas,
                title: cachedTitleLine,
                poem: cachedPoemLine,
                event: cachedEventLine,
                dateStr: cachedDateStr,
                timeStr: timeStr,
                showCaption: showCaption,
                animated: anim,
                elapsed: simElapsed
            )
        }

        return (vCanvas, pose)
    }

    private func presentToMetalLayer(_ mLayer: CAMetalLayer) -> PixelMetalRenderer.LiveRenderOutcome {
        let outcome = metalRenderer.renderToMetalLayer(
            mLayer,
            cols: VirtualPixelCanvas.cols,
            rows: VirtualPixelCanvas.rows,
            time: elapsed
        ) {
            let (vCanvas, pose) = composeVirtualFrame(at: elapsed)
            vCanvas.packRGBA(into: &rgbaBuffer)
            let bg = (vCanvas.boardBg.r, vCanvas.boardBg.g, vCanvas.boardBg.b)
            return (rgbaBuffer, bg, pose)
        }
        lastLiveRenderOutcome = outcome
        switch outcome {
        case .presented:
            livePresentedFrameCount += 1
            transientDropBackoffUntil = 0
        case .droppedTransient:
            transientDropBackoffUntil = CACurrentMediaTime() + 0.5
        case .unavailable:
            metalRuntimeFailed = true
            teardownMetalLayer()
            needsDisplay = true
        }
        return outcome
    }

    private func renderLiveMetalFrame() -> PixelMetalRenderer.LiveRenderOutcome {
        guard metalRenderer.isAvailable && !metalRuntimeFailed else { return .unavailable }
        guard let mLayer = ensureMetalLayerConfigured() else { return .droppedTransient }
        return presentToMetalLayer(mLayer)
    }

    public func renderSnapshotCGImage(
        width: Int,
        height: Int,
        elapsedOverride: Double? = nil,
        payloadOverride: SaverPayload? = nil
    ) -> CGImage? {
        let savedPayload = self.payload
        let savedPrevTime = self.prevTimeChars
        let savedActiveTime = self.activeTimeChars
        let savedMinuteStart = self.minuteTransitionStart
        let hasPayloadOverride = (payloadOverride != nil)
        let hasTimeOverride = (elapsedOverride != nil)

        defer {
            if hasPayloadOverride {
                self.payload = savedPayload
                rebuildCachedPayloadMetadata()
                rebuildCachedComposedStage()
            }
            if hasTimeOverride || hasPayloadOverride {
                self.prevTimeChars = savedPrevTime
                self.activeTimeChars = savedActiveTime
                self.minuteTransitionStart = savedMinuteStart
            }
        }

        if let customPayload = payloadOverride {
            self.payload = customPayload
            rebuildCachedPayloadMetadata()
            rebuildCachedComposedStage()
        }
        let rawT = elapsedOverride ?? elapsed
        let simT = rawT.isFinite ? max(0.0, rawT) : 0.0
        let (vCanvas, pose) = composeVirtualFrame(at: simT)
        vCanvas.packRGBA(into: &rgbaBuffer)
        let bg = (vCanvas.boardBg.r, vCanvas.boardBg.g, vCanvas.boardBg.b)
        return metalRenderer.renderOffscreenCGImage(
            width: width,
            height: height,
            rgbaBytes: rgbaBuffer,
            cols: VirtualPixelCanvas.cols,
            rows: VirtualPixelCanvas.rows,
            boardBg: bg,
            pose: pose,
            time: simT
        )
    }

    private func drawCPUFallbackVirtualCanvas(in ctx: CGContext, canvas: VirtualPixelCanvas) {
        let bgCol = NSColor(
            srgbRed: CGFloat(canvas.boardBg.r) / 255.0,
            green: CGFloat(canvas.boardBg.g) / 255.0,
            blue: CGFloat(canvas.boardBg.b) / 255.0,
            alpha: 1.0
        )
        ctx.setFillColor(bgCol.cgColor)
        ctx.fill(bounds)

        let VC = CGFloat(VirtualPixelCanvas.cols)
        let VR = CGFloat(VirtualPixelCanvas.rows)
        let pitch = max(1.0, max(bounds.width / VC, bounds.height / VR))
        let gap = pitch * 0.165
        let tile = max(0.75, pitch - gap)
        let radius = tile * 0.245
        let gridW = VC * pitch
        let gridH = VR * pitch
        let originX = bounds.midX - gridW * 0.5
        let topY = bounds.midY + gridH * 0.5

        for r in 0..<VirtualPixelCanvas.rows {
            let y = topY - CGFloat(r + 1) * pitch + gap * 0.5
            if y + tile < bounds.minY || y > bounds.maxY { continue }
            for c in 0..<VirtualPixelCanvas.cols {
                let x = originX + CGFloat(c) * pitch + gap * 0.5
                if x + tile < bounds.minX || x > bounds.maxX { continue }
                let px = canvas.colorAt(r, c)
                ctx.setFillColor(
                    CGColor(
                        srgbRed: CGFloat(px.r) / 255.0,
                        green: CGFloat(px.g) / 255.0,
                        blue: CGFloat(px.b) / 255.0,
                        alpha: 1.0
                    )
                )
                let rect = CGRect(x: x, y: y, width: tile, height: tile)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.fillPath()
            }
        }
    }

    public override func draw(_ rect: NSRect) {
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let backing = min(3.0, max(1.0, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0))
        let pxW = Int(min(16384.0, max(16.0, (bounds.width * backing).rounded())))
        let pxH = Int(min(16384.0, max(9.0, (bounds.height * backing).rounded())))

        if let cgImg = renderSnapshotCGImage(width: pxW, height: pxH) {
            ctx.interpolationQuality = .high
            ctx.draw(cgImg, in: bounds)
            return
        }

        let (vCanvas, _) = composeVirtualFrame(at: elapsed)
        drawCPUFallbackVirtualCanvas(in: ctx, canvas: vCanvas)
    }
}
