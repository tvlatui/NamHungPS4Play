import Foundation
import Darwin

struct POSLanPushResult {
    let pushed: Bool
    let targetUsed: String?
    let message: String
}

struct POSIssueOutcome {
    let item: POSLicenseItem
    let signedOffline: Bool
    let lanPush: POSLanPushResult?
}

@MainActor
final class POSLicenseService: ObservableObject {
    @Published var items: [POSLicenseItem] = []
    @Published var vaultReady: Bool = false
    @Published var pendingSyncCount: Int = 0
    @Published var serverReachable: Bool = false
    @Published var activeEndpointLabel: String = "Đang kiểm tra..."
    @Published var isSyncing: Bool = false
    @Published var lastError: String?

    private let cacheItemsKey = "nh_pos_license_ledger_v1"
    private let pendingQueueKey = "nh_pos_license_pending_v1"
    private let defaultTailscaleBase = "http://100.113.97.94:8090"

    private let hubSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 8.0
        cfg.httpCookieAcceptPolicy = .always
        cfg.httpShouldSetCookies = true
        cfg.httpCookieStorage = .shared
        return URLSession(configuration: cfg)
    }()

    init() {
        vaultReady = POSLicenseCrypto.loadVaultFromKeychain() != nil
        items = loadCachedItems()
        pendingSyncCount = loadPendingQueue().count
    }

    private func loadCachedItems() -> [POSLicenseItem] {
        guard let data = UserDefaults.standard.data(forKey: cacheItemsKey),
              let arr = try? JSONDecoder().decode([POSLicenseItem].self, from: data) else {
            return []
        }
        return arr
    }

    private func saveCachedItems(_ list: [POSLicenseItem]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: cacheItemsKey)
        }
    }

    private func loadPendingQueue() -> [POSLicenseItem] {
        guard let data = UserDefaults.standard.data(forKey: pendingQueueKey),
              let arr = try? JSONDecoder().decode([POSLicenseItem].self, from: data) else {
            return []
        }
        return arr
    }

    private func savePendingQueue(_ queue: [POSLicenseItem]) {
        pendingSyncCount = queue.count
        if let data = try? JSONEncoder().encode(queue) {
            UserDefaults.standard.set(data, forKey: pendingQueueKey)
        }
    }

    private func candidateHubBaseURLs(primaryBaseURL: String) -> [String] {
        let vaultTS = POSLicenseCrypto.loadVaultFromKeychain()?.tailscale_url
        let rawList = [
            primaryBaseURL,
            vaultTS ?? defaultTailscaleBase,
            defaultTailscaleBase
        ]
        var seen = Set<String>()
        var out: [String] = []
        for raw in rawList {
            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            guard !trimmed.isEmpty, URL(string: trimmed) != nil else { continue }
            if !seen.contains(trimmed) {
                seen.insert(trimmed)
                out.append(trimmed)
            }
        }
        return out
    }

    private func authCookieHeader(primaryBaseURL: String, targetURL: URL) -> String? {
        guard let cookies = HTTPCookieStorage.shared.cookies, !cookies.isEmpty else { return nil }
        let primaryHost = URL(string: primaryBaseURL)?.host ?? ""
        let matched = cookies.filter { c in
            c.name == "nh_home_auth" && (c.domain == targetURL.host || c.domain == primaryHost || c.domain.contains("namhung.site"))
        }
        if let first = matched.first {
            return "\(first.name)=\(first.value)"
        }
        return nil
    }

    private func requestHub<T: Decodable>(
        primaryBaseURL: String,
        path: String,
        method: String = "GET",
        jsonBody: [String: Any]? = nil
    ) async throws -> (T, String) {
        let bases = candidateHubBaseURLs(primaryBaseURL: primaryBaseURL)
        var lastErr: Error = URLError(.cannotConnectToHost)

        for base in bases {
            guard let url = URL(string: base + (path.hasPrefix("/") ? path : "/\(path)")) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 4.5
            if let cookieHdr = authCookieHeader(primaryBaseURL: primaryBaseURL, targetURL: url) {
                req.setValue(cookieHdr, forHTTPHeaderField: "Cookie")
            }
            if let jsonBody {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
            }
            do {
                let (data, resp) = try await hubSession.data(for: req)
                if let http = resp as? HTTPURLResponse {
                    if http.statusCode == 401 {
                        throw HubAPIError.unauthorized
                    }
                    if http.statusCode >= 400 {
                        if let errObj = try? JSONDecoder().decode(BasicActionResponse.self, from: data),
                           let msg = errObj.error ?? errObj.message, !msg.isEmpty {
                            throw HubAPIError.serverError(msg)
                        }
                        throw HubAPIError.serverError("HTTP \(http.statusCode)")
                    }
                }
                let decoded = try JSONDecoder().decode(T.self, from: data)
                return (decoded, base)
            } catch {
                lastErr = error
                // Do not retry if server explicitly rejected input (400 / 401 / 403), only retry transport failures
                if case HubAPIError.unauthorized = error { throw error }
                if case HubAPIError.serverError = error { throw error }
            }
        }
        throw lastErr
    }

    func syncWithServer(primaryBaseURL: String) async {
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        do {
            // 1. Flush offline-signed licenses waiting to sync
            var queue = loadPendingQueue()
            if !queue.isEmpty {
                var remaining: [POSLicenseItem] = []
                for qItem in queue {
                    do {
                        let body: [String: Any] = [
                            "machine_code": qItem.machine_code,
                            "store_name": qItem.store_name,
                            "phone": qItem.phone ?? "",
                            "expires_at": qItem.expires_at ?? "",
                            "max_devices": qItem.max_devices ?? 0,
                            "note": qItem.note ?? "",
                            "hostname": qItem.hostname ?? "",
                            "lan_ips": qItem.lan_ips ?? [],
                            "pre_signed_key": qItem.license_key
                        ]
                        let _: (POSLicenseIssueResponse, String) = try await requestHub(
                            primaryBaseURL: primaryBaseURL,
                            path: "/api/pos-license/issue",
                            method: "POST",
                            jsonBody: body
                        )
                    } catch {
                        remaining.append(qItem)
                    }
                }
                queue = remaining
                savePendingQueue(queue)
            }

            // 2. Refresh Keychain vault from Tailscale/Home server
            let (vaultResp, usedBase): (POSLicenseVaultResponse, String) = try await requestHub(
                primaryBaseURL: primaryBaseURL,
                path: "/api/pos-license/vault"
            )
            if let v = vaultResp.vault {
                try? POSLicenseCrypto.saveVaultToKeychain(v)
                vaultReady = true
            }

            // 3. Refresh full license ledger
            let (listResp, _): (POSLicenseListResponse, String) = try await requestHub(
                primaryBaseURL: primaryBaseURL,
                path: "/api/pos-license/list"
            )
            if let serverItems = listResp.items {
                var merged = queue
                let pendingIds = Set(queue.map(\.license_id))
                for sItem in serverItems where !pendingIds.contains(sItem.license_id) {
                    merged.append(sItem)
                }
                items = merged
                saveCachedItems(merged)
            }

            serverReachable = true
            activeEndpointLabel = usedBase.contains("100.113.97.94") ? "Tailscale 100.113.97.94" : "home.namhung.site"
        } catch {
            serverReachable = false
            vaultReady = POSLicenseCrypto.loadVaultFromKeychain() != nil
            activeEndpointLabel = vaultReady ? "Keychain Offline" : "Chưa có khóa"
            if !vaultReady {
                lastError = error.localizedDescription
            }
        }
    }

    func issueAndPush(
        primaryBaseURL: String,
        machineCode: String,
        storeName: String,
        phone: String,
        expiresAt: String,
        maxDevices: Int,
        note: String,
        hostname: String,
        lanTargets: [String]
    ) async throws -> POSIssueOutcome {
        let cleanStore = storeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanExp = expiresAt.trimmingCharacters(in: .whitespacesAndNewlines)

        var issuedItem: POSLicenseItem?
        var signedOffline = false

        // 1. Try signing via Owner Tailscale/Home server first
        do {
            let body: [String: Any] = [
                "machine_code": machineCode,
                "store_name": cleanStore,
                "phone": cleanPhone,
                "expires_at": cleanExp,
                "max_devices": maxDevices,
                "note": cleanNote,
                "hostname": hostname,
                "lan_ips": lanTargets
            ]
            let (resp, usedBase): (POSLicenseIssueResponse, String) = try await requestHub(
                primaryBaseURL: primaryBaseURL,
                path: "/api/pos-license/issue",
                method: "POST",
                jsonBody: body
            )
            if let item = resp.item {
                issuedItem = item
                serverReachable = true
                activeEndpointLabel = usedBase.contains("100.113.97.94") ? "Tailscale 100.113.97.94" : "home.namhung.site"
            }
        } catch {
            // Re-throw explicit validation errors; fall back to Keychain offline on transport errors
            if case HubAPIError.serverError(let msg) = error {
                throw POSLicenseError.cryptoFailure(msg)
            }
        }

        // 2. If server unreachable (no 4G / Tailscale off), sign 100% offline via Keychain
        if issuedItem == nil {
            guard let vault = POSLicenseCrypto.loadVaultFromKeychain() else {
                throw POSLicenseError.vaultUnavailable
            }
            let combinedNote = [cleanPhone, cleanNote].filter { !$0.isEmpty }.joined(separator: " • ")
            let signed = try POSLicenseCrypto.issueLicenseKeyOffline(
                vault: vault,
                machineCode: machineCode,
                storeName: cleanStore,
                expiresAt: cleanExp,
                maxDevices: maxDevices,
                note: combinedNote
            )
            let localItem = POSLicenseItem(
                license_id: signed.licenseId,
                machine_code: signed.canonicalMachine,
                store_name: cleanStore,
                phone: cleanPhone,
                issued_at: signed.issuedAt,
                expires_at: cleanExp,
                max_devices: maxDevices,
                note: cleanNote,
                hostname: hostname,
                lan_ips: lanTargets,
                license_key: signed.licenseKey,
                compact_qr_key: signed.compactQRKey,
                signed_offline: true,
                updated_at: signed.issuedAt
            )
            var queue = loadPendingQueue()
            queue.insert(localItem, at: 0)
            savePendingQueue(queue)
            issuedItem = localItem
            signedOffline = true
            serverReachable = false
            activeEndpointLabel = "Keychain Offline"
        }

        guard let finalItem = issuedItem else {
            throw POSLicenseError.cryptoFailure("Không tạo được bản quyền")
        }

        var updatedList = items.filter { $0.license_id != finalItem.license_id }
        updatedList.insert(finalItem, at: 0)
        items = updatedList
        saveCachedItems(updatedList)

        // 3. Immediately push to customer laptop over physical Wi-Fi en0 (bypassing Tailscale 192.168.1.0/24 collision!)
        var lanResult: POSLanPushResult? = nil
        if !lanTargets.isEmpty {
            lanResult = await pushKeyToCustomerLAN(targets: lanTargets, licenseKey: finalItem.license_key)
        }
        return POSIssueOutcome(item: finalItem, signedOffline: signedOffline, lanPush: lanResult)
    }

    func deleteItem(primaryBaseURL: String, licenseId: String) async {
        items.removeAll { $0.license_id == licenseId }
        saveCachedItems(items)
        var queue = loadPendingQueue()
        queue.removeAll { $0.license_id == licenseId }
        savePendingQueue(queue)

        let _: (BasicActionResponse, String)? = try? await requestHub(
            primaryBaseURL: primaryBaseURL,
            path: "/api/pos-license/delete",
            method: "POST",
            jsonBody: ["license_id": licenseId]
        )
    }

    // MARK: - Physical Wi-Fi (en0) LAN Push Bypassing Tailscale Subnet Collision
    func pushKeyToCustomerLAN(targets: [String], licenseKey: String) async -> POSLanPushResult {
        let cleaned = targets.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            return POSLanPushResult(pushed: false, targetUsed: nil, message: "Không có địa chỉ IP LAN của máy khách.")
        }

        for target in cleaned {
            guard let (host, port) = parseHostPort(target) else { continue }
            // Attempt 1: Socket explicitly bound to physical Wi-Fi interface en0 (bypasses Tailscale utun 192.168.1.0/24 collision)
            let directRes = await postActivateBoundEn0(host: host, port: port, licenseKey: licenseKey)
            if directRes.pushed {
                return directRes
            }
            // Attempt 2: Standard URLSession (works cleanly for Personal Hotspot bridge100 or non-colliding subnets)
            let urlRes = await postActivateViaURLSession(host: host, port: port, licenseKey: licenseKey)
            if urlRes.pushed {
                return urlRes
            }
        }

        return POSLanPushResult(
            pushed: false,
            targetUsed: nil,
            message: "Chưa kết nối tới \(cleaned.joined(separator: ", ")) qua Wi-Fi. Hãy dùng QR Mở Khóa hoặc gửi Zalo bên dưới."
        )
    }

    private func parseHostPort(_ raw: String) -> (String, UInt16)? {
        let cleaned = raw
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let parts = cleaned.split(separator: ":")
        guard let h = parts.first, !h.isEmpty else { return nil }
        let port = parts.count >= 2 ? (UInt16(parts[1]) ?? 3000) : 3000
        return (String(h), port)
    }

    private func postActivateBoundEn0(host: String, port: UInt16, licenseKey: String) async -> POSLanPushResult {
        let targetStr = "\(host):\(port)"
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let res = Self.syncSocketHttpActivate(host: host, port: port, ifaceName: "en0", licenseKey: licenseKey)
                continuation.resume(returning: POSLanPushResult(pushed: res.ok, targetUsed: res.ok ? targetStr : nil, message: res.message))
            }
        }
    }

    nonisolated private static func syncSocketHttpActivate(host: String, port: UInt16, ifaceName: String, licenseKey: String) -> (ok: Bool, message: String) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            return (false, "Không tạo được socket LAN")
        }
        defer { Darwin.close(fd) }

        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var ifIdx = ifaceName.withCString { Darwin.if_nametoindex($0) }
        if ifIdx != 0 {
            _ = withUnsafePointer(to: &ifIdx) {
                Darwin.setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, $0, socklen_t(MemoryLayout<UInt32>.size))
            }
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        let ptonRes = host.withCString { Darwin.inet_pton(AF_INET, $0, &addr.sin_addr) }
        guard ptonRes == 1 else {
            return (false, "IP LAN không phải IPv4 hợp lệ")
        }

        let oldFlags = Darwin.fcntl(fd, F_GETFL, 0)
        _ = Darwin.fcntl(fd, F_SETFL, oldFlags | O_NONBLOCK)

        let connRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if connRes < 0 && Darwin.errno != EINPROGRESS {
            return (false, "Không nối được Wi-Fi \(host):\(port)")
        }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollConnect = Darwin.poll(&pfd, 1, 2200)
        guard pollConnect > 0, (pfd.revents & Int16(POLLOUT)) != 0 else {
            return (false, "Hết thời gian kết nối Wi-Fi \(host):\(port)")
        }

        var soErr: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        _ = Darwin.getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
        guard soErr == 0 else {
            return (false, "Cổng LAN từ chối kết nối (\(soErr))")
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: ["license_key": licenseKey]) else {
            return (false, "Lỗi đóng gói JSON")
        }
        let headerStr = "POST /api/license/activate HTTP/1.1\r\nHost: \(host):\(port)\r\nContent-Type: application/json\r\nContent-Length: \(jsonData.count)\r\nConnection: close\r\n\r\n"
        var reqData = Data(headerStr.utf8)
        reqData.append(jsonData)

        let sendOk: Bool = reqData.withUnsafeBytes { rawBuf in
            guard let basePtr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            var sent = 0
            while sent < rawBuf.count {
                var wpfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                if Darwin.poll(&wpfd, 1, 2000) <= 0 { return false }
                let n = Darwin.send(fd, basePtr.advanced(by: sent), rawBuf.count - sent, 0)
                if n <= 0 {
                    if Darwin.errno == EAGAIN || Darwin.errno == EWOULDBLOCK { continue }
                    return false
                }
                sent += n
            }
            return true
        }
        guard sendOk else {
            return (false, "Gửi dữ liệu qua Wi-Fi thất bại")
        }

        var respData = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        let readDeadline = Date().addingTimeInterval(3.0)
        while Date() < readDeadline {
            var rpfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let pr = Darwin.poll(&rpfd, 1, 1500)
            if pr <= 0 { break }
            let r = Darwin.recv(fd, &buf, buf.count, 0)
            if r > 0 {
                respData.append(contentsOf: buf[0..<r])
                if let respStr = String(data: respData, encoding: .utf8),
                   respStr.contains("\r\n\r\n"),
                   respStr.contains("}") {
                    break
                }
            } else if r == 0 {
                break
            } else if Darwin.errno != EAGAIN && Darwin.errno != EWOULDBLOCK {
                break
            }
        }

        guard let respText = String(data: respData, encoding: .utf8),
              let sepRange = respText.range(of: "\r\n\r\n") else {
            return (false, "Không nhận được phản hồi từ máy khách")
        }
        let bodyStr = String(respText[sepRange.upperBound...])
        if let bodyData = bodyStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
            if let ok = obj["ok"] as? Bool, ok {
                let store = (obj["store_name"] as? String) ?? "POS"
                return (true, "Đã kích hoạt trực tiếp máy khách (\(store)) qua Wi-Fi \(host):\(port)!")
            }
            if let errMsg = obj["error"] as? String {
                return (false, errMsg)
            }
        }
        return (false, "Phản hồi máy khách không hợp lệ")
    }

    private func postActivateViaURLSession(host: String, port: UInt16, licenseKey: String) async -> POSLanPushResult {
        let targetStr = "\(host):\(port)"
        guard let url = URL(string: "http://\(host):\(port)/api/license/activate") else {
            return POSLanPushResult(pushed: false, targetUsed: nil, message: "URL không hợp lệ")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 2.5
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["license_key": licenseKey])
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ok = obj["ok"] as? Bool, ok {
                let store = (obj["store_name"] as? String) ?? "POS"
                return POSLanPushResult(pushed: true, targetUsed: targetStr, message: "Đã kích hoạt máy khách (\(store)) qua \(targetStr)!")
            }
            return POSLanPushResult(pushed: false, targetUsed: nil, message: "Máy khách từ chối kết nối")
        } catch {
            return POSLanPushResult(pushed: false, targetUsed: nil, message: error.localizedDescription)
        }
    }
}
