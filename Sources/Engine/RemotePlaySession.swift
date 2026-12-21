import Foundation
import UIKit
import Combine
import QuartzCore

struct PS4Profile: Codable {
    var host: String = "192.168.1.8"
    var nickname: String = "PS4-352 (PS4 Pro)"
    var registKeyHex: String = ""
    var rpKeyHex: String = ""
    var width: Int = 1920
    var height: Int = 1080
    var fps: Int = 60
    var bitrateKbps: Int = 30000
    var serverImportUrl: String = "http://192.168.1.21:8096/api/export-ios-profile"
}

final class RemotePlaySession: ObservableObject {
    @Published var profile: PS4Profile
    @Published var isStreaming: Bool = false
    @Published var isConnected: Bool = false
    @Published var statusMessage: String = "Sẵn sàng kết nối PS4 Pro"
    @Published var connectStepLog: String = ""
    @Published var liveFps: Int = 0
    @Published var liveMbps: Double = 0.0
    @Published var scaleMode: VideoScaleMode = .fit
    @Published var sharpness: Float = 0.35
    @Published var showTouchOverlay: Bool = false
    @Published var connectedGamepadName: String? = nil
    @Published var livePowerBadge: String = "Chưa kiểm tra"
    @Published var isResolvingIP: Bool = false
    @Published var isWakingPS4: Bool = false
    @Published var wakeWaveCount: Int = 0
    @Published var viewMapsToTouchpad: Bool = true {
        didSet {
            if gamepad.viewMapsToTouchpad != viewMapsToTouchpad {
                gamepad.viewMapsToTouchpad = viewMapsToTouchpad
            }
        }
    }
    @Published var vaderPS4Layout: Bool = true {
        didSet {
            if gamepad.vaderPS4Layout != vaderPS4Layout {
                gamepad.vaderPS4Layout = vaderPS4Layout
            }
        }
    }
    @Published var psButtonMode: PSButtonShortcut = .holdSelect {
        didSet {
            if gamepad.psButtonMode != psButtonMode {
                gamepad.psButtonMode = psButtonMode
            }
        }
    }
    @Published var screenTranslateShortcut: ScreenTranslateShortcut = .l1Options {
        didSet {
            if gamepad.screenTranslateShortcut != screenTranslateShortcut {
                gamepad.screenTranslateShortcut = screenTranslateShortcut
            }
        }
    }

    let metalBox = MetalViewBox()
    let gamepad = GamepadManager()
    let translator = GameTranslator()
    private var cancellables = Set<AnyCancellable>()
    private let decoder = HardwareH264Decoder()
    private let audio = OpusAudioPlayer()

    private var cSession: OpaquePointer?
    private var displayLink: CADisplayLink?
    private var statsTimer: Timer?
    private var connectWatchdog: DispatchWorkItem?
    private var wakePollTask: Task<Void, Never>?
    private let sessionLifecycleQueue = DispatchQueue(label: "vn.namhung.ps4play.session-lifecycle", qos: .userInitiated)
    private var inUseRetryCount: Int = 0
    private var reconnectRetryTask: Task<Void, Never>?
    private var pendingConnectParams: (host: String, registKey: String, morning: [UInt8], width: UInt32, height: UInt32, fps: UInt32, bitrateKbps: UInt32)?
    private let statLock = NSLock()
    private var rxPacketCounter: Int = 0
    private var decodedFrameCounter: Int = 0
    private var byteCounter: Int = 0
    private var isAppInBackground: Bool = false
    private var wasBackgrounded: Bool = false
    private let remoteLogThrottleLock = NSLock()
    private var lastRemoteLogAt: TimeInterval = 0

    // Virtual touch & HUD pulse overlay
    var touchInput = ControllerSnapshot()
    private var pulseButtons: UInt32 = 0
    private var pulseTouch: (active: Bool, x: UInt16, y: UInt16)?
    private var psOverlayHeld: Bool = false
    private var psOverlayMinUntil: CFTimeInterval = 0

    private static let storeKey = "nh_ps4play_ios_profile_v1"
    private let logSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 1.5
        cfg.timeoutIntervalForResource = 1.5
        return URLSession(configuration: cfg)
    }()

    init() {
        nh_ios_init()
        if let raw = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode(PS4Profile.self, from: raw) {
            self.profile = saved
        } else {
            self.profile = PS4Profile()
        }

        self.viewMapsToTouchpad = gamepad.viewMapsToTouchpad
        self.vaderPS4Layout = gamepad.vaderPS4Layout
        self.psButtonMode = gamepad.psButtonMode
        self.screenTranslateShortcut = gamepad.screenTranslateShortcut

        gamepad.onScreenTranslateShortcut = { [weak self] in
            guard let self = self, self.isStreaming, self.isConnected else { return }
            Task { @MainActor in
                self.translator.toggleScreenTranslate(from: self.metalBox)
            }
        }

        decoder.onFrame = { [weak self] pb in
            guard let self = self else { return }
            self.statLock.lock()
            self.decodedFrameCounter += 1
            self.statLock.unlock()
            self.metalBox.renderer?.enqueue(pixelBuffer: pb)
        }
        decoder.onNeedsIDR = { [weak self] in
            DispatchQueue.main.async {
                self?.requestIDR()
            }
        }
        gamepad.$connectedName
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] name in
                guard let self = self else { return }
                self.connectedGamepadName = name
                if name != nil {
                    self.showTouchOverlay = false
                    self.touchInput = ControllerSnapshot()
                } else if self.isStreaming {
                    self.showTouchOverlay = true
                }
            }
            .store(in: &cancellables)
        gamepad.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(self, selector: #selector(handleDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleDidEnterBackground() {
        isAppInBackground = true
        wasBackgrounded = true
        Task { @MainActor [weak self] in
            self?.translator.stopAll()
        }
        guard isStreaming else { return }
        metalBox.setBackgrounded(true)
        decoder.setBackgrounded(true)
        audio.pauseForBackground()
    }

    @objc private func handleWillEnterForeground() {
        isAppInBackground = false
        recoverFromForeground(forceDecoderReset: true)
    }

    @objc private func handleDidBecomeActive() {
        isAppInBackground = false
        let shouldReset = wasBackgrounded
        recoverFromForeground(forceDecoderReset: shouldReset)
    }

    private func recoverFromForeground(forceDecoderReset: Bool) {
        guard isStreaming else { return }
        AppOrientationDelegate.lockLandscape()
        gamepad.disableSystemGestures()
        if forceDecoderReset {
            wasBackgrounded = false
            decoder.setBackgrounded(false)
        }
        metalBox.setBackgrounded(false)
        audio.resumeIfNeeded()
        if isConnected {
            if forceDecoderReset {
                requestIDRBurst()
            } else {
                requestIDR()
            }
        }
    }

    private func requestIDRBurst() {
        for delay in [0.0, 0.12, 0.35, 0.8] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.isStreaming, self.isConnected, !self.isAppInBackground else { return }
                self.requestIDR()
            }
        }
    }

    func saveProfile() {
        if let raw = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(raw, forKey: Self.storeKey)
        }
    }

    private func buildServerApiUrls(importUrl: String, endpoint: String) -> [URL] {
        var rawList: [String] = []
        if let base = URL(string: importUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
           var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) {
            if comps.path.hasSuffix("/api/export-ios-profile") {
                comps.path = String(comps.path.dropLast("/api/export-ios-profile".count)) + endpoint
            } else {
                comps.path = endpoint
            }
            comps.query = nil
            if let u = comps.url { rawList.append(u.absoluteString) }
        }
        rawList.append("http://192.168.1.21:8096\(endpoint)")
        rawList.append("http://192.168.1.17:8096\(endpoint)")
        rawList.append("https://home.namhung.site/ps4-play\(endpoint)")

        var out: [URL] = []
        var seen = Set<String>()
        for raw in rawList where !seen.contains(raw) {
            seen.insert(raw)
            if let u = URL(string: raw) { out.append(u) }
        }
        return out
    }

    private func sendRemoteLog(level: String, msg: String) {
        let trimmed = msg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let target = buildServerApiUrls(importUrl: profile.serverImportUrl, endpoint: "/api/ios-log").first else { return }
        var req = URLRequest(url: target)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["level": level, "msg": trimmed])
        logSession.dataTask(with: req).resume()
    }

    /// 1-tap import PS4 IP & offline Remote Play key directly from Ubuntu server in LAN!
    @MainActor
    func importFromUbuntuServer() async {
        var candidateStrings: [String] = []
        for raw in [
            profile.serverImportUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            "http://192.168.1.17:8096/api/export-ios-profile",
            "https://home.namhung.site/ps4-play/api/export-ios-profile"
        ] where !raw.isEmpty && !candidateStrings.contains(raw) {
            candidateStrings.append(raw)
        }

        let candidates = candidateStrings.compactMap { URL(string: $0) }
        guard !candidates.isEmpty else {
            statusMessage = "URL server không hợp lệ"
            return
        }

        statusMessage = "Đang đồng bộ khóa PS4 từ Server Ubuntu..."

        struct ServerResp: Decodable {
            let ok: Bool
            let host: String?
            let nickname: String?
            let registKeyHex: String?
            let rpKey: String?
            let width: Int?
            let height: Int?
            let fps: Int?
            let bitrateKbps: Int?
            let error: String?
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.0
        cfg.timeoutIntervalForResource = 5.0
        let quickSession = URLSession(configuration: cfg)

        var lastErrorMsg = "Không rõ lỗi"
        for url in candidates {
            do {
                let (data, _) = try await quickSession.data(from: url)
                let r = try JSONDecoder().decode(ServerResp.self, from: data)
                guard r.ok else {
                    lastErrorMsg = r.error ?? "unknown"
                    continue
                }
                if let h = r.host { profile.host = h }
                if let n = r.nickname { profile.nickname = n }
                if let rk = r.registKeyHex { profile.registKeyHex = rk }
                if let pk = r.rpKey { profile.rpKeyHex = pk }
                if let w = r.width { profile.width = w }
                if let h = r.height { profile.height = h }
                if let f = r.fps { profile.fps = f }
                if let b = r.bitrateKbps { profile.bitrateKbps = b }
                profile.serverImportUrl = url.absoluteString
                saveProfile()
                statusMessage = "✅ Đã nhập thành công khóa PS4 Pro (\(profile.host))!"
                return
            } catch {
                lastErrorMsg = error.localizedDescription
            }
        }
        statusMessage = "⚠️ Không kết nối được Server Ubuntu: \(lastErrorMsg)"
    }

    private func queryServerStatus(importUrl: String) async -> (host: String?, code: Int32, nickname: String?) {
        struct StatusResp: Decodable {
            let ok: Bool?
            let host: String?
            let powerState: String?
            let nickname: String?
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 1.6
        cfg.timeoutIntervalForResource = 2.0
        let session = URLSession(configuration: cfg)

        for url in buildServerApiUrls(importUrl: importUrl, endpoint: "/api/status") {
            do {
                let (data, resp) = try await session.data(from: url)
                if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                   let s = try? JSONDecoder().decode(StatusResp.self, from: data), s.ok == true {
                    let st = (s.powerState ?? "").lowercased()
                    let code: Int32 = (st == "on") ? 200 : ((st == "standby") ? 620 : 0)
                    return (s.host, code, s.nickname)
                }
            } catch {
                continue
            }
        }
        return (nil, 0, nil)
    }

    @MainActor
    func resolveLivePS4IP(silent: Bool = false) async -> (ip: String, code: Int32, name: String) {
        isResolvingIP = true
        defer { isResolvingIP = false }

        let currentHost = profile.host
        let importUrl = profile.serverImportUrl

        // Tầng 1: Quét DDP trực tiếp từ iPhone (Unicast + toàn bộ IPv4 subnet Broadcast)
        let ddpRes: (ip: String, code: Int32, name: String) = await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var ipBuf = [CChar](repeating: 0, count: 64)
                var nameBuf = [CChar](repeating: 0, count: 128)
                let c = nh_ios_discover_ps4(currentHost, &ipBuf, ipBuf.count, &nameBuf, nameBuf.count)
                let ip = String(cString: ipBuf).trimmingCharacters(in: .whitespacesAndNewlines)
                let name = String(cString: nameBuf).trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: (ip, c, name))
            }
        }

        var foundIP = (!ddpRes.ip.isEmpty && (ddpRes.code == 200 || ddpRes.code == 620)) ? ddpRes.ip : ""
        var finalCode = ddpRes.code
        var finalName = ddpRes.name

        // Tầng 2: Đối chiếu bảng ARP + DDP từ Server Ubuntu cắm dây LAN nếu iPhone chưa bắt được gói DDP
        if finalCode == 0 {
            let srv = await queryServerStatus(importUrl: importUrl)
            if let sh = srv.host?.trimmingCharacters(in: .whitespacesAndNewlines), !sh.isEmpty {
                foundIP = sh
            }
            if srv.code != 0 {
                finalCode = srv.code
            }
            if finalName.isEmpty, let sn = srv.nickname {
                finalName = sn
            }
        }

        let finalIP = !foundIP.isEmpty ? foundIP : currentHost
        if !finalIP.isEmpty && finalIP != profile.host {
            let oldIP = profile.host
            profile.host = finalIP
            saveProfile()
            sendRemoteLog(level: "INFO", msg: "Dynamic PS4 IP updated: \(oldIP) -> \(finalIP)")
        }

        if finalCode == 200 {
            livePowerBadge = "🟢 Đang bật (\(finalIP))"
        } else if finalCode == 620 {
            livePowerBadge = "🟠 Chế độ nghỉ (\(finalIP))"
        } else {
            livePowerBadge = "⚪ Nghỉ sâu / Tắt Wi-Fi (\(finalIP))"
        }

        if !silent {
            statusMessage = "✅ Đã kiểm tra IP PS4: \(livePowerBadge)"
        }
        return (finalIP, finalCode, finalName)
    }

    private func quickPingPS4(preferredIP: String, timeoutMs: UInt32 = 280) async -> (code: Int32, ip: String, name: String) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var ipBuf = [CChar](repeating: 0, count: 64)
                var nameBuf = [CChar](repeating: 0, count: 128)
                let c = nh_ios_discover_ps4_fast(preferredIP, timeoutMs, &ipBuf, ipBuf.count, &nameBuf, nameBuf.count)
                let ip = String(cString: ipBuf).trimmingCharacters(in: .whitespacesAndNewlines)
                let name = String(cString: nameBuf).trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: (c, ip, name))
            }
        }
    }

    private func triggerServerWake(importUrl: String, hostHint: String) async -> (ok: Bool, preState: String?, host: String?) {
        let candidates = buildServerApiUrls(importUrl: importUrl, endpoint: "/api/wake")

        struct WakeResp: Decodable {
            let ok: Bool?
            let host: String?
            let preState: String?
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 4.0
        let session = URLSession(configuration: cfg)
        let bodyData = (try? JSONSerialization.data(withJSONObject: ["host": hostHint])) ?? Data("{}".utf8)

        for url in candidates {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData
            do {
                let (data, resp) = try await session.data(for: req)
                if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                   let decoded = try? JSONDecoder().decode(WakeResp.self, from: data) {
                    return (decoded.ok ?? true, decoded.preState, decoded.host)
                }
            } catch {
                continue
            }
        }
        return (false, nil, nil)
    }

    func stopWakePS4() {
        wakePollTask?.cancel()
        wakePollTask = nil
        reconnectRetryTask?.cancel()
        reconnectRetryTask = nil
        inUseRetryCount = 0
        pendingConnectParams = nil
        isWakingPS4 = false
        wakeWaveCount = 0
        statusMessage = "⏹️ Đã dừng bắn gói đánh thức PS4."
    }

    func wakePS4() {
        guard !profile.registKeyHex.isEmpty else {
            statusMessage = "⚠️ Chưa có khóa Remote Play — bấm 'Nhập khóa từ Server' trước!"
            return
        }
        let rk = profile.registKeyHex
        let importUrl = profile.serverImportUrl
        let cachedHost = profile.host.trimmingCharacters(in: .whitespacesAndNewlines)

        // If already running a multi-wave wake barrage, fire an extra boost instantly without re-scanning IP
        if isWakingPS4 {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            statusMessage = "⚡ Đã bắn bồi thêm gói BẬT tức thì tới \(cachedHost) (Đợt \(max(1, wakeWaveCount))/10)!"
            DispatchQueue.global(qos: .userInitiated).async {
                _ = nh_ios_wake_ps4(cachedHost, rk)
            }
            Task {
                _ = await self.triggerServerWake(importUrl: importUrl, hostHint: cachedHost)
            }
            return
        }

        wakePollTask?.cancel()
        wakePollTask = nil
        isWakingPS4 = true
        wakeWaveCount = 1
        statusMessage = "⚡ Đang bắn gói đánh thức tới \(cachedHost) — Đợt 1/10 (dùng ngay IP đã lưu)..."

        wakePollTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer {
                if !Task.isCancelled {
                    self.isWakingPS4 = false
                    self.wakeWaveCount = 0
                }
            }

            var targetIP = cachedHost
            for wave in 1...10 {
                guard !Task.isCancelled, !self.isStreaming else { return }
                self.wakeWaveCount = wave
                self.statusMessage = "⚡ Đang bắn gói đánh thức PS4 (\(targetIP)) — Đợt \(wave)/10..."

                let sendIP = targetIP
                if wave == 1 || wave == 5 {
                    Task { _ = await self.triggerServerWake(importUrl: importUrl, hostHint: sendIP) }
                }
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        _ = nh_ios_wake_ps4(sendIP, rk)
                        cont.resume()
                    }
                }
                guard !Task.isCancelled, !self.isStreaming else { return }

                try? await Task.sleep(nanoseconds: 1_100_000_000)
                guard !Task.isCancelled, !self.isStreaming else { return }

                let ping = await self.quickPingPS4(preferredIP: targetIP, timeoutMs: 280)
                guard !Task.isCancelled, !self.isStreaming else { return }

                if !ping.ip.isEmpty && ping.ip != targetIP {
                    targetIP = ping.ip
                    if ping.ip != self.profile.host {
                        self.profile.host = ping.ip
                        self.saveProfile()
                    }
                }

                if ping.code == 200 {
                    self.livePowerBadge = "🟢 Đang bật (\(targetIP))"
                    self.isWakingPS4 = false
                    self.wakeWaveCount = 0
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.statusMessage = "✅ PS4 Pro (\(targetIP)) đã BẬT xong — bấm CHƠI NGAY!"
                    self.sendRemoteLog(level: "INFO", msg: "wakePS4: ON at \(targetIP) on wave \(wave)")
                    return
                }

                if ping.code == 620 {
                    self.livePowerBadge = "🟠 Đang lên nguồn (\(targetIP))"
                    self.statusMessage = "⚡ PS4 (\(targetIP)) đã nhận lệnh từ Nghỉ sâu! Đang chờ máy lên đèn xanh..."
                    self.sendRemoteLog(level: "INFO", msg: "wakePS4: 620 standby wake-ack at \(targetIP) wave \(wave)")

                    let boostIP = targetIP
                    for _ in 0..<2 {
                        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                _ = nh_ios_wake_ps4(boostIP, rk)
                                cont.resume()
                            }
                        }
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        guard !Task.isCancelled, !self.isStreaming else { return }
                    }

                    for _ in 1...11 {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled, !self.isStreaming else { return }
                        let check = await self.quickPingPS4(preferredIP: targetIP, timeoutMs: 320)
                        if !check.ip.isEmpty && check.ip != targetIP {
                            targetIP = check.ip
                            if check.ip != self.profile.host {
                                self.profile.host = check.ip
                                self.saveProfile()
                            }
                        }
                        if check.code == 200 {
                            self.livePowerBadge = "🟢 Đang bật (\(targetIP))"
                            self.isWakingPS4 = false
                            self.wakeWaveCount = 0
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            self.statusMessage = "✅ PS4 Pro (\(targetIP)) đã BẬT xong — bấm CHƠI NGAY!"
                            return
                        }
                    }
                    self.statusMessage = "⚡ Đã gửi lệnh bật tới \(targetIP) ở Chế độ nghỉ — thử bấm CHƠI NGAY hoặc Dò IP!"
                    return
                }
            }

            self.statusMessage = "⚡ Đã bắn liên tiếp 10 đợt gói BẬT tới \(targetIP) + Broadcast. Bấm BẬT PS4 lần nữa nếu cần bắn tiếp!"
        }
    }

    func start() {
        guard !isStreaming else { return }
        guard let morning = hexToBytes(profile.rpKeyHex), morning.count == 16, !profile.registKeyHex.isEmpty else {
            statusMessage = "⚠️ Chưa có khóa PS4 — bấm 'Nhập khóa từ Server Ubuntu' trước!"
            return
        }
        wakePollTask?.cancel()
        wakePollTask = nil
        reconnectRetryTask?.cancel()
        reconnectRetryTask = nil
        inUseRetryCount = 0
        pendingConnectParams = nil
        isWakingPS4 = false
        wakeWaveCount = 0
        saveProfile()
        isAppInBackground = false
        wasBackgrounded = false
        decoder.setBackgrounded(false)
        metalBox.setBackgrounded(false)
        gamepad.disableSystemGestures()
        isStreaming = true
        isConnected = false
        touchInput = ControllerSnapshot()
        showTouchOverlay = (gamepad.connectedName == nil)
        statusMessage = "Đang kết nối nhanh PS4 Pro (\(profile.host))..."
        connectStepLog = "0/4 Đang kiểm tra nhanh PS4 tại \(profile.host)..."
        UIApplication.shared.isIdleTimerDisabled = true
        AppOrientationDelegate.lockLandscape()
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                StreamPresentationCoordinator.shared.present(session: self)
            }
        } else {
            Task { @MainActor in
                StreamPresentationCoordinator.shared.present(session: self)
            }
        }

        connectWatchdog?.cancel()
        let wd = DispatchWorkItem { [weak self] in
            guard let self = self, self.isStreaming, !self.isConnected else { return }
            self.sendRemoteLog(level: "WARN", msg: "connectWatchdog 18s timeout! lastStep=\(self.connectStepLog)")
            self.statusMessage = "⏱️ Quá thời gian kết nối PS4 (18s) — kiểm tra PS4 đang bật & cùng Wi-Fi LAN"
            self.stop()
        }
        connectWatchdog = wd
        DispatchQueue.main.asyncAfter(deadline: .now() + 18.0, execute: wd)

        let regKey = profile.registKeyHex
        let width = UInt32(profile.width)
        let height = UInt32(profile.height)
        let fps = UInt32(profile.fps)
        let bitrateKbps = UInt32(profile.bitrateKbps)
        let importUrl = profile.serverImportUrl
        let cachedHost = profile.host

        sendRemoteLog(level: "INFO", msg: "iOS start(): fast-ping PS4 (cached=\(cachedHost)) \(height)p\(fps) bitrate=\(bitrateKbps)")

        wakePollTask = Task { @MainActor [weak self] in
            guard let self = self, !Task.isCancelled, self.isStreaming else { return }
            let fast = await self.quickPingPS4(preferredIP: cachedHost, timeoutMs: 450)
            guard !Task.isCancelled, self.isStreaming else { return }

            var targetIP = !fast.ip.isEmpty ? fast.ip : cachedHost
            if !fast.ip.isEmpty && fast.ip != self.profile.host {
                self.profile.host = fast.ip
                self.saveProfile()
            }

            if fast.code == 200 {
                self.statusMessage = "Đang kết nối \(targetIP) (\(height)p @ \(fps)fps • \(bitrateKbps / 1000) Mbps)..."
                self.connectStepLog = "1/4 Khởi tạo phiên tới \(targetIP)..."
                await self.waitForPreviousSessionTeardown()
                guard !Task.isCancelled, self.isStreaming else { return }
                self.sendRemoteLog(level: "INFO", msg: "Fast ping ON at \(targetIP) -> connecting immediately")
                self.launchChiakiSession(
                    host: targetIP,
                    registKey: regKey,
                    morning: morning,
                    width: width,
                    height: height,
                    fps: fps,
                    bitrateKbps: bitrateKbps
                )
                return
            }

            // Standby (620) or deep rest (0): burst wake continuously from phone + server & connect automatically when ON
            self.connectWatchdog?.cancel()
            let extendedWd = DispatchWorkItem { [weak self] in
                guard let self = self, self.isStreaming, !self.isConnected else { return }
                self.sendRemoteLog(level: "WARN", msg: "connectWatchdog 38s wake-timeout! lastStep=\(self.connectStepLog)")
                self.statusMessage = "⏱️ PS4 Pro khởi động từ Chế độ nghỉ quá 38s — thử bấm CHƠI NGAY lại!"
                self.stop()
            }
            self.connectWatchdog = extendedWd
            DispatchQueue.main.asyncAfter(deadline: .now() + 38.0, execute: extendedWd)

            self.statusMessage = "⚡ Đang bắn liên tiếp gói đánh thức PS4 (\(targetIP)) & tự kết nối khi máy lên..."
            self.connectStepLog = "⚡ Đang bật PS4 từ Chế độ nghỉ & tự kết nối..."
            self.sendRemoteLog(level: "INFO", msg: "Fast ping code=\(fast.code) at \(targetIP) -> multi-wave wake + auto-connect")

            let hintIP = targetIP
            Task { _ = await self.triggerServerWake(importUrl: importUrl, hostHint: hintIP) }

            var readyHost: String? = nil
            for attempt in 1...14 {
                guard !Task.isCancelled, self.isStreaming else { return }
                if attempt <= 8 || attempt % 2 == 1 {
                    let sendIP = targetIP
                    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                        DispatchQueue.global(qos: .userInitiated).async {
                            _ = nh_ios_wake_ps4(sendIP, regKey)
                            cont.resume()
                        }
                    }
                }
                guard !Task.isCancelled, self.isStreaming else { return }
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard !Task.isCancelled, self.isStreaming else { return }

                let res = await self.quickPingPS4(preferredIP: targetIP, timeoutMs: 300)
                if !res.ip.isEmpty && res.ip != targetIP {
                    targetIP = res.ip
                }
                if !res.ip.isEmpty && res.ip != self.profile.host {
                    self.profile.host = res.ip
                    self.saveProfile()
                }
                if res.code == 200 {
                    readyHost = targetIP
                    break
                }
                if attempt == 6 && !Task.isCancelled && self.isStreaming {
                    self.connectStepLog = "⚡ Vẫn đang bắn tiếp gói BẬT & chờ PS4 Pro mở màn hình chính..."
                }
            }

            guard !Task.isCancelled, self.isStreaming else { return }
            let finalHost = readyHost ?? targetIP
            if !finalHost.isEmpty && finalHost != self.profile.host {
                self.profile.host = finalHost
                self.saveProfile()
            }
            self.statusMessage = "Đang kết nối \(finalHost) (\(height)p @ \(fps)fps • \(bitrateKbps / 1000) Mbps)..."
            self.connectStepLog = "1/4 Khởi tạo phiên tới \(finalHost)..."
            await self.waitForPreviousSessionTeardown()
            guard !Task.isCancelled, self.isStreaming else { return }
            self.sendRemoteLog(level: "INFO", msg: "Auto-wake loop finished (ready=\(readyHost != nil)) -> connecting \(finalHost)")
            self.launchChiakiSession(
                host: finalHost,
                registKey: regKey,
                morning: morning,
                width: width,
                height: height,
                fps: fps,
                bitrateKbps: bitrateKbps
            )
        }
    }

    private func waitForPreviousSessionTeardown() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            sessionLifecycleQueue.async {
                cont.resume()
            }
        }
    }

    private func launchChiakiSession(
        host: String,
        registKey: String,
        morning: [UInt8],
        width: UInt32,
        height: UInt32,
        fps: UInt32,
        bitrateKbps: UInt32
    ) {
        pendingConnectParams = (host, registKey, morning, width, height, fps, bitrateKbps)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        var errBuf = [CChar](repeating: 0, count: 256)

        let sess = morning.withUnsafeBytes { mRaw -> OpaquePointer? in
            let mPtr = mRaw.bindMemory(to: UInt8.self).baseAddress!
            return nh_ios_session_start(
                host,
                registKey,
                mPtr,
                width,
                height,
                fps,
                bitrateKbps,
                false,
                { buf, size, _, user in
                    guard let buf = buf, let user = user, size > 0 else { return }
                    let me = Unmanaged<RemotePlaySession>.fromOpaque(user).takeUnretainedValue()
                    me.statLock.lock()
                    me.rxPacketCounter += 1
                    me.byteCounter += size
                    me.statLock.unlock()
                    me.decoder.decodeAnnexB(buf, count: size)
                },
                { ch, rate, user in
                    guard let user = user else { return }
                    let me = Unmanaged<RemotePlaySession>.fromOpaque(user).takeUnretainedValue()
                    me.audio.configure(channels: Int(ch), sampleRate: Double(rate))
                },
                { pcm, frames, user in
                    guard let pcm = pcm, let user = user, frames > 0 else { return }
                    let me = Unmanaged<RemotePlaySession>.fromOpaque(user).takeUnretainedValue()
                    me.audio.enqueuePCM(pcm, frameCount: Int(frames))
                },
                { evType, reason, msg, rL, rR, user in
                    guard let user = user else { return }
                    let me = Unmanaged<RemotePlaySession>.fromOpaque(user).takeUnretainedValue()
                    let text = msg != nil ? String(cString: msg!) : ""
                    DispatchQueue.main.async {
                        switch evType {
                        case 1:
                            me.connectWatchdog?.cancel()
                            me.connectWatchdog = nil
                            me.reconnectRetryTask?.cancel()
                            me.reconnectRetryTask = nil
                            me.inUseRetryCount = 0
                            me.isConnected = true
                            me.connectStepLog = ""
                            me.statusMessage = "Đang phát trực tiếp"
                            AppOrientationDelegate.lockLandscape()
                            me.sendRemoteLog(level: "INFO", msg: "CHIAKI_EVENT_CONNECTED (\(me.profile.height)p\(me.profile.fps))")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak me] in
                                guard let me = me, me.isConnected else { return }
                                me.requestIDR()
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak me] in
                                guard let me = me, me.isConnected else { return }
                                me.requestIDR()
                            }
                        case 2:
                            let isAlreadyInUse = (reason == 4) || text.lowercased().contains("already in use")
                            if me.isStreaming && !me.isConnected && isAlreadyInUse && me.inUseRetryCount < 6 {
                                me.inUseRetryCount += 1
                                let attempt = me.inUseRetryCount
                                me.displayLink?.invalidate()
                                me.displayLink = nil
                                me.statsTimer?.invalidate()
                                me.statsTimer = nil
                                if let dead = me.cSession {
                                    me.cSession = nil
                                    me.sessionLifecycleQueue.async {
                                        nh_ios_session_stop(dead)
                                    }
                                }
                                me.connectWatchdog?.cancel()
                                let retryWd = DispatchWorkItem { [weak me] in
                                    guard let me = me, me.isStreaming, !me.isConnected else { return }
                                    me.sendRemoteLog(level: "WARN", msg: "connectWatchdog 18s retry timeout! lastStep=\(me.connectStepLog)")
                                    me.statusMessage = "⏱️ Quá thời gian kết nối PS4 (18s) — thử bấm CHƠI NGAY lại"
                                    me.stop()
                                }
                                me.connectWatchdog = retryWd
                                DispatchQueue.main.asyncAfter(deadline: .now() + 18.0, execute: retryWd)

                                me.statusMessage = "⏳ PS4 đang đóng phiên vừa thoát — tự vào lại (\(attempt)/6)..."
                                me.connectStepLog = "⏳ Chờ PS4 giải phóng phiên cũ (\(attempt)/6)..."
                                me.sendRemoteLog(level: "INFO", msg: "RP_IN_USE reason=\(reason) -> staying in landscape & auto-retrying \(attempt)/6 in 1.25s")

                                me.reconnectRetryTask?.cancel()
                                me.reconnectRetryTask = Task { @MainActor [weak me] in
                                    try? await Task.sleep(nanoseconds: 1_250_000_000)
                                    guard let me = me, !Task.isCancelled, me.isStreaming, !me.isConnected,
                                          let p = me.pendingConnectParams else { return }
                                    await me.waitForPreviousSessionTeardown()
                                    guard !Task.isCancelled, me.isStreaming, !me.isConnected else { return }
                                    me.decoder.setBackgrounded(false)
                                    me.metalBox.setBackgrounded(false)
                                    me.connectStepLog = "1/4 Kết nối lại \(p.host) (lần \(attempt)/6)..."
                                    me.launchChiakiSession(
                                        host: p.host,
                                        registKey: p.registKey,
                                        morning: p.morning,
                                        width: p.width,
                                        height: p.height,
                                        fps: p.fps,
                                        bitrateKbps: p.bitrateKbps
                                    )
                                }
                                return
                            }
                            if me.isStreaming {
                                me.sendRemoteLog(level: "WARN", msg: "CHIAKI_EVENT_QUIT reason=\(reason) msg=\(text)")
                                me.statusMessage = "PS4 đã ngắt kết nối: \(text)"
                                me.stop()
                            }
                        case 3:
                            me.gamepad.triggerRumble(left: rL, right: rR)
                        case 4:
                            me.statusMessage = "⚠️ PS4 yêu cầu mã PIN ghép nối"
                        default:
                            break
                        }
                    }
                },
                { level, msg, user in
                    guard let user = user, let msg = msg else { return }
                    let me = Unmanaged<RemotePlaySession>.fromOpaque(user).takeUnretainedValue()
                    let raw = String(cString: msg)
                    me.handleChiakiLog(level: Int(level), raw: raw)
                },
                selfPtr,
                &errBuf,
                errBuf.count
            )
        }

        if let s = sess {
            cSession = s
            startPolling()
        } else {
            let msg = String(cString: errBuf)
            sendRemoteLog(level: "ERROR", msg: "nh_ios_session_start nil: \(msg)")
            statusMessage = "❌ Lỗi kết nối: \(msg)"
            stop()
        }
    }

    private func handleChiakiLog(level: Int, raw: String) {
        let lower = raw.lowercased()
        let isErr = (level & 1) != 0
        let isWarn = (level & 2) != 0

        var milestone: String? = nil
        if lower.contains("trying to request session") || lower.contains("sending session request") {
            milestone = "1/4 Gửi yêu cầu phiên TCP 9295..."
        } else if lower.contains("starting ctrl") || lower.contains("sending ctrl request") {
            milestone = "2/4 Xác thực kênh điều khiển Ctrl..."
        } else if lower.contains("starting senkusha") {
            milestone = "3/4 Đo mạng & MTU (Senkusha)..."
        } else if lower.contains("takion connecting (version 9)") || lower.contains("streamconnection sending big") {
            milestone = "4/4 Mở luồng Video/Audio 1080p60..."
        } else if isErr {
            milestone = "⚠️ \(raw)"
        }

        let isPacketLossSpam =
            lower.contains("missing unit") ||
            lower.contains("corrupt frame") ||
            lower.contains("failed to complete frame") ||
            lower.contains("could not flush frame") ||
            lower.contains("takion dropping data")

        if !isPacketLossSpam && (isErr || isWarn || milestone != nil || lower.contains("switched to profile") || lower.contains("bang received")) {
            let now = CFAbsoluteTimeGetCurrent()
            var shouldSend = true
            remoteLogThrottleLock.lock()
            if isConnected && (now - lastRemoteLogAt) < 1.5 {
                shouldSend = false
            } else {
                lastRemoteLogAt = now
            }
            remoteLogThrottleLock.unlock()

            if shouldSend {
                let tag = isErr ? "ERR" : (isWarn ? "WARN" : "INFO")
                sendRemoteLog(level: tag, msg: raw)
            }
        }

        if let step = milestone {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isStreaming, !self.isConnected else { return }
                self.connectStepLog = step
            }
        }
    }

    func stop(putToBed: Bool = false) {
        wakePollTask?.cancel()
        wakePollTask = nil
        reconnectRetryTask?.cancel()
        reconnectRetryTask = nil
        pendingConnectParams = nil
        inUseRetryCount = 0
        connectWatchdog?.cancel()
        connectWatchdog = nil
        displayLink?.invalidate()
        displayLink = nil
        statsTimer?.invalidate()
        statsTimer = nil
        psOverlayHeld = false
        psOverlayMinUntil = 0

        metalBox.pauseAndClear()
        audio.stop()
        decoder.invalidateAsync()
        Task { @MainActor [weak self] in
            self?.translator.stopAll()
        }

        if let s = cSession {
            cSession = nil
            sessionLifecycleQueue.async {
                if putToBed {
                    _ = nh_ios_session_goto_bed(s)
                    Thread.sleep(forTimeInterval: 0.6)
                }
                nh_ios_session_stop(s)
            }
        }

        if Thread.isMainThread {
            MainActor.assumeIsolated {
                finishStopOnMain()
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.finishStopOnMain()
            }
        }
    }

    @MainActor
    private func finishStopOnMain() {
        UIApplication.shared.isIdleTimerDisabled = false
        if isConnected || statusMessage == "Đang phát trực tiếp" || statusMessage.hasPrefix("Đang kết nối") || statusMessage.hasPrefix("⚡ Đang bắn") {
            statusMessage = "Đã dừng Remote Play"
        }
        isStreaming = false
        isConnected = false
        isWakingPS4 = false
        wakeWaveCount = 0
        touchInput = ControllerSnapshot()
        connectStepLog = ""
        liveFps = 0
        liveMbps = 0
        StreamPresentationCoordinator.shared.dismiss()
    }

    func requestIDR() {
        if let s = cSession { nh_ios_session_request_idr(s) }
    }

    func resetTouchInput() {
        touchInput = ControllerSnapshot()
    }

    func setPSButtonHeld(_ held: Bool) {
        psOverlayHeld = held
        if held {
            psOverlayMinUntil = max(psOverlayMinUntil, CACurrentMediaTime() + 0.18)
        }
    }

    func pulseButton(_ bit: GamepadManager.Bit) {
        pulseButtons |= bit.rawValue
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            self.pulseButtons &= ~bit.rawValue
        }
    }

    func pulseTouchpad(x: UInt16 = 960, y: UInt16 = 470) {
        pulseButtons |= GamepadManager.Bit.touchpad.rawValue
        pulseTouch = (true, x, y)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            self.pulseButtons &= ~GamepadManager.Bit.touchpad.rawValue
            self.pulseTouch = nil
        }
    }

    private func startPolling() {
        let dl = CADisplayLink(target: self, selector: #selector(onTick))
        dl.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        dl.add(to: .main, forMode: .common)
        displayLink = dl

        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.statLock.lock()
            let rx = self.rxPacketCounter
            let dec = self.decodedFrameCounter
            let b = self.byteCounter
            self.rxPacketCounter = 0
            self.decodedFrameCounter = 0
            self.byteCounter = 0
            self.statLock.unlock()
            self.liveFps = dec
            self.liveMbps = Double(b * 8) / 1_000_000.0

            if self.isConnected && !self.isAppInBackground && rx > 5 && dec == 0 {
                self.decoder.forceResetSession()
                self.requestIDR()
            }
        }
    }

    @objc private func onTick() {
        guard let s = cSession else { return }
        let hw = gamepad.poll()
        var extraMask = pulseButtons
        if psOverlayHeld || CACurrentMediaTime() < psOverlayMinUntil {
            extraMask |= GamepadManager.Bit.ps.rawValue
        }
        let buttons = hw.buttons | touchInput.buttons | extraMask
        let l2 = max(hw.l2, touchInput.l2)
        let r2 = max(hw.r2, touchInput.r2)
        let lx = hw.lx != 0 ? hw.lx : touchInput.lx
        let ly = hw.ly != 0 ? hw.ly : touchInput.ly
        let rx = hw.rx != 0 ? hw.rx : touchInput.rx
        let ry = hw.ry != 0 ? hw.ry : touchInput.ry

        var tAct = false
        var tx: UInt16 = 960
        var ty: UInt16 = 470
        if let pt = pulseTouch {
            tAct = pt.active; tx = pt.x; ty = pt.y
        } else if touchInput.touchActive {
            tAct = true; tx = touchInput.tx; ty = touchInput.ty
        } else if hw.touchActive {
            tAct = true; tx = hw.tx; ty = hw.ty
        }

        nh_ios_session_set_controller(s, buttons, l2, r2, lx, ly, rx, ry, tAct, tx, ty)
    }

    private func hexToBytes(_ hex: String) -> [UInt8]? {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let b = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(b)
            idx = next
        }
        return out
    }
}
