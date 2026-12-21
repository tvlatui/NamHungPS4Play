import SwiftUI
import UIKit

enum PadZone: Hashable {
    case l2, l1, r1, r2
    case dpadUp, dpadDown, dpadLeft, dpadRight
    case triangle, square, circle, cross
    case share, touchpadLeft, touchpadCenter, touchpadRight, options
}

private struct PadLayout: Equatable {
    let size: CGSize
    let compact: Bool

    let l2Rect: CGRect
    let l1Rect: CGRect
    let r1Rect: CGRect
    let r2Rect: CGRect

    let dpadCenter: CGPoint
    let dpadBtnSize: CGFloat
    let dpadOffset: CGFloat
    let dpadRadius: CGFloat
    let dpadOuterR: CGFloat

    let dpadUpRect: CGRect
    let dpadDownRect: CGRect
    let dpadLeftRect: CGRect
    let dpadRightRect: CGRect

    let faceCenter: CGPoint
    let faceBtnSize: CGFloat
    let faceOffset: CGFloat
    let faceRadius: CGFloat
    let faceOuterR: CGFloat

    let triangleCenter: CGPoint
    let squareCenter: CGPoint
    let circleCenter: CGPoint
    let crossCenter: CGPoint

    let shareRect: CGRect
    let touchpadRect: CGRect
    let optRect: CGRect

    private let leftShoulderHitRect: CGRect
    private let rightShoulderHitRect: CGRect
    private let shareHitRect: CGRect
    private let touchpadHitRect: CGRect
    private let optHitRect: CGRect
    private let directFaceHitR: CGFloat

    init(size: CGSize, safeLeft: CGFloat, safeRight: CGFloat) {
        self.size = size
        let compact = size.width < 750
        self.compact = compact

        let sideL = max(20, min(46, safeLeft * 0.72))
        let sideR = max(20, min(46, safeRight * 0.72))

        // 1. Shoulders (L2, L1, R1, R2) — kept strictly below Top-Left PS / Top-Right Disconnect bar (y >= 54)
        let shoulderY: CGFloat = compact ? 58 : 64
        let shoulderW: CGFloat = compact ? 82 : 96
        let innerShoulderW: CGFloat = shoulderW - 4
        let shoulderH: CGFloat = compact ? 48 : 54
        let shoulderGap: CGFloat = 12

        let l2 = CGRect(x: sideL, y: shoulderY, width: shoulderW, height: shoulderH)
        let l1 = CGRect(x: l2.maxX + shoulderGap, y: shoulderY, width: innerShoulderW, height: shoulderH)
        let r2 = CGRect(x: size.width - sideR - shoulderW, y: shoulderY, width: shoulderW, height: shoulderH)
        let r1 = CGRect(x: r2.minX - shoulderGap - innerShoulderW, y: shoulderY, width: innerShoulderW, height: shoulderH)

        self.l2Rect = l2
        self.l1Rect = l1
        self.r1Rect = r1
        self.r2Rect = r2

        self.leftShoulderHitRect = CGRect(
            x: l2.minX - 14,
            y: l2.minY - 8,
            width: l1.maxX - l2.minX + 28,
            height: shoulderH + 22
        )
        self.rightShoulderHitRect = CGRect(
            x: r1.minX - 14,
            y: r1.minY - 8,
            width: r2.maxX - r1.minX + 28,
            height: shoulderH + 22
        )

        // 2. D-Pad Cluster (Bottom-Left)
        let dpBtn: CGFloat = compact ? 58 : 64
        let dpOff: CGFloat = compact ? 53 : 60
        let dpRad: CGFloat = compact ? 92 : 100
        let dpCenter = CGPoint(x: sideL + dpRad, y: max(shoulderY + shoulderH + 20 + dpRad, size.height - 16 - dpRad))

        self.dpadBtnSize = dpBtn
        self.dpadOffset = dpOff
        self.dpadRadius = dpRad
        self.dpadOuterR = compact ? 110 : 122
        self.dpadCenter = dpCenter

        self.dpadUpRect = Self.centeredRect(center: CGPoint(x: dpCenter.x, y: dpCenter.y - dpOff), size: dpBtn)
        self.dpadDownRect = Self.centeredRect(center: CGPoint(x: dpCenter.x, y: dpCenter.y + dpOff), size: dpBtn)
        self.dpadLeftRect = Self.centeredRect(center: CGPoint(x: dpCenter.x - dpOff, y: dpCenter.y), size: dpBtn)
        self.dpadRightRect = Self.centeredRect(center: CGPoint(x: dpCenter.x + dpOff, y: dpCenter.y), size: dpBtn)

        // 3. PS4 Face Diamond (Bottom-Right)
        let fBtn: CGFloat = compact ? 60 : 68
        let fOff: CGFloat = compact ? 55 : 63
        let fRad: CGFloat = compact ? 95 : 104
        let fCenter = CGPoint(x: size.width - sideR - fRad, y: max(shoulderY + shoulderH + 20 + fRad, size.height - 14 - fRad))

        self.faceBtnSize = fBtn
        self.faceOffset = fOff
        self.faceRadius = fRad
        self.faceOuterR = compact ? 114 : 126
        self.faceCenter = fCenter
        self.directFaceHitR = compact ? 41 : 46

        self.triangleCenter = CGPoint(x: fCenter.x, y: fCenter.y - fOff)
        self.crossCenter = CGPoint(x: fCenter.x, y: fCenter.y + fOff)
        self.squareCenter = CGPoint(x: fCenter.x - fOff, y: fCenter.y)
        self.circleCenter = CGPoint(x: fCenter.x + fOff, y: fCenter.y)

        // 4. Bottom-Center System Bar (SHARE · TOUCHPAD · OPT; PS button moved to Top-Left HUD)
        let sysH: CGFloat = compact ? 42 : 46
        let shareW: CGFloat = compact ? 62 : 76
        let tpW: CGFloat = compact ? 94 : 122
        let optW: CGFloat = compact ? 62 : 76
        let sysGap: CGFloat = compact ? 8 : 12
        let totalSysW = shareW + sysGap + tpW + sysGap + optW
        let centerMidX = (dpCenter.x + dpRad + fCenter.x - fRad) * 0.5
        let sysX = centerMidX - totalSysW * 0.5
        let sysY = size.height - 18 - sysH

        let sRect = CGRect(x: sysX, y: sysY, width: shareW, height: sysH)
        let tpRect = CGRect(x: sRect.maxX + sysGap, y: sysY, width: tpW, height: sysH)
        let oRect = CGRect(x: tpRect.maxX + sysGap, y: sysY, width: optW, height: sysH)

        self.shareRect = sRect
        self.touchpadRect = tpRect
        self.optRect = oRect

        let dxPad = min(4.0, sysGap * 0.45)
        self.shareHitRect = sRect.insetBy(dx: -dxPad, dy: -12)
        self.touchpadHitRect = tpRect.insetBy(dx: -dxPad, dy: -12)
        self.optHitRect = oRect.insetBy(dx: -dxPad, dy: -12)
    }

    private static func centeredRect(center: CGPoint, size: CGFloat) -> CGRect {
        CGRect(x: center.x - size * 0.5, y: center.y - size * 0.5, width: size, height: size)
    }

    func capturesTouch(at p: CGPoint) -> Bool {
        if leftShoulderHitRect.contains(p) || rightShoulderHitRect.contains(p) {
            return true
        }
        if hypot(p.x - dpadCenter.x, p.y - dpadCenter.y) <= dpadOuterR {
            return true
        }
        if hypot(p.x - faceCenter.x, p.y - faceCenter.y) <= faceOuterR {
            return true
        }
        if shareHitRect.contains(p) || touchpadHitRect.contains(p) || optHitRect.contains(p) {
            return true
        }
        return false
    }

    func zones(at p: CGPoint) -> Set<PadZone> {
        // Shoulders (split seamlessly at midpoint so gap between L2/L1 and R1/R2 still registers)
        if leftShoulderHitRect.contains(p) {
            let splitX = (l2Rect.maxX + l1Rect.minX) * 0.5
            return [p.x < splitX ? .l2 : .l1]
        }
        if rightShoulderHitRect.contains(p) {
            let splitX = (r1Rect.maxX + r2Rect.minX) * 0.5
            return [p.x < splitX ? .r1 : .r2]
        }

        // D-Pad (8-way angle cones for sliding or cardinal tapping)
        let dpadDist = hypot(p.x - dpadCenter.x, p.y - dpadCenter.y)
        if dpadDist <= dpadOuterR {
            guard dpadDist >= 10 else { return [] }
            let deg = atan2(p.y - dpadCenter.y, p.x - dpadCenter.x) * 180.0 / .pi
            if deg >= -27.5 && deg < 27.5 {
                return [.dpadRight]
            } else if deg >= 27.5 && deg < 62.5 {
                return [.dpadRight, .dpadDown]
            } else if deg >= 62.5 && deg < 117.5 {
                return [.dpadDown]
            } else if deg >= 117.5 && deg < 152.5 {
                return [.dpadDown, .dpadLeft]
            } else if deg >= 152.5 || deg < -152.5 {
                return [.dpadLeft]
            } else if deg >= -152.5 && deg < -117.5 {
                return [.dpadLeft, .dpadUp]
            } else if deg >= -117.5 && deg < -62.5 {
                return [.dpadUp]
            } else {
                return [.dpadUp, .dpadRight]
            }
        }

        // Face Diamond (multi-button chord capture within expanded radius + Voronoi fallback)
        let faceDist = hypot(p.x - faceCenter.x, p.y - faceCenter.y)
        if faceDist <= faceOuterR {
            let candidates: [(PadZone, CGPoint)] = [
                (.triangle, triangleCenter),
                (.square, squareCenter),
                (.circle, circleCenter),
                (.cross, crossCenter)
            ]
            var matched = Set<PadZone>()
            var closestZone: PadZone = .cross
            var minDist = CGFloat.greatestFiniteMagnitude

            for (zone, center) in candidates {
                let dist = hypot(p.x - center.x, p.y - center.y)
                if dist <= directFaceHitR {
                    matched.insert(zone)
                }
                if dist < minDist {
                    minDist = dist
                    closestZone = zone
                }
            }
            if !matched.isEmpty {
                return matched
            }
            if faceDist >= 9 {
                return [closestZone]
            }
            return []
        }

        // Bottom-center system buttons
        if shareHitRect.contains(p) {
            return [.share]
        }
        if touchpadHitRect.contains(p) {
            let third = touchpadRect.width / 3.0
            if p.x < touchpadRect.minX + third {
                return [.touchpadLeft]
            } else if p.x > touchpadRect.maxX - third {
                return [.touchpadRight]
            } else {
                return [.touchpadCenter]
            }
        }
        if optHitRect.contains(p) {
            return [.options]
        }

        return []
    }
}

struct TouchOverlayView: View {
    @ObservedObject var session: RemotePlaySession
    @State private var pressedZones: Set<PadZone> = []

    private static let triColor = Color(red: 0.22, green: 1.0, blue: 0.53)
    private static let sqColor  = Color(red: 1.0, green: 0.35, blue: 0.78)
    private static let cirColor = Color(red: 1.0, green: 0.25, blue: 0.38)
    private static let crsColor = Color(red: 0.0, green: 0.94, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            let layout = PadLayout(
                size: geo.size,
                safeLeft: geo.safeAreaInsets.leading,
                safeRight: geo.safeAreaInsets.trailing
            )

            ZStack {
                // UIKit multi-touch hit engine (always below top bar in StreamView)
                MultiTouchPadCaptureRepresentable(
                    layout: layout,
                    session: session,
                    onZonesChanged: { newZones in
                        if pressedZones != newZones {
                            pressedZones = newZones
                        }
                    }
                )

                // Pure non-interactive visual rendering aligned 1:1 with PadLayout
                ZStack(alignment: .topLeading) {
                    // Top Shoulders
                    shoulderVisual("L2", rect: layout.l2Rect, active: pressedZones.contains(.l2), accent: CyberTheme.yellow)
                    shoulderVisual("L1", rect: layout.l1Rect, active: pressedZones.contains(.l1), accent: CyberTheme.cyan)
                    shoulderVisual("R1", rect: layout.r1Rect, active: pressedZones.contains(.r1), accent: CyberTheme.cyan)
                    shoulderVisual("R2", rect: layout.r2Rect, active: pressedZones.contains(.r2), accent: CyberTheme.yellow)

                    // D-Pad Guide Ring + 4 Directional Pads
                    Circle()
                        .fill(Color.black.opacity(0.24))
                        .overlay(Circle().stroke(CyberTheme.cyan.opacity(0.18), lineWidth: 1))
                        .frame(width: layout.dpadRadius * 2, height: layout.dpadRadius * 2)
                        .position(layout.dpadCenter)

                    Circle()
                        .fill(CyberTheme.cyan.opacity(0.22))
                        .frame(width: 12, height: 12)
                        .position(layout.dpadCenter)

                    dpadVisual("▲", rect: layout.dpadUpRect, active: pressedZones.contains(.dpadUp))
                    dpadVisual("▼", rect: layout.dpadDownRect, active: pressedZones.contains(.dpadDown))
                    dpadVisual("◀", rect: layout.dpadLeftRect, active: pressedZones.contains(.dpadLeft))
                    dpadVisual("▶", rect: layout.dpadRightRect, active: pressedZones.contains(.dpadRight))

                    // Face Buttons Guide Ring + 4 PlayStation Symbols
                    Circle()
                        .fill(Color.black.opacity(0.24))
                        .overlay(Circle().stroke(CyberTheme.magenta.opacity(0.18), lineWidth: 1))
                        .frame(width: layout.faceRadius * 2, height: layout.faceRadius * 2)
                        .position(layout.faceCenter)

                    faceVisual("△", center: layout.triangleCenter, size: layout.faceBtnSize, active: pressedZones.contains(.triangle), color: Self.triColor)
                    faceVisual("□", center: layout.squareCenter, size: layout.faceBtnSize, active: pressedZones.contains(.square), color: Self.sqColor)
                    faceVisual("◯", center: layout.circleCenter, size: layout.faceBtnSize, active: pressedZones.contains(.circle), color: Self.cirColor)
                    faceVisual("✕", center: layout.crossCenter, size: layout.faceBtnSize, active: pressedZones.contains(.cross), color: Self.crsColor)

                    // Bottom-Center System Bar
                    systemPillVisual("SHARE", rect: layout.shareRect, active: pressedZones.contains(.share), accent: CyberTheme.cyan)
                    touchpadVisual(rect: layout.touchpadRect)
                    systemPillVisual("OPT", rect: layout.optRect, active: pressedZones.contains(.options), accent: CyberTheme.cyan)
                }
                .opacity(0.82)
                .allowsHitTesting(false)
            }
        }
        .onDisappear {
            pressedZones = []
            session.resetTouchInput()
        }
    }

    @ViewBuilder
    private func shoulderVisual(_ title: String, rect: CGRect, active: Bool, accent: Color) -> some View {
        Text(title)
            .font(.system(size: 14.5, weight: .black, design: .monospaced))
            .foregroundStyle(active ? CyberTheme.bg : .white)
            .frame(width: rect.width, height: rect.height)
            .background(
                CyberChamferShape(cut: 10)
                    .fill(active ? accent.opacity(0.92) : CyberTheme.cardBg.opacity(0.68))
            )
            .overlay(
                CyberChamferShape(cut: 10)
                    .stroke(active ? Color.white : accent.opacity(0.55), lineWidth: active ? 1.8 : 1.3)
            )
            .shadow(color: active ? accent.opacity(0.65) : .clear, radius: 10)
            .scaleEffect(active ? 0.94 : 1.0)
            .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private func dpadVisual(_ symbol: String, rect: CGRect, active: Bool) -> some View {
        Text(symbol)
            .font(.system(size: 21, weight: .black))
            .foregroundStyle(active ? CyberTheme.bg : .white)
            .frame(width: rect.width, height: rect.height)
            .background(
                CyberChamferShape(cut: 12)
                    .fill(active ? CyberTheme.cyan.opacity(0.92) : Color(white: 0.12).opacity(0.72))
            )
            .overlay(
                CyberChamferShape(cut: 12)
                    .stroke(active ? Color.white : CyberTheme.cyan.opacity(0.45), lineWidth: active ? 1.8 : 1.3)
            )
            .shadow(color: active ? CyberTheme.cyan.opacity(0.65) : .clear, radius: 10)
            .scaleEffect(active ? 0.92 : 1.0)
            .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private func faceVisual(_ symbol: String, center: CGPoint, size: CGFloat, active: Bool, color: Color) -> some View {
        Text(symbol)
            .font(.system(size: 24, weight: .black))
            .foregroundStyle(active ? .white : color)
            .frame(width: size, height: size)
            .background(
                Circle()
                    .fill(active ? color.opacity(0.85) : Color(white: 0.11).opacity(0.74))
            )
            .overlay(
                Circle()
                    .stroke(active ? Color.white : color.opacity(0.65), lineWidth: active ? 2.0 : 1.5)
            )
            .shadow(color: active ? color.opacity(0.75) : color.opacity(0.22), radius: active ? 12 : 4)
            .scaleEffect(active ? 0.92 : 1.0)
            .position(center)
    }

    @ViewBuilder
    private func systemPillVisual(_ title: String, rect: CGRect, active: Bool, accent: Color) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .black, design: .monospaced))
            .foregroundStyle(active ? CyberTheme.bg : .white)
            .frame(width: rect.width, height: rect.height)
            .background(
                CyberChamferShape(cut: 8)
                    .fill(active ? accent.opacity(0.9) : CyberTheme.cardBg.opacity(0.70))
            )
            .overlay(
                CyberChamferShape(cut: 8)
                    .stroke(active ? Color.white : Color.white.opacity(0.35), lineWidth: active ? 1.6 : 1.2)
            )
            .scaleEffect(active ? 0.94 : 1.0)
            .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private func touchpadVisual(rect: CGRect) -> some View {
        let left = pressedZones.contains(.touchpadLeft)
        let mid = pressedZones.contains(.touchpadCenter)
        let right = pressedZones.contains(.touchpadRight)
        let anyTP = left || mid || right

        ZStack {
            CyberChamferShape(cut: 9)
                .fill(anyTP ? CyberTheme.magenta.opacity(0.32) : CyberTheme.cardBg.opacity(0.72))
            HStack(spacing: 0) {
                Rectangle().fill(left ? CyberTheme.magenta.opacity(0.45) : Color.clear)
                Rectangle().fill(mid ? CyberTheme.magenta.opacity(0.45) : Color.clear)
                Rectangle().fill(right ? CyberTheme.magenta.opacity(0.45) : Color.clear)
            }
            .clipShape(CyberChamferShape(cut: 9))

            Text("TOUCHPAD")
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
        }
        .frame(width: rect.width, height: rect.height)
        .overlay(
            CyberChamferShape(cut: 9)
                .stroke(anyTP ? CyberTheme.magenta : Color.white.opacity(0.38), lineWidth: anyTP ? 1.7 : 1.2)
        )
        .shadow(color: anyTP ? CyberTheme.magenta.opacity(0.55) : .clear, radius: 8)
        .scaleEffect(anyTP ? 0.95 : 1.0)
        .position(x: rect.midX, y: rect.midY)
    }
}

// MARK: - UIKit Multi-Touch Capture Layer (Zero Dead Gaps + Simultaneous Presses)
private struct MultiTouchPadCaptureRepresentable: UIViewRepresentable {
    let layout: PadLayout
    let session: RemotePlaySession
    let onZonesChanged: (Set<PadZone>) -> Void

    func makeUIView(context: Context) -> MultiTouchPadCaptureView {
        let view = MultiTouchPadCaptureView()
        view.layout = layout
        view.session = session
        view.onZonesChanged = onZonesChanged
        return view
    }

    func updateUIView(_ uiView: MultiTouchPadCaptureView, context: Context) {
        uiView.layout = layout
        uiView.session = session
        uiView.onZonesChanged = onZonesChanged
    }

    static func dismantleUIView(_ uiView: MultiTouchPadCaptureView, coordinator: ()) {
        uiView.clearAllTouches()
    }
}

private final class MultiTouchPadCaptureView: UIView {
    var layout: PadLayout = PadLayout(size: .zero, safeLeft: 0, safeRight: 0)
    weak var session: RemotePlaySession?
    var onZonesChanged: ((Set<PadZone>) -> Void)?

    private var touchesMap: [ObjectIdentifier: CGPoint] = [:]
    private var activeZones: Set<PadZone> = []
    private let haptic = UIImpactFeedbackGenerator(style: .rigid)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        haptic.prepare()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            clearAllTouches(notifyState: false)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        layout.capturesTouch(at: point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            touchesMap[ObjectIdentifier(t)] = t.location(in: self)
        }
        recompute()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            touchesMap[ObjectIdentifier(t)] = t.location(in: self)
        }
        recompute()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            touchesMap.removeValue(forKey: ObjectIdentifier(t))
        }
        recompute()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            touchesMap.removeValue(forKey: ObjectIdentifier(t))
        }
        recompute()
    }

    func clearAllTouches(notifyState: Bool = false) {
        touchesMap.removeAll()
        activeZones = []
        session?.resetTouchInput()
        if notifyState {
            onZonesChanged?([])
        }
    }

    private func recompute() {
        var nextZones = Set<PadZone>()
        for pt in touchesMap.values {
            nextZones.formUnion(layout.zones(at: pt))
        }

        let newlyPressed = nextZones.subtracting(activeZones)
        if !newlyPressed.isEmpty {
            haptic.impactOccurred(intensity: 0.75)
            haptic.prepare()
        }

        applyToSession(nextZones)

        if nextZones != activeZones {
            activeZones = nextZones
            onZonesChanged?(nextZones)
        }
    }

    private func applyToSession(_ zones: Set<PadZone>) {
        guard let session else { return }
        var mask: UInt32 = 0
        if zones.contains(.dpadUp)    { mask |= GamepadManager.Bit.dpadUp.rawValue }
        if zones.contains(.dpadDown)  { mask |= GamepadManager.Bit.dpadDown.rawValue }
        if zones.contains(.dpadLeft)  { mask |= GamepadManager.Bit.dpadLeft.rawValue }
        if zones.contains(.dpadRight) { mask |= GamepadManager.Bit.dpadRight.rawValue }

        if zones.contains(.triangle)  { mask |= GamepadManager.Bit.triangle.rawValue }
        if zones.contains(.square)    { mask |= GamepadManager.Bit.square.rawValue }
        if zones.contains(.circle)    { mask |= GamepadManager.Bit.circle.rawValue }
        if zones.contains(.cross)     { mask |= GamepadManager.Bit.cross.rawValue }

        if zones.contains(.l1)        { mask |= GamepadManager.Bit.l1.rawValue }
        if zones.contains(.r1)        { mask |= GamepadManager.Bit.r1.rawValue }
        if zones.contains(.share)     { mask |= GamepadManager.Bit.share.rawValue }
        if zones.contains(.options)   { mask |= GamepadManager.Bit.options.rawValue }

        var touchAct = false
        var tx: UInt16 = 960
        if zones.contains(.touchpadLeft) {
            mask |= GamepadManager.Bit.touchpad.rawValue
            touchAct = true
            tx = 420
        } else if zones.contains(.touchpadRight) {
            mask |= GamepadManager.Bit.touchpad.rawValue
            touchAct = true
            tx = 1500
        } else if zones.contains(.touchpadCenter) {
            mask |= GamepadManager.Bit.touchpad.rawValue
            touchAct = true
            tx = 960
        }

        session.touchInput.buttons = mask
        session.touchInput.l2 = zones.contains(.l2) ? 255 : 0
        session.touchInput.r2 = zones.contains(.r2) ? 255 : 0
        session.touchInput.touchActive = touchAct
        session.touchInput.tx = tx
        session.touchInput.ty = 470
    }
}
