import SwiftUI
import AVFoundation
import UIKit

// MARK: - Zoom Scale Presets for DS cam Timeline
enum TimelineZoomScale: Double, CaseIterable, Identifiable {
    case min30 = 1800
    case hour1 = 3600
    case hour3 = 10800
    case hour6 = 21600
    case hour24 = 86400

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .min30: return "30p"
        case .hour1: return "1g"
        case .hour3: return "3g"
        case .hour6: return "6g"
        case .hour24: return "24g"
        }
    }

    var next: TimelineZoomScale {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .hour3 }
        return all[(idx + 1) % all.count]
    }
}

struct MergedRecordingBlock: Identifiable {
    var id: Double { s }
    let s: Double
    let e: Double
}

private struct VODChunkEntry {
    let seg: FrigatePlaybackSegment
    let vodStart: Double
    let vodEnd: Double
}

// MARK: - Unified Live + VOD Playback Engine (Synology DS cam Style)
@MainActor
final class CameraPlaybackEngine: ObservableObject {
    @Published var camera: String
    @Published var isLive: Bool = true
    @Published var isPaused: Bool = false
    @Published var isMuted: Bool = false
    @Published var isLoadingDay: Bool = false
    @Published var isBuffering: Bool = false
    @Published var statusBanner: String? = nil

    @Published var selectedDate: String = ""
    @Published var todayDate: String = ""
    @Published var availableDates: [String] = []
    @Published var dayStart: Double = 0
    @Published var dayEnd: Double = 0

    @Published var segments: [FrigatePlaybackSegment] = []
    @Published var mergedBlocks: [MergedRecordingBlock] = []
    @Published var events: [FrigatePlaybackEvent] = []

    @Published var cursorEpoch: Double = Date().timeIntervalSince1970
    @Published var playbackSpeed: Double = 1.0
    @Published var isScrubbing: Bool = false
    @Published var isAspectFill: Bool = false

    let player = AVPlayer()

    private weak var store: HubStore?
    private var hasAttached: Bool = false
    private var timeObserverToken: Any?
    private var statusObservation: NSKeyValueObservation?
    private var bufferEmptyObservation: NSKeyValueObservation?
    private var keepUpObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    private var liveClockTask: Task<Void, Never>?
    private var trickPlayTask: Task<Void, Never>?
    private var bannerClearTask: Task<Void, Never>?
    private var loadDayTask: Task<Void, Never>?

    // Active VOD chunk window mapping
    private var activeChunkCamera: String = ""
    private var activeChunkEntries: [VODChunkEntry] = []
    private var activeChunkFirstWall: Double = 0
    private var activeChunkLastWall: Double = 0
    private var isChunkReloading: Bool = false

    private static let vnTZ = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = vnTZ
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(camera: String) {
        self.camera = camera
        let now = Date()
        let today = Self.ymdFormatter.string(from: now)
        self.todayDate = today
        self.selectedDate = today
        self.cursorEpoch = now.timeIntervalSince1970
        let bounds = Self.dayBounds(for: today)
        self.dayStart = bounds.start
        self.dayEnd = bounds.end
        self.player.automaticallyWaitsToMinimizeStalling = true
        self.player.actionAtItemEnd = .pause
    }

    var cameraTitle: String {
        camera == "cam_b852504c" ? "Cam Kho" : "Cam Sân"
    }

    var cameraAccent: Color {
        camera == "cam_b852504c" ? CyberTheme.cyan : CyberTheme.magenta
    }

    var isViewingToday: Bool {
        selectedDate == todayDate || selectedDate.isEmpty
    }

    var maxNavigableEpoch: Double {
        let now = Date().timeIntervalSince1970
        return isViewingToday ? min(dayEnd, now) : dayEnd
    }

    var canGoPrevDate: Bool {
        guard let idx = availableDates.firstIndex(of: selectedDate) else { return false }
        return idx + 1 < availableDates.count
    }

    var canGoNextDate: Bool {
        guard let idx = availableDates.firstIndex(of: selectedDate) else { return false }
        return idx > 0
    }

    var speedBadgeText: String? {
        guard !isLive else { return nil }
        if playbackSpeed == 1.0 { return nil }
        if playbackSpeed < 0 {
            return "\(Int(playbackSpeed))x"
        }
        return "\(Int(playbackSpeed))x"
    }

    func attach(store: HubStore) {
        self.store = store
        guard !hasAttached else { return }
        hasAttached = true
        installTimeObserver()
        startLiveStream()
        startLiveClockLoop()
        Task { await loadDay(date: nil, autoJumpIfPastDay: false) }
    }

    func teardown() {
        hasAttached = false
        liveClockTask?.cancel()
        trickPlayTask?.cancel()
        bannerClearTask?.cancel()
        loadDayTask?.cancel()
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        clearItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Camera & Date Switching

    func switchCamera(to newCamera: String) {
        guard newCamera != camera else { return }
        store?.hapticImpact(.light)
        let wasLive = isLive
        let prevEpoch = cursorEpoch
        let prevDate = selectedDate
        stopTrickPlay()
        clearChunkState()
        camera = newCamera

        if wasLive {
            startLiveStream()
            Task { await loadDay(date: nil, autoJumpIfPastDay: false) }
        } else {
            Task {
                await loadDay(date: prevDate, autoJumpIfPastDay: false)
                seekOrPlay(at: prevEpoch, speed: 1.0)
            }
        }
    }

    func selectDate(_ ymd: String) {
        guard !ymd.isEmpty else { return }
        store?.hapticImpact(.light)
        stopTrickPlay()
        clearChunkState()

        if ymd == todayDate {
            Task {
                await loadDay(date: ymd, autoJumpIfPastDay: false)
                startLiveStream()
            }
        } else {
            Task {
                await loadDay(date: ymd, autoJumpIfPastDay: true)
            }
        }
    }

    func goPrevDate() {
        guard let idx = availableDates.firstIndex(of: selectedDate), idx + 1 < availableDates.count else { return }
        selectDate(availableDates[idx + 1])
    }

    func goNextDate() {
        guard let idx = availableDates.firstIndex(of: selectedDate), idx > 0 else { return }
        selectDate(availableDates[idx - 1])
    }

    func reloadCurrent() {
        store?.hapticImpact(.light)
        if isLive {
            startLiveStream()
            Task { await loadDay(date: todayDate, autoJumpIfPastDay: false) }
        } else {
            let target = cursorEpoch
            let spd = playbackSpeed
            clearChunkState()
            seekOrPlay(at: target, speed: spd)
        }
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
        store?.hapticImpact(.light)
    }

    // MARK: - Live Mode

    func startLiveStream() {
        stopTrickPlay()
        clearChunkState()
        isLive = true
        isPaused = false
        playbackSpeed = 1.0
        cursorEpoch = Date().timeIntervalSince1970

        guard let url = store?.hlsStreamURL(for: camera) else {
            showBanner("Không lấy được luồng trực tiếp")
            return
        }
        replacePlayerItem(url: url, autoPlay: true, initialSeek: nil, rate: 1.0)
        if !isViewingToday && !todayDate.isEmpty {
            Task { await loadDay(date: todayDate, autoJumpIfPastDay: false) }
        }
    }

    // MARK: - Load 24h Segments & Events

    func loadDay(date: String?, autoJumpIfPastDay: Bool) async {
        guard let store else { return }
        let reqCam = camera
        isLoadingDay = true
        defer { isLoadingDay = false }

        guard let res = await store.fetchPlaybackDay(camera: reqCam, date: date) else {
            showBanner("Không tải được dữ liệu timeline")
            return
        }
        guard reqCam == camera else { return }

        if let t = res.today, !t.isEmpty { todayDate = t }
        if let d = res.date, !d.isEmpty { selectedDate = d }
        if let dates = res.availableDates, !dates.isEmpty { availableDates = dates }
        if let ds = res.dayStart, let de = res.dayEnd, de > ds {
            dayStart = ds
            dayEnd = de
        } else {
            let b = Self.dayBounds(for: selectedDate)
            dayStart = b.start
            dayEnd = b.end
        }

        let segs = (res.segments ?? []).sorted { $0.s < $1.s }
        let evs = (res.events ?? []).sorted { $0.s < $1.s }
        segments = segs
        events = evs
        mergedBlocks = Self.buildMergedBlocks(from: segs)

        if autoJumpIfPastDay {
            if let firstEv = evs.first {
                seekOrPlay(at: max(dayStart, firstEv.s - 2.0), speed: 1.0)
            } else if let firstSeg = segs.first {
                seekOrPlay(at: firstSeg.s, speed: 1.0)
            } else {
                isLive = false
                isPaused = true
                cursorEpoch = dayStart + 43200
                player.pause()
                showBanner("Không có bản ghi ngày \(formatShortYMD(selectedDate))")
            }
        }
    }

    // MARK: - Scrubbing & Seeking

    func beginScrub() {
        isScrubbing = true
        stopTrickPlay()
    }

    func updateScrub(epoch: Double) {
        let clamped = min(max(epoch, dayStart), maxNavigableEpoch)
        cursorEpoch = clamped
    }

    func commitScrub(to epoch: Double) {
        isScrubbing = false
        let now = Date().timeIntervalSince1970
        if isViewingToday && epoch >= now - 15 {
            startLiveStream()
            return
        }
        seekOrPlay(at: epoch, speed: 1.0)
    }

    func jumpToEvent(_ ev: FrigatePlaybackEvent) {
        store?.hapticImpact(.light)
        let target = max(dayStart, ev.s - 2.0)
        seekOrPlay(at: target, speed: 1.0)
    }

    // MARK: - Transport Controls (DS cam)

    func tapPlayPause() {
        store?.hapticImpact(.light)
        if isLive {
            if isPaused {
                isPaused = false
                player.play()
            } else {
                isPaused = true
                player.pause()
            }
            return
        }
        if playbackSpeed != 1.0 {
            playbackSpeed = 1.0
            stopTrickPlay()
            isPaused = false
            seekOrPlay(at: cursorEpoch, speed: 1.0)
            return
        }
        if isPaused {
            isPaused = false
            player.rate = 1.0
        } else {
            isPaused = true
            player.pause()
        }
    }

    func tapFastForward() {
        store?.hapticImpact(.light)
        if isLive {
            showBanner("Đang xem trực tiếp")
            return
        }
        let nextSpeed: Double
        if playbackSpeed < 0 {
            nextSpeed = 1.0
        } else if playbackSpeed < 2 {
            nextSpeed = 2.0
        } else if playbackSpeed < 4 {
            nextSpeed = 4.0
        } else if playbackSpeed < 8 {
            nextSpeed = 8.0
        } else if playbackSpeed < 16 {
            nextSpeed = 16.0
        } else {
            nextSpeed = 2.0
        }
        applyPlaybackSpeed(nextSpeed)
    }

    func tapRewind() {
        store?.hapticImpact(.light)
        if isLive {
            let startBack = max(dayStart, Date().timeIntervalSince1970 - 12.0)
            seekOrPlay(at: startBack, speed: -2.0)
            return
        }
        let nextSpeed: Double
        if playbackSpeed > 8 {
            nextSpeed = 8.0
        } else if playbackSpeed > 4 {
            nextSpeed = 4.0
        } else if playbackSpeed > 2 {
            nextSpeed = 2.0
        } else if playbackSpeed > 1 {
            nextSpeed = 1.0
        } else if playbackSpeed >= 0 {
            nextSpeed = -2.0
        } else if playbackSpeed > -4 {
            nextSpeed = -4.0
        } else if playbackSpeed > -8 {
            nextSpeed = -8.0
        } else {
            nextSpeed = -2.0
        }
        applyPlaybackSpeed(nextSpeed)
    }

    func jumpToPreviousEvent() {
        store?.hapticImpact(.light)
        stopTrickPlay()
        let refTime = isLive ? Date().timeIntervalSince1970 : (cursorEpoch - 3.5)
        if let prev = events.last(where: { $0.s < refTime }) {
            seekOrPlay(at: max(dayStart, prev.s - 2.0), speed: 1.0)
            return
        }
        // Try previous recorded day
        if let idx = availableDates.firstIndex(of: selectedDate), idx + 1 < availableDates.count {
            let prevDate = availableDates[idx + 1]
            showBanner("Chuyển sang \(formatShortYMD(prevDate))")
            Task {
                await loadDay(date: prevDate, autoJumpIfPastDay: false)
                if let lastEv = events.last {
                    seekOrPlay(at: max(dayStart, lastEv.s - 2.0), speed: 1.0)
                } else if let lastSeg = segments.last {
                    seekOrPlay(at: max(dayStart, lastSeg.e - 15.0), speed: 1.0)
                }
            }
        } else {
            showBanner("Đã đến sự kiện cũ nhất")
        }
    }

    func jumpToNextEvent() {
        store?.hapticImpact(.light)
        stopTrickPlay()
        if isLive {
            showBanner("Đang xem trực tiếp")
            return
        }
        let refTime = cursorEpoch + 3.5
        if let next = events.first(where: { $0.s > refTime }) {
            seekOrPlay(at: max(dayStart, next.s - 2.0), speed: 1.0)
            return
        }
        // Try newer recorded day
        if let idx = availableDates.firstIndex(of: selectedDate), idx > 0 {
            let nextDate = availableDates[idx - 1]
            showBanner("Chuyển sang \(formatShortYMD(nextDate))")
            Task {
                await loadDay(date: nextDate, autoJumpIfPastDay: false)
                if let firstEv = events.first {
                    seekOrPlay(at: max(dayStart, firstEv.s - 2.0), speed: 1.0)
                } else if nextDate == todayDate {
                    startLiveStream()
                } else if let firstSeg = segments.first {
                    seekOrPlay(at: firstSeg.s, speed: 1.0)
                }
            }
        } else if isViewingToday {
            startLiveStream()
            showBanner("Về trực tiếp")
        } else {
            showBanner("Không còn sự kiện mới hơn")
        }
    }

    // MARK: - Core VOD Seek & Chunk Loader

    func seekOrPlay(at requestedEpoch: Double, speed: Double) {
        guard !segments.isEmpty else {
            isLive = false
            isPaused = true
            cursorEpoch = min(max(requestedEpoch, dayStart), maxNavigableEpoch)
            player.pause()
            showBanner("Không có bản ghi")
            return
        }

        let targetSeg: FrigatePlaybackSegment
        let resolvedEpoch: Double
        if let containing = segments.first(where: { $0.s <= requestedEpoch && requestedEpoch <= $0.e }) {
            targetSeg = containing
            resolvedEpoch = requestedEpoch
        } else if speed < 0, let before = segments.last(where: { $0.e <= requestedEpoch }) {
            targetSeg = before
            resolvedEpoch = max(before.s, before.e - 1.0)
        } else if let after = segments.first(where: { $0.s >= requestedEpoch }) {
            targetSeg = after
            resolvedEpoch = after.s
            if after.s - requestedEpoch > 15 {
                showBanner("Nhảy tới bản ghi \(formatClock(after.s))")
            }
        } else if let lastSeg = segments.last {
            targetSeg = lastSeg
            resolvedEpoch = max(lastSeg.s, lastSeg.e - 5.0)
            showBanner("Đoạn ghi cuối \(formatClock(resolvedEpoch))")
        } else {
            return
        }

        isLive = false
        isPaused = false
        playbackSpeed = speed
        cursorEpoch = resolvedEpoch

        // Fast path: already loaded VOD chunk covers resolvedEpoch
        if activeChunkCamera == camera,
           !activeChunkEntries.isEmpty,
           resolvedEpoch >= activeChunkFirstWall,
           resolvedEpoch <= activeChunkLastWall - 1.5,
           let vodSec = mapWallToVod(resolvedEpoch) {
            let cm = CMTime(seconds: vodSec, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.applyPlaybackSpeed(speed, alreadySeeking: true)
                }
            }
            return
        }

        // Load a new bounded VOD chunk (max 200 segments / ~35 min so Frigate VOD never hits 503)
        openVODChunk(around: targetSeg, targetEpoch: resolvedEpoch, speed: speed)
    }

    private func openVODChunk(around targetSeg: FrigatePlaybackSegment, targetEpoch: Double, speed: Double) {
        guard let store else { return }
        guard let targetIdx = segments.firstIndex(where: { $0.s == targetSeg.s }) else { return }

        // Look back up to 25 segments (~4 min) and forward up to 175 segments (~30 min)
        let startIdx = max(0, targetIdx - 25)
        let endIdx = min(segments.count - 1, startIdx + 195)
        let slice = Array(segments[startIdx...endIdx])
        guard let first = slice.first, let last = slice.last else { return }

        let chunkStartInt = Int(floor(first.s))
        let chunkEndInt = Int(ceil(last.e))
        guard chunkEndInt > chunkStartInt,
              let url = store.vodStreamURL(camera: camera, start: chunkStartInt, end: chunkEndInt) else {
            showBanner("Lỗi tạo luồng xem lại")
            return
        }

        var entries: [VODChunkEntry] = []
        entries.reserveCapacity(slice.count)
        var acc: Double = 0
        for seg in slice {
            let d = max(0.1, seg.d)
            entries.append(VODChunkEntry(seg: seg, vodStart: acc, vodEnd: acc + d))
            acc += d
        }

        activeChunkCamera = camera
        activeChunkEntries = entries
        activeChunkFirstWall = first.s
        activeChunkLastWall = last.e
        isChunkReloading = true

        let initialVod = mapWallToVod(targetEpoch) ?? 0
        let nativeRate: Float = (speed == 1.0 || speed == 2.0) ? Float(speed) : 0.0
        replacePlayerItem(url: url, autoPlay: nativeRate > 0, initialSeek: initialVod, rate: nativeRate)

        if speed < 0 || speed > 2.0 {
            startTrickPlay(speed: speed)
        } else {
            stopTrickPlay()
        }
    }

    private func applyPlaybackSpeed(_ speed: Double, alreadySeeking: Bool = false) {
        playbackSpeed = speed
        isPaused = false
        if speed == 1.0 || speed == 2.0 {
            stopTrickPlay()
            player.rate = Float(speed)
        } else {
            player.pause()
            if !alreadySeeking {
                startTrickPlay(speed: speed)
            } else if trickPlayTask == nil {
                startTrickPlay(speed: speed)
            }
        }
    }

    private func startTrickPlay(speed: Double) {
        stopTrickPlay()
        player.pause()
        trickPlayTask = Task { [weak self] in
            let intervalSec = 0.45
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(intervalSec * 1_000_000_000))
                guard let self, !Task.isCancelled else { break }
                if self.isLive || self.isPaused || self.isScrubbing { break }
                let spd = self.playbackSpeed
                if spd == 1.0 || spd == 2.0 { break }

                let step = spd * intervalSec
                let nextEpoch = self.stepAlongSegments(from: self.cursorEpoch, delta: step)

                if let nextEpoch {
                    let now = Date().timeIntervalSince1970
                    if spd > 0 && self.isViewingToday && nextEpoch >= now - 8 {
                        self.startLiveStream()
                        break
                    }
                    self.cursorEpoch = nextEpoch
                    if self.activeChunkCamera == self.camera,
                       nextEpoch >= self.activeChunkFirstWall,
                       nextEpoch <= self.activeChunkLastWall - 1.0,
                       let vodSec = self.mapWallToVod(nextEpoch) {
                        let cm = CMTime(seconds: vodSec, preferredTimescale: 600)
                        _ = await self.player.seek(to: cm, toleranceBefore: CMTime(seconds: 0.4, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.4, preferredTimescale: 600))
                    } else if let seg = self.findSegment(for: nextEpoch, backward: spd < 0) {
                        self.openVODChunk(around: seg, targetEpoch: nextEpoch, speed: spd)
                        break
                    }
                } else {
                    if spd > 0 && self.isViewingToday {
                        self.startLiveStream()
                    } else {
                        self.playbackSpeed = 1.0
                        self.isPaused = true
                        self.showBanner(spd < 0 ? "Đã đến đầu ngày" : "Đã đến cuối ngày")
                    }
                    break
                }
            }
        }
    }

    private func stopTrickPlay() {
        trickPlayTask?.cancel()
        trickPlayTask = nil
    }

    private func stepAlongSegments(from current: Double, delta: Double) -> Double? {
        guard !segments.isEmpty else { return nil }
        let candidate = current + delta
        if delta > 0 {
            if let containing = segments.first(where: { $0.s <= candidate && candidate <= $0.e }) {
                return candidate
            }
            if let nextSeg = segments.first(where: { $0.s > current }) {
                return nextSeg.s
            }
            return nil
        } else {
            if let containing = segments.last(where: { $0.s <= candidate && candidate <= $0.e }) {
                return candidate
            }
            if let prevSeg = segments.last(where: { $0.e < current }) {
                return max(prevSeg.s, prevSeg.e - 1.5)
            }
            return nil
        }
    }

    private func findSegment(for epoch: Double, backward: Bool) -> FrigatePlaybackSegment? {
        if let c = segments.first(where: { $0.s <= epoch && epoch <= $0.e }) { return c }
        if backward {
            return segments.last(where: { $0.e <= epoch }) ?? segments.first
        }
        return segments.first(where: { $0.s >= epoch }) ?? segments.last
    }

    // MARK: - Wall Clock <-> VOD Offset Mapping

    private func mapWallToVod(_ wall: Double) -> Double? {
        guard !activeChunkEntries.isEmpty else { return nil }
        for entry in activeChunkEntries {
            if wall <= entry.seg.s {
                return entry.vodStart
            }
            if wall <= entry.seg.e {
                return entry.vodStart + min(entry.seg.d, max(0, wall - entry.seg.s))
            }
        }
        return activeChunkEntries.last?.vodEnd
    }

    private func mapVodToWall(_ vodSec: Double) -> Double? {
        guard !activeChunkEntries.isEmpty else { return nil }
        for entry in activeChunkEntries {
            if vodSec <= entry.vodEnd {
                let offset = max(0, vodSec - entry.vodStart)
                return min(entry.seg.e, entry.seg.s + offset)
            }
        }
        return activeChunkEntries.last?.seg.e
    }

    // MARK: - AVPlayer Item Lifecycle

    private func replacePlayerItem(url: URL, autoPlay: Bool, initialSeek: Double?, rate: Float) {
        clearItemObservers()
        isBuffering = true
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = isLive ? 1.5 : 8.0
        player.isMuted = isMuted
        player.replaceCurrentItem(with: item)

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch it.status {
                case .readyToPlay:
                    self.isChunkReloading = false
                    if let seekSec = initialSeek, seekSec > 0.2 {
                        let cm = CMTime(seconds: seekSec, preferredTimescale: 600)
                        self.player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                self.isBuffering = false
                                if autoPlay && !self.isPaused {
                                    self.player.rate = max(1.0, rate)
                                }
                            }
                        }
                    } else {
                        self.isBuffering = false
                        if autoPlay && !self.isPaused {
                            self.player.rate = max(1.0, rate)
                        }
                    }
                case .failed:
                    self.isBuffering = false
                    self.isChunkReloading = false
                    self.showBanner(self.isLive ? "Mất kết nối luồng trực tiếp" : "Không phát được đoạn ghi này")
                default:
                    break
                }
            }
        }

        bufferEmptyObservation = item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] it, _ in
            Task { @MainActor [weak self] in
                if it.isPlaybackBufferEmpty {
                    self?.isBuffering = true
                }
            }
        }

        keepUpObservation = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] it, _ in
            Task { @MainActor [weak self] in
                if it.isPlaybackLikelyToKeepUp {
                    self?.isBuffering = false
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleChunkFinished()
            }
        }

        if autoPlay && initialSeek == nil {
            player.play()
        }
    }

    private func handleChunkFinished() {
        guard !isLive else { return }
        guard trickPlayTask == nil else { return }
        if let nextSeg = segments.first(where: { $0.s >= activeChunkLastWall - 0.5 && $0.s > activeChunkFirstWall }) {
            openVODChunk(around: nextSeg, targetEpoch: nextSeg.s, speed: playbackSpeed)
        } else if isViewingToday {
            startLiveStream()
        } else {
            isPaused = true
            showBanner("Hết bản ghi ngày \(formatShortYMD(selectedDate))")
        }
    }

    private func installTimeObserver() {
        guard timeObserverToken == nil else { return }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard !self.isLive, !self.isScrubbing, !self.isChunkReloading, self.trickPlayTask == nil else { return }
                let sec = cmTime.seconds
                guard sec.isFinite, sec >= 0 else { return }
                if let wall = self.mapVodToWall(sec) {
                    self.cursorEpoch = wall
                }
            }
        }
    }

    private func startLiveClockLoop() {
        liveClockTask?.cancel()
        liveClockTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { break }
                tick += 1
                if self.isLive && !self.isScrubbing {
                    self.cursorEpoch = Date().timeIntervalSince1970
                }
                if tick % 45 == 0 && self.isViewingToday && !self.isScrubbing {
                    await self.loadDay(date: self.todayDate, autoJumpIfPastDay: false)
                }
            }
        }
    }

    private func clearItemObservers() {
        statusObservation?.invalidate()
        statusObservation = nil
        bufferEmptyObservation?.invalidate()
        bufferEmptyObservation = nil
        keepUpObservation?.invalidate()
        keepUpObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func clearChunkState() {
        activeChunkCamera = ""
        activeChunkEntries = []
        activeChunkFirstWall = 0
        activeChunkLastWall = 0
        isChunkReloading = false
    }

    func showBanner(_ text: String) {
        statusBanner = text
        bannerClearTask?.cancel()
        bannerClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.statusBanner == text {
                self.statusBanner = nil
            }
        }
    }

    // MARK: - Formatting & Math Helpers

    static func dayBounds(for ymd: String) -> (start: Double, end: Double) {
        let dt = ymdFormatter.date(from: ymd) ?? Date()
        let start = dt.timeIntervalSince1970
        return (start, start + 86400)
    }

    static func buildMergedBlocks(from segments: [FrigatePlaybackSegment]) -> [MergedRecordingBlock] {
        guard !segments.isEmpty else { return [] }
        var result: [MergedRecordingBlock] = []
        var curS = segments[0].s
        var curE = segments[0].e
        for seg in segments.dropFirst() {
            if seg.s <= curE + 2.5 {
                curE = max(curE, seg.e)
            } else {
                result.append(MergedRecordingBlock(s: curS, e: curE))
                curS = seg.s
                curE = seg.e
            }
        }
        result.append(MergedRecordingBlock(s: curS, e: curE))
        return result
    }

    func formatClock(_ epoch: Double) -> String {
        let f = DateFormatter()
        f.timeZone = Self.vnTZ
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date(timeIntervalSince1970: epoch))
    }

    func formatShortYMD(_ ymd: String) -> String {
        if ymd == todayDate { return "Hôm nay" }
        let parts = ymd.split(separator: "-")
        if parts.count == 3 { return "\(parts[2])/\(parts[1])" }
        return ymd
    }
}

// MARK: - Native AVPlayerLayer Surface (Zero Chrome Conflict, Pinch-Zoom Ready)
struct CameraAVPlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let isAspectFill: Bool

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        let desired: AVLayerVideoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect
        if uiView.playerLayer.videoGravity != desired {
            uiView.playerLayer.videoGravity = desired
        }
    }

    final class PlayerLayerHostView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Synology DS cam Interactive Horizontal Ruler Timeline
struct DSCamTimelineRuler: View {
    let dayStart: Double
    let dayEnd: Double
    let maxEpoch: Double
    let isViewingToday: Bool
    let cursorEpoch: Double
    let mergedBlocks: [MergedRecordingBlock]
    let events: [FrigatePlaybackEvent]
    let visibleSpan: Double
    let accent: Color
    let onScrubBegan: () -> Void
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void
    let onZoomChanged: (Double) -> Void

    @State private var dragStartEpoch: Double? = nil
    @State private var pinchStartSpan: Double? = nil

    private static let vnTZ = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
    private static let tickFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = vnTZ
        f.dateFormat = "HH:mm"
        return f
    }()

    private var majorTickStep: Double {
        if visibleSpan <= 2000 { return 300 }      // 5 min
        if visibleSpan <= 4500 { return 600 }      // 10 min
        if visibleSpan <= 12000 { return 1800 }    // 30 min
        if visibleSpan <= 26000 { return 3600 }    // 1 hour
        return 10800                               // 3 hours
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = geo.size.height
            let leftEpoch = cursorEpoch - visibleSpan / 2.0
            let rightEpoch = cursorEpoch + visibleSpan / 2.0

            ZStack {
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let labelH: CGFloat = 22
                    let trackTop: CGFloat = labelH + 4
                    let trackH: CGFloat = max(24, h - trackTop - 8)

                    // Base track background
                    let trackRect = CGRect(x: 0, y: trackTop, width: w, height: trackH)
                    ctx.fill(Path(roundedRect: trackRect, cornerRadius: 6), with: .color(CyberTheme.bg.opacity(0.85)))

                    func xFor(_ epoch: Double) -> CGFloat {
                        CGFloat((epoch - leftEpoch) / visibleSpan) * w
                    }

                    // Out-of-day shading (before dayStart or after maxEpoch)
                    if leftEpoch < dayStart {
                        let xEnd = min(w, xFor(dayStart))
                        if xEnd > 0 {
                            ctx.fill(Path(CGRect(x: 0, y: trackTop, width: xEnd, height: trackH)), with: .color(CyberTheme.muted.opacity(0.16)))
                        }
                    }
                    if rightEpoch > maxEpoch {
                        let xStart = max(0, xFor(maxEpoch))
                        if xStart < w {
                            ctx.fill(Path(CGRect(x: xStart, y: trackTop, width: w - xStart, height: trackH)), with: .color(CyberTheme.muted.opacity(0.16)))
                        }
                    }

                    // Recorded video blocks (Green continuous bars)
                    let recColor = CyberTheme.green.opacity(0.68)
                    for blk in mergedBlocks {
                        if blk.e < leftEpoch { continue }
                        if blk.s > rightEpoch { break }
                        let x0 = max(0, xFor(blk.s))
                        let x1 = min(w, xFor(blk.e))
                        let bw = max(1.5, x1 - x0)
                        let r = CGRect(x: x0, y: trackTop + 5, width: bw, height: trackH - 10)
                        ctx.fill(Path(r), with: .color(recColor))
                    }

                    // AI Person event markers (Amber/Magenta bars overlaid cleanly)
                    let evColor = CyberTheme.yellow
                    for ev in events {
                        if ev.e < leftEpoch { continue }
                        if ev.s > rightEpoch { break }
                        let x0 = xFor(ev.s)
                        let x1 = xFor(ev.e)
                        let bw = max(4.0, x1 - x0)
                        let r = CGRect(x: x0, y: trackTop + 2, width: bw, height: trackH - 4)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(evColor))
                    }

                    // Time ticks & labels along top
                    let step = majorTickStep
                    let minorStep = step / 2.0
                    let firstMajor = floor(leftEpoch / step) * step

                    var t = firstMajor
                    while t <= rightEpoch + step {
                        if t >= dayStart && t <= dayEnd {
                            let x = xFor(t)
                            if x >= -24 && x <= w + 24 {
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: labelH - 4))
                                p.addLine(to: CGPoint(x: x, y: labelH + 4))
                                ctx.stroke(p, with: .color(CyberTheme.muted.opacity(0.65)), lineWidth: 1)

                                let lbl = Self.tickFormatter.string(from: Date(timeIntervalSince1970: t))
                                let txt = Text(lbl)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(CyberTheme.muted)
                                ctx.draw(txt, at: CGPoint(x: x, y: 9), anchor: .center)
                            }
                        }
                        let mid = t + minorStep
                        if mid >= dayStart && mid <= dayEnd {
                            let mx = xFor(mid)
                            if mx >= 0 && mx <= w {
                                var mp = Path()
                                mp.move(to: CGPoint(x: mx, y: labelH))
                                mp.addLine(to: CGPoint(x: mx, y: labelH + 3))
                                ctx.stroke(mp, with: .color(CyberTheme.muted.opacity(0.35)), lineWidth: 0.8)
                            }
                        }
                        t += step
                    }

                    // Live edge indicator line on today
                    if isViewingToday && maxEpoch >= leftEpoch && maxEpoch <= rightEpoch {
                        let lx = xFor(maxEpoch)
                        var lp = Path()
                        lp.move(to: CGPoint(x: lx, y: trackTop))
                        lp.addLine(to: CGPoint(x: lx, y: trackTop + trackH))
                        ctx.stroke(lp, with: .color(CyberTheme.green), lineWidth: 1.5)
                    }
                }

                // Fixed Center Playhead Needle (DS cam signature)
                VStack(spacing: 0) {
                    Circle()
                        .fill(CyberTheme.red)
                        .frame(width: 8, height: 8)
                    Rectangle()
                        .fill(CyberTheme.red)
                        .frame(width: 2)
                }
                .frame(height: height - 4)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if dragStartEpoch == nil {
                            dragStartEpoch = cursorEpoch
                            onScrubBegan()
                        }
                        let base = dragStartEpoch ?? cursorEpoch
                        let deltaSec = -Double(value.translation.width / width) * visibleSpan
                        onScrubChanged(base + deltaSec)
                    }
                    .onEnded { value in
                        let base = dragStartEpoch ?? cursorEpoch
                        let deltaSec = -Double(value.translation.width / width) * visibleSpan
                        let finalEpoch = min(max(base + deltaSec, dayStart), maxEpoch)
                        dragStartEpoch = nil
                        onScrubEnded(finalEpoch)
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { scale in
                        if pinchStartSpan == nil {
                            pinchStartSpan = visibleSpan
                        }
                        let base = pinchStartSpan ?? visibleSpan
                        let nextSpan = min(86400, max(900, base / Double(scale)))
                        onZoomChanged(nextSpan)
                    }
                    .onEnded { _ in
                        pinchStartSpan = nil
                    }
            )
        }
        .frame(height: 82)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(CyberTheme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(accent.opacity(0.45), lineWidth: 1)
        )
    }
}

// MARK: - Main Unified Live + Timeline Playback Sheet
struct LivePlayerSheet: View {
    let initialCamera: String
    let title: String

    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var engine: CameraPlaybackEngine
    @State private var zoomScale: TimelineZoomScale = .hour3
    @State private var customVisibleSpan: Double = TimelineZoomScale.hour3.rawValue
    @State private var showDateStrip: Bool = false
    @State private var videoZoom: CGFloat = 1.0
    @State private var lastVideoZoom: CGFloat = 1.0

    init(camera: String, title: String) {
        self.initialCamera = camera
        self.title = title
        _engine = StateObject(wrappedValue: CameraPlaybackEngine(camera: camera))
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 10) {
                topHeaderBar
                videoViewport
                dateAndClockRow
                if showDateStrip {
                    datePickerStrip
                }
                timelineSection
                transportBar
                eventStripSection
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .onAppear {
            engine.attach(store: store)
        }
        .onDisappear {
            engine.teardown()
        }
    }

    // MARK: - Top Header Bar

    private var topHeaderBar: some View {
        HStack(spacing: 8) {
            Button {
                engine.reloadCurrent()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(CyberTheme.cyan)
                    .frame(width: 34, height: 34)
                    .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.cyan.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Quick camera switcher (SÂN | KHO)
            HStack(spacing: 4) {
                camSwitchPill(id: "cam_a010b0ac", label: "SÂN", accent: CyberTheme.magenta)
                camSwitchPill(id: "cam_b852504c", label: "KHO", accent: CyberTheme.cyan)
            }
            .padding(3)
            .background(CyberTheme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(CyberTheme.cardBorder, lineWidth: 1))

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("ĐÓNG ✕")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.yellow)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(CyberChamferShape(cut: 8).fill(CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 8).stroke(CyberTheme.yellow.opacity(0.65), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func camSwitchPill(id: String, label: String, accent: Color) -> some View {
        let active = engine.camera == id
        Button {
            videoZoom = 1.0
            lastVideoZoom = 1.0
            engine.switchCamera(to: id)
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .foregroundStyle(active ? Color.white : CyberTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? accent : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Unified Video Viewport

    private var videoViewport: some View {
        ZStack {
            Color.black

            CameraAVPlayerSurface(player: engine.player, isAspectFill: engine.isAspectFill)
                .scaleEffect(videoZoom)
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in
                            videoZoom = min(4.0, max(1.0, lastVideoZoom * val))
                        }
                        .onEnded { _ in
                            lastVideoZoom = videoZoom
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if videoZoom > 1.05 {
                            videoZoom = 1.0
                            lastVideoZoom = 1.0
                        } else {
                            engine.isAspectFill.toggle()
                        }
                    }
                }

            if engine.isBuffering {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.1)
                    .padding(12)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Circle())
            }

            // Top HUD Overlay
            VStack {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(engine.isLive ? CyberTheme.green : CyberTheme.yellow)
                            .frame(width: 7, height: 7)
                        Text(engine.isLive ? "TRỰC TIẾP" : "XEM LẠI")
                            .font(.system(size: 10.5, weight: .black, design: .monospaced))
                            .foregroundStyle(.white)
                        if let spd = engine.speedBadgeText {
                            Text(spd)
                                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.yellow)
                                .padding(.leading, 2)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.68))
                    .clipShape(Capsule())

                    Spacer()

                    if !engine.isLive {
                        Button {
                            engine.startLiveStream()
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(CyberTheme.green)
                                    .frame(width: 6, height: 6)
                                Text("LIVE")
                                    .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CyberTheme.green.opacity(0.35))
                            .overlay(Capsule().stroke(CyberTheme.green, lineWidth: 1))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        engine.toggleMute()
                    } label: {
                        Image(systemName: engine.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.black.opacity(0.62))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        engine.isAspectFill.toggle()
                    } label: {
                        Image(systemName: engine.isAspectFill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.black.opacity(0.62))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)

                Spacer()

                if let banner = engine.statusBanner {
                    Text(banner)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Capsule())
                        .padding(.bottom, 8)
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(CyberChamferShape(cut: 14))
        .overlay(CyberChamferShape(cut: 14).stroke(engine.cameraAccent.opacity(0.65), lineWidth: 1.2))
    }

    // MARK: - Date Selector & Live/Playback Clock Row

    private var dateAndClockRow: some View {
        HStack(spacing: 8) {
            // Previous Day
            Button {
                engine.goPrevDate()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(engine.canGoPrevDate ? CyberTheme.textPrimary : CyberTheme.muted.opacity(0.4))
                    .frame(width: 30, height: 32)
                    .background(CyberTheme.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CyberTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(!engine.canGoPrevDate)

            // Date Picker Toggle Button
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    showDateStrip.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(engine.cameraAccent)
                    Text(engine.formatShortYMD(engine.selectedDate))
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .foregroundStyle(CyberTheme.textPrimary)
                    Image(systemName: showDateStrip ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(CyberTheme.muted)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(CyberTheme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(showDateStrip ? engine.cameraAccent : CyberTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Next Day
            Button {
                engine.goNextDate()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(engine.canGoNextDate ? CyberTheme.textPrimary : CyberTheme.muted.opacity(0.4))
                    .frame(width: 30, height: 32)
                    .background(CyberTheme.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CyberTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(!engine.canGoNextDate)

            Spacer()

            // Center-Right Clock Readout
            Text(engine.formatClock(engine.cursorEpoch))
                .font(.system(size: 15, weight: .black, design: .monospaced).monospacedDigit())
                .foregroundStyle(engine.isLive ? CyberTheme.green : engine.cameraAccent)

            // Timeline Zoom Scale Button
            Button {
                zoomScale = zoomScale.next
                customVisibleSpan = zoomScale.rawValue
                store.hapticImpact(.light)
            } label: {
                Text(zoomScale.label)
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(CyberTheme.cyan)
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background(CyberTheme.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CyberTheme.cyan.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var datePickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(engine.availableDates, id: \.self) { ymd in
                    let active = ymd == engine.selectedDate
                    Button {
                        showDateStrip = false
                        engine.selectDate(ymd)
                    } label: {
                        Text(engine.formatShortYMD(ymd))
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(active ? Color.white : CyberTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? engine.cameraAccent : CyberTheme.cardBg)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(active ? engine.cameraAccent : CyberTheme.cardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - DS cam Timeline Ruler Section

    private var timelineSection: some View {
        VStack(spacing: 6) {
            DSCamTimelineRuler(
                dayStart: engine.dayStart,
                dayEnd: engine.dayEnd,
                maxEpoch: engine.maxNavigableEpoch,
                isViewingToday: engine.isViewingToday,
                cursorEpoch: engine.cursorEpoch,
                mergedBlocks: engine.mergedBlocks,
                events: engine.events,
                visibleSpan: customVisibleSpan,
                accent: engine.cameraAccent,
                onScrubBegan: { engine.beginScrub() },
                onScrubChanged: { epoch in engine.updateScrub(epoch: epoch) },
                onScrubEnded: { epoch in engine.commitScrub(to: epoch) },
                onZoomChanged: { span in customVisibleSpan = span }
            )

            // Compact Legend & Count Row
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(CyberTheme.green)
                        .frame(width: 10, height: 6)
                    Text("Ghi hình")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(CyberTheme.muted)
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(CyberTheme.yellow)
                        .frame(width: 10, height: 6)
                    Text("Sự kiện: \(engine.events.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(CyberTheme.muted)
                }
                Spacer()
                if engine.isLoadingDay {
                    ProgressView().controlSize(.mini).tint(engine.cameraAccent)
                } else {
                    Text("\(engine.availableDates.count) ngày lưu")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(CyberTheme.muted)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - DS cam Transport Controls Bar

    private var transportBar: some View {
        HStack(spacing: 8) {
            transportButton(
                icon: "backward.end.fill",
                label: "SK trước",
                highlighted: false,
                tint: engine.cameraAccent
            ) {
                engine.jumpToPreviousEvent()
            }

            transportButton(
                icon: "backward.fill",
                label: engine.playbackSpeed < 0 ? "\(Int(engine.playbackSpeed))x" : "Tua lùi",
                highlighted: engine.playbackSpeed < 0,
                tint: CyberTheme.cyan
            ) {
                engine.tapRewind()
            }

            // Center Play/Pause Primary Button
            Button {
                engine.tapPlayPause()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: (engine.isPaused || engine.playbackSpeed != 1.0) ? "play.fill" : "pause.fill")
                        .font(.system(size: 18, weight: .bold))
                    Text(engine.playbackSpeed != 1.0 ? "1x" : (engine.isPaused ? "Phát" : "Dừng"))
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(engine.cameraAccent)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            transportButton(
                icon: "forward.fill",
                label: engine.playbackSpeed > 1 ? "\(Int(engine.playbackSpeed))x" : "Tua nhanh",
                highlighted: engine.playbackSpeed > 1,
                tint: CyberTheme.cyan
            ) {
                engine.tapFastForward()
            }

            transportButton(
                icon: "forward.end.fill",
                label: "SK sau",
                highlighted: false,
                tint: engine.cameraAccent
            ) {
                engine.jumpToNextEvent()
            }
        }
    }

    @ViewBuilder
    private func transportButton(
        icon: String,
        label: String,
        highlighted: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .bold))
                Text(label)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .lineLimit(1)
            }
            .foregroundStyle(highlighted ? Color.white : CyberTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(highlighted ? tint : CyberTheme.cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(highlighted ? tint : CyberTheme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quick AI Events Strip for Selected Day

    private var eventStripSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("SỰ KIỆN TRONG NGÀY")
                    .font(.system(size: 10.5, weight: .black, design: .monospaced))
                    .foregroundStyle(engine.cameraAccent)
                Spacer()
                if !engine.isLive {
                    Button("Về trực tiếp") {
                        engine.startLiveStream()
                    }
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.green)
                }
            }

            if engine.events.isEmpty {
                HStack {
                    Text(engine.isLoadingDay ? "Đang tải sự kiện..." : "Chưa có sự kiện AI trong ngày này")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(CyberTheme.muted)
                    Spacer()
                }
                .padding(12)
                .background(CyberTheme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(CyberTheme.cardBorder, lineWidth: 1))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(engine.events.reversed()) { ev in
                            let isCurrent = !engine.isLive && abs(engine.cursorEpoch - ev.s) <= max(15.0, ev.e - ev.s + 5.0)
                            Button {
                                engine.jumpToEvent(ev)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    CachedAsyncImage(url: store.snapshotURL(for: ev.id), contentMode: .fill) {
                                        CyberTheme.bg.overlay(ProgressView().controlSize(.mini))
                                    }
                                    .frame(width: 112, height: 64)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 7))

                                    HStack(spacing: 4) {
                                        Text(engine.formatClock(ev.s))
                                            .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                                            .foregroundStyle(isCurrent ? engine.cameraAccent : CyberTheme.textPrimary)
                                        Spacer(minLength: 2)
                                        if let score = ev.score, score > 0 {
                                            Text("\(score)%")
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced).monospacedDigit())
                                                .foregroundStyle(CyberTheme.yellow)
                                        }
                                    }
                                }
                                .padding(6)
                                .frame(width: 124)
                                .background(isCurrent ? engine.cameraAccent.opacity(0.16) : CyberTheme.cardBg)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(isCurrent ? engine.cameraAccent : CyberTheme.cardBorder, lineWidth: isCurrent ? 1.5 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
