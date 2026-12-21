import Foundation
import Metal
import MetalKit
import VideoToolbox
import CoreMedia
import CoreVideo
import SwiftUI
import UIKit
import GameController
import QuartzCore

enum VideoScaleMode: String, CaseIterable, Identifiable {
    case fit = "16:9 Chuẩn"
    case zoom = "Zoom nhẹ"
    case fill = "Tràn viền 14 Pro Max"
    var id: String { rawValue }
}

struct VideoFrameSnapshot {
    let pixelBuffer: CVPixelBuffer
    let width: Int
    let height: Int
    let scaleX: Float
    let scaleY: Float

    /// Maps an Apple Vision normalized rect (origin bottom-left, [0, 1]) into SwiftUI view coordinates,
    /// matching `nh_vertex` scaleX/scaleY across `.fit`, `.zoom`, and `.fill` scale modes.
    /// Returns `nil` when the mapped box lies outside the visible viewport.
    static func mapVisionRect(_ visionRect: CGRect, scaleX: Float, scaleY: Float, in viewSize: CGSize) -> CGRect? {
        guard viewSize.width > 1, viewSize.height > 1 else { return nil }
        let sx = CGFloat(max(0.05, scaleX))
        let sy = CGFloat(max(0.05, scaleY))
        let dispW = viewSize.width * sx
        let dispH = viewSize.height * sy
        let offX = (viewSize.width - dispW) * 0.5
        let offY = (viewSize.height - dispH) * 0.5

        let raw = CGRect(
            x: offX + visionRect.minX * dispW,
            y: offY + (1.0 - visionRect.maxY) * dispH,
            width: visionRect.width * dispW,
            height: visionRect.height * dispH
        )
        let viewport = CGRect(origin: .zero, size: viewSize)
        let clipped = raw.intersection(viewport)
        guard !clipped.isNull, clipped.width >= 12, clipped.height >= 8 else { return nil }
        return clipped
    }

    func mapVisionRect(_ visionRect: CGRect, in viewSize: CGSize) -> CGRect? {
        Self.mapVisionRect(visionRect, scaleX: scaleX, scaleY: scaleY, in: viewSize)
    }
}

final class VideoMetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private let frameLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    private var _isRenderingAllowed: Bool = true
    private var lastScaleX: Float = 1.0
    private var lastScaleY: Float = 1.0
    private var lastVideoWidth: Int = 1920
    private var lastVideoHeight: Int = 1080

    var scaleMode: VideoScaleMode = .fit
    var sharpness: Float = 0.35 // 0.0 ... 1.0 CAS sharpening for 14 Pro Max OLED

    var isRenderingAllowed: Bool {
        get {
            frameLock.lock()
            let v = _isRenderingAllowed
            frameLock.unlock()
            return v
        }
        set {
            frameLock.lock()
            _isRenderingAllowed = newValue
            frameLock.unlock()
        }
    }

    struct Uniforms {
        var scaleX: Float
        var scaleY: Float
        var sharpness: Float
        var texelW: Float
        var texelH: Float
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 pos [[position]];
        float2 uv;
    };

    struct Uniforms {
        float scaleX;
        float scaleY;
        float sharpness;
        float texelW;
        float texelH;
    };

    vertex VertexOut nh_vertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
        const float2 verts[4] = {
            float2(-1.0, -1.0), float2( 1.0, -1.0),
            float2(-1.0,  1.0), float2( 1.0,  1.0)
        };
        const float2 uvs[4] = {
            float2(0.0, 1.0), float2(1.0, 1.0),
            float2(0.0, 0.0), float2(1.0, 0.0)
        };
        VertexOut out;
        float2 p = verts[vid];
        out.pos = float4(p.x * u.scaleX, p.y * u.scaleY, 0.0, 1.0);
        out.uv = uvs[vid];
        return out;
    }

    inline float3 nv12ToRgb(float y, float2 cbcr) {
        // BT.709 video range
        float yv = max(0.0, (y - 16.0 / 255.0)) * 1.16438356;
        float cb = cbcr.x - 0.5;
        float cr = cbcr.y - 0.5;
        float r = yv + 1.79274107 * cr;
        float g = yv - 0.21324861 * cb - 0.53290933 * cr;
        float b = yv + 2.11240179 * cb;
        return saturate(float3(r, g, b));
    }

    fragment float4 nh_fragment(
        VertexOut in [[stage_in]],
        texture2d<float> texY [[texture(0)]],
        texture2d<float> texUV [[texture(1)]],
        constant Uniforms &u [[buffer(0)]]
    ) {
        constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
        float yC = texY.sample(s, in.uv).r;
        float2 uvC = texUV.sample(s, in.uv).rg;

        if (u.sharpness > 0.01) {
            float2 dx = float2(u.texelW, 0.0);
            float2 dy = float2(0.0, u.texelH);
            float yN = texY.sample(s, in.uv - dy).r;
            float yS = texY.sample(s, in.uv + dy).r;
            float yW = texY.sample(s, in.uv - dx).r;
            float yE = texY.sample(s, in.uv + dx).r;
            float mn = min(yC, min(min(yN, yS), min(yW, yE)));
            float mx = max(yC, max(max(yN, yS), max(yW, yE)));
            float avg = (yN + yS + yW + yE) * 0.25;
            float detail = yC - avg;
            // Adaptive clamp prevents ringing halos
            float amp = clamp(1.0 - (mx - mn) * 2.0, 0.2, 1.0);
            yC = clamp(yC + detail * (u.sharpness * 1.35 * amp), 0.0, 1.0);
        }
        return float4(nv12ToRgb(yC, uvC), 1.0);
    }
    """

    init?(mtkView: MTKView) {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let lib = try? dev.makeLibrary(source: Self.shaderSource, options: nil),
              let vf = lib.makeFunction(name: "nh_vertex"),
              let ff = lib.makeFunction(name: "nh_fragment") else {
            return nil
        }
        self.device = dev
        self.commandQueue = queue

        mtkView.device = dev
        mtkView.framebufferOnly = true
        mtkView.preferredFramesPerSecond = 120
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vf
        desc.fragmentFunction = ff
        desc.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
        guard let ps = try? dev.makeRenderPipelineState(descriptor: desc) else { return nil }
        self.pipelineState = ps

        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)
        self.textureCache = cache

        super.init()
        mtkView.delegate = self
    }

    func enqueue(pixelBuffer: CVPixelBuffer) {
        frameLock.lock()
        latestPixelBuffer = pixelBuffer
        frameLock.unlock()
    }

    func stopAndClear() {
        frameLock.lock()
        _isRenderingAllowed = false
        latestPixelBuffer = nil
        frameLock.unlock()
    }

    func snapshotLatestFrame() -> VideoFrameSnapshot? {
        frameLock.lock()
        defer { frameLock.unlock() }
        guard _isRenderingAllowed, let pb = latestPixelBuffer else { return nil }
        return VideoFrameSnapshot(
            pixelBuffer: pb,
            width: lastVideoWidth,
            height: lastVideoHeight,
            scaleX: lastScaleX,
            scaleY: lastScaleY
        )
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        frameLock.lock()
        let allowed = _isRenderingAllowed
        let pb = latestPixelBuffer
        frameLock.unlock()

        guard allowed,
              let pixelBuffer = pb,
              let cache = textureCache,
              let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = commandQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        let wY = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let hY = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let wUV = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1)
        let hUV = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)

        var cvTexY: CVMetalTexture?
        var cvTexUV: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, .r8Unorm, wY, hY, 0, &cvTexY)
        CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, .rg8Unorm, wUV, hUV, 1, &cvTexUV)

        guard let tY = cvTexY.flatMap(CVMetalTextureGetTexture),
              let tUV = cvTexUV.flatMap(CVMetalTextureGetTexture) else {
            enc.endEncoding()
            cmd.commit()
            return
        }

        let vw = max(1.0, Float(view.drawableSize.width))
        let vh = max(1.0, Float(view.drawableSize.height))
        let viewAspect = vw / vh
        let vidAspect = Float(wY) / max(1.0, Float(hY))

        var sx: Float = 1.0
        var sy: Float = 1.0
        switch scaleMode {
        case .fit:
            if viewAspect > vidAspect { sx = vidAspect / viewAspect }
            else { sy = viewAspect / vidAspect }
        case .zoom:
            if viewAspect > vidAspect { sx = min(1.0, (vidAspect / viewAspect) * 1.12); sy = 1.12 }
            else { sy = min(1.0, (viewAspect / vidAspect) * 1.12); sx = 1.12 }
        case .fill:
            if viewAspect > vidAspect { sy = viewAspect / vidAspect }
            else { sx = vidAspect / viewAspect }
        }

        frameLock.lock()
        lastScaleX = sx
        lastScaleY = sy
        lastVideoWidth = wY
        lastVideoHeight = hY
        frameLock.unlock()

        var uniforms = Uniforms(
            scaleX: sx,
            scaleY: sy,
            sharpness: sharpness,
            texelW: 1.0 / Float(max(1, wY)),
            texelH: 1.0 / Float(max(1, hY))
        )

        enc.setRenderPipelineState(pipelineState)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        enc.setFragmentTexture(tY, index: 0)
        enc.setFragmentTexture(tUV, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()

        cmd.present(drawable)
        cmd.commit()
    }
}

/// Hardware H.264 Annex-B VideoToolbox Decoder (zero-copy NV12 -> Metal) with background/foreground self-recovery
final class HardwareH264Decoder {
    private static let teardownQueue = DispatchQueue(label: "vn.namhung.ps4play.vt-teardown", qos: .userInitiated)
    private let decodeLock = NSLock()
    private let flagLock = NSLock()
    private var formatDesc: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    private var sps: Data?
    private var pps: Data?

    private var isBackgrounded: Bool = false
    private var needsRecreate: Bool = false
    private var waitingForIDR: Bool = false
    private var lastIDRReqAt: CFTimeInterval = 0

    var onFrame: ((CVPixelBuffer) -> Void)?
    var onNeedsIDR: (() -> Void)?

    deinit { invalidate() }

    func setBackgrounded(_ bg: Bool) {
        if bg {
            flagLock.lock()
            isBackgrounded = true
            flagLock.unlock()

            decodeLock.lock()
            if let s = session {
                VTDecompressionSessionInvalidate(s)
                session = nil
            }
            // Keep sps & pps so VideoToolbox rebuilds instantly when returning from Home
            decodeLock.unlock()
        } else {
            flagLock.lock()
            isBackgrounded = false
            needsRecreate = true
            waitingForIDR = true
            flagLock.unlock()
        }
    }

    func forceResetSession() {
        flagLock.lock()
        needsRecreate = true
        waitingForIDR = true
        flagLock.unlock()
    }

    func invalidate() {
        decodeLock.lock()
        let oldSession = session
        session = nil
        formatDesc = nil
        sps = nil
        pps = nil
        decodeLock.unlock()

        flagLock.lock()
        isBackgrounded = false
        needsRecreate = false
        waitingForIDR = false
        flagLock.unlock()

        if let s = oldSession {
            VTDecompressionSessionInvalidate(s)
        }
    }

    func invalidateAsync() {
        flagLock.lock()
        isBackgrounded = true
        needsRecreate = false
        waitingForIDR = false
        flagLock.unlock()

        Self.teardownQueue.async { [weak self] in
            guard let self = self else { return }
            self.decodeLock.lock()
            let oldSession = self.session
            self.session = nil
            self.formatDesc = nil
            self.sps = nil
            self.pps = nil
            self.decodeLock.unlock()

            if let s = oldSession {
                VTDecompressionSessionInvalidate(s)
            }
        }
    }

    private func triggerNeedsIDRThrottled() {
        let now = CACurrentMediaTime()
        flagLock.lock()
        let shouldFire = !isBackgrounded && (now - lastIDRReqAt) >= 0.25
        if shouldFire {
            lastIDRReqAt = now
        }
        flagLock.unlock()
        if shouldFire {
            onNeedsIDR?()
        }
    }

    func decodeAnnexB(_ ptr: UnsafePointer<UInt8>, count: Int) {
        var nalus: [(offset: Int, length: Int, type: UInt8)] = []
        var i = 0
        while i + 3 < count {
            var scLen = 0
            if ptr[i] == 0 && ptr[i + 1] == 0 {
                if ptr[i + 2] == 1 { scLen = 3 }
                else if i + 3 < count && ptr[i + 2] == 0 && ptr[i + 3] == 1 { scLen = 4 }
            }
            if scLen > 0 {
                let start = i + scLen
                var end = start
                while end + 3 < count {
                    if ptr[end] == 0 && ptr[end + 1] == 0 &&
                        (ptr[end + 2] == 1 || (ptr[end + 2] == 0 && ptr[end + 3] == 1)) {
                        break
                    }
                    end += 1
                }
                if end + 3 >= count { end = count }
                if start < end {
                    let nType = ptr[start] & 0x1F
                    nalus.append((start, end - start, nType))
                }
                i = end
            } else {
                i += 1
            }
        }

        var hasIDR = false
        var spsData: Data?
        var ppsData: Data?
        var avccData = Data()
        for n in nalus {
            if n.type == 7 {
                spsData = Data(bytes: ptr.advanced(by: n.offset), count: n.length)
            } else if n.type == 8 {
                ppsData = Data(bytes: ptr.advanced(by: n.offset), count: n.length)
            } else if n.type == 1 || n.type == 5 {
                if n.type == 5 { hasIDR = true }
                var bigLen = UInt32(n.length).bigEndian
                withUnsafeBytes(of: &bigLen) { avccData.append(contentsOf: $0) }
                avccData.append(ptr.advanced(by: n.offset), count: n.length)
            }
        }

        decodeLock.lock()

        var paramsChanged = false
        if let sNew = spsData, sNew != sps {
            sps = sNew
            paramsChanged = true
        }
        if let pNew = ppsData, pNew != pps {
            pps = pNew
            paramsChanged = true
        }

        flagLock.lock()
        let bg = isBackgrounded
        let shouldRecreate = needsRecreate
        let needIDR = waitingForIDR
        flagLock.unlock()

        if bg {
            decodeLock.unlock()
            return
        }

        if paramsChanged || session == nil || shouldRecreate {
            createSessionIfReadyLocked()
            flagLock.lock()
            needsRecreate = false
            flagLock.unlock()
        }

        if needIDR {
            if hasIDR {
                flagLock.lock()
                waitingForIDR = false
                flagLock.unlock()
            } else {
                decodeLock.unlock()
                triggerNeedsIDRThrottled()
                return
            }
        }

        guard !avccData.isEmpty, let sess = session, let fmt = formatDesc else {
            decodeLock.unlock()
            return
        }

        var blockBuf: CMBlockBuffer?
        let status = avccData.withUnsafeBytes { rawBuf -> OSStatus in
            guard let base = rawBuf.baseAddress else { return -1 }
            var b: CMBlockBuffer?
            let st1 = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: avccData.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: avccData.count,
                flags: 0,
                blockBufferOut: &b
            )
            guard st1 == kCMBlockBufferNoErr, let bb = b else { return st1 }
            let st2 = CMBlockBufferReplaceDataBytes(with: base, blockBuffer: bb, offsetIntoDestination: 0, dataLength: avccData.count)
            blockBuf = bb
            return st2
        }
        guard status == noErr, let bb = blockBuf else {
            decodeLock.unlock()
            return
        }

        var sampleBuf: CMSampleBuffer?
        var sampleSize = avccData.count
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        let sStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: bb,
            formatDescription: fmt,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuf
        )
        guard sStatus == noErr, let sb = sampleBuf else {
            decodeLock.unlock()
            return
        }

        var infoFlags = VTDecodeInfoFlags()
        let decodeFlags: VTDecodeFrameFlags = [._EnableAsynchronousDecompression, ._1xRealTimePlayback]
        let vtErr = VTDecompressionSessionDecodeFrame(sess, sampleBuffer: sb, flags: decodeFlags, frameRefcon: nil, infoFlagsOut: &infoFlags)
        if vtErr != noErr {
            if let s = session {
                VTDecompressionSessionInvalidate(s)
                session = nil
            }
            flagLock.lock()
            needsRecreate = true
            waitingForIDR = true
            flagLock.unlock()
            decodeLock.unlock()
            triggerNeedsIDRThrottled()
            return
        }
        decodeLock.unlock()
    }

    private func createSessionIfReadyLocked() {
        guard let sps = sps, let pps = pps else { return }
        if let old = session {
            VTDecompressionSessionInvalidate(old)
            session = nil
        }

        var fmt: CMVideoFormatDescription?
        let st = sps.withUnsafeBytes { spsPtr in
            pps.withUnsafeBytes { ppsPtr in
                let ptrs: [UnsafePointer<UInt8>] = [
                    spsPtr.bindMemory(to: UInt8.self).baseAddress!,
                    ppsPtr.bindMemory(to: UInt8.self).baseAddress!
                ]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: ptrs,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &fmt
                )
            }
        }
        guard st == noErr, let validFmt = fmt else { return }
        self.formatDesc = validFmt

        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]

        var callbackRecord = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { refcon, _, status, _, imageBuffer, _, _ in
                guard let refcon = refcon else { return }
                let me = Unmanaged<HardwareH264Decoder>.fromOpaque(refcon).takeUnretainedValue()
                if status == noErr, let ib = imageBuffer {
                    me.onFrame?(ib)
                } else if status == kVTInvalidSessionErr || status == kVTVideoDecoderMalfunctionErr {
                    me.flagLock.lock()
                    me.needsRecreate = true
                    me.waitingForIDR = true
                    me.flagLock.unlock()
                    me.triggerNeedsIDRThrottled()
                }
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )

        var newSess: VTDecompressionSession?
        let vs = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: validFmt,
            decoderSpecification: nil,
            imageBufferAttributes: attrs as CFDictionary,
            outputCallback: &callbackRecord,
            decompressionSessionOut: &newSess
        )
        if vs == noErr, let s = newSess {
            VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            self.session = s
        }
    }
}

final class MetalStreamViewController: GCEventViewController {
    let mtkView = MTKView()

    override func viewDidLoad() {
        super.viewDidLoad()
        controllerUserInteractionEnabled = false
        view.backgroundColor = .black

        mtkView.translatesAutoresizingMaskIntoConstraints = false
        mtkView.backgroundColor = .black
        mtkView.isPaused = false
        mtkView.enableSetNeedsDisplay = false
        view.addSubview(mtkView)
        NSLayoutConstraint.activate([
            mtkView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mtkView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mtkView.topAnchor.constraint(equalTo: view.topAnchor),
            mtkView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        controllerUserInteractionEnabled = false
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var prefersStatusBarHidden: Bool { true }
}

struct MetalVideoView: UIViewControllerRepresentable {
    let coordinatorBox: MetalViewBox
    let scaleMode: VideoScaleMode
    let sharpness: Float

    func makeUIViewController(context: Context) -> MetalStreamViewController {
        let vc = MetalStreamViewController()
        let renderer = VideoMetalRenderer(mtkView: vc.mtkView)
        renderer?.scaleMode = scaleMode
        renderer?.sharpness = sharpness
        coordinatorBox.renderer = renderer
        coordinatorBox.mtkView = vc.mtkView
        coordinatorBox.hostVC = vc
        return vc
    }

    func updateUIViewController(_ uiViewController: MetalStreamViewController, context: Context) {
        uiViewController.controllerUserInteractionEnabled = false
        coordinatorBox.renderer?.scaleMode = scaleMode
        coordinatorBox.renderer?.sharpness = sharpness
    }
}

final class MetalViewBox {
    var renderer: VideoMetalRenderer?
    weak var mtkView: MTKView?
    weak var hostVC: MetalStreamViewController?

    func setBackgrounded(_ bg: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if bg {
                self.renderer?.isRenderingAllowed = false
                self.mtkView?.isPaused = true
            } else {
                self.renderer?.isRenderingAllowed = true
                self.mtkView?.isPaused = false
                self.hostVC?.controllerUserInteractionEnabled = false
            }
        }
    }

    func pauseAndClear() {
        renderer?.stopAndClear()
        if Thread.isMainThread {
            mtkView?.isPaused = true
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.mtkView?.isPaused = true
            }
        }
    }
}
