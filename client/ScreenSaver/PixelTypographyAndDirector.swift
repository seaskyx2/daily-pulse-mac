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
                return NSFont.monospacedSystemFont(ofSize: CGFloat(clampedSize) * 0.94, weight: bold ? .bold : .medium)
            }
            let names = bold
                ? ["PingFangSC-Medium", "PingFangSC-Regular", "STHeitiSC-Medium"]
                : ["PingFangSC-Regular", "PingFangSC-Medium", "STHeitiSC-Light"]
            for n in names {
                if let f = NSFont(name: n, size: CGFloat(clampedSize) * 0.94) { return f }
            }
            return NSFont.systemFont(ofSize: CGFloat(clampedSize) * 0.94, weight: bold ? .medium : .regular)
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
                // Crisp threshold prevents stroke bridging inside complex CJK characters while keeping smooth diagonals
                cov[r * w + c] = v < 0.28 ? 0.0 : min(1.0, pow(v, 1.02))
            }
        }

        let gap = isASCII ? 1 : (clampedSize >= 16 ? 2 : 1)
        let adv = w + gap
        let built = Glyph(width: w, height: clampedSize, advance: adv, coverage: cov)
        cache[key] = built
        return built
    }

    func measureWidth(_ text: String, size: Int, bold: Bool = false) -> Int {
        guard !text.isEmpty else { return 0 }
        var total = 0
        var lastGap = 1
        for ch in text {
            let g = glyph(for: ch, size: size, bold: bold)
            total += g.advance
            lastGap = g.advance - g.width
        }
        return max(0, total - max(0, lastGap))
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
                // Shot 1 (0..11.6s): Gentle center push-in framing full compact Macintosh Manuscript & outer living sky/waves
                ( 1.6,  78.0, 43.0, 1.18,  6.4, -3.2, -0.4),
                ( 4.8,  80.0, 43.0, 1.18,  6.2,  0.0,  0.0),
                ( 8.6,  81.5, 43.0, 1.18,  6.0, +2.6, +0.3),
                (10.2,  80.0, 43.0, 1.15,  5.5, +1.2, +0.2),
                // Shot 2 (11.6..38.0s): Manuscript dissolves -> Pure 2.5D Macro Scenic Glide across living world
                (14.5,  52.0, 54.0, 2.02, 11.4, -8.5, -1.1),
                (24.5,  84.0, 46.0, 2.12, 11.0, +0.6,  0.0),
                (35.2, 112.0, 40.0, 1.92,  9.8, +8.5, +1.1),
                // Shot 3 (38.0..56.0s): Scale out smoothly to Orthographic Full-Screen Panorama + Live Sky Clock
                (40.5,  80.0, 45.0, 1.00,  0.0,  0.0,  0.0),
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
        // Fade out top sky clock cleanly below Shot 1's zoom (z >= 1.14) so there is zero ghost clock or bounce-back
        let clkAlpha = 1.0 - smooth((z - 1.02) / 0.12)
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
        // Ramp 1 (16.5..21.5s): Diagonal Down-Right fam0 -> fam1 (proj in 0.00..1.41)
        if cycle < 16.5 {
            return ColorRampState(specA: fam0, specB: fam0, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 21.5 {
            let p = (cycle - 16.5) / 5.0
            return ColorRampState(specA: fam0, specB: fam1, dirX: 0.76, dirY: 0.65, waveCenter: -0.26 + p * 1.96, active: true)
        } else if cycle < 28.5 {
            return ColorRampState(specA: fam1, specB: fam1, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 33.5 {
            // Ramp 2 (28.5..33.5s): Right-to-Left fam1 -> fam2 (proj in -0.96..+0.28)
            let p = (cycle - 28.5) / 5.0
            return ColorRampState(specA: fam1, specB: fam2, dirX: -0.96, dirY: 0.28, waveCenter: -1.24 + p * 2.04, active: true)
        } else if cycle < 43.5 {
            return ColorRampState(specA: fam2, specB: fam2, dirX: 1, dirY: 0, waveCenter: -2, active: false)
        } else if cycle < 48.5 {
            // Ramp 3 (43.5..48.5s): Top-to-Bottom fam2 -> fam0 (proj in 0.00..1.13)
            let p = (cycle - 43.5) / 5.0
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

    private func fitTextWithEllipsis(_ rawLine: String, size: Int, bold: Bool, maxWidth: Int) -> String {
        if rasterizer.measureWidth(rawLine, size: size, bold: bold) <= maxWidth {
            return rawLine
        }
        var fitted = ""
        var accW = 0
        let ellW = rasterizer.glyph(for: "…", size: size, bold: bold).width
        let chars = Array(rawLine)
        for (idx, ch) in chars.enumerated() {
            let g = rasterizer.glyph(for: ch, size: size, bold: bold)
            let isLast = (idx == chars.count - 1)
            let projectedEnd = accW + g.width + (isLast ? 0 : (g.advance - g.width) + ellW)
            if projectedEnd > maxWidth && !fitted.isEmpty {
                fitted.append("…")
                return fitted
            }
            fitted.append(ch)
            accW += g.advance
        }
        return fitted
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
        let heroSource: String
        if !title.isEmpty {
            heroSource = title
        } else {
            let clauseEnders: Set<Character> = ["，", "。", "、", "；", ",", ";"]
            if let cutIdx = poem.firstIndex(where: { clauseEnders.contains($0) }),
               poem.distance(from: poem.startIndex, to: cutIdx) >= 3 {
                heroSource = String(poem[..<cutIdx])
            } else {
                heroSource = poem
            }
        }

        if !animated {
            // Calm single-line crisp large title strip at bottom when animation is disabled
            let staticSize = 14
            let maxW = 140
            let fitted = fitTextWithEllipsis(heroSource, size: staticSize, bold: false, maxWidth: maxW)
            let w = min(maxW, rasterizer.measureWidth(fitted, size: staticSize, bold: false))
            let sx = max(8, (VirtualPixelCanvas.cols - w) / 2)
            let pillL = max(4, sx - 5)
            let pillR = min(VirtualPixelCanvas.cols - 5, sx + w + 4)
            let veilBg = cv.boardBg.mixed(with: PixelRGB(10, 14, 22), t: 0.72)
            for r in 69...86 {
                for c in pillL...pillR {
                    cv.set(r, c, cv.colorAt(r, c).mixed(with: veilBg, t: 0.78), min(cv.litAt(r, c), 0.14))
                }
            }
            _ = drawPixelString(fitted, visibleCount: fitted.count, xStart: sx, yTop: 71, size: staticSize, bold: false, color: cv.fg, clipMinC: pillL, clipMaxC: pillR, in: &cv, ditherLimit: 2.0)
            return
        }

        let cycle = posMod(elapsed, Self.cycleDuration)
        guard cycle < 11.6 else { return }

        // Bayer ordered-dither dissolve in (0.0..1.0s) and dissolve out (9.8..11.6s)
        let ditherLimit: Double
        if cycle < 1.0 {
            ditherLimit = cycle / 1.0
        } else if cycle > 9.8 {
            ditherLimit = max(0.0, (11.6 - cycle) / 1.8)
        } else {
            ditherLimit = 2.0
        }
        guard ditherLimit > 0.02 else { return }

        let wL = 12, wR = 147, wT = 22, wB = 64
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

        // 3. Single Large Centered Headline Typewriter (14-20px crisp strokes matching Apple "Hello." pacing)
        let availLineW = innerR - innerL - 2
        var titleSize = 14
        for candidate in [20, 18, 16, 14] {
            if rasterizer.measureWidth(heroSource, size: candidate, bold: false) <= availLineW {
                titleSize = candidate
                break
            }
        }
        let heroTitle = fitTextWithEllipsis(heroSource, size: titleSize, bold: false, maxWidth: availLineW)

        let titleChars = Array(heroTitle)
        let titleCount = typedCount(for: titleChars, localTime: cycle - 1.0, duration: 3.4)
        let titleFullW = min(availLineW, rasterizer.measureWidth(heroTitle, size: titleSize, bold: false))
        let titleStartCol = innerL + max(0, (availLineW - titleFullW) / 2)
        let titleEndCol = min(innerR, titleStartCol + titleFullW)
        let titleTopRow = titleBarBot + 1 + max(2, ((wB - titleBarBot - 1) - titleSize) / 2)

        // Inverse drag-selection window on Title during 6.4s .. 9.8s
        var highlightMaxCol: Int? = nil
        if cycle >= 6.4 {
            let selProg = easeInOutSine(min(1.0, (cycle - 6.4) / 1.8))
            highlightMaxCol = titleStartCol + Int((Double(max(1, titleEndCol - titleStartCol)) * selProg).rounded())
            // Pad 1 pixel row above, below, and 1px left margin of title for a flush Macintosh selection bar
            if let hMax = highlightMaxCol, hMax > titleStartCol {
                for padR in [titleTopRow - 1, titleTopRow + titleSize] {
                    for cc in (titleStartCol - 1)...min(innerR, hMax) where Self.bayer4x4[padR & 3][cc & 3] < ditherLimit {
                        cv.set(padR, cc, cv.acc, 0.94)
                    }
                }
                let leftPadC = titleStartCol - 1
                for rr in titleTopRow..<(titleTopRow + titleSize) where Self.bayer4x4[rr & 3][leftPadC & 3] < ditherLimit {
                    cv.set(rr, leftPadC, cv.acc, 0.94)
                }
            }
        }

        let darkTextOnAccent = cv.acc.luminance > 0.48 ? PixelRGB(10, 14, 20) : PixelRGB(250, 252, 255)
        let tRes = drawPixelString(
            heroTitle,
            visibleCount: titleCount,
            xStart: titleStartCol,
            yTop: titleTopRow,
            size: titleSize,
            bold: false,
            color: cv.fg,
            clipMinC: innerL - 1,
            clipMaxC: innerR,
            highlightMaxC: highlightMaxCol,
            highlightBg: cv.acc,
            highlightFg: darkTextOnAccent,
            in: &cv,
            ditherLimit: ditherLimit
        )

        // 4. Blinking Active Pixel Caret during typing + pause (1.0s .. 5.5s)
        if cycle >= 1.0 && cycle < 5.5 {
            let caretC = min(innerR, tRes.endCol + 1)
            let activelyTyping = (cycle < 4.4)
            drawCaret(
                col: caretC,
                yTop: titleTopRow,
                height: titleSize,
                color: cv.acc,
                elapsed: activelyTyping ? 0.1 : elapsed,
                ditherLimit: ditherLimit,
                in: &cv
            )
        }

        // 5. Classic Macintosh Arrow -> I-Beam Cursor Glide & Drag Selection (5.4s .. 9.8s)
        if cycle >= 5.4 && cycle <= 9.8 {
            let midRow = titleTopRow + titleSize / 2
            if cycle < 6.4 {
                // Arrow glides from lower-right corner up to Title start
                let p = easeInOutSine((cycle - 5.4) / 1.0)
                let cr = Int(lerp(Double(wB - 4), Double(midRow), p).rounded())
                let cc = Int(lerp(Double(innerR - 4), Double(titleStartCol), p).rounded())
                drawCursorSprite(Self.macArrowSprite, tipRow: cr, tipCol: cc, accent: cv.acc, isIBeam: false, in: &cv)
            } else if cycle < 8.2 {
                // I-Beam drags across Title
                let p = easeInOutSine(min(1.0, (cycle - 6.4) / 1.8))
                let cc = titleStartCol + Int((Double(max(1, titleEndCol - titleStartCol)) * p).rounded())
                drawCursorSprite(Self.macIBeamSprite, tipRow: midRow, tipCol: cc, accent: cv.acc, isIBeam: true, in: &cv)
            } else {
                // Arrow rests gently to the right of the highlighted Title
                let p = easeInOutSine(min(1.0, (cycle - 8.2) / 0.8))
                let cr = Int(lerp(Double(midRow), Double(min(wB - 17, midRow + 3)), p).rounded())
                let cc = Int(lerp(Double(titleEndCol + 2), Double(min(innerR - 9, titleEndCol + 6)), p).rounded())
                drawCursorSprite(Self.macArrowSprite, tipRow: cr, tipCol: cc, accent: cv.acc, isIBeam: false, in: &cv)
            }
        }
    }
}
