import Cocoa
import ScreenSaver

@objc(DailyPulseSaverView)
public final class DailyPulseSaverView: ScreenSaverView {
    private struct FlapPalette {
        let wallBg: NSColor
        let housingBg: NSColor
        let tileTop: NSColor
        let tileBot: NSColor
        let text: NSColor
        let accentTile: NSColor
        let accentText: NSColor
        let hinge: NSColor
    }

    private var payload: SaverPayload = SaverPayload(theme: nil, wallpaper: nil, prefs: SaverPrefs(), signature: "")
    private var elapsed: Double = 0
    private var lastReload: TimeInterval = 0

    // Cached offscreen board image for Act 3 (Gallery Frame)
    private var cachedBoardImage: CGImage?
    private var cachedBoardKey: String = ""

    // Cached architectural background dot-grid CGPath (1 fillPath per frame instead of 1000+ fillEllipse calls)
    private var cachedDotsPath: CGPath?
    private var cachedDotsSize: CGSize = .zero

    private let flapAlphabet = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:.-/")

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
        cachedDotsPath = nil
        cachedDotsSize = .zero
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
            let desiredInterval = payload.prefs.enableShimmer ? (1.0 / 30.0) : 1.0
            if abs(self.animationTimeInterval - desiredInterval) > 0.01 {
                self.animationTimeInterval = desiredInterval
            }
        }
    }

    public override func animateOneFrame() {
        elapsed += animationTimeInterval
        reloadCacheIfNeeded(force: false)
        needsDisplay = true
    }

    // MARK: - Guards, Sanitization & Math Helpers

    private func isValidBoard(_ board: MosaicBoardData) -> Bool {
        board.cols >= 1 && board.cols <= 256 && board.rows >= 1 && board.rows <= 256
    }

    private func isValidTotemRows(_ rows: [String]) -> Bool {
        !rows.isEmpty && rows.count <= 64 && rows.contains(where: { !$0.isEmpty }) && rows.allSatisfy { $0.count <= 64 }
    }

    private func cleanDisplayText(_ raw: String?, fallback: String = "", maxChars: Int) -> String {
        guard let raw = raw else { return fallback }
        let scalars = raw.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
        let collapsed = scalars.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.isEmpty { return fallback }
        if collapsed.count <= maxChars { return collapsed }
        return String(collapsed.prefix(max(1, maxChars - 1))) + "…"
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

    private func contrastTextColor(for bg: NSColor) -> NSColor {
        let s = bg.usingColorSpace(.sRGB) ?? bg
        let lum = 0.2126 * s.redComponent + 0.7152 * s.greenComponent + 0.0722 * s.blueComponent
        return lum > 0.56 ? NSColor(srgbRed: 0.07, green: 0.08, blue: 0.10, alpha: 1.0) : .white
    }

    /// Deep, faintly hued wall derived from today's palette hue (matches the cloud gallery preview).
    private func galleryWall(from base: NSColor) -> NSColor {
        let c = base.usingColorSpace(.sRGB) ?? base
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let sat = s > 0.04 ? min(s, 0.55) * 0.85 : 0.0
        return NSColor(hue: h, saturation: sat, brightness: 0.095, alpha: 1.0)
    }

    // MARK: - Typography

    private func poeticSerifFont(size: CGFloat, bold: Bool = false) -> NSFont {
        let names = bold
            ? ["STSongti-SC-Bold", "STSongti-SC-Regular", "PingFangSC-Semibold"]
            : ["STSongti-SC-Regular", "STSongti-SC-Light", "PingFangSC-Regular"]
        for name in names {
            if let f = NSFont(name: name, size: size) { return f }
        }
        return NSFont.systemFont(ofSize: size, weight: bold ? .medium : .light)
    }

    private func cleanSansFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    // MARK: - Backdrop (Architectural Minimalist Gallery Wall)

    private func ensureDotsPath() -> CGPath {
        if let path = cachedDotsPath, cachedDotsSize == bounds.size {
            return path
        }
        let dotStep = max(28.0, bounds.height * 0.038)
        let mutable = CGMutablePath()
        var y = dotStep * 0.6
        while y < bounds.height {
            var x = dotStep * 0.6
            while x < bounds.width {
                mutable.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                x += dotStep
            }
            y += dotStep
        }
        cachedDotsPath = mutable
        cachedDotsSize = bounds.size
        return mutable
    }

    private func drawArchitecturalBackdrop(in ctx: CGContext, wallBg: NSColor, fg: NSColor, accent: NSColor) {
        ctx.setFillColor(wallBg.cgColor)
        ctx.fill(bounds)

        // Subtle calm central ambient glow matching today's theme mood
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let grad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                accent.withAlphaComponent(0.065).cgColor,
                wallBg.withAlphaComponent(0.0).cgColor,
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.saveGState()
            ctx.drawRadialGradient(
                grad,
                startCenter: CGPoint(x: bounds.midX, y: bounds.midY),
                startRadius: 0,
                endCenter: CGPoint(x: bounds.midX, y: bounds.midY),
                endRadius: max(bounds.width, bounds.height) * 0.58,
                options: []
            )
            ctx.restoreGState()
        }

        // Single batched fillPath for the cached architectural micro-dot grid
        ctx.setFillColor(fg.withAlphaComponent(0.055).cgColor)
        ctx.addPath(ensureDotsPath())
        ctx.fillPath()
    }

    // MARK: - Act 0: Split-Flap Pulse

    private func makeFlapPalette(wallBg: NSColor, fg: NSColor, accent: NSColor) -> FlapPalette {
        let housing = mixColor(wallBg, with: .white, fraction: 0.035)
        let top = mixColor(wallBg, with: .white, fraction: 0.085)
        let bot = mixColor(wallBg, with: .white, fraction: 0.055)
        let hinge = mixColor(wallBg, with: .black, fraction: 0.65)
        return FlapPalette(
            wallBg: wallBg,
            housingBg: housing,
            tileTop: top,
            tileBot: bot,
            text: mixColor(fg, with: .white, fraction: 0.55),
            accentTile: accent,
            accentText: contrastTextColor(for: accent),
            hinge: hinge
        )
    }

    private func intermediateFlapChar(target: Character, stepsRemaining: Int) -> Character {
        guard stepsRemaining > 0 else { return target }
        if target == " " { return " " }
        if target.isNumber {
            let d = Int(String(target)) ?? 0
            return Character(String((d + 10 - (stepsRemaining % 10)) % 10))
        }
        if let idx = flapAlphabet.firstIndex(of: target) {
            let n = flapAlphabet.count
            return flapAlphabet[(idx - stepsRemaining + n * 10) % n]
        }
        return target
    }

    private func drawFlapCard(
        in ctx: CGContext,
        rect: CGRect,
        char: Character,
        palette: FlapPalette,
        isAccent: Bool,
        flipProgress: CGFloat,
        fontScale: CGFloat = 0.60
    ) {
        let baseTop = isAccent ? palette.accentTile : palette.tileTop
        let baseBot = isAccent ? mixColor(palette.accentTile, with: .black, fraction: 0.16) : palette.tileBot
        let textCol = isAccent ? palette.accentText : palette.text

        let r = max(1.5, rect.width * 0.11)
        let halfH = rect.height * 0.5

        // Soft drop shadow beneath flap card
        let shadowRect = rect.offsetBy(dx: 0, dy: -max(0.6, rect.height * 0.03))
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.32).cgColor)
        ctx.addPath(CGPath(roundedRect: shadowRect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.fillPath()

        // Bottom half card
        let fullPath = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.setFillColor(baseBot.cgColor)
        ctx.addPath(fullPath)
        ctx.fillPath()

        // Top half card (slightly lighter top face)
        let topRect = CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: halfH)
        ctx.saveGState()
        ctx.clip(to: topRect)
        ctx.setFillColor(baseTop.cgColor)
        ctx.addPath(fullPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Delicate rim light
        ctx.saveGState()
        ctx.addPath(fullPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(isAccent ? 0.18 : 0.08).cgColor)
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.restoreGState()

        // Character glyph centered inside clipped card
        if char != " " {
            let font = NSFont.monospacedSystemFont(ofSize: rect.height * fontScale, weight: .bold)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center
            let attr = NSAttributedString(
                string: String(char),
                attributes: [.font: font, .foregroundColor: textCol, .paragraphStyle: pStyle]
            )
            let size = attr.size()
            let drawRect = CGRect(
                x: rect.minX,
                y: rect.midY - size.height * 0.5 - rect.height * 0.015,
                width: rect.width,
                height: size.height
            )
            ctx.saveGState()
            ctx.addPath(fullPath)
            ctx.clip()
            attr.draw(in: drawRect)
            ctx.restoreGState()
        }

        // Physical folding-flap shadow overlay during rotation
        if flipProgress > 0.01 && flipProgress < 0.99 {
            let flapH = halfH * abs(cos(flipProgress * .pi))
            let flapRect = flipProgress < 0.5
                ? CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: flapH)
                : CGRect(x: rect.minX, y: rect.midY - flapH, width: rect.width, height: flapH)
            ctx.saveGState()
            ctx.addPath(fullPath)
            ctx.clip()
            ctx.setFillColor(baseTop.withAlphaComponent(0.75).cgColor)
            ctx.fill(flapRect)
            ctx.restoreGState()
        }

        // Mechanical center hinge split + metallic side pins
        let gapH = max(0.8, rect.height * 0.038)
        ctx.setFillColor(palette.hinge.cgColor)
        ctx.fill(CGRect(x: rect.minX, y: rect.midY - gapH * 0.5, width: rect.width, height: gapH))

        let pinW = max(1.0, rect.width * 0.065)
        let pinH = max(1.8, rect.height * 0.11)
        ctx.setFillColor(mixColor(palette.hinge, with: .white, fraction: 0.16).cgColor)
        ctx.fill(CGRect(x: rect.minX, y: rect.midY - pinH * 0.5, width: pinW, height: pinH))
        ctx.fill(CGRect(x: rect.maxX - pinW, y: rect.midY - pinH * 0.5, width: pinW, height: pinH))
    }

    private func sanitizedKickerLine() -> String {
        guard let theme = payload.theme else { return "DAILY PULSE · EDITION" }
        let dateDot = cleanDisplayText(theme.date.replacingOccurrences(of: "-", with: "."), fallback: "DAILY", maxChars: 10)
        let rawSub = cleanDisplayText(theme.topic_title_en, fallback: "", maxChars: 32).uppercased()
        let allowed = rawSub.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "-") }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var shortWords: [String] = []
        for word in allowed.split(separator: " ") {
            let candidate = (shortWords + [String(word)]).joined(separator: " ")
            if candidate.count > 10 { break }
            shortWords.append(String(word))
        }
        let stopWords: Set<String> = ["A", "AN", "AT", "THE", "OF", "IN", "ON", "TO", "AND", "FOR", "BY"]
        while let last = shortWords.last, stopWords.contains(last) { shortWords.removeLast() }
        let shortSub = shortWords.joined(separator: " ")
        return shortSub.isEmpty ? dateDot : "\(dateDot)  \(shortSub)"
    }

    private func drawSplitFlapAct(in ctx: CGContext, wallBg: NSColor, fg: NSColor, accent: NSColor, localT: Double, envelopeAlpha: CGFloat) {
        ctx.saveGState()
        ctx.setAlpha(clamp(envelopeAlpha, min: 0.0, max: 1.0))

        let palette = makeFlapPalette(wallBg: wallBg, fg: fg, accent: accent)
        let now = Date()
        let comps = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        var hour = comps.hour ?? 0
        if !payload.prefs.use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let minute = comps.minute ?? 0
        let second = comps.second ?? 0
        let secFrac = Double(comps.nanosecond ?? 0) / 1_000_000_000.0

        let hmChars = Array(String(format: "%02d:%02d", hour, minute)) // 5 flaps
        let ssChars = Array(String(format: "%02d", second))           // 2 flaps

        // Responsive bounds-safe sizing across tiny preview thumbnails, short/ultrawide screens, and 5K displays
        let showSecondary = bounds.height >= 280 && payload.prefs.showCaption
        let widthBasedW = bounds.width * 0.068
        let heightBasedW = bounds.height * (showSecondary ? 0.14 : 0.24)
        let minCardW: CGFloat = (bounds.width < 220 || bounds.height < 220) ? 6.0 : 18.0
        let bigW = clamp(min(widthBasedW, heightBasedW), min: minCardW, max: 98.0)
        let bigH = bigW * 1.44
        let secW = bigW * 0.68
        let secH = secW * 1.44
        let gapBig = max(2.0, bigW * 0.14)
        let groupGap = max(4.0, bigW * 0.34)
        let totalTimeW = CGFloat(hmChars.count) * bigW + CGFloat(hmChars.count - 1) * gapBig + groupGap + CGFloat(ssChars.count) * secW + gapBig * 0.7

        let infoRaw = Array(sanitizedKickerLine().prefix(22))
        let infoCols = max(12, min(22, infoRaw.count))
        let paddedInfo: [Character] = {
            if infoRaw.count >= infoCols { return Array(infoRaw.prefix(infoCols)) }
            let leftPad = (infoCols - infoRaw.count) / 2
            let rightPad = infoCols - infoRaw.count - leftPad
            return Array(repeating: " ", count: leftPad) + infoRaw + Array(repeating: " ", count: rightPad)
        }()

        let infoMaxW = min(bounds.width * 0.76, totalTimeW * 1.28)
        let infoGap = max(2.5, infoMaxW * 0.008)
        let infoW = min(bigW * 0.42, (infoMaxW - infoGap * CGFloat(infoCols - 1)) / CGFloat(infoCols))
        let infoH = infoW * 1.42
        let infoTotalW = CGFloat(infoCols) * infoW + CGFloat(infoCols - 1) * infoGap

        let rowGap = max(12.0, bigH * 0.24)
        let housingW = min(bounds.width * 0.94, max(totalTimeW, showSecondary ? infoTotalW : 0) + bigW * 0.76)
        let housingH = bigH + (showSecondary ? (rowGap + infoH) : 0) + bigW * 0.62
        let housingX = bounds.midX - housingW * 0.5
        let housingY = bounds.midY - housingH * 0.5 + (showSecondary ? bounds.height * 0.035 : 0)
        let housingRect = CGRect(x: housingX, y: housingY, width: housingW, height: housingH)
        let housingRadius = max(6.0, bigW * 0.20)

        // Solari board dark housing + crisp bezel
        let housingPath = CGPath(roundedRect: housingRect, cornerWidth: housingRadius, cornerHeight: housingRadius, transform: nil)
        ctx.setFillColor(palette.housingBg.cgColor)
        ctx.addPath(housingPath)
        ctx.fillPath()
        ctx.addPath(housingPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.08).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()

        // Draw primary HH:MM flaps
        let timeStartX = bounds.midX - totalTimeW * 0.5
        let timeY = showSecondary ? (housingY + bigW * 0.31 + infoH + rowGap) : (bounds.midY - bigH * 0.5)

        for (i, targetCh) in hmChars.enumerated() {
            let x = timeStartX + CGFloat(i) * (bigW + gapBig)
            let cardRect = CGRect(x: x, y: timeY, width: bigW, height: bigH)

            let delay = Double(i) * 0.14
            let slotT = localT - delay
            let cascadeWindow = 1.15
            var shownChar = targetCh
            var flipProg: CGFloat = 0.0
            if slotT >= 0 && slotT < cascadeWindow {
                let p = slotT / cascadeWindow
                let totalSteps = 5.0
                let stepPos = p * totalSteps
                let stepIdx = Int(floor(stepPos))
                let remaining = max(0, Int(totalSteps) - stepIdx)
                shownChar = intermediateFlapChar(target: targetCh, stepsRemaining: remaining)
                flipProg = CGFloat(stepPos - floor(stepPos))
            }

            if targetCh == ":" {
                let dot = max(2.0, bigW * 0.13)
                let pulseA = CGFloat(0.55 + 0.45 * (0.5 + 0.5 * sin(elapsed * .pi)))
                ctx.setFillColor(accent.withAlphaComponent(pulseA).cgColor)
                for dy in [-bigH * 0.17, bigH * 0.17] {
                    ctx.fillEllipse(in: CGRect(x: cardRect.midX - dot * 0.5, y: cardRect.midY + dy - dot * 0.5, width: dot, height: dot))
                }
                continue
            }
            drawFlapCard(in: ctx, rect: cardRect, char: shownChar, palette: palette, isAccent: false, flipProgress: flipProg)
        }

        // Draw live SS seconds flaps aligned to bottom baseline of HH:MM
        let secStartX = timeStartX + CGFloat(hmChars.count) * bigW + CGFloat(hmChars.count - 1) * gapBig + groupGap
        for (j, targetCh) in ssChars.enumerated() {
            let x = secStartX + CGFloat(j) * (secW + gapBig * 0.7)
            let cardRect = CGRect(x: x, y: timeY, width: secW, height: secH)

            let isUnits = (j == 1)
            let rollsTens = (j == 0 && (second % 10 == 0))
            let secAnimActive = (isUnits || rollsTens) && secFrac < 0.32
            let flipProg: CGFloat = secAnimActive ? CGFloat(secFrac / 0.32) : 0.0

            drawFlapCard(in: ctx, rect: cardRect, char: targetCh, palette: palette, isAccent: false, flipProgress: flipProg)
        }

        // Draw secondary ASCII info row
        if showSecondary {
            let infoStartX = bounds.midX - infoTotalW * 0.5
            let infoY = housingY + bigW * 0.31
            for (k, targetCh) in paddedInfo.enumerated() {
                let x = infoStartX + CGFloat(k) * (infoW + infoGap)
                let cardRect = CGRect(x: x, y: infoY, width: infoW, height: infoH)

                let delay = 0.25 + Double(k) * 0.045
                let slotT = localT - delay
                let cascadeWindow = 0.85
                var shownChar = targetCh
                var flipProg: CGFloat = 0.0
                if slotT >= 0 && slotT < cascadeWindow {
                    let p = slotT / cascadeWindow
                    let totalSteps = 4.0
                    let stepPos = p * totalSteps
                    let stepIdx = Int(floor(stepPos))
                    let remaining = max(0, Int(totalSteps) - stepIdx)
                    shownChar = intermediateFlapChar(target: targetCh, stepsRemaining: remaining)
                    flipProg = CGFloat(stepPos - floor(stepPos))
                }
                if targetCh == " " { continue }
                drawFlapCard(in: ctx, rect: cardRect, char: shownChar, palette: palette, isAccent: false, flipProgress: flipProg, fontScale: 0.56)
            }

            // Quiet Chinese title below board (only when enough clearance remains below housingY)
            let titleZh = cleanDisplayText(payload.theme?.topic_title_zh, fallback: "", maxChars: 48)
            let tSize = clamp(bounds.height * 0.021, min: 15.0, max: 24.0)
            let lineH = ceil(tSize * 1.45)
            let clearance = housingY - bounds.minY
            if !titleZh.isEmpty && clearance >= lineH + 26.0 {
                let pStyle = NSMutableParagraphStyle()
                pStyle.alignment = .center
                pStyle.lineBreakMode = .byTruncatingTail
                let attr = NSAttributedString(
                    string: titleZh,
                    attributes: [
                        .font: poeticSerifFont(size: tSize),
                        .foregroundColor: NSColor.white.withAlphaComponent(0.76),
                        .kern: 2.6,
                        .paragraphStyle: pStyle,
                    ]
                )
                let boxW = min(bounds.width * 0.78, 760.0)
                let yPos = max(bounds.minY + 14.0, housingY - max(18.0, bounds.height * 0.036) - lineH)
                attr.draw(with: CGRect(x: bounds.midX - boxW * 0.5, y: yPos, width: boxW, height: lineH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        }

        ctx.restoreGState()
    }

    // MARK: - Shared Rounded-Pixel Totem Drawing

    private func drawTotemMatrix(
        in ctx: CGContext,
        rows: [String],
        in targetRect: CGRect,
        fg: NSColor,
        accent: NSColor,
        localT: Double,
        envelopeAlpha: CGFloat,
        animated: Bool
    ) {
        let safeRows = isValidTotemRows(rows) ? rows : Self.fallbackTotem
        let nrows = safeRows.count
        let ncols = max(1, safeRows.map { $0.count }.max() ?? 11)

        let pitch = max(1.5, floor(min(targetRect.width / CGFloat(ncols), targetRect.height / CGFloat(nrows))))
        let gap = max(0.4, min(floor(pitch * 0.18), pitch * 0.25))
        let tile = max(1.0, pitch - gap)
        let radius = max(0.3, tile * 0.25)

        let totalW = CGFloat(ncols) * pitch - gap
        let totalH = CGFloat(nrows) * pitch - gap
        let sx = targetRect.midX - totalW * 0.5
        let topTileY = targetRect.midY + totalH * 0.5 - tile

        let centerR = Double(nrows - 1) * 0.5
        let centerC = Double(ncols - 1) * 0.5
        let maxRadius = max(1.0, hypot(centerR, centerC))
        let pulse = CGFloat(0.5 + 0.5 * sin(elapsed * .pi))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        for (r, row) in safeRows.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                let p: Double
                if animated {
                    let distNorm = hypot(Double(r) - centerR, Double(c) - centerC) / maxRadius
                    let delay = distNorm * 1.15
                    p = easeOutCubic((localT - delay) / 0.65)
                } else {
                    p = 1.0
                }
                if p <= 0.01 { continue }

                let brickScale = CGFloat(0.35 + 0.65 * p)
                let w = tile * brickScale
                let h = tile * brickScale
                let x = sx + CGFloat(c) * pitch + (tile - w) * 0.5
                let y = topTileY - CGFloat(r) * pitch + (tile - h) * 0.5
                let rect = CGRect(x: x, y: y, width: w, height: h)
                let rRad = radius * brickScale

                let shadowRect = rect.offsetBy(dx: 0, dy: -max(0.6, gap * 0.45))
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.42 * CGFloat(p)).cgColor)
                ctx.addPath(CGPath(roundedRect: shadowRect, cornerWidth: rRad, cornerHeight: rRad, transform: nil))
                ctx.fillPath()

                let isKey = (ch == "@" || ch == "*")
                if ch == "@" {
                    let haloRect = rect.insetBy(dx: -gap * 0.9, dy: -gap * 0.9)
                    ctx.setFillColor(accent.withAlphaComponent((0.20 + 0.18 * pulse) * CGFloat(p)).cgColor)
                    ctx.addPath(CGPath(roundedRect: haloRect, cornerWidth: rRad + gap * 0.4, cornerHeight: rRad + gap * 0.4, transform: nil))
                    ctx.fillPath()
                }

                let baseCol = isKey ? accent : mixColor(fg, with: accent, fraction: 0.22)
                let topCol = mixColor(baseCol, with: .white, fraction: 0.14)
                let botCol = mixColor(baseCol, with: .black, fraction: 0.14)

                let clipPath = CGPath(roundedRect: rect, cornerWidth: rRad, cornerHeight: rRad, transform: nil)
                ctx.saveGState()
                ctx.setAlpha(clamp(envelopeAlpha * CGFloat(p), min: 0.0, max: 1.0))
                ctx.addPath(clipPath)
                ctx.clip()
                if let grad = CGGradient(colorsSpace: colorSpace, colors: [botCol.cgColor, topCol.cgColor] as CFArray, locations: [0, 1]) {
                    ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
                }
                ctx.restoreGState()

                if w >= 4.0 {
                    let inset = max(0.45, w * 0.035)
                    let rimPath = CGPath(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerWidth: max(0.3, rRad - inset), cornerHeight: max(0.3, rRad - inset), transform: nil)
                    ctx.saveGState()
                    ctx.addPath(rimPath)
                    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22 * CGFloat(p)).cgColor)
                    ctx.setLineWidth(max(0.45, w * 0.03))
                    ctx.strokePath()
                    ctx.restoreGState()
                }
            }
        }
    }

    // MARK: - Act 1: Totem Stage (MacintoshIcons Inspired Hero)

    private func drawTotemStageAct(in ctx: CGContext, fg: NSColor, accent: NSColor, localT: Double, envelopeAlpha: CGFloat) {
        ctx.saveGState()
        ctx.setAlpha(clamp(envelopeAlpha, min: 0.0, max: 1.0))

        let rawRows = payload.theme?.totem_rows
        let rows = (rawRows != nil && isValidTotemRows(rawRows!)) ? rawRows! : Self.fallbackTotem

        let showTitles = bounds.height >= 260 && payload.prefs.showCaption
        let stageShare: CGFloat = showTitles ? 0.36 : 0.54
        let sideDim = min(bounds.width, bounds.height) * stageShare
        let floatOffset = CGFloat(sin(localT * 0.9) * min(5.0, sideDim * 0.02))
        let centerY = bounds.midY + (showTitles ? bounds.height * 0.065 : 0) + floatOffset
        let stageRect = CGRect(x: bounds.midX - sideDim * 0.5, y: centerY - sideDim * 0.5, width: sideDim, height: sideDim)

        drawTotemMatrix(in: ctx, rows: rows, in: stageRect, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha, animated: true)

        if showTitles, let theme = payload.theme {
            let textP = easeOutCubic((localT - 0.55) / 1.4)
            ctx.saveGState()
            ctx.setAlpha(clamp(envelopeAlpha * CGFloat(textP), min: 0.0, max: 1.0))

            let titleSize = clamp(bounds.height * 0.028, min: 18.0, max: 32.0)
            let subSize = clamp(bounds.height * 0.015, min: 12.0, max: 16.0)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center
            pStyle.lineBreakMode = .byTruncatingTail

            let titleZh = cleanDisplayText(theme.topic_title_zh, fallback: "", maxChars: 48)
            let titleEn = cleanDisplayText(theme.topic_title_en, fallback: "DAILY PULSE", maxChars: 64)
            let titleAttr = NSAttributedString(
                string: titleZh.isEmpty ? titleEn : titleZh,
                attributes: [
                    .font: poeticSerifFont(size: titleSize),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.95),
                    .kern: 3.0,
                    .paragraphStyle: pStyle,
                ]
            )
            let dateSub = "\(cleanDisplayText(theme.date.replacingOccurrences(of: "-", with: "."), fallback: "", maxChars: 12))  ·  \(titleEn.uppercased())"
            let subAttr = NSAttributedString(
                string: dateSub,
                attributes: [
                    .font: cleanSansFont(size: subSize),
                    .foregroundColor: mixColor(fg, with: .white, fraction: 0.3).withAlphaComponent(0.55),
                    .kern: 1.8,
                    .paragraphStyle: pStyle,
                ]
            )

            let boxW = min(bounds.width * 0.78, 760.0)
            let titleH = ceil(titleSize * 1.45)
            let subH = ceil(subSize * 1.45)
            let titleY = max(bounds.minY + subH + 28.0, stageRect.minY - max(24.0, bounds.height * 0.042) - titleH)
            let subY = max(bounds.minY + 18.0, titleY - max(8.0, bounds.height * 0.012) - subH)

            titleAttr.draw(with: CGRect(x: bounds.midX - boxW * 0.5, y: titleY, width: boxW, height: titleH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            subAttr.draw(with: CGRect(x: bounds.midX - boxW * 0.5, y: subY, width: boxW, height: subH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    /// Break a long poem into two visually balanced lines (preferring a Chinese comma near the middle) to avoid orphan words.
    private func balancedPoemText(_ text: String, font: NSFont, kern: CGFloat, maxWidth: CGFloat) -> String {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
        let fullW = NSAttributedString(string: text, attributes: attrs).size().width
        if fullW <= maxWidth || text.contains("\n") { return text }
        let chars = Array(text)
        guard chars.count >= 6 else { return text }
        let mid = Double(chars.count) / 2.0
        let breakers: Set<Character> = ["，", "、", "；", "：", ",", ";", " "]
        var best: Int? = nil
        for (idx, ch) in chars.enumerated() where breakers.contains(ch) {
            let pos = idx + 1
            if pos < 3 || pos > chars.count - 3 { continue }
            if best == nil || abs(Double(pos) - mid) < abs(Double(best!) - mid) { best = pos }
        }
        let split = (best != nil && abs(Double(best!) - mid) <= Double(chars.count) * 0.3) ? best! : Int(mid.rounded())
        let first = String(chars[0..<split]).trimmingCharacters(in: .whitespaces)
        let second = String(chars[split...]).trimmingCharacters(in: .whitespaces)
        return first + "\n" + second
    }

    // MARK: - Act 2: Poetic Monograph

    private func drawPoeticMonographAct(in ctx: CGContext, accent: NSColor, localT: Double, envelopeAlpha: CGFloat) {
        if bounds.height < 180 || !payload.prefs.showCaption { return }

        let riseP = easeOutCubic(localT / 2.2)
        let alpha = clamp(envelopeAlpha * CGFloat(min(1.0, localT / 1.4)), min: 0.0, max: 1.0)
        ctx.saveGState()
        ctx.setAlpha(alpha)

        let floatLift = CGFloat((1.0 - riseP) * 12.0)
        let pulse = CGFloat(0.5 + 0.5 * sin(elapsed * .pi))

        let poemSize = clamp(bounds.height * 0.036, min: 20.0, max: 42.0)
        let metaSize = clamp(bounds.height * 0.0155, min: 12.0, max: 17.5)
        let rawSize = clamp(bounds.height * 0.0145, min: 12.0, max: 16.0)

        let rawTitle = cleanDisplayText(payload.theme?.topic_title_zh, fallback: "每日脉搏", maxChars: 48)
        let rawPoem = cleanDisplayText(payload.theme?.summary_zh, fallback: "", maxChars: 120)
        let poemText = rawPoem.isEmpty
            ? (payload.theme == nil ? "静候云端第一束微光落成坐标" : rawTitle)
            : rawPoem
        let formattedDate = cleanDisplayText(payload.theme?.date.replacingOccurrences(of: "-", with: "."), fallback: "DAILY PULSE", maxChars: 12)
        let dateLine = (rawTitle.isEmpty || poemText == rawTitle || payload.theme == nil)
            ? formattedDate
            : "\(formattedDate)  ·  \(rawTitle)"
        let sourceName = cleanDisplayText(payload.theme?.source_name, fallback: "", maxChars: 32)
        let eventLine = cleanDisplayText(payload.theme?.event_zh ?? payload.theme?.headline_raw, fallback: "", maxChars: 48)
        let rawHeadline = !eventLine.isEmpty
            ? "今日 · \(eventLine)"
            : (sourceName.isEmpty ? "" : "来源 · \(sourceName)")

        let wrapStyle = NSMutableParagraphStyle()
        wrapStyle.alignment = .center
        wrapStyle.lineBreakMode = .byWordWrapping
        wrapStyle.lineSpacing = poemSize * 0.38

        let lineStyle = NSMutableParagraphStyle()
        lineStyle.alignment = .center
        lineStyle.lineBreakMode = .byTruncatingTail

        let poemAttr = NSAttributedString(
            string: balancedPoemText(poemText, font: poeticSerifFont(size: poemSize), kern: 3.4, maxWidth: min(bounds.width * 0.74, 900.0)),
            attributes: [
                .font: poeticSerifFont(size: poemSize),
                .foregroundColor: NSColor(srgbRed: 0.99, green: 0.99, blue: 0.99, alpha: 0.98),
                .kern: 3.4,
                .paragraphStyle: wrapStyle,
            ]
        )
        let dateAttr = NSAttributedString(
            string: dateLine,
            attributes: [
                .font: cleanSansFont(size: metaSize),
                .foregroundColor: NSColor.white.withAlphaComponent(0.78),
                .kern: 2.2,
                .paragraphStyle: lineStyle,
            ]
        )
        let headlineAttr = rawHeadline.isEmpty ? nil : NSAttributedString(
            string: rawHeadline,
            attributes: [
                .font: cleanSansFont(size: rawSize, weight: .light),
                .foregroundColor: NSColor.white.withAlphaComponent(0.64),
                .kern: 0.8,
                .paragraphStyle: lineStyle,
            ]
        )

        let maxW = min(bounds.width * 0.74, 900.0)
        let maxPoemH = ceil(poemSize * 1.46 * 2.0 + wrapStyle.lineSpacing + 6.0)
        let poemH = min(maxPoemH, ceil(poemAttr.boundingRect(with: CGSize(width: maxW, height: maxPoemH), options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 4.0)
        let dateH = ceil(metaSize * 1.45)
        let rawH = headlineAttr != nil ? ceil(rawSize * 1.45) : 0.0

        let sealSize = clamp(bounds.height * 0.014, min: 10.0, max: 16.0)
        let gapSeal: CGFloat = max(16.0, bounds.height * 0.032)
        let gapLine: CGFloat = max(14.0, bounds.height * 0.028)
        let gapDate: CGFloat = max(10.0, bounds.height * 0.020)
        let gapRaw: CGFloat = rawH > 0 ? max(8.0, bounds.height * 0.014) : 0.0

        let totalBlockH = sealSize + gapSeal + poemH + gapLine + 1.4 + gapDate + dateH + gapRaw + rawH
        let topY = bounds.midY + totalBlockH * 0.5 - floatLift

        // 1. Miniature pixel seal at top
        let sealRect = CGRect(x: bounds.midX - sealSize * 0.5, y: topY - sealSize, width: sealSize, height: sealSize)
        let sealRad = sealSize * 0.25
        let haloRect = sealRect.insetBy(dx: -sealSize * 0.45, dy: -sealSize * 0.45)
        ctx.setFillColor(accent.withAlphaComponent(0.18 + 0.16 * pulse).cgColor)
        ctx.addPath(CGPath(roundedRect: haloRect, cornerWidth: sealRad * 1.6, cornerHeight: sealRad * 1.6, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(accent.withAlphaComponent(0.85 + 0.15 * pulse).cgColor)
        ctx.addPath(CGPath(roundedRect: sealRect, cornerWidth: sealRad, cornerHeight: sealRad, transform: nil))
        ctx.fillPath()

        // 2. Large centered poetic Chinese line
        let poemY = sealRect.minY - gapSeal - poemH
        poemAttr.draw(with: CGRect(x: bounds.midX - maxW * 0.5, y: poemY, width: maxW, height: poemH), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)

        // 3. Expanding hairline accent divider
        let lineW = clamp(bounds.width * 0.04, min: 44.0, max: 68.0) * CGFloat(easeOutCubic(localT / 1.8))
        let lineY = poemY - gapLine
        if lineW > 1.0 {
            let lineRect = CGRect(x: bounds.midX - lineW * 0.5, y: lineY, width: lineW, height: 1.4)
            ctx.setFillColor(accent.withAlphaComponent(0.75 + 0.20 * pulse).cgColor)
            ctx.addPath(CGPath(roundedRect: lineRect, cornerWidth: 0.7, cornerHeight: 0.7, transform: nil))
            ctx.fillPath()
        }

        // 4. Date + Chinese title colophon
        let dateY = lineY - gapDate - dateH
        dateAttr.draw(with: CGRect(x: bounds.midX - maxW * 0.5, y: dateY, width: maxW, height: dateH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)

        // 5. Quiet raw English source headline
        if let headlineAttr = headlineAttr, rawH > 0 {
            let rawY = dateY - gapRaw - rawH
            headlineAttr.draw(with: CGRect(x: bounds.midX - maxW * 0.5, y: rawY, width: maxW, height: rawH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }

        ctx.restoreGState()
    }

    // MARK: - Act 3: Hanging Gallery Frame

    private func ensureBoardImage(board: MosaicBoardData) -> CGImage? {
        guard isValidBoard(board), bounds.width > 0, bounds.height > 0 else { return nil }

        // Sized cleanly for a ~56% hanging gallery frame; capped at max 2560x1440 px even on 1x ultrawide
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let targetW = max(240.0, min(bounds.width * 0.60, bounds.height * 0.60 * (16.0 / 9.0)))
        let targetH = targetW * 9.0 / 16.0
        let capScale = min(2560.0 / targetW, 1440.0 / targetH)
        let scale = max(0.5, min(backing * 1.15, min(3.0, capScale)))

        let wInt = Int(targetW.rounded())
        let hInt = Int(targetH.rounded())
        let scaleInt = Int((scale * 100).rounded())
        let key = "\(payload.signature)|frame|\(wInt)x\(hInt)@\(scaleInt)"
        if key == cachedBoardKey, let img = cachedBoardImage { return img }

        let pxW = max(16, Int((targetW * scale).rounded()))
        let pxH = max(9, Int((targetH * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        let bgColor = NSColor.fromHex(board.board_bg, fallback: .black)
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: targetW, height: targetH))

        let safeCols = max(1, min(256, board.cols))
        let safeRows = max(1, min(256, board.rows))
        let pitch = min(targetW / CGFloat(safeCols), targetH / CGFloat(safeRows))
        let gap = max(0.4, pitch * (16.0 / 96.0))
        let tile = max(0.8, pitch - gap)
        let radius = max(0.3, tile * 0.25)

        let paletteColors = board.palette_hexes.prefix(256).map { NSColor.fromHex($0, fallback: bgColor) }
        var tileSprites: [String: CGImage] = [:]
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        func spriteFor(colorIdx: Int, isLit: Bool) -> CGImage? {
            let safeIdx = (colorIdx >= 0 && colorIdx < paletteColors.count) ? colorIdx : -1
            let sk = "\(safeIdx)_\(isLit ? 1 : 0)"
            if let cached = tileSprites[sk] { return cached }
            let base = safeIdx >= 0 ? paletteColors[safeIdx] : bgColor
            let topC = mixColor(base, with: .white, fraction: isLit ? 0.14 : 0.05)
            let botC = mixColor(base, with: .black, fraction: isLit ? 0.14 : 0.09)

            let tw = max(2, Int((tile * scale).rounded()))
            let th = max(2, Int((tile * scale).rounded()))
            guard let tctx = CGContext(
                data: nil, width: tw, height: th,
                bitsPerComponent: 8, bytesPerRow: 0,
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

            let inset = max(0.4, tile * 0.03)
            let rimPath = CGPath(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerWidth: max(0.3, radius - inset), cornerHeight: max(0.3, radius - inset), transform: nil)
            tctx.addPath(rimPath)
            tctx.setStrokeColor(NSColor.white.withAlphaComponent(isLit ? 0.18 : 0.06).cgColor)
            tctx.setLineWidth(max(0.4, tile * 0.03))
            tctx.strokePath()

            let img = tctx.makeImage()
            if let img = img { tileSprites[sk] = img }
            return img
        }

        let maxRows = min(board.rows, board.cells.count)
        for r in 0..<maxRows {
            let rowCells = board.cells[r]
            let maxCols = min(board.cols, rowCells.count)
            let litChars = r < board.lit_rows.count ? Array(board.lit_rows[r].prefix(maxCols)) : []
            let y0 = targetH - CGFloat(r + 1) * pitch + gap * 0.5
            for c in 0..<maxCols {
                let lv = c < litChars.count ? (Int(String(litChars[c])) ?? 0) : 0
                if let spr = spriteFor(colorIdx: rowCells[c], isLit: lv >= 3) {
                    let x0 = CGFloat(c) * pitch + gap * 0.5
                    ctx.draw(spr, in: CGRect(x: x0, y: y0, width: tile, height: tile))
                }
            }
        }

        let built = ctx.makeImage()
        cachedBoardImage = built
        cachedBoardKey = key
        return built
    }

    private func drawGalleryFrameAct(in ctx: CGContext, wallBg: NSColor, fg: NSColor, accent: NSColor, localT: Double, envelopeAlpha: CGFloat, animated: Bool) {
        ctx.saveGState()
        ctx.setAlpha(clamp(envelopeAlpha, min: 0.0, max: 1.0))

        // Require >= 340pt height for placard so the hanging frame and text never touch
        let showPlacard = bounds.height >= 340 && payload.prefs.showCaption && payload.theme != nil
        let zoomScale: CGFloat = animated ? CGFloat(0.98 + 0.05 * easeInOutSine(min(1.0, localT / 14.0))) : 1.0

        let maxArtW = bounds.width * (showPlacard ? 0.58 : 0.72)
        let maxArtH = bounds.height * (showPlacard ? 0.52 : 0.72)
        var artW = min(maxArtW, maxArtH * (16.0 / 9.0))
        var artH = artW * (9.0 / 16.0)
        artW *= zoomScale
        artH *= zoomScale

        let mattePad = clamp(artH * 0.036, min: 6.0, max: 18.0)
        let frameW = artW + mattePad * 2.0
        let frameH = artH + mattePad * 2.0
        let frameCenterY = bounds.midY + (showPlacard ? bounds.height * 0.055 : 0)
        let frameRect = CGRect(x: bounds.midX - frameW * 0.5, y: frameCenterY - frameH * 0.5, width: frameW, height: frameH)
        let frameRadius = max(4.0, mattePad * 0.8)

        // Multi-layer soft architectural wall shadow
        for layer in 1...3 {
            let spread = CGFloat(layer) * max(3.0, mattePad * 0.55)
            let drop = CGFloat(layer) * max(3.0, mattePad * 0.65)
            let shRect = frameRect.insetBy(dx: -spread, dy: -spread).offsetBy(dx: 0, dy: -drop)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.18 - CGFloat(layer) * 0.04).cgColor)
            ctx.addPath(CGPath(roundedRect: shRect, cornerWidth: frameRadius + spread * 0.4, cornerHeight: frameRadius + spread * 0.4, transform: nil))
            ctx.fillPath()
        }

        // Dark museum matte + anodized rim
        let matteFill = mixColor(wallBg, with: .black, fraction: 0.55)
        let framePath = CGPath(roundedRect: frameRect, cornerWidth: frameRadius, cornerHeight: frameRadius, transform: nil)
        ctx.setFillColor(matteFill.cgColor)
        ctx.addPath(framePath)
        ctx.fillPath()
        ctx.addPath(framePath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        ctx.setLineWidth(1.0)
        ctx.strokePath()

        let artRect = CGRect(x: frameRect.minX + mattePad, y: frameRect.minY + mattePad, width: artW, height: artH)
        let artPath = CGPath(roundedRect: artRect, cornerWidth: max(2.5, frameRadius * 0.45), cornerHeight: max(2.5, frameRadius * 0.45), transform: nil)
        ctx.saveGState()
        ctx.addPath(artPath)
        ctx.clip()
        ctx.interpolationQuality = .high
        if let board = payload.theme?.mosaic_board, isValidBoard(board), let boardImg = ensureBoardImage(board: board) {
            ctx.draw(boardImg, in: artRect)
        } else if let wp = payload.wallpaper, wp.size.width > 0, wp.size.height > 0 {
            let imgSize = wp.size
            let s = max(artRect.width / imgSize.width, artRect.height / imgSize.height)
            let dw = imgSize.width * s
            let dh = imgSize.height * s
            wp.draw(in: CGRect(x: artRect.midX - dw * 0.5, y: artRect.midY - dh * 0.5, width: dw, height: dh), from: .zero, operation: .sourceOver, fraction: 1.0)
        } else {
            // Fallback for totem_11x11 archives or offline first-launch before first sync
            ctx.setFillColor(mixColor(wallBg, with: .black, fraction: 0.25).cgColor)
            ctx.fill(artRect)
            let rawRows = payload.theme?.totem_rows
            let rows = (rawRows != nil && isValidTotemRows(rawRows!)) ? rawRows! : Self.fallbackTotem
            let insetRect = artRect.insetBy(dx: artRect.width * 0.22, dy: artRect.height * 0.14)
            drawTotemMatrix(in: ctx, rows: rows, in: insetRect, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha, animated: false)
        }
        ctx.restoreGState()

        // Gallery placard under hanging frame
        if showPlacard, let theme = payload.theme {
            let titleSize = clamp(bounds.height * 0.022, min: 15.0, max: 25.0)
            let summarySize = clamp(bounds.height * 0.0155, min: 12.0, max: 18.0)
            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center
            pStyle.lineBreakMode = .byTruncatingTail

            let safeDate = cleanDisplayText(theme.date.replacingOccurrences(of: "-", with: "."), fallback: "", maxChars: 12)
            let safeTitle = cleanDisplayText(theme.topic_title_zh, fallback: "", maxChars: 48)
            let safeSummary = cleanDisplayText(theme.summary_zh, fallback: "", maxChars: 120)

            let titleStr = safeTitle.isEmpty ? safeDate : "\(safeDate)  ·  \(safeTitle)"
            let titleAttr = NSAttributedString(
                string: titleStr,
                attributes: [
                    .font: poeticSerifFont(size: titleSize),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                    .kern: 2.2,
                    .paragraphStyle: pStyle,
                ]
            )
            let summaryAttr = NSAttributedString(
                string: safeSummary,
                attributes: [
                    .font: poeticSerifFont(size: summarySize),
                    .foregroundColor: mixColor(.white, with: accent, fraction: 0.14).withAlphaComponent(0.68),
                    .kern: 2.0,
                    .paragraphStyle: pStyle,
                ]
            )

            let boxW = min(bounds.width * 0.76, max(frameW, 560.0))
            let titleH = ceil(titleSize * 1.45)
            let sumH = ceil(summarySize * 1.45)
            let topAvailable = frameRect.minY - max(22.0, bounds.height * 0.03)
            let titleY = max(bounds.minY + sumH + 20.0, topAvailable - titleH)
            let sumY = max(bounds.minY + 12.0, titleY - max(6.0, bounds.height * 0.01) - sumH)

            titleAttr.draw(with: CGRect(x: bounds.midX - boxW * 0.5, y: titleY, width: boxW, height: titleH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            summaryAttr.draw(with: CGRect(x: bounds.midX - boxW * 0.5, y: sumY, width: boxW, height: sumH), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }

        ctx.restoreGState()
    }

    // MARK: - Quiet Corner Time (Acts 1..3)

    private func drawQuietCornerClock(in ctx: CGContext, accent: NSColor, pulse: CGFloat) {
        if bounds.height < 260 { return }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        var hour = comps.hour ?? 0
        if !payload.prefs.use24Hour {
            hour = hour % 12
            if hour == 0 { hour = 12 }
        }
        let str = String(format: "%02d:%02d", hour, comps.minute ?? 0)
        let fSize = clamp(bounds.height * 0.0155, min: 12.5, max: 17.0)
        let font = NSFont.monospacedDigitSystemFont(ofSize: fSize, weight: .light)
        let attr = NSAttributedString(
            string: str,
            attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.50), .kern: 1.4]
        )
        let size = attr.size()
        let marginX = clamp(bounds.width * 0.032, min: 24.0, max: 44.0)
        let marginY = clamp(bounds.height * 0.042, min: 20.0, max: 36.0)
        let dotSize = max(4.0, fSize * 0.34)
        let gap: CGFloat = 8.0

        let textX = bounds.maxX - marginX - size.width
        let textY = bounds.maxY - marginY - size.height
        attr.draw(at: NSPoint(x: textX, y: textY))

        let dotRect = CGRect(
            x: textX - gap - dotSize,
            y: textY + (size.height - dotSize) * 0.5,
            width: dotSize,
            height: dotSize
        )
        ctx.setFillColor(accent.withAlphaComponent(0.35 + 0.55 * pulse).cgColor)
        ctx.fillEllipse(in: dotRect)
    }

    // MARK: - Active Acts Schedule (Honoring User Toggles & Preview Size)

    private func activeActSchedule() -> [Int] {
        var acts: [Int] = []
        if payload.prefs.showClock {
            acts.append(0) // Split-Flap Pulse
        }
        acts.append(1) // Totem Stage
        if payload.prefs.showCaption && bounds.height >= 180 {
            acts.append(2) // Poetic Monograph
        }
        acts.append(3) // Hanging Gallery Frame
        return acts
    }

    // MARK: - Main Draw Loop

    public override func draw(_ rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }

        let theme = payload.theme
        let baseBg = NSColor.fromHex(theme?.palette.bg_hex ?? theme?.mosaic_board?.board_bg ?? "#0B0F17", fallback: .black)
        let wallBg = galleryWall(from: baseBg)
        let fg = NSColor.fromHex(theme?.palette.fg_hex ?? "#EEF4FF", fallback: .white)
        let accent = NSColor.fromHex(theme?.palette.accent_hex ?? "#E65F5C", fallback: .systemRed)

        drawArchitecturalBackdrop(in: ctx, wallBg: wallBg, fg: fg, accent: accent)
        let pulse = CGFloat(0.5 + 0.5 * sin(elapsed * .pi))

        if !payload.prefs.enableShimmer {
            drawGalleryFrameAct(in: ctx, wallBg: wallBg, fg: fg, accent: accent, localT: 0, envelopeAlpha: 1.0, animated: false)
            if payload.prefs.showClock {
                drawQuietCornerClock(in: ctx, accent: accent, pulse: pulse)
            }
            return
        }

        // Relaxed 14-second per act cycle across enabled acts
        let acts = activeActSchedule()
        let actDuration = 14.0
        let totalCycle = Double(max(1, acts.count)) * actDuration
        let cycleT = fmod(elapsed, totalCycle)
        let slotIdx = min(acts.count - 1, Int(cycleT / actDuration))
        let actIndex = acts[slotIdx]
        let localT = cycleT - Double(slotIdx) * actDuration
        let fadeIn = (elapsed < actDuration && slotIdx == 0)
            ? min(1.0, 0.35 + localT / 0.65)
            : min(1.0, localT / 1.5)
        let fadeOut = min(1.0, (actDuration - localT) / 1.5)
        let envelopeAlpha = CGFloat(easeInOutSine(min(fadeIn, fadeOut)))

        switch actIndex {
        case 0:
            drawSplitFlapAct(in: ctx, wallBg: wallBg, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha)
        case 1:
            drawTotemStageAct(in: ctx, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha)
            if payload.prefs.showClock {
                drawQuietCornerClock(in: ctx, accent: accent, pulse: pulse)
            }
        case 2:
            drawPoeticMonographAct(in: ctx, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha)
            if payload.prefs.showClock {
                drawQuietCornerClock(in: ctx, accent: accent, pulse: pulse)
            }
        default:
            drawGalleryFrameAct(in: ctx, wallBg: wallBg, fg: fg, accent: accent, localT: localT, envelopeAlpha: envelopeAlpha, animated: true)
            if payload.prefs.showClock {
                drawQuietCornerClock(in: ctx, accent: accent, pulse: pulse)
            }
        }
    }
}
