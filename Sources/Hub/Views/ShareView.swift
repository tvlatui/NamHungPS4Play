import SwiftUI
import UniformTypeIdentifiers

struct ShareEntry: Codable, Identifiable {
    var id: String { name }
    let name: String
    let size: Double?
    let type: String?
    let modified: String?
    let isDir: Bool?

    var isFolder: Bool {
        if isDir == true { return true }
        return (type ?? "").lowercased() == "directory"
    }
}

struct ShareResourceResponse: Codable {
    let name: String?
    let path: String?
    let files: [ShareEntry]?
    let folders: [ShareEntry]?
}

struct ShareTokenResponse: Codable {
    let ok: Bool?
    let token: String?
    let baseURL: String?
    let error: String?
}

@MainActor
final class ShareClient: ObservableObject {
    @Published var currentPath: String = "/"
    @Published var folders: [ShareEntry] = []
    @Published var files: [ShareEntry] = []
    @Published var isLoading: Bool = false
    @Published var uploadProgress: Double?
    @Published var uploadingFileName: String?
    @Published var statusError: String?

    private var baseURL = "https://share.namhung.site"
    private var token: String = ""

    private func ensureLogin() async throws {
        if !token.isEmpty { return }
        let rawHubBase = UserDefaults.standard.string(forKey: "nh_hub_server_url") ?? "https://home.namhung.site"
        let trimmedHub = rawHubBase.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let hubBase = trimmedHub.isEmpty ? "https://home.namhung.site" : trimmedHub
        guard let url = URL(string: "\(hubBase)/api/share/token") else { throw URLError(.badURL) }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let decoded = try? JSONDecoder().decode(ShareTokenResponse.self, from: data)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            let msg = decoded?.error ?? "Đăng nhập Kho Share thất bại (\(http.statusCode))"
            throw NSError(domain: "Share", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard let tok = decoded?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !tok.isEmpty else {
            let msg = decoded?.error ?? "Không nhận được token Share"
            throw NSError(domain: "Share", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        if let resolvedBase = decoded?.baseURL?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !resolvedBase.isEmpty {
            baseURL = resolvedBase
        }
        token = tok
    }

    func load(path: String? = nil) async {
        let target = path ?? currentPath
        isLoading = true
        statusError = nil
        defer { isLoading = false }
        do {
            try await ensureLogin()
            let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "%2F"
            guard let url = URL(string: "\(baseURL)/api/resources?path=\(encoded)&source=Share") else { return }
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 401 {
                token = ""
                try await ensureLogin()
                await load(path: target)
                return
            }
            let decoded = try JSONDecoder().decode(ShareResourceResponse.self, from: data)
            currentPath = target
            folders = (decoded.folders ?? []).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            files = (decoded.files ?? []).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch {
            statusError = error.localizedDescription
        }
    }

    func upload(fileURL: URL) async {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
        statusError = nil
        do {
            try await ensureLogin()
            let fileData = try Data(contentsOf: fileURL)
            let fileName = fileURL.lastPathComponent
            let targetPath = (currentPath.hasSuffix("/") ? currentPath : currentPath + "/") + fileName
            let encodedPath = targetPath.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? targetPath
            let chunkSize = 5 * 1024 * 1024
            let total = fileData.count
            let sessionId = "ios-\(UUID().uuidString)"

            uploadingFileName = fileName
            uploadProgress = 0.02

            var offset = 0
            while offset < total || (total == 0 && offset == 0) {
                let end = min(total, offset + chunkSize)
                let slice = total == 0 ? Data() : fileData.subdata(in: offset..<end)
                guard let url = URL(string: "\(baseURL)/api/resources?path=\(encodedPath)&source=Share&override=true&_chunkSeq=\(offset)") else { break }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.setValue(sessionId, forHTTPHeaderField: "X-File-Upload-Session")
                req.setValue("\(offset)", forHTTPHeaderField: "X-File-Chunk-Offset")
                req.setValue("\(total)", forHTTPHeaderField: "X-File-Total-Size")
                req.httpBody = slice
                let (_, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                    throw NSError(domain: "Share", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Lỗi tải lên (HTTP \(http.statusCode))"])
                }
                offset = end
                uploadProgress = total > 0 ? Double(offset) / Double(total) : 1.0
                if total == 0 { break }
            }
            uploadingFileName = nil
            uploadProgress = nil
            await load()
        } catch {
            uploadingFileName = nil
            uploadProgress = nil
            statusError = error.localizedDescription
        }
    }

    func downloadToTemp(entry: ShareEntry) async -> URL? {
        statusError = nil
        do {
            try await ensureLogin()
            let full = (currentPath.hasSuffix("/") ? currentPath : currentPath + "/") + entry.name
            let encoded = full.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? full
            guard let url = URL(string: "\(baseURL)/api/raw?source=Share&file=\(encoded)") else { return nil }
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw NSError(domain: "Share", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Không tải được file (\(http.statusCode))"])
            }
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(entry.name)
            try data.write(to: dst, options: .atomic)
            return dst
        } catch {
            statusError = error.localizedDescription
            return nil
        }
    }

    func delete(entry: ShareEntry) async {
        statusError = nil
        do {
            try await ensureLogin()
            let full = (currentPath.hasSuffix("/") ? currentPath : currentPath + "/") + entry.name
            let encoded = full.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? full
            guard let url = URL(string: "\(baseURL)/api/resources?path=\(encoded)&source=Share") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw NSError(domain: "Share", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Không xóa được (\(http.statusCode))"])
            }
            await load()
        } catch {
            statusError = error.localizedDescription
        }
    }
}

struct ShareView: View {
    @StateObject private var client = ShareClient()
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false
    @State private var shareFileURL: URL?
    @State private var isDownloadingName: String?
    @State private var confirmDeleteEntry: ShareEntry?

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                // Top Cyberpunk Header
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Text("ĐÓNG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("// HUNG.NEXUS · VAULT")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text("KHO DỮ LIỆU SHARE")
                            .font(.system(size: 16.5, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }

                    Spacer()

                    Button {
                        showImporter = true
                    } label: {
                        Label("TẢI LÊN", systemImage: "plus")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cyan.opacity(0.16)))
                            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cyan.opacity(0.75), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let err = client.statusError {
                            CyberPanelCard(accent: CyberTheme.red, cut: 10) {
                                Text("⚠️ \(err)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.red)
                            }
                        }

                        if let upName = client.uploadingFileName, let prog = client.uploadProgress {
                            CyberPanelCard(accent: CyberTheme.yellow, cut: 11, glow: true) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("ĐANG TẢI LÊN: \(upName)")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(Int(prog * 100))%")
                                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                            .foregroundStyle(CyberTheme.yellow)
                                    }
                                    ProgressView(value: prog)
                                        .tint(CyberTheme.yellow)
                                }
                            }
                        }

                        if client.currentPath != "/" {
                            Button {
                                let parent = (client.currentPath as NSString).deletingLastPathComponent
                                Task { await client.load(path: parent.isEmpty ? "/" : parent) }
                            } label: {
                                CyberPanelCard(accent: CyberTheme.yellow, cut: 10, paddingH: 12, paddingV: 10) {
                                    Label("Quay lại thư mục trước (\(client.currentPath))", systemImage: "arrow.uturn.left")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.yellow)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if !client.folders.isEmpty {
                            CyberSectionHeader(title: "// THƯ MỤC", accent: CyberTheme.magenta)
                            ForEach(client.folders) { folder in
                                CyberPanelCard(accent: CyberTheme.magenta, cut: 11, paddingH: 12, paddingV: 11) {
                                    HStack(spacing: 11) {
                                        Button {
                                            let next = (client.currentPath.hasSuffix("/") ? client.currentPath : client.currentPath + "/") + folder.name
                                            Task { await client.load(path: next) }
                                        } label: {
                                            HStack(spacing: 11) {
                                                Image(systemName: "folder.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(CyberTheme.magenta)
                                                Text(folder.name)
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(CyberTheme.textPrimary)
                                                Spacer()
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            confirmDeleteEntry = folder
                                        } label: {
                                            Image(systemName: "trash.fill")
                                                .font(.caption)
                                                .foregroundStyle(CyberTheme.red)
                                                .padding(8)
                                                .background(CyberChamferShape(cut: 6).fill(CyberTheme.red.opacity(0.14)))
                                                .overlay(CyberChamferShape(cut: 6).stroke(CyberTheme.red.opacity(0.45), lineWidth: 0.8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        CyberSectionHeader(title: "// TỆP TIN (\(client.files.count))", accent: CyberTheme.cyan)

                        if client.isLoading && client.files.isEmpty {
                            PlaceholderCard(text: "// ĐANG KẾT NỐI KHO SHARE...")
                        } else if client.files.isEmpty {
                            CyberPanelCard(accent: CyberTheme.muted, cut: 11) {
                                Text("Thư mục đang trống")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                            }
                        } else {
                            ForEach(client.files) { file in
                                CyberPanelCard(accent: CyberTheme.cyan, cut: 11, paddingH: 12, paddingV: 11) {
                                    HStack(spacing: 11) {
                                        Button {
                                            isDownloadingName = file.name
                                            Task {
                                                let url = await client.downloadToTemp(entry: file)
                                                isDownloadingName = nil
                                                if let url { shareFileURL = url }
                                            }
                                        } label: {
                                            HStack(spacing: 11) {
                                                Image(systemName: iconForFile(file.name))
                                                    .font(.title3)
                                                    .foregroundStyle(CyberTheme.cyan)
                                                    .frame(width: 26)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(file.name)
                                                        .font(.system(size: 13.5, weight: .semibold))
                                                        .foregroundStyle(CyberTheme.textPrimary)
                                                        .lineLimit(2)
                                                    Text(HubFormat.bytes(file.size))
                                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                                                        .foregroundStyle(CyberTheme.muted)
                                                }
                                                Spacer()
                                                if isDownloadingName == file.name {
                                                    ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                                                } else {
                                                    Image(systemName: "arrow.down.circle.fill")
                                                        .foregroundStyle(CyberTheme.cyan)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            confirmDeleteEntry = file
                                        } label: {
                                            Image(systemName: "trash.fill")
                                                .font(.caption)
                                                .foregroundStyle(CyberTheme.red)
                                                .padding(8)
                                                .background(CyberChamferShape(cut: 6).fill(CyberTheme.red.opacity(0.14)))
                                                .overlay(CyberChamferShape(cut: 6).stroke(CyberTheme.red.opacity(0.45), lineWidth: 0.8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    await client.load()
                }
            }

            CyberScanlines(opacity: 0.10)
        }
        .task {
            await client.load(path: "/")
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let first = urls.first {
                Task { await client.upload(fileURL: first) }
            }
        }
        .sheet(isPresented: Binding(
            get: { shareFileURL != nil },
            set: { if !$0 { shareFileURL = nil } }
        )) {
            if let url = shareFileURL {
                ActivityShareSheet(items: [url])
            }
        }
        .confirmationDialog(
            "Xóa \"\(confirmDeleteEntry?.name ?? "")\"?",
            isPresented: Binding(
                get: { confirmDeleteEntry != nil },
                set: { if !$0 { confirmDeleteEntry = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa vĩnh viễn", role: .destructive) {
                if let target = confirmDeleteEntry {
                    Task { await client.delete(entry: target) }
                }
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func iconForFile(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".jpg") || lower.hasSuffix(".png") || lower.hasSuffix(".jpeg") { return "photo.fill" }
        if lower.hasSuffix(".mp4") || lower.hasSuffix(".mov") { return "film.fill" }
        if lower.hasSuffix(".zip") || lower.hasSuffix(".7z") || lower.hasSuffix(".rar") { return "archivebox.fill" }
        if lower.hasSuffix(".pdf") { return "doc.richtext.fill" }
        return "doc.fill"
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
