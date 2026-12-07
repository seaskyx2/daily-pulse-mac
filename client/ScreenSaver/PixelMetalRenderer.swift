import Cocoa
import Metal
import QuartzCore

struct PixelCameraPose {
    var focusCol: Double   // 0..160
    var focusRow: Double   // 0..90
    var zoom: Double       // 1.0 = full orthographic panorama, 1.8..2.3 = macro close-up
    var pitchDeg: Double   // 0..13 deg architectural tilt
    var yawDeg: Double     // -10..+10 deg lateral perspective
    var rollDeg: Double    // -1.5..+1.5 deg subtle cinema bank
    var clockAlpha: Double // 1.0 in panorama, fades smoothly to 0 in macro close-up
}

final class PixelMetalRenderer {
    struct ShaderUniforms {
        var viewSize: SIMD2<Float>
        var gridSize: SIMD2<Float>
        var boardBg: SIMD4<Float>
        var camTarget: SIMD2<Float>
        var zoom: Float
        var pitch: Float
        var yaw: Float
        var roll: Float
        var time: Float
        var vignette: Float
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct ShaderUniforms {
        float2 viewSize;
        float2 gridSize;
        float4 boardBg;
        float2 camTarget;
        float zoom;
        float pitch;
        float yaw;
        float roll;
        float time;
        float vignette;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut pixelStageVertex(uint vid [[vertex_id]]) {
        float2 pos[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.position = float4(pos[vid], 0.0, 1.0);
        out.uv = pos[vid] * 0.5 + 0.5;
        return out;
    }

    inline float3 rotX(float3 v, float a) {
        float c = cos(a), s = sin(a);
        return float3(v.x, c * v.y - s * v.z, s * v.y + c * v.z);
    }

    inline float3 rotY(float3 v, float a) {
        float c = cos(a), s = sin(a);
        return float3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
    }

    inline float3 rotZ(float3 v, float a) {
        float c = cos(a), s = sin(a);
        return float3(c * v.x - s * v.y, s * v.x + c * v.y, v.z);
    }

    inline float3 rotateBasis(float3 v, float pitch, float yaw, float roll) {
        return rotY(rotX(rotZ(v, roll), pitch), yaw);
    }

    inline float4 sampleCell(texture2d<float, access::read> gridTex, int2 cell, int2 gSize, float3 boardBg) {
        if (cell.x >= 0 && cell.x < gSize.x && cell.y >= 0 && cell.y < gSize.y) {
            return gridTex.read(uint2(cell));
        }
        int2 clamped = clamp(cell, int2(0), gSize - int2(1));
        float4 edge = gridTex.read(uint2(clamped));
        return float4(mix(edge.rgb, boardBg, 0.55), 0.04);
    }

    inline float sdRoundBox(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    fragment float4 pixelStageFragment(
        VertexOut in [[stage_in]],
        constant ShaderUniforms &u [[buffer(0)]],
        texture2d<float, access::read> gridTex [[texture(0)]]
    ) {
        float viewAspect = max(0.2, u.viewSize.x / max(1.0, u.viewSize.y));
        float gridAspect = u.gridSize.x / max(1.0, u.gridSize.y);

        // Cover-fit scale so at zoom=1, pitch=0, yaw=0 the 16:9 pixel grid fills 16:9, 16:10, and 21:9/32:9 edge-to-edge
        float fitScale = clamp(gridAspect / viewAspect, 0.25, 1.0);
        float sx = (in.uv.x - 0.5) * viewAspect * fitScale;
        float sy = (in.uv.y - 0.5) * fitScale;

        float baseDist = 1.85;
        float dist = baseDist / max(0.5, u.zoom);

        float3 fwd = rotateBasis(float3(0.0, 0.0, -1.0), u.pitch, u.yaw, u.roll);
        float3 rightV = rotateBasis(float3(1.0, 0.0, 0.0), u.pitch, u.yaw, u.roll);
        float3 upV = rotateBasis(float3(0.0, 1.0, 0.0), u.pitch, u.yaw, u.roll);

        float3 target = float3(u.camTarget, 0.0);
        float3 camPos = target - fwd * dist;
        float3 rayDir = normalize(fwd * baseDist + rightV * sx + upV * sy);

        float denom = min(-0.15, rayDir.z);
        float tRay = -camPos.z / denom;
        float2 hit = camPos.xy + rayDir.xy * tRay;

        // Board coordinates (0..gridCols, 0..gridRows; row 0 is top)
        float gx = (hit.x / gridAspect + 0.5) * u.gridSize.x;
        float gy = (0.5 - hit.y) * u.gridSize.y;
        float2 gPos = float2(gx, gy);

        int2 gSize = int2(u.gridSize);
        int2 cell = int2(floor(gPos));
        float2 local = fract(gPos) - 0.5; // [-0.5, +0.5], +y is downward within cell

        float4 centerSample = sampleCell(gridTex, cell, gSize, u.boardBg.rgb);
        float3 baseCol = centerSample.rgb;
        float lit = centerSample.a;
        bool isLit = (lit >= 0.27);
        bool isRadiant = (lit >= 0.82);

        // Physical active-matrix rounded tile geometry (zero jelly scaling!)
        float gapRatio = 0.165;
        float halfTile = (1.0 - gapRatio) * 0.5;
        float cornerR = (1.0 - gapRatio) * 0.245;

        float d = sdRoundBox(local, float2(halfTile), cornerR);
        float fw = clamp(fwidth(d) * 0.9, 0.004, 0.08);
        float tileMask = 1.0 - smoothstep(-fw, fw, d);

        // 3D parallax recessed groove shadow beneath tile
        float2 shOffset = float2(u.yaw * 0.16, 0.055 + u.pitch * 0.16);
        float dShadow = sdRoundBox(local - shOffset, float2(halfTile), cornerR);
        float shadowMask = 1.0 - smoothstep(-fw * 1.4, fw * 1.4, dShadow);

        // Anodized vertical face gradient (-halfTile is top edge, +halfTile is bottom edge)
        float vGrad = clamp((local.y + halfTile) / max(0.01, 2.0 * halfTile), 0.0, 1.0);
        float topLift = isRadiant ? 0.18 : (isLit ? 0.13 : 0.055);
        float botShade = isRadiant ? 0.10 : (isLit ? 0.14 : 0.085);
        float3 topCol = mix(baseCol, float3(1.0), topLift);
        float3 botCol = mix(baseCol, float3(0.0), botShade);
        float3 tileCol = mix(topCol, botCol, vGrad);

        // Delicate inner bevel specular rim catching studio overhead light
        float rimDist = abs(d + 0.026);
        float rimMask = (1.0 - smoothstep(0.0, max(0.014, fw * 1.1), rimDist)) * tileMask;
        float overheadBias = clamp(0.68 - local.y * 0.85, 0.25, 1.15);
        float rimStrength = (isRadiant ? 0.28 : (isLit ? 0.18 : 0.065)) * overheadBias;
        tileCol += float3(rimStrength * rimMask);

        // Composite groove -> drop shadow -> rounded anodized tile
        float3 grooveCol = u.boardBg.rgb;
        float shadowAlpha = isLit ? 0.48 : 0.28;
        float3 col = mix(grooveCol, grooveCol * (1.0 - shadowAlpha), shadowMask);
        col = mix(col, tileCol, tileMask);

        // Soft 3x3 optical LED neighbor bloom from radiant cells
        float3 bloom = float3(0.0);
        for (int dy = -1; dy <= 1; ++dy) {
            for (int dx = -1; dx <= 1; ++dx) {
                int2 nc = cell + int2(dx, dy);
                float4 ns = sampleCell(gridTex, nc, gSize, u.boardBg.rgb);
                if (ns.a >= 0.78) {
                    float2 delta = local - float2(float(dx), float(dy));
                    float dist2 = dot(delta, delta);
                    float w = exp(-dist2 * 2.35) * ((ns.a - 0.72) / 0.28);
                    bloom += ns.rgb * w;
                }
            }
        }
        col += bloom * 0.20;

        // Subtle optical lens vignette during tilted close-up shots
        float2 vigUV = in.uv - 0.5;
        float vig = 1.0 - u.vignette * dot(vigUV, vigUV) * 0.85;
        col *= clamp(vig, 0.65, 1.0);

        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    """

    enum LiveRenderOutcome {
        case presented
        case droppedTransient
        case unavailable
    }

    private final class SharedMetalContext {
        static let shared = SharedMetalContext()

        let device: MTLDevice?
        let commandQueue: MTLCommandQueue?
        let pipelineState: MTLRenderPipelineState?

        private init() {
            let dev = MTLCreateSystemDefaultDevice()
            self.device = dev
            self.commandQueue = dev?.makeCommandQueue()
            if let dev = dev,
               let lib = try? dev.makeLibrary(source: PixelMetalRenderer.shaderSource, options: nil),
               let vfn = lib.makeFunction(name: "pixelStageVertex"),
               let ffn = lib.makeFunction(name: "pixelStageFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vfn
                desc.fragmentFunction = ffn
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipelineState = try? dev.makeRenderPipelineState(descriptor: desc)
            } else {
                self.pipelineState = nil
            }
        }
    }

    private static let ringSlotCount = 3
    private let sharedCtx = SharedMetalContext.shared
    private let inFlightSemaphore = DispatchSemaphore(value: ringSlotCount)
    private var gridTextures: [MTLTexture] = []
    private var ringCursor: Int = 0
    private var gridCols: Int = 0
    private var gridRows: Int = 0
    private var offscreenTex: MTLTexture?
    private var offscreenW: Int = 0
    private var offscreenH: Int = 0

    var device: MTLDevice? { sharedCtx.device }
    private var commandQueue: MTLCommandQueue? { sharedCtx.commandQueue }
    private var pipelineState: MTLRenderPipelineState? { sharedCtx.pipelineState }

    init() {}

    var isAvailable: Bool {
        device != nil && commandQueue != nil && pipelineState != nil
    }

    func releaseTransientResources() {
        offscreenTex = nil
        offscreenW = 0
        offscreenH = 0
        gridTextures.removeAll(keepingCapacity: false)
        gridCols = 0
        gridRows = 0
    }

    private func ensureGridTextureRing(cols: Int, rows: Int) -> Bool {
        guard let dev = device, cols > 0, rows > 0 else { return false }
        if gridTextures.count == Self.ringSlotCount && gridCols == cols && gridRows == rows {
            return true
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: cols,
            height: rows,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        var built: [MTLTexture] = []
        built.reserveCapacity(Self.ringSlotCount)
        for _ in 0..<Self.ringSlotCount {
            guard let tex = dev.makeTexture(descriptor: desc) else { return false }
            built.append(tex)
        }
        self.gridTextures = built
        self.gridCols = cols
        self.gridRows = rows
        self.ringCursor = 0
        return true
    }

    private func makeUniforms(
        viewWidth: CGFloat,
        viewHeight: CGFloat,
        cols: Int,
        rows: Int,
        boardBg: (r: Int, g: Int, b: Int),
        pose: PixelCameraPose,
        time: Double
    ) -> ShaderUniforms {
        let aspect = Float(cols) / Float(max(1, rows))
        let panX = (Float(pose.focusCol) / Float(max(1, cols)) - 0.5) * aspect
        let panY = 0.5 - Float(pose.focusRow) / Float(max(1, rows))
        let vig = Float(min(1.0, max(0.0, (pose.zoom - 1.0) * 0.45)))
        return ShaderUniforms(
            viewSize: SIMD2<Float>(Float(max(1.0, viewWidth)), Float(max(1.0, viewHeight))),
            gridSize: SIMD2<Float>(Float(cols), Float(rows)),
            boardBg: SIMD4<Float>(
                Float(boardBg.r) / 255.0,
                Float(boardBg.g) / 255.0,
                Float(boardBg.b) / 255.0,
                1.0
            ),
            camTarget: SIMD2<Float>(panX, panY),
            zoom: Float(pose.zoom),
            pitch: Float(pose.pitchDeg * .pi / 180.0),
            yaw: Float(pose.yawDeg * .pi / 180.0),
            roll: Float(pose.rollDeg * .pi / 180.0),
            time: Float(fmod(time, 10_000.0)),
            vignette: vig
        )
    }

    private func nextRingTextureAndUpload(rgbaBytes: [UInt8], cols: Int, rows: Int) -> MTLTexture? {
        guard rgbaBytes.count >= cols * rows * 4,
              ensureGridTextureRing(cols: cols, rows: rows) else { return nil }
        let slot = ringCursor % Self.ringSlotCount
        ringCursor = (slot + 1) % Self.ringSlotCount
        let tex = gridTextures[slot]
        rgbaBytes.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            tex.replace(
                region: MTLRegionMake2D(0, 0, cols, rows),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: cols * 4
            )
        }
        return tex
    }

    @discardableResult
    func renderToMetalLayer(
        _ metalLayer: CAMetalLayer,
        cols: Int,
        rows: Int,
        time: Double,
        prepareFrame: () -> (rgbaBytes: [UInt8], boardBg: (r: Int, g: Int, b: Int), pose: PixelCameraPose)
    ) -> LiveRenderOutcome {
        guard let queue = commandQueue,
              let pso = pipelineState else {
            return .unavailable
        }
        guard inFlightSemaphore.wait(timeout: .now()) == .success else {
            return .droppedTransient
        }
        var committed = false
        defer {
            if !committed {
                inFlightSemaphore.signal()
            }
        }

        return autoreleasepool {
            guard let drawable = metalLayer.nextDrawable(),
                  let cmd = queue.makeCommandBuffer() else {
                return .droppedTransient
            }

            let frame = prepareFrame()
            guard let gridTex = nextRingTextureAndUpload(rgbaBytes: frame.rgbaBytes, cols: cols, rows: rows) else {
                return .unavailable
            }

            let dSize = metalLayer.drawableSize
            var uniforms = makeUniforms(
                viewWidth: dSize.width,
                viewHeight: dSize.height,
                cols: cols,
                rows: rows,
                boardBg: frame.boardBg,
                pose: frame.pose,
                time: time
            )

            let rpd = MTLRenderPassDescriptor()
            rpd.colorAttachments[0].texture = drawable.texture
            rpd.colorAttachments[0].loadAction = .dontCare
            rpd.colorAttachments[0].storeAction = .store

            guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
                return .droppedTransient
            }
            enc.setRenderPipelineState(pso)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
            enc.setFragmentTexture(gridTex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()

            let sem = self.inFlightSemaphore
            cmd.addCompletedHandler { _ in
                sem.signal()
            }
            cmd.present(drawable)
            cmd.commit()
            committed = true
            return .presented
        }
    }

    func renderOffscreenCGImage(
        width: Int,
        height: Int,
        rgbaBytes: [UInt8],
        cols: Int,
        rows: Int,
        boardBg: (r: Int, g: Int, b: Int),
        pose: PixelCameraPose,
        time: Double
    ) -> CGImage? {
        let reqW = Double(max(16, width))
        let reqH = Double(max(9, height))
        let downscale = min(1.0, min(3840.0 / reqW, 2160.0 / reqH))
        let w = max(16, Int((reqW * downscale).rounded()))
        let h = max(9, Int((reqH * downscale).rounded()))
        guard let dev = device,
              let queue = commandQueue,
              let pso = pipelineState else {
            return nil
        }

        // Dedicated transient grid texture for synchronous offscreen snapshot so it never races with live ring slots
        let gDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: cols,
            height: rows,
            mipmapped: false
        )
        gDesc.usage = [.shaderRead]
        gDesc.storageMode = .shared
        guard rgbaBytes.count >= cols * rows * 4,
              let gridTex = dev.makeTexture(descriptor: gDesc) else {
            return nil
        }
        rgbaBytes.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            gridTex.replace(
                region: MTLRegionMake2D(0, 0, cols, rows),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: cols * 4
            )
        }

        if offscreenTex == nil || offscreenW != w || offscreenH != h {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: w,
                height: h,
                mipmapped: false
            )
            desc.usage = [.renderTarget]
            desc.storageMode = .shared
            offscreenTex = dev.makeTexture(descriptor: desc)
            offscreenW = w
            offscreenH = h
        }
        guard let outTex = offscreenTex,
              let cmd = queue.makeCommandBuffer() else { return nil }

        var uniforms = makeUniforms(
            viewWidth: CGFloat(w),
            viewHeight: CGFloat(h),
            cols: cols,
            rows: rows,
            boardBg: boardBg,
            pose: pose,
            time: time
        )

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = outTex
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store

        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return nil }
        enc.setRenderPipelineState(pso)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
        enc.setFragmentTexture(gridTex, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()

        cmd.commit()
        cmd.waitUntilCompleted()

        let bpr = w * 4
        var raw = [UInt8](repeating: 0, count: h * bpr)
        raw.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            outTex.getBytes(base, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }

        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: Data(raw) as CFData) else { return nil }
        return CGImage(
            width: w,
            height: h,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bpr,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
