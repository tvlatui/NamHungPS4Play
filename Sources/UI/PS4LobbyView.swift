import SwiftUI

struct PS4LobbyView: View {
    @EnvironmentObject private var store: HubStore
    @ObservedObject var session: RemotePlaySession
    @ObservedObject private var translator: GameTranslator

    init(session: RemotePlaySession) {
        self._session = ObservedObject(wrappedValue: session)
        self._translator = ObservedObject(wrappedValue: session.translator)
    }

    private let resolutions: [(Int, Int, String)] = [(1920, 1080, "1080P FHD"), (1280, 720, "720P HD"), (960, 540, "540P")]
    private let bitrates = [15000, 20000, 25000, 30000, 40000, 50000]
    private let sharpPresets: [(String, Float)] = [("0%", 0.0), ("35%", 0.35), ("60%", 0.6), ("100%", 1.0)]

    private var currentBuildInt: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
    }

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) {
                        CyberGlitchHeader(
                            nodeTag: "// HUNG.NEXUS · CONSOLE LINK",
                            statusText: "● OWNER: HÙNG",
                            statusColor: CyberTheme.cyan,
                            title: "PS4 PRO 1080P",
                            subtitle: "REMOTE PLAY 60FPS · FLYDIGI VADER 4 PRO",
                            subtitleColor: CyberTheme.yellow
                        )

                        if let rel = store.latestRelease, rel.available == true, (rel.build ?? 0) > currentBuildInt {
                            CyberUpdateBanner(
                                version: rel.version ?? "?",
                                build: rel.build ?? 0,
                                notes: rel.notes
                            ) {
                                store.openSideStoreUpdate()
                            }
                        }

                        // 1. Header Status & Control Deck
                        CyberPanelCard(accent: CyberTheme.cyan, cut: 15, glow: true) {
                            VStack(alignment: .leading, spacing: 11) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(session.profile.nickname.uppercased())
                                            .font(.system(size: 20, weight: .black, design: .rounded))
                                            .foregroundStyle(CyberTheme.textPrimary)
                                        Text("\(session.profile.host) • \(session.profile.registKeyHex.isEmpty ? "CHƯA NHẬP KHÓA" : "KHÓA OFFLINE SẴN SÀNG")")
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                    }
                                    Spacer()
                                    ZStack {
                                        CyberChamferShape(cut: 9)
                                            .fill(CyberTheme.cyan.opacity(0.15))
                                            .frame(width: 40, height: 40)
                                            .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.6), lineWidth: 1))
                                        Image(systemName: "gamecontroller.fill")
                                            .font(.title3)
                                            .foregroundStyle(CyberTheme.cyan)
                                    }
                                }

                                // Live Dynamic IP Row + Scan Button
                                HStack(spacing: 8) {
                                    Text(session.livePowerBadge)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.cyan)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        Task { _ = await session.resolveLivePS4IP(silent: false) }
                                    } label: {
                                        HStack(spacing: 4) {
                                            if session.isResolvingIP {
                                                ProgressView().controlSize(.mini).tint(CyberTheme.cyan)
                                            }
                                            Text(session.isResolvingIP ? "ĐANG DÒ..." : "🔄 DÒ IP")
                                        }
                                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(CyberChamferShape(cut: 6).fill(CyberTheme.cyan.opacity(0.18)))
                                        .overlay(CyberChamferShape(cut: 6).stroke(CyberTheme.cyan.opacity(0.75), lineWidth: 1))
                                        .foregroundStyle(CyberTheme.cyan)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(session.isResolvingIP)
                                }

                                // Gamepad Connection & Live Button Diagnostic Box
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Image(systemName: session.connectedGamepadName != nil ? "checkmark.circle.fill" : "bolt.horizontal.circle")
                                            .foregroundStyle(session.connectedGamepadName != nil ? CyberTheme.green : CyberTheme.orange)
                                        Text(session.connectedGamepadName.map { "TAY CẦM: \($0)" } ?? "CHƯA KẾT NỐI FLYDIGI VADER 4 PRO (BLUETOOTH)")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(session.connectedGamepadName != nil ? CyberTheme.green : CyberTheme.muted)
                                    }
                                    if session.connectedGamepadName != nil {
                                        Text(session.gamepad.liveButtonPreview.isEmpty
                                             ? "BẤM THỬ NÚT (A=✕ • X=□ • PS: GIỮ SELECT 0.4s / 📷 — KHÔNG BẤM HOME)"
                                             : session.gamepad.liveButtonPreview)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(session.gamepad.liveButtonPreview.isEmpty ? CyberTheme.muted : CyberTheme.yellow)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(CyberChamferShape(cut: 9).fill(CyberTheme.bg.opacity(0.88)))
                                .overlay(
                                    CyberChamferShape(cut: 9)
                                        .stroke(session.connectedGamepadName != nil ? CyberTheme.green.opacity(0.55) : CyberTheme.muted.opacity(0.3), lineWidth: 1)
                                )

                                // Hero Play CTA
                                Button {
                                    session.start()
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "play.fill")
                                        Text("CHƠI NGAY (\(session.profile.height)P • \(session.profile.fps) FPS • \(session.profile.bitrateKbps / 1000) MBPS)")
                                            .font(.system(size: 13, weight: .black, design: .monospaced))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 15)
                                    .background(
                                        CyberChamferShape(cut: 12)
                                            .fill(
                                                LinearGradient(
                                                    colors: [CyberTheme.cyan, CyberTheme.magenta],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                    )
                                    .overlay(CyberChamferShape(cut: 12).stroke(.white.opacity(0.45), lineWidth: 1.2))
                                    .foregroundStyle((AppThemeManager.current == .nothing || AppThemeManager.current == .luxuryGold || AppThemeManager.current == .pipboy) ? CyberTheme.bg : Color.white)
                                    .shadow(color: AppThemeManager.current.isLightBackdrop ? .clear : CyberTheme.cyan.opacity(0.45), radius: 10)
                                }
                                .buttonStyle(.plain)

                                // Secondary Actions: Multi-Wave Wake + Stop + Import Key
                                HStack(spacing: 8) {
                                    Button {
                                        session.wakePS4()
                                    } label: {
                                        Text(session.isWakingPS4 ? "⚡ ĐỢT \(max(1, session.wakeWaveCount))/10 · BỒI" : "⚡ BẬT PS4 (LIÊN TỤC)")
                                            .font(.system(size: 11.2, weight: .black, design: .monospaced))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .padding(.horizontal, 6)
                                            .background(CyberChamferShape(cut: 9).fill(session.isWakingPS4 ? CyberTheme.orange.opacity(0.28) : CyberTheme.yellow.opacity(0.16)))
                                            .overlay(CyberChamferShape(cut: 9).stroke(session.isWakingPS4 ? CyberTheme.yellow : CyberTheme.yellow.opacity(0.7), lineWidth: session.isWakingPS4 ? 1.6 : 1.1))
                                            .foregroundStyle(CyberTheme.yellow)
                                            .shadow(color: session.isWakingPS4 ? CyberTheme.yellow.opacity(0.45) : .clear, radius: 6)
                                    }
                                    .buttonStyle(.plain)

                                    if session.isWakingPS4 {
                                        Button {
                                            session.stopWakePS4()
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 12.5, weight: .black))
                                                .frame(width: 38)
                                                .padding(.vertical, 11)
                                                .background(CyberChamferShape(cut: 9).fill(CyberTheme.red.opacity(0.22)))
                                                .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.red.opacity(0.85), lineWidth: 1.2))
                                                .foregroundStyle(CyberTheme.red)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Dừng bắn gói đánh thức")
                                    }

                                    Button {
                                        Task { await session.importFromUbuntuServer() }
                                    } label: {
                                        Text("⬇️ NHẬP KHÓA SERVER")
                                            .font(.system(size: 11.2, weight: .black, design: .monospaced))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .padding(.horizontal, 6)
                                            .background(CyberChamferShape(cut: 9).fill(CyberTheme.green.opacity(0.16)))
                                            .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.green.opacity(0.7), lineWidth: 1.1))
                                            .foregroundStyle(CyberTheme.green)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Text("> \(session.statusMessage)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberTheme.cyan)
                            }
                        }

                        // 2. Video & OLED 14 Pro Max Tuning Card
                        CyberPanelCard(accent: CyberTheme.magenta, cut: 15) {
                            VStack(alignment: .leading, spacing: 12) {
                                CyberSectionHeader(title: "// HÌNH ẢNH 14 PRO MAX OLED & TAY CẦM", accent: CyberTheme.magenta)

                                CyberSegmentedBar(
                                    options: resolutions.map { ($0.1, $0.2) },
                                    selection: Binding(
                                        get: { session.profile.height },
                                        set: { h in
                                            session.profile.height = h
                                            session.profile.width = h == 1080 ? 1920 : (h == 720 ? 1280 : 960)
                                            session.saveProfile()
                                        }
                                    ),
                                    accent: CyberTheme.cyan
                                )

                                HStack(spacing: 12) {
                                    Text("KHUNG HÌNH")
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.muted)
                                    Spacer()
                                    CyberSegmentedBar(
                                        options: [(60, "60 FPS"), (30, "30 FPS")],
                                        selection: $session.profile.fps,
                                        accent: CyberTheme.magenta
                                    )
                                    .frame(width: 175)
                                }

                                CyberDropdown(
                                    title: "BITRATE (ĐỘ NÉT)",
                                    options: bitrates.map { ($0, "\($0 / 1000) Mbps") },
                                    selection: $session.profile.bitrateKbps,
                                    accent: CyberTheme.cyan
                                )

                                CyberDropdown(
                                    title: "TỶ LỆ MÀN HÌNH",
                                    options: VideoScaleMode.allCases.map { ($0, $0.rawValue) },
                                    selection: $session.scaleMode,
                                    accent: CyberTheme.cyan
                                )

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("LÀM NÉT METAL CAS")
                                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                        Spacer()
                                        Text("\(Int(session.sharpness * 100))%")
                                            .font(.system(size: 12, weight: .black, design: .monospaced))
                                            .foregroundStyle(CyberTheme.cyan)
                                    }
                                    CyberSliderBar(value: $session.sharpness, range: 0...1, accent: CyberTheme.cyan)
                                    HStack(spacing: 8) {
                                        ForEach(sharpPresets, id: \.0) { label, val in
                                            let active = abs(session.sharpness - val) < 0.03
                                            Button(label) {
                                                session.sharpness = val
                                            }
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(CyberChamferShape(cut: 6).fill(active ? CyberTheme.cyan.opacity(0.24) : CyberTheme.bg.opacity(0.85)))
                                            .overlay(CyberChamferShape(cut: 6).stroke(active ? CyberTheme.cyan : CyberTheme.muted.opacity(0.28), lineWidth: 1))
                                            .foregroundStyle(active ? CyberTheme.cyan : CyberTheme.muted)
                                        }
                                    }
                                }

                                Rectangle()
                                    .fill(CyberTheme.magenta.opacity(0.2))
                                    .frame(height: 1)

                                CyberToggleRow(
                                    title: "CHUẨN NÚT PS4 VADER 4 PRO",
                                    subtitle: session.vaderPS4Layout
                                        ? "ĐANG BẬT: A = ✕ · B = ◯ · X = □ · Y = △"
                                        : "ĐANG ĐẢO: B = ✕ · A = ◯ · Y = □ · X = △",
                                    isOn: $session.vaderPS4Layout,
                                    accent: CyberTheme.cyan
                                )

                                CyberToggleRow(
                                    title: "NÚT VIEW = TOUCHPAD PS4",
                                    subtitle: session.viewMapsToTouchpad
                                        ? "ĐANG BẬT: VIEW (-) NHẤN TOUCHPAD"
                                        : "ĐANG TẮT: VIEW (-) GỬI NÚT SHARE",
                                    isOn: $session.viewMapsToTouchpad,
                                    accent: CyberTheme.magenta
                                )

                                CyberDropdown(
                                    title: "NÚT PS (THAY HOME)",
                                    options: PSButtonShortcut.allCases.map { ($0, $0.label) },
                                    selection: $session.psButtonMode,
                                    accent: CyberTheme.magenta
                                )
                            }
                        }

                        // 2b. Live Game Translation Settings Card
                        CyberPanelCard(accent: CyberTheme.cyan, cut: 15) {
                            VStack(alignment: .leading, spacing: 11) {
                                CyberSectionHeader(title: "// VIỆT HÓA GAME TRỰC TUYẾN", accent: CyberTheme.cyan)

                                CyberDropdown(
                                    title: "NGÔN NGỮ GAME",
                                    options: GameSourceLanguage.allCases.map { ($0, $0.label) },
                                    selection: $translator.sourceLanguage,
                                    accent: CyberTheme.cyan
                                )

                                CyberDropdown(
                                    title: "BỘ DỊCH",
                                    options: TranslationEngineMode.allCases.map { ($0, $0.label) },
                                    selection: $translator.translationEngine,
                                    accent: CyberTheme.green
                                )

                                CyberDropdown(
                                    title: "VÙNG QUÉT PHỤ ĐỀ (SUB)",
                                    options: SubtitleRegionPreset.allCases.map { ($0, $0.label) },
                                    selection: $translator.subtitleRegion,
                                    accent: CyberTheme.yellow
                                )

                                CyberDropdown(
                                    title: "CỠ CHỮ PHỤ ĐỀ",
                                    options: SubtitleFontScale.allCases.map { ($0, $0.label) },
                                    selection: $translator.subtitleFontSize,
                                    accent: CyberTheme.cyan
                                )

                                CyberDropdown(
                                    title: "PHÍM TẮT QUÉT TOÀN MÀN HÌNH",
                                    options: ScreenTranslateShortcut.allCases.map { ($0, $0.label) },
                                    selection: $session.screenTranslateShortcut,
                                    accent: CyberTheme.magenta
                                )

                                CyberToggleRow(
                                    title: "HIỆN KÈM DÒNG TIẾNG GỐC",
                                    subtitle: translator.showOriginalText
                                        ? "ĐANG BẬT: HIỆN CẢ CÂU GỐC + BẢN DỊCH"
                                        : "ĐANG TẮT: CHỈ HIỆN TIẾNG VIỆT GỌN GÀNG",
                                    isOn: $translator.showOriginalText,
                                    accent: CyberTheme.cyan
                                )
                            }
                        }

                        // 3. Manual Key / Host Config Card
                        CyberPanelCard(accent: CyberTheme.yellow, cut: 15) {
                            VStack(alignment: .leading, spacing: 10) {
                                CyberSectionHeader(title: "// THÔNG SỐ KẾT NỐI PS4 PRO", accent: CyberTheme.yellow)

                                configLabel("IP PS4 TRONG LAN")
                                TextField("192.168.1.8", text: $session.profile.host)
                                    .keyboardType(.numbersAndPunctuation)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.cyan)

                                configLabel("URL SERVER UBUNTU NHẬP KHÓA")
                                TextField("http://192.168.1.21:8096/api/export-ios-profile", text: $session.profile.serverImportUrl)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.cyan)

                                configLabel("REGIST KEY HEX")
                                TextField("a6aa8238", text: $session.profile.registKeyHex)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.yellow)

                                configLabel("RP-KEY (32 KÝ TỰ HEX)")
                                SecureField("RP-Key 32 ký tự Hex", text: $session.profile.rpKeyHex)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.magenta)

                                Button {
                                    session.saveProfile()
                                    session.statusMessage = "✅ Đã lưu cấu hình PS4 Pro!"
                                } label: {
                                    Label("LƯU CẤU HÌNH", systemImage: "square.and.arrow.down.fill")
                                        .font(.system(size: 12, weight: .black, design: .monospaced))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.yellow.opacity(0.20)))
                                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.yellow.opacity(0.8), lineWidth: 1.2))
                                        .foregroundStyle(CyberTheme.yellow)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }

                CyberScanlines(opacity: 0.10)
            }
            .task {
                _ = await session.resolveLivePS4IP(silent: true)
            }
        .environment(\.colorScheme, store.appTheme.isLightBackdrop ? .light : .dark)
    }

    private func configLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(CyberTheme.muted)
    }
}
