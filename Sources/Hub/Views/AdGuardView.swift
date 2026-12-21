import SwiftUI

enum AdGuardDeviceFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case dynamic = "Chưa tĩnh"
    case staticOnly = "Đã tĩnh"
    case online = "Online"
    var id: String { rawValue }
}

struct AdGuardEditTarget: Identifiable {
    let id = UUID()
    let ip: String
    let mac: String
    let hostname: String
    let isStatic: Bool
}

struct AdGuardView: View {
    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @State private var filter: AdGuardDeviceFilter = .all
    @State private var searchText: String = ""
    @State private var busyDeviceId: String? = nil
    @State private var editTarget: AdGuardEditTarget? = nil
    @State private var bannerMsg: String? = nil
    @State private var bannerIsError: Bool = false

    private var data: AdGuardDevicesResponse? { store.adguardDevices }

    private var filteredDevices: [AdGuardDeviceItem] {
        let all = data?.devices ?? []
        let byFilter: [AdGuardDeviceItem] = {
            switch filter {
            case .all: return all
            case .dynamic: return all.filter { !$0.isStatic }
            case .staticOnly: return all.filter { $0.isStatic }
            case .online: return all.filter { $0.isOnline }
            }
        }()
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byFilter }
        return byFilter.filter {
            $0.hostname.lowercased().contains(q)
                || $0.ip.lowercased().contains(q)
                || $0.mac.lowercased().contains(q)
        }
    }

    var body: some View {
        let theme = AppThemeManager.current
        let isProtected = data?.protectionEnabled ?? true
        let cyanBtnInk: Color = (theme.isLightBackdrop || theme == .ps5) ? Color.white : CyberTheme.bg
        let yellowBtnInk: Color = theme.isLightBackdrop ? Color.white : CyberTheme.bg

        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                // Top Navigation & Status Bar
                HStack(spacing: 10) {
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
                        .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("// HUNG.NEXUS · DHCP & DNS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text("ADGUARD HOME")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }

                    Spacer()

                    Button {
                        Task { await store.toggleAdGuardProtection(enabled: !isProtected) }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isProtected ? CyberTheme.green : CyberTheme.red)
                                .frame(width: 7, height: 7)
                            Text(isProtected ? "BẢO VỆ: BẬT" : "BẢO VỆ: TẮT")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                        }
                        .foregroundStyle(isProtected ? CyberTheme.green : CyberTheme.red)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                        .overlay(CyberChamferShape(cut: 7).stroke((isProtected ? CyberTheme.green : CyberTheme.red).opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        // 1. Compact KPI Row
                        HStack(spacing: 9) {
                            compactStatCard(
                                label: "THIẾT BỊ LAN",
                                value: "\(data?.totalDevices ?? 0)",
                                sub: "\(data?.onlineCount ?? 0) ONLINE",
                                accent: CyberTheme.cyan
                            )
                            compactStatCard(
                                label: "ĐÃ SET TĨNH",
                                value: "\(data?.staticCount ?? 0)",
                                sub: (data?.dhcpEnabled ?? false) ? "DHCP ACTIVE" : "DHCP OFF",
                                accent: CyberTheme.green
                            )
                            compactStatCard(
                                label: "CHẶN ADS",
                                value: String(format: "%.1f%%", data?.blockedPercent ?? 0),
                                sub: "\(data?.blockedQueries ?? 0) LƯỢT",
                                accent: CyberTheme.yellow
                            )
                        }

                        if let bannerMsg {
                            CyberPanelCard(accent: bannerIsError ? CyberTheme.red : CyberTheme.green, cut: 10, paddingH: 12, paddingV: 9) {
                                HStack(spacing: 8) {
                                    Image(systemName: bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                                        .foregroundStyle(bannerIsError ? CyberTheme.red : CyberTheme.green)
                                    Text(bannerMsg)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textPrimary)
                                    Spacer()
                                    Button {
                                        self.bannerMsg = nil
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption2.bold())
                                            .foregroundStyle(CyberTheme.muted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 2. Filter Bar + Search + Add Custom Static Lease
                        CyberSegmentedBar(
                            options: AdGuardDeviceFilter.allCases.map { ($0, $0.rawValue.uppercased()) },
                            selection: $filter,
                            accent: CyberTheme.cyan
                        )

                        HStack(spacing: 8) {
                            HStack(spacing: 7) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CyberTheme.muted)
                                TextField("Tìm tên máy, IP hoặc MAC...", text: $searchText)
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                if !searchText.isEmpty {
                                    Button {
                                        searchText = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(CyberTheme.muted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cardBorder, lineWidth: 1))

                            Button {
                                editTarget = AdGuardEditTarget(ip: "192.168.1.", mac: "", hostname: "", isStatic: false)
                            } label: {
                                Label("THÊM", systemImage: "plus")
                                    .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(cyanBtnInk)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(CyberChamferShape(cut: 9).fill(CyberTheme.cyan))
                            }
                            .buttonStyle(.plain)
                        }

                        // 3. Managed LAN Devices List
                        CyberSectionHeader(
                            title: "// MÁY TÍNH & THIẾT BỊ QUẢN LÝ",
                            trailing: "\(filteredDevices.count) THIẾT BỊ",
                            accent: CyberTheme.cyan
                        )

                        if data == nil {
                            PlaceholderCard(text: "// ĐANG QUÉT DANH SÁCH MÁY ADGUARD HOME...")
                        } else if filteredDevices.isEmpty {
                            CyberPanelCard(accent: CyberTheme.muted, cut: 12) {
                                Text("Không có thiết bị nào khớp bộ lọc.")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                            }
                        } else {
                            LazyVStack(spacing: 9) {
                                ForEach(filteredDevices) { dev in
                                    deviceRow(dev, btnInk: yellowBtnInk)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    await store.fetchAdGuardDevices()
                }
            }

            CyberScanlines(opacity: 0.10)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.fetchAdGuardDevices()
        }
        .sheet(item: $editTarget) { target in
            AdGuardStaticEditSheet(target: target) { msg, isErr in
                bannerMsg = msg
                bannerIsError = isErr
            }
            .environmentObject(store)
        }
    }

    @ViewBuilder
    private func compactStatCard(label: String, value: String, sub: String, accent: Color) -> some View {
        CyberPanelCard(accent: accent, cut: 11, paddingH: 10, paddingV: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 20, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(sub)
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CyberTheme.muted)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func deviceRow(_ dev: AdGuardDeviceItem, btnInk: Color) -> some View {
        let accent: Color = dev.isStatic ? CyberTheme.green : CyberTheme.yellow
        let isBusy = busyDeviceId == dev.id

        CyberPanelCard(accent: accent, cut: 12, paddingH: 12, paddingV: 10) {
            HStack(spacing: 10) {
                // Device Icon Badge
                ZStack {
                    CyberChamferShape(cut: 8)
                        .fill(accent.opacity(0.14))
                        .frame(width: 38, height: 38)
                        .overlay(CyberChamferShape(cut: 8).stroke(accent.opacity(0.45), lineWidth: 1))
                    Image(systemName: iconForDevice(dev))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent)
                }

                // Hostname + IP + MAC
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(dev.isOnline ? CyberTheme.green : CyberTheme.muted.opacity(0.45))
                            .frame(width: 7, height: 7)
                        Text(dev.hostname)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Text(dev.ip)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.cyan)
                        if !dev.mac.isEmpty {
                            Text("· \(dev.mac.uppercased())")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }

                Spacer(minLength: 4)

                // Set Static / Edit Static Actions
                if dev.isStatic {
                    VStack(alignment: .trailing, spacing: 5) {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("ĐÃ TĨNH")
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                        }
                        .foregroundStyle(CyberTheme.green)

                        Button {
                            editTarget = AdGuardEditTarget(ip: dev.ip, mac: dev.mac, hostname: dev.hostname, isStatic: true)
                        } label: {
                            Text("SỬA IP")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(CyberChamferShape(cut: 5).fill(CyberTheme.cyan.opacity(0.14)))
                                .overlay(CyberChamferShape(cut: 5).stroke(CyberTheme.cyan.opacity(0.55), lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                } else if !dev.mac.isEmpty {
                    HStack(spacing: 6) {
                        Button {
                            quickSetStatic(dev)
                        } label: {
                            HStack(spacing: 4) {
                                if isBusy {
                                    ProgressView().controlSize(.mini).tint(btnInk)
                                } else {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                Text(isBusy ? "..." : "SET TĨNH")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                            }
                            .foregroundStyle(btnInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.yellow))
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)

                        Button {
                            editTarget = AdGuardEditTarget(ip: dev.ip, mac: dev.mac, hostname: dev.hostname, isStatic: false)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CyberTheme.muted)
                                .padding(7)
                                .background(CyberChamferShape(cut: 7).fill(CyberTheme.bg.opacity(0.85)))
                                .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cardBorder, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Button {
                        editTarget = AdGuardEditTarget(ip: dev.ip, mac: "", hostname: dev.hostname, isStatic: false)
                    } label: {
                        Text("NHẬP MAC")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(CyberChamferShape(cut: 6).fill(CyberTheme.yellow.opacity(0.14)))
                            .overlay(CyberChamferShape(cut: 6).stroke(CyberTheme.yellow.opacity(0.6), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func quickSetStatic(_ dev: AdGuardDeviceItem) {
        busyDeviceId = dev.id
        bannerMsg = nil
        Task {
            let (ok, msg) = await store.setAdGuardStaticLease(mac: dev.mac, ip: dev.ip, hostname: dev.hostname)
            busyDeviceId = nil
            bannerMsg = msg
            bannerIsError = !ok
        }
    }

    private func iconForDevice(_ dev: AdGuardDeviceItem) -> String {
        let name = dev.hostname.lowercased()
        if name.contains("ubuntu") || name.contains("server") { return "server.rack" }
        if name.contains("pc") || name.contains("x470") || name.contains("desktop") { return "desktopcomputer" }
        if name.contains("cam") || name.contains("hik") || name.contains("nvr") { return "video.fill" }
        if name.contains("tv") || name.contains("lg") || name.contains("fpt") { return "tv.fill" }
        if name.contains("ps4") { return "gamecontroller.fill" }
        if name.contains("deye") || name.contains("solar") { return "sun.max.fill" }
        if name.contains("zte") || name.contains("zxhn") || name.contains("router") { return "wifi.router.fill" }
        if name.contains("espressif") || name.contains("hass") { return "house.fill" }
        return "network"
    }
}

// MARK: - Edit / Assign Custom Static IP Sheet
struct AdGuardStaticEditSheet: View {
    let target: AdGuardEditTarget
    let onDone: (String, Bool) -> Void

    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @State private var hostname: String = ""
    @State private var ip: String = ""
    @State private var mac: String = ""
    @State private var isSaving: Bool = false
    @State private var errorText: String? = nil

    var body: some View {
        let theme = AppThemeManager.current
        let solidInk: Color = (theme.isLightBackdrop || theme == .ps5) ? Color.white : CyberTheme.bg

        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// ADGUARD DHCP · STATIC LEASE")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text(target.isStatic ? "CHỈNH SỬA IP TĨNH" : "GÁN IP TĨNH MỚI")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Text("ĐÓNG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 12)

                CyberPanelCard(accent: CyberTheme.cyan, cut: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("// TÊN THIẾT BỊ (HOSTNAME)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                            TextField("VD: nam-hung-pc", text: $hostname)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .cyberInput(accent: CyberTheme.cyan)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("// ĐỊA CHỈ IP CỐ ĐỊNH (LAN)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.yellow)
                            TextField("192.168.1.25", text: $ip)
                                .keyboardType(.numbersAndPunctuation)
                                .autocorrectionDisabled()
                                .cyberInput(accent: CyberTheme.yellow)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("// ĐỊA CHỈ MAC")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)
                            TextField("aa:bb:cc:dd:ee:ff", text: $mac)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .cyberInput(accent: CyberTheme.muted)
                        }

                        if let errorText {
                            Text("⚠️ \(errorText)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CyberTheme.red)
                        }
                    }
                }

                Button {
                    save()
                } label: {
                    HStack(spacing: 8) {
                        if isSaving { ProgressView().controlSize(.small).tint(solidInk) }
                        Text("LƯU CẤU HÌNH IP TĨNH")
                            .font(.system(size: 12.5, weight: .black, design: .monospaced))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(CyberChamferShape(cut: 10).fill(CyberTheme.cyan))
                    .foregroundStyle(solidInk)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)

                if target.isStatic {
                    Button {
                        remove()
                    } label: {
                        Text("GỠ IP TĨNH KHỎI ADGUARD")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(CyberChamferShape(cut: 10).fill(CyberTheme.red.opacity(0.16)))
                            .overlay(CyberChamferShape(cut: 10).stroke(CyberTheme.red.opacity(0.65), lineWidth: 1))
                            .foregroundStyle(CyberTheme.red)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                }

                Spacer()
            }
            .padding(.horizontal, 16)

            CyberScanlines(opacity: 0.10)
        }
        .onAppear {
            hostname = target.hostname
            ip = target.ip
            mac = target.mac
        }
    }

    private func save() {
        isSaving = true
        errorText = nil
        Task {
            let (ok, msg) = await store.setAdGuardStaticLease(mac: mac, ip: ip, hostname: hostname)
            isSaving = false
            if ok {
                onDone(msg, false)
                dismiss()
            } else {
                errorText = msg
            }
        }
    }

    private func remove() {
        isSaving = true
        Task {
            let ok = await store.removeAdGuardStaticLease(mac: target.mac, ip: target.ip, hostname: target.hostname)
            isSaving = false
            if ok {
                onDone("Đã gỡ IP tĩnh \(target.ip) (\(target.hostname))", false)
                dismiss()
            } else {
                errorText = "Không thể gỡ IP tĩnh"
            }
        }
    }
}
