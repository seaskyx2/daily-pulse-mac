import Cocoa
import ScreenSaver

@objc(DailyPulseSaverView)
public final class DailyPulseSaverView: ScreenSaverView {
    private var payload: SaverPayload = SaverPayload(theme: nil, wallpaper: nil, prefs: SaverPrefs(), signature: "")
    private var elapsed: Double = 0
    private var lastReload: TimeInterval = 0

    private var cachedBoardImage: CGImage?
    private var cachedBoardKey: String = ""
    private var shimmerCoords: [(r: Int, c: Int)] = []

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
            rebuildShimmerIndex()
        }
    }

    private func isValidBoard(_ board: MosaicBoardData) -> Bool {
        board.cols >= 1 && board.cols <= 256 && board.rows >= 1 && board.rows <= 256
    }

    private func rebuildShimmerIndex() {
        shimmerCoords.removeAll()
        guard let board = payload.theme?.mosaic_board, isValidBoard(board) else { return }
        let maxRows = min(board.rows, board.lit_rows.count)
        for r in 0..<maxRows {
            let rowChars = Array(board.lit_rows[r])
            let maxCols = min(board.cols, rowChars.count)
            for c in 0..<maxCols {
                if let lv = Int(String(rowChars[c])), lv >= 8 {
                    shimmerCoords.append((r, c))
                    if shimmerCoords.count >= 3600 { return }
                }
            }
        }
    }

    public override func animateOneFrame() {
        elapsed += animationTimeInterval
        reloadCacheIfNeeded(force: false)
        needsDisplay = true
    }

    private func boardMetrics(cols: Int, rows: Int) -> (boardRect: CGRect, pitch: CGFloat, gap: CGFloat, tile: CGFloat, radius: CGFloat) {
        let safeCols = max(1, min(256, cols))
        let safeRows = max(1, min(256, rows))
        let pitch = max(0.5, min(bounds.width / CGFloat(safeCols), bounds.height / CGFloat(safeRows)))
        let totalW = pitch * CGFloat(safeCols)
        let totalH = pitch * CGFloat(safeRows)
        let bx = (bounds.width - totalW) * 0.5
        let by = (bounds.height - totalH) * 0.5
        let gap = max(0.5, pitch * (16.0 / 96.0))
        let tile = max(1.0, pitch - gap)
        let radius = max(0.5, tile * 0.24)
        return (CGRect(x: bx, y: by, width: totalW, height: totalH), pitch, gap, tile, radius)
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

    private func ensureBoardImage(board: MosaicBoardData) -> CGImage? {
        guard isValidBoard(board), bounds.width > 0, bounds.height > 0 else { return nil }

        let scale = max(1.0, min(4.0, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0))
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
            let sk = "\(colorIdx)_\(isLit ? 1 : 0)"
            if let cached = tileSprites[sk] { return cached }
            let base = (colorIdx >= 0 && colorIdx < paletteColors.count) ? paletteColors[colorIdx] : bgColor
            let topC = mixColor(base, with: .white, fraction: isLit ? 0.13 : 0.05)
            let botC = mixColor(base, with: .black, fraction: isLit ? 0.14 : 0.08)

            let tw = max(2, Int((tile * scale).rounded()))
            let th = max(2, Int((tile * scale).rounded()))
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

            let rect = CGRect(x: 0, y: 0, width: tile, height: tile)
            let clipPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            tctx.saveGState()
            tctx.addPath(clipPath)
            tctx.clip()

            if let grad = CGGradient(colorsSpace: colorSpace, colors: [botC.cgColor, topC.cgColor] as CFArray, locations: [0, 1]) {
                tctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: tile), options: [])
            }
            tctx.restoreGState()

            let inset = max(0.5, tile * 0.025)
            let rimRect = rect.insetBy(dx: inset, dy: inset)
            let rimPath = CGPath(roundedRect: rimRect, cornerWidth: max(0.5, radius - inset), cornerHeight: max(0.5, radius - inset), transform: nil)
            tctx.addPath(rimPath)
            tctx.setStrokeColor(NSColor.white.withAlphaComponent(isLit ? 0.18 : 0.06).cgColor)
            tctx.setLineWidth(max(0.5, tile * 0.025))
            tctx.strokePath()

            let img = tctx.makeImage()
            if let img = img {
                tileSprites[sk] = img
            }
            return img
        }

        let maxRows = min(board.rows, board.cells.count)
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
                    ctx.draw(spr, in: CGRect(x: x0, y: y0, width: tile, height: tile))
                }
            }
        }

        let built = ctx.makeImage()
        cachedBoardImage = built
        cachedBoardKey = key
        return built
    }

    private func drawMosaicClock(in ctx: CGContext, board: MosaicBoardData?, fg: NSColor, accent: NSColor, pulse: CGFloat) {
        let validBoard = board.flatMap { isValidBoard($0) ? $0 : nil }
        let cols = validBoard?.cols ?? 80
        let rows = validBoard?.rows ?? 45
        let metrics = boardMetrics(cols: cols, rows: rows)
        let mRect = metrics.boardRect
        let pitch = metrics.pitch
        let gap = metrics.gap
        let tile = metrics.tile
        let radius = metrics.radius

        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        var hour = comps.hour ?? 0
        if !payload.prefs.use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let timeStr = String(format: "%02d:%02d", hour, comps.minute ?? 0)
        let chars = Array(timeStr)

        let widths = chars.map { digits[$0]?.first?.count ?? 4 }
        let totalCols = widths.reduce(0, +) + max(0, chars.count - 1) * 2
        var cx = (cols - totalCols) / 2
        let startRow = 3

        for ch in chars {
            guard let mat = digits[ch] else { continue }
            let isColon = (ch == ":")
            let alpha: CGFloat = isColon ? (0.35 + 0.65 * pulse) : 0.96
            let col = (isColon ? accent : fg).withAlphaComponent(alpha)
            ctx.setFillColor(col.cgColor)

            for (r, rstr) in mat.enumerated() {
                for (c, bit) in rstr.enumerated() where bit == "1" {
                    let gx = cx + c
                    let gy = startRow + r
                    let x0 = mRect.minX + CGFloat(gx) * pitch + gap * 0.5
                    let y0 = mRect.maxY - CGFloat(gy + 1) * pitch + gap * 0.5
                    let p = CGPath(roundedRect: CGRect(x: x0, y: y0, width: tile, height: tile), cornerWidth: radius, cornerHeight: radius, transform: nil)
                    ctx.addPath(p)
                    ctx.fillPath()
                }
            }
            cx += (mat.first?.count ?? 4) + 2
        }
    }

    private func drawBottomPill(in ctx: CGContext, boardBg: NSColor, fg: NSColor, accent: NSColor) {
        guard let theme = payload.theme else { return }
        if bounds.height < 140 { return } // Too small for readable text in tiny Settings thumbnail

        let validBoard = theme.mosaic_board.flatMap { isValidBoard($0) ? $0 : nil }
        let cols = validBoard?.cols ?? 80
        let rows = validBoard?.rows ?? 45
        let metrics = boardMetrics(cols: cols, rows: rows)
        let mRect = metrics.boardRect
        let pitch = metrics.pitch

        let kicker = theme.kicker ?? "\(theme.date.replacingOccurrences(of: "-", with: "."))  ·  \(theme.topic_title_en.uppercased())"
        let sub = theme.summary_zh

        let kSize = max(6.5, pitch * 0.39)
        let sSize = max(8.0, pitch * 0.54)
        let kFont = NSFont.systemFont(ofSize: kSize, weight: .semibold)
        let sFont = NSFont.systemFont(ofSize: sSize, weight: .regular)

        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineBreakMode = .byTruncatingTail

        let kernK = max(0.6, min(2.2, pitch * 0.08))
        let kAttr = NSAttributedString(
            string: kicker,
            attributes: [.font: kFont, .foregroundColor: accent.withAlphaComponent(0.95), .kern: kernK, .paragraphStyle: pStyle]
        )
        let sAttr = NSAttributedString(
            string: sub,
            attributes: [.font: sFont, .foregroundColor: fg.withAlphaComponent(0.90), .kern: 0.4, .paragraphStyle: pStyle]
        )

        let maxW = mRect.width * 0.86
        let textW = min(maxW - pitch * 1.6, max(kAttr.size().width, sAttr.size().width))
        let pillW = min(maxW, max(120.0, textW + pitch * 2.2))
        let minPillH = kSize * 1.35 + sSize * 1.45 + 10.0
        let pillH = max(minPillH, pitch * 2.75)
        let pillX = mRect.midX - pillW * 0.5
        let pillY = mRect.minY + pitch * 0.65

        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setFillColor(boardBg.withAlphaComponent(0.88).cgColor)
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
        ctx.setLineWidth(1.0)
        ctx.strokePath()
        ctx.restoreGState()

        let kLineH = kSize * 1.35
        let sLineH = sSize * 1.45
        let kY = pillY + pillH * 0.52
        let sY = pillY + max(4.0, (pillH * 0.52 - sLineH) * 0.55)
        kAttr.draw(in: CGRect(x: pillX + 12, y: kY, width: max(20, pillW - 24), height: kLineH))
        sAttr.draw(in: CGRect(x: pillX + 12, y: sY, width: max(20, pillW - 24), height: sLineH))
    }

    private func drawNativeTotemFallback(in ctx: CGContext, rows: [String], fg: NSColor, accent: NSColor, pulse: CGFloat) {
        let nrows = rows.count
        let ncols = rows.map { $0.count }.max() ?? 11
        let pitch = floor(min(bounds.width, bounds.height) * 0.026)
        let gap = max(2.0, floor(pitch * 0.18))
        let tile = max(4.0, pitch - gap)
        let radius = tile * 0.24

        let totalW = CGFloat(ncols) * pitch - gap
        let totalH = CGFloat(nrows) * pitch - gap
        let sx = (bounds.width - totalW) / 2.0
        let sy = (bounds.height - totalH) / 2.0 - bounds.height * 0.03 + totalH - tile

        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                let x = sx + CGFloat(c) * pitch
                let y = sy - CGFloat(r) * pitch
                let rect = CGRect(x: x, y: y, width: tile, height: tile)
                let col = (ch == "@" || ch == "*") ? accent.withAlphaComponent(ch == "@" ? (0.75 + 0.25 * pulse) : 0.90) : fg
                ctx.setFillColor(col.cgColor)
                let p = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                ctx.addPath(p)
                ctx.fillPath()
            }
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
            ctx.draw(boardImg, in: bounds)

            if payload.prefs.enableShimmer && !shimmerCoords.isEmpty {
                let metrics = boardMetrics(cols: board.cols, rows: board.rows)
                let mRect = metrics.boardRect
                let pitch = metrics.pitch
                let gap = metrics.gap
                let tile = metrics.tile
                let radius = metrics.radius

                for coord in shimmerCoords {
                    let wave = 0.5 + 0.5 * sin(elapsed * 2.1 + Double(coord.c) * 0.35 + Double(coord.r) * 0.25)
                    if wave < 0.45 { continue }
                    let alpha = CGFloat((wave - 0.45) * 0.24)
                    let x0 = mRect.minX + CGFloat(coord.c) * pitch + gap * 0.5
                    let y0 = mRect.maxY - CGFloat(coord.r + 1) * pitch + gap * 0.5
                    ctx.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
                    let p = CGPath(roundedRect: CGRect(x: x0, y: y0, width: tile, height: tile), cornerWidth: radius, cornerHeight: radius, transform: nil)
                    ctx.addPath(p)
                    ctx.fillPath()
                }
            }
        } else if theme?.render_mode == "totem_11x11", let rows = theme?.totem_rows, !rows.isEmpty {
            drawNativeTotemFallback(in: ctx, rows: rows, fg: fg, accent: accent, pulse: pulse)
        } else if let img = payload.wallpaper {
            drawAspectFillImage(img, in: bounds)
        } else if let rows = theme?.totem_rows, !rows.isEmpty {
            drawNativeTotemFallback(in: ctx, rows: rows, fg: fg, accent: accent, pulse: pulse)
        }

        if payload.prefs.showClock {
            drawMosaicClock(in: ctx, board: theme?.mosaic_board, fg: fg, accent: accent, pulse: pulse)
        }

        if payload.prefs.showCaption {
            drawBottomPill(in: ctx, boardBg: bg, fg: fg, accent: accent)
        }
    }
}
