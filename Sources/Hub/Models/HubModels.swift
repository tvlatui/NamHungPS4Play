import Foundation

// MARK: - Auth
struct AuthStatusResponse: Codable {
    let authenticated: Bool
    let authorized: Bool?
    let pinEnabled: Bool?
    let isLan: Bool?
    let clientIp: String?

    enum CodingKeys: String, CodingKey {
        case authenticated, authorized, pinEnabled, isLan, clientIp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let auth1 = try c.decodeIfPresent(Bool.self, forKey: .authenticated)
        let auth2 = try c.decodeIfPresent(Bool.self, forKey: .authorized)
        self.authenticated = auth1 ?? auth2 ?? false
        self.authorized = auth2
        self.pinEnabled = try c.decodeIfPresent(Bool.self, forKey: .pinEnabled)
        self.isLan = try c.decodeIfPresent(Bool.self, forKey: .isLan)
        self.clientIp = try c.decodeIfPresent(String.self, forKey: .clientIp)
    }
}

struct AuthLoginResponse: Codable {
    let ok: Bool?
    let error: String?
}

// MARK: - Server Metrics
struct MetricsResponse: Codable {
    let hostname: String?
    let uptime: Int?
    let cpu: CPUMetrics?
    let igpu: IGPUMetrics?
    let thermals: ThermalMetrics?
    let memory: MemoryMetrics?
    let disks: [DiskMetrics]?
    let network: NetworkMetrics?
    let history: [MetricHistoryPoint]?
}

struct CPUMetrics: Codable {
    let model: String?
    let cores: Int?
    let percent: Double?
    let load: LoadAvg?
}

struct LoadAvg: Codable {
    let m1: Double?
    let m5: Double?
    let m15: Double?
}

struct IGPUMetrics: Codable {
    let available: Bool?
    let model: String?
    let percent: Double?
    let temp: Double?
    let tempSource: String?
    let actFreqMhz: Double?
    let maxFreqMhz: Double?
    let powerW: Double?
}

struct ThermalMetrics: Codable {
    let cpuTemp: Double?
    let cpuSensorType: String?
    let sensors: [ThermalSensor]?
}

struct ThermalSensor: Codable, Identifiable {
    var id: String { zone ?? type ?? UUID().uuidString }
    let zone: String?
    let type: String?
    let celsius: Double?
}

struct MemoryMetrics: Codable {
    let total: Double?
    let used: Double?
    let available: Double?
    let percent: Double?
}

struct DiskMetrics: Codable {
    let filesystem: String?
    let mount: String?
    let total: Double?
    let used: Double?
    let avail: Double?
    let percent: Double?
}

struct NetworkMetrics: Codable {
    let rxBytesPerSec: Double?
    let txBytesPerSec: Double?
    let iface: String?
}

struct MetricHistoryPoint: Codable, Identifiable {
    var id: Double { ts ?? 0 }
    let ts: Double?
    let cpu: Double?
    let temp: Double?
    let igpu: Double?
    let igpuTemp: Double?
    let ram: Double?
    let rx: Double?
    let tx: Double?
}

// MARK: - Home Assistant Quick Lights
struct HASResponse: Codable {
    let ok: Bool?
    let entities: [HASEntity]?
}

struct HASEntity: Codable, Identifiable {
    var id: String { entityId }
    let entityId: String
    let domain: String?
    let name: String
    var state: String
    let unit: String?

    var isOn: Bool { state.lowercased() == "on" }
}

// MARK: - Solar Deye 6kW
struct DeyeResponse: Codable {
    let ok: Bool?
    let source: String?
    let error: String?
    let hw: DeyeHardware?
    let overnight: DeyeOvernight?
    let monthly: DeyeMonthly?
    let metrics: DeyeMetrics?
    let batteryHealth: DeyeBatteryHealth?
}

struct DeyeSocJump: Codable {
    let fromSoc: Double?
    let toSoc: Double?
    let delta: Int?
    let volt: Double?
    let tempC: Double?
    let day: String?
    let ts: Double?
}

struct DeyeBatteryHealth: Codable {
    let status: String?
    let label: String?
    let nominalKwh: Double?
    let estimatedUsableKwh: Double?
    let estimatedPackKwh: Double?
    let sohPercent: Int?
    let restingFullVolt: Double?
    let currentVolt: Double?
    let avgCellVolt: Double?
    let tempC: Double?
    let lastSocJump: DeyeSocJump?
    let recentJumpsCount: Int?
    let advice: String?
}

struct DeyeHardware: Codable {
    let inverterSn: String?
    let loggerSn: String?
    let loggerIp: String?
    let loggerOnline: Bool?
    let loggerLatencyMs: Int?
    let ratedKw: Double?
    let batteryType: String?
    let pricePerKwh: Double?
}

struct DeyeOvernight: Codable {
    let lastNight: DeyeOvernightCycle?
    let tonight: DeyeOvernightCycle?
}

struct DeyeOvernightCycle: Codable {
    let startSoc: Double?
    let endSoc: Double?
    let socDrop: Double?
    let dischargedKwh: Double?
    let startTime: String?
    let endTime: String?
    let completed: Bool?
}

struct DeyeMonthly: Codable {
    let ym: String?
    let pvKwh: Double?
    let loadKwh: Double?
    let gridDeyeKwh: Double?
    let gridTrickleKwh: Double?
    let gridOnHours: Double?
    let gridOffHours: Double?
    let gridKwh: Double?
    let selfLossKwh: Double?
    let netSavedKwh: Double?
    let savedVndWithVat: Double?
    let savedTier: Int?
    let gridVndWithVat: Double?
    let gridTier: Int?
}

struct DeyeMetrics: Codable {
    let pvPowerW: Double?
    let pvVolt1: Double?
    let inverterOutputW: Double?
    let inverterStatus: String?
    let loadPowerW: Double?
    let dailyLoadKwh: Double?
    let gridPowerW: Double?
    let gridVolt: Double?
    let dailyGridBuyKwh: Double?
    let dailyKwh: Double?
    let totalMwh: Double?
    let savedTodayVnd: Double?
    let batterySoc: Double?
    let batteryStatus: String?
    let batteryCapAh: Double?
    let batteryPowerW: Double?
    let batteryVoltageV: Double?
    let batteryCurrentA: Double?
    let batteryTempC: Double?
    let dailyBatChargeKwh: Double?
    let dailyBatDischargeKwh: Double?
    let tempC: Double?
    let collectionTime: Double?
}

// MARK: - Frigate AI Cameras
struct FrigateResponse: Codable {
    let ok: Bool?
    let cameras: [FrigateCamera]?
    let totalCameras: Int?
    let personCount24h: Int?
    let sanSnapshots: [FrigateSnapshot]?
    let khoSnapshots: [FrigateSnapshot]?
}

struct FrigateCamera: Codable, Identifiable {
    var id: String { name }
    let name: String
    let label: String?
    let fps: Double?
    let detectionFps: Double?
    let quality: String?
}

struct FrigateSnapshot: Codable, Identifiable, Hashable {
    let id: String
    let camera: String
    let camLabel: String?
    let label: String?
    let score: Int?
    let startTime: Double?
    let hasClip: Bool?
    let hour: Int?
    let zones: [String]?

    var displayCam: String {
        if let camLabel, !camLabel.isEmpty { return camLabel }
        return camera == "cam_b852504c" ? "Cam Kho" : "Cam Sân"
    }

    var isKho: Bool { camera == "cam_b852504c" }
}

struct FrigateTimelineResponse: Codable {
    let ok: Bool?
    let camera: String?
    let camLabel: String?
    let date: String?
    let earliestDate: String?
    let latestDate: String?
    let retentionDays: Int?
    let availableDates: [String]?
    let totalEvents: Int?
    let sanCount: Int?
    let khoCount: Int?
    let clipCount: Int?
    let hourlyCounts: [FrigateHourlyCount]?
    let events: [FrigateSnapshot]?
}

struct FrigateEventsPageResponse: Codable {
    let ok: Bool?
    let camera: String?
    let earliestDate: String?
    let hasMore: Bool?
    let nextBefore: Double?
    let events: [FrigateSnapshot]?
}

struct FrigateStatsResponse: Codable {
    let ok: Bool?
    let today: String?
    let earliestDate: String?
    let latestDate: String?
    let recordedDates: [String]?
    let retentionDays: Int?
    let todayTotal: Int?
    let todaySan: Int?
    let todayKho: Int?
    let hourlyToday: [FrigateHourlyCount]?
    let dailyStats: [FrigateDailyStat]?
    let cameras: [FrigateCamera]?
}

struct FrigateHourlyCount: Codable, Identifiable {
    var id: Int { hour }
    let hour: Int
    let san: Int
    let kho: Int
    let total: Int
}

struct FrigateDailyStat: Codable, Identifiable {
    var id: String { date }
    let date: String
    let san: Int
    let kho: Int
    let total: Int
}

struct FrigatePlaybackSegment: Codable, Identifiable, Hashable {
    var id: Double { s }
    let s: Double
    let e: Double
    let d: Double
    let m: Int?
    let o: Int?
}

struct FrigatePlaybackEvent: Codable, Identifiable, Hashable {
    let id: String
    let s: Double
    let e: Double
    let label: String?
    let score: Int?
    let hasClip: Bool?
}

struct FrigatePlaybackDayResponse: Codable {
    let ok: Bool?
    let camera: String?
    let date: String?
    let today: String?
    let dayStart: Double?
    let dayEnd: Double?
    let availableDates: [String]?
    let segments: [FrigatePlaybackSegment]?
    let events: [FrigatePlaybackEvent]?
    let error: String?
}

struct IntercomLiveStartResponse: Codable {
    let ok: Bool?
    let sid: String?
    let rate: Int?
    let error: String?
}

struct IntercomLiveChunkResponse: Codable {
    let ok: Bool?
    let connected: Bool?
    let connectMs: Int?
    let haError: String?
}

// MARK: - Weather
struct WeatherResponse: Codable {
    let ok: Bool?
    let location: String?
    let current: WeatherCurrent?
    let days: [WeatherDay]?
}

struct WeatherCurrent: Codable {
    let temp: Double?
    let feelsLike: Double?
    let humidity: Double?
    let windKmh: Double?
    let cloudCover: Double?
    let isDay: Bool?
    let icon: String?
    let text: String?
    let tone: String?
}

struct WeatherDay: Codable, Identifiable {
    var id: String { date }
    let date: String
    let icon: String?
    let text: String?
    let tone: String?
    let tempMax: Double?
    let tempMin: Double?
    let rainProb: Double?
    let rainMm: Double?
    let solarKwhM2: Double?
}

// MARK: - Intercom & AI Voice
struct IntercomStatusResponse: Codable {
    let ok: Bool?
    let online: Bool?
    let state: String?
    let volumePercent: Int?
    let friendlyName: String?
}

struct VoiceConfigResponse: Codable {
    let ok: Bool?
    let config: VoiceConfig?
}

struct VoiceConfig: Codable {
    var dayText: String?
    var dayVoice: String?
    var dayStyle: String?
    var daySource: String?
    var nightText: String?
    var nightVoice: String?
    var nightStyle: String?
    var nightSource: String?
}

// MARK: - Apps & Services
struct AppsResponse: Codable {
    let apps: [HubAppItem]?
}

struct HubAppItem: Codable, Identifiable {
    let id: String
    let name: String
    let desc: String?
    let url: String
    let category: String?
    let icon: String?
    let color: String?
    let port: Int?
    let online: Bool?
    let hidden: Bool?
}

// MARK: - PS4 & LG TV
struct PS4StatusResponse: Codable {
    let ok: Bool?
    let ip: String?
    let powerState: String?
    let hostName: String?
    let runningAppName: String?
    let lgTv: LGTVStatus?
}

struct LGTVStatus: Codable {
    let online: Bool?
    let ip: String?
    let name: String?
}

// MARK: - SideStore OTA
struct IOSAppReleaseInfo: Codable {
    let ok: Bool?
    let available: Bool?
    let version: String?
    let build: Int?
    let notes: String?
    let publishedAt: String?
    let ipaUrl: String?
    let sourceUrl: String?
}

struct BasicActionResponse: Codable {
    let ok: Bool?
    let error: String?
    let message: String?
}

struct KhoNightAlarmResponse: Codable {
    let ok: Bool?
    let enabled: Bool?
    let flashing: Bool?
}

// MARK: - Gemini Account Quota
struct AntigravityQuotaResponse: Codable {
    let ok: Bool?
    let account: String?
    let updatedAt: String?
    let updatedAtMs: Double?
    let stale: Bool?
    let error: String?
    let groups: [AntigravityQuotaGroup]?
}

struct AntigravityQuotaGroup: Codable, Identifiable {
    let id: String
    let shortName: String?
    let fullName: String?
    let modelsSummary: String?
    let fiveHour: AntigravityQuotaBucket?
    let weekly: AntigravityQuotaBucket?
}

struct AntigravityQuotaBucket: Codable {
    let id: String?
    let window: String?
    let remainingFraction: Double?
    let remainingPercent: Double?
    let usedPercent: Double?
    let resetTime: String?
    let hasActiveReset: Bool?
}

// MARK: - AdGuard Home Devices & DHCP Static Leases
struct AdGuardDeviceItem: Codable, Identifiable, Hashable {
    let id: String
    let ip: String
    let mac: String
    let hostname: String
    let isStatic: Bool
    let isOnline: Bool
    let source: String
}

struct AdGuardDevicesResponse: Codable {
    let ok: Bool?
    let error: String?
    let protectionEnabled: Bool?
    let dhcpEnabled: Bool?
    let dnsQueries: Int?
    let blockedQueries: Int?
    let blockedPercent: Double?
    let totalDevices: Int?
    let staticCount: Int?
    let onlineCount: Int?
    let devices: [AdGuardDeviceItem]?
}
