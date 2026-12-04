import Cocoa
import ScreenSaver

@objc(DailyPulseSaverView)
public final class DailyPulseSaverView: ScreenSaverView {
    private struct BoardMetrics {
        let boardRect: CGRect
        let pitch: CGFloat
        let gap: CGFloat
        let tile: CGFloat
        let radius: CGFloat
    }

    private struct GridCoord {
        let r: Int
        let c: Int
    }

    private var payload: SaverPayload = SaverPayload(theme: nil, wallpaper: nil, prefs: SaverPrefs(), signature: "")
    private var elapsed: Double = 0
    private var lastReload: TimeInterval = 0

    // Crisp Retina offscreen board cache (never distorted with per-tile jelly wobble)
    private var cachedBoardImage: CGImage?
    private var cachedBoardKey: String = ""
    private var darkSkyCoords: [GridCoord] = []

    private var lastDisplayedMinute: Int = -1
    private var minuteChangeElapsed: Double = -10.0

    private let digits: [Character: [String]] = [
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
        reloadCacheIfNeeded(force: true)
    }

    public override func stopAnimation() {
        super.stopAnimation()
        cachedBoardImage = nil
        cachedBoardKey = ""
    }

    private func reloadCacheIfNeeded(force: Bool) {
        let now = Date().timeIntervalSince1970
        if !force && (now - lastReload) < 60 { return }
        lastReload = now
        let next = DailyPulseStore.loadActiveForSaver()
        if next.signature != payload.signature || force {
            payload = next
            cachedBoardKey = ""
            cachedBoardImage = nil
            rebuildSkyAnchors()
        }
    }

    private func isValidBoard(_ board: MosaicBoardData) -> Bool {
        board.cols >= 1 && board.cols <= 256 && board.rows >= 1 && board.rows <= 256
    }

    private func isValidTotemRows(_ rows: [String]) -> Bool {
        !rows.isEmpty && rows.count <= 64 && rows.allSatisfy { $0.count <= 64 }
    }

    private func rebuildSkyAnchors() {
        darkSkyCoords.removeAll(keepingCapacity: true)
        guard let board = payload.theme?.mosaic_board, isValidBoard(board) else { return }
        let upperCutoff = max(1, (board.rows * 56) / 100)
        let maxRows = min(upperCutoff, board.lit_rows.count)
        for r in 0..<maxRows {
            let rowChars = Array(board.lit_rows[r])
            let maxCols = min(board.cols, rowChars.count)
            for c in 0..<maxCols {
                let lv = Int(String(rowChars[c])) ?? 0
                let inClockBand = (r >= 2 && r <= 10 && c >= board.cols / 2 - 14 && c <= board.cols / 2 + 14)
                if lv <= 1 && !inClockBand && ((r * 73 + c * 137) % 19 == 0) {
                    darkSkyCoords.append(GridCoord(r: r, c: c))
                    if darkSkyCoords.count >= 96 { return }
                }
            }
        }
    }

    public override func animateOneFrame() {
        elapsed += animationTimeInterval
        reloadCacheIfNeeded(force: false)
        needsDisplay = true
    }

    private func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        Swift.max(minVal, Swift.min(maxVal, value))
    }

    private func easeOutCubic(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        let inv = 1.0 - t
        return 1.0 - inv * inv * inv
    }

    private func easeInOutSine(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return -(cos(.pi * t) - 1.0) * 0.5
    }

    private func mixColor(_ c1: NSColor, with c2: NSColor, fraction t: CGFloat) -> NSColor {
        let a = c1.usingColorSpace(.sRGB) ?? c1
        let b = c2.usingColorSpace(.sRGB) ?? c2
        let k = max(0, min(1, t))
        return NSColor(
            srgbRed: a.redComponent * (1 - k) + b.redComponent * k,
            green: a.greenComponent * (1 - k) + b.greenComponent * k,
            blue: a.blueComponent * (1 - k) + b.blueComponent * k,
            alpha: 1.0
        )
    }

    private func boardMetrics(cols: Int, rows: Int) -> BoardMetrics {
        let safeCols = max(1, min(256, cols))
        let safeRows = max(1, min(256, rows))
        let pitch = max(0.5, min(bounds.width / CGFloat(safeCols), bounds.height / CGFloat(safeRows)))
        let totalW = pitch * CGFloat(safeCols)
        let totalH = pitch * CGFloat(safeRows)
        let bx = (bounds.width - totalW) * 0.5
        let by = (bounds.height - totalH) * 0.5
        let gap = max(0.5, pitch * (16.0 / 96.0))
        let tile = max(1.0, pitch - gap)
        let radius = max(0.5, tile * 0.25)
        return BoardMetrics(
            boardRect: CGRect(x: bx, y: by, width: totalW, height: totalH),
            pitch: pitch,
            gap: gap,
            tile: tile,
            radius: radius
        )
    }

    private func tileRect(metrics: BoardMetrics, r: Int, c: Int) -> CGRect {
        let x0 = metrics.boardRect.minX + CGFloat(c) * metrics.pitch + metrics.gap * 0.5
        let y0 = metrics.boardRect.maxY - CGFloat(r + 1) * metrics.pitch + metrics.gap * 0.5
        return CGRect(x: x0, y: y0, width: metrics.tile, height: metrics.tile)
    }

    private func drawCrispTile(in ctx: CGContext, metrics: BoardMetrics, cols: Int, rows: Int, r: Int, c: Int, color: NSColor, glowAlpha: CGFloat = 0.0) {
        guard r >= 0, r < rows, c >= 0, c < cols else { return }
        let rect = tileRect(metrics: metrics, r: r, c: c)
        if glowAlpha > 0.01 {
            let haloRect = rect.insetBy(dx: -max(0.6, metrics.gap * 0.65), dy: -max(0.6, metrics.gap * 0.65))
            let haloPath = CGPath(roundedRect: haloRect, cornerWidth: metrics.radius + metrics.gap * 0.35, cornerHeight: metrics.radius + metrics.gap * 0.35, transform: nil)
            ctx.setFillColor(color.withAlphaComponent(clamp(glowAlpha, min: 0.0, max: 0.55)).cgColor)
            ctx.addPath(haloPath)
            ctx.fillPath()
        }
        let p = CGPath(roundedRect: rect, cornerWidth: metrics.radius, cornerHeight: metrics.radius, transform: nil)
        ctx.setFillColor(color.cgColor)
        ctx.addPath(p)
        ctx.fillPath()
    }

    private func ensureBoardImage(board: MosaicBoardData) -> CGImage? {
        guard isValidBoard(board), bounds.width > 0, bounds.height > 0 else { return nil }

        // Cap max offscreen buffer edge at 3840px so multi-display / 5K-6K Macs stay well under XPC memory limits
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let maxDim = max(bounds.width, bounds.height)
        let capScale = maxDim > 0 ? (3840.0 / maxDim) : 2.0
        let scale = max(1.0, min(backing * 1.25, min(3.0, capScale)))
        let wInt = max(1, Int(bounds.width.rounded()))
        let hInt = max(1, Int(bounds.height.rounded()))
        let scaleInt = Int((scale * 100).rounded())
        let key = "\(payload.signature)|\(wInt)x\(hInt)@\(scaleInt)"
        if key == cachedBoardKey, let img = cachedBoardImage {
            return img
        }

        let pxW = max(1, Int((bounds.width * scale).rounded()))
        let pxH = max(1, Int((bounds.height * scale).rounded()))

        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.scaleBy(x: scale, y: scale)
        let bgColor = NSColor.fromHex(board.board_bg, fallback: .black)
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(bounds)

        let metrics = boardMetrics(cols: board.cols, rows: board.rows)
        let mRect = metrics.boardRect
        let pitch = metrics.pitch
        let gap = metrics.gap
        let tile = metrics.tile
        let radius = metrics.radius

        let paletteColors = board.palette_hexes.map { NSColor.fromHex($0, fallback: bgColor) }
        var tileSprites: [String: CGImage] = [:]
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        func spriteFor(colorIdx: Int, isLit: Bool) -> CGImage? {
            let safeIdx = (colorIdx >= 0 && colorIdx < paletteColors.count) ? colorIdx : -1
            let sk = "\(safeIdx)_\(isLit ? 1 : 0)"
            if let cached = tileSprites[sk] { return cached }
            let base = safeIdx >= 0 ? paletteColors[safeIdx] : bgColor
            let topC = mixColor(base, with: .white, fraction: isLit ? 0.14 : 0.05)
            let botC = mixColor(base, with: .black, fraction: isLit ? 0.14 : 0.09)

            let padPx = max(1, Int((gap * 0.45 * scale).rounded()))
            let padPt = CGFloat(padPx) / scale
            let tw = max(4, Int((tile * scale).rounded()) + padPx * 2)
            let th = max(4, Int((tile * scale).rounded()) + padPx * 2)
            guard let tctx = CGContext(
                data: nil,
                width: tw,
                height: th,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            tctx.scaleBy(x: scale, y: scale)

            let rect = CGRect(x: padPt, y: padPt, width: tile, height: tile)

            // Macintosh Portable inspired subtle tactile tile drop shadow for floating pixel depth
            if isLit {
                let shadowRect = rect.offsetBy(dx: 0, dy: -max(0.5, gap * 0.25))
                let shadowPath = CGPath(roundedRect: shadowRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                tctx.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
                tctx.addPath(shadowPath)
                tctx.fillPath()
            }

            let clipPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            tctx.saveGState()
            tctx.addPath(clipPath)
            tctx.clip()

            if let grad = CGGradient(colorsSpace: colorSpace, colors: [botC.cgColor, topC.cgColor] as CFArray, locations: [0, 1]) {
                tctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
            }
            tctx.restoreGState()

            let inset = max(0.45, tile * 0.025)
            let rimRect = rect.insetBy(dx: inset, dy: inset)
            let rimPath = CGPath(roundedRect: rimRect, cornerWidth: max(0.4, radius - inset), cornerHeight: max(0.4, radius - inset), transform: nil)
            tctx.addPath(rimPath)
            tctx.setStrokeColor(NSColor.white.withAlphaComponent(isLit ? 0.20 : 0.06).cgColor)
            tctx.setLineWidth(max(0.5, tile * 0.028))
            tctx.strokePath()

            let img = tctx.makeImage()
            if let img = img {
                tileSprites[sk] = img
            }
            return img
        }

        let maxRows = min(board.rows, board.cells.count)
        let padFactor = max(1, Int((gap * 0.45 * scale).rounded()))
        let padPt = CGFloat(padFactor) / scale

        for r in 0..<maxRows {
            let rowCells = board.cells[r]
            let litRowChars = r < board.lit_rows.count ? Array(board.lit_rows[r]) : []
            let y0 = mRect.maxY - CGFloat(r + 1) * pitch + gap * 0.5
            let maxCols = min(board.cols, rowCells.count)
            for c in 0..<maxCols {
                let lv = (c < litRowChars.count) ? (Int(String(litRowChars[c])) ?? 0) : 0
                let isLit = lv >= 3
                if let spr = spriteFor(colorIdx: rowCells[c], isLit: isLit) {
                    let x0 = mRect.minX + CGFloat(c) * pitch + gap * 0.5
                    ctx.draw(spr, in: CGRect(x: x0 - padPt, y: y0 - padPt, width: tile + padPt * 2, height: tile + padPt * 2))
                }
            }
        }

        let built = ctx.makeImage()
        cachedBoardImage = built
        cachedBoardKey = key
        return built
    }

    /// Subtle, grid-snapped focal detail inside the active camera coordinate frame (no whole-screen shimmer).
    private func drawSubtleGridDetail(in ctx: CGContext, board: MosaicBoardData, fg: NSColor, accent: NSColor, localT: Double) {
        let metrics = boardMetrics(cols: board.cols, rows: board.rows)
        let cols = board.cols
        let rows = board.rows
        let scene = payload.theme?.scene_id ?? ""

        // Restrained sky stars twinkling cleanly one cell at a time
        if !darkSkyCoords.isEmpty && (scene == "orbital_horizon" || scene == "golden_astrolabe" || scene == "aurora_magnetosphere" || scene == "tidal_cycle" || scene == "monolith_vigil") {
            for coord in darkSkyCoords {
                let w = 0.5 + 0.5 * sin(elapsed * 1.1 + Double(coord.c) * 1.3 + Double(coord.r) * 2.1)
                if w > 0.84 {
                    let norm = CGFloat((w - 0.84) / 0.16)
                    let col = ((coord.r + coord.c) % 4 == 0) ? accent : fg
                    drawCrispTile(in: ctx, metrics: metrics, cols: cols, rows: rows, r: coord.r, c: coord.c, color: col.withAlphaComponent(norm * 0.72), glowAlpha: norm * 0.20)
                }
            }
        }

        switch scene {
        case "neural_lattice":
            // Two quiet, stepped synaptic impulses gliding cleanly along grid tracks
            let stepT = floor(elapsed * 10.0) / 10.0
            for i in 0..<2 {
                let row = i == 0 ? 18 : 29
                let pos = Int(fmod(stepT * (11.0 + Double(i) * 3.0) + Double(i * 37), Double(cols + 10))) - 5
                let c = i == 0 ? pos : (cols - 1 - pos)
                for k in 0..<3 {
                    let col = k == 0 ? NSColor.white : accent
                    let alpha = CGFloat(0.88 - Double(k) * 0.28)
                    drawCrispTile(in: ctx, metrics: metrics, cols: cols, rows: rows, r: row, c: c - (i == 0 ? k : -k), color: col.withAlphaComponent(alpha), glowAlpha: k == 0 ? 0.25 : 0.08)
                }
            }

        case "orbital_horizon":
            // Occasional crisp 3-tile shooting star every 6.5s
            let phase = fmod(localT, 6.5)
            if phase > 1.8 && phase < 2.9 {
                let p = (phase - 1.8) / 1.1
                let mc = Int((Double(cols) * 0.76 - p * 26.0).rounded())
                let mr = Int((4.0 + p * 12.0).rounded())
                for k in 0..<3 {
                    let col = k == 0 ? NSColor.white : mixColor(fg, with: accent, fraction: 0.4)
                    drawCrispTile(in: ctx, metrics: metrics, cols: cols, rows: rows, r: mr - k, c: mc + k, color: col.withAlphaComponent(0.90 - CGFloat(k) * 0.28), glowAlpha: k == 0 ? 0.24 : 0.0)
                }
            }

        default:
            break
        }
    }

    private func drawBoardTransformed(in ctx: CGContext, boardImg: CGImage, scale: CGFloat, tx: CGFloat, ty: CGFloat, alpha: CGFloat, overlay: (() -> Void)? = nil) {
        ctx.saveGState()
        ctx.setAlpha(clamp(alpha, min: 0.0, max: 1.0))
        ctx.interpolationQuality = .high
        ctx.translateBy(x: bounds.midX + tx, y: bounds.midY + ty)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.midX, y: -bounds.midY)
        ctx.draw(boardImg, in: bounds)
        overlay?()
        ctx.restoreGState()
    }

    private func drawSteppedTotemScene(in ctx: CGContext, rows: [String], bg: NSColor, fg: NSColor, accent: NSColor, localT: Double, envelopeAlpha: CGFloat, animated: Bool = true) {
        guard isValidTotemRows(rows) else { return }
        ctx.saveGState()
        ctx.setAlpha(clamp(envelopeAlpha, min: 0.0, max: 1.0))

        // Subtle Macintosh-inspired micro-dot architectural grid on dark canvas
        let dotStep: CGFloat = max(20.0, bounds.height * 0.026)
        ctx.setFillColor(fg.withAlphaComponent(0.08).cgColor)
        var y = dotStep * 0.5
        while y < bounds.height {
            var x = dotStep * 0.5
            while x < bounds.width {
                ctx.fillEllipse(in: CGRect(x: x - 1.0, y: y - 1.0, width: 2.0, height: 2.0))
                x += dotStep
            }
            y += dotStep
        }

        // Gentle contemplative camera push-in (0.94 -> 1.04) when animated
        let camScale: CGFloat
        if animated {
            let camP = easeInOutSine(min(1.0, localT / 13.6))
            camScale = CGFloat(0.94 + 0.10 * camP)
        } else {
            camScale = 1.0
        }
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.scaleBy(x: camScale, y: camScale)
        ctx.translateBy(x: -bounds.midX, y: -bounds.midY)

        let nrows = rows.count
        let ncols = rows.map { $0.count }.max() ?? 11
        let pitch = max(1.5, floor(min(bounds.width, bounds.height) * 0.026))
        let gap = max(0.3, min(floor(pitch * 0.18), pitch * 0.25))
        let tile = max(1.0, pitch - gap)
        let radius = max(0.3, tile * 0.25)

        let totalW = CGFloat(ncols) * pitch - gap
        let totalH = CGFloat(nrows) * pitch - gap
        let sx = (bounds.width - totalW) * 0.5
        let sy = (bounds.height - totalH) * 0.5 + bounds.height * 0.02 + totalH - tile

        // Stepped diagonal tile-by-tile reveal over the first 2.1 seconds (like classic pixel assembly)
        let revealProgress = animated ? min(1.0, localT / 2.1) : 1.0
        let maxDiag = Double(nrows + ncols)
        let cutoff = revealProgress * (maxDiag + 1.0)
        let pulse = CGFloat(0.5 + 0.5 * sin(elapsed * .pi))

        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                let diag = Double(r + c)
                if diag > cutoff { continue }

                let x = sx + CGFloat(c) * pitch
                let y0 = sy - CGFloat(r) * pitch
                let rect = CGRect(x: x, y: y0, width: tile, height: tile)

                // Subtle slot shadow for floating tactile pixel feel
                let shadowRect = rect.offsetBy(dx: 0, dy: -max(1.0, gap * 0.35))
                ctx.setFillColor(mixColor(bg, with: .black, fraction: 0.6).withAlphaComponent(0.65).cgColor)
                ctx.addPath(CGPath(roundedRect: shadowRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.fillPath()

                if ch == "@" || ch == "*" {
                    if ch == "@" {
                        let haloRect = rect.insetBy(dx: -gap * 0.75, dy: -gap * 0.75)
                        ctx.setFillColor(accent.withAlphaComponent(0.22 + 0.14 * pulse).cgColor)
                        ctx.addPath(CGPath(roundedRect: haloRect, cornerWidth: radius + gap * 0.4, cornerHeight: radius + gap * 0.4, transform: nil))
                        ctx.fillPath()
                    }
                    ctx.setFillColor(accent.withAlphaComponent(ch == "@" ? (0.85 + 0.15 * pulse) : 0.92).cgColor)
                } else {
                    ctx.setFillColor(fg.withAlphaComponent(0.95).cgColor)
                }
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    private func drawCinematicActs(in ctx: CGContext, board: MosaicBoardData, boardImg: CGImage, bg: NSColor, fg: NSColor, accent: NSColor) {
        let actDuration = 15.0
        let totalCycle = 45.0
        let cycleT = fmod(elapsed, totalCycle)
        let actIndex = Int(cycleT / actDuration) // 0, 1, 2
        let localT = cycleT - Double(actIndex) * actDuration

        // Smooth museum-grade fade-in / fade-out envelope (zero jarring cuts)
        let fadeIn = min(1.0, localT / 1.35)
        let fadeOut = min(1.0, (actDuration - localT) / 1.35)
        let envelopeAlpha = CGFloat(easeInOutSine(min(fadeIn, fadeOut)))

        switch actIndex {
        case 0:
            // Act 0: Macintosh-style "scale in" + stately hero panorama drift
            let scale: CGFloat
            let tx: CGFloat
            if localT < 2.2 {
                let p = easeOutCubic(localT / 2.2)
                scale = CGFloat(1.06 - 0.06 * p)
                tx = 0.0
            } else {
                let p = easeInOutSine((localT - 2.2) / (actDuration - 2.2))
                scale = CGFloat(1.00 + 0.08 * p)
                tx = -bounds.width * 0.025 * CGFloat(p)
            }
            drawBoardTransformed(in: ctx, boardImg: boardImg, scale: scale, tx: tx, ty: 0, alpha: envelopeAlpha) {
                self.drawSubtleGridDetail(in: ctx, board: board, fg: fg, accent: accent, localT: localT)
            }

        case 1:
            // Act 1: Macro zoomed-in smooth scroll across enlarged anodized pixel bricks
            let p = easeInOutSine(localT / actDuration)
            let scale = CGFloat(1.36 + 0.07 * p)
            let tx = bounds.width * CGFloat(0.11 - 0.22 * p)
            let ty = bounds.height * CGFloat(-0.02 + 0.05 * p)
            drawBoardTransformed(in: ctx, boardImg: boardImg, scale: scale, tx: tx, ty: ty, alpha: envelopeAlpha) {
                self.drawSubtleGridDetail(in: ctx, board: board, fg: fg, accent: accent, localT: localT)
            }

        default:
            // Act 2: Stepped 11x11 Totem Reveal (falling back to reverse macro drift if totem missing)
            if let totemRows = payload.theme?.totem_rows, !totemRows.isEmpty {
                drawSteppedTotemScene(in: ctx, rows: totemRows, bg: bg, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha)
            } else {
                let p = easeInOutSine(localT / actDuration)
                let scale = CGFloat(1.34 + 0.05 * p)
                let tx = bounds.width * CGFloat(-0.10 + 0.20 * p)
                let ty = bounds.height * CGFloat(0.03 - 0.05 * p)
                drawBoardTransformed(in: ctx, boardImg: boardImg, scale: scale, tx: tx, ty: ty, alpha: envelopeAlpha)
            }
        }
    }

    private func drawMosaicClock(in ctx: CGContext, board: MosaicBoardData?, boardBg: NSColor, fg: NSColor, accent: NSColor, pulse: CGFloat) {
        let validBoard = board.flatMap { isValidBoard($0) ? $0 : nil }
        let cols = validBoard?.cols ?? 80
        let rows = validBoard?.rows ?? 45
        let metrics = boardMetrics(cols: cols, rows: rows)

        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let currentMinute = comps.minute ?? 0
        if lastDisplayedMinute != -1 && currentMinute != lastDisplayedMinute {
            minuteChangeElapsed = elapsed
        }
        lastDisplayedMinute = currentMinute

        var hour = comps.hour ?? 0
        if !payload.prefs.use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let timeStr = String(format: "%02d:%02d", hour, currentMinute)
        let chars = Array(timeStr)

        let widths = chars.map { digits[$0]?.first?.count ?? 4 }
        let totalCols = widths.reduce(0, +) + max(0, chars.count - 1) * 2
        var cx = (cols - totalCols) / 2
        let startRow = 3

        let haloColor = mixColor(boardBg, with: .black, fraction: 0.65).withAlphaComponent(0.75)
        let sinceTick = elapsed - minuteChangeElapsed

        for ch in chars {
            guard let mat = digits[ch] else { continue }
            let isColon = (ch == ":")

            for (r, rstr) in mat.enumerated() {
                for (c, bit) in rstr.enumerated() where bit == "1" {
                    let gx = cx + c
                    let gy = startRow + r

                    let baseRect = tileRect(metrics: metrics, r: gy, c: gx)
                    let padRect = baseRect.insetBy(dx: -max(0.6, metrics.gap * 0.62), dy: -max(0.6, metrics.gap * 0.62))
                    let padPath = CGPath(roundedRect: padRect, cornerWidth: metrics.radius + metrics.gap * 0.35, cornerHeight: metrics.radius + metrics.gap * 0.35, transform: nil)
                    ctx.setFillColor(haloColor.cgColor)
                    ctx.addPath(padPath)
                    ctx.fillPath()

                    if isColon {
                        let col = mixColor(accent, with: .white, fraction: 0.15 * pulse).withAlphaComponent(0.38 + 0.62 * pulse)
                        drawCrispTile(in: ctx, metrics: metrics, cols: cols, rows: rows, r: gy, c: gx, color: col, glowAlpha: 0.22 * pulse)
                    } else {
                        var brightAlpha: CGFloat = 0.96
                        if sinceTick >= 0 && sinceTick < 0.45 {
                            let localPhase = sinceTick * 5.0 - Double(gx - (cols - totalCols) / 2) * 0.08
                            if localPhase > 0 && localPhase < 1.0 {
                                brightAlpha = 1.0
                            }
                        }
                        drawCrispTile(in: ctx, metrics: metrics, cols: cols, rows: rows, r: gy, c: gx, color: fg.withAlphaComponent(brightAlpha))
                    }
                }
            }
            cx += (mat.first?.count ?? 4) + 2
        }
    }

    private func poeticSerifFont(size: CGFloat) -> NSFont {
        for name in ["STSongti-SC-Regular", "STSongti-SC-Bold", "PingFangSC-Medium"] {
            if let f = NSFont(name: name, size: size) {
                return f
            }
        }
        return NSFont.systemFont(ofSize: size, weight: .regular)
    }

    private func poeticSansFont(size: CGFloat) -> NSFont {
        for name in ["PingFangSC-Regular", "HiraginoSansGB-W3"] {
            if let f = NSFont(name: name, size: size) {
                return f
            }
        }
        return NSFont.systemFont(ofSize: size, weight: .regular)
    }

    private func drawPoeticCaption(in ctx: CGContext, accent: NSColor, pulse: CGFloat) {
        guard let theme = payload.theme else { return }
        if bounds.height < 260 { return } // Hide text in compact Settings card/preview thumbnails

        let validBoard = theme.mosaic_board.flatMap { isValidBoard($0) ? $0 : nil }
        let cols = validBoard?.cols ?? 80
        let rows = validBoard?.rows ?? 45
        let metrics = boardMetrics(cols: cols, rows: rows)
        let mRect = metrics.boardRect

        let poemSize = clamp(bounds.height * 0.032, min: 22.0, max: 36.0)
        let metaSize = clamp(bounds.height * 0.015, min: 12.5, max: 16.5)
        let poemFont = poeticSerifFont(size: poemSize)
        let metaFont = poeticSansFont(size: metaSize)

        let rawPoem = theme.summary_zh.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTitleZh = theme.topic_title_zh.trimmingCharacters(in: .whitespacesAndNewlines)
        let poemText = rawPoem.isEmpty ? rawTitleZh : rawPoem
        let formattedDate = theme.date.replacingOccurrences(of: "-", with: ".")
        let colophonText = (rawTitleZh.isEmpty || poemText == rawTitleZh)
            ? formattedDate
            : "\(formattedDate)  ·  \(rawTitleZh)"

        let textShadow = NSShadow()
        textShadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
        textShadow.shadowBlurRadius = 10.0
        textShadow.shadowOffset = NSSize(width: 0, height: -2)

        let centeredWrap = NSMutableParagraphStyle()
        centeredWrap.alignment = .center
        centeredWrap.lineBreakMode = .byWordWrapping
        centeredWrap.lineSpacing = poemSize * 0.36

        let centeredLine = NSMutableParagraphStyle()
        centeredLine.alignment = .center
        centeredLine.lineBreakMode = .byTruncatingTail

        let pureWhite = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.98)
        let poemAttr = poemText.isEmpty ? nil : NSAttributedString(
            string: poemText,
            attributes: [
                .font: poemFont,
                .foregroundColor: pureWhite,
                .kern: 2.6,
                .paragraphStyle: centeredWrap,
                .shadow: textShadow,
            ]
        )

        let colophonAttr = NSAttributedString(
            string: colophonText,
            attributes: [
                .font: metaFont,
                .foregroundColor: NSColor.white.withAlphaComponent(0.80),
                .kern: 2.0,
                .paragraphStyle: centeredLine,
                .shadow: textShadow,
            ]
        )

        let maxTextW = min(mRect.width * 0.78, 900.0)
        let maxPoemH = ceil(poemSize * 1.44 * 2.0 + centeredWrap.lineSpacing + 4.0)
        let poemH: CGFloat = poemAttr.map {
            let r = $0.boundingRect(
                with: CGSize(width: maxTextW, height: maxPoemH),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            return min(maxPoemH, ceil(r.height) + 4.0)
        } ?? 0.0

        let metaLineH = ceil(metaSize * 1.42)
        let hairlineH: CGFloat = 1.2
        let gapAfterPoem: CGFloat = poemH > 0 ? clamp(bounds.height * 0.015, min: 10.0, max: 18.0) : 0.0
        let gapAfterHairline: CGFloat = clamp(bounds.height * 0.012, min: 8.0, max: 14.0)

        let bottomMargin = max(28.0, bounds.height * 0.062)
        let colophonY = max(bounds.minY + 20.0, mRect.minY + bottomMargin)
        let hairlineY = colophonY + metaLineH + gapAfterHairline
        let poemY = hairlineY + hairlineH + gapAfterPoem
        let topOfCaptionY = poemY + poemH

        // Strong, smooth bottom vignette scrim guaranteed to span above the full poetic caption block
        let scrimH = min(bounds.height * 0.45, max(max(190.0, mRect.height * 0.35), (topOfCaptionY - bounds.minY) + 48.0))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let scrim = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                NSColor.black.withAlphaComponent(0.82).cgColor,
                NSColor.black.withAlphaComponent(0.44).cgColor,
                NSColor.black.withAlphaComponent(0.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) {
            ctx.saveGState()
            ctx.drawLinearGradient(
                scrim,
                start: CGPoint(x: bounds.midX, y: bounds.minY),
                end: CGPoint(x: bounds.midX, y: bounds.minY + scrimH),
                options: []
            )
            ctx.restoreGState()
        }

        let colophonRect = CGRect(x: mRect.midX - maxTextW * 0.5, y: colophonY, width: maxTextW, height: metaLineH)
        colophonAttr.draw(with: colophonRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)

        // Delicate centered accent hairline
        let hairlineW: CGFloat = clamp(bounds.width * 0.032, min: 36.0, max: 54.0)
        let hairlineRect = CGRect(x: mRect.midX - hairlineW * 0.5, y: hairlineY, width: hairlineW, height: hairlineH)
        let hairlinePath = CGPath(roundedRect: hairlineRect, cornerWidth: hairlineH * 0.5, cornerHeight: hairlineH * 0.5, transform: nil)
        ctx.saveGState()
        ctx.addPath(hairlinePath)
        ctx.setFillColor(accent.withAlphaComponent(0.65 + 0.30 * pulse).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        if let poemAttr = poemAttr, poemH > 0 {
            let poemRect = CGRect(x: mRect.midX - maxTextW * 0.5, y: poemY, width: maxTextW, height: poemH)
            poemAttr.draw(with: poemRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
        }
    }

    private func drawAspectFillImage(_ img: NSImage, in target: CGRect) {
        let imgSize = img.size
        guard imgSize.width > 0, imgSize.height > 0, target.width > 0, target.height > 0 else { return }
        let scale = max(target.width / imgSize.width, target.height / imgSize.height)
        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let drawRect = CGRect(
            x: target.midX - drawW * 0.5,
            y: target.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        img.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    public override func draw(_ rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }

        let theme = payload.theme
        let bg = NSColor.fromHex(theme?.mosaic_board?.board_bg ?? theme?.palette.bg_hex ?? "#07090E", fallback: .black)
        let fg = NSColor.fromHex(theme?.palette.fg_hex ?? "#EEF4FF", fallback: .white)
        let accent = NSColor.fromHex(theme?.palette.accent_hex ?? "#E65F5C", fallback: .systemRed)

        ctx.setFillColor(bg.cgColor)
        ctx.fill(bounds)

        let pulse = CGFloat(0.5 + 0.5 * sin(elapsed * .pi))

        if let board = theme?.mosaic_board, isValidBoard(board), let boardImg = ensureBoardImage(board: board) {
            if payload.prefs.enableShimmer {
                drawCinematicActs(in: ctx, board: board, boardImg: boardImg, bg: bg, fg: fg, accent: accent)
            } else {
                ctx.draw(boardImg, in: bounds)
            }
        } else if theme?.render_mode == "totem_11x11", let rows = theme?.totem_rows, isValidTotemRows(rows) {
            let animateTotem = payload.prefs.enableShimmer
            let localT = animateTotem ? fmod(elapsed, 15.0) : 15.0
            let envAlpha: CGFloat = animateTotem ? CGFloat(easeInOutSine(min(min(1.0, localT / 1.35), min(1.0, (15.0 - localT) / 1.35)))) : 1.0
            drawSteppedTotemScene(in: ctx, rows: rows, bg: bg, fg: fg, accent: accent, localT: localT, envelopeAlpha: envAlpha, animated: animateTotem)
        } else if let img = payload.wallpaper {
            drawAspectFillImage(img, in: bounds)
        } else if let rows = theme?.totem_rows, isValidTotemRows(rows) {
            let animateTotem = payload.prefs.enableShimmer
            let localT = animateTotem ? fmod(elapsed, 15.0) : 15.0
            let envAlpha: CGFloat = animateTotem ? CGFloat(easeInOutSine(min(min(1.0, localT / 1.35), min(1.0, (15.0 - localT) / 1.35)))) : 1.0
            drawSteppedTotemScene(in: ctx, rows: rows, bg: bg, fg: fg, accent: accent, localT: localT, envelopeAlpha: envAlpha, animated: animateTotem)
        }

        if payload.prefs.showClock {
            drawMosaicClock(in: ctx, board: theme?.mosaic_board, boardBg: bg, fg: fg, accent: accent, pulse: pulse)
        }

        if payload.prefs.showCaption {
            drawPoeticCaption(in: ctx, accent: accent, pulse: pulse)
        }
    }
}
