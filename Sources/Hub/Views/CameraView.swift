import SwiftUI
import AVKit

enum CameraFilter: String, CaseIterable, Identifiable {
    case all = "Thống kê"
    case san = "Cam Sân"
    case kho = "Cam Kho"
    var id: String { rawValue }

    var cameraId: String? {
        switch self {
        case .all: return nil
        case .san: return "cam_a010b0ac"
        case .kho: return "cam_b852504c"
        }
    }
}

enum CameraStatsPeriod: String, CaseIterable, Identifiable {
    case day = "Ngày"
    case week = "Tuần"
    case month = "Tháng"
    var id: String { rawValue }
}

struct LiveStreamTarget: Identifiable {
    let id: String
    let camera: String
    let title: String
}

struct HourGroup: Identifiable {
    let hour: Int
    let events: [FrigateSnapshot]
    var id: Int { hour }
}

struct CameraDayTarget: Identifiable {
    let date: String
    let initialHour: Int?
    var id: String { "\(date)_\(initialHour.map(String.init) ?? "all")" }
}

private let vnCameraTZ = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

private func formatCameraClock(_ epoch: Double?) -> String {
    guard let t = epoch, t > 0 else { return "" }
    let f = DateFormatter()
    f.timeZone = vnCameraTZ
    f.dateFormat = "HH:mm:ss"
    return f.string(from: Date(timeIntervalSince1970: t))
}

private func formatCameraShortDate(_ ymd: String, isFirst: Bool = false) -> String {
    if isFirst { return "Hôm nay" }
    let parts = ymd.split(separator: "-")
    if parts.count == 3 { return "\(parts[2])/\(parts[1])" }
    return ymd
}

private func formatCameraDayMonth(_ ymd: String) -> String {
    let parts = ymd.split(separator: "-")
    if parts.count == 3 { return "\(parts[2])/\(parts[1])" }
    return ymd
}

private func filterCameraEvents(
    _ events: [FrigateSnapshot],
    query: String,
    hourFilter: Int?,
    cameraFilter: String = "all",
    clipOnly: Bool = false
) -> [FrigateSnapshot] {
    let rawQ = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let qNorm = rawQ.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    let hourDigitsOnly: Int? = {
        let stripped = qNorm.replacingOccurrences(of: "h", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !stripped.isEmpty, stripped.count <= 2, let n = Int(stripped), (0...23).contains(n) {
            return n
        }
        return nil
    }()

    return events.filter { ev in
        if cameraFilter == "san" && ev.isKho { return false }
        if cameraFilter == "kho" && !ev.isKho { return false }
        if clipOnly && ev.hasClip != true { return false }
        let evHour = ev.hour ?? Calendar.current.component(.hour, from: Date(timeIntervalSince1970: ev.startTime ?? 0))
        if let hf = hourFilter, evHour != hf { return false }
        if qNorm.isEmpty { return true }
        let clock = formatCameraClock(ev.startTime).lowercased()
        let camName = ev.displayCam.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let zoneText = (ev.zones ?? []).joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if clock.contains(qNorm) || camName.contains(qNorm) || zoneText.contains(qNorm) { return true }
        if let hd = hourDigitsOnly, evHour == hd { return true }
        return false
    }
}

private func groupCameraEventsByHour(_ events: [FrigateSnapshot]) -> [HourGroup] {
    var buckets: [Int: [FrigateSnapshot]] = [:]
    for ev in events {
        let h = ev.hour ?? Calendar.current.component(.hour, from: Date(timeIntervalSince1970: ev.startTime ?? 0))
        buckets[h, default: []].append(ev)
    }
    return buckets.keys.sorted(by: >).map { hr in
        HourGroup(
            hour: hr,
            events: (buckets[hr] ?? []).sorted { ($0.startTime ?? 0) > ($1.startTime ?? 0) }
        )
    }
}

struct CameraView: View {
    @EnvironmentObject private var store: HubStore
    @State private var filter: CameraFilter = .all
    @State private var activeLive: LiveStreamTarget?
    @State private var selectedEvent: FrigateSnapshot?
    @State private var activeDayTarget: CameraDayTarget?
    @State private var liveSnapTick: Int = 0

    // Per-camera timeline state
    @State private var selectedDate: String = ""
    @State private var timelineData: FrigateTimelineResponse?
    @State private var isLoadingTimeline: Bool = false
    @State private var timelineSearch: String = ""
    @State private var timelineHourFilter: Int? = nil
    @State private var timelineClipOnly: Bool = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) {
                        CyberGlitchHeader(
                            nodeTag: "// HUNG.NEXUS · VISION AI",
                            statusText: "● FRIGATE NVR",
                            statusColor: CyberTheme.green,
                            title: "CAMERA AI",
                            subtitle: "GIÁM SÁT AN NINH · CHỦ SỞ HỮU: HÙNG",
                            subtitleColor: CyberTheme.cyan
                        )
                        .overlay(alignment: .trailing) {
                            // Placed right below "● FRIGATE NVR" in the empty space beside "CAMERA AI"
                            let alarmOn = store.khoNightAlarmEnabled
                            Button {
                                Task { await store.toggleKhoNightAlarm() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: alarmOn ? "light.beacon.max.fill" : "bell.slash.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text(alarmOn ? "KHO ĐÊM: BẬT" : "KHO ĐÊM: TẮT")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .tracking(0.5)
                                }
                                .foregroundStyle(alarmOn ? CyberTheme.red : CyberTheme.muted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    CyberChamferShape(cut: 7)
                                        .fill(alarmOn ? CyberTheme.red.opacity(0.18) : CyberTheme.cardBg.opacity(0.9))
                                )
                                .overlay(
                                    CyberChamferShape(cut: 7)
                                        .stroke(alarmOn ? CyberTheme.red.opacity(0.85) : CyberTheme.muted.opacity(0.45), lineWidth: 1.2)
                                )
                                .shadow(color: alarmOn ? CyberTheme.red.opacity(0.35) : .clear, radius: 6)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isTogglingKhoAlarm)
                            .offset(y: 4)
                        }
                        .task {
                            await store.fetchKhoNightAlarm()
                        }

                        // Live HD Launchers (Fixed H.264 stream for both Cam Sân & Cam Kho!)
                        HStack(spacing: 10) {
                            LiveCameraButton(title: "CAM SÂN", subtitle: "LIVE HD STREAM", tint: CyberTheme.magenta) {
                                activeLive = LiveStreamTarget(id: "cam_a010b0ac", camera: "cam_a010b0ac", title: "Cam Sân — Trực tiếp HD")
                            }
                            LiveCameraButton(title: "CAM KHO", subtitle: "LIVE HD STREAM", tint: CyberTheme.cyan) {
                                activeLive = LiveStreamTarget(id: "cam_b852504c", camera: "cam_b852504c", title: "Cam Kho — Trực tiếp HD")
                            }
                        }

                        // Latest Snapshots placed ABOVE Thống kê | Cam Sân | Cam Kho
                        VStack(alignment: .leading, spacing: 8) {
                            CyberSectionHeader(
                                title: "// HÌNH ẢNH MỚI NHẤT",
                                trailing: "PHÁT HIỆN AI",
                                accent: CyberTheme.green
                            )

                            HStack(spacing: 10) {
                                LatestSnapshotTile(
                                    title: "CAM SÂN",
                                    accent: CyberTheme.magenta,
                                    snapshotURL: store.frigate?.sanSnapshots?.first.flatMap { store.snapshotURL(for: $0.id) },
                                    latestEvent: store.frigate?.sanSnapshots?.first,
                                    onOpenEvent: { snap in
                                        selectedEvent = snap
                                    }
                                )

                                LatestSnapshotTile(
                                    title: "CAM KHO",
                                    accent: CyberTheme.cyan,
                                    snapshotURL: store.frigate?.khoSnapshots?.first.flatMap { store.snapshotURL(for: $0.id) },
                                    latestEvent: store.frigate?.khoSnapshots?.first,
                                    onOpenEvent: { snap in
                                        selectedEvent = snap
                                    }
                                )
                            }
                        }

                        // Cyber Segmented Bar: Thống kê | Cam Sân | Cam Kho
                        CyberSegmentedBar(
                            options: CameraFilter.allCases.map { ($0, $0.rawValue.uppercased()) },
                            selection: $filter,
                            accent: CyberTheme.magenta
                        )

                        if filter == .all {
                            CameraStatsSection(
                                stats: store.frigateStats,
                                selectedDate: selectedDate,
                                onSelectDate: { dStr, hr in
                                    store.hapticImpact(.light)
                                    selectedDate = dStr
                                    activeDayTarget = CameraDayTarget(date: dStr, initialHour: hr)
                                }
                            )
                        } else if let camId = filter.cameraId {
                            cameraTimelineSection(cameraId: camId)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }

                CyberScanlines(opacity: 0.10)
            }
            .refreshable {
                liveSnapTick += 1
                async let statsReq: Void = store.fetchFrigateStats()
                async let frigateReq: Void = store.fetchFrigate()
                _ = await (statsReq, frigateReq)
                if let camId = filter.cameraId {
                    await loadTimeline(camera: camId, date: selectedDate.isEmpty ? nil : selectedDate)
                }
            }
            .onAppear {
                liveSnapTick += 1
                if store.frigateStats == nil {
                    Task { await store.fetchFrigateStats() }
                }
                if store.frigate == nil {
                    Task { await store.fetchFrigate() }
                }
            }
            .task(id: store.selectedTab == .camera) {
                guard store.selectedTab == .camera else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    if Task.isCancelled { break }
                    liveSnapTick += 1
                    await store.fetchFrigate()
                }
            }
            .onChange(of: filter) { newFilter in
                if let camId = newFilter.cameraId {
                    Task { await loadTimeline(camera: camId, date: selectedDate.isEmpty ? nil : selectedDate) }
                } else {
                    liveSnapTick += 1
                    Task {
                        await store.fetchFrigateStats()
                        await store.fetchFrigate()
                    }
                }
            }
            .sheet(item: $activeLive) { target in
                LivePlayerSheet(
                    title: target.title,
                    streamURL: store.hlsStreamURL(for: target.camera)
                )
            }
            .sheet(item: $selectedEvent) { snap in
                EventDetailSheet(snap: snap)
                    .environmentObject(store)
            }
            .sheet(item: $activeDayTarget) { dayTarget in
                DayAlertsSheet(
                    initialDate: dayTarget.date,
                    initialHour: dayTarget.initialHour,
                    recordedDates: store.frigateStats?.recordedDates ?? (store.frigateStats?.dailyStats?.map(\.date) ?? []),
                    onDateChanged: { dStr in
                        selectedDate = dStr
                    }
                )
                .environmentObject(store)
            }
        }

    // MARK: - 24h Vertical Timeline Section (2 photos per row + Date Filter + Search)
    @ViewBuilder
    private func cameraTimelineSection(cameraId: String) -> some View {
        let dates = timelineData?.availableDates ?? []
        let activeDate = timelineData?.date ?? selectedDate
        let oldestDate = timelineData?.earliestDate ?? dates.last ?? ""
        let diskDaysCount = max(dates.count, timelineData?.retentionDays ?? store.frigateStats?.dailyStats?.count ?? 0)
        let camAccent = (cameraId == "cam_b852504c") ? CyberTheme.cyan : CyberTheme.magenta
        let allEvents = timelineData?.events ?? []
        let filteredEvents = filterCameraEvents(
            allEvents,
            query: timelineSearch,
            hourFilter: timelineHourFilter,
            clipOnly: timelineClipOnly
        )
        let groups = groupCameraEventsByHour(filteredEvents)

        VStack(alignment: .leading, spacing: 12) {
            let rangeText = oldestDate.isEmpty ? nil : "\(formatCameraDayMonth(oldestDate)) – \(formatCameraDayMonth(dates.first ?? activeDate))"
            CyberSectionHeader(
                title: "// CHỌN NGÀY · \(diskDaysCount) NGÀY LƯU",
                trailing: rangeText,
                accent: camAccent
            )

            if !dates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(dates, id: \.self) { dStr in
                            let isActive = dStr == activeDate
                            Button {
                                store.hapticImpact(.light)
                                selectedDate = dStr
                                timelineHourFilter = nil
                                Task { await loadTimeline(camera: cameraId, date: dStr) }
                            } label: {
                                Text(formatCameraShortDate(dStr, isFirst: dStr == dates.first).uppercased())
                                    .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        CyberChamferShape(cut: 7)
                                            .fill(isActive ? camAccent.opacity(0.24) : CyberTheme.cardBg.opacity(0.9))
                                    )
                                    .overlay(
                                        CyberChamferShape(cut: 7)
                                            .stroke(isActive ? camAccent : CyberTheme.muted.opacity(0.32), lineWidth: isActive ? 1.4 : 0.9)
                                    )
                                    .foregroundStyle(isActive ? camAccent : CyberTheme.softText.opacity(0.82))
                                    .shadow(color: isActive ? camAccent.opacity(0.35) : .clear, radius: 5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }

            if let hourly = timelineData?.hourlyCounts, !hourly.isEmpty {
                InteractiveHourlyChart(
                    hourly: hourly,
                    selectedHour: timelineHourFilter,
                    accent: camAccent,
                    title: "// PHÂN BỔ 24H · \(formatCameraDayMonth(activeDate))",
                    trailing: "\(filteredEvents.count)/\(allEvents.count) SỰ KIỆN",
                    onTapHour: { hr in
                        store.hapticImpact(.light)
                        timelineHourFilter = (timelineHourFilter == hr) ? nil : hr
                    }
                )
            }

            CameraSearchFilterBar(
                query: $timelineSearch,
                clipOnly: $timelineClipOnly,
                selectedHour: $timelineHourFilter,
                accent: camAccent,
                placeholder: "Tìm giờ..."
            )

            if isLoadingTimeline && timelineData == nil {
                PlaceholderCard(text: "// ĐANG TẢI DÒNG THỜI GIAN 24H...")
            } else {
                if groups.isEmpty {
                    CyberPanelCard(accent: camAccent, cut: 13) {
                        HStack(spacing: 10) {
                            Image(systemName: "calendar.badge.exclamationmark")
                                .foregroundStyle(CyberTheme.yellow)
                            Text("Không có cảnh báo phù hợp.")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)
                            Spacer()
                        }
                    }
                } else {
                    VStack(spacing: 16) {
                        ForEach(groups) { grp in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Rectangle()
                                        .fill(camAccent)
                                        .frame(width: 8, height: 8)
                                        .shadow(color: camAccent.opacity(0.8), radius: 4)
                                    Text(String(format: "%02d:00 – %02d:59", grp.hour, grp.hour))
                                        .font(.system(size: 13, weight: .black, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(CyberTheme.headerInk)
                                    Spacer()
                                    Text("\(grp.events.count) ẢNH")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(CyberChamferShape(cut: 5).fill(camAccent.opacity(0.16)))
                                        .overlay(CyberChamferShape(cut: 5).stroke(camAccent.opacity(0.55), lineWidth: 0.9))
                                        .foregroundStyle(camAccent)
                                }

                                HStack(alignment: .top, spacing: 10) {
                                    Rectangle()
                                        .fill(camAccent.opacity(0.35))
                                        .frame(width: 2)
                                        .padding(.leading, 3)

                                    LazyVGrid(columns: twoColumns, spacing: 10) {
                                        ForEach(grp.events) { snap in
                                            Button {
                                                selectedEvent = snap
                                            } label: {
                                                SnapshotCard(snap: snap, url: store.snapshotURL(for: snap.id), accent: camAccent)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        if !oldestDate.isEmpty {
                            HStack {
                                Spacer()
                                Text(activeDate == oldestDate ? "ĐÃ ĐẾN NGÀY LƯU CŨ NHẤT · \(formatCameraDayMonth(oldestDate))" : "HẾT CẢNH BÁO NGÀY \(formatCameraDayMonth(activeDate))")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                                Spacer()
                            }
                            .padding(.top, 4)
                        }
                    }
                }
            }
        }
    }

    private func loadTimeline(camera: String, date: String?) async {
        isLoadingTimeline = true
        defer { isLoadingTimeline = false }
        if let res = await store.fetchCameraTimeline(camera: camera, date: date) {
            timelineData = res
            if let d = res.date { selectedDate = d }
        }
    }
}

// MARK: - Interactive 24h Bar Chart
struct InteractiveHourlyChart: View {
    let hourly: [FrigateHourlyCount]
    let selectedHour: Int?
    let accent: Color
    let title: String
    let trailing: String
    let onTapHour: (Int) -> Void

    var body: some View {
        let maxVal = max(1, hourly.map(\.total).max() ?? 1)
        CyberPanelCard(accent: accent, cut: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Spacer()
                    Text(trailing)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CyberChamferShape(cut: 5).fill(accent.opacity(0.16)))
                        .overlay(CyberChamferShape(cut: 5).stroke(accent.opacity(0.5), lineWidth: 0.9))
                        .foregroundStyle(accent)
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(hourly) { h in
                        let isSelected = selectedHour == h.hour
                        let isDimmed = selectedHour != nil && !isSelected
                        let ratio = CGFloat(h.total) / CGFloat(maxVal)
                        Button {
                            if h.total > 0 || isSelected {
                                onTapHour(h.hour)
                            }
                        } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(
                                        h.total > 0
                                            ? LinearGradient(
                                                colors: isSelected ? [CyberTheme.yellow, accent] : [accent, CyberTheme.magenta],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                            : LinearGradient(colors: [CyberTheme.muted.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                                    )
                                    .frame(height: max(4, ratio * 72))
                                    .opacity(isDimmed ? 0.32 : 1.0)
                                    .shadow(color: (isSelected || (h.total > 0 && !isDimmed)) ? (isSelected ? CyberTheme.yellow : accent).opacity(0.45) : .clear, radius: 3)
                                if h.hour % 6 == 0 {
                                    Text("\(h.hour)h")
                                        .font(.system(size: 8.5, weight: isSelected ? .black : .semibold, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(isSelected ? accent : CyberTheme.muted)
                                        .lineLimit(1)
                                        .fixedSize()
                                } else {
                                    Text(" ").font(.system(size: 8.5))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 92)
            }
        }
    }
}

// MARK: - Search & Clip Filter Bar
private var cameraSelectedPillInk: Color {
    let theme = AppThemeManager.current
    return (theme.isLightBackdrop || theme == .ps5) ? Color.white : CyberTheme.bg
}

struct CameraSearchFilterBar: View {
    @Binding var query: String
    @Binding var clipOnly: Bool
    @Binding var selectedHour: Int?
    let accent: Color
    var placeholder: String = "Tìm giờ, cam..."

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(accent)
                    TextField(placeholder, text: $query)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(CyberTheme.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                .overlay(CyberChamferShape(cut: 8).stroke(accent.opacity(0.42), lineWidth: 1))

                Button {
                    clipOnly.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "film.fill")
                            .font(.system(size: 10))
                        Text("CLIP")
                            .font(.system(size: 10.5, weight: .black, design: .monospaced))
                    }
                    .foregroundStyle(clipOnly ? cameraSelectedPillInk : accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(CyberChamferShape(cut: 8).fill(clipOnly ? accent : CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 8).stroke(accent.opacity(clipOnly ? 1.0 : 0.42), lineWidth: 1))
                }
                .buttonStyle(.plain)

                if let hr = selectedHour {
                    Button {
                        selectedHour = nil
                    } label: {
                        Text(String(format: "%02dh ✕", hr))
                            .font(.system(size: 10.5, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(cameraSelectedPillInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 9)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.yellow))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Day Alerts Sheet (Gathered Alerts for Any Selected Video Date)
struct DayAlertsSheet: View {
    let initialDate: String
    let initialHour: Int?
    let recordedDates: [String]
    let onDateChanged: (String) -> Void

    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @State private var activeDate: String
    @State private var timelineData: FrigateTimelineResponse?
    @State private var isLoading: Bool = false
    @State private var cameraFilter: String = "all"
    @State private var searchQuery: String = ""
    @State private var hourFilter: Int?
    @State private var clipOnly: Bool = false
    @State private var selectedEvent: FrigateSnapshot?

    private let twoColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    init(
        initialDate: String,
        initialHour: Int? = nil,
        recordedDates: [String],
        onDateChanged: @escaping (String) -> Void
    ) {
        self.initialDate = initialDate
        self.initialHour = initialHour
        self.recordedDates = recordedDates
        self.onDateChanged = onDateChanged
        _activeDate = State(initialValue: initialDate)
        _hourFilter = State(initialValue: initialHour)
    }

    private var availableDates: [String] {
        let fromApi = timelineData?.availableDates ?? []
        if !fromApi.isEmpty { return fromApi }
        if !recordedDates.isEmpty { return recordedDates }
        return [activeDate]
    }

    var body: some View {
        let dates = availableDates
        let oldestDate = timelineData?.earliestDate ?? dates.last ?? activeDate
        let allEvents = timelineData?.events ?? []
        let filteredEvents = filterCameraEvents(
            allEvents,
            query: searchQuery,
            hourFilter: hourFilter,
            cameraFilter: cameraFilter,
            clipOnly: clipOnly
        )
        let groups = groupCameraEventsByHour(filteredEvents)

        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// CẢNH BÁO NGÀY")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.magenta)
                        Text(activeDate)
                            .font(.system(size: 20, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(CyberTheme.headerInk)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("ĐÓNG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(dates, id: \.self) { dStr in
                            let isActive = dStr == activeDate
                            Button {
                                guard dStr != activeDate else { return }
                                store.hapticImpact(.light)
                                activeDate = dStr
                                hourFilter = nil
                                onDateChanged(dStr)
                                Task { await loadDay(date: dStr) }
                            } label: {
                                Text(formatCameraShortDate(dStr, isFirst: dStr == dates.first).uppercased())
                                    .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        CyberChamferShape(cut: 7)
                                            .fill(isActive ? CyberTheme.cyan.opacity(0.24) : CyberTheme.cardBg)
                                    )
                                    .overlay(
                                        CyberChamferShape(cut: 7)
                                            .stroke(isActive ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: isActive ? 1.4 : 0.9)
                                    )
                                    .foregroundStyle(isActive ? CyberTheme.cyan : CyberTheme.softText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let hourly = timelineData?.hourlyCounts, !hourly.isEmpty {
                            InteractiveHourlyChart(
                                hourly: hourly,
                                selectedHour: hourFilter,
                                accent: CyberTheme.cyan,
                                title: "// PHÂN BỔ 24H",
                                trailing: "\(filteredEvents.count)/\(allEvents.count) CẢNH BÁO",
                                onTapHour: { hr in
                                    store.hapticImpact(.light)
                                    hourFilter = (hourFilter == hr) ? nil : hr
                                }
                            )
                        }

                        HStack(spacing: 8) {
                            dayCamFilterPill(id: "all", label: "TẤT CẢ", count: allEvents.count, accent: CyberTheme.yellow)
                            dayCamFilterPill(id: "san", label: "CAM SÂN", count: timelineData?.sanCount ?? allEvents.filter { !$0.isKho }.count, accent: CyberTheme.magenta)
                            dayCamFilterPill(id: "kho", label: "CAM KHO", count: timelineData?.khoCount ?? allEvents.filter { $0.isKho }.count, accent: CyberTheme.cyan)
                        }

                        CameraSearchFilterBar(
                            query: $searchQuery,
                            clipOnly: $clipOnly,
                            selectedHour: $hourFilter,
                            accent: CyberTheme.cyan,
                            placeholder: "Tìm giờ, cam..."
                        )

                        if isLoading {
                            PlaceholderCard(text: "// ĐANG GOM LỊCH SỬ CẢNH BÁO...")
                        } else if groups.isEmpty {
                            CyberPanelCard(accent: CyberTheme.muted, cut: 12) {
                                Text("Không có cảnh báo phù hợp trong ngày này.")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                            }
                        } else {
                            VStack(spacing: 14) {
                                ForEach(groups) { grp in
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 8) {
                                            Rectangle()
                                                .fill(CyberTheme.magenta)
                                                .frame(width: 8, height: 8)
                                            Text(String(format: "%02d:00 – %02d:59", grp.hour, grp.hour))
                                                .font(.system(size: 13, weight: .black, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.headerInk)
                                            Spacer()
                                            Text("\(grp.events.count) ẢNH")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(CyberChamferShape(cut: 5).fill(CyberTheme.magenta.opacity(0.16)))
                                                .foregroundStyle(CyberTheme.magenta)
                                        }

                                        LazyVGrid(columns: twoColumns, spacing: 10) {
                                            ForEach(grp.events) { snap in
                                                Button {
                                                    store.hapticImpact(.light)
                                                    selectedEvent = snap
                                                } label: {
                                                    SnapshotCard(
                                                        snap: snap,
                                                        url: store.snapshotURL(for: snap.id),
                                                        accent: snap.isKho ? CyberTheme.cyan : CyberTheme.magenta,
                                                        showCameraBadge: cameraFilter == "all"
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }

                                HStack {
                                    Spacer()
                                    Text(activeDate == oldestDate ? "ĐÃ ĐẾN NGÀY LƯU CŨ NHẤT · \(formatCameraDayMonth(oldestDate))" : "HẾT CẢNH BÁO NGÀY \(formatCameraDayMonth(activeDate))")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.muted)
                                    Spacer()
                                }
                                .padding(.top, 4)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 26)
                }
                .refreshable {
                    await loadDay(date: activeDate)
                }
            }

            CyberScanlines(opacity: 0.08)
        }
        .task {
            await loadDay(date: activeDate)
        }
        .sheet(item: $selectedEvent) { snap in
            EventDetailSheet(snap: snap)
                .environmentObject(store)
        }
    }

    @ViewBuilder
    private func dayCamFilterPill(id: String, label: String, count: Int, accent: Color) -> some View {
        let isActive = cameraFilter == id
        Button {
            store.hapticImpact(.light)
            cameraFilter = id
        } label: {
            HStack(spacing: 4) {
                Text(label)
                Text("\(count)")
                    .monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .black, design: .monospaced))
            .foregroundStyle(isActive ? cameraSelectedPillInk : CyberTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(CyberChamferShape(cut: 7).fill(isActive ? accent : CyberTheme.cardBg))
            .overlay(CyberChamferShape(cut: 7).stroke(isActive ? accent : CyberTheme.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadDay(date: String) async {
        isLoading = true
        defer { isLoading = false }
        if let res = await store.fetchCameraTimeline(camera: "all", date: date) {
            timelineData = res
            if let resolvedDate = res.date {
                activeDate = resolvedDate
            }
        }
    }
}

// MARK: - Camera Statistics Dashboard (Tab "Thống kê" with Ngày / Tuần / Tháng)
struct CameraStatsSection: View {
    let stats: FrigateStatsResponse?
    let selectedDate: String
    let onSelectDate: (String, Int?) -> Void

    @State private var period: CameraStatsPeriod = .day

    private static let ymdFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnCameraTZ
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func calendarWindowDays(count: Int, latestYmd: String, allDays: [FrigateDailyStat]) -> [FrigateDailyStat] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = vnCameraTZ
        let anchorDate = Self.ymdFmt.date(from: latestYmd) ?? Date()
        let anchorStart = cal.startOfDay(for: anchorDate)
        var map: [String: FrigateDailyStat] = [:]
        for d in allDays {
            map[d.date] = d
        }
        var out: [FrigateDailyStat] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            if let dt = cal.date(byAdding: .day, value: -offset, to: anchorStart) {
                let key = Self.ymdFmt.string(from: dt)
                out.append(map[key] ?? FrigateDailyStat(date: key, san: 0, kho: 0, total: 0))
            }
        }
        return out
    }

    var body: some View {
        if let st = stats, st.ok == true {
            let allDays = st.dailyStats ?? []
            let todayKey = st.today ?? st.latestDate ?? Self.ymdFmt.string(from: Date())
            let weekDays = calendarWindowDays(count: 7, latestYmd: todayKey, allDays: allDays)
            let monthDays = calendarWindowDays(count: 30, latestYmd: todayKey, allDays: allDays)
            let savedDaysCount = max(allDays.count, st.recordedDates?.count ?? 0)

            let kpiTitle: String = {
                switch period {
                case .day: return "HÔM NAY"
                case .week: return "7 NGÀY"
                case .month: return "30 NGÀY"
                }
            }()
            let totalCount: Int = {
                switch period {
                case .day: return st.todayTotal ?? 0
                case .week: return weekDays.reduce(0) { $0 + $1.total }
                case .month: return monthDays.reduce(0) { $0 + $1.total }
                }
            }()
            let sanCount: Int = {
                switch period {
                case .day: return st.todaySan ?? 0
                case .week: return weekDays.reduce(0) { $0 + $1.san }
                case .month: return monthDays.reduce(0) { $0 + $1.san }
                }
            }()
            let khoCount: Int = {
                switch period {
                case .day: return st.todayKho ?? 0
                case .week: return weekDays.reduce(0) { $0 + $1.kho }
                case .month: return monthDays.reduce(0) { $0 + $1.kho }
                }
            }()

            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    StatCountBox(title: kpiTitle, value: "\(totalCount)", sub: "TỔNG LƯỢT", tint: CyberTheme.yellow)
                    StatCountBox(title: "CAM SÂN", value: "\(sanCount)", sub: "NGƯỜI", tint: CyberTheme.magenta)
                    StatCountBox(title: "CAM KHO", value: "\(khoCount)", sub: "NGƯỜI", tint: CyberTheme.cyan)
                }

                VStack(spacing: 10) {
                    CyberSegmentedBar(
                        options: CameraStatsPeriod.allCases.map { ($0, $0.rawValue.uppercased()) },
                        selection: $period,
                        accent: CyberTheme.cyan
                    )

                    switch period {
                    case .day:
                        if let hourly = st.hourlyToday, !hourly.isEmpty {
                            InteractiveHourlyChart(
                                hourly: hourly,
                                selectedHour: nil,
                                accent: CyberTheme.cyan,
                                title: "// PHÂN BỔ NGÀY · HÔM NAY",
                                trailing: "\(savedDaysCount) NGÀY LƯU",
                                onTapHour: { hr in
                                    if !todayKey.isEmpty {
                                        onSelectDate(todayKey, hr)
                                    }
                                }
                            )
                        }
                    case .week:
                        InteractiveDailyDistributionChart(
                            days: weekDays,
                            accent: CyberTheme.cyan,
                            title: "// PHÂN BỔ TUẦN · 7 NGÀY",
                            trailing: "\(totalCount) LƯỢT",
                            showTopValues: true,
                            onTapDate: { dStr in
                                onSelectDate(dStr, nil)
                            }
                        )
                    case .month:
                        InteractiveDailyDistributionChart(
                            days: monthDays,
                            accent: CyberTheme.cyan,
                            title: "// PHÂN BỔ THÁNG · 30 NGÀY",
                            trailing: "\(totalCount) LƯỢT",
                            showTopValues: false,
                            onTapDate: { dStr in
                                onSelectDate(dStr, nil)
                            }
                        )
                    }
                }

                if !allDays.isEmpty {
                    let oldest = st.earliestDate ?? allDays.last?.date ?? ""
                    let newest = st.latestDate ?? allDays.first?.date ?? ""
                    VStack(alignment: .leading, spacing: 8) {
                        CyberSectionHeader(
                            title: "// LỊCH SỬ \(allDays.count) NGÀY ĐANG LƯU",
                            trailing: oldest.isEmpty ? nil : "\(formatCameraDayMonth(oldest)) – \(formatCameraDayMonth(newest))",
                            accent: CyberTheme.magenta
                        )
                        CyberPanelCard(accent: CyberTheme.magenta, cut: 13, paddingH: 0, paddingV: 4) {
                            VStack(spacing: 0) {
                                ForEach(Array(allDays.enumerated()), id: \.element.id) { idx, day in
                                    let isSelected = day.date == selectedDate
                                    Button {
                                        onSelectDate(day.date, nil)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(day.date)
                                                .font(.system(size: 12.5, weight: isSelected ? .black : .semibold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(isSelected ? CyberTheme.cyan : CyberTheme.textPrimary)
                                            Spacer()
                                            Text("SÂN:\(day.san)")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.magenta)
                                            Text("KHO:\(day.kho)")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.cyan)
                                                .frame(width: 62, alignment: .trailing)
                                            Text("\(day.total)")
                                                .font(.system(size: 13, weight: .black, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.yellow)
                                                .frame(width: 44, alignment: .trailing)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(isSelected ? CyberTheme.cyan : CyberTheme.muted)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(isSelected ? CyberTheme.cyan.opacity(0.12) : Color.clear)
                                    }
                                    .buttonStyle(.plain)
                                    if idx < allDays.count - 1 {
                                        Rectangle()
                                            .fill(CyberTheme.magenta.opacity(0.18))
                                            .frame(height: 1)
                                            .padding(.horizontal, 12)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else {
            PlaceholderCard(text: "// ĐANG TẢI THỐNG KÊ FRIGATE AI...")
        }
    }
}

// MARK: - Interactive Daily Distribution Chart (Tuần / Tháng)
struct InteractiveDailyDistributionChart: View {
    let days: [FrigateDailyStat]
    let accent: Color
    let title: String
    let trailing: String
    let showTopValues: Bool
    let onTapDate: (String) -> Void

    var body: some View {
        let maxVal = max(1, days.map(\.total).max() ?? 1)
        let count = days.count
        let barSpacing: CGFloat = count <= 10 ? 7 : 2.5

        CyberPanelCard(accent: accent, cut: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Spacer()
                    Text(trailing)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CyberChamferShape(cut: 5).fill(accent.opacity(0.16)))
                        .overlay(CyberChamferShape(cut: 5).stroke(accent.opacity(0.5), lineWidth: 0.9))
                        .foregroundStyle(accent)
                }

                HStack(alignment: .bottom, spacing: barSpacing) {
                    ForEach(Array(days.enumerated()), id: \.element.id) { idx, day in
                        let ratio = CGFloat(day.total) / CGFloat(maxVal)
                        let showAxisLabel = showTopValues || idx == 0 || idx == count - 1 || idx % 6 == 0
                        Button {
                            if day.total > 0 {
                                onTapDate(day.date)
                            }
                        } label: {
                            VStack(spacing: 3) {
                                if showTopValues {
                                    Text(day.total > 0 ? "\(day.total)" : "")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(CyberTheme.yellow)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                RoundedRectangle(cornerRadius: count <= 10 ? 3.5 : 2, style: .continuous)
                                    .fill(
                                        day.total > 0
                                            ? LinearGradient(
                                                colors: [accent, CyberTheme.magenta],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                            : LinearGradient(colors: [CyberTheme.muted.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                                    )
                                    .frame(height: max(4, ratio * 70))
                                    .shadow(color: day.total > 0 ? accent.opacity(0.35) : .clear, radius: 3)
                                if showAxisLabel {
                                    Text(formatCameraDayMonth(day.date))
                                        .font(.system(size: showTopValues ? 8.5 : 7.8, weight: .semibold, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(CyberTheme.muted)
                                        .lineLimit(1)
                                        .fixedSize()
                                } else {
                                    Text(" ")
                                        .font(.system(size: 7.8))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: showTopValues ? 106 : 92)
            }
        }
    }
}

struct StatCountBox: View {
    let title: String
    let value: String
    let sub: String
    let tint: Color

    var body: some View {
        CyberPanelCard(accent: tint, cut: 12, paddingH: 11, paddingV: 11) {
            VStack(alignment: .leading, spacing: 3) {
                Text("// \(title)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 23, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(CyberTheme.textPrimary)
                    .shadow(color: AppThemeManager.current.isLightBackdrop ? .clear : tint.opacity(0.45), radius: 6)
                Text(sub)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CyberTheme.muted)
            }
        }
    }
}

struct LiveCameraButton: View {
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CyberPanelCard(accent: tint, cut: 12, glow: true, paddingH: 12, paddingV: 11) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(tint)
                        .frame(width: 8, height: 8)
                        .shadow(color: tint, radius: 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(tint)
                    }
                    Spacer()
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(tint)
                        .shadow(color: tint.opacity(0.55), radius: 5)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct SnapshotCard: View {
    let snap: FrigateSnapshot
    let url: URL?
    var accent: Color = CyberTheme.cyan
    var showCameraBadge: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                CachedAsyncImage(url: url, contentMode: .fill) {
                    CyberTheme.bg
                        .overlay(ProgressView().controlSize(.small).tint(accent))
                }
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .clipped()

                VStack {
                    HStack(spacing: 4) {
                        if showCameraBadge {
                            Text(snap.isKho ? "KHO" : "SÂN")
                                .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(CyberChamferShape(cut: 4).fill(accent))
                                .foregroundStyle(cameraSelectedPillInk)
                        }
                        Spacer()
                        if let score = snap.score {
                            Text("\(score)%")
                                .font(.system(size: 10, weight: .black, design: .monospaced).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(CyberChamferShape(cut: 5).fill(Color.black.opacity(0.76)))
                                .overlay(CyberChamferShape(cut: 5).stroke(Color.yellow.opacity(0.85), lineWidth: 0.9))
                                .foregroundStyle(Color.yellow)
                        }
                    }
                    Spacer()
                    if snap.hasClip == true {
                        HStack {
                            Spacer()
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 7.5))
                                Text("CLIP")
                                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.76))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(accent.opacity(0.85), lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                .padding(6)
            }

            HStack {
                Text(formatCameraClock(snap.startTime))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(CyberTheme.softText)
                Spacer()
                if snap.hasClip == true {
                    Image(systemName: "play.circle.fill")
                        .font(.caption)
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 8)
        }
        .background(CyberTheme.cardBg.opacity(0.96))
        .clipShape(CyberChamferShape(cut: 11))
        .overlay(CyberChamferShape(cut: 11).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.45) : CyberTheme.cardBorder, lineWidth: 1.0))
    }
}

struct LivePlayerSheet: View {
    let title: String
    let streamURL: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    private func startPlayback() {
        player?.pause()
        player = nil
        guard let streamURL else { return }
        let p = AVPlayer(url: streamURL)
        p.automaticallyWaitsToMinimizeStalling = true
        p.play()
        self.player = p
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        startPlayback()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(CyberTheme.cyan)
                            .frame(width: 34, height: 34)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.cyan.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tải lại luồng")

                    VStack(alignment: .leading, spacing: 1) {
                        Text("// LIVE.FEED · H.264")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.magenta)
                        Text(title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(CyberTheme.headerInk)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Text("ĐÓNG ✕")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                            .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                ZStack {
                    Color.black
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        VStack(spacing: 10) {
                            ProgressView().tint(CyberTheme.cyan)
                            Text("// ĐANG KẾT NỐI LUỒNG HD...")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyan)
                        }
                    }
                }
                .clipShape(CyberChamferShape(cut: 14))
                .overlay(CyberChamferShape(cut: 14).stroke(CyberTheme.cyan.opacity(0.6), lineWidth: 1.2))
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .onAppear { startPlayback() }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

struct EventDetailSheet: View {
    let snap: FrigateSnapshot
    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @State private var currentSnap: FrigateSnapshot
    @State private var mode: Int = 0
    @State private var player: AVPlayer?

    // Paginated previous events strictly bounded by oldest saved video date
    @State private var prevEvents: [FrigateSnapshot] = []
    @State private var isLoadingPrev: Bool = false
    @State private var hasMorePrev: Bool = true
    @State private var nextBeforeCursor: Double? = nil
    @State private var earliestDateStr: String? = nil

    private let twoColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    init(snap: FrigateSnapshot) {
        self.snap = snap
        _currentSnap = State(initialValue: snap)
    }

    var body: some View {
        let camAccent = currentSnap.isKho ? CyberTheme.cyan : CyberTheme.magenta

        ZStack {
            SolarCyberBackdrop()

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 12) {
                        // Top anchor for smooth scroll-to-top when switching events
                        Color.clear
                            .frame(height: 1)
                            .id("event_top")

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("// FRIGATE.EVENT · LOG")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.magenta)
                                Text(currentSnap.displayCam)
                                    .font(.system(size: 18, weight: .black))
                                    .foregroundStyle(CyberTheme.headerInk)
                            }
                            Spacer()
                            Button {
                                dismiss()
                            } label: {
                                Text("ĐÓNG ✕")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(CyberTheme.yellow)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                                    .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                        CyberSegmentedBar(
                            options: [(0, "VIDEO SỰ KIỆN"), (1, "ẢNH HD"), (2, "TRỰC TIẾP")],
                            selection: $mode,
                            accent: CyberTheme.cyan
                        )
                        .padding(.horizontal, 16)

                        Group {
                            if mode == 1 {
                                CachedAsyncImage(url: store.snapshotURL(for: currentSnap.id, full: true), contentMode: .fit) {
                                    ProgressView().tint(CyberTheme.cyan)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 235)
                                .background(Color.black)
                                .clipShape(CyberChamferShape(cut: 12))
                                .overlay(CyberChamferShape(cut: 12).stroke(CyberTheme.cyan.opacity(0.55), lineWidth: 1.1))
                                .padding(.horizontal, 16)
                            } else if let player {
                                VideoPlayer(player: player)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 235)
                                    .clipShape(CyberChamferShape(cut: 12))
                                    .overlay(CyberChamferShape(cut: 12).stroke(CyberTheme.cyan.opacity(0.55), lineWidth: 1.1))
                                    .padding(.horizontal, 16)
                            } else {
                                CyberPanelCard(accent: CyberTheme.cyan, cut: 12) {
                                    HStack {
                                        Spacer()
                                        VStack(spacing: 8) {
                                            ProgressView().tint(CyberTheme.cyan)
                                            Text("// ĐANG TẢI VIDEO...")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .foregroundStyle(CyberTheme.cyan)
                                        }
                                        Spacer()
                                    }
                                    .frame(height: 200)
                                }
                                .padding(.horizontal, 16)
                            }
                        }

                        CyberPanelCard(accent: CyberTheme.magenta, cut: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(currentSnap.displayCam, systemImage: "video.fill")
                                        .foregroundStyle(CyberTheme.cyan)
                                    Spacer()
                                    Text(HubFormat.snapTime(currentSnap.startTime))
                                        .foregroundStyle(CyberTheme.yellow)
                                }
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced).monospacedDigit())
                                if let score = currentSnap.score {
                                    Text("// ĐỘ TIN CẬY NHẬN DIỆN NGƯỜI: \(score)%")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.green)
                                }
                            }
                        }
                        .padding(.horizontal, 16)

                        // Previous Events Section (2-column grid + automatic infinite scroll)
                        VStack(alignment: .leading, spacing: 10) {
                            CyberSectionHeader(
                                title: "// SỰ KIỆN TRƯỚC ĐÓ",
                                trailing: prevEvents.isEmpty ? nil : "\(prevEvents.count) SỰ KIỆN",
                                accent: camAccent
                            )

                            if prevEvents.isEmpty && isLoadingPrev {
                                HStack {
                                    Spacer()
                                    ProgressView().tint(camAccent)
                                    Text("// ĐANG TẢI SỰ KIỆN TRƯỚC ĐÓ...")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.muted)
                                    Spacer()
                                }
                                .padding(.vertical, 22)
                            } else if prevEvents.isEmpty && !hasMorePrev {
                                Text("Không còn sự kiện nào trước thời điểm này.")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CyberTheme.muted)
                                    .padding(.vertical, 12)
                            } else {
                                LazyVGrid(columns: twoColumns, spacing: 10) {
                                    ForEach(Array(prevEvents.enumerated()), id: \.element.id) { idx, item in
                                        Button {
                                            store.hapticImpact(.light)
                                            currentSnap = item
                                            mode = (item.hasClip == false) ? 1 : 0
                                            withAnimation(.easeOut(duration: 0.22)) {
                                                proxy.scrollTo("event_top", anchor: .top)
                                            }
                                            loadMedia()
                                            Task { await resetAndLoadPrevious() }
                                        } label: {
                                            PreviousEventCard(
                                                snap: item,
                                                url: store.snapshotURL(for: item.id),
                                                accent: camAccent
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .onAppear {
                                            // Trigger infinite scroll when user nears the bottom (last 2 items)
                                            if idx >= prevEvents.count - 2 && hasMorePrev && !isLoadingPrev {
                                                Task { await loadMorePrevious() }
                                            }
                                        }
                                    }
                                }

                                if hasMorePrev {
                                    HStack(spacing: 8) {
                                        Spacer()
                                        ProgressView().controlSize(.small).tint(camAccent)
                                        Text("// ĐANG TẢI THÊM...")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                        Spacer()
                                    }
                                    .padding(.vertical, 10)
                                    .onAppear {
                                        if !isLoadingPrev {
                                            Task { await loadMorePrevious() }
                                        }
                                    }
                                } else if let ed = earliestDateStr, !ed.isEmpty {
                                    HStack {
                                        Spacer()
                                        Text("ĐÃ ĐẾN NGÀY LƯU CŨ NHẤT · \(formatCameraDayMonth(ed))")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                        Spacer()
                                    }
                                    .padding(.vertical, 8)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 26)
                    }
                }
            }

            CyberScanlines(opacity: 0.10)
        }
        .onAppear {
            if currentSnap.hasClip == false { mode = 1 }
            loadMedia()
            Task { await resetAndLoadPrevious() }
        }
        .onChange(of: mode) { _ in loadMedia() }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    private func loadMedia() {
        player?.pause()
        player = nil
        if mode == 0 && currentSnap.hasClip == false {
            mode = 1
            return
        }
        if mode == 0, let url = store.clipURL(for: currentSnap.id) {
            let p = AVPlayer(url: url)
            p.play()
            player = p
        } else if mode == 2, let url = store.hlsStreamURL(for: currentSnap.camera) {
            let p = AVPlayer(url: url)
            p.play()
            player = p
        }
    }

    private func resetAndLoadPrevious() async {
        prevEvents = []
        hasMorePrev = true
        nextBeforeCursor = (currentSnap.startTime ?? Date().timeIntervalSince1970) - 0.5
        await loadMorePrevious()
    }

    private func loadMorePrevious() async {
        guard hasMorePrev, !isLoadingPrev, let cursor = nextBeforeCursor else { return }
        isLoadingPrev = true
        defer { isLoadingPrev = false }
        let expectedId = currentSnap.id
        guard let page = await store.fetchEventsBefore(camera: currentSnap.camera, before: cursor, limit: 16),
              currentSnap.id == expectedId else {
            return
        }
        if let ed = page.earliestDate, !ed.isEmpty {
            earliestDateStr = ed
        }
        let existingIds = Set(prevEvents.map(\.id))
        let fresh = (page.events ?? []).filter { $0.id != currentSnap.id && !existingIds.contains($0.id) }
        prevEvents.append(contentsOf: fresh)
        if let lastTime = fresh.last?.startTime {
            nextBeforeCursor = lastTime - 0.5
        } else if let nb = page.nextBefore, nb < cursor {
            nextBeforeCursor = nb - 0.5
        } else {
            hasMorePrev = false
            return
        }
        hasMorePrev = (page.hasMore ?? false) && !fresh.isEmpty
    }
}

// MARK: - Previous Event Card (2-column grid with HH:mm • dd/MM)
struct PreviousEventCard: View {
    let snap: FrigateSnapshot
    let url: URL?
    var accent: Color = CyberTheme.cyan

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                CachedAsyncImage(url: url, contentMode: .fill) {
                    CyberTheme.bg
                        .overlay(ProgressView().controlSize(.small).tint(accent))
                }
                .frame(height: 102)
                .frame(maxWidth: .infinity)
                .clipped()

                if let score = snap.score {
                    Text("\(score)%")
                        .font(.system(size: 9.5, weight: .black, design: .monospaced).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(CyberChamferShape(cut: 5).fill(Color.black.opacity(0.76)))
                        .overlay(CyberChamferShape(cut: 5).stroke(Color.yellow.opacity(0.85), lineWidth: 0.9))
                        .foregroundStyle(Color.yellow)
                        .padding(6)
                }
            }

            HStack(spacing: 4) {
                Text(HubFormat.snapTime(snap.startTime))
                    .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(CyberTheme.softText)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if snap.hasClip == true {
                    Image(systemName: "film")
                        .font(.caption2)
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 7)
        }
        .background(CyberTheme.cardBg.opacity(0.96))
        .clipShape(CyberChamferShape(cut: 11))
        .overlay(CyberChamferShape(cut: 11).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.45) : CyberTheme.cardBorder, lineWidth: 1.0))
    }
}

// MARK: - 2-Column Latest Event Snapshot Card (taps open EventDetailSheet, not Live Stream)
struct LatestSnapshotTile: View {
    let title: String
    let accent: Color
    let snapshotURL: URL?
    let latestEvent: FrigateSnapshot?
    let onOpenEvent: (FrigateSnapshot) -> Void

    var body: some View {
        Button {
            if let ev = latestEvent {
                onOpenEvent(ev)
            }
        } label: {
            CyberPanelCard(accent: accent, cut: 12, paddingH: 0, paddingV: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 7, height: 7)
                            .shadow(color: accent, radius: 4)
                        Text(title)
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let score = latestEvent?.score {
                            Text("\(score)%")
                                .font(.system(size: 9.5, weight: .black, design: .monospaced).monospacedDigit())
                                .foregroundStyle(CyberTheme.yellow)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)

                    ZStack(alignment: .bottomTrailing) {
                        if let url = snapshotURL {
                            CachedAsyncImage(url: url, contentMode: .fill) {
                                CyberTheme.bg
                                    .overlay(ProgressView().controlSize(.small).tint(accent))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 112)
                            .clipped()
                        } else {
                            CyberTheme.bg
                                .frame(maxWidth: .infinity)
                                .frame(height: 112)
                                .overlay(
                                    VStack(spacing: 4) {
                                        Image(systemName: "photo")
                                            .font(.callout)
                                            .foregroundStyle(CyberTheme.muted.opacity(0.6))
                                        Text("CHƯA CÓ ẢNH")
                                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CyberTheme.muted)
                                    }
                                )
                        }

                        if latestEvent?.hasClip == true {
                            HStack(spacing: 3) {
                                Image(systemName: "film.fill")
                                    .font(.system(size: 7.5))
                                Text("CLIP")
                                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.76))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(accent.opacity(0.85), lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .padding(6)
                        }
                    }

                    if let ev = latestEvent {
                        HStack(spacing: 4) {
                            Image(systemName: "figure.walk")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(accent)
                            Text(HubFormat.snapTime(ev.startTime))
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(CyberTheme.yellow)
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent.opacity(0.8))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                    } else {
                        HStack {
                            Text("CHƯA CÓ SỰ KIỆN")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)
                            Spacer()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(latestEvent == nil)
    }
}
