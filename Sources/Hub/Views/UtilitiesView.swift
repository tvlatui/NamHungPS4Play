import SwiftUI
import UIKit

enum HubAppIconOption: String, CaseIterable, Identifiable {
    case neon = "neon"
    case glitch = "glitch"
    case classic = "classic"

    var id: String { rawValue }

    var alternateIconName: String? {
        switch self {
        case .neon: return nil
        case .glitch: return "AppIconGlitch"
        case .classic: return "AppIconClassic"
        }
    }

    var title: String {
        switch self {
        case .neon: return "Neon Home"
        case .glitch: return "Cyber Glitch"
        case .classic: return "Classic"
        }
    }

    var previewImage: String {
        switch self {
        case .neon: return "IconPreviewNeon"
        case .glitch: return "IconPreviewGlitch"
        case .classic: return "IconPreviewClassic"
        }
    }

    static func from(alternateName: String?) -> HubAppIconOption {
        switch alternateName {
        case "AppIconGlitch": return .glitch
        case "AppIconClassic": return .classic
        default: return .neon
        }
    }
}

struct UtilitiesView: View {
    @EnvironmentObject private var store: HubStore
    @Environment(\.openURL) private var openURL
    @State private var showSettings = false
    @State private var showShare = false
    @State private var activeIcon: HubAppIconOption = HubAppIconOption.from(alternateName: UIApplication.shared.alternateIconName)
    @State private var isSwitchingIcon = false
    @State private var iconErrorMessage: String? = nil

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.0.0"
    }
    private var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
    private var currentBuildInt: Int {
        Int(currentBuild) ?? 0
    }

    // Filter out removed apps: Nam Hùng TV 4K, Loa & Bộ Đàm Mini, FPT 650, PS4, HUB Mobile (iOS)
    private var visibleApps: [HubAppItem] {
        store.apps.filter { app in
            let id = app.id.lowercased()
            let name = app.name.lowercased()
            let url = app.url.lowercased()
            if id.contains("tv") || name.contains("tv 4k") || url.contains("/tv/") { return false }
            if id.contains("talk") || name.contains("bộ đàm") || url.contains("talk.html") { return false }
            if id.contains("fpt") || name.contains("fpt") || url.contains("/fpt/") { return false }
            if id.contains("ps4") || name.contains("ps4") || url.contains("ps4.html") { return false }
            if id.contains("mobile") || name.contains("hub mobile") || url.contains("/mobile/") { return false }
            return true
        }
    }

    private let twoColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        CyberGlitchHeader(
                            nodeTag: "// HUNG.NEXUS · SYSTEM CORE",
                            statusText: "v\(currentVersion) · B\(currentBuild)",
                            statusColor: CyberTheme.yellow,
                            title: "TIỆN ÍCH",
                            subtitle: "ĐIỀU KHIỂN NHANH · CHỦ SỞ HỮU: HÙNG",
                            subtitleColor: CyberTheme.green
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

                        // 1. Compact Horizontal 8-Theme Strip
                        VStack(alignment: .leading, spacing: 8) {
                            CyberSectionHeader(
                                title: "// GIAO DIỆN · 8 THEMES",
                                trailing: store.appTheme.displayName.uppercased(),
                                accent: CyberTheme.magenta
                            )

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(AppTheme.allCases) { theme in
                                        let isSelected = store.appTheme == theme
                                        let p = theme.palette
                                        Button {
                                            store.hapticImpact(.medium)
                                            withAnimation(.easeInOut(duration: 0.20)) {
                                                store.appTheme = theme
                                            }
                                        } label: {
                                            HStack(spacing: 7) {
                                                Image(systemName: theme.icon)
                                                    .font(.system(size: 11.5, weight: .bold))
                                                    .foregroundStyle(isSelected ? CyberTheme.cyan : p.cyan)
                                                Text(theme.displayName)
                                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                                    .foregroundStyle(CyberTheme.textPrimary)
                                                    .lineLimit(1)
                                                HStack(spacing: 3) {
                                                    Circle().fill(p.cyan).frame(width: 6, height: 6)
                                                    Circle().fill(p.magenta).frame(width: 6, height: 6)
                                                    Circle().fill(p.yellow).frame(width: 6, height: 6)
                                                }
                                            }
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 8)
                                            .background(
                                                CyberChamferShape(cut: 8)
                                                    .fill(isSelected ? CyberTheme.cardAlt : CyberTheme.cardBg)
                                            )
                                            .overlay(
                                                CyberChamferShape(cut: 8)
                                                    .stroke(isSelected ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: isSelected ? 1.6 : 0.9)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 1)
                            }
                        }

                        // 1b. App Icon Selector (iOS Alternate Icons)
                        VStack(alignment: .leading, spacing: 8) {
                            CyberSectionHeader(
                                title: "// ICON ỨNG DỤNG",
                                trailing: activeIcon.title.uppercased(),
                                accent: CyberTheme.cyan
                            )

                            HStack(spacing: 10) {
                                ForEach(HubAppIconOption.allCases) { option in
                                    let isSelected = activeIcon == option
                                    Button {
                                        selectAppIcon(option)
                                    } label: {
                                        VStack(spacing: 6) {
                                            ZStack(alignment: .topTrailing) {
                                                Image(option.previewImage)
                                                    .resizable()
                                                    .scaledToFill()
                                                    .frame(width: 58, height: 58)
                                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                            .stroke(isSelected ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: isSelected ? 2 : 1)
                                                    )

                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 16, weight: .bold))
                                                        .foregroundStyle(CyberTheme.cyan)
                                                        .background(Circle().fill(CyberTheme.cardBg))
                                                        .offset(x: 4, y: -4)
                                                }
                                            }

                                            Text(option.title)
                                                .font(.system(size: 10.5, weight: isSelected ? .black : .semibold, design: .rounded))
                                                .foregroundStyle(isSelected ? CyberTheme.cyan : CyberTheme.textPrimary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            CyberChamferShape(cut: 10)
                                                .fill(isSelected ? CyberTheme.cardAlt : CyberTheme.cardBg)
                                        )
                                        .overlay(
                                            CyberChamferShape(cut: 10)
                                                .stroke(isSelected ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: isSelected ? 1.5 : 0.9)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSwitchingIcon)
                                }
                            }

                            if let err = iconErrorMessage {
                                Text(err)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.red)
                            }
                        }
                        .onAppear {
                            activeIcon = HubAppIconOption.from(alternateName: UIApplication.shared.alternateIconName)
                        }

                        // 2. Compact 2x2 Grid for Native System Utilities
                        VStack(alignment: .leading, spacing: 8) {
                            CyberSectionHeader(title: "// TIỆN ÍCH HỆ THỐNG", accent: CyberTheme.cyan)

                            LazyVGrid(columns: twoColumns, spacing: 10) {
                                NavigationLink {
                                    AdGuardView()
                                } label: {
                                    utilityCompactTile(
                                        icon: "shield.lefthalf.filled",
                                        accent: CyberTheme.green,
                                        title: "AdGuard Home",
                                        subtitle: "IP tĩnh & DNS LAN"
                                    )
                                }
                                .buttonStyle(.plain)

                                NavigationLink {
                                    POSLicenseView()
                                } label: {
                                    utilityCompactTile(
                                        icon: "qrcode.viewfinder",
                                        accent: CyberTheme.orange,
                                        title: "Bản Quyền POS",
                                        subtitle: "Quét QR & Key Offline"
                                    )
                                }
                                .buttonStyle(.plain)

                                NavigationLink {
                                    IntercomView()
                                } label: {
                                    utilityCompactTile(
                                        icon: "mic.fill",
                                        accent: CyberTheme.magenta,
                                        title: "Bộ Đàm Mini",
                                        subtitle: "Nói loa & Giọng AI"
                                    )
                                }
                                .buttonStyle(.plain)

                                Button {
                                    showShare = true
                                } label: {
                                    utilityCompactTile(
                                        icon: "folder.fill",
                                        accent: CyberTheme.yellow,
                                        title: "Kho Share",
                                        subtitle: "Up / Down / Xóa file"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // 3. Compact 2-Column Grid for Web Apps & LAN Services
                        VStack(alignment: .leading, spacing: 8) {
                            CyberSectionHeader(title: "// ỨNG DỤNG & DỊCH VỤ", accent: CyberTheme.green)

                            if visibleApps.isEmpty {
                                PlaceholderCard(text: "// ĐANG QUÉT DANH SÁCH DỊCH VỤ LAN...")
                            } else {
                                let gridApps = visibleApps.filter { !$0.id.lowercased().contains("share") }
                                LazyVGrid(columns: twoColumns, spacing: 10) {
                                    ForEach(gridApps) { app in
                                        let accent = colorForApp(app)
                                        Button {
                                            openHubApp(app)
                                        } label: {
                                            CyberPanelCard(accent: accent, cut: 11, paddingH: 11, paddingV: 10) {
                                                VStack(alignment: .leading, spacing: 7) {
                                                    HStack(spacing: 6) {
                                                        ZStack {
                                                            CyberChamferShape(cut: 6)
                                                                .fill(accent.opacity(0.16))
                                                                .frame(width: 28, height: 28)
                                                                .overlay(CyberChamferShape(cut: 6).stroke(accent.opacity(0.5), lineWidth: 0.9))
                                                            Image(systemName: sfSymbolForApp(app))
                                                                .font(.system(size: 13, weight: .bold))
                                                                .foregroundStyle(accent)
                                                        }
                                                        Spacer()
                                                        if app.port != nil {
                                                            Circle()
                                                                .fill((app.online ?? true) ? CyberTheme.green : CyberTheme.muted.opacity(0.4))
                                                                .frame(width: 7, height: 7)
                                                        }
                                                        Image(systemName: "arrow.up.right")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .foregroundStyle(accent)
                                                    }

                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(app.name)
                                                            .font(.system(size: 13, weight: .bold))
                                                            .foregroundStyle(CyberTheme.textPrimary)
                                                            .lineLimit(1)
                                                        if let desc = app.desc, !desc.isEmpty {
                                                            Text(desc)
                                                                .font(.system(size: 10))
                                                                .foregroundStyle(CyberTheme.muted)
                                                                .lineLimit(1)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        // 4. Unified Compact System & SideStore Card
                        Button {
                            showSettings = true
                        } label: {
                            CyberPanelCard(accent: CyberTheme.cyan, cut: 12, paddingH: 12, paddingV: 11) {
                                HStack(spacing: 11) {
                                    ZStack {
                                        CyberChamferShape(cut: 7)
                                            .fill(CyberTheme.cyan.opacity(0.16))
                                            .frame(width: 34, height: 34)
                                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cyan.opacity(0.55), lineWidth: 1))
                                        Image(systemName: "gearshape.fill")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(CyberTheme.cyan)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("COMMANDER: HÙNG")
                                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                            .foregroundStyle(CyberTheme.textPrimary)
                                        Text("THEME: \(store.appTheme.displayName.uppercased())")
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text("CÀI ĐẶT · v\(currentVersion)")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced).monospacedDigit())
                                            .foregroundStyle(CyberTheme.yellow)
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.bold())
                                            .foregroundStyle(CyberTheme.yellow)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 22)
                }

                CyberScanlines(opacity: 0.10)
            }
            .refreshable {
                await store.fetchApps()
            }
            .sheet(isPresented: $showSettings) {
                HubSettingsSheet(currentVersion: currentVersion, currentBuild: currentBuild)
                    .environmentObject(store)
            }
            .fullScreenCover(isPresented: $showShare) {
                ShareView()
            }
        }

    @ViewBuilder
    private func utilityCompactTile(icon: String, accent: Color, title: String, subtitle: String) -> some View {
        CyberPanelCard(accent: accent, cut: 12, paddingH: 11, paddingV: 11) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ZStack {
                        CyberChamferShape(cut: 7)
                            .fill(accent.opacity(0.16))
                            .frame(width: 32, height: 32)
                            .overlay(CyberChamferShape(cut: 7).stroke(accent.opacity(0.6), lineWidth: 1))
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(accent)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(accent.opacity(0.85))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(CyberTheme.muted)
                        .lineLimit(1)
                }
            }
        }
    }

    private func selectAppIcon(_ option: HubAppIconOption) {
        guard option != activeIcon else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            iconErrorMessage = "Thiết bị không hỗ trợ đổi icon"
            return
        }
        store.hapticImpact(.medium)
        isSwitchingIcon = true
        iconErrorMessage = nil
        UIApplication.shared.setAlternateIconName(option.alternateIconName) { error in
            DispatchQueue.main.async {
                self.isSwitchingIcon = false
                if let error {
                    self.iconErrorMessage = error.localizedDescription
                    self.store.hapticError()
                } else {
                    self.activeIcon = option
                    self.store.hapticSuccess()
                }
            }
        }
    }

    private func openHubApp(_ app: HubAppItem) {
        let id = app.id.lowercased()
        let name = app.name.lowercased()

        // Nam Hùng POS -> open native CH Nam Hùng SwiftUI app via namhungpos://
        if id.contains("pos") || name.contains("nam hùng pos") {
            if let schemeURL = URL(string: "namhungpos://open"), UIApplication.shared.canOpenURL(schemeURL) {
                openURL(schemeURL)
                return
            }
        }

        // DVR-HIK -> open Hik-Connect iOS app
        if id.contains("hik") || id.contains("dvr") || name.contains("dvr-hik") {
            for scheme in ["hikconnect://", "hik-connect://"] {
                if let u = URL(string: scheme), UIApplication.shared.canOpenURL(u) {
                    openURL(u)
                    return
                }
            }
        }

        let host = URL(string: store.serverURL)?.host ?? "home.namhung.site"
        let resolved = app.url.replacingOccurrences(of: "{host}", with: host)
        if let url = URL(string: resolved) {
            openURL(url)
        }
    }

    private func sfSymbolForApp(_ app: HubAppItem) -> String {
        let id = app.id.lowercased()
        let name = app.name.lowercased()
        if id.contains("pos") { return "cart.fill" }
        if id.contains("frigate") || id.contains("dvr") || name.contains("hik") { return "video.fill" }
        if id.contains("adguard") { return "shield.fill" }
        if id.contains("has") || id.contains("home") { return "house.fill" }
        if id.contains("cups") { return "printer.fill" }
        if name.contains("modem") { return "wifi.router.fill" }
        return "globe"
    }

    private func colorForApp(_ app: HubAppItem) -> Color {
        let id = app.id.lowercased()
        if id.contains("pos") { return CyberTheme.orange }
        if id.contains("frigate") || id.contains("dvr") { return CyberTheme.magenta }
        if id.contains("adguard") { return CyberTheme.green }
        if id.contains("has") { return CyberTheme.cyan }
        return CyberTheme.yellow
    }
}

struct HubSettingsSheet: View {
    let currentVersion: String
    let currentBuild: String
    @EnvironmentObject private var store: HubStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL: String = ""
    @State private var isCheckingUpdate: Bool = false

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// HUNG.NEXUS · SETTINGS")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text("MÁY CHỦ & SIDESTORE")
                            .font(.system(size: 19, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("XONG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        CyberPanelCard(accent: CyberTheme.cyan, cut: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                CyberSectionHeader(title: "// KẾT NỐI MÁY CHỦ", accent: CyberTheme.cyan)
                                TextField("https://home.namhung.site", text: $draftURL)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.cyan)

                                Button {
                                    let cleaned = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !cleaned.isEmpty {
                                        store.serverURL = cleaned
                                        Task { await store.checkAuthAndLoad() }
                                    }
                                } label: {
                                    Text("LƯU & KẾT NỐI LẠI")
                                        .font(.system(size: 12, weight: .black, design: .monospaced))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.cyan.opacity(0.20)))
                                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.75), lineWidth: 1.1))
                                        .foregroundStyle(CyberTheme.cyan)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        CyberPanelCard(accent: CyberTheme.yellow, cut: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                CyberSectionHeader(title: "// CẬP NHẬT QUA SIDESTORE", accent: CyberTheme.yellow)

                                HStack {
                                    Text("PHIÊN BẢN HIỆN TẠI")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.muted)
                                    Spacer()
                                    Text("v\(currentVersion) (Build \(currentBuild))")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textPrimary)
                                }

                                if let rel = store.latestRelease, rel.available == true {
                                    HStack {
                                        Text("BẢN MỚI NHẤT SERVER")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                        Spacer()
                                        Text("v\(rel.version ?? "?") (Build \(rel.build ?? 0))")
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.green)
                                    }
                                    if let notes = rel.notes, !notes.isEmpty {
                                        Text(notes)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(CyberTheme.softText.opacity(0.82))
                                    }
                                }

                                Button {
                                    isCheckingUpdate = true
                                    Task {
                                        await store.checkIOSUpdate()
                                        isCheckingUpdate = false
                                    }
                                } label: {
                                    HStack {
                                        Text("KIỂM TRA BẢN CẬP NHẬT")
                                        Spacer()
                                        if isCheckingUpdate {
                                            ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                                        }
                                    }
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(CyberChamferShape(cut: 9).fill(CyberTheme.bg.opacity(0.9)))
                                    .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.6), lineWidth: 1))
                                    .foregroundStyle(CyberTheme.cyan)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.openSideStoreUpdate()
                                } label: {
                                    Text("CẬP NHẬT / MỞ TRONG SIDESTORE")
                                        .font(.system(size: 12, weight: .black, design: .monospaced))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.yellow.opacity(0.20)))
                                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.yellow.opacity(0.8), lineWidth: 1.1))
                                        .foregroundStyle(CyberTheme.yellow)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
            }

            CyberScanlines(opacity: 0.10)
        }
        .onAppear {
            draftURL = store.serverURL
            Task { await store.checkIOSUpdate() }
        }
    }
}
