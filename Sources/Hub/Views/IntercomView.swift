import SwiftUI

struct IntercomView: View {
    @EnvironmentObject private var store: HubStore
    @StateObject private var live = LiveIntercomEngine()
    @Environment(\.dismiss) private var dismiss

    @State private var subTab: Int = 0 // 0: Bộ đàm trực tuyến, 1: Giọng AI
    @State private var voiceSlot: String = "day"
    @State private var voiceText: String = ""
    @State private var voiceName: String = "Leda"
    @State private var voiceStyle: String = "Nữ, giọng miền nam, thân thiện, tự nhiên, ấm áp"
    @State private var voiceMsg: String = ""
    @State private var isGenerating: Bool = false

    private let geminiVoices: [(String, String)] = [
        ("Leda", "Leda — Nữ trẻ trung"),
        ("Aoede", "Aoede — Nữ ấm áp"),
        ("Kore", "Kore — Nữ nhẹ nhàng"),
        ("Zephyr", "Zephyr — Nữ sáng rõ"),
        ("Puck", "Puck — Nam thân thiện"),
        ("Charon", "Charon — Nam trầm ấm"),
        ("Fenrir", "Fenrir — Nam mạnh mẽ")
    ]

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("LUI")
                        }
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                        .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cyan.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("// HUNG.NEXUS · COMMS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.magenta)
                        Text("BỘ ĐÀM MINI")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)

                CyberSegmentedBar(
                    options: [(0, "BỘ ĐÀM TRỰC TUYẾN"), (1, "CÀI GIỌNG AI")],
                    selection: $subTab,
                    accent: CyberTheme.magenta
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

                if subTab == 0 {
                    liveWalkieTalkieLayout
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        aiVoiceSection
                            .padding(.horizontal, 14)
                            .padding(.bottom, 24)
                    }
                }
            }

            CyberScanlines(opacity: 0.10)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            syncSlotFields()
            Task { await store.fetchIntercom() }
        }
        .onChange(of: voiceSlot) { _ in syncSlotFields() }
        .onDisappear {
            if live.isLive {
                Task { await live.stopLive() }
            }
        }
    }

    private var liveWalkieTalkieLayout: some View {
        let isOnline = store.intercomStatus?.online ?? false
        let spkAccent: Color = live.isLive ? CyberTheme.red : (isOnline ? CyberTheme.green : CyberTheme.yellow)

        return VStack(spacing: 14) {
            // Top Speaker Card
            CyberPanelCard(accent: spkAccent, cut: 13, glow: live.isLive, paddingH: 13, paddingV: 12) {
                HStack(spacing: 13) {
                    ZStack {
                        CyberChamferShape(cut: 10)
                            .fill(spkAccent.opacity(0.18))
                            .frame(width: 46, height: 46)
                            .overlay(CyberChamferShape(cut: 10).stroke(spkAccent.opacity(0.7), lineWidth: 1.1))
                        Image(systemName: live.isLive ? "waveform" : "homepodmini.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(spkAccent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.intercomStatus?.friendlyName ?? "Google Home Mini")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(CyberTheme.textPrimary)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(spkAccent)
                                .frame(width: 7, height: 7)
                                .shadow(color: spkAccent, radius: 4)
                            Text(live.isLive
                                 ? (live.speakerConnected ? "ĐANG PHÁT TRỰC TIẾP • VOL 100%" : "ĐANG MỞ LOA • VOL 100%")
                                 : (isOnline ? "SẴN SÀNG • TỰ ĐỘNG VOL 100%" : "ĐANG KIỂM TRA LOA..."))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(spkAccent)
                        }
                    }
                    Spacer()
                }
            }
            .padding(.horizontal, 14)

            // Quick Preset Announcements (1-tap voice)
            HStack(spacing: 10) {
                Button {
                    Task { _ = await store.playVoiceSlot("day") }
                } label: {
                    Label("BÁO KHÁCH (NGÀY)", systemImage: "sun.max.fill")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.yellow.opacity(0.16)))
                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.yellow.opacity(0.75), lineWidth: 1))
                        .foregroundStyle(CyberTheme.yellow)
                }
                .buttonStyle(.plain)

                Button {
                    Task { _ = await store.playVoiceSlot("night") }
                } label: {
                    Label("BÁO KHÁCH (ĐÊM)", systemImage: "moon.fill")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.magenta.opacity(0.16)))
                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.magenta.opacity(0.75), lineWidth: 1))
                        .foregroundStyle(CyberTheme.magenta)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)

            Spacer(minLength: 10)

            VStack(spacing: 14) {
                if live.isLive {
                    Text(formatTimer(live.elapsedSeconds))
                        .font(.system(size: 26, weight: .black, design: .monospaced).monospacedDigit())
                        .foregroundStyle(CyberTheme.red)
                        .shadow(color: CyberTheme.red.opacity(0.6), radius: 8)
                }

                Text(live.errorMessage ?? live.statusMessage)
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(live.errorMessage != nil ? CyberTheme.red : CyberTheme.softText.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                // Big Centered Cyber Core Live Talk Button
                let coreColor: Color = live.isLive ? CyberTheme.red : CyberTheme.cyan
                Button {
                    toggleLiveTalk()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(coreColor.opacity(live.isLive ? 0.45 : 0.25), lineWidth: 1.5)
                            .frame(width: 178, height: 178)
                            .scaleEffect(live.isLive ? (1.0 + live.audioLevel * 0.24) : 1.0)
                            .animation(.easeOut(duration: 0.12), value: live.audioLevel)

                        Circle()
                            .fill(coreColor.opacity(live.isLive ? 0.20 : 0.12))
                            .frame(width: 146, height: 146)

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: live.isLive
                                        ? [CyberTheme.red, CyberTheme.magenta]
                                        : [CyberTheme.cyan, CyberTheme.magenta.opacity(0.9)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 118, height: 118)
                            .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 1.6))
                            .shadow(color: coreColor.opacity(0.55), radius: 16)

                        let btnInk: Color = (AppThemeManager.current == .nothing || AppThemeManager.current == .luxuryGold || AppThemeManager.current == .pipboy) && !live.isLive ? CyberTheme.bg : .white
                        VStack(spacing: 6) {
                            if live.isConnecting {
                                ProgressView().tint(btnInk)
                            } else {
                                Image(systemName: live.isLive ? "stop.fill" : "mic.fill")
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundStyle(btnInk)
                            }
                            Text(live.isLive ? "DỪNG NÓI" : "NÓI TRỰC TUYẾN")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(btnInk)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(live.isConnecting)
                .animation(.snappy(duration: 0.2), value: live.isLive)
            }

            Spacer(minLength: 16)
        }
    }

    private var aiVoiceSection: some View {
        CyberPanelCard(accent: CyberTheme.cyan, cut: 14) {
            VStack(alignment: .leading, spacing: 14) {
                CyberSegmentedBar(
                    options: [("day", "☀️ BAN NGÀY"), ("night", "🌙 BAN ĐÊM")],
                    selection: $voiceSlot,
                    accent: CyberTheme.yellow
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text("// CÂU THOẠI LOA ĐỌC")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyan)
                    TextField("VD: Dạ, có khách vào cửa hàng ạ.", text: $voiceText, axis: .vertical)
                        .lineLimit(2...4)
                        .cyberInput(accent: CyberTheme.cyan)
                }

                CyberDropdown(
                    title: "GIỌNG AI GEMINI",
                    options: geminiVoices,
                    selection: $voiceName,
                    accent: CyberTheme.cyan
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text("// PHONG CÁCH ĐỌC")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.magenta)
                    TextField("Phong cách đọc...", text: $voiceStyle)
                        .cyberInput(accent: CyberTheme.magenta)
                }

                HStack(spacing: 10) {
                    Button {
                        isGenerating = true
                        voiceMsg = "Đang tạo giọng AI..."
                        Task {
                            let (ok, msg) = await store.generateAIVoice(slot: voiceSlot, text: voiceText, voice: voiceName, style: voiceStyle)
                            isGenerating = false
                            voiceMsg = ok ? msg : "Lỗi: \(msg)"
                        }
                    } label: {
                        let ctaInk: Color = (AppThemeManager.current == .nothing || AppThemeManager.current == .luxuryGold || AppThemeManager.current == .pipboy) ? CyberTheme.bg : .white
                        Group {
                            if isGenerating { ProgressView().tint(ctaInk) }
                            else { Label("TẠO & LƯU AI", systemImage: "sparkles") }
                        }
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            CyberChamferShape(cut: 9)
                                .fill(LinearGradient(colors: [CyberTheme.cyan, CyberTheme.magenta], startPoint: .leading, endPoint: .trailing))
                        )
                        .foregroundStyle(ctaInk)
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating || voiceText.trimmingCharacters(in: .whitespaces).isEmpty)

                    Button {
                        Task {
                            let ok = await store.playVoiceSlot(voiceSlot)
                            voiceMsg = ok ? "Đã phát thử ra loa Google Home Mini." : "Không phát được ra loa."
                        }
                    } label: {
                        Label("PHÁT THỬ", systemImage: "speaker.wave.2.fill")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(CyberChamferShape(cut: 9).fill(CyberTheme.yellow.opacity(0.18)))
                            .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.yellow.opacity(0.75), lineWidth: 1))
                            .foregroundStyle(CyberTheme.yellow)
                    }
                    .buttonStyle(.plain)
                }

                if !voiceMsg.isEmpty {
                    Text("> \(voiceMsg)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CyberTheme.green)
                }
            }
        }
    }

    private func toggleLiveTalk() {
        store.hapticImpact(.medium)
        if live.isLive {
            Task { await live.stopLive() }
        } else {
            Task { await live.startLive(api: store.api) }
        }
    }

    private func syncSlotFields() {
        let cfg = store.voiceConfig
        if voiceSlot == "night" {
            voiceText = cfg.nightText ?? "Đợi một xíu nha"
            voiceName = cfg.nightVoice ?? "Leda"
            voiceStyle = cfg.nightStyle ?? "Nữ, giọng miền nam, thân thiện, tự nhiên, sáng rõ"
        } else {
            voiceText = cfg.dayText ?? "Dạ, xin chào quý khách"
            voiceName = cfg.dayVoice ?? "Leda"
            voiceStyle = cfg.dayStyle ?? "Nữ, giọng miền nam, thân thiện, tự nhiên, ấm áp"
        }
    }

    private func formatTimer(_ sec: Int) -> String {
        String(format: "%02d:%02d", sec / 60, sec % 60)
    }
}
