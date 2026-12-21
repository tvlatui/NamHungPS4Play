import SwiftUI
import UIKit

struct StreamView: View {
    @ObservedObject var session: RemotePlaySession
    @State private var hudVisible: Bool = true
    @State private var hideTask: DispatchWorkItem?
    @State private var layoutToast: String? = nil
    @State private var toastHideTask: DispatchWorkItem?
    @State private var showDisconnectConfirm: Bool = false

    private func revealHud() {
        withAnimation(.easeOut(duration: 0.2)) { hudVisible = true }
        hideTask?.cancel()
        let task = DispatchWorkItem {
            withAnimation(.easeIn(duration: 0.25)) { hudVisible = false }
        }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: task)
    }

    private func showNotice(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { layoutToast = text }
        toastHideTask?.cancel()
        let task = DispatchWorkItem {
            withAnimation(.easeIn(duration: 0.2)) { layoutToast = nil }
        }
        toastHideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: task)
    }

    private func cycleScale() {
        let all = VideoScaleMode.allCases
        if let idx = all.firstIndex(of: session.scaleMode) {
            session.scaleMode = all[(idx + 1) % all.count]
        }
        revealHud()
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            MetalVideoView(
                coordinatorBox: session.metalBox,
                scaleMode: session.scaleMode,
                sharpness: session.sharpness
            )
            .ignoresSafeArea()

            if session.showTouchOverlay {
                TouchOverlayView(session: session)
                    .ignoresSafeArea()
            }

            // Live Vietnamese subtitle overlay (hit-transparent so touch controls & gameplay never block)
            SubtitleOverlayView(
                translator: session.translator,
                showTouchOverlay: session.showTouchOverlay
            )
            .ignoresSafeArea()

            // One-tap full-screen translated overlay (aligned to Metal scaleX/scaleY)
            ScreenTranslateOverlayView(
                translator: session.translator,
                metalBox: session.metalBox,
                shortcutBadge: session.screenTranslateShortcut.badgeText
            )
            .ignoresSafeArea()

            // Tap top bar region to reveal floating HUD
            VStack {
                Color.clear
                    .frame(height: 48)
                    .contentShape(Rectangle())
                    .onTapGesture { revealHud() }
                Spacer()
            }

            // Top overlay: Top-Left [PS] + [SUB][DỊCH] + auto-hiding HUD capsule in middle + Top-Right [Disconnect]
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    PSFloatingButton(hudVisible: hudVisible) { held in
                        session.setPSButtonHeld(held)
                    }

                    if session.isConnected {
                        TranslateFloatingButtons(
                            translator: session.translator,
                            metalBox: session.metalBox,
                            hudVisible: hudVisible
                        )
                    }

                    if hudVisible {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(session.isConnected ? Color.green : Color.orange)
                                    .frame(width: 8, height: 8)
                                Text("\(session.profile.height)p • \(session.liveFps) FPS • \(String(format: "%.1f", session.liveMbps)) Mbps")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                if let pad = session.gamepad.connectedName {
                                    Text("• 🎮 \(pad)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.cyan)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            Group {
                                hudChip("⇄ ABXY") {
                                    session.vaderPS4Layout.toggle()
                                    showNotice(session.vaderPS4Layout ? "Nút: Chuẩn PS4 Vader (A=✕, B=◯, X=□, Y=△)" : "Nút: Đảo AB/XY (B=✕, A=◯, Y=□, X=△)")
                                    revealHud()
                                }
                                hudChip("TP") { session.pulseTouchpad(x: 960); revealHud() }
                                hudChip("TP◀") { session.pulseTouchpad(x: 420); revealHud() }
                                hudChip("TP▶") { session.pulseTouchpad(x: 1500); revealHud() }
                                hudChip("⛶") { cycleScale() }
                                hudChip("🎮") { session.showTouchOverlay.toggle(); revealHud() }
                                hudChip("⟳") { session.requestIDR(); revealHud() }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial.opacity(0.85))
                        .clipShape(Capsule())
                        .transition(.opacity)
                    } else {
                        Spacer()
                    }

                    DisconnectFloatingButton(hudVisible: hudVisible) {
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                        session.resetTouchInput()
                        withAnimation(.easeOut(duration: 0.16)) {
                            showDisconnectConfirm = true
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                if let notice = layoutToast {
                    Text(notice)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Capsule())
                }

                TranslateToastView(translator: session.translator)

                Spacer()
            }

            if !session.isConnected {
                VStack(spacing: 12) {
                    Text("// HUNG.NEXUS · PS4 LINK")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(CyberTheme.yellow)
                    ProgressView()
                        .tint(CyberTheme.cyan)
                        .scaleEffect(1.3)
                    Text(session.statusMessage)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    if !session.connectStepLog.isEmpty {
                        Text(session.connectStepLog)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(CyberTheme.cyan)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                    Button {
                        session.stop(putToBed: false)
                    } label: {
                        Text("HỦY KẾT NỐI")
                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.red)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.red.opacity(0.16)))
                            .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.red.opacity(0.75), lineWidth: 1.1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(22)
                .background(CyberChamferShape(cut: 16).fill(CyberTheme.bg.opacity(0.90)))
                .overlay(CyberChamferShape(cut: 16).stroke(CyberTheme.cyan.opacity(0.75), lineWidth: 1.4))
                .shadow(color: CyberTheme.cyan.opacity(0.35), radius: 14)
            }

            if showDisconnectConfirm {
                DisconnectConfirmOverlay(
                    isConnected: session.isConnected,
                    onDisconnect: {
                        showDisconnectConfirm = false
                        session.stop(putToBed: false)
                    },
                    onSleepAndDisconnect: {
                        showDisconnectConfirm = false
                        session.stop(putToBed: true)
                    },
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.15)) {
                            showDisconnectConfirm = false
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            AppOrientationDelegate.lockLandscape()
            session.gamepad.disableSystemGestures()
            revealHud()
        }
        .onChange(of: session.connectedGamepadName) { name in
            if let name {
                showNotice("🎮 Đã kết nối \(name) — Tự ẩn phím ảo")
            } else {
                showNotice("📱 Đã ngắt tay cầm — Hiện phím ảo")
            }
        }
        .onDisappear {
            DispatchQueue.main.async {
                if !session.isStreaming {
                    AppOrientationDelegate.unlockToPortrait()
                }
            }
        }
    }

    private func hudChip(_ title: String, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .heavy))
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(danger ? Color.red.opacity(0.8) : Color.white.opacity(0.16))
                .clipShape(Capsule())
        }
    }
}

private struct PSFloatingButton: View {
    let hudVisible: Bool
    let onHoldChanged: (Bool) -> Void

    @State private var isPressed: Bool = false

    private var psSymbolName: String? {
        if UIImage(systemName: "playstation.logo") != nil { return "playstation.logo" }
        if UIImage(systemName: "logo.playstation") != nil { return "logo.playstation" }
        return nil
    }

    var body: some View {
        HStack(spacing: 4) {
            if let symbolName = psSymbolName {
                Image(systemName: symbolName)
                    .font(.system(size: 16, weight: .bold))
            }
            Text("PS")
                .font(.system(size: 12, weight: .black, design: .monospaced))
        }
        .foregroundColor(.white)
        .frame(width: 52, height: 42)
        .background(
            CyberChamferShape(cut: 10)
                .fill(Color(red: 0.05, green: 0.38, blue: 0.90).opacity(isPressed ? 1.0 : (hudVisible ? 0.90 : 0.62)))
        )
        .overlay(
            CyberChamferShape(cut: 10)
                .stroke(Color.white.opacity(isPressed ? 0.95 : (hudVisible ? 0.55 : 0.32)), lineWidth: isPressed ? 1.8 : 1.2)
        )
        .shadow(color: Color(red: 0.0, green: 0.55, blue: 1.0).opacity(isPressed ? 0.8 : 0.35), radius: isPressed ? 10 : 5)
        .scaleEffect(isPressed ? 0.92 : 1.0)
        .padding(4)
        .contentShape(Rectangle())
        .accessibilityLabel("Nút PS (Chạm về Home PS4, Giữ mở Menu Nguồn)")
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        isPressed = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onHoldChanged(true)
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    onHoldChanged(false)
                }
        )
        .onDisappear {
            if isPressed {
                isPressed = false
                onHoldChanged(false)
            }
        }
    }
}

private struct DisconnectFloatingButton: View {
    let hudVisible: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: 17, weight: .black))
                .foregroundColor(.white)
                .frame(width: 52, height: 42)
                .background(
                    CyberChamferShape(cut: 10)
                        .fill(CyberTheme.red.opacity(hudVisible ? 0.90 : 0.60))
                )
                .overlay(
                    CyberChamferShape(cut: 10)
                        .stroke(Color.white.opacity(hudVisible ? 0.55 : 0.32), lineWidth: 1.2)
                )
                .shadow(color: CyberTheme.red.opacity(0.45), radius: 6)
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tắt kết nối PS4")
    }
}

// MARK: - Live Game Translation Floating Controls & Overlays

private struct TranslateFloatingButtons: View {
    @ObservedObject var translator: GameTranslator
    let metalBox: MetalViewBox
    let hudVisible: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: translator.isLiveSubEnabled ? "captions.bubble.fill" : "captions.bubble")
                    .font(.system(size: 13, weight: .bold))
                Text("SUB")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
            }
            .foregroundColor(translator.isLiveSubEnabled ? .black : .white)
            .frame(height: 38)
            .padding(.horizontal, 10)
            .background(
                CyberChamferShape(cut: 9)
                    .fill(
                        translator.isLiveSubEnabled
                            ? CyberTheme.cyan.opacity(0.92)
                            : Color.black.opacity(hudVisible ? 0.68 : 0.40)
                    )
            )
            .overlay(
                CyberChamferShape(cut: 9)
                    .stroke(
                        translator.isLiveSubEnabled
                            ? Color.white.opacity(0.85)
                            : CyberTheme.cyan.opacity(hudVisible ? 0.65 : 0.32),
                        lineWidth: 1.2
                    )
            )
            .shadow(color: translator.isLiveSubEnabled ? CyberTheme.cyan.opacity(0.55) : .clear, radius: 6)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                translator.toggleLiveSub(from: metalBox)
            }
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                translator.cycleSubtitleRegion()
            }
            .accessibilityLabel("Chạm bật/tắt phụ đề, giữ để đổi vùng quét")

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                translator.toggleScreenTranslate(from: metalBox)
            } label: {
                HStack(spacing: 4) {
                    if translator.isScanningScreen {
                        ProgressView()
                            .tint(.black)
                            .scaleEffect(0.72)
                    } else {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    Text("DỊCH")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                }
                .foregroundColor((!translator.screenOverlays.isEmpty || translator.isScanningScreen) ? .black : .white)
                .frame(height: 38)
                .padding(.horizontal, 10)
                .background(
                    CyberChamferShape(cut: 9)
                        .fill(
                            (!translator.screenOverlays.isEmpty || translator.isScanningScreen)
                                ? CyberTheme.yellow.opacity(0.94)
                                : Color.black.opacity(hudVisible ? 0.68 : 0.40)
                        )
                )
                .overlay(
                    CyberChamferShape(cut: 9)
                        .stroke(
                            (!translator.screenOverlays.isEmpty || translator.isScanningScreen)
                                ? Color.white.opacity(0.85)
                                : CyberTheme.yellow.opacity(hudVisible ? 0.65 : 0.32),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: !translator.screenOverlays.isEmpty ? CyberTheme.yellow.opacity(0.55) : .clear, radius: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quét và Việt hóa toàn màn hình")
        }
    }
}

private struct TranslateToastView: View {
    @ObservedObject var translator: GameTranslator

    var body: some View {
        if let msg = translator.statusToast, !msg.isEmpty {
            Text(msg)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.78))
                .overlay(Capsule().stroke(CyberTheme.cyan.opacity(0.45), lineWidth: 1))
                .clipShape(Capsule())
                .transition(.opacity)
        }
    }
}

private struct InPlaceTranslatedBox: View {
    let block: TranslatedOverlayBlock
    let viewSize: CGSize
    let fontMultiplier: CGFloat
    let showOriginal: Bool
    let isSubtitle: Bool

    var body: some View {
        if let rect = VideoFrameSnapshot.mapVisionRect(
            block.visionRect,
            scaleX: block.scaleX,
            scaleY: block.scaleY,
            in: viewSize
        ) {
            // Derive font size directly from the game's actual on-screen line height so translated text fits naturally in-place
            let gameLinePt = block.lineHeight * viewSize.height * CGFloat(max(0.05, block.scaleY))
            let baseFont = min(13.0, max(9.0, gameLinePt * 0.78)) * fontMultiplier
            let fontSize = min(15.0, max(8.5, baseFont))

            // Keep box tightly fitted around the exact game text region (tiny 3pt/2pt breathing room only)
            let targetW = min(max(rect.width + 6, 28), max(40, viewSize.width - 12))
            let extraOrigH: CGFloat = (showOriginal && isSubtitle) ? (fontSize * 0.8 + 2) : 0
            let targetH = min(max(rect.height + 4 + extraOrigH, fontSize + 6), max(20, viewSize.height - 52))
            let cx = min(max(rect.midX, targetW / 2 + 6), max(targetW / 2 + 6, viewSize.width - targetW / 2 - 6))
            let cy = min(max(rect.midY, targetH / 2 + 4), max(targetH / 2 + 4, viewSize.height - targetH / 2 - 4))
            let isCentered = isSubtitle && rect.midX > viewSize.width * 0.35 && rect.midX < viewSize.width * 0.65

            VStack(alignment: isCentered ? .center : .leading, spacing: 1) {
                if showOriginal && isSubtitle && !block.original.isEmpty {
                    Text(block.original)
                        .font(.system(size: max(8.0, fontSize - 2.5), weight: .regular))
                        .foregroundColor(Color.white.opacity(0.62))
                        .multilineTextAlignment(isCentered ? .center : .leading)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Text(block.translated)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(isCentered ? .center : .leading)
                    .allowsTightening(true)
                    .minimumScaleFactor(0.58)
                    .lineLimit(10)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .frame(width: targetW, height: targetH, alignment: isCentered ? .center : .leading)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.black.opacity(0.84))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(
                        isSubtitle ? Color.white.opacity(0.18) : CyberTheme.yellow.opacity(0.45),
                        lineWidth: 0.7
                    )
            )
            .position(x: cx, y: cy)
            .animation(isSubtitle ? .linear(duration: 0.16) : nil, value: rect)
        }
    }
}

private struct SubtitleOverlayView: View {
    @ObservedObject var translator: GameTranslator
    let showTouchOverlay: Bool

    var body: some View {
        Group {
            if translator.isLiveSubEnabled && !translator.subtitleBlocks.isEmpty && translator.screenOverlays.isEmpty {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        ForEach(translator.subtitleBlocks) { block in
                            InPlaceTranslatedBox(
                                block: block,
                                viewSize: geo.size,
                                fontMultiplier: translator.subtitleFontSize.scaleMultiplier,
                                showOriginal: translator.showOriginalText,
                                isSubtitle: true
                            )
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ScreenTranslateOverlayView: View {
    @ObservedObject var translator: GameTranslator
    let metalBox: MetalViewBox
    let shortcutBadge: String

    var body: some View {
        if !translator.screenOverlays.isEmpty {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    // Transparent tap-catcher (no heavy screen dimming so game visuals stay crisp)
                    Color.black.opacity(0.05)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            translator.dismissScreenOverlay()
                        }

                    ForEach(translator.screenOverlays) { block in
                        InPlaceTranslatedBox(
                            block: block,
                            viewSize: geo.size,
                            fontMultiplier: translator.subtitleFontSize.scaleMultiplier,
                            showOriginal: false,
                            isSubtitle: false
                        )
                        .onTapGesture {
                            translator.dismissScreenOverlay()
                        }
                    }

                    // Slim top-center control pill
                    VStack {
                        HStack(spacing: 8) {
                            let badge = translator.lastEngineBadge.isEmpty ? "" : " (\(translator.lastEngineBadge))"
                            let scText = shortcutBadge.isEmpty ? "" : " / \(shortcutBadge)"
                            Text("🔍 \(translator.screenOverlays.count) vùng\(badge) • Chạm\(scText) đóng")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                translator.rescanScreen(from: metalBox)
                            } label: {
                                Text("↻ Quét")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(CyberTheme.yellow)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                translator.dismissScreenOverlay()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.78))
                        .overlay(Capsule().stroke(CyberTheme.yellow.opacity(0.45), lineWidth: 0.8))
                        .clipShape(Capsule())
                        .padding(.top, 52)

                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .transition(.opacity)
        }
    }
}

private struct DisconnectConfirmOverlay: View {
    let isConnected: Bool
    let onDisconnect: () -> Void
    let onSleepAndDisconnect: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            CyberPanelCard(accent: CyberTheme.red, cut: 16, glow: true, paddingH: 20, paddingV: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("// XÁC NHẬN TẮT KẾT NỐI")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(CyberTheme.yellow)

                        Text("NGẮT KẾT NỐI PS4 PRO?")
                            .font(.system(size: 19, weight: .black, design: .rounded))
                            .foregroundStyle(.white)

                        Text("Chọn tắt phiên phát trên điện thoại hoặc đưa máy PS4 Pro về Chế độ nghỉ.")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CyberTheme.muted)
                    }

                    VStack(spacing: 9) {
                        Button(action: onDisconnect) {
                            Label("TẮT KẾT NỐI", systemImage: "power")
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(CyberChamferShape(cut: 9).fill(CyberTheme.red.opacity(0.88)))
                                .overlay(CyberChamferShape(cut: 9).stroke(Color.white.opacity(0.45), lineWidth: 1.1))
                        }
                        .buttonStyle(.plain)

                        if isConnected {
                            Button(action: onSleepAndDisconnect) {
                                Label("CHO PS4 NGHỈ & TẮT", systemImage: "moon.zzz.fill")
                                    .font(.system(size: 12.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(CyberTheme.yellow)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background(CyberChamferShape(cut: 9).fill(CyberTheme.orange.opacity(0.18)))
                                    .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.yellow.opacity(0.75), lineWidth: 1.1))
                            }
                            .buttonStyle(.plain)
                        }

                        Button(action: onCancel) {
                            Text("HUỶ · TIẾP TỤC CHƠI")
                                .font(.system(size: 12.5, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(CyberChamferShape(cut: 9).fill(CyberTheme.cyan.opacity(0.12)))
                                .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.70), lineWidth: 1.1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: 390)
            .padding(.horizontal, 20)
        }
    }
}
