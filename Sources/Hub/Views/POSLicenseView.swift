import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

struct POSLicenseView: View {
    @EnvironmentObject private var store: HubStore
    @StateObject private var service = POSLicenseService()

    @State private var searchText: String = ""
    @State private var showQRScanner: Bool = false
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var draftQR: POSActivationQR?
    @State private var showManualEntry: Bool = false
    @State private var selectedItem: POSLicenseItem?
    @State private var lastPushResult: POSLanPushResult?
    @State private var scanBannerError: String?

    private var filteredItems: [POSLicenseItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return service.items }
        return service.items.filter { item in
            item.store_name.lowercased().contains(q)
                || item.machine_code.lowercased().contains(q)
                || (item.phone ?? "").lowercased().contains(q)
                || (item.note ?? "").lowercased().contains(q)
                || item.license_id.lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    CyberGlitchHeader(
                        nodeTag: "// HUNG.NEXUS · POS KEYGEN",
                        statusText: service.vaultReady ? "KEYCHAIN READY" : "SYNC NEEDED",
                        statusColor: service.vaultReady ? CyberTheme.green : CyberTheme.yellow,
                        title: "BẢN QUYỀN POS",
                        subtitle: "QUÉT QR MÁY KHÁCH • TAILSCALE & KEYCHAIN OFFLINE",
                        subtitleColor: CyberTheme.cyan
                    )

                    statusStatusCard

                    if let scanBannerError, !scanBannerError.isEmpty {
                        CyberPanelCard(accent: CyberTheme.red, cut: 11, paddingH: 12, paddingV: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(CyberTheme.red)
                                Text(scanBannerError)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                Spacer()
                                Button {
                                    self.scanBannerError = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(CyberTheme.muted)
                                }
                            }
                        }
                    }

                    // Primary Scanner Actions
                    VStack(alignment: .leading, spacing: 10) {
                        CyberSectionHeader(title: "// QUÉT & KÍCH HOẠT", accent: CyberTheme.orange)

                        Button {
                            store.hapticImpact(.medium)
                            scanBannerError = nil
                            showQRScanner = true
                        } label: {
                            CyberPanelCard(accent: CyberTheme.orange, cut: 13, glow: true, paddingH: 14, paddingV: 14) {
                                HStack(spacing: 12) {
                                    ZStack {
                                        CyberChamferShape(cut: 9)
                                            .fill(CyberTheme.orange.opacity(0.22))
                                            .frame(width: 44, height: 44)
                                            .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.orange, lineWidth: 1.2))
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.system(size: 22, weight: .bold))
                                            .foregroundStyle(CyberTheme.orange)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("QUÉT QR MÀN HÌNH KHÁCH")
                                            .font(.system(size: 13.5, weight: .black, design: .monospaced))
                                            .foregroundStyle(CyberTheme.textPrimary)
                                        Text("Tự nhận Mã Máy + IP LAN → Bắn kích hoạt qua Wi-Fi (hoặc Offline)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(CyberTheme.softText.opacity(0.82))
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(CyberTheme.orange)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                                CyberPanelCard(accent: CyberTheme.cyan, cut: 11, paddingH: 12, paddingV: 11) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "photo.on.rectangle.angled")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(CyberTheme.cyan)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("ẢNH QR ZALO")
                                                .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                                .foregroundStyle(CyberTheme.textPrimary)
                                            Text("Chọn từ thư viện")
                                                .font(.system(size: 10))
                                                .foregroundStyle(CyberTheme.muted)
                                        }
                                        Spacer()
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.hapticImpact(.light)
                                scanBannerError = nil
                                showManualEntry = true
                            } label: {
                                CyberPanelCard(accent: CyberTheme.magenta, cut: 11, paddingH: 12, paddingV: 11) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "keyboard.fill")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(CyberTheme.magenta)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("NHẬP MÃ TAY")
                                                .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                                .foregroundStyle(CyberTheme.textPrimary)
                                            Text("Dán mã POS1-...")
                                                .font(.system(size: 10))
                                                .foregroundStyle(CyberTheme.muted)
                                        }
                                        Spacer()
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Customer Ledger
                    VStack(alignment: .leading, spacing: 10) {
                        CyberSectionHeader(
                            title: "// SỔ KHÁCH HÀNG POS",
                            trailing: "\(service.items.count) MÁY",
                            accent: CyberTheme.green
                        )

                        TextField("Tìm tên tiệm, SĐT, mã máy POS1-...", text: $searchText)
                            .autocorrectionDisabled()
                            .cyberInput(accent: CyberTheme.green)

                        if filteredItems.isEmpty {
                            CyberPanelCard(accent: CyberTheme.muted, cut: 12) {
                                Text(service.items.isEmpty
                                    ? "// CHƯA CÓ MÁY KHÁCH NÀO ĐƯỢC CẤP KEY. BẤM 'QUÉT QR MÀN HÌNH KHÁCH' ĐỂ BẮT ĐẦU."
                                    : "// KHÔNG TÌM THẤY KHÁCH HÀNG PHÙ HỢP.")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                            }
                        } else {
                            ForEach(filteredItems) { item in
                                Button {
                                    store.hapticImpact(.light)
                                    lastPushResult = nil
                                    selectedItem = item
                                } label: {
                                    customerLedgerRow(item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }

            CyberScanlines(opacity: 0.08)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await service.syncWithServer(primaryBaseURL: store.serverURL)
        }
        .refreshable {
            await service.syncWithServer(primaryBaseURL: store.serverURL)
        }
        .onChange(of: pickedPhotoItem) { newItem in
            guard let newItem else { return }
            Task {
                await handlePickedPhoto(newItem)
            }
        }
        .fullScreenCover(isPresented: $showQRScanner) {
            POSQRScannerSheet { code in
                showQRScanner = false
                if let parsed = POSActivationQR.parse(code) {
                    draftQR = parsed
                } else {
                    scanBannerError = "Mã QR không phải định dạng kích hoạt POS (thiếu POS1-...)."
                }
            }
        }
        .sheet(item: $draftQR) { qr in
            POSIssueFormSheet(
                qr: qr,
                existingForMachine: service.items.first(where: { $0.machine_code == qr.machineCode }),
                service: service,
                primaryBaseURL: store.serverURL
            ) { outcome in
                draftQR = nil
                lastPushResult = outcome.lanPush
                selectedItem = outcome.item
            }
        }
        .sheet(isPresented: $showManualEntry) {
            POSIssueFormSheet(
                qr: nil,
                existingForMachine: nil,
                service: service,
                primaryBaseURL: store.serverURL
            ) { outcome in
                showManualEntry = false
                lastPushResult = outcome.lanPush
                selectedItem = outcome.item
            }
        }
        .sheet(item: $selectedItem) { item in
            POSDeliveryResultSheet(
                item: item,
                initialPushResult: lastPushResult,
                service: service,
                primaryBaseURL: store.serverURL,
                onReissue: {
                    let fakeQR = POSActivationQR(
                        rawPayload: item.machine_code,
                        machineCode: item.machine_code,
                        lanTargets: item.lan_ips ?? [],
                        hostname: item.hostname ?? ""
                    )
                    selectedItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        draftQR = fakeQR
                    }
                },
                onDeleted: {
                    selectedItem = nil
                }
            )
        }
    }

    private var statusStatusCard: some View {
        CyberPanelCard(accent: service.serverReachable ? CyberTheme.green : CyberTheme.yellow, cut: 12, paddingH: 12, paddingV: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(service.serverReachable ? CyberTheme.green : CyberTheme.yellow)
                    .frame(width: 9, height: 9)
                    .shadow(color: service.serverReachable ? CyberTheme.green : CyberTheme.yellow, radius: 5)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(service.activeEndpointLabel) • \(service.vaultReady ? "Keychain Offline Sẵn Sàng" : "Chưa có Khóa")")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .lineLimit(1)
                    if service.pendingSyncCount > 0 {
                        Text("⏳ Còn \(service.pendingSyncCount) key cấp offline chờ đồng bộ về Server")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                    } else if let err = service.lastError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(CyberTheme.red)
                            .lineLimit(2)
                    } else {
                        Text("Tự ưu tiên Tailscale 100.113.97.94 • Đẩy LAN qua Wi-Fi trực tiếp")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(CyberTheme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button {
                    Task { await service.syncWithServer(primaryBaseURL: store.serverURL) }
                } label: {
                    if service.isSyncing {
                        ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CyberTheme.cyan)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func customerLedgerRow(_ item: POSLicenseItem) -> some View {
        let accent: Color = item.isExpired ? CyberTheme.red : CyberTheme.green
        return CyberPanelCard(accent: accent, cut: 12, paddingH: 12, paddingV: 11) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.store_name)
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(CyberTheme.textPrimary)
                        Text(item.machine_code)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer()
                    Text(item.isExpired ? "HẾT HẠN" : item.expiryDisplay)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(CyberChamferShape(cut: 6).fill(accent.opacity(0.16)))
                        .overlay(CyberChamferShape(cut: 6).stroke(accent.opacity(0.6), lineWidth: 1))
                }

                HStack(spacing: 10) {
                    if let phone = item.phone, !phone.isEmpty {
                        Label(phone, systemImage: "phone.fill")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(CyberTheme.muted)
                    }
                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 10.5))
                            .foregroundStyle(CyberTheme.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    if item.signed_offline == true {
                        Text("OFFLINE")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                    }
                    Image(systemName: "qrcode")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CyberTheme.cyan)
                }
            }
        }
    }

    private func handlePickedPhoto(_ photoItem: PhotosPickerItem) async {
        pickedPhotoItem = nil
        do {
            guard let data = try await photoItem.loadTransferable(type: Data.self),
                  let uiImg = UIImage(data: data) else {
                scanBannerError = "Không đọc được dữ liệu ảnh."
                return
            }
            let codes = POSLicenseCrypto.detectQRStrings(in: uiImg)
            for code in codes {
                if let parsed = POSActivationQR.parse(code) {
                    draftQR = parsed
                    scanBannerError = nil
                    store.hapticSuccess()
                    return
                }
            }
            scanBannerError = codes.isEmpty
                ? "Không tìm thấy mã QR nào trong ảnh chụp màn hình này."
                : "Ảnh có QR nhưng không phải mã cài đặt POS hợp lệ."
            store.hapticError()
        } catch {
            scanBannerError = "Lỗi đọc ảnh: \(error.localizedDescription)"
        }
    }
}

// MARK: - Issue Form Sheet
private enum ExpiryPreset: String, CaseIterable, Identifiable {
    case lifetime = "Vĩnh viễn"
    case oneYear = "1 Năm"
    case twoYears = "2 Năm"
    case trial15 = "Thử 15 ngày"
    case custom = "Chọn ngày"
    var id: String { rawValue }
}

struct POSIssueFormSheet: View {
    let qr: POSActivationQR?
    let existingForMachine: POSLicenseItem?
    @ObservedObject var service: POSLicenseService
    let primaryBaseURL: String
    let onIssued: (POSIssueOutcome) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var machineCode: String = ""
    @State private var storeName: String = ""
    @State private var phone: String = ""
    @State private var note: String = ""
    @State private var lanTargetsText: String = ""
    @State private var hostname: String = ""
    @State private var expiryPreset: ExpiryPreset = .lifetime
    @State private var customDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var isSubmitting: Bool = false
    @State private var errorMsg: String?

    private var computedExpiresAt: String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.dateFormat = "yyyy-MM-dd"
        switch expiryPreset {
        case .lifetime:
            return ""
        case .oneYear:
            return fmt.string(from: Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date())
        case .twoYears:
            return fmt.string(from: Calendar.current.date(byAdding: .year, value: 2, to: Date()) ?? Date())
        case .trial15:
            return fmt.string(from: Calendar.current.date(byAdding: .day, value: 15, to: Date()) ?? Date())
        case .custom:
            return fmt.string(from: customDate)
        }
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// CẤP BẢN QUYỀN MÁY CHỦ POS")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.orange)
                        Text(qr != nil ? "XÁC NHẬN KÍCH HOẠT QR" : "NHẬP MÃ MÁY THỦ CÔNG")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Text("HỦY ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.yellow.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        if let existing = existingForMachine {
                            CyberPanelCard(accent: CyberTheme.yellow, cut: 11, paddingH: 12, paddingV: 10) {
                                Text("⚡ Máy này từng cấp bản quyền cho: \(existing.store_name) (\(existing.issued_at?.prefix(10) ?? ""))")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.yellow)
                            }
                        }

                        CyberPanelCard(accent: CyberTheme.cyan, cut: 13) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("MÃ MÁY KHÁCH (POS1-...)")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.cyan)
                                TextField("POS1-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX", text: $machineCode)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .cyberInput(accent: CyberTheme.cyan)

                                if !hostname.isEmpty || !lanTargetsText.isEmpty {
                                    Text("MẠNG LAN MỤC TIÊU (ĐẨY TRỰC TIẾP QUA WI-FI):")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.muted)
                                    TextField("192.168.1.50:3000", text: $lanTargetsText)
                                        .keyboardType(.URL)
                                        .autocorrectionDisabled()
                                        .cyberInput(accent: CyberTheme.muted)
                                    if !hostname.isEmpty {
                                        Text("Tên máy Windows: \(hostname)")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                    }
                                }
                            }
                        }

                        CyberPanelCard(accent: CyberTheme.orange, cut: 13) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("THÔNG TIN CỬA HÀNG MUA")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.orange)
                                TextField("Tên tiệm (VD: Điện Nước Minh Phát)", text: $storeName)
                                    .cyberInput(accent: CyberTheme.orange)
                                TextField("Số điện thoại / Zalo khách", text: $phone)
                                    .keyboardType(.phonePad)
                                    .cyberInput(accent: CyberTheme.cyan)
                                TextField("Ghi chú hỗ trợ thêm (tùy chọn)", text: $note)
                                    .cyberInput(accent: CyberTheme.muted)
                            }
                        }

                        CyberPanelCard(accent: CyberTheme.green, cut: 13) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("THỜI HẠN BẢN QUYỀN")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.green)

                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                    ForEach(ExpiryPreset.allCases) { p in
                                        let active = expiryPreset == p
                                        Button {
                                            expiryPreset = p
                                        } label: {
                                            Text(p.rawValue)
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(CyberChamferShape(cut: 7).fill(active ? CyberTheme.green.opacity(0.22) : CyberTheme.bg))
                                                .overlay(CyberChamferShape(cut: 7).stroke(active ? CyberTheme.green : CyberTheme.muted.opacity(0.35), lineWidth: active ? 1.4 : 1))
                                                .foregroundStyle(active ? CyberTheme.green : CyberTheme.muted)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                if expiryPreset == .custom {
                                    DatePicker("Ngày hết hạn", selection: $customDate, displayedComponents: .date)
                                        .colorScheme(AppThemeManager.current.isLightBackdrop ? .light : .dark)
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                } else {
                                    Text("Hạn áp dụng: \(computedExpiresAt.isEmpty ? "VĨNH VIỄN" : computedExpiresAt)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.green)
                                }
                            }
                        }

                        if let errorMsg, !errorMsg.isEmpty {
                            Text("⚠️ \(errorMsg)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.red)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(CyberChamferShape(cut: 9).fill(CyberTheme.red.opacity(0.14)))
                                .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.red, lineWidth: 1))
                        }

                        Button {
                            submitIssue()
                        } label: {
                            HStack(spacing: 8) {
                                if isSubmitting {
                                    ProgressView().tint(.black)
                                } else {
                                    Image(systemName: "bolt.shield.fill")
                                }
                                Text(isSubmitting ? "ĐANG KÝ & ĐẨY KEY..." : "CẤP BẢN QUYỀN & KÍCH HOẠT")
                            }
                            .font(.system(size: 13.5, weight: .black, design: .monospaced))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(CyberChamferShape(cut: 11).fill(CyberTheme.orange))
                            .shadow(color: CyberTheme.orange.opacity(0.45), radius: 10)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 28)
                }
            }
            CyberScanlines(opacity: 0.08)
        }
        .onAppear {
            if let qr {
                machineCode = qr.machineCode
                hostname = qr.hostname
                lanTargetsText = qr.lanTargets.joined(separator: ", ")
            }
            if let existing = existingForMachine {
                storeName = existing.store_name
                phone = existing.phone ?? ""
                note = existing.note ?? ""
            }
        }
    }

    private func submitIssue() {
        errorMsg = nil
        let cleanMachine = POSActivationQR.extractMachineCode(from: machineCode) ?? machineCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (try? POSLicenseCrypto.decodeMachineCode(cleanMachine)) != nil else {
            errorMsg = "Mã máy POS1-... chưa đúng định dạng hoặc sai checksum!"
            return
        }
        let cleanStore = storeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanStore.isEmpty else {
            errorMsg = "Vui lòng nhập Tên cửa hàng!"
            return
        }
        let targets = lanTargetsText
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        isSubmitting = true
        Task {
            do {
                let outcome = try await service.issueAndPush(
                    primaryBaseURL: primaryBaseURL,
                    machineCode: cleanMachine,
                    storeName: cleanStore,
                    phone: phone,
                    expiresAt: computedExpiresAt,
                    maxDevices: 0,
                    note: note,
                    hostname: hostname,
                    lanTargets: targets
                )
                isSubmitting = false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onIssued(outcome)
            } catch {
                isSubmitting = false
                errorMsg = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

// MARK: - Result & Delivery Sheet (LAN Push / QR / Zalo)
struct POSSharePayload: Identifiable {
    let id = UUID()
    let activityItems: [Any]
}

struct POSDeliveryResultSheet: View {
    let item: POSLicenseItem
    let initialPushResult: POSLanPushResult?
    @ObservedObject var service: POSLicenseService
    let primaryBaseURL: String
    let onReissue: () -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pushResult: POSLanPushResult?
    @State private var isPushing: Bool = false
    @State private var copiedToast: Bool = false
    @State private var confirmDelete: Bool = false
    @State private var sharePayload: POSSharePayload?

    private var qrUnlockString: String {
        if let c = item.compact_qr_key, !c.isEmpty {
            return c
        }
        return item.license_key
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// KEY ĐÃ SẴN SÀNG · \(item.license_id)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.green)
                        Text(item.store_name)
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Text("ĐÓNG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.yellow.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Wi-Fi Direct Push Status
                        if let pr = pushResult {
                            CyberPanelCard(accent: pr.pushed ? CyberTheme.green : CyberTheme.yellow, cut: 12, glow: pr.pushed) {
                                HStack(spacing: 10) {
                                    Image(systemName: pr.pushed ? "checkmark.seal.fill" : "wifi.exclamationmark")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(pr.pushed ? CyberTheme.green : CyberTheme.yellow)
                                    Text(pr.message)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textPrimary)
                                    Spacer()
                                }
                            }
                        }

                        if let ips = item.lan_ips, !ips.isEmpty {
                            Button {
                                rePushOverWifi(ips: ips)
                            } label: {
                                HStack(spacing: 8) {
                                    if isPushing {
                                        ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                                    } else {
                                        Image(systemName: "wifi")
                                    }
                                    Text(isPushing ? "ĐANG ĐẨY KEY QUA WI-FI..." : "BẮN KÍCH HOẠT QUA WI-FI (\(ips.first ?? ""))")
                                }
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(CyberChamferShape(cut: 10).fill(CyberTheme.cyan.opacity(0.16)))
                                .overlay(CyberChamferShape(cut: 10).stroke(CyberTheme.cyan, lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)
                            .disabled(isPushing)
                        }

                        // Unlock QR Code (Scannable by Laptop Webcam or Photo Upload)
                        CyberPanelCard(accent: CyberTheme.cyan, cut: 14) {
                            VStack(spacing: 10) {
                                Text("MÃ QR MỞ KHÓA (ĐƯA TRƯỚC WEBCAM HOẶC GỬI ZALO)")
                                    .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(CyberTheme.cyan)
                                    .multilineTextAlignment(.center)

                                if let qrImg = POSLicenseCrypto.generateQRImage(from: qrUnlockString, targetSize: 540) {
                                    Image(uiImage: qrImg)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: 245, maxHeight: 245)
                                        .padding(14)
                                        .background(Color.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        .frame(maxWidth: .infinity)
                                }

                                Text("Hạn: \(item.expiryDisplay) • \(item.machine_code)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                                    .multilineTextAlignment(.center)
                            }
                        }

                        // Delivery Share Actions (Zalo Image QR / .poskey / Copy)
                        VStack(spacing: 9) {
                            Button {
                                shareQRCardImage()
                            } label: {
                                actionBtnLabel(icon: "qrcode", text: "GỬI ẢNH QR MỞ KHÓA QUA ZALO", accent: CyberTheme.orange)
                            }
                            .buttonStyle(.plain)

                            Button {
                                sharePosKeyFile()
                            } label: {
                                actionBtnLabel(icon: "doc.badge.arrow.up.fill", text: "GỬI FILE .POSKEY QUA ZALO / AIRDROP", accent: CyberTheme.cyan)
                            }
                            .buttonStyle(.plain)

                            Button {
                                UIPasteboard.general.string = item.license_key
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                copiedToast = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedToast = false }
                            } label: {
                                actionBtnLabel(
                                    icon: copiedToast ? "checkmark.circle.fill" : "doc.on.doc.fill",
                                    text: copiedToast ? "ĐÃ COPY CHUỖI POSKEY1!" : "COPY CHUỖI KEY THỦ CÔNG",
                                    accent: CyberTheme.green
                                )
                            }
                            .buttonStyle(.plain)

                            HStack(spacing: 10) {
                                Button {
                                    onReissue()
                                } label: {
                                    actionBtnLabel(icon: "arrow.clockwise", text: "GIA HẠN / CẤP LẠI", accent: CyberTheme.yellow)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    confirmDelete = true
                                } label: {
                                    actionBtnLabel(icon: "trash.fill", text: "XÓA", accent: CyberTheme.red)
                                }
                                .buttonStyle(.plain)
                                .frame(width: 100)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 28)
                }
            }
            CyberScanlines(opacity: 0.08)
        }
        .onAppear {
            pushResult = initialPushResult
        }
        .sheet(item: $sharePayload) { payload in
            POSActivitySheet(items: payload.activityItems)
        }
        .alert("Xóa bản quyền này khỏi sổ quản lý?", isPresented: $confirmDelete) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa", role: .destructive) {
                Task {
                    await service.deleteItem(primaryBaseURL: primaryBaseURL, licenseId: item.license_id)
                    onDeleted()
                }
            }
        }
    }

    private func actionBtnLabel(icon: String, text: String, accent: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.system(size: 12, weight: .black, design: .monospaced))
        .foregroundStyle(accent)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .background(CyberChamferShape(cut: 9).fill(accent.opacity(0.15)))
        .overlay(CyberChamferShape(cut: 9).stroke(accent.opacity(0.75), lineWidth: 1.1))
    }

    private func rePushOverWifi(ips: [String]) {
        isPushing = true
        Task {
            let res = await service.pushKeyToCustomerLAN(targets: ips, licenseKey: item.license_key)
            isPushing = false
            pushResult = res
            UINotificationFeedbackGenerator().notificationOccurred(res.pushed ? .success : .warning)
        }
    }

    private func shareQRCardImage() {
        if let card = POSLicenseCrypto.renderShareableLicenseCard(
            storeName: item.store_name,
            machineCode: item.machine_code,
            expiresLabel: item.expiryDisplay,
            compactQRKey: qrUnlockString
        ) {
            sharePayload = POSSharePayload(activityItems: [card])
        }
    }

    private func sharePosKeyFile() {
        let allowed = CharacterSet.alphanumerics
        let rawSlug = item.store_name.folding(options: .diacriticInsensitive, locale: .current)
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
        let cleanSlug = String(rawSlug).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let fname = "KichHoat-\(cleanSlug.isEmpty ? item.license_id : String(cleanSlug.prefix(24))).poskey"
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent(fname)
        do {
            try (item.license_key + "\n").write(to: tmpURL, atomically: true, encoding: .utf8)
            sharePayload = POSSharePayload(activityItems: [tmpURL])
        } catch {
            sharePayload = POSSharePayload(activityItems: [item.license_key])
        }
    }
}

struct POSActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Native AVFoundation QR Camera Scanner
struct POSQRScannerSheet: View {
    let onDetect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var torchOn: Bool = false
    @State private var permissionDenied: Bool = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if permissionDenied {
                VStack(spacing: 16) {
                    Image(systemName: "camera.metering.unknown")
                        .font(.system(size: 48))
                        .foregroundStyle(CyberTheme.red)
                    Text("CẦN QUYỀN CAMERA ĐỂ QUÉT QR")
                        .font(.system(size: 16, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                    Button("MỞ CÀI ĐẶT IPHONE") {
                        if let u = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(u)
                        }
                    }
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(CyberTheme.cyan)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding()
            } else {
                POSQRScannerRepresentable(torchOn: $torchOn, onPermissionDenied: {
                    permissionDenied = true
                }, onDetect: onDetect)
                .ignoresSafeArea()

                // Cyberpunk targeting overlay
                VStack {
                    HStack {
                        Text("// POS QR SCANNER")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Spacer()
                        Button {
                            torchOn.toggle()
                        } label: {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(torchOn ? CyberTheme.yellow : .white)
                                .padding(10)
                                .background(Color.black.opacity(0.65))
                                .clipShape(Circle())
                        }
                        Button {
                            dismiss()
                        } label: {
                            Text("ĐÓNG ✕")
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.black.opacity(0.7))
                                .clipShape(Capsule())
                        }
                    }
                    .padding()

                    Spacer()

                    RoundedRectangle(cornerRadius: 18)
                        .stroke(
                            LinearGradient(colors: [CyberTheme.cyan, CyberTheme.orange], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 3
                        )
                        .frame(width: 260, height: 260)
                        .shadow(color: CyberTheme.cyan.opacity(0.55), radius: 14)

                    Text("ĐƯA MÃ QR TRÊN MÀN HÌNH MÁY KHÁCH VÀO KHUNG")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Capsule())
                        .padding(.top, 18)

                    Spacer()
                }
            }
        }
    }
}

struct POSQRScannerRepresentable: UIViewControllerRepresentable {
    @Binding var torchOn: Bool
    let onPermissionDenied: () -> Void
    let onDetect: (String) -> Void

    func makeUIViewController(context: Context) -> POSQRScannerVC {
        let vc = POSQRScannerVC()
        vc.onPermissionDenied = onPermissionDenied
        vc.onDetect = onDetect
        return vc
    }

    func updateUIViewController(_ uiViewController: POSQRScannerVC, context: Context) {
        uiViewController.setTorch(torchOn)
    }
}

final class POSQRScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onPermissionDenied: (() -> Void)?
    var onDetect: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didFire = false
    private let sessionQueue = DispatchQueue(label: "site.namhung.posqr.cam")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkPermissionAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func checkPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.configureSession()
                    } else {
                        self.onPermissionDenied?()
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.onPermissionDenied?()
            }
        }
    }

    private func configureSession() {
        sessionQueue.async {
            guard !self.session.isRunning else { return }
            self.session.beginConfiguration()
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(input)

            let output = AVCaptureMetadataOutput()
            if self.session.canAddOutput(output) {
                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr]
            }
            self.session.commitConfiguration()

            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.view.bounds
                self.view.layer.insertSublayer(layer, at: 0)
                self.previewLayer = layer
            }

            self.session.startRunning()
        }
    }

    func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !didFire,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let str = obj.stringValue,
              !str.isEmpty else {
            return
        }
        didFire = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        sessionQueue.async {
            self.session.stopRunning()
        }
        onDetect?(str)
    }
}
