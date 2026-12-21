import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var store: HubStore
    @State private var showWeatherSheet = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 11),
        GridItem(.flexible(), spacing: 11)
    ]

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    CyberGlitchHeader(
                        nodeTag: "// HUNG.NEXUS · COMMAND DECK",
                        statusText: store.metrics != nil ? "● UP \(HubFormat.uptime(store.metrics?.uptime))" : "● OWNER: HÙNG",
                        statusColor: CyberTheme.green,
                        title: "HUNG NEXUS",
                        subtitle: "TRUNG TÂM CHỈ HUY · CHỦ SỞ HỮU: HÙNG",
                        subtitleColor: CyberTheme.yellow
                    )

                    // 1. Cyber Weather Telemetry Banner (Switches to Tomorrow forecast after 18:00 VN)
                    if let weather = store.weather {
                        OverviewWeatherBanner(weather: weather) {
                            showWeatherSheet = true
                        }
                    }

                    // 1b. Lunar New Year Countdown (UTC+7 Vietnam Astronomical New Moon)
                    TetCountdownCard()

                    // 1c. Antigravity Account Quota (Gemini & Claude)
                    AntigravityQuotaSection(
                        quota: store.antigravityQuota,
                        isRefreshing: store.isRefreshingAgyQuota
                    ) {
                        store.hapticImpact(.light)
                        Task { await store.fetchAntigravityQuota(force: true) }
                    }

                        // 2. Quick Lights Matrix (4 đèn thông minh)
                        VStack(alignment: .leading, spacing: 10) {
                            CyberSectionHeader(
                                title: "// MA TRẬN 4 ĐÈN NHANH",
                                trailing: activeLightsLabel,
                                accent: CyberTheme.yellow
                            )

                            if store.lights.isEmpty {
                                PlaceholderCard(text: "// ĐANG QUÉT TRẠNG THÁI ĐÈN HOME ASSISTANT...")
                            } else {
                                LazyVGrid(columns: twoColumns, spacing: 10) {
                                    ForEach(store.lights) { light in
                                        LightTileButton(
                                            entity: light,
                                            isBusy: store.togglingLightIds.contains(light.entityId)
                                        ) {
                                            Task { await store.toggleLight(light) }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Server Telemetry Matrix
                        VStack(alignment: .leading, spacing: 10) {
                            CyberSectionHeader(
                                title: "// SỨC KHỎE MÁY CHỦ",
                                trailing: store.metrics != nil ? "UPTIME \(HubFormat.uptime(store.metrics?.uptime))" : nil,
                                accent: CyberTheme.cyan
                            )

                            if let m = store.metrics {
                                let hist = m.history ?? []
                                let temp = m.thermals?.cpuTemp ?? 0
                                let cpu = m.cpu?.percent ?? 0
                                let igpu = m.igpu
                                let igpuPct = igpu?.percent ?? 0
                                let igpuTemp = igpu?.temp ?? temp
                                let ram = m.memory?.percent ?? 0
                                let disk = m.disks?.first
                                let diskPct = disk?.percent ?? 0

                                LazyVGrid(columns: twoColumns, spacing: 10) {
                                    MetricSparkCard(
                                        title: "NHIỆT ĐỘ CPU",
                                        icon: "thermometer.medium",
                                        value: String(format: "%.1f°C", temp),
                                        sub: (m.thermals?.cpuSensorType ?? "CPU").uppercased(),
                                        tint: temp >= 80 ? CyberTheme.red : (temp >= 68 ? CyberTheme.yellow : CyberTheme.green),
                                        values: hist.compactMap { $0.temp },
                                        domain: 30...95
                                    )

                                    MetricSparkCard(
                                        title: "CPU LOAD",
                                        icon: "cpu",
                                        value: String(format: "%.1f%%", cpu),
                                        sub: String(format: "LOAD %.2f / %.2f", m.cpu?.load?.m1 ?? 0, m.cpu?.load?.m5 ?? 0),
                                        tint: cpu >= 85 ? CyberTheme.red : (cpu >= 65 ? CyberTheme.orange : CyberTheme.cyan),
                                        values: hist.compactMap { $0.cpu },
                                        domain: 0...100
                                    )

                                    MetricSparkCard(
                                        title: "INTEL iGPU",
                                        icon: "display",
                                        value: String(format: "%.1f%%", igpuPct),
                                        badge: String(format: "%.0f°C", igpuTemp),
                                        sub: igpuSubtext(igpu),
                                        tint: igpuPct >= 90 ? CyberTheme.red : (igpuPct >= 70 ? CyberTheme.orange : CyberTheme.magenta),
                                        values: hist.compactMap { $0.igpu },
                                        domain: 0...100
                                    )

                                    MetricSparkCard(
                                        title: "BỘ NHỚ RAM",
                                        icon: "memorychip",
                                        value: String(format: "%.1f%%", ram),
                                        sub: "\(HubFormat.bytes(m.memory?.used)) / \(HubFormat.bytes(m.memory?.total))",
                                        tint: ram >= 85 ? CyberTheme.red : (ram >= 70 ? CyberTheme.yellow : CyberTheme.orange),
                                        values: hist.compactMap { $0.ram },
                                        domain: 0...100
                                    )

                                    MetricBarCard(
                                        title: "Ổ CỨNG SSD",
                                        icon: "internaldrive",
                                        value: String(format: "%.1f%%", diskPct),
                                        sub: "TRỐNG \(HubFormat.bytes(disk?.avail))",
                                        progress: diskPct / 100.0,
                                        tint: diskPct >= 88 ? CyberTheme.red : (diskPct >= 75 ? CyberTheme.yellow : CyberTheme.green)
                                    )

                                    NetworkCard(
                                        rx: HubFormat.speed(m.network?.rxBytesPerSec),
                                        tx: HubFormat.speed(m.network?.txBytesPerSec)
                                    )
                                }
                            } else {
                                PlaceholderCard(text: "// ĐANG ĐỌC TELEMETRY MÁY CHỦ...")
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }

                CyberScanlines(opacity: 0.10)
            }
            .refreshable {
                await store.fetchMetrics()
                await store.fetchLights()
                await store.fetchWeather(force: true)
                await store.fetchAntigravityQuota(force: true)
            }
            .sheet(isPresented: $showWeatherSheet) {
                WeatherForecastSheet(weather: store.weather)
            }
        }

    private var activeLightsLabel: String? {
        let onCount = store.lights.filter(\.isOn).count
        if store.lights.isEmpty { return nil }
        return onCount > 0 ? "● \(onCount) ĐANG BẬT" : "○ ĐANG TẮT HẾT"
    }

    private func igpuSubtext(_ igpu: IGPUMetrics?) -> String {
        guard let igpu else { return "INTEL iGPU" }
        var parts: [String] = []
        if let f = igpu.actFreqMhz, f > 0 { parts.append("\(Int(f)) MHz") }
        if let w = igpu.powerW { parts.append(String(format: "%.1fW", w)) }
        return parts.isEmpty ? (igpu.model ?? "UHD 605") : parts.joined(separator: " • ")
    }
}

// MARK: - Cyberpunk Subcomponents
struct LightTileButton: View {
    let entity: HASEntity
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        let onColor = CyberTheme.yellow
        let offColor = CyberTheme.muted

        Button(action: action) {
            HStack(spacing: 11) {
                ZStack {
                    CyberChamferShape(cut: 9)
                        .fill(entity.isOn ? onColor.opacity(0.22) : CyberTheme.bg.opacity(0.85))
                        .frame(width: 40, height: 40)
                        .overlay(
                            CyberChamferShape(cut: 9)
                                .stroke(entity.isOn ? onColor : offColor.opacity(0.35), lineWidth: 1.2)
                        )
                        .shadow(color: entity.isOn ? onColor.opacity(0.45) : .clear, radius: 6)

                    if isBusy {
                        ProgressView().controlSize(.small).tint(entity.isOn ? onColor : CyberTheme.cyan)
                    } else {
                        Image(systemName: iconName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(entity.isOn ? onColor : offColor.opacity(0.75))
                            .scaleEffect(entity.isOn ? 1.08 : 1.0)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(entity.name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(entity.isOn ? CyberTheme.textPrimary : CyberTheme.softText.opacity(0.82))
                        .lineLimit(1)
                    Text(entity.isOn ? "● ONLINE · BẬT" : "○ STANDBY · TẮT")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(entity.isOn ? CyberTheme.green : offColor.opacity(0.72))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 12)
            .background(
                ZStack {
                    CyberChamferShape(cut: 12)
                        .fill(entity.isOn ? CyberTheme.cardAlt.opacity(0.95) : CyberTheme.cardBg.opacity(0.94))
                    if entity.isOn && AppThemeManager.current != .nothing && !AppThemeManager.current.isLightBackdrop {
                        CyberChamferShape(cut: 12)
                            .fill(
                                RadialGradient(
                                    colors: [onColor.opacity(0.16), .clear],
                                    center: .leading,
                                    startRadius: 2,
                                    endRadius: 120
                                )
                            )
                    }
                }
            )
            .overlay(
                CyberChamferShape(cut: 12)
                    .stroke(entity.isOn ? onColor.opacity(0.85) : CyberTheme.cardBorder, lineWidth: entity.isOn ? 1.4 : 1.0)
            )
            .shadow(color: (entity.isOn && !AppThemeManager.current.isLightBackdrop) ? onColor.opacity(0.24) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: entity.isOn)
    }

    private var iconName: String {
        let lower = entity.name.lowercased()
        if lower.contains("pha") { return "sun.max.fill" }
        if lower.contains("sân") { return "lamp.floor.fill" }
        return entity.isOn ? "lightbulb.fill" : "lightbulb"
    }
}

struct MetricSparkCard: View {
    let title: String
    let icon: String
    let value: String
    var badge: String? = nil
    let sub: String
    let tint: Color
    let values: [Double]
    let domain: ClosedRange<Double>

    var body: some View {
        CyberPanelCard(accent: tint, cut: 13, paddingH: 12, paddingV: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint)
                    Text("// \(title)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                    Spacer()
                    if let badge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CyberChamferShape(cut: 4).fill(tint.opacity(0.18)))
                            .overlay(CyberChamferShape(cut: 4).stroke(tint.opacity(0.55), lineWidth: 0.8))
                            .foregroundStyle(tint)
                    }
                }

                Text(value)
                    .font(.system(size: 23, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberTheme.textPrimary)
                    .shadow(color: AppThemeManager.current.isLightBackdrop ? .clear : tint.opacity(0.42), radius: 6)

                if values.count >= 2 {
                    FastSparkline(values: Array(values.suffix(24)), domain: domain, tint: tint)
                        .frame(height: 24)
                }

                Text(sub)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced).monospacedDigit())
                    .foregroundStyle(CyberTheme.muted)
                    .lineLimit(1)
            }
        }
    }
}

struct FastSparkline: View {
    let values: [Double]
    let domain: ClosedRange<Double>
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let span = max(1, domain.upperBound - domain.lowerBound)
            let count = values.count
            let stepX = count > 1 ? w / CGFloat(count - 1) : 0

            let linePath = Path { path in
                for (idx, raw) in values.enumerated() {
                    let clamped = min(domain.upperBound, max(domain.lowerBound, raw))
                    let x = CGFloat(idx) * stepX
                    let y = h - CGFloat((clamped - domain.lowerBound) / span) * (h - 2) - 1
                    if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }

            let fillPath = Path { path in
                path.addPath(linePath)
                path.addLine(to: CGPoint(x: w, y: h))
                path.addLine(to: CGPoint(x: 0, y: h))
                path.closeSubpath()
            }

            ZStack {
                fillPath.fill(
                    LinearGradient(
                        colors: [tint.opacity(0.32), tint.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                linePath
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                    .shadow(color: tint.opacity(0.6), radius: 3)
            }
        }
    }
}

struct MetricBarCard: View {
    let title: String
    let icon: String
    let value: String
    let sub: String
    let progress: Double
    let tint: Color

    var body: some View {
        CyberPanelCard(accent: tint, cut: 13, paddingH: 12, paddingV: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint)
                    Text("// \(title)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(tint)
                    Spacer()
                }
                Text(value)
                    .font(.system(size: 23, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberTheme.textPrimary)
                    .shadow(color: AppThemeManager.current.isLightBackdrop ? .clear : tint.opacity(0.4), radius: 6)

                GeometryReader { geo in
                    let ratio = CGFloat(min(1, max(0, progress)))
                    ZStack(alignment: .leading) {
                        CyberChamferShape(cut: 4)
                            .fill(CyberTheme.bg.opacity(0.95))
                            .overlay(CyberChamferShape(cut: 4).stroke(tint.opacity(0.35), lineWidth: 0.9))
                        CyberChamferShape(cut: 4)
                            .fill(tint)
                            .frame(width: max(6, geo.size.width * ratio))
                            .shadow(color: tint.opacity(0.7), radius: 4)
                    }
                }
                .frame(height: 10)
                .padding(.vertical, 4)

                Text(sub)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced).monospacedDigit())
                    .foregroundStyle(CyberTheme.muted)
                    .lineLimit(1)
            }
        }
    }
}

struct NetworkCard: View {
    let rx: String
    let tx: String

    var body: some View {
        CyberPanelCard(accent: CyberTheme.cyan, cut: 13, paddingH: 12, paddingV: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "network")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(CyberTheme.cyan)
                    Text("// MẠNG LAN")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyan)
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CyberTheme.cyan)
                        Text(rx)
                            .font(.system(size: 13.5, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.textPrimary)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CyberTheme.magenta)
                        Text(tx)
                            .font(.system(size: 13.5, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.magenta)
                    }
                }
                .padding(.top, 2)
                Spacer(minLength: 0)
            }
        }
    }
}

struct WeatherForecastSheet: View {
    let weather: WeatherResponse?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// METEO.NODE · TUY HÒA")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text("DỰ BÁO 7 NGÀY")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("ĐÓNG ✕")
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
                    VStack(spacing: 10) {
                        if let days = weather?.days {
                            ForEach(days) { day in
                                let hasRain = (day.rainProb ?? 0) >= 40
                                let accent = hasRain ? CyberTheme.cyan : CyberTheme.yellow
                                CyberPanelCard(accent: accent, cut: 11, paddingH: 13, paddingV: 11) {
                                    HStack(spacing: 12) {
                                        Text(day.icon ?? "🌤️")
                                            .font(.title2)
                                            .frame(width: 34)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(day.date)
                                                .font(.system(size: 13, weight: .bold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.textPrimary)
                                            Text(day.text ?? "")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(CyberTheme.muted)
                                        }
                                        Spacer()
                                        if let prob = day.rainProb, prob > 0 {
                                            Label("\(Int(prob))%", systemImage: "drop.fill")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.cyan)
                                        }
                                        Text("\(Int(day.tempMin ?? 0))° / \(Int(day.tempMax ?? 0))°")
                                            .font(.system(size: 13, weight: .black, design: .monospaced).monospacedDigit())
                                            .foregroundStyle(accent)
                                            .frame(width: 72, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
            }

            CyberScanlines(opacity: 0.10)
        }
    }
}

// MARK: - Weather Banner (Switches to Tomorrow Forecast after 18:00 Asia/Ho_Chi_Minh)
struct OverviewWeatherBanner: View {
    let weather: WeatherResponse
    let onTap: () -> Void

    private static let vnTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private var isAfter18: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.vnTimeZone
        return cal.component(.hour, from: Date()) >= 18
    }

    private var tomorrowDay: WeatherDay? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.vnTimeZone
        let todayStart = cal.startOfDay(for: Date())
        guard let tmDate = cal.date(byAdding: .day, value: 1, to: todayStart) else { return nil }
        let tmStr = Self.ymdFormatter.string(from: tmDate)
        if let match = weather.days?.first(where: { $0.date == tmStr }) {
            return match
        }
        if let days = weather.days, days.count > 1 {
            return days[1]
        }
        return nil
    }

    var body: some View {
        let showTomorrow = isAfter18 && tomorrowDay != nil
        let cur = weather.current

        Button(action: onTap) {
            if showTomorrow, let tm = tomorrowDay {
                let rainProb = Int(round(tm.rainProb ?? 0))
                let isRain = (tm.tone ?? "") == "rain" || rainProb >= 50
                let accent: Color = isRain ? CyberTheme.cyan : CyberTheme.yellow

                CyberPanelCard(accent: accent, cut: 15, glow: true, paddingH: 15, paddingV: 13) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Text("// DỰ BÁO NGÀY MAI · TUY HÒA")
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let curTemp = cur?.temp {
                                Text(String(format: "ĐÊM NAY %.1f°C", curTemp))
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced).monospacedDigit())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(CyberChamferShape(cut: 4).fill(CyberTheme.magenta.opacity(0.16)))
                                    .overlay(CyberChamferShape(cut: 4).stroke(CyberTheme.magenta.opacity(0.5), lineWidth: 0.8))
                                    .foregroundStyle(CyberTheme.magenta)
                            }
                        }

                        HStack(spacing: 14) {
                            ZStack {
                                CyberChamferShape(cut: 11)
                                    .fill(accent.opacity(0.14))
                                    .frame(width: 56, height: 56)
                                    .overlay(
                                        CyberChamferShape(cut: 11)
                                            .stroke(accent.opacity(0.65), lineWidth: 1.2)
                                    )
                                Text(tm.icon ?? cur?.icon ?? "🌤️")
                                    .font(.system(size: 31))
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(Int(round(tm.tempMin ?? 0)))°–\(Int(round(tm.tempMax ?? 0)))°C")
                                        .font(.system(size: 25, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(accent)
                                        .shadow(color: accent.opacity(0.45), radius: 8)
                                        .lineLimit(1)
                                    Text(tm.text ?? "Ngày mai")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textPrimary)
                                        .lineLimit(1)
                                }

                                HStack(spacing: 10) {
                                    Label("Mưa \(rainProb)%", systemImage: "drop.fill")
                                        .foregroundStyle(rainProb >= 40 ? CyberTheme.cyan : CyberTheme.softText.opacity(0.88))
                                    if let kwh = tm.solarKwhM2, kwh > 0 {
                                        Label(String(format: "%.1f kWh/m²", kwh), systemImage: "sun.max.fill")
                                            .foregroundStyle(CyberTheme.yellow)
                                    }
                                    Spacer(minLength: 0)
                                    Text("7 NGÀY ›")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(CyberChamferShape(cut: 5).fill(accent.opacity(0.18)))
                                        .overlay(CyberChamferShape(cut: 5).stroke(accent.opacity(0.65), lineWidth: 0.9))
                                        .foregroundStyle(accent)
                                }
                                .font(.system(size: 10.8, weight: .medium, design: .monospaced).monospacedDigit())
                            }
                        }
                    }
                }
            } else if let cur {
                let isDay = cur.isDay ?? true
                let isRain = (cur.tone ?? "") == "rain"
                let weatherAccent: Color = !isDay ? CyberTheme.magenta : (isRain ? CyberTheme.cyan : CyberTheme.yellow)

                CyberPanelCard(accent: weatherAccent, cut: 15, glow: true, paddingH: 15, paddingV: 14) {
                    HStack(spacing: 14) {
                        ZStack {
                            CyberChamferShape(cut: 11)
                                .fill(weatherAccent.opacity(0.14))
                                .frame(width: 58, height: 58)
                                .overlay(
                                    CyberChamferShape(cut: 11)
                                        .stroke(weatherAccent.opacity(0.65), lineWidth: 1.2)
                                )
                            Text(cur.icon ?? "🌤️")
                                .font(.system(size: 32))
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: "%.1f°C", cur.temp ?? 0))
                                    .font(.system(size: 29, weight: .black, design: .rounded).monospacedDigit())
                                    .foregroundStyle(weatherAccent)
                                    .shadow(color: weatherAccent.opacity(0.45), radius: 8)
                                Text(cur.text ?? "Tuy Hòa")
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 10) {
                                Label("\(Int(cur.humidity ?? 0))%", systemImage: "humidity.fill")
                                Label("\(Int(cur.windKmh ?? 0)) km/h", systemImage: "wind")
                                Spacer(minLength: 0)
                                Text("7 NGÀY ›")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(CyberChamferShape(cut: 5).fill(weatherAccent.opacity(0.18)))
                                    .overlay(CyberChamferShape(cut: 5).stroke(weatherAccent.opacity(0.65), lineWidth: 0.9))
                                    .foregroundStyle(weatherAccent)
                            }
                            .font(.system(size: 11, weight: .medium, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.softText.opacity(0.88))
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tết Nguyên Đán Countdown Card (Vietnam UTC+7)
struct TetCountdownCard: View {
    private struct TetInfo {
        let daysLeft: Int
        let lunarYear: Int
        let canChi: String
        let formattedDate: String
        let solarNewYearDaysLeft: Int
    }

    // Verified Vietnam UTC+7 astronomical New Moon dates (Mùng 1 Tết Nguyên Đán)
    private static let vnTetTable: [(ymd: String, lunarYear: Int, canChi: String)] = [
        ("2027-02-06", 2027, "Đinh Mùi"),
        ("2028-01-26", 2028, "Mậu Thân"),
        ("2029-02-13", 2029, "Kỷ Dậu"),
        ("2030-02-02", 2030, "Canh Tuất"),
        ("2031-01-23", 2031, "Tân Hợi"),
        ("2032-02-11", 2032, "Nhâm Tý"),
        ("2033-01-31", 2033, "Quý Sửu"),
        ("2034-02-19", 2034, "Giáp Dần"),
        ("2035-02-08", 2035, "Ất Mão"),
        ("2036-01-28", 2036, "Bính Thìn")
    ]

    private static let vnTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

    private static let ymdFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let dmyFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    private func computeInfo() -> TetInfo {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.vnTimeZone
        let todayStart = cal.startOfDay(for: Date())
        let currentYear = cal.component(.year, from: todayStart)

        let solarTarget: Date = {
            if let jan1This = cal.date(from: DateComponents(year: currentYear, month: 1, day: 1)),
               jan1This >= todayStart {
                return jan1This
            }
            return cal.date(from: DateComponents(year: currentYear + 1, month: 1, day: 1)) ?? todayStart
        }()
        let solarDays = max(0, cal.dateComponents([.day], from: todayStart, to: solarTarget).day ?? 0)

        for entry in Self.vnTetTable {
            if let tetDate = Self.ymdFmt.date(from: entry.ymd) {
                let tetStart = cal.startOfDay(for: tetDate)
                if tetStart >= todayStart {
                    let days = max(0, cal.dateComponents([.day], from: todayStart, to: tetStart).day ?? 0)
                    return TetInfo(
                        daysLeft: days,
                        lunarYear: entry.lunarYear,
                        canChi: entry.canChi,
                        formattedDate: Self.dmyFmt.string(from: tetStart),
                        solarNewYearDaysLeft: solarDays
                    )
                }
            }
        }

        // Fallback past 2036 using Chinese calendar + Can Chi formula
        var lunarCal = Calendar(identifier: .chinese)
        lunarCal.timeZone = Self.vnTimeZone
        let curComps = lunarCal.dateComponents([.year, .month, .day], from: todayStart)
        let targetCycleYear = (curComps.month == 1 && curComps.day == 1)
            ? (curComps.year ?? 44)
            : ((curComps.year ?? 44) + 1)
        let fbDate = lunarCal.date(from: DateComponents(year: targetCycleYear, month: 1, day: 1)) ?? todayStart
        let fbStart = cal.startOfDay(for: fbDate)
        let fbYear = cal.component(.year, from: fbStart)
        let days = max(0, cal.dateComponents([.day], from: todayStart, to: fbStart).day ?? 0)
        return TetInfo(
            daysLeft: days,
            lunarYear: fbYear,
            canChi: canChiForYear(fbYear),
            formattedDate: Self.dmyFmt.string(from: fbStart),
            solarNewYearDaysLeft: solarDays
        )
    }

    private func canChiForYear(_ year: Int) -> String {
        let can = ["Canh", "Tân", "Nhâm", "Quý", "Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ"]
        let chi = ["Thân", "Dậu", "Tuất", "Hợi", "Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi"]
        let c = can[((year % 10) + 10) % 10]
        let h = chi[((year % 12) + 12) % 12]
        return "\(c) \(h)"
    }

    var body: some View {
        let info = computeInfo()
        let accent = info.daysLeft <= 7 ? CyberTheme.yellow : CyberTheme.red

        CyberPanelCard(accent: accent, cut: 14, glow: info.daysLeft <= 15, paddingH: 14, paddingV: 11) {
            HStack(spacing: 12) {
                ZStack {
                    CyberChamferShape(cut: 10)
                        .fill(
                            LinearGradient(
                                colors: [CyberTheme.red.opacity(0.28), CyberTheme.yellow.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                        .overlay(
                            CyberChamferShape(cut: 10)
                                .stroke(CyberTheme.yellow.opacity(0.68), lineWidth: 1.1)
                        )
                    Text(info.daysLeft == 0 ? "🎆" : "🧧")
                        .font(.system(size: 25))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("// ĐẾM NGƯỢC TẾT NGUYÊN ĐÁN")
                        .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.yellow)
                        .lineLimit(1)

                    if info.daysLeft == 0 {
                        Text("CHÚC MỪNG NĂM MỚI · \(info.canChi.uppercased()) \(info.lunarYear)")
                            .font(.system(size: 13.5, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                    } else {
                        Text("XUÂN \(info.canChi.uppercased()) \(info.lunarYear)")
                            .font(.system(size: 14.5, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                    }

                    HStack(spacing: 6) {
                        Text("Mùng 1: \(info.formattedDate)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.softText.opacity(0.85))
                        if info.solarNewYearDaysLeft > 0 && info.solarNewYearDaysLeft != info.daysLeft {
                            Text("· Dương: \(info.solarNewYearDaysLeft)d")
                                .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(CyberTheme.cyan)
                        }
                    }
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 0) {
                    if info.daysLeft == 0 {
                        Text("TẾT")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.yellow)
                            .shadow(color: CyberTheme.yellow.opacity(0.6), radius: 8)
                    } else {
                        Text("\(info.daysLeft)")
                            .font(.system(size: 28, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(CyberTheme.yellow)
                            .shadow(color: CyberTheme.yellow.opacity(0.55), radius: 8)
                        Text("NGÀY")
                            .font(.system(size: 9.2, weight: .black, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(CyberTheme.magenta)
                    }
                }
            }
        }
    }
}

// MARK: - Antigravity Account Quota Section (Gemini & Claude)
struct AntigravityQuotaSection: View {
    let quota: AntigravityQuotaResponse?
    let isRefreshing: Bool
    let onRefresh: () -> Void

    private static let vnTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "HH:mm"
        return f
    }()

    private let twoColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var updatedLabel: String? {
        guard let ms = quota?.updatedAtMs, ms > 0 else { return nil }
        let d = Date(timeIntervalSince1970: ms / 1000.0)
        let prefix = (quota?.stale == true) ? "OLD " : ""
        return "\(prefix)\(Self.clockFmt.string(from: d))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(CyberTheme.magenta)
                    .frame(width: 3, height: 13)
                    .shadow(color: CyberTheme.magenta, radius: 4)

                Text("// QUOTA ANTIGRAVITY")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(CyberTheme.magenta)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let updatedLabel {
                    Text(updatedLabel)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(CyberTheme.muted)
                }

                Button(action: onRefresh) {
                    ZStack {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(CyberTheme.magenta)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CyberTheme.magenta)
                        }
                    }
                    .frame(width: 28, height: 24)
                    .background(CyberChamferShape(cut: 6).fill(CyberTheme.cardBg.opacity(0.9)))
                    .overlay(CyberChamferShape(cut: 6).stroke(CyberTheme.magenta.opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .accessibilityLabel("Làm mới Quota Antigravity")
            }

            if let groups = quota?.groups, !groups.isEmpty {
                LazyVGrid(columns: twoColumns, spacing: 10) {
                    ForEach(groups) { group in
                        AntigravityGroupTile(group: group)
                    }
                }
            } else {
                PlaceholderCard(text: "// ĐANG ĐỌC QUOTA ANTIGRAVITY (GEMINI & CLAUDE)...")
            }
        }
    }
}

private struct AntigravityGroupTile: View {
    let group: AntigravityQuotaGroup

    private static let vnTimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

    private static let hmFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let ddMMFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTimeZone
        f.dateFormat = "dd/MM"
        return f
    }()

    private var isGemini: Bool {
        group.id.lowercased().contains("gemini")
    }

    private var accent: Color {
        isGemini ? CyberTheme.cyan : CyberTheme.magenta
    }

    private var iconName: String {
        isGemini ? "sparkles" : "brain.head.profile"
    }

    private var healthColor: Color {
        let h5 = group.fiveHour?.remainingPercent ?? ((group.fiveHour?.remainingFraction ?? 1) * 100)
        let wk = group.weekly?.remainingPercent ?? ((group.weekly?.remainingFraction ?? 1) * 100)
        let minPct = min(h5, wk)
        if minPct <= 15 { return CyberTheme.red }
        if minPct <= 35 { return CyberTheme.yellow }
        return CyberTheme.green
    }

    var body: some View {
        CyberPanelCard(accent: accent, cut: 13, paddingH: 12, paddingV: 11) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(accent)
                    Text(group.shortName ?? group.id.uppercased())
                        .font(.system(size: 13.5, weight: .black, design: .rounded))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(healthColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: healthColor, radius: 4)
                }

                if let ms = group.modelsSummary, !ms.isEmpty {
                    Text(ms)
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(CyberTheme.muted)
                        .lineLimit(1)
                }

                bucketMeter(label: "5 GIỜ", bucket: group.fiveHour)
                bucketMeter(label: "TUẦN", bucket: group.weekly)
            }
        }
    }

    @ViewBuilder
    private func bucketMeter(label: String, bucket: AntigravityQuotaBucket?) -> some View {
        let pct = max(0.0, min(100.0, bucket?.remainingPercent ?? ((bucket?.remainingFraction ?? 0.0) * 100.0)))
        let frac = max(0.0, min(1.0, bucket?.remainingFraction ?? (pct / 100.0)))
        let meterColor: Color = pct <= 15 ? CyberTheme.red : (pct <= 35 ? CyberTheme.yellow : accent)

        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.softText.opacity(0.9))
                Spacer()
                Text("\(Int(round(pct)))%")
                    .font(.system(size: 13, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(meterColor)
                    .shadow(color: meterColor.opacity(0.45), radius: 5)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(CyberTheme.cardBorder)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [meterColor.opacity(0.75), meterColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(pct > 0 ? 4 : 0, geo.size.width * frac))
                        .shadow(color: meterColor.opacity(0.5), radius: 3)
                }
            }
            .frame(height: 5)

            Text(resetText(for: bucket, pct: pct))
                .font(.system(size: 8.8, weight: .medium, design: .monospaced).monospacedDigit())
                .foregroundStyle(CyberTheme.muted)
                .lineLimit(1)
        }
    }

    private func resetText(for bucket: AntigravityQuotaBucket?, pct: Double) -> String {
        guard bucket?.hasActiveReset == true,
              let resetDate = Self.parseISO(bucket?.resetTime) else {
            return pct >= 99.5 ? "● Đầy 100%" : "● Đang hoạt động"
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.vnTimeZone
        if cal.component(.year, from: resetDate) < 2020 {
            return pct >= 99.5 ? "● Đầy 100%" : "● Đang hoạt động"
        }
        let sec = Int(resetDate.timeIntervalSinceNow)
        if sec <= 0 { return "↻ Đang làm mới..." }
        if sec >= 86400 {
            let days = sec / 86400
            let hrs = (sec % 86400) / 3600
            return "↻ \(days)n \(hrs)g (\(Self.ddMMFmt.string(from: resetDate)))"
        } else if sec >= 3600 {
            let hrs = sec / 3600
            let mins = (sec % 3600) / 60
            return "↻ \(hrs)g \(mins)p (\(Self.hmFmt.string(from: resetDate)))"
        } else {
            let mins = max(1, sec / 60)
            return "↻ \(mins)p (\(Self.hmFmt.string(from: resetDate)))"
        }
    }

    private static func parseISO(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: raw) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: raw)
    }
}
