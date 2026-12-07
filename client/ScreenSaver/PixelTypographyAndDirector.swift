import Cocoa
import Foundation

struct PixelRGB: Equatable {
    var r: Int
    var g: Int
    var b: Int

    init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = max(0, min(255, r))
        self.g = max(0, min(255, g))
        self.b = max(0, min(255, b))
    }

    static func hex(_ raw: String, fallback: PixelRGB = PixelRGB(11, 15, 23)) -> PixelRGB {
        guard raw.utf8.count <= 32 else { return fallback }
        let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n\r"))
        guard s.utf8.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
        return PixelRGB(Int((v >> 16) & 0xFF), Int((v >> 8) & 0xFF), Int(v & 0xFF))
    }

    func mixed(with other: PixelRGB, t: Double) -> PixelRGB {
        let k = max(0.0, min(1.0, t))
        let inv = 1.0 - k
        return PixelRGB(
            Int((Double(r) * inv + Double(other.r) * k).rounded()),
            Int((Double(g) * inv + Double(other.g) * k).rounded()),
            Int((Double(b) * inv + Double(other.b) * k).rounded())
        )
    }

    var luminance: Double {
        (0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)) / 255.0
    }
}

struct GalleryPaletteSpec {
    let bg: PixelRGB
    let tint: PixelRGB
    let accent: PixelRGB
    let fg: PixelRGB
    let strength: Double
}

struct VirtualPixelCanvas {
    static let cols = 160
    static let rows = 90
    static let cellCount = cols * rows

    var grid: [PixelRGB]
    var lit: [Double]
    var boardBg: PixelRGB
    var fg: PixelRGB
    var acc: PixelRGB

    init(bg: PixelRGB, fg: PixelRGB = PixelRGB(238, 244, 255), acc: PixelRGB = PixelRGB(111, 211, 184)) {
        self.grid = Array(repeating: bg, count: Self.cellCount)
        self.lit = Array(repeating: 0.0, count: Self.cellCount)
        self.boardBg = bg
        self.fg = fg
        self.acc = acc
    }

    @inline(__always)
    func index(_ r: Int, _ c: Int) -> Int {
        r * Self.cols + c
    }

    @inline(__always)
    func colorAt(_ r: Int, _ c: Int) -> PixelRGB {
        guard r >= 0, r < Self.rows, c >= 0, c < Self.cols else { return boardBg }
        return grid[r * Self.cols + c]
    }

    @inline(__always)
    func litAt(_ r: Int, _ c: Int) -> Double {
        guard r >= 0, r < Self.rows, c >= 0, c < Self.cols else { return 0.0 }
        return lit[r * Self.cols + c]
    }

    @inline(__always)
    mutating func set(_ r: Int, _ c: Int, _ color: PixelRGB, _ l: Double) {
        guard r >= 0, r < Self.rows, c >= 0, c < Self.cols else { return }
        let idx = r * Self.cols + c
        grid[idx] = color
        lit[idx] = max(0.0, min(1.0, l))
    }

    @inline(__always)
    mutating func blend(_ r: Int, _ c: Int, _ color: PixelRGB, t: Double, lit l: Double) {
        guard r >= 0, r < Self.rows, c >= 0, c < Self.cols else { return }
        let idx = r * Self.cols + c
        grid[idx] = grid[idx].mixed(with: color, t: t)
        lit[idx] = max(lit[idx], max(0.0, min(1.0, l)))
    }

    mutating func mirrorHorizontally() {
        for r in 0..<Self.rows {
            let base = r * Self.cols
            var lo = 0
            var hi = Self.cols - 1
            while lo < hi {
                grid.swapAt(base + lo, base + hi)
                lit.swapAt(base + lo, base + hi)
                lo += 1
                hi -= 1
            }
        }
    }

    func packRGBA(into buffer: inout [UInt8]) {
        let total = Self.cellCount * 4
        if buffer.count != total {
            buffer = [UInt8](repeating: 0, count: total)
        }
        var offset = 0
        for i in 0..<Self.cellCount {
            let px = grid[i]
            let lv = max(0.0, min(1.0, lit[i]))
            buffer[offset] = UInt8(px.r)
            buffer[offset + 1] = UInt8(px.g)
            buffer[offset + 2] = UInt8(px.b)
            buffer[offset + 3] = UInt8((lv * 255.0).rounded())
            offset += 4
        }
    }
}

// MARK: - Sub-Intensity Active-Matrix Pixel Glyph Rasterizer (CJK + ASCII)

final class PixelGlyphRasterizer {
    struct Glyph {
        let width: Int
        let height: Int
        let advance: Int
        let coverage: [Double] // width * height, row-major top-to-bottom
    }

    private struct GlyphKey: Hashable {
        let ch: Character
        let size: Int
        let bold: Bool
    }

    private var cache: [GlyphKey: Glyph] = [:]
    private let graySpace = CGColorSpaceCreateDeviceGray()

    func clear() {
        cache.removeAll(keepingCapacity: true)
    }

    func glyph(for ch: Character, size: Int, bold: Bool = false) -> Glyph {
        let clampedSize = max(7, min(24, size))
        let key = GlyphKey(ch: ch, size: clampedSize, bold: bold)
        if let existing = cache[key] { return existing }
        if cache.count > 640 { cache.removeAll(keepingCapacity: true) }

        if ch == " " {
            let adv = max(3, Int((Double(clampedSize) * 0.36).rounded()))
            let g = Glyph(width: adv, height: clampedSize, advance: adv, coverage: Array(repeating: 0.0, count: adv * clampedSize))
            cache[key] = g
            return g
        }

        let isASCII = ch.unicodeScalars.allSatisfy { $0.value < 128 }
        let boxW = isASCII ? max(8, clampedSize + 2) : (clampedSize + 4)
        let boxH = clampedSize + 4
        var raw = [UInt8](repeating: 0, count: boxW * boxH)

        let font: NSFont = {
            if isASCII {
                return NSFont.monospacedSystemFont(ofSize: CGFloat(clampedSize) * 0.94, weight: bold ? .heavy : .bold)
            }
            let names = bold
                ? ["PingFangSC-Semibold", "PingFangSC-Medium", "STHeitiSC-Medium"]
                : ["PingFangSC-Medium", "PingFangSC-Regular", "STHeitiSC-Light"]
            for n in names {
                if let f = NSFont(name: n, size: CGFloat(clampedSize) * 0.92) { return f }
            }
            return NSFont.systemFont(ofSize: CGFloat(clampedSize) * 0.92, weight: bold ? .semibold : .medium)
        }()

        raw.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: boxW,
                      height: boxH,
                      bitsPerComponent: 8,
                      bytesPerRow: boxW,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return }

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setAllowsFontSmoothing(false)
            ctx.setShouldSmoothFonts(false)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let attr = NSAttributedString(
                string: String(ch),
                attributes: [.font: font, .foregroundColor: NSColor.white]
            )
            let sz = attr.size()
            let dx = (CGFloat(boxW) - sz.width) * 0.5
            let dy = (CGFloat(boxH) - sz.height) * 0.5
            attr.draw(at: NSPoint(x: dx, y: dy))
            NSGraphicsContext.restoreGraphicsState()
        }

        // Extract clampedSize rows centered vertically; CGContext byte row 0 is top of bitmap buffer
        let startY = max(0, (boxH - clampedSize) / 2)
        var minX = boxW, maxX = -1
        var peak: Double = 0.0

        for r in 0..<clampedSize {
            let srcRow = min(boxH - 1, startY + r)
            for c in 0..<boxW {
                let v = Double(raw[srcRow * boxW + c]) / 255.0
                if v > 0.16 {
                    if c < minX { minX = c }
                    if c > maxX { maxX = c }
                    if v > peak { peak = v }
                }
            }
        }

        if maxX < minX || peak < 0.05 {
            let adv = max(3, clampedSize / 2)
            let g = Glyph(width: adv, height: clampedSize, advance: adv, coverage: Array(repeating: 0.0, count: adv * clampedSize))
            cache[key] = g
            return g
        }

        let w = max(1, maxX - minX + 1)
        let norm = 1.0 / max(0.52, peak)
        var cov = [Double](repeating: 0.0, count: w * clampedSize)
        for r in 0..<clampedSize {
            let srcRow = min(boxH - 1, startY + r)
            for c in 0..<w {
                let v = (Double(raw[srcRow * boxW + (minX + c)]) / 255.0) * norm
                // Quantize gently so core strokes hit crisp 0.92..1.0 while diagonals keep clean active-matrix steps
                cov[r * w + c] = v < 0.22 ? 0.0 : min(1.0, pow(v, 0.78))
            }
        }

        let gap = isASCII ? 1 : max(1, clampedSize >= 14 ? 2 : 1)
        let adv = w + gap
        let built = Glyph(width: w, height: clampedSize, advance: adv, coverage: cov)
        cache[key] = built
        return built
    }

    func measureWidth(_ text: String, size: Int, bold: Bool = false) -> Int {
        var total = 0
        for ch in text {
            total += glyph(for: ch, size: size, bold: bold).advance
        }
        return max(0, total - 1)
    }
}

// MARK: - Macintosh 3-Shot Camera Director, Color Ramps & Live Pixel Typewriter

final class MacintoshDirectorRig {
    static let cycleDuration: Double = 56.0

    static let paletteRingOrder: [String] = [
        "ink_jade",
        "nocturne_indigo",
        "plum_twilight",
        "vermilion_lacquer",
        "dusk_amber",
        "bronze_patina",
        "porcelain_celadon",
        "glacier_mist",
    ]

    // Classic 11x16 Macintosh Arrow Pointer ('.' transparent, 'W' white border, 'B' black fill)
    private static let macArrowSprite: [String] = [
        "W..........",
        "WW.........",
        "WBW........",
        "WBBW.......",
        "WBBBW......",
        "WBBBBW.....",
        "WBBBBBW....",
        "WBBBBBBW...",
        "WBBBBBBBW..",
        "WBBBBBBBBW.",
        "WBBBBWWWWWW",
        "WBBWBBW....",
        "WBW.WBBW...",
        "WW..WBBW...",
        "W....WBBW..",
        "......WW...",
    ]

    // Classic 7x17 High-Contrast Macintosh I-Beam Text Selection Cursor ('B' dark halo, 'W' bright white beam)
    private static let macIBeamSprite: [String] = [
        "BBBBBBB",
        "BWW.WWB",
        "BBBWBBB",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "..BWB..",
        "BBBWBBB",
        "BWW.WWB",
        "BBBBBBB",
    ]

    private static let bayer4x4: [[Double]] = [
        [ 0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0],
        [12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0],
        [ 3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0],
        [15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0],
    ]

    let rasterizer = PixelGlyphRasterizer()

    private func smooth(_ x: Double) -> Double {
        let u = max(0.0, min(1.0, x))
        return u * u * (3.0 - 2.0 * u)
    }

    private func easeInOutSine(_ x: Double) -> Double {
        let u = max(0.0, min(1.0, x))
        return -(cos(.pi * u) - 1.0) * 0.5
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private func posMod(_ a: Double, _ m: Double) -> Double {
        guard m > 0 else { return 0 }
        let r = fmod(a, m)
        return r < 0 ? r + m : r
    }

    // MARK: - 1. Camera Trajectory Rig (Orthographic Panorama <-> 2.5D Tilted Close-Up Pan)

    func cameraPose(at elapsed: Double, showCaption: Bool, hasText: Bool, animated: Bool) -> PixelCameraPose {
        if !animated {
            return PixelCameraPose(focusCol: 80.0, focusRow: 45.0, zoom: 1.0, pitchDeg: 0.0, yawDeg: 0.0, rollDeg: 0.0, clockAlpha: 1.0)
        }

        let withManuscript = showCaption && hasText
        let cycle = posMod(elapsed, Self.cycleDuration)

        // Keyframe table: (time, focusCol, focusRow, zoom, pitchDeg, yawDeg, rollDeg)
        let kf: [(t: Double, cx: Double, cy: Double, z: Double, p: Double, y: Double, r: Double)]
        if withManuscript {
            kf = [
                ( 0.0,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                // Shot 1: Scale in to Macintosh Pixel Manuscript keeping left margin & [□] close box fully in frame
                ( 2.4,  62.0, 34.0, 1.42,  8.5, -5.2, -0.7),
                ( 5.8,  72.0, 44.0, 1.34,  8.0, -1.6, -0.3),
                ( 9.8,  76.0, 50.0, 1.30,  7.5, +2.4, +0.4),
                (14.0,  76.0, 55.0, 1.30,  7.0, +1.8, +0.3),
                // Frame mouse cursor glide & inverse drag-selection across full Title
                (16.0,  68.0, 39.0, 1.34,  6.5, -2.5, -0.4),
                (18.8,  70.0, 41.0, 1.32,  6.0, -1.8, -0.3),
                // Shot 2: Manuscript dissolves -> Dive into 2.5D Macro Scenic Glide across living world
                (22.6,  52.0, 55.0, 2.04, 11.6, -8.5, -1.2),
                (31.5,  82.0, 48.0, 2.12, 11.0, +0.5,  0.0),
                (40.2, 110.0, 41.0, 1.90,  9.6, +8.5, +1.2),
                // Shot 3: Scale out smoothly to Orthographic Full-Screen Panorama + Live Sky Clock
                (44.2,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                (56.0,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
            ]
        } else {
            // Pure Scenic Camera Choreography when caption is turned off
            kf = [
                ( 0.0,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                ( 3.6,  50.0, 54.0, 2.05, 11.5, -8.5, -1.1),
                (18.0, 110.0, 40.0, 2.12, 11.0, +8.5, +1.1),
                (22.5,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                (31.0,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                (34.8, 108.0, 58.0, 1.96, 10.5, +7.5, +1.0),
                (48.0,  54.0, 38.0, 1.90, 10.0, -7.5, -1.0),
                (52.2,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
                (56.0,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
            ]
        }

        var idx = 0
        while idx + 1 < kf.count - 1 && cycle >= kf[idx + 1].t {
            idx += 1
        }
        let a = kf[idx]
        let b = kf[min(kf.count - 1, idx + 1)]
        let span = max(0.001, b.t - a.t)
        let u = easeInOutSine((cycle - a.t) / span)

        let z = lerp(a.z, b.z, u)
        let clkAlpha = 1.0 - smooth((z - 1.06) / 0.24)
        return PixelCameraPose(
            focusCol: lerp(a.cx, b.cx, u),
            focusRow: lerp(a.cy, b.cy, u),
            zoom: z,
            pitchDeg: lerp(a.p, b.p, u),
            yawDeg: lerp(a.y, b.y, u),
            rollDeg: lerp(a.r, b.r, u),
            clockAlpha: clkAlpha
        )
    }

    // MARK: - 2. Directional Spectrum Color Ramp Engine (3 sweeps per 56s cycle)

    struct ColorRampState {
        let specA: GalleryPaletteSpec
        let specB: GalleryPaletteSpec
        let dirX: Double
        let dirY: Double
        let waveCenter: Double // -0.4 .. +1.4; <= -1 means pure specA
        let active: Bool
    }

    private static let defaultPaletteSpec = GalleryPaletteSpec(
        bg: .hex("#0A1412"),
        tint: PixelRGB(110, 196, 170),
        accent: .hex("#6FD3B8"),
        fg: .hex("#EAF5F1"),
        strength: 0.56
    )

    func colorRampState(
        primaryFamily: String,
        palettes: [String: GalleryPaletteSpec],
        elapsed: Double,
        animated: Bool
    ) -> ColorRampState {
        let fallback = palettes["ink_jade"] ?? Self.defaultPaletteSpec
        let p0 = palettes[primaryFamily] ?? fallback
        if !animated || primaryFamily == "gallery_original" {
            return ColorRampState(specA: p0, specB: p0, dirX: 1.0, dirY: 0.0, waveCenter: -2.0, active: false)
        }

        let ring = Self.paletteRingOrder
        let baseIdx = ring.firstIndex(of: primaryFamily) ?? 0
        let fam0 = palettes[ring[baseIdx]] ?? p0
        // Step +2 and +5 around the 8-palette museum wheel for distinct warm <-> cool chromatic contrast
        let fam1 = palettes[ring[(baseIdx + 2) % ring.count]] ?? p0
        let fam2 = palettes[ring[(baseIdx + 5) % ring.count]] ?? p0

        let cycle = posMod(elapsed, Self.cycleDuration)
        // Ramp 1 (23.5..28.5s): Diagonal Down-Right fam0 -> fam1 (proj in 0.00..1.41)
        if cycle < 23.5 {
            return ColorRampState(specA: fam0, specB: fam0, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 28.5 {
            let p = (cycle - 23.5) / 5.0
            return ColorRampState(specA: fam0, specB: fam1, dirX: 0.76, dirY: 0.65, waveCenter: -0.26 + p * 1.96, active: true)
        } else if cycle < 33.5 {
            return ColorRampState(specA: fam1, specB: fam1, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 38.5 {
            // Ramp 2 (33.5..38.5s): Right-to-Left fam1 -> fam2 (proj in -0.96..+0.28)
            let p = (cycle - 33.5) / 5.0
            return ColorRampState(specA: fam1, specB: fam2, dirX: -0.96, dirY: 0.28, waveCenter: -1.24 + p * 2.04, active: true)
        } else if cycle < 45.5 {
            return ColorRampState(specA: fam2, specB: fam2, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 50.5 {
            // Ramp 3 (45.5..50.5s): Top-to-Bottom fam2 -> fam0 (proj in 0.00..1.13)
            let p = (cycle - 45.5) / 5.0
            return ColorRampState(specA: fam2, specB: fam0, dirX: 0.14, dirY: 0.99, waveCenter: -0.26 + p * 1.68, active: true)
        } else {
            return ColorRampState(specA: fam0, specB: fam0, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        }
    }

    func blendedPaletteAtCell(
        r: Int,
        c: Int,
        ramp: ColorRampState
    ) -> (bg: PixelRGB, tint: PixelRGB, accent: PixelRGB, fg: PixelRGB, strength: Double, crestGlow: Double) {
        if !ramp.active {
            let s = ramp.specA
            return (s.bg, s.tint, s.accent, s.fg, s.strength, 0.0)
        }
        let u = Double(c) / Double(VirtualPixelCanvas.cols - 1)
        let v = Double(r) / Double(VirtualPixelCanvas.rows - 1)
        let proj = u * ramp.dirX + v * ramp.dirY
        // Behind wavefront (proj < waveCenter) has already transitioned to specB!
        let w = 1.0 - smooth((proj - ramp.waveCenter + 0.24) / 0.48)
        let crestDist = abs(proj - ramp.waveCenter)
        let crest = crestDist < 0.16 ? (1.0 - crestDist / 0.16) : 0.0
        return (
            ramp.specA.bg.mixed(with: ramp.specB.bg, t: w),
            ramp.specA.tint.mixed(with: ramp.specB.tint, t: w),
            ramp.specA.accent.mixed(with: ramp.specB.accent, t: w),
            ramp.specA.fg.mixed(with: ramp.specB.fg, t: w),
            min(0.85, lerp(ramp.specA.strength, ramp.specB.strength, w) + 0.08 * crest),
            crest
        )
    }

    // MARK: - 3. Live Pixel Manuscript Window, Typewriter, Caret & Mouse Selection

    private func splitPoemClauses(_ text: String) -> (String, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        guard chars.count > 9 else { return (trimmed, "") }
        let mid = Double(chars.count) * 0.5
        let seps: Set<Character> = ["，", "、", "；", "：", ",", ";", " "]
        var best: Int? = nil
        for (i, ch) in chars.enumerated() where seps.contains(ch) {
            let pos = i + 1
            if pos < 3 || pos > chars.count - 3 { continue }
            if let b = best {
                if abs(Double(pos) - mid) < abs(Double(b) - mid) {
                    best = pos
                }
            } else {
                best = pos
            }
        }
        let splitIdx = best ?? min(chars.count - 2, max(4, chars.count / 2))
        let c1 = String(chars[0..<splitIdx]).trimmingCharacters(in: .whitespaces)
        let c2 = String(chars[splitIdx...]).trimmingCharacters(in: .whitespaces)
        return (c1, c2)
    }

    private func typedCount(for chars: [Character], localTime: Double, duration: Double) -> Int {
        if localTime <= 0 || chars.isEmpty { return 0 }
        if localTime >= duration { return chars.count }
        // Slight human rhythm jitter + micro-pause on punctuation
        var weights: [Double] = []
        weights.reserveCapacity(chars.count)
        let pauses: Set<Character> = ["，", "。", "·", "：", ",", "."]
        for (i, ch) in chars.enumerated() {
            let jitter = 0.82 + 0.36 * Double((i * 7 + 3) % 5) / 4.0
            weights.append(pauses.contains(ch) ? 2.1 : jitter)
        }
        let sumW = max(0.001, weights.reduce(0, +))
        let target = (localTime / max(0.1, duration)) * sumW
        var acc = 0.0
        for (i, w) in weights.enumerated() {
            acc += w
            if target < acc { return i + 1 }
        }
        return chars.count
    }

    @discardableResult
    private func drawPixelString(
        _ text: String,
        visibleCount: Int,
        xStart: Int,
        yTop: Int,
        size: Int,
        bold: Bool,
        color: PixelRGB,
        clipMinC: Int,
        clipMaxC: Int,
        highlightMaxC: Int? = nil,
        highlightBg: PixelRGB? = nil,
        highlightFg: PixelRGB? = nil,
        in cv: inout VirtualPixelCanvas,
        ditherLimit: Double
    ) -> (endCol: Int, fullWidth: Int) {
        let chars = Array(text)
        let count = max(0, min(chars.count, visibleCount))
        var curX = xStart

        for idx in 0..<count {
            let g = rasterizer.glyph(for: chars[idx], size: size, bold: bold)
            for gr in 0..<g.height {
                let rr = yTop + gr
                guard rr >= 0 && rr < VirtualPixelCanvas.rows else { continue }
                for gc in 0..<g.width {
                    let cc = curX + gc
                    if cc < clipMinC || cc > clipMaxC { continue }
                    if Self.bayer4x4[rr & 3][cc & 3] >= ditherLimit { continue }

                    let isHighlighted = highlightMaxC.map { cc <= $0 } ?? false
                    let cov = g.coverage[gr * g.width + gc]
                    if isHighlighted, let hBg = highlightBg, let hFg = highlightFg {
                        if cov > 0.24 {
                            cv.set(rr, cc, hBg.mixed(with: hFg, t: min(1.0, cov * 1.1)), 0.36)
                        } else {
                            cv.set(rr, cc, hBg, 0.94)
                        }
                    } else if cov > 0.20 {
                        cv.blend(rr, cc, color, t: cov, lit: 0.42 + 0.56 * cov)
                    }
                }
                // Fill inter-glyph gap inside inverse selection bar
                if let hMax = highlightMaxC, let hBg = highlightBg {
                    for gc in g.width..<g.advance {
                        let cc = curX + gc
                        if cc >= clipMinC && cc <= min(clipMaxC, hMax) && Self.bayer4x4[rr & 3][cc & 3] < ditherLimit {
                            cv.set(rr, cc, hBg, 0.94)
                        }
                    }
                }
            }
            curX += g.advance
        }
        return (curX, rasterizer.measureWidth(text, size: size, bold: bold))
    }

    private func drawCaret(col: Int, yTop: Int, height: Int, color: PixelRGB, elapsed: Double, ditherLimit: Double, in cv: inout VirtualPixelCanvas) {
        // Classic 0.53s Macintosh caret blink (stays solid while actively moving)
        let blinkOn = fmod(elapsed, 0.92) < 0.54
        guard blinkOn else { return }
        for r in yTop..<(yTop + height) {
            guard r >= 0 && r < VirtualPixelCanvas.rows, col >= 0 && col < VirtualPixelCanvas.cols else { continue }
            if Self.bayer4x4[r & 3][col & 3] < ditherLimit {
                cv.set(r, col, color, 0.98)
            }
        }
    }

    private func drawCursorSprite(_ sprite: [String], tipRow: Int, tipCol: Int, accent: PixelRGB, isIBeam: Bool, in cv: inout VirtualPixelCanvas) {
        let offR = isIBeam ? -8 : 0
        let offC = isIBeam ? -3 : 0
        for (dr, line) in sprite.enumerated() {
            let rr = tipRow + offR + dr
            guard rr >= 0 && rr < VirtualPixelCanvas.rows else { continue }
            for (dc, ch) in line.enumerated() where ch != "." {
                let cc = tipCol + offC + dc
                guard cc >= 0 && cc < VirtualPixelCanvas.cols else { continue }
                if ch == "W" {
                    cv.set(rr, cc, isIBeam ? PixelRGB(255, 255, 255) : PixelRGB(248, 250, 252), 1.0)
                } else {
                    cv.set(rr, cc, PixelRGB(12, 16, 22), 0.20)
                }
            }
        }
    }

    func overlayManuscriptIfActive(
        on cv: inout VirtualPixelCanvas,
        title: String,
        poem: String,
        event: String,
        dateStr: String,
        timeStr: String,
        showCaption: Bool,
        animated: Bool,
        elapsed: Double
    ) {
        guard showCaption, (!title.isEmpty || !poem.isEmpty) else { return }

        if !animated {
            // Calm single-line pixel header strip at bottom when animation is disabled
            let rawLine = (title.isEmpty || title == poem) ? (poem.isEmpty ? title : poem) : (poem.isEmpty ? title : "\(title) · \(poem)")
            let maxW = 142
            var fitted = ""
            var accW = 0
            let ellW = rasterizer.glyph(for: "…", size: 11, bold: false).advance
            let rawChars = Array(rawLine)
            for (idx, ch) in rawChars.enumerated() {
                let gw = rasterizer.glyph(for: ch, size: 11, bold: false).advance
                let remNeedsEllipsis = idx < rawChars.count - 1
                if accW + gw + (remNeedsEllipsis ? ellW : 0) > maxW && !fitted.isEmpty {
                    fitted.append("…")
                    break
                }
                fitted.append(ch)
                accW += gw
            }
            let w = min(maxW, rasterizer.measureWidth(fitted, size: 11, bold: false))
            let sx = max(8, (VirtualPixelCanvas.cols - w) / 2)
            let pillL = max(4, sx - 4)
            let pillR = min(VirtualPixelCanvas.cols - 5, sx + w + 3)
            let veilBg = cv.boardBg.mixed(with: PixelRGB(10, 14, 22), t: 0.72)
            for r in 73...86 {
                for c in pillL...pillR {
                    cv.set(r, c, cv.colorAt(r, c).mixed(with: veilBg, t: 0.78), min(cv.litAt(r, c), 0.14))
                }
            }
            _ = drawPixelString(fitted, visibleCount: fitted.count, xStart: sx, yTop: 75, size: 11, bold: false, color: cv.fg, clipMinC: pillL, clipMaxC: pillR, in: &cv, ditherLimit: 2.0)
            return
        }

        let cycle = posMod(elapsed, Self.cycleDuration)
        guard cycle < 20.8 else { return }

        // Bayer ordered-dither dissolve in (0.0..1.1s) and dissolve out (19.1..20.8s)
        let ditherLimit: Double
        if cycle < 1.1 {
            ditherLimit = cycle / 1.1
        } else if cycle > 19.1 {
            ditherLimit = max(0.0, (20.8 - cycle) / 1.7)
        } else {
            ditherLimit = 2.0
        }
        guard ditherLimit > 0.02 else { return }

        let wL = 12, wR = 147, wT = 12, wB = 80
        let innerL = wL + 6, innerR = wR - 6

        // 1. Recessed pixel drop shadow (+2, +2)
        for r in (wT + 2)...min(VirtualPixelCanvas.rows - 1, wB + 2) {
            for c in (wL + 2)...min(VirtualPixelCanvas.cols - 1, wR + 2) {
                if r <= wB && c <= wR { continue }
                if Self.bayer4x4[r & 3][c & 3] < ditherLimit {
                    let idx = cv.index(r, c)
                    cv.grid[idx] = cv.grid[idx].mixed(with: PixelRGB(0, 0, 0), t: 0.62)
                    cv.lit[idx] *= 0.45
                }
            }
        }

        // 2. Translucent dark obsidian Macintosh manuscript sheet + classic striped title bar
        let sheetBg = cv.boardBg.mixed(with: PixelRGB(18, 24, 34), t: 0.42)
        let borderCol = cv.fg.mixed(with: cv.boardBg, t: 0.58)
        let titleBarBot = wT + 8

        for r in wT...wB {
            for c in wL...wR {
                if Self.bayer4x4[r & 3][c & 3] >= ditherLimit { continue }
                let isOuterBorder = (r == wT || r == wB || c == wL || c == wR || r == titleBarBot)
                if isOuterBorder {
                    cv.set(r, c, borderCol, 0.56)
                } else if r < titleBarBot {
                    let barFill = sheetBg.mixed(with: cv.fg, t: 0.06)
                    let isPinstripe = (r == wT + 3 || r == wT + 5) && (c >= wL + 9 && c <= wR - 4)
                    cv.set(r, c, isPinstripe ? borderCol.mixed(with: sheetBg, t: 0.42) : barFill, isPinstripe ? 0.38 : 0.18)
                } else if r == 65 && c >= innerL && c <= innerR && (c % 2 == 0) {
                    // Delicate dotted separator above plain-language news prompt
                    cv.set(r, c, borderCol.mixed(with: sheetBg, t: 0.35), 0.34)
                } else {
                    // Keep 12% of live background stars/aurora breathing faintly through the dark card
                    let tinted = sheetBg.mixed(with: cv.colorAt(r, c), t: 0.12)
                    cv.set(r, c, tinted, 0.11)
                }
            }
        }

        // Classic 3x3 Macintosh Close Box [□] at top-left of title bar
        for dr in 0...3 {
            for dc in 0...3 {
                let rr = wT + 2 + dr, cc = wL + 3 + dc
                if Self.bayer4x4[rr & 3][cc & 3] < ditherLimit {
                    let rim = (dr == 0 || dr == 3 || dc == 0 || dc == 3)
                    cv.set(rr, cc, rim ? cv.acc : sheetBg, rim ? 0.85 : 0.16)
                }
            }
        }

        // Centered header tag inside title bar: "HH:MM · YYYY.MM.DD"
        let cleanDate = dateStr.replacingOccurrences(of: "-", with: ".")
        let headerTag = " \(timeStr) · \(cleanDate) "
        let hw = rasterizer.measureWidth(headerTag, size: 7, bold: true)
        let hx = max(wL + 10, (wL + wR - hw) / 2)
        // Clear pinstripes behind header text
        for r in (wT + 1)..<titleBarBot {
            for c in max(wL + 9, hx - 2)...min(wR - 3, hx + hw + 2) where Self.bayer4x4[r & 3][c & 3] < ditherLimit {
                cv.set(r, c, sheetBg.mixed(with: cv.fg, t: 0.06), 0.18)
            }
        }
        _ = drawPixelString(headerTag, visibleCount: headerTag.count, xStart: hx, yTop: wT + 1, size: 7, bold: true, color: cv.fg.mixed(with: cv.acc, t: 0.35), clipMinC: wL + 9, clipMaxC: wR - 3, in: &cv, ditherLimit: ditherLimit)

        // 3. Stage-by-Stage Human-Cadence Pixel Typewriter
        let heroTitle = title.isEmpty ? (poem.isEmpty ? "每日脉搏" : poem) : title
        let distinctPoem = (poem == heroTitle) ? "" : poem
        let (clause1, clause2) = distinctPoem.isEmpty ? ("", "") : splitPoemClauses(distinctPoem)
        let promptEvent = event.isEmpty ? "" : "› 今日 · \(event)"

        let titleChars = Array(heroTitle)
        let c1Chars = Array(clause1)
        let c2Chars = Array(clause2)
        let evChars = Array(promptEvent)

        let c1Start = 3.65
        let c2Start = clause1.isEmpty ? c1Start : 6.85
        let evStart = clause1.isEmpty ? 3.85 : (clause2.isEmpty ? 6.95 : 9.85)

        let titleCount = typedCount(for: titleChars, localTime: cycle - 1.15, duration: 2.15)
        let c1Count = typedCount(for: c1Chars, localTime: cycle - c1Start, duration: 2.85)
        let c2Count = typedCount(for: c2Chars, localTime: cycle - c2Start, duration: 2.65)
        let evCount = typedCount(for: evChars, localTime: cycle - evStart, duration: 4.15)

        let availLineW = innerR - innerL
        let titleSize = rasterizer.measureWidth(heroTitle, size: 15, bold: true) <= availLineW ? 15 : 13
        let maxClauseLen = max(c1Chars.count, c2Chars.count)
        let poemSize: Int = maxClauseLen >= 12 ? 10 : (maxClauseLen >= 10 ? 11 : 12)

        // Inverse drag-selection window on Title during 15.35s .. 19.1s
        var highlightMaxCol: Int? = nil
        let titleFullW = rasterizer.measureWidth(heroTitle, size: titleSize, bold: true)
        let titleStartCol = innerL
        let titleEndCol = min(innerR, titleStartCol + titleFullW)

        if cycle >= 15.35 {
            let selProg = easeInOutSine(min(1.0, (cycle - 15.35) / 1.65))
            highlightMaxCol = titleStartCol + Int((Double(max(1, titleEndCol - titleStartCol)) * selProg).rounded())
            // Pad 1 pixel row above, below, and 1px left margin of title for a flush Macintosh selection bar
            if let hMax = highlightMaxCol, hMax > titleStartCol {
                for padR in [22, 23 + titleSize] {
                    for cc in (titleStartCol - 1)...min(innerR, hMax) where Self.bayer4x4[padR & 3][cc & 3] < ditherLimit {
                        cv.set(padR, cc, cv.acc, 0.94)
                    }
                }
                let leftPadC = titleStartCol - 1
                for rr in 23..<(23 + titleSize) where Self.bayer4x4[rr & 3][leftPadC & 3] < ditherLimit {
                    cv.set(rr, leftPadC, cv.acc, 0.94)
                }
            }
        }

        let darkTextOnAccent = cv.acc.luminance > 0.48 ? PixelRGB(10, 14, 20) : PixelRGB(250, 252, 255)
        let tRes = drawPixelString(
            heroTitle,
            visibleCount: titleCount,
            xStart: titleStartCol,
            yTop: 23,
            size: titleSize,
            bold: true,
            color: cv.fg,
            clipMinC: innerL - 1,
            clipMaxC: innerR,
            highlightMaxC: highlightMaxCol,
            highlightBg: cv.acc,
            highlightFg: darkTextOnAccent,
            in: &cv,
            ditherLimit: ditherLimit
        )

        let c1PartialW = rasterizer.measureWidth(String(c1Chars.prefix(c1Count)), size: poemSize, bold: false)
        let c1Shift = max(0, c1PartialW - (availLineW - 2))
        let c1Res = drawPixelString(
            clause1,
            visibleCount: c1Count,
            xStart: innerL - c1Shift,
            yTop: 40,
            size: poemSize,
            bold: false,
            color: cv.fg.mixed(with: cv.acc, t: 0.14),
            clipMinC: innerL,
            clipMaxC: innerR,
            in: &cv,
            ditherLimit: ditherLimit
        )

        var c2EndCol = innerL
        if !clause2.isEmpty {
            let c2PartialW = rasterizer.measureWidth(String(c2Chars.prefix(c2Count)), size: poemSize, bold: false)
            let c2Shift = max(0, c2PartialW - (availLineW - 2))
            let c2Res = drawPixelString(
                clause2,
                visibleCount: c2Count,
                xStart: innerL - c2Shift,
                yTop: 53,
                size: poemSize,
                bold: false,
                color: cv.fg.mixed(with: cv.acc, t: 0.14),
                clipMinC: innerL,
                clipMaxC: innerR,
                in: &cv,
                ditherLimit: ditherLimit
            )
            c2EndCol = c2Res.endCol
        }

        // Typewriter carriage scroll for plain-language event line so 11px characters never squish or truncate!
        var evCaretCol = innerL
        if !promptEvent.isEmpty && evCount > 0 {
            let partialStr = String(evChars.prefix(evCount))
            let partialW = rasterizer.measureWidth(partialStr, size: 11, bold: false)
            let availW = innerR - innerL - 3
            let scrollShift: Int
            if cycle < 14.2 {
                scrollShift = max(0, partialW - availW)
            } else {
                // Smoothly scroll back toward beginning after typing completes
                let maxShift = max(0, partialW - availW)
                let backP = easeInOutSine(min(1.0, (cycle - 14.2) / 2.2))
                scrollShift = Int((Double(maxShift) * (1.0 - backP)).rounded())
            }
            let evRes = drawPixelString(
                promptEvent,
                visibleCount: evCount,
                xStart: innerL - scrollShift,
                yTop: 67,
                size: 11,
                bold: false,
                color: cv.fg.mixed(with: cv.boardBg, t: 0.22),
                clipMinC: innerL,
                clipMaxC: innerR,
                in: &cv,
                ditherLimit: ditherLimit
            )
            evCaretCol = min(innerR, max(innerL, evRes.endCol))
        }

        // 4. Blinking Active Pixel Caret following current active typing line
        let evEnd = evStart + 4.35
        if cycle >= 1.0 && cycle < 14.5 {
            let caretC: Int
            let caretY: Int
            let caretH: Int
            if cycle < c1Start || (clause1.isEmpty && promptEvent.isEmpty) {
                caretC = min(innerR, tRes.endCol + 1)
                caretY = 23; caretH = titleSize
            } else if !clause1.isEmpty && cycle < (clause2.isEmpty ? evStart : c2Start) {
                caretC = min(innerR, c1Res.endCol + 1)
                caretY = 40; caretH = poemSize
            } else if !clause2.isEmpty && cycle < evStart {
                caretC = min(innerR, c2EndCol + 1)
                caretY = 53; caretH = poemSize
            } else if !promptEvent.isEmpty {
                caretC = min(innerR, evCaretCol + 1)
                caretY = 67; caretH = 11
            } else {
                caretC = min(innerR, (clause2.isEmpty ? c1Res.endCol : c2EndCol) + 1)
                caretY = clause2.isEmpty ? 40 : 53; caretH = poemSize
            }
            let activelyTyping = (cycle < 3.35)
                || (!clause1.isEmpty && cycle >= c1Start && cycle < c1Start + 2.9)
                || (!clause2.isEmpty && cycle >= c2Start && cycle < c2Start + 2.7)
                || (!promptEvent.isEmpty && cycle >= evStart && cycle < evEnd - 0.2)
            drawCaret(
                col: caretC,
                yTop: caretY,
                height: caretH,
                color: cv.acc,
                elapsed: activelyTyping ? 0.1 : elapsed,
                ditherLimit: ditherLimit,
                in: &cv
            )
        }

        // 5. Classic Macintosh Arrow -> I-Beam Cursor Glide & Drag Selection (14.4s .. 19.0s)
        if cycle >= 14.4 && cycle <= 19.0 {
            if cycle < 15.35 {
                // Arrow glides from lower-right corner up to Title start
                let p = easeInOutSine((cycle - 14.4) / 0.95)
                let cr = Int(lerp(74.0, 29.0, p).rounded())
                let cc = Int(lerp(132.0, Double(titleStartCol), p).rounded())
                drawCursorSprite(Self.macArrowSprite, tipRow: cr, tipCol: cc, accent: cv.acc, isIBeam: false, in: &cv)
            } else if cycle < 17.3 {
                // I-Beam drags across Title
                let p = easeInOutSine(min(1.0, (cycle - 15.35) / 1.65))
                let cc = titleStartCol + Int((Double(max(1, titleEndCol - titleStartCol)) * p).rounded())
                drawCursorSprite(Self.macIBeamSprite, tipRow: 23 + titleSize / 2, tipCol: cc, accent: cv.acc, isIBeam: true, in: &cv)
            } else {
                // Arrow rests gently to the right of the highlighted Title
                let p = easeInOutSine(min(1.0, (cycle - 17.3) / 0.85))
                let cr = Int(lerp(30.0, 35.0, p).rounded())
                let cc = Int(lerp(Double(titleEndCol + 2), Double(min(innerR - 6, titleEndCol + 9)), p).rounded())
                drawCursorSprite(Self.macArrowSprite, tipRow: cr, tipCol: cc, accent: cv.acc, isIBeam: false, in: &cv)
            }
        }
    }
}
