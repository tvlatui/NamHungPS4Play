import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: HubStore
    @EnvironmentObject private var remotePlay: RemotePlaySession

    var body: some View {
        NavigationStack {
            ZStack {
                SolarCyberBackdrop()

                VStack(spacing: 0) {
                    // Swipeable 5-page container (Cinema | Camera | Overview [Center] | PS4 | Utilities)
                    TabView(selection: $store.selectedTab) {
                        CinemaView(showBackButton: false)
                            .tag(HubTab.cinema)

                        CameraView()
                            .tag(HubTab.camera)

                        OverviewView()
                            .tag(HubTab.overview)

                        PS4LobbyView(session: remotePlay)
                            .tag(HubTab.ps4)

                        UtilitiesView()
                            .tag(HubTab.utilities)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .clipped()

                    HubBottomTabBar(selectedTab: $store.selectedTab) { tab in
                        store.hapticImpact(.light)
                        withAnimation(.snappy(duration: 0.28)) {
                            store.selectedTab = tab
                        }
                    }
                }

                if store.requiresPin && store.selectedTab != .ps4 {
                    PinLockOverlay()
                        .transition(.opacity)
                }
            }
            .id(store.appTheme.rawValue)
            .preferredColorScheme(store.appTheme.isLightBackdrop ? .light : .dark)
            .toolbar(.hidden, for: .navigationBar)
            .animation(.easeInOut(duration: 0.2), value: store.requiresPin)
        }
        .onChange(of: remotePlay.isStreaming) { streaming in
            if streaming {
                store.pause()
                StreamPresentationCoordinator.shared.present(session: remotePlay)
            } else {
                store.resume()
            }
        }
    }
}

struct HubBottomTabBar: View {
    @Binding var selectedTab: HubTab
    let onSelect: (HubTab) -> Void

    private func accentColor(for tab: HubTab) -> Color {
        if AppThemeManager.current != .cyberpunk {
            return tab == .overview ? CyberTheme.yellow : CyberTheme.cyan
        }
        switch tab {
        case .cinema:    return CyberTheme.red
        case .camera:    return CyberTheme.magenta
        case .overview:  return CyberTheme.yellow
        case .ps4:       return CyberTheme.cyan
        case .utilities: return CyberTheme.green
        }
    }

    var body: some View {
        let theme = AppThemeManager.current
        let isCyber = (theme == .cyberpunk)
        let centerSelectedInk: Color = theme.isLightBackdrop ? .white : CyberTheme.bg

        HStack(spacing: 0) {
            ForEach(HubTab.allCases) { tab in
                let isSelected = selectedTab == tab
                let isCenter = tab == .overview
                let activeColor = accentColor(for: tab)

                Button {
                    onSelect(tab)
                } label: {
                    VStack(spacing: 3) {
                        if isCenter {
                            ZStack {
                                CyberChamferShape(cut: 10)
                                    .fill(
                                        LinearGradient(
                                            colors: isSelected
                                                ? [CyberTheme.yellow, CyberTheme.orange]
                                                : [CyberTheme.cardAlt.opacity(0.95), CyberTheme.cardBg],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 48, height: 44)
                                    .overlay(
                                        CyberChamferShape(cut: 10)
                                            .stroke(
                                                isSelected ? CyberTheme.yellow : (isCyber ? CyberTheme.orange.opacity(0.65) : CyberTheme.cardBorder),
                                                lineWidth: isSelected ? 1.6 : 1.0
                                            )
                                    )
                                    .shadow(color: (isSelected && !theme.isLightBackdrop) ? CyberTheme.yellow.opacity(0.45) : .clear, radius: isSelected ? 8 : 0, y: 1)

                                Image(systemName: tab.icon)
                                    .font(.system(size: 21, weight: .bold))
                                    .foregroundStyle(isSelected ? centerSelectedInk : CyberTheme.yellow)
                            }
                            .offset(y: -3)
                        } else {
                            Image(systemName: tab.icon)
                                .font(.system(size: 22, weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(isSelected ? activeColor : CyberTheme.muted.opacity(0.75))
                                .shadow(color: (isSelected && !theme.isLightBackdrop) ? activeColor.opacity(0.55) : .clear, radius: 6)
                                .frame(height: 28)
                        }

                        Text(tab.title.uppercased())
                            .font(.system(size: 9.0, weight: isSelected ? .bold : .semibold, design: .monospaced))
                            .tracking(0.4)
                            .foregroundStyle(isSelected ? activeColor : CyberTheme.muted.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .offset(y: isCenter ? -2 : 0)

                        Rectangle()
                            .fill(isSelected ? activeColor : .clear)
                            .frame(width: isSelected ? 22 : 0, height: 2)
                            .shadow(color: (!theme.isLightBackdrop && isSelected) ? activeColor.opacity(0.8) : .clear, radius: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .padding(.bottom, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .background((isCyber ? CyberTheme.bg : CyberTheme.cardBg).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            if isCyber {
                LinearGradient(
                    colors: [
                        CyberTheme.cyan.opacity(0.75),
                        CyberTheme.magenta.opacity(0.85),
                        CyberTheme.yellow.opacity(0.75)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 1.4)
                .shadow(color: CyberTheme.magenta.opacity(0.45), radius: 5)
            } else {
                Rectangle()
                    .fill(CyberTheme.cardBorder)
                    .frame(height: 1.0)
            }
        }
    }
}

struct PinLockOverlay: View {
    @EnvironmentObject private var store: HubStore
    @State private var pin: String = ""
    @State private var isSubmitting: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 18) {
                Text("// SECURITY.GATE · OWNER: HÙNG")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(CyberTheme.cyan)

                ZStack {
                    CyberChamferShape(cut: 16)
                        .fill(CyberTheme.cardAlt.opacity(0.95))
                        .frame(width: 78, height: 78)
                        .overlay(
                            CyberChamferShape(cut: 16)
                                .stroke(
                                    LinearGradient(colors: [CyberTheme.cyan, CyberTheme.magenta], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    lineWidth: 1.8
                                )
                        )
                        .shadow(color: CyberTheme.magenta.opacity(0.4), radius: 14)

                    Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(CyberTheme.cyan)
                }

                VStack(spacing: 5) {
                    ZStack {
                        if AppThemeManager.current.hasGlitchHeader {
                            Text("HUNG // NEXUS")
                                .font(.system(size: 26, weight: .black, design: .rounded))
                                .foregroundStyle(CyberTheme.magenta.opacity(0.85))
                                .offset(x: 1.5, y: 0)
                            Text("HUNG // NEXUS")
                                .font(.system(size: 26, weight: .black, design: .rounded))
                                .foregroundStyle(CyberTheme.cyan.opacity(0.85))
                                .offset(x: -1.5, y: 0)
                        }
                        Text("HUNG // NEXUS")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }

                    Text("COMMANDER HÙNG · NHẬP MÃ PIN MỞ KHÓA")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(CyberTheme.yellow)
                        .multilineTextAlignment(.center)
                }

                SecureField("••••", text: $pin)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(CyberTheme.textPrimary)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
                    .background(CyberChamferShape(cut: 10).fill(CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 10).stroke(CyberTheme.cyan.opacity(0.7), lineWidth: 1.4))
                    .shadow(color: CyberTheme.cyan.opacity(0.25), radius: 8)
                    .focused($isFocused)
                    .frame(maxWidth: 260)

                if let err = store.pinError, !err.isEmpty {
                    Text("⚠️ \(err)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(CyberTheme.red)
                }

                Button {
                    submit()
                } label: {
                    let t = AppThemeManager.current
                    let ctaInk: Color = (t == .nothing || t == .luxuryGold || t == .pipboy) ? CyberTheme.bg : .white
                    Group {
                        if isSubmitting {
                            ProgressView().tint(ctaInk)
                        } else {
                            Text("XÁC THỰC TRUY CẬP")
                                .font(.system(size: 13.5, weight: .black, design: .monospaced))
                                .tracking(1.0)
                        }
                    }
                    .foregroundStyle(ctaInk)
                    .frame(maxWidth: 260)
                    .frame(height: 48)
                    .background(
                        CyberChamferShape(cut: 11)
                            .fill(
                                LinearGradient(
                                    colors: [CyberTheme.cyan.opacity(0.85), CyberTheme.magenta.opacity(0.85)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    )
                    .overlay(
                        CyberChamferShape(cut: 11)
                            .stroke(.white.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: CyberTheme.cyan.opacity(0.35), radius: 10)
                }
                .buttonStyle(.plain)
                .disabled(pin.trimmingCharacters(in: .whitespaces).isEmpty || isSubmitting)

                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        store.selectedTab = .ps4
                    }
                } label: {
                    Label("VÀO NHANH PS4 REMOTE PLAY (LAN)", systemImage: "gamecontroller.fill")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyan)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg.opacity(0.9)))
                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(28)

            CyberScanlines(opacity: 0.12)
        }
        .onAppear { isFocused = true }
    }

    private func submit() {
        let code = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        isSubmitting = true
        Task {
            let ok = await store.login(pin: code)
            isSubmitting = false
            if !ok { pin = "" }
        }
    }
}
