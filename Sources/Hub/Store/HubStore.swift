import Foundation
import SwiftUI
import UIKit

enum HubTab: Int, CaseIterable, Identifiable {
    case cinema = 0
    case camera = 1
    case overview = 2
    case ps4 = 3
    case utilities = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .cinema: return "Rạp Phim"
        case .camera: return "Camera"
        case .overview: return "Tổng quan"
        case .ps4: return "PS4"
        case .utilities: return "Tiện ích"
        }
    }

    var icon: String {
        switch self {
        case .cinema: return "play.tv.fill"
        case .camera: return "video.fill"
        case .overview: return "house.fill"
        case .ps4: return "gamecontroller.fill"
        case .utilities: return "square.grid.2x2.fill"
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Theo máy"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class HubStore: ObservableObject {
    @Published var selectedTab: HubTab = .overview {
        didSet {
            if oldValue != selectedTab, !requiresPin {
                Task { await loadForTab(selectedTab, force: false) }
            }
        }
    }

    // Connection & Auth
    @Published var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: "nh_hub_server_url")
            api.baseURLString = serverURL
        }
    }
    @Published var appearance: AppAppearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "nh_hub_appearance")
        }
    }
    @Published var appTheme: AppTheme {
        willSet {
            AppThemeManager.current = newValue
        }
        didSet {
            AppThemeManager.current = appTheme
            UserDefaults.standard.set(appTheme.rawValue, forKey: "nh_hub_theme")
        }
    }
    @Published var requiresPin: Bool = false
    @Published var pinError: String?
    @Published var isCheckingAuth: Bool = true
    @Published var isConnected: Bool = false

    // Live Data
    @Published var metrics: MetricsResponse?
    @Published var lights: [HASEntity] = []
    @Published var togglingLightIds: Set<String> = []
    @Published var deye: DeyeResponse?
    @Published var frigate: FrigateResponse?
    @Published var frigateStats: FrigateStatsResponse?
    @Published var khoNightAlarmEnabled: Bool = true
    @Published var isTogglingKhoAlarm: Bool = false
    @Published var weather: WeatherResponse?
    @Published var antigravityQuota: AntigravityQuotaResponse?
    @Published var intercomStatus: IntercomStatusResponse?
    @Published var voiceConfig: VoiceConfig = VoiceConfig()
    @Published var apps: [HubAppItem] = []
    @Published var adguardDevices: AdGuardDevicesResponse?
    @Published var ps4Status: PS4StatusResponse?
    @Published var latestRelease: IOSAppReleaseInfo?

    @Published var lastError: String?
    @Published var isRefreshingSolar: Bool = false
    @Published var isRefreshingAgyQuota: Bool = false

    let api: HubAPIClient
    private var pollTask: Task<Void, Never>?
    private var hasStarted: Bool = false

    init() {
        let savedURL = UserDefaults.standard.string(forKey: "nh_hub_server_url") ?? "https://home.namhung.site"
        let savedTheme = AppAppearance(rawValue: UserDefaults.standard.string(forKey: "nh_hub_appearance") ?? "system") ?? .system
        if !UserDefaults.standard.bool(forKey: "nh_hub_theme_daylight_default_v1") {
            UserDefaults.standard.set(true, forKey: "nh_hub_theme_daylight_default_v1")
            UserDefaults.standard.set(AppTheme.daylight.rawValue, forKey: "nh_hub_theme")
        }
        let savedStyle = AppTheme(rawValue: UserDefaults.standard.string(forKey: "nh_hub_theme") ?? AppTheme.daylight.rawValue) ?? .daylight
        AppThemeManager.current = savedStyle
        self.serverURL = savedURL
        self.appearance = savedTheme
        self.appTheme = savedStyle
        self.api = HubAPIClient(baseURLString: savedURL)
        restoreCachedSnapshots()
    }

    private func cacheKey(_ name: String) -> String { "nh_hub_cache_v1_\(name)" }

    private func saveCache<T: Encodable>(_ value: T, name: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: cacheKey(name))
        }
    }

    private func loadCache<T: Decodable>(_ type: T.Type, name: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func restoreCachedSnapshots() {
        if let v = loadCache(DeyeResponse.self, name: "deye") { deye = v }
        if let v = loadCache(MetricsResponse.self, name: "metrics") { metrics = v }
        if let v = loadCache([HASEntity].self, name: "lights") { lights = v }
        if let v = loadCache(WeatherResponse.self, name: "weather") { weather = v }
        if let v = loadCache(AntigravityQuotaResponse.self, name: "agy_quota") { antigravityQuota = v }
        if let v = loadCache(FrigateResponse.self, name: "frigate") { frigate = v }
        if let v = loadCache(FrigateStatsResponse.self, name: "frigate_stats") { frigateStats = v }
        if let v = loadCache([HubAppItem].self, name: "apps") { apps = v }
        if let v = loadCache(VoiceConfig.self, name: "voice") { voiceConfig = v }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        Task {
            await checkAuthAndLoad()
            startPolling()
        }
    }

    func resume() {
        guard hasStarted else { start(); return }
        Task {
            await loadForTab(selectedTab, force: false)
        }
        startPolling()
    }

    func pause() {
        pollTask?.cancel()
        pollTask = nil
    }

    func checkAuthAndLoad() async {
        isCheckingAuth = true
        defer { isCheckingAuth = false }
        Task { await checkIOSUpdate() }
        do {
            let st: AuthStatusResponse = try await api.get("/api/auth/status")
            isConnected = true
            requiresPin = !st.authenticated
            pinError = nil
            if st.authenticated {
                await loadForTab(selectedTab, force: false)
                Task {
                    if selectedTab != .overview {
                        await fetchDeye(force: false)
                        await fetchLights()
                        await fetchMetrics()
                        await fetchWeather()
                        await fetchAntigravityQuota()
                    }
                    if selectedTab != .camera { await fetchFrigate() }
                    await fetchApps()
                }
            }
        } catch {
            isConnected = false
            lastError = error.localizedDescription
        }
    }

    func login(pin: String) async -> Bool {
        pinError = nil
        do {
            let res: AuthLoginResponse = try await api.post("/api/auth/login", body: ["pin": pin])
            if res.ok == true {
                requiresPin = false
                hapticSuccess()
                await refreshAll()
                return true
            } else {
                pinError = res.error ?? "Mã PIN không đúng."
                hapticError()
                return false
            }
        } catch {
            pinError = error.localizedDescription
            hapticError()
            return false
        }
    }

    func loadForTab(_ tab: HubTab, force: Bool) async {
        switch tab {
        case .cinema:
            break
        case .camera:
            await withTaskGroup(of: Void.self) { g in
                g.addTask { await self.fetchFrigate() }
                g.addTask { await self.fetchFrigateStats() }
            }
        case .overview:
            await withTaskGroup(of: Void.self) { g in
                g.addTask { await self.fetchDeye(force: force) }
                g.addTask { await self.fetchLights() }
                g.addTask { await self.fetchMetrics() }
                g.addTask { await self.fetchAntigravityQuota(force: force) }
                if force || self.weather == nil {
                    g.addTask { await self.fetchWeather() }
                }
            }
        case .ps4:
            break
        case .utilities:
            if force || self.apps.isEmpty { await self.fetchApps() }
        }
    }

    func refreshAll() async {
        await loadForTab(selectedTab, force: true)
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task {
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled || requiresPin { continue }
                tick += 1
                switch selectedTab {
                case .cinema:
                    break
                case .camera:
                    if tick % 3 == 0 { await fetchFrigate() }
                case .overview:
                    await fetchMetrics()
                    if tick % 2 == 0 { await fetchLights() }
                    if tick % 3 == 0 { await fetchDeye(force: false) }
                    if tick % 12 == 0 { await fetchAntigravityQuota(force: false) }
                case .ps4:
                    break
                case .utilities:
                    break
                }
            }
        }
    }

    // MARK: - Fetchers
    func fetchMetrics() async {
        do {
            let data: MetricsResponse = try await api.get("/api/metrics")
            metrics = data
            isConnected = true
            saveCache(data, name: "metrics")
        } catch HubAPIError.unauthorized {
            requiresPin = true
        } catch {}
    }

    func fetchLights() async {
        do {
            let data: HASResponse = try await api.get("/api/widgets/has")
            if let list = data.entities {
                lights = list
                saveCache(list, name: "lights")
            }
        } catch HubAPIError.unauthorized {
            requiresPin = true
        } catch {}
    }

    func toggleLight(_ entity: HASEntity) async {
        hapticImpact(.medium)
        togglingLightIds.insert(entity.entityId)
        // Optimistic update
        if let idx = lights.firstIndex(where: { $0.entityId == entity.entityId }) {
            lights[idx].state = entity.isOn ? "off" : "on"
        }
        defer { togglingLightIds.remove(entity.entityId) }
        do {
            let _: BasicActionResponse = try await api.post("/api/widgets/has/toggle", body: [
                "entityId": entity.entityId,
                "domain": entity.domain ?? "switch"
            ])
            try? await Task.sleep(nanoseconds: 350_000_000)
            await fetchLights()
        } catch {
            // Revert on failure
            await fetchLights()
            hapticError()
        }
    }

    func fetchKhoNightAlarm() async {
        do {
            let res: KhoNightAlarmResponse = try await api.get("/api/security/kho-night-alarm")
            if let enabled = res.enabled {
                khoNightAlarmEnabled = enabled
            }
        } catch {}
    }

    func toggleKhoNightAlarm() async {
        hapticImpact(.medium)
        let next = !khoNightAlarmEnabled
        khoNightAlarmEnabled = next
        isTogglingKhoAlarm = true
        defer { isTogglingKhoAlarm = false }
        do {
            let res: KhoNightAlarmResponse = try await api.post("/api/security/kho-night-alarm", body: ["enabled": next])
            if let enabled = res.enabled {
                khoNightAlarmEnabled = enabled
            }
        } catch {
            khoNightAlarmEnabled = !next
            hapticError()
        }
    }

    func fetchDeye(force: Bool = false) async {
        if force { isRefreshingSolar = true }
        defer { if force { isRefreshingSolar = false } }
        do {
            let path = force ? "/api/widgets/deye?refresh=1" : "/api/widgets/deye"
            let data: DeyeResponse = try await api.get(path)
            deye = data
            isConnected = true
            saveCache(data, name: "deye")
        } catch HubAPIError.unauthorized {
            requiresPin = true
        } catch {}
    }

    func fetchFrigate() async {
        do {
            let data: FrigateResponse = try await api.get("/api/widgets/frigate")
            let oldIds = ((frigate?.sanSnapshots ?? []) + (frigate?.khoSnapshots ?? [])).map(\.id)
            let newIds = ((data.sanSnapshots ?? []) + (data.khoSnapshots ?? [])).map(\.id)
            if oldIds != newIds || frigate?.personCount24h != data.personCount24h || frigate == nil {
                frigate = data
                saveCache(data, name: "frigate")
            }
        } catch HubAPIError.unauthorized {
            requiresPin = true
        } catch {}
    }

    func fetchFrigateStats() async {
        do {
            let data: FrigateStatsResponse = try await api.get("/api/frigate/stats")
            if data.ok == true {
                frigateStats = data
                saveCache(data, name: "frigate_stats")
            }
        } catch {}
    }

    func fetchCameraTimeline(camera: String, date: String?, limit: Int = 1500) async -> FrigateTimelineResponse? {
        do {
            let camEnc = camera.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? camera
            let dateQuery = (date != nil && !date!.isEmpty) ? "&date=\(date!)" : ""
            let data: FrigateTimelineResponse = try await api.get("/api/frigate/timeline?camera=\(camEnc)\(dateQuery)&limit=\(limit)")
            return data
        } catch {
            return nil
        }
    }

    func fetchPlaybackDay(camera: String, date: String?) async -> FrigatePlaybackDayResponse? {
        do {
            let camEnc = camera.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? camera
            let dateQuery = (date != nil && !date!.isEmpty) ? "&date=\(date!)" : ""
            let data: FrigatePlaybackDayResponse = try await api.get("/api/frigate/playback-day?camera=\(camEnc)\(dateQuery)")
            return data
        } catch {
            return nil
        }
    }

    func fetchEventsBefore(camera: String, before: Double, limit: Int = 16) async -> FrigateEventsPageResponse? {
        do {
            let camEnc = camera.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? camera
            let beforeInt = Int(floor(before))
            let data: FrigateEventsPageResponse = try await api.get("/api/frigate/events-before?camera=\(camEnc)&before=\(beforeInt)&limit=\(limit)")
            return data
        } catch {
            return nil
        }
    }

    func fetchWeather(force: Bool = false) async {
        do {
            let data: WeatherResponse = try await api.get(force ? "/api/widgets/weather?refresh=1" : "/api/widgets/weather")
            weather = data
            saveCache(data, name: "weather")
        } catch {}
    }

    func fetchAntigravityQuota(force: Bool = false) async {
        if force { isRefreshingAgyQuota = true }
        defer { if force { isRefreshingAgyQuota = false } }
        do {
            let data: AntigravityQuotaResponse = try await api.get(
                force ? "/api/widgets/antigravity-quota?force=1" : "/api/widgets/antigravity-quota"
            )
            if data.ok == true {
                antigravityQuota = data
                saveCache(data, name: "agy_quota")
            }
        } catch {}
    }

    func fetchIntercom() async {
        await fetchIntercomStatusOnly()
        do {
            let res: VoiceConfigResponse = try await api.get("/api/intercom/voice-config")
            if let cfg = res.config {
                voiceConfig = cfg
                saveCache(cfg, name: "voice")
            }
        } catch {}
    }

    func fetchIntercomStatusOnly() async {
        do {
            let st: IntercomStatusResponse = try await api.get("/api/intercom/status")
            intercomStatus = st
        } catch {}
    }

    func setSpeakerVolume(_ volume: Int) async {
        do {
            let _: BasicActionResponse = try await api.post("/api/intercom/volume", body: ["volume": volume])
        } catch {}
    }

    func playVoiceSlot(_ slot: String) async -> Bool {
        hapticImpact(.light)
        do {
            let res: BasicActionResponse = try await api.post("/api/intercom/play-slot", body: ["slot": slot])
            return res.ok == true
        } catch {
            return false
        }
    }

    func generateAIVoice(slot: String, text: String, voice: String, style: String) async -> (Bool, String) {
        do {
            let res: BasicActionResponse = try await api.post("/api/intercom/generate-voice", body: [
                "slot": slot, "text": text, "voice": voice, "style": style
            ])
            if res.ok == true {
                await fetchIntercom()
                hapticSuccess()
                return (true, "Đã tạo giọng AI & xuất MP3 chuẩn loa!")
            }
            return (false, res.error ?? "Không tạo được giọng AI.")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func sendIntercomWav(_ wavData: Data) async -> Bool {
        do {
            let res: BasicActionResponse = try await api.postBinary("/api/intercom/speak", data: wavData, contentType: "audio/wav")
            if res.ok == true {
                hapticSuccess()
                return true
            }
            return false
        } catch {
            hapticError()
            return false
        }
    }

    func fetchApps() async {
        do {
            let res: AppsResponse = try await api.get("/api/apps")
            let list = (res.apps ?? []).filter { $0.hidden != true }
            apps = list
            saveCache(list, name: "apps")
        } catch {}
    }

    // MARK: - AdGuard Home Devices & DHCP Static Leases
    func fetchAdGuardDevices() async {
        do {
            let res: AdGuardDevicesResponse = try await api.get("/api/adguard/devices")
            adguardDevices = res
        } catch {}
    }

    func toggleAdGuardProtection(enabled: Bool) async {
        hapticImpact(.medium)
        do {
            let res: BasicActionResponse = try await api.post("/api/widgets/adguard/protection", body: [
                "enabled": enabled
            ])
            if res.ok == true {
                await fetchAdGuardDevices()
            }
        } catch {
            hapticError()
        }
    }

    func setAdGuardStaticLease(mac: String, ip: String, hostname: String) async -> (Bool, String) {
        hapticImpact(.medium)
        do {
            let res: BasicActionResponse = try await api.post("/api/adguard/dhcp/set-static", body: [
                "mac": mac,
                "ip": ip,
                "hostname": hostname
            ])
            if res.ok == true {
                hapticSuccess()
                await fetchAdGuardDevices()
                return (true, "Đã set IP tĩnh \(ip) cho \(hostname)")
            }
            hapticError()
            return (false, res.error ?? "Không thể set IP tĩnh")
        } catch {
            hapticError()
            return (false, error.localizedDescription)
        }
    }

    func removeAdGuardStaticLease(mac: String, ip: String, hostname: String) async -> Bool {
        hapticImpact(.medium)
        do {
            let res: BasicActionResponse = try await api.post("/api/adguard/dhcp/remove-static", body: [
                "mac": mac,
                "ip": ip,
                "hostname": hostname
            ])
            if res.ok == true {
                await fetchAdGuardDevices()
                return true
            }
            return false
        } catch {
            hapticError()
            return false
        }
    }

    func fetchPS4() async {
        do {
            let st: PS4StatusResponse = try await api.get("/api/ps4/status")
            ps4Status = st
        } catch {}
    }

    func sendPS4Action(_ path: String, body: [String: Any]? = nil) async {
        hapticImpact(.light)
        do {
            let _: BasicActionResponse = try await api.post(path, body: body)
            try? await Task.sleep(nanoseconds: 600_000_000)
            await fetchPS4()
        } catch {}
    }

    func sendFPTKey(_ key: String) async {
        hapticImpact(.light)
        do {
            let _: BasicActionResponse = try await api.post("/api/fpt/key", body: ["key": key])
        } catch {}
    }

    func checkIOSUpdate() async {
        do {
            let info: IOSAppReleaseInfo = try await api.get("/api/ios-ps4play/latest?sync=1")
            latestRelease = info
        } catch {}
    }

    func openSideStoreUpdate() {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let ipaURLStr = "\(base)/api/ios-ps4play/NamHungPS4Play.ipa"
        if let encodedIpa = ipaURLStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let installURL = URL(string: "sidestore://install?url=\(encodedIpa)"),
           UIApplication.shared.canOpenURL(installURL) {
            UIApplication.shared.open(installURL)
            return
        }
        let srcURLStr = "\(base)/api/ios-ps4play/source.json"
        if let encodedSrc = srcURLStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let sourceURL = URL(string: "sidestore://source?url=\(encodedSrc)") {
            UIApplication.shared.open(sourceURL)
        }
    }

    // MARK: - Media URLs
    func hlsStreamURL(for camera: String) -> URL? {
        let encoded = camera.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? camera
        return api.url(for: "/api/go2rtc/stream.m3u8?src=\(encoded)&mp4")
    }

    func vodStreamURL(camera: String, start: Int, end: Int) -> URL? {
        let encoded = camera.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? camera
        return api.url(for: "/api/frigate/vod/\(encoded)/start/\(start)/end/\(end)/master.m3u8")
    }

    func liveCameraSnapshotURL(for camera: String, tick: Int) -> URL? {
        let encoded = camera.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? camera
        return api.url(for: "/api/frigate/snapshot/\(encoded)?t=\(tick)")
    }

    func snapshotURL(for eventId: String, full: Bool = false) -> URL? {
        let encoded = eventId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? eventId
        return api.url(for: "/api/frigate/event-snapshot/\(encoded)\(full ? "?full=1" : "")")
    }

    func clipURL(for eventId: String) -> URL? {
        let encoded = eventId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? eventId
        return api.url(for: "/api/frigate/event-clip/\(encoded)")
    }

    // MARK: - Haptics
    func hapticImpact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    func hapticSuccess() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func hapticError() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Formatters (Cached singletons for 120Hz scrolling)
enum HubFormat {
    private static let intFormatter: NumberFormatter = {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        fmt.groupingSeparator = "."
        fmt.maximumFractionDigits = 0
        return fmt
    }()

    private static let snapDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "HH:mm • dd/MM"
        return fmt
    }()

    static func vnd(_ value: Double?) -> String {
        guard let v = value else { return "--" }
        let str = intFormatter.string(from: NSNumber(value: round(v))) ?? "\(Int(v))"
        return "\(str) ₫"
    }

    static func watts(_ value: Double?) -> String {
        guard let v = value else { return "-- W" }
        let str = intFormatter.string(from: NSNumber(value: round(v))) ?? "\(Int(v))"
        return "\(str) W"
    }

    static func bytes(_ value: Double?) -> String {
        guard let v = value, v > 0 else { return "0 B" }
        let gb = v / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = v / 1_048_576
        if mb >= 1 { return String(format: "%.0f MB", mb) }
        return String(format: "%.0f KB", v / 1024)
    }

    static func speed(_ bps: Double?) -> String {
        guard let v = bps, v > 0 else { return "0 KB/s" }
        let mb = v / 1_048_576
        if mb >= 1 { return String(format: "%.1f MB/s", mb) }
        return String(format: "%.0f KB/s", v / 1024)
    }

    static func uptime(_ seconds: Int?) -> String {
        guard let s = seconds, s > 0 else { return "--" }
        let d = s / 86400
        let h = (s % 86400) / 3600
        let m = (s % 3600) / 60
        if d > 0 { return "\(d) ngày \(h)g" }
        if h > 0 { return "\(h)g \(m)p" }
        return "\(m) phút"
    }

    static func snapTime(_ epoch: Double?) -> String {
        guard let t = epoch, t > 0 else { return "" }
        return snapDateFormatter.string(from: Date(timeIntervalSince1970: t))
    }
}
