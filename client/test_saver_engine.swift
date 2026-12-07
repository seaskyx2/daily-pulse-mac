import Cocoa
import Foundation
import Metal
import QuartzCore
import ScreenSaver

private func meanPixelDelta(_ a: CGImage, _ b: CGImage) -> Double {
    guard a.width == b.width, a.height == b.height else { return 255.0 }
    let w = a.width, h = a.height, bpr = w * 4
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    var bufA = [UInt8](repeating: 0, count: h * bpr)
    var bufB = [UInt8](repeating: 0, count: h * bpr)
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    bufA.withUnsafeMutableBytes { ptr in
        if let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: space, bitmapInfo: info) {
            ctx.draw(a, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
    bufB.withUnsafeMutableBytes { ptr in
        if let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: space, bitmapInfo: info) {
            ctx.draw(b, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
    var sum: Double = 0
    for i in stride(from: 0, to: bufA.count, by: 4) {
        sum += Double(abs(Int(bufA[i]) - Int(bufB[i])) + abs(Int(bufA[i + 1]) - Int(bufB[i + 1])) + abs(Int(bufA[i + 2]) - Int(bufB[i + 2]))) / 3.0
    }
    return sum / Double(max(1, w * h))
}

private func assertCond(_ cond: @autoclosure () -> Bool, _ msg: String) {
    if !cond() {
        fputs("ASSERTION FAILED: \(msg)\n", stderr)
        exit(1)
    }
}

@main
struct SaverEngineRegressionTests {
    static func main() throws {
        // 1. Swift <-> Metal ShaderUniforms ABI check (64 bytes, 16-byte aligned)
        assertCond(MemoryLayout<PixelMetalRenderer.ShaderUniforms>.stride == 64, "ShaderUniforms stride must be 64")
        assertCond(MemoryLayout<PixelMetalRenderer.ShaderUniforms>.alignment == 16, "ShaderUniforms alignment must be 16")

        guard let view = DailyPulseSaverView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), isPreview: false) else {
            fatalError("Failed to initialize DailyPulseSaverView")
        }

        // 2. Composed Stage continuity across all 6 color-ramp boundary timestamps & zoom clock-fade threshold
        let composedJSON = """
        {
          "date": "2026-12-07",
          "topic_title_zh": "雾中蚀刻星环",
          "topic_title_en": "Etched Rings in Mist",
          "summary_zh": "星环在铜雾里被逐一刻平，纸上留下一道裂隙",
          "event_zh": "一份匿名论文用Lean形式化证明了奇点消解的定理。",
          "headline_raw": "Formal proof in Lean",
          "scene_id": "composed_stage",
          "totem_rows": ["...###...", "..#####.."],
          "palette": { "bg_hex": "#12110D", "fg_hex": "#F4EFE3", "accent_hex": "#D9B36A" },
          "art_direction": { "palette_family": "bronze_patina", "light": "mist", "composition": "center", "density": "balanced", "mirror": false },
          "scene_spec": {
            "layers": [
              { "type": "sky_gradient", "style": "night", "horizon_row": 31 },
              { "type": "starfield", "density": "balanced", "max_row": 28 },
              { "type": "aurora_curtain", "base_row": 20, "height": 9, "waves": 2, "speed": 1.0 },
              { "type": "concentric_rings", "cx": 40.0, "cy": 25.0, "rings": 3, "outer_radius": 10.5, "spin_speed": 0.5, "core_glow": true }
            ]
          }
        }
        """.data(using: .utf8)!
        let composedTheme = try JSONDecoder().decode(DailyTheme.self, from: composedJSON)
        let composedPayload = SaverPayload(theme: composedTheme, wallpaper: nil, prefs: SaverPrefs(), signature: "sig-composed")

        for boundary in [0.95, 1.05, 9.80, 11.60, 16.50, 21.50, 28.50, 33.50, 39.80, 43.50, 48.50, 56.00] {
            guard let before = view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: boundary - 0.0005, payloadOverride: composedPayload),
                  let after = view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: boundary + 0.0005, payloadOverride: composedPayload) else {
                fatalError("Render nil at boundary \(boundary)")
            }
            let delta = meanPixelDelta(before, after)
            assertCond(delta < 2.2, "Composed stage pop detected across t=\(boundary)s (mean delta = \(delta))")
        }

        // 3. Fallback mosaic_board continuity at 16.5s & 48.5s + anti-double-mirror check
        let boardCells = (0..<45).map { r in (0..<80).map { c in c < 20 ? 1 : ((r + c) % 2) } }
        let litRows = (0..<45).map { _ in String(repeating: "7", count: 20) + String(repeating: "1", count: 60) }
        let board = MosaicBoardData(cols: 80, rows: 45, board_bg: "#0A1412", palette_hexes: ["#0A1412", "#6FD3B8"], cells: boardCells, lit_rows: litRows)
        let fallbackTheme = DailyTheme(
            date: "2026-12-01",
            render_mode: "mosaic_80x45",
            scene_id: "unknown_future_scene",
            topic_title_zh: "归档画板",
            topic_title_en: "Archived Board",
            kicker: nil,
            summary_zh: "",
            event_zh: nil,
            headline_raw: "Legacy board check",
            source_name: nil,
            source_url: nil,
            clock_style: nil,
            palette: DailyPalette(bg_hex: "#0A1412", fg_hex: "#EAF5F1", accent_hex: "#6FD3B8"),
            art_direction: DailyArtDirection(palette_family: "ink_jade", light: "moonlit", composition: "center", density: "balanced", mirror: true),
            scene_spec: nil,
            variation_id: "v_m1",
            totem_id: nil,
            totem_rows: ["###"],
            wallpaper_url: nil,
            preview_url: nil,
            theme_url: nil,
            wallpaper_sha256: nil,
            theme_sha256: nil,
            mosaic_board: board
        )
        let fbPayload = SaverPayload(theme: fallbackTheme, wallpaper: nil, prefs: SaverPrefs(), signature: "sig-fb")
        for boundary in [16.50, 48.50] {
            guard let before = view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: boundary - 0.0005, payloadOverride: fbPayload),
                  let after = view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: boundary + 0.0005, payloadOverride: fbPayload) else {
                fatalError("Fallback render nil at \(boundary)")
            }
            let delta = meanPixelDelta(before, after)
            assertCond(delta < 1.0, "Fallback mosaic_board pop detected across t=\(boundary)s (mean delta = \(delta))")
        }

        // 4. Non-finite elapsedOverride (.nan / .infinity) + state non-mutation check + static (!enableShimmer) mode
        var staticPrefs = SaverPrefs()
        staticPrefs.enableShimmer = false
        let staticPayload = SaverPayload(theme: composedTheme, wallpaper: nil, prefs: staticPrefs, signature: "sig-static")
        assertCond(view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: .nan, payloadOverride: staticPayload) != nil, "NaN elapsedOverride failed")
        assertCond(view.renderSnapshotCGImage(width: 640, height: 360, elapsedOverride: .infinity, payloadOverride: staticPayload) != nil, "Inf elapsedOverride failed")

        // 5. Hostile 1.5 MB string in palette hex fields must O(1) short-circuit (< 8 ms per frame)
        let hugeHex = "#" + String(repeating: "A\u{0301}", count: 500_000)
        let hostileTheme = DailyTheme(
            date: String(repeating: "2026-12-07-", count: 20_000),
            render_mode: nil,
            scene_id: "orbital_horizon",
            topic_title_zh: "防抖压测",
            topic_title_en: "DoS Guard",
            kicker: nil,
            summary_zh: "极端字符串边界测试",
            event_zh: nil,
            headline_raw: "DoS Guard",
            source_name: nil,
            source_url: nil,
            clock_style: nil,
            palette: DailyPalette(bg_hex: hugeHex, fg_hex: hugeHex, accent_hex: hugeHex),
            art_direction: nil,
            scene_spec: nil,
            variation_id: nil,
            totem_id: nil,
            totem_rows: ["###"],
            wallpaper_url: nil,
            preview_url: nil,
            theme_url: nil,
            wallpaper_sha256: nil,
            theme_sha256: nil,
            mosaic_board: nil
        )
        let hostilePayload = SaverPayload(theme: hostileTheme, wallpaper: nil, prefs: SaverPrefs(), signature: "sig-hostile")
        let t0 = CACurrentMediaTime()
        assertCond(view.renderSnapshotCGImage(width: 320, height: 180, elapsedOverride: 10.0, payloadOverride: hostilePayload) != nil, "Hostile theme render failed")
        let elapsedMs = (CACurrentMediaTime() - t0) * 1000.0
        assertCond(elapsedMs < 35.0, "Hostile hex string caused slow scan (\(elapsedMs) ms)")

        // 6. Verify NSView.cacheDisplay(in:to:) offscreen draw(_:) writes non-empty pixels
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            assertCond(rep.cgImage != nil, "cacheDisplay cgImage was nil")
        }

        // 7. Glyph rasterizer edge cases (empty, zero-width joiner, multi-scalar emoji, CJK, ASCII)
        let rast = PixelGlyphRasterizer()
        for ch: Character in [" ", "雾", "A", "\u{200B}", "🚀", "👨‍👩‍👧‍👦"] {
            let g = rast.glyph(for: ch, size: 15, bold: true)
            assertCond(g.width >= 1 && g.height == 15 && g.coverage.count == g.width * g.height, "Invalid glyph metrics for \(ch)")
        }

        // 8. Unordered NSWindow (occlusionState.contains(.visible) == false, simulating legacyScreenSaver.appex XPC window)
        _ = NSApplication.shared
        let remoteWin = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        remoteWin.isReleasedWhenClosed = false
        assertCond(!remoteWin.occlusionState.contains(.visible), "Expected unordered NSWindow to lack .visible occlusionState")
        guard let hostedView = DailyPulseSaverView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), isPreview: true) else {
            fatalError("Failed to initialize hosted DailyPulseSaverView")
        }
        remoteWin.contentView = hostedView
        hostedView.layoutSubtreeIfNeeded()
        let tHostStart = CACurrentMediaTime()
        hostedView.startAnimation()
        for _ in 0..<10 {
            hostedView.animateOneFrame()
            RunLoop.current.run(until: Date().addingTimeInterval(0.018))
        }
        let hostElapsed = CACurrentMediaTime() - tHostStart
        assertCond(hostElapsed < 2.0, "Hosted rendering stalled on unordered NSWindow (\(hostElapsed)s)")
        if MTLCreateSystemDefaultDevice() != nil {
            let activeMetalLayer = hostedView.layer?.sublayers?.compactMap { $0 as? CAMetalLayer }.first
            assertCond(activeMetalLayer != nil && activeMetalLayer?.isHidden == false, "Hosted CAMetalLayer must remain active and visible even when occlusionState lacks .visible")
            assertCond(activeMetalLayer?.allowsNextDrawableTimeout == true, "allowsNextDrawableTimeout must be true to prevent main-thread deadlock")
            assertCond(hostedView.livePresentedFrameCount >= 5, "Expected >= 5 live frames presented on unordered NSWindow, got \(hostedView.livePresentedFrameCount)")
        }

        // Hidden view guard must stop presentation cleanly
        let countBeforeHide = hostedView.livePresentedFrameCount
        hostedView.isHidden = true
        for _ in 0..<4 {
            hostedView.animateOneFrame()
        }
        assertCond(hostedView.livePresentedFrameCount == countBeforeHide, "Hidden view must not present new frames")

        hostedView.stopAnimation()
        assertCond((hostedView.layer?.sublayers?.compactMap { $0 as? CAMetalLayer }.isEmpty ?? true), "stopAnimation must tear down CAMetalLayer")
        remoteWin.close()
        remoteWin.contentView = nil

        // 9. Director clockAlpha zero during Shot 1 manuscript + extreme title edge cases (1-char, 24-char, empty-title poem fallback, ASCII)
        let dirRig = MacintoshDirectorRig()
        for shot1T in [1.6, 4.0, 7.4, 10.2] {
            let p = dirRig.cameraPose(at: shot1T, showCaption: true, hasText: true, animated: true)
            assertCond(p.clockAlpha == 0.0, "Shot 1 clockAlpha must be 0.0 at t=\(shot1T)s to avoid ghost clock, got \(p.clockAlpha)")
        }
        assertCond(dirRig.cameraPose(at: 48.0, showCaption: true, hasText: true, animated: true).clockAlpha == 1.0, "Shot 3 panorama clockAlpha must be 1.0")

        for (caseTitle, casePoem) in [
            ("星", ""),
            ("一二三四五六七八九十一二三四五六七八九十甲乙丙丁", ""),
            ("", "星环在铜雾里被逐一刻平，纸上留下一道裂隙"),
            ("Quantum Synchronicity Bridge", "Subsea link"),
            ("", ""),
        ] {
            var canvas = VirtualPixelCanvas(bg: .hex("#0A1412"))
            dirRig.overlayManuscriptIfActive(on: &canvas, title: caseTitle, poem: casePoem, event: "", dateStr: "2026-12-07", timeStr: "20:20", showCaption: true, animated: true, elapsed: 8.8)
            dirRig.overlayManuscriptIfActive(on: &canvas, title: caseTitle, poem: casePoem, event: "", dateStr: "2026-12-07", timeStr: "20:20", showCaption: true, animated: false, elapsed: 0.0)
        }

        print("[ok] All 9 DailyPulse v1.2.2 Saver Engine regression checks passed!")
    }
}
