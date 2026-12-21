import SwiftUI

// MARK: - Dynamic Solar Palette (follows active AppTheme across all 8 styles)
private enum CyberPal {
    static var bg: Color          { CyberTheme.bg }
    static var cardBg: Color      { CyberTheme.cardBg }
    static var invBg: Color       { CyberTheme.cardAlt }
    static var roofBg: Color      { CyberTheme.cardAlt }
    static var panelFill: Color   { CyberTheme.panelFill }
    static var cardBorder: Color  { CyberTheme.cardBorder }
    static var magenta: Color     { CyberTheme.magenta }
    static var cyan: Color        { CyberTheme.cyan }
    static var yellow: Color      { CyberTheme.yellow }
    static var green: Color       { CyberTheme.green }
    static var orange: Color      { CyberTheme.orange }
    static var red: Color         { CyberTheme.red }
    static var muted: Color       { CyberTheme.muted }
    static var softText: Color    { CyberTheme.softText }
    static var textPrimary: Color { CyberTheme.textPrimary }
}

// MARK: - Adaptive Card Shape (45° Chamfer on Cyberpunk/Pip-Boy, Sleek Rounded on other themes)
struct CyberChamferShape: Shape {
    var cut: CGFloat = 14
    func path(in rect: CGRect) -> Path {
        let theme = AppThemeManager.current
        if !theme.usesChamfer {
            let r = min(cut * theme.cornerRadiusFactor, min(rect.width, rect.height) * 0.45)
            return Path(roundedRect: rect, cornerRadius: r, style: .continuous)
        }
        let c = min(cut, min(rect.width, rect.height) * 0.35)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
        p.closeSubpath()
        return p
    }
}

// MARK: - Main Solar View
struct SolarView: View {
    @EnvironmentObject private var store: HubStore

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        ZStack {
            if let d = store.deye, d.ok == true, let m = d.metrics {
                let pvW = max(0, m.pvPowerW ?? 0)
                let loadW = max(0, m.loadPowerW ?? 0)
                let soc = m.batterySoc ?? 0
                let batW = Int(round(m.batteryPowerW ?? 0))
                let absBatW = abs(batW)
                let isCharging = (m.batteryStatus == "Charging") || batW < -10
                let isDischarging = (m.batteryStatus == "Discharging") || batW > 10
                let gridOnline = (m.gridVolt ?? 0) > 100
                let gridW = max(0, m.gridPowerW ?? 0)
                let hw = d.hw
                let mo = d.monthly
                let ov = d.overnight?.tonight ?? d.overnight?.lastNight
                let isDay = store.weather?.current?.isDay ?? (pvW > 20)
                let nowClock = Self.timeFmt.string(from: Date())

                GeometryReader { geo in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            // 1. Top Terminal Status Row
                            let activeTheme = AppThemeManager.current
                            HStack {
                                Text("// HUNG.NEXUS · SOLAR SUN-6K")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .tracking(1.2)
                                    .foregroundStyle(activeTheme.isLightBackdrop ? CyberTheme.headerInk.opacity(0.65) : CyberPal.cyan)
                                Spacer()
                                let online = hw?.loggerOnline ?? true
                                let ms = hw?.loggerLatencyMs ?? 8
                                Text(online ? "● ONLINE · \(ms)ms" : "● OFFLINE")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .tracking(1.0)
                                    .foregroundStyle(online ? CyberPal.green : CyberPal.red)
                            }

                            // 2. Adaptive Hero Title (RGB Glitch on Cyberpunk, Clean/CRT/Luxury on others)
                            ZStack(alignment: .leading) {
                                if activeTheme.hasGlitchHeader {
                                    Text("DEYE HYBRID 6KW")
                                        .font(.system(size: 31, weight: .black, design: .rounded))
                                        .tracking(0.8)
                                        .foregroundStyle(CyberPal.magenta.opacity(0.85))
                                        .offset(x: 1.8, y: 0)
                                    Text("DEYE HYBRID 6KW")
                                        .font(.system(size: 31, weight: .black, design: .rounded))
                                        .tracking(0.8)
                                        .foregroundStyle(CyberPal.cyan.opacity(0.85))
                                        .offset(x: -1.8, y: 0)
                                }
                                Text("DEYE HYBRID 6KW")
                                    .font(.system(size: 31, weight: .black, design: activeTheme == .pipboy || activeTheme == .nothing ? .monospaced : .rounded))
                                    .tracking(activeTheme == .nothing ? 2.0 : 0.8)
                                    .foregroundStyle(CyberTheme.headerInk)
                                    .shadow(color: activeTheme.hasGlitchHeader ? CyberPal.magenta.opacity(0.55) : (activeTheme == .pipboy ? CyberPal.green.opacity(0.5) : .clear), radius: 10)
                            }

                            Text("8× AIKO 650W · 5.2 kWp · PIN \(Int(m.batteryCapAh ?? 314))Ah")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(activeTheme.isLightBackdrop ? CyberTheme.headerInk.opacity(0.8) : CyberPal.yellow)

                            Text("// CHỦ SỞ HỮU: HÙNG · MÔ HÌNH 2 MÁI · \(nowClock)")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .tracking(1.0)
                                .foregroundStyle(activeTheme.isLightBackdrop ? CyberTheme.headerInk.opacity(0.55) : CyberPal.muted)
                                .padding(.top, 2)

                            Spacer(minLength: 4)

                            // 3. Cyberpunk 2-Sloped Roof House Diagram (8 Panels + Devices in exact positions)
                            CyberDualRoofHouseDiagram(
                                pvW: pvW,
                                loadW: loadW,
                                soc: soc,
                                batW: batW,
                                absBatW: absBatW,
                                batTempC: m.batteryTempC ?? 0,
                                invTempC: m.tempC ?? 0,
                                isCharging: isCharging,
                                isDischarging: isDischarging,
                                gridOnline: gridOnline,
                                gridW: gridW,
                                gridTier: mo?.gridTier ?? 1,
                                gridVnd: mo?.gridVndWithVat ?? 0,
                                gridKwh: mo?.gridKwh ?? 0,
                                isDay: isDay,
                                clockStr: nowClock
                            )
                            .aspectRatio(968.0 / 636.0, contentMode: .fit)

                            Spacer(minLength: 6)

                            // 4. 2x2 Chamfered Stat Cards (exact layout from House.dc.html)
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 11),
                                    GridItem(.flexible(), spacing: 11)
                                ],
                                spacing: 11
                            ) {
                            // Card 1: CHỈ SỐ NẮNG
                            CyberStatCard(accent: CyberPal.yellow, title: "// CHỈ SỐ NẮNG") {
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(String(format: "%.1f", m.dailyKwh ?? 0))
                                        .font(.system(size: 26, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CyberPal.yellow)
                                        .shadow(color: activeTheme.isLightBackdrop ? .clear : CyberPal.yellow.opacity(0.45), radius: 8)
                                    Text("kWh")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(CyberPal.yellow.opacity(0.9))
                                }
                                Text("Sản xuất hôm nay")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(CyberPal.muted)
                                if let mo {
                                    HStack(spacing: 3) {
                                        Text("Tiết kiệm:")
                                            .foregroundStyle(CyberPal.softText)
                                        Text(HubFormat.vnd(mo.savedVndWithVat))
                                            .fontWeight(.bold)
                                            .foregroundStyle(CyberPal.green)
                                    }
                                    .font(.system(size: 10.5))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)

                                    Text("Thực dùng \(String(format: "%.1f", mo.netSavedKwh ?? 0)) kWh (PV \(String(format: "%.1f", mo.pvKwh ?? 0)) − Hao \(String(format: "%.0f", mo.selfLossKwh ?? 0)))")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(CyberPal.softText.opacity(0.88))
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            // Card 2: PIN LƯU TRỮ
                            let bh = d.batteryHealth
                            let bhAccent: Color = (bh?.status == "alert") ? CyberPal.red : ((bh?.status == "warn") ? CyberPal.yellow : CyberPal.green)
                            CyberStatCard(accent: bhAccent, title: "// PIN LƯU TRỮ") {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("\(Int(round(soc)))%")
                                        .font(.system(size: 26, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CyberPal.green)
                                        .shadow(color: activeTheme.isLightBackdrop ? .clear : CyberPal.green.opacity(0.45), radius: 8)
                                    if let v = bh?.currentVolt, let cellV = bh?.avgCellVolt {
                                        Text("\(String(format: "%.2fV", v)) (\(String(format: "%.2fV", cellV)))")
                                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(CyberPal.cyan)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                }
                                if let bh, let lbl = bh.label, !lbl.isEmpty {
                                    Text("● \(lbl)\(bh.sohPercent != nil ? " · SOH ~\(bh.sohPercent!)%" : "")")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(bhAccent)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                Text("Nhiệt độ pin \(String(format: "%.1f°C", m.batteryTempC ?? 0))")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(CyberPal.muted)
                                if let ov {
                                    HStack(spacing: 3) {
                                        Text("Xả tối (\(ov.startTime ?? "--:--")):")
                                            .foregroundStyle(CyberPal.softText)
                                        Text(String(format: "%.2f kWh", ov.dischargedKwh ?? 0))
                                            .fontWeight(.bold)
                                            .foregroundStyle(CyberPal.magenta)
                                    }
                                    .font(.system(size: 10.5))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)

                                    Text("Pin \(Int(ov.startSoc ?? 100))% → \(Int(ov.endSoc ?? soc))% (−\(Int(ov.socDrop ?? 0))%)")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(CyberPal.softText.opacity(0.88))
                                        .lineLimit(1)
                                } else {
                                    Text("Trạng thái: \(isCharging ? "Đang sạc" : (isDischarging ? "Đang xả" : "Chờ"))")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(CyberPal.softText)
                                }
                            }

                            // Card 3: TẢI NHÀ
                            CyberStatCard(accent: CyberPal.orange, title: "// TẢI NHÀ") {
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(String(format: "%.1f", m.dailyLoadKwh ?? 0))
                                        .font(.system(size: 26, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(CyberPal.orange)
                                        .shadow(color: activeTheme.isLightBackdrop ? .clear : CyberPal.orange.opacity(0.45), radius: 8)
                                    Text("kWh")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(CyberPal.orange.opacity(0.9))
                                }
                                Text("Hôm nay")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(CyberPal.muted)
                                if let mo {
                                    Text("Tháng này \(String(format: "%.1f", mo.loadKwh ?? 0)) kWh")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(CyberPal.softText)
                                        .lineLimit(1)
                                }
                                Text("Biến tần \(HubFormat.watts(loadW)) · \(Int(round(m.tempC ?? 0)))°C")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(CyberPal.softText.opacity(0.88))
                                    .lineLimit(1)
                            }

                            // Card 4: ĐIỆN EVN
                            CyberStatCard(accent: CyberPal.red, title: "// ĐIỆN EVN") {
                                Text(HubFormat.vnd(mo?.gridVndWithVat ?? 0))
                                    .font(.system(size: 22, weight: .black, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CyberPal.red)
                                    .shadow(color: activeTheme.isLightBackdrop ? .clear : CyberPal.red.opacity(0.45), radius: 8)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Text("Bậc \(mo?.gridTier ?? 1)")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(CyberPal.muted)
                                HStack(spacing: 3) {
                                    Text("Cầu dao:")
                                        .foregroundStyle(CyberPal.softText)
                                    Text(gridOnline ? "ĐANG BẬT" : "ĐANG TẮT")
                                        .fontWeight(.bold)
                                        .foregroundStyle(gridOnline ? CyberPal.cyan : CyberPal.red)
                                }
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                                if let mo {
                                    Text("Tháng \(String(format: "%.1f", mo.gridKwh ?? 0)) kWh (Deye \(String(format: "%.1f", mo.gridDeyeKwh ?? 0)) + Bám \(String(format: "%.1f", mo.gridTrickleKwh ?? 0)))")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(CyberPal.softText.opacity(0.88))
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                            Spacer(minLength: 6)

                            // 5. Footer Telemetry
                            HStack {
                                Text("LOGGER \(hw?.loggerSn ?? "—") · SN \(hw?.inverterSn ?? "—")")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberPal.muted)
                                Spacer()
                                Text("5.2 kWp")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberPal.muted)
                            }
                            .padding(.bottom, 10)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 18)
                        .frame(minHeight: geo.size.height, alignment: .top)
                    }
                    .refreshable {
                        await store.refreshAll()
                    }
                }
            } else {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(CyberPal.cyan)
                        .scaleEffect(1.2)
                    Text("// SYNCING DEYE 6KW TELEMETRY...")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberPal.yellow)
                }
            }

            // Subtle CRT Scanline Overlay
            CyberScanlineOverlay()
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Multi-Theme Full-Screen Backdrop (8 bespoke styles)
struct SolarCyberBackdrop: View {
    var body: some View {
        let theme = AppThemeManager.current
        ZStack {
            CyberPal.bg.ignoresSafeArea()

            switch theme {
            case .cyberpunk:
                RadialGradient(colors: [CyberPal.magenta.opacity(0.17), .clear], center: UnitPoint(x: 0.85, y: 0.14), startRadius: 10, endRadius: 340).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.cyan.opacity(0.16), .clear], center: UnitPoint(x: 0.0, y: 1.0), startRadius: 10, endRadius: 320).ignoresSafeArea()
                LinearGradient(colors: [CyberPal.bg.opacity(0.82), CyberPal.bg.opacity(0.28), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.14)).ignoresSafeArea()
                gridCanvas(step: 26, color: CyberPal.cyan.opacity(0.055))

            case .liquidGlass:
                LinearGradient(
                    colors: [Color(red: 0.04, green: 0.07, blue: 0.16), Color(red: 0.08, green: 0.13, blue: 0.24), Color(red: 0.05, green: 0.08, blue: 0.15)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.cyan.opacity(0.20), .clear], center: UnitPoint(x: 0.15, y: 0.12), startRadius: 20, endRadius: 340).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.magenta.opacity(0.18), .clear], center: UnitPoint(x: 0.88, y: 0.72), startRadius: 20, endRadius: 340).ignoresSafeArea()

            case .tesla:
                RadialGradient(colors: [CyberPal.cyan.opacity(0.12), .clear], center: UnitPoint(x: 0.88, y: 0.04), startRadius: 10, endRadius: 320).ignoresSafeArea()
                gridCanvas(step: 36, color: Color.white.opacity(0.032))

            case .nothing:
                RadialGradient(colors: [CyberPal.red.opacity(0.14), .clear], center: UnitPoint(x: 0.92, y: 0.05), startRadius: 6, endRadius: 200).ignoresSafeArea()
                Canvas { ctx, size in
                    let step: CGFloat = 18
                    var y: CGFloat = 9
                    while y < size.height {
                        var x: CGFloat = 9
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(Color.white.opacity(0.08)))
                            x += step
                        }
                        y += step
                    }
                }
                .ignoresSafeArea()

            case .daylight:
                RadialGradient(colors: [CyberPal.yellow.opacity(0.22), .clear], center: UnitPoint(x: 0.88, y: 0.02), startRadius: 10, endRadius: 340).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.cyan.opacity(0.10), .clear], center: UnitPoint(x: 0.08, y: 0.95), startRadius: 10, endRadius: 320).ignoresSafeArea()

            case .ps5:
                RadialGradient(colors: [CyberPal.cyan.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.0), startRadius: 10, endRadius: 360).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.magenta.opacity(0.18), .clear], center: UnitPoint(x: 0.95, y: 0.85), startRadius: 10, endRadius: 320).ignoresSafeArea()

            case .pipboy:
                RadialGradient(colors: [CyberPal.green.opacity(0.14), .clear], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 20, endRadius: 380).ignoresSafeArea()
                gridCanvas(step: 24, color: CyberPal.green.opacity(0.07))

            case .luxuryGold:
                RadialGradient(colors: [CyberPal.magenta.opacity(0.18), .clear], center: UnitPoint(x: 0.85, y: 0.04), startRadius: 10, endRadius: 340).ignoresSafeArea()
                RadialGradient(colors: [CyberPal.orange.opacity(0.10), .clear], center: UnitPoint(x: 0.1, y: 0.95), startRadius: 10, endRadius: 300).ignoresSafeArea()
            }
        }
    }

    @ViewBuilder
    private func gridCanvas(step: CGFloat, color: Color) -> some View {
        Canvas { ctx, size in
            var grid = Path()
            var x: CGFloat = 0
            while x <= size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(grid, with: .color(color), lineWidth: 0.8)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Subtle CRT Scanlines (active only on Cyberpunk & Pip-Boy)
private struct CyberScanlineOverlay: View {
    var body: some View {
        let strength = AppThemeManager.current.scanlineStrength
        if strength > 0 {
            Canvas { ctx, size in
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                        with: .color(.black.opacity(min(0.38, 0.16 * strength)))
                    )
                    y += 3
                }
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Chamfered Cyberpunk Stat Card
private struct CyberStatCard<Content: View>: View {
    let accent: Color
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let theme = AppThemeManager.current
        let isCyber = (theme == .cyberpunk)
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(accent)
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .background(
            ZStack {
                CyberChamferShape(cut: 13)
                    .fill(CyberPal.cardBg.opacity(theme.isLightBackdrop ? 0.98 : (theme == .liquidGlass ? 0.72 : 0.90)))
                if theme != .nothing && !theme.isLightBackdrop {
                    CyberChamferShape(cut: 13)
                        .fill(
                            RadialGradient(
                                colors: [accent.opacity(0.09), .clear],
                                center: .center,
                                startRadius: 2,
                                endRadius: 100
                            )
                        )
                }
            }
        )
        .overlay(
            CyberChamferShape(cut: 13)
                .stroke(isCyber ? accent.opacity(0.72) : CyberPal.cardBorder, lineWidth: isCyber ? 1.25 : 1.0)
        )
        .shadow(
            color: theme.isLightBackdrop ? Color.black.opacity(0.06) : .clear,
            radius: theme.isLightBackdrop ? 6 : 0,
            y: theme.isLightBackdrop ? 3 : 0
        )
    }
}

// MARK: - Cyberpunk 2-Sloped Roof House Diagram (8 Panels on Left & Right Roof Slopes)
private struct CyberDualRoofHouseDiagram: View {
    let pvW: Double
    let loadW: Double
    let soc: Double
    let batW: Int
    let absBatW: Int
    let batTempC: Double
    let invTempC: Double
    let isCharging: Bool
    let isDischarging: Bool
    let gridOnline: Bool
    let gridW: Double
    let gridTier: Int
    let gridVnd: Double
    let gridKwh: Double
    let isDay: Bool
    let clockStr: String

    // Reference coordinate system: 968 × 636
    private let refW: CGFloat = 968
    private let refH: CGFloat = 636

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / refW, geo.size.height / refH)
            let dx = (geo.size.width - refW * s) / 2
            let dy = (geo.size.height - refH * s) / 2

            ZStack(alignment: .topLeading) {
                // Vector Architectural Scene + Animated Plasma Flows + 2-Sloped Roof + 8 Solar Panels
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, _ in
                        ctx.translateBy(x: dx, y: dy)
                        ctx.scaleBy(x: s, y: s)
                        drawScene(ctx: &ctx, t: t)
                    }
                }

                // Crisp Native SwiftUI Text Overlays positioned in exact reference coordinates
                // 1. Sun / Moon Clock Label
                Text(clockStr)
                    .font(.system(size: max(8, 14 * s), weight: .semibold, design: .monospaced))
                    .foregroundStyle(CyberPal.muted)
                    .position(x: dx + 56 * s, y: dy + 114 * s)

                // 2. Top-Left PV HUD Card (130, 8, w: 340, h: 100)
                pvHudCard(s: s)
                    .frame(width: 340 * s, height: 100 * s)
                    .position(x: dx + (130 + 170) * s, y: dy + (8 + 50) * s)

                // 3. Top-Right EVN HUD Card (688, 6, w: 274, h: 118)
                evnHudCard(s: s)
                    .frame(width: 274 * s, height: 118 * s)
                    .position(x: dx + (688 + 137) * s, y: dy + (6 + 59) * s)

                // 4. Inside House Left: PIN 314Ah (78, 356, w: 146, h: 236)
                batteryNodeCard(s: s)
                    .frame(width: 146 * s, height: 236 * s)
                    .position(x: dx + (78 + 73) * s, y: dy + (356 + 118) * s)

                // 5. Inside House Center: INVERTER DEYE 6kW (256, 368, w: 184, h: 132)
                inverterNodeCard(s: s)
                    .frame(width: 184 * s, height: 132 * s)
                    .position(x: dx + (256 + 92) * s, y: dy + (368 + 66) * s)

                // 6. Inside House Right: TẢI NHÀ (474, 368, w: 162, h: 184)
                loadNodeCard(s: s)
                    .frame(width: 162 * s, height: 184 * s)
                    .position(x: dx + (474 + 81) * s, y: dy + (368 + 92) * s)

                // 7. Outer Wall EVN Meter Label (664, 514, w: 54, h: 72)
                Text("EVN")
                    .font(.system(size: max(7, 13 * s), weight: .bold, design: .monospaced))
                    .foregroundStyle(gridOnline ? CyberPal.cyan : CyberPal.muted)
                    .position(x: dx + 691 * s, y: dy + 550 * s)
            }
        }
    }

    // MARK: - Vector Canvas Drawing (968 × 636)
    private func drawScene(ctx: inout GraphicsContext, t: TimeInterval) {
        let pvActive = pvW > 10
        let theme = AppThemeManager.current
        let isLight = theme.isLightBackdrop

        // 1. Ground Line
        var ground = Path()
        ground.move(to: CGPoint(x: 0, y: 608))
        ground.addLine(to: CGPoint(x: 968, y: 608))
        if !isLight {
            ctx.stroke(ground, with: .color(CyberPal.magenta.opacity(0.32)), lineWidth: 7)
        }
        ctx.stroke(ground, with: .color(CyberPal.magenta), lineWidth: 2.2)

        // 2. House Main Body (Walls)
        let houseRect = CGRect(x: 58, y: 334, width: 606, height: 274)
        ctx.fill(Path(houseRect), with: .color(CyberPal.cardBg.opacity(isLight ? 0.96 : 0.90)))
        ctx.stroke(Path(houseRect), with: .color(isLight ? CyberPal.cardBorder : CyberPal.cyan.opacity(0.55)), lineWidth: 2.2)

        // Subtle Tech Grid inside House Wall
        var wallGrid = Path()
        for gx in stride(from: 108.0, through: 620.0, by: 56.0) {
            wallGrid.move(to: CGPoint(x: gx, y: 336))
            wallGrid.addLine(to: CGPoint(x: gx, y: 606))
        }
        ctx.stroke(wallGrid, with: .color(CyberPal.cyan.opacity(isLight ? 0.08 : 0.06)), lineWidth: 1)

        // 3. TWO-SLOPED ROOF (Mái nhà 2 mái 2 bên)
        let backRidge  = CGPoint(x: 360, y: 138)
        let frontRidge = CGPoint(x: 360, y: 224)
        let backLeft   = CGPoint(x: 112, y: 226)
        let frontLeft  = CGPoint(x: 26,  y: 334)
        let backRight  = CGPoint(x: 608, y: 226)
        let frontRight = CGPoint(x: 694, y: 334)

        // Left Roof Slope Plane
        var leftRoof = Path()
        leftRoof.move(to: backLeft)
        leftRoof.addLine(to: backRidge)
        leftRoof.addLine(to: frontRidge)
        leftRoof.addLine(to: frontLeft)
        leftRoof.closeSubpath()
        ctx.fill(leftRoof, with: .color(isLight ? Color(red: 0.87, green: 0.85, blue: 0.81) : CyberPal.roofBg))

        // Right Roof Slope Plane (slightly deeper shade for 3D depth)
        var rightRoof = Path()
        rightRoof.move(to: backRidge)
        rightRoof.addLine(to: backRight)
        rightRoof.addLine(to: frontRight)
        rightRoof.addLine(to: frontRidge)
        rightRoof.closeSubpath()
        ctx.fill(rightRoof, with: .color(isLight ? Color(red: 0.82, green: 0.80, blue: 0.75) : CyberPal.roofBg.opacity(0.82)))

        // Front Gable Pediment Triangle (under the 2 slopes)
        var gable = Path()
        gable.move(to: CGPoint(x: 58, y: 334))
        gable.addLine(to: frontRidge)
        gable.addLine(to: CGPoint(x: 664, y: 334))
        gable.closeSubpath()
        ctx.fill(gable, with: .color(CyberPal.cardBg))
        ctx.stroke(gable, with: .color(isLight ? CyberPal.cardBorder : CyberPal.cyan.opacity(0.45)), lineWidth: 1.6)

        // Attic Vent / Chevron inside Front Gable
        var gableChevron = Path()
        gableChevron.move(to: CGPoint(x: 295, y: 318))
        gableChevron.addLine(to: CGPoint(x: 360, y: 256))
        gableChevron.addLine(to: CGPoint(x: 425, y: 318))
        ctx.stroke(gableChevron, with: .color(CyberPal.magenta.opacity(0.45)), lineWidth: 2)

        // 4. EIGHT SOLAR PANELS (4 on Left Slope + 4 on Right Slope = 8× AIKO 650W)
        drawRoofPanels(
            ctx: &ctx,
            tl: backLeft, tr: backRidge, br: frontRidge, bl: frontLeft,
            cols: 2, rows: 2, pvActive: pvActive, t: t, phaseOffset: 0
        )
        drawRoofPanels(
            ctx: &ctx,
            tl: backRidge, tr: backRight, br: frontRight, bl: frontRidge,
            cols: 2, rows: 2, pvActive: pvActive, t: t, phaseOffset: 0.35
        )

        // Roof Outline + Highlighted Central Ridge Spine
        if !isLight {
            ctx.stroke(leftRoof, with: .color(CyberPal.magenta.opacity(0.30)), lineWidth: 7)
            ctx.stroke(rightRoof, with: .color(CyberPal.magenta.opacity(0.30)), lineWidth: 7)
        }
        ctx.stroke(leftRoof, with: .color(CyberPal.magenta), lineWidth: 2.5)
        ctx.stroke(rightRoof, with: .color(CyberPal.magenta), lineWidth: 2.5)

        // Highlighted Central Ridge Spine
        var ridge = Path()
        ridge.move(to: backRidge)
        ridge.addLine(to: frontRidge)
        if !isLight {
            ctx.stroke(ridge, with: .color(CyberPal.cyan.opacity(0.55)), lineWidth: 6)
        }
        ctx.stroke(ridge, with: .color(isLight ? CyberPal.cyan : Color.white.opacity(0.95)), lineWidth: 2.2)

        // 5. Animated Celestial Sun (Day) or Cyber Moon (Night) at Top-Left (56, 62)
        drawCelestial(ctx: &ctx, center: CGPoint(x: 56, y: 62), t: t)

        // 6. Pointer line from PV HUD Card down to Left/Center Roof Panels
        var pvPointer = Path()
        pvPointer.move(to: CGPoint(x: 278, y: 108))
        pvPointer.addLine(to: CGPoint(x: 278, y: 196))
        ctx.stroke(pvPointer, with: .color(CyberPal.yellow.opacity(0.65)), lineWidth: 2)
        ctx.fill(
            Path(ellipseIn: CGRect(x: 273.5, y: 191.5, width: 9, height: 9)),
            with: .color(CyberPal.yellow)
        )

        // 7. EVN Utility Pole on Right (x = 902, y = 148...608)
        var pole = Path()
        pole.move(to: CGPoint(x: 902, y: 148))
        pole.addLine(to: CGPoint(x: 902, y: 608))
        // Upper crossbar
        pole.move(to: CGPoint(x: 866, y: 278))
        pole.addLine(to: CGPoint(x: 938, y: 278))
        // Lower crossbar
        pole.move(to: CGPoint(x: 866, y: 344))
        pole.addLine(to: CGPoint(x: 938, y: 344))
        ctx.stroke(pole, with: .color(CyberPal.muted), lineWidth: 4)

        let insColor = gridOnline ? CyberPal.cyan : CyberPal.red
        for pt in [CGPoint(x: 868, y: 278), CGPoint(x: 936, y: 278), CGPoint(x: 868, y: 344), CGPoint(x: 936, y: 344)] {
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)), with: .color(insColor))
        }

        // EVN Meter Box on Right Outer Wall
        let meterRect = CGRect(x: 664, y: 514, width: 54, height: 72)
        ctx.fill(Path(meterRect), with: .color(CyberPal.cardBg))
        ctx.stroke(Path(meterRect), with: .color((gridOnline ? CyberPal.cyan : CyberPal.red).opacity(0.8)), lineWidth: 2.2)

        // 8. POWER FLOW WIRES & ANIMATED PULSES
        let dashPhase = CGFloat((t * 36).truncatingRemainder(dividingBy: 24))

        // 8a. Roof PV Combiner (both slopes → ridge → Inverter top at (348, 368))
        var pvWire = Path()
        pvWire.move(to: CGPoint(x: 240, y: 294))
        pvWire.addLine(to: CGPoint(x: 348, y: 294))
        pvWire.move(to: CGPoint(x: 480, y: 294))
        pvWire.addLine(to: CGPoint(x: 348, y: 294))
        pvWire.move(to: CGPoint(x: 348, y: 294))
        pvWire.addLine(to: CGPoint(x: 348, y: 364))

        if pvActive {
            ctx.stroke(pvWire, with: .color(CyberPal.yellow.opacity(0.38)), lineWidth: 8)
            ctx.stroke(
                pvWire,
                with: .color(CyberPal.yellow),
                style: StrokeStyle(lineWidth: 3.2, lineCap: .round, dash: [10, 8], dashPhase: -dashPhase)
            )
            drawArrowHead(ctx: &ctx, tip: CGPoint(x: 348, y: 368), dir: .down, color: CyberPal.yellow)
        } else {
            ctx.stroke(
                pvWire,
                with: .color(CyberPal.yellow.opacity(0.45)),
                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, dash: [4, 8])
            )
            drawArrowHead(ctx: &ctx, tip: CGPoint(x: 348, y: 368), dir: .down, color: CyberPal.yellow.opacity(0.5))
        }

        // 8b. Battery ↔ Inverter (x: 224 ... 256, y: 434)
        var batWire = Path()
        batWire.move(to: CGPoint(x: 224, y: 434))
        batWire.addLine(to: CGPoint(x: 256, y: 434))
        let batColor = isCharging ? CyberPal.green : (isDischarging ? CyberPal.magenta : CyberPal.muted.opacity(0.5))
        if isCharging || isDischarging {
            ctx.stroke(batWire, with: .color(batColor.opacity(0.42)), lineWidth: 8)
            ctx.stroke(
                batWire,
                with: .color(batColor),
                style: StrokeStyle(lineWidth: 3.4, lineCap: .round, dash: [8, 6], dashPhase: isCharging ? dashPhase : -dashPhase)
            )
            drawArrowHead(
                ctx: &ctx,
                tip: isCharging ? CGPoint(x: 224, y: 434) : CGPoint(x: 256, y: 434),
                dir: isCharging ? .left : .right,
                color: batColor
            )
        } else {
            ctx.stroke(batWire, with: .color(batColor), style: StrokeStyle(lineWidth: 2.5, dash: [4, 6]))
        }

        // 8c. Inverter → Home Load (x: 440 ... 474, y: 434)
        var loadWire = Path()
        loadWire.move(to: CGPoint(x: 440, y: 434))
        loadWire.addLine(to: CGPoint(x: 474, y: 434))
        if loadW > 5 {
            ctx.stroke(loadWire, with: .color(CyberPal.orange.opacity(0.42)), lineWidth: 8)
            ctx.stroke(
                loadWire,
                with: .color(CyberPal.orange),
                style: StrokeStyle(lineWidth: 3.4, lineCap: .round, dash: [8, 6], dashPhase: -dashPhase)
            )
            drawArrowHead(ctx: &ctx, tip: CGPoint(x: 474, y: 434), dir: .right, color: CyberPal.orange)
        } else {
            ctx.stroke(loadWire, with: .color(CyberPal.orange.opacity(0.4)), lineWidth: 2.5)
        }

        // 8d. EVN Pole → EVN Meter → Inverter Bottom (348, 500)
        var evnPoleWire = Path()
        evnPoleWire.move(to: CGPoint(x: 868, y: 344))
        evnPoleWire.addLine(to: CGPoint(x: 718, y: 526))

        var evnInvWire = Path()
        evnInvWire.move(to: CGPoint(x: 664, y: 572))
        evnInvWire.addLine(to: CGPoint(x: 348, y: 572))
        evnInvWire.addLine(to: CGPoint(x: 348, y: 500))

        if gridOnline {
            ctx.stroke(evnPoleWire, with: .color(CyberPal.cyan.opacity(0.38)), lineWidth: 7)
            ctx.stroke(evnPoleWire, with: .color(CyberPal.cyan), style: StrokeStyle(lineWidth: 3.0, lineCap: .round, dash: [10, 8], dashPhase: -dashPhase))
            ctx.stroke(evnInvWire, with: .color(CyberPal.cyan.opacity(0.38)), lineWidth: 7)
            ctx.stroke(evnInvWire, with: .color(CyberPal.cyan), style: StrokeStyle(lineWidth: 3.0, lineCap: .round, dash: [10, 8], dashPhase: -dashPhase))
            drawArrowHead(ctx: &ctx, tip: CGPoint(x: 348, y: 500), dir: .up, color: CyberPal.cyan)
        } else {
            ctx.stroke(evnPoleWire, with: .color(CyberPal.red.opacity(0.7)), style: StrokeStyle(lineWidth: 3.0, lineCap: .round, dash: [8, 8]))
            ctx.stroke(evnInvWire, with: .color(CyberPal.red.opacity(0.7)), style: StrokeStyle(lineWidth: 3.0, lineCap: .round, dash: [8, 8]))

            // Crisp Red X on the disconnected EVN wire
            var xMark = Path()
            xMark.move(to: CGPoint(x: 544, y: 562))
            xMark.addLine(to: CGPoint(x: 564, y: 582))
            xMark.move(to: CGPoint(x: 564, y: 562))
            xMark.addLine(to: CGPoint(x: 544, y: 582))
            ctx.stroke(xMark, with: .color(CyberPal.red.opacity(0.4)), lineWidth: 7)
            ctx.stroke(xMark, with: .color(CyberPal.red), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        }
    }

    // Bilinear interpolation to map 4 solar panels cleanly onto each roof slope quad
    private func bilerp(_ tl: CGPoint, _ tr: CGPoint, _ br: CGPoint, _ bl: CGPoint, u: CGFloat, v: CGFloat) -> CGPoint {
        let topX = tl.x + (tr.x - tl.x) * u
        let topY = tl.y + (tr.y - tl.y) * u
        let botX = bl.x + (br.x - bl.x) * u
        let botY = bl.y + (br.y - bl.y) * u
        return CGPoint(x: topX + (botX - topX) * v, y: topY + (botY - topY) * v)
    }

    private func drawRoofPanels(
        ctx: inout GraphicsContext,
        tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint,
        cols: Int, rows: Int,
        pvActive: Bool, t: TimeInterval, phaseOffset: Double
    ) {
        let uPad: CGFloat = 0.08
        let vPad: CGFloat = 0.10
        let uGap: CGFloat = 0.05
        let vGap: CGFloat = 0.09
        let cellW = (1.0 - 2 * uPad - CGFloat(cols - 1) * uGap) / CGFloat(cols)
        let cellH = (1.0 - 2 * vPad - CGFloat(rows - 1) * vGap) / CGFloat(rows)

        for r in 0..<rows {
            for c in 0..<cols {
                let u0 = uPad + CGFloat(c) * (cellW + uGap)
                let u1 = u0 + cellW
                let v0 = vPad + CGFloat(r) * (cellH + vGap)
                let v1 = v0 + cellH

                let p0 = bilerp(tl, tr, br, bl, u: u0, v: v0)
                let p1 = bilerp(tl, tr, br, bl, u: u1, v: v0)
                let p2 = bilerp(tl, tr, br, bl, u: u1, v: v1)
                let p3 = bilerp(tl, tr, br, bl, u: u0, v: v1)

                var panel = Path()
                panel.move(to: p0)
                panel.addLine(to: p1)
                panel.addLine(to: p2)
                panel.addLine(to: p3)
                panel.closeSubpath()

                // Base cyber photovoltaic fill
                let pulse = pvActive ? (0.14 + 0.14 * sin(t * 2.6 + Double(c + r) * 0.8 + phaseOffset)) : 0.0
                ctx.fill(panel, with: .color(CyberPal.panelFill))
                if pvActive {
                    ctx.fill(panel, with: .color(CyberPal.cyan.opacity(pulse)))
                }

                // Internal silicon cell grid lines (3x2 sub-grid per panel)
                var subGrid = Path()
                for su in [0.33, 0.67] {
                    let a = bilerp(p0, p1, p2, p3, u: su, v: 0)
                    let b = bilerp(p0, p1, p2, p3, u: su, v: 1)
                    subGrid.move(to: a)
                    subGrid.addLine(to: b)
                }
                let midL = bilerp(p0, p1, p2, p3, u: 0, v: 0.5)
                let midR = bilerp(p0, p1, p2, p3, u: 1, v: 0.5)
                subGrid.move(to: midL)
                subGrid.addLine(to: midR)
                ctx.stroke(subGrid, with: .color(CyberPal.cyan.opacity(pvActive ? 0.42 : 0.22)), lineWidth: 1)

                // Neon cyan panel frame
                if pvActive {
                    ctx.stroke(panel, with: .color(CyberPal.cyan.opacity(0.35)), lineWidth: 4.5)
                }
                ctx.stroke(panel, with: .color(CyberPal.cyan), style: StrokeStyle(lineWidth: 1.7, lineJoin: .round))
            }
        }
    }

    private func drawCelestial(ctx: inout GraphicsContext, center: CGPoint, t: TimeInterval) {
        if isDay {
            let inner = Path(ellipseIn: CGRect(x: center.x - 17, y: center.y - 17, width: 34, height: 34))
            ctx.stroke(inner, with: .color(CyberPal.yellow.opacity(0.75)), lineWidth: 3)

            var outer = Path()
            outer.addArc(center: center, radius: 28, startAngle: .radians(t * 0.4), endAngle: .radians(t * 0.4 + .pi * 2), clockwise: false)
            ctx.stroke(outer, with: .color(CyberPal.yellow.opacity(0.55)), style: StrokeStyle(lineWidth: 3, dash: [5, 9]))
        } else {
            let moon = Path(ellipseIn: CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32))
            ctx.stroke(moon, with: .color(CyberPal.cyan.opacity(0.75)), lineWidth: 2.8)
            var ring = Path()
            ring.addArc(center: center, radius: 27, startAngle: .radians(-t * 0.3), endAngle: .radians(-t * 0.3 + .pi * 2), clockwise: false)
            ctx.stroke(ring, with: .color(CyberPal.magenta.opacity(0.45)), style: StrokeStyle(lineWidth: 2.4, dash: [4, 10]))
        }
    }

    private enum ArrowDir { case up, down, left, right }
    private func drawArrowHead(ctx: inout GraphicsContext, tip: CGPoint, dir: ArrowDir, color: Color) {
        var p = Path()
        p.move(to: tip)
        switch dir {
        case .down:
            p.addLine(to: CGPoint(x: tip.x - 7, y: tip.y - 11))
            p.addLine(to: CGPoint(x: tip.x + 7, y: tip.y - 11))
        case .up:
            p.addLine(to: CGPoint(x: tip.x - 7, y: tip.y + 11))
            p.addLine(to: CGPoint(x: tip.x + 7, y: tip.y + 11))
        case .right:
            p.addLine(to: CGPoint(x: tip.x - 11, y: tip.y - 6))
            p.addLine(to: CGPoint(x: tip.x - 11, y: tip.y + 6))
        case .left:
            p.addLine(to: CGPoint(x: tip.x + 11, y: tip.y - 6))
            p.addLine(to: CGPoint(x: tip.x + 11, y: tip.y + 6))
        }
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }

    // MARK: - Diagram Node Cards (scaled cleanly by `s`)

    @ViewBuilder
    private func pvHudCard(s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2 * s) {
            Text("PV · 8× AIKO 650W")
                .font(.system(size: max(7, 15 * s), weight: .semibold, design: .monospaced))
                .tracking(1.0 * s)
                .foregroundStyle(CyberPal.yellow)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
                Text(HubFormat.watts(pvW))
                    .font(.system(size: max(12, 44 * s), weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberPal.yellow)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("PV hiện tại · 5.2 kWp")
                    .font(.system(size: max(6.5, 16 * s), weight: .medium))
                    .foregroundStyle(CyberPal.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 16 * s)
        .padding(.vertical, 10 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(CyberChamferShape(cut: 18 * s).fill(CyberPal.cardBg.opacity(0.96)))
        .overlay(CyberChamferShape(cut: 18 * s).stroke(AppThemeManager.current == .cyberpunk ? CyberPal.yellow.opacity(0.75) : CyberPal.cardBorder, lineWidth: max(1, 2 * s)))
    }

    @ViewBuilder
    private func evnHudCard(s: CGFloat) -> some View {
        let accent = gridOnline ? CyberPal.cyan : CyberPal.red
        VStack(alignment: .leading, spacing: 2 * s) {
            Text("ĐIỆN EVN · BẬC \(gridTier)")
                .font(.system(size: max(7, 15 * s), weight: .semibold, design: .monospaced))
                .tracking(1.0 * s)
                .foregroundStyle(accent)
                .lineLimit(1)
            Text(gridOnline ? HubFormat.watts(gridW) : "ĐANG TẮT")
                .font(.system(size: max(11, 35 * s), weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\(HubFormat.vnd(gridVnd)) · \(String(format: "%.1f", gridKwh)) kWh")
                .font(.system(size: max(6.5, 14 * s), weight: .medium, design: .monospaced))
                .foregroundStyle(CyberPal.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 16 * s)
        .padding(.vertical, 10 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(CyberChamferShape(cut: 18 * s).fill(CyberPal.cardBg.opacity(0.96)))
        .overlay(CyberChamferShape(cut: 18 * s).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.75) : CyberPal.cardBorder, lineWidth: max(1, 2 * s)))
    }

    @ViewBuilder
    private func batteryNodeCard(s: CGFloat) -> some View {
        let fillRatio = max(0.04, min(1.0, soc / 100.0))
        let flowColor = isCharging ? CyberPal.green : (isDischarging ? CyberPal.magenta : CyberPal.muted)
        let signedW = isCharging ? "+\(absBatW) W" : (isDischarging ? "−\(absBatW) W" : "0 W")
        let statusStr = isCharging ? "ĐANG SẠC" : (isDischarging ? "ĐANG XẢ" : "CHỜ")

        HStack(spacing: 4 * s) {
            VStack(alignment: .leading, spacing: 3 * s) {
                Text("PIN 314Ah")
                    .font(.system(size: max(6.5, 14 * s), weight: .semibold, design: .monospaced))
                    .foregroundStyle(CyberPal.green)
                    .lineLimit(1)
                Text("\(Int(round(soc)))%")
                    .font(.system(size: max(12, 40 * s), weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberPal.green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(signedW)
                    .font(.system(size: max(8, 22 * s), weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(flowColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(statusStr)
                    .font(.system(size: max(6.5, 14 * s), weight: .semibold))
                    .foregroundStyle(flowColor)
                    .lineLimit(1)
                Spacer(minLength: 2 * s)
                Text("LV-48V")
                    .font(.system(size: max(6, 12.5 * s), weight: .medium, design: .monospaced))
                    .foregroundStyle(CyberPal.muted)
                Text(String(format: "%.1f°C", batTempC))
                    .font(.system(size: max(6, 12.5 * s), weight: .medium, design: .monospaced))
                    .foregroundStyle(CyberPal.muted)
            }

            Spacer(minLength: 0)

            // Vertical Glowing Battery Bar
            ZStack(alignment: .bottom) {
                Rectangle()
                    .stroke(CyberPal.green.opacity(0.65), lineWidth: max(1, 1.5 * s))
                    .frame(width: 16 * s, height: 158 * s)
                Rectangle()
                    .fill(CyberPal.green)
                    .frame(width: 12 * s, height: max(4 * s, 152 * s * fillRatio))
                    .padding(.bottom, 3 * s)
                    .shadow(color: CyberPal.green.opacity(0.6), radius: 4 * s)
            }
            .padding(.top, 18 * s)
        }
        .padding(.horizontal, 12 * s)
        .padding(.vertical, 12 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CyberChamferShape(cut: 18 * s).fill(CyberPal.cardBg.opacity(0.96)))
        .overlay(CyberChamferShape(cut: 18 * s).stroke(AppThemeManager.current == .cyberpunk ? CyberPal.green.opacity(0.75) : CyberPal.cardBorder, lineWidth: max(1, 2 * s)))
    }

    @ViewBuilder
    private func inverterNodeCard(s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3 * s) {
            Text("INVERTER")
                .font(.system(size: max(6.5, 14 * s), weight: .semibold, design: .monospaced))
                .tracking(1.2 * s)
                .foregroundStyle(CyberPal.cyan)
            Text("DEYE 6kW")
                .font(.system(size: max(10, 29 * s), weight: .black, design: .rounded))
                .foregroundStyle(CyberPal.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("SUN-6K · HYBRID")
                .font(.system(size: max(6, 13 * s), weight: .medium, design: .monospaced))
                .foregroundStyle(CyberPal.muted)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text("\(HubFormat.watts(loadW)) · \(Int(round(invTempC)))°C")
                .font(.system(size: max(7, 15.5 * s), weight: .bold, design: .monospaced).monospacedDigit())
                .foregroundStyle(CyberPal.cyan)
                .lineLimit(1)
        }
        .padding(.horizontal, 14 * s)
        .padding(.vertical, 12 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(CyberChamferShape(cut: 18 * s).fill((AppThemeManager.current.isLightBackdrop ? CyberPal.cardBg : CyberPal.invBg).opacity(0.96)))
        .overlay(
            CyberChamferShape(cut: 18 * s)
                .stroke(CyberPal.cyan, lineWidth: max(1.2, 2.5 * s))
                .shadow(color: AppThemeManager.current.isLightBackdrop ? .clear : CyberPal.cyan.opacity(0.7), radius: 6 * s)
        )
    }

    @ViewBuilder
    private func loadNodeCard(s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3 * s) {
            Text("TẢI NHÀ")
                .font(.system(size: max(6.5, 14 * s), weight: .semibold, design: .monospaced))
                .tracking(1.2 * s)
                .foregroundStyle(CyberPal.orange)
            Text(HubFormat.watts(loadW))
                .font(.system(size: max(11, 36 * s), weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(CyberPal.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("Đang sử dụng")
                .font(.system(size: max(6.5, 14.5 * s), weight: .medium))
                .foregroundStyle(CyberPal.muted)
            Spacer(minLength: 4 * s)

            // Mini Cyberpunk Waveform Monitor Icon (matched to House.dc.html)
            Canvas { ctx, sz in
                let monitorRect = CGRect(x: sz.width * 0.14, y: 2, width: sz.width * 0.72, height: sz.height * 0.68)
                ctx.stroke(Path(monitorRect), with: .color(CyberPal.orange.opacity(0.85)), lineWidth: max(1, 2 * s))
                var stand = Path()
                let midX = monitorRect.midX
                stand.move(to: CGPoint(x: midX, y: monitorRect.maxY))
                stand.addLine(to: CGPoint(x: midX, y: sz.height - 2))
                stand.move(to: CGPoint(x: midX - monitorRect.width * 0.24, y: sz.height - 2))
                stand.addLine(to: CGPoint(x: midX + monitorRect.width * 0.24, y: sz.height - 2))
                ctx.stroke(stand, with: .color(CyberPal.orange.opacity(0.85)), lineWidth: max(1, 2 * s))

                var wave = Path()
                let pts: [(CGFloat, CGFloat)] = [(0.12, 0.72), (0.32, 0.40), (0.48, 0.58), (0.70, 0.22), (0.88, 0.50)]
                for (i, pt) in pts.enumerated() {
                    let p = CGPoint(
                        x: monitorRect.minX + monitorRect.width * pt.0,
                        y: monitorRect.minY + monitorRect.height * pt.1
                    )
                    if i == 0 { wave.move(to: p) } else { wave.addLine(to: p) }
                }
                ctx.stroke(wave, with: .color(CyberPal.orange), lineWidth: max(1, 2 * s))
            }
            .frame(height: 52 * s)
        }
        .padding(.horizontal, 14 * s)
        .padding(.vertical, 12 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(CyberChamferShape(cut: 18 * s).fill(CyberPal.cardBg.opacity(0.96)))
        .overlay(CyberChamferShape(cut: 18 * s).stroke(AppThemeManager.current == .cyberpunk ? CyberPal.orange.opacity(0.75) : CyberPal.cardBorder, lineWidth: max(1, 2 * s)))
    }
}
