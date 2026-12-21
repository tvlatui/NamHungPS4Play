import Foundation
import CoreVideo
import CoreGraphics
import Vision
import UIKit

enum GameSourceLanguage: String, CaseIterable, Identifiable {
    case auto = "auto"
    case english = "en"
    case japanese = "ja"
    case chinese = "zh"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Tự động (Ưu tiên Anh siêu nhanh)"
        case .english: return "Tiếng Anh (Nhanh nhất)"
        case .japanese: return "Tiếng Nhật (Chính xác CJK)"
        case .chinese: return "Tiếng Trung (Chính xác CJK)"
        }
    }

    var visionLanguages: [String] {
        switch self {
        case .auto: return ["en-US"]
        case .english: return ["en-US"]
        case .japanese: return ["ja-JP", "en-US"]
        case .chinese: return ["zh-Hans", "zh-Hant", "en-US"]
        }
    }

    var fullScreenVisionLanguages: [String] {
        switch self {
        case .auto: return ["en-US", "ja-JP", "zh-Hans", "ko-KR"]
        case .english: return ["en-US"]
        case .japanese: return ["ja-JP", "en-US"]
        case .chinese: return ["zh-Hans", "zh-Hant", "en-US"]
        }
    }

    var googleCode: String {
        switch self {
        case .chinese: return "zh-CN"
        default: return rawValue
        }
    }

    /// `.fast` takes ~25ms on iPhone Neural Engine (Latin); CJK requires `.accurate`.
    var useFastForSubtitle: Bool {
        self == .english || self == .auto
    }
}

enum SubtitleRegionPreset: String, CaseIterable, Identifiable {
    case bottom = "bottom"
    case bottomWide = "bottom_wide"
    case centerCrawl = "center_crawl"
    case top = "top"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bottom: return "Cạnh dưới (30%)"
        case .bottomWide: return "Giữa-Dưới (42%)"
        case .centerCrawl: return "Giữa màn (Phim / Credit chạy)"
        case .top: return "Cạnh trên (30%)"
        }
    }

    /// Apple Vision regionOfInterest uses bottom-left origin in [0, 1].
    var visionROI: CGRect {
        switch self {
        case .bottom: return CGRect(x: 0.08, y: 0.03, width: 0.84, height: 0.28)
        case .bottomWide: return CGRect(x: 0.06, y: 0.04, width: 0.88, height: 0.40)
        case .centerCrawl: return CGRect(x: 0.08, y: 0.14, width: 0.84, height: 0.72)
        case .top: return CGRect(x: 0.08, y: 0.68, width: 0.84, height: 0.29)
        }
    }
}

enum TranslationEngineMode: String, CaseIterable, Identifiable {
    case smart = "smart"
    case ai = "ai"
    case googleOnly = "google"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .smart: return "Tối ưu: SUB Siêu tốc (~0.1s) + DỊCH AI Game"
        case .ai: return "Cả 2 dùng AI Game Gemini (Mượt, ~0.9s)"
        case .googleOnly: return "Cả 2 dùng Google Siêu tốc (~0.1s)"
        }
    }
}

enum SubtitleFontScale: String, CaseIterable, Identifiable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .small: return "Nhỏ gọn (0.85x)"
        case .medium: return "Vừa khít chữ game (Mặc định)"
        case .large: return "Lớn hơn nhẹ (1.2x)"
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .small: return 10.5
        case .medium: return 12.0
        case .large: return 14.5
        }
    }

    var scaleMultiplier: CGFloat {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.2
        }
    }
}

struct TranslatedOverlayBlock: Identifiable, Equatable {
    let id: String
    let visionRect: CGRect
    let lineHeight: CGFloat
    let scaleX: Float
    let scaleY: Float
    let original: String
    let translated: String
}

private struct OCRObservation {
    let text: String
    let box: CGRect
    let confidence: Float
}

private struct GroupedOCRBlock {
    var text: String
    var box: CGRect
    var lastLineBox: CGRect
    var lineHeight: CGFloat
}

private struct TrackedSubtitleLine {
    let normKey: String
    var original: String
    var translated: String?
    var box: CGRect
    var lineHeight: CGFloat
    var scaleX: Float
    var scaleY: Float
    var seenTicks: Int
    var missedTicks: Int
    var isTranslating: Bool
    var retryAttempts: Int
}

final class GameTranslator: ObservableObject {
    @Published var isLiveSubEnabled: Bool = false
    @Published var isScanningScreen: Bool = false
    @Published var subtitleText: String = ""
    @Published var subtitleOriginal: String = ""
    @Published var subtitleBlocks: [TranslatedOverlayBlock] = []
    @Published var screenOverlays: [TranslatedOverlayBlock] = []
    @Published var lastEngineBadge: String = ""
    @Published var statusToast: String? = nil

    @Published var sourceLanguage: GameSourceLanguage {
        didSet { UserDefaults.standard.set(sourceLanguage.rawValue, forKey: Self.langKey) }
    }
    @Published var subtitleRegion: SubtitleRegionPreset {
        didSet { UserDefaults.standard.set(subtitleRegion.rawValue, forKey: Self.regionKey) }
    }
    @Published var translationEngine: TranslationEngineMode {
        didSet { UserDefaults.standard.set(translationEngine.rawValue, forKey: Self.engineKey) }
    }
    @Published var subtitleFontSize: SubtitleFontScale {
        didSet { UserDefaults.standard.set(subtitleFontSize.rawValue, forKey: Self.fontKey) }
    }
    @Published var showOriginalText: Bool {
        didSet { UserDefaults.standard.set(showOriginalText, forKey: Self.showOrigKey) }
    }

    private static let langKey = "nh_ps4_tr_lang_v1"
    private static let regionKey = "nh_ps4_tr_region_v1"
    private static let engineKey = "nh_ps4_tr_engine_v2"
    private static let fontKey = "nh_ps4_tr_font_v1"
    private static let showOrigKey = "nh_ps4_tr_show_orig_v1"
    private static let hubServerUrlKey = "nh_hub_server_url"
    private static let defaultHubUrl = "https://home.namhung.site"
    private static let lanFallbackUrl = "http://192.168.1.21:8090"

    private let ocrQueue = DispatchQueue(label: "vn.namhung.ps4play.ocr", qos: .userInitiated)
    private let urlSession: URLSession

    private var liveSubTask: Task<Void, Never>?
    private var screenScanTask: Task<Void, Never>?
    private var liveSessionToken: UInt64 = 0

    // Per-line live subtitle tracker (decoupled from network latency for smooth credit scrolling & zero jitter)
    private var trackedLines: [String: TrackedSubtitleLine] = [:]

    // On-device LRU cache (max 600 entries) + recent normalized index for fast fuzzy cache hits
    private var cacheOrder: [String] = []
    private var cacheMap: [String: String] = [:]
    private var recentSubNorms: [(norm: String, translated: String)] = []
    private let maxCacheEntries = 600

    init() {
        let langRaw = UserDefaults.standard.string(forKey: Self.langKey) ?? ""
        self.sourceLanguage = GameSourceLanguage(rawValue: langRaw) ?? .auto

        let regRaw = UserDefaults.standard.string(forKey: Self.regionKey) ?? ""
        self.subtitleRegion = SubtitleRegionPreset(rawValue: regRaw) ?? .bottom

        let engRaw = UserDefaults.standard.string(forKey: Self.engineKey) ?? ""
        self.translationEngine = TranslationEngineMode(rawValue: engRaw) ?? .smart

        let fontRaw = UserDefaults.standard.string(forKey: Self.fontKey) ?? ""
        self.subtitleFontSize = SubtitleFontScale(rawValue: fontRaw) ?? .medium

        self.showOriginalText = UserDefaults.standard.bool(forKey: Self.showOrigKey)

        let cfg = URLSessionConfiguration.default
        cfg.httpCookieAcceptPolicy = .always
        cfg.httpShouldSetCookies = true
        cfg.httpCookieStorage = .shared
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 5.5
        self.urlSession = URLSession(configuration: cfg)
    }

    // MARK: - Public Controls (MainActor)

    @MainActor
    func toggleLiveSub(from metalBox: MetalViewBox) {
        if isLiveSubEnabled {
            stopLiveSub()
            emitToast("Đã tắt Phụ đề trực tiếp")
        } else {
            isLiveSubEnabled = true
            trackedLines.removeAll()
            liveSessionToken &+= 1
            emitToast("🟢 SUB bật • \(subtitleRegion.label) (Giữ nút SUB để đổi vùng)")
            startLiveSubLoop(metalBox: metalBox)
        }
    }

    @MainActor
    func cycleSubtitleRegion() {
        let all = SubtitleRegionPreset.allCases
        if let idx = all.firstIndex(of: subtitleRegion) {
            subtitleRegion = all[(idx + 1) % all.count]
        }
        trackedLines.removeAll()
        subtitleBlocks = []
        subtitleText = ""
        emitToast("📐 Vùng SUB: \(subtitleRegion.label)")
    }

    @MainActor
    func toggleScreenTranslate(from metalBox: MetalViewBox) {
        if !screenOverlays.isEmpty || isScanningScreen {
            dismissScreenOverlay()
            return
        }
        rescanScreen(from: metalBox)
    }

    @MainActor
    func rescanScreen(from metalBox: MetalViewBox) {
        screenScanTask?.cancel()
        guard let snap = metalBox.renderer?.snapshotLatestFrame() else {
            emitToast("Chưa có khung hình game để quét")
            return
        }

        isScanningScreen = true
        let lang = sourceLanguage
        let eng = translationEngine
        let pb = snap.pixelBuffer
        let sx = snap.scaleX
        let sy = snap.scaleY

        screenScanTask = Task { [weak self] in
            guard let self = self else { return }
            let observations = await self.performOCRAsync(
                pixelBuffer: pb,
                roi: CGRect(x: 0.01, y: 0.01, width: 0.98, height: 0.98),
                accurate: true,
                languages: lang.fullScreenVisionLanguages
            )
            if Task.isCancelled { return }

            let blocks = Self.mergeObservationsIntoBlocks(observations, maxBlocks: 18)
            guard !blocks.isEmpty else {
                await MainActor.run {
                    self.isScanningScreen = false
                    self.screenOverlays = []
                    self.emitToast("Không tìm thấy chữ nào trên màn hình")
                }
                return
            }

            let texts = blocks.map { $0.text }
            let effectiveServerEngine: String = (eng == .googleOnly) ? "google" : "ai"
            let (translations, badge) = await self.translateTexts(
                texts,
                sourceLang: lang,
                mode: "screen",
                serverEngine: effectiveServerEngine,
                preferDirectFastGoogle: eng == .googleOnly
            )
            if Task.isCancelled { return }

            let overlays: [TranslatedOverlayBlock] = zip(blocks.enumerated(), translations).map { pair, tr in
                let (idx, blk) = pair
                return TranslatedOverlayBlock(
                    id: "scr_\(idx)_\(Self.normalizeForSimilarity(blk.text).prefix(24))",
                    visionRect: blk.box,
                    lineHeight: blk.lineHeight,
                    scaleX: sx,
                    scaleY: sy,
                    original: blk.text,
                    translated: tr
                )
            }

            await MainActor.run {
                self.isScanningScreen = false
                self.lastEngineBadge = badge
                self.screenOverlays = overlays
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    @MainActor
    func dismissScreenOverlay() {
        screenScanTask?.cancel()
        screenScanTask = nil
        isScanningScreen = false
        screenOverlays = []
    }

    @MainActor
    func stopAll() {
        stopLiveSub()
        dismissScreenOverlay()
        statusToast = nil
    }

    @MainActor
    private func stopLiveSub() {
        isLiveSubEnabled = false
        liveSessionToken &+= 1
        liveSubTask?.cancel()
        liveSubTask = nil
        trackedLines.removeAll()
        subtitleText = ""
        subtitleOriginal = ""
        subtitleBlocks = []
    }

    @MainActor
    private func emitToast(_ text: String) {
        statusToast = text
        let captured = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if self?.statusToast == captured {
                self?.statusToast = nil
            }
        }
    }

    // MARK: - Decoupled High-Frequency Live Subtitle & Scrolling-Credit Tracker (~5.5 Hz)

    @MainActor
    private func startLiveSubLoop(metalBox: MetalViewBox) {
        liveSubTask?.cancel()
        let token = liveSessionToken
        liveSubTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                let active = await MainActor.run { self.isLiveSubEnabled && self.liveSessionToken == token }
                if !active { return }

                let t0 = CFAbsoluteTimeGetCurrent()
                await self.tickLiveSubtitleTracker(metalBox: metalBox, token: token)
                let elapsed = CFAbsoluteTimeGetCurrent() - t0
                // Target ~180ms cadence for smooth credit-scroll tracking; never sleeps extra if OCR took longer
                let remainNs = UInt64(max(0.04, 0.18 - elapsed) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: remainNs)
            }
        }
    }

    private func tickLiveSubtitleTracker(metalBox: MetalViewBox, token: UInt64) async {
        let (shouldSkip, lang, region, eng) = await MainActor.run {
            (!self.isLiveSubEnabled || self.liveSessionToken != token || !self.screenOverlays.isEmpty,
             self.sourceLanguage,
             self.subtitleRegion,
             self.translationEngine)
        }
        if shouldSkip { return }
        guard let snap = metalBox.renderer?.snapshotLatestFrame() else { return }

        let obs = await performOCRAsync(
            pixelBuffer: snap.pixelBuffer,
            roi: region.visionROI,
            accurate: !lang.useFastForSubtitle,
            languages: lang.visionLanguages
        )
        if Task.isCancelled { return }

        // Group ONLY same-horizontal-line fragments so scrolling credits and multi-line subtitles track independently
        let detectedLines = Self.groupIntoHorizontalLines(obs, maxLines: 6)

        await MainActor.run {
            guard self.isLiveSubEnabled, self.liveSessionToken == token else { return }

            var matchedKeys = Set<String>()
            var toTranslate: [(key: String, text: String)] = []

            for line in detectedLines {
                let norm = Self.normalizeForSimilarity(line.text)
                guard !norm.isEmpty else { continue }

                // Match against an already-tracked active line (exact or Dice >= 0.84) so stable ID & smooth scrolling work
                let existingKey: String? = {
                    if self.trackedLines[norm] != nil { return norm }
                    var bestK: String? = nil
                    var bestScore = 0.84
                    for k in self.trackedLines.keys {
                        if matchedKeys.contains(k) { continue }
                        let sc = Self.diceSimilarity(norm, k)
                        if sc >= bestScore {
                            bestScore = sc
                            bestK = k
                        }
                    }
                    return bestK
                }()

                if let key = existingKey, var entry = self.trackedLines[key] {
                    matchedKeys.insert(key)
                    entry.missedTicks = 0
                    entry.seenTicks += 1
                    entry.scaleX = snap.scaleX
                    entry.scaleY = snap.scaleY
                    entry.lineHeight = (entry.lineHeight * 0.6) + (line.lineHeight * 0.4)

                    // Deadband position filter: lock rock-steady if jitter < 1% (~4px), glide smoothly if scrolling!
                    let dx = abs(entry.box.midX - line.box.midX)
                    let dy = abs(entry.box.midY - line.box.midY)
                    let dw = abs(entry.box.width - line.box.width)
                    if dx >= 0.010 || dy >= 0.010 || dw >= 0.035 {
                        entry.box = line.box
                    }

                    // If line was waiting for 2nd-tick confirmation, trigger translation now (max 2 attempts per line)
                    if entry.translated == nil && !entry.isTranslating && entry.seenTicks >= 2 && entry.retryAttempts < 2 {
                        entry.isTranslating = true
                        entry.retryAttempts += 1
                        toTranslate.append((key: key, text: entry.original))
                    }
                    self.trackedLines[key] = entry
                } else {
                    // Brand-new line: check instant on-device exact/fuzzy cache first!
                    let cached = self.lookupSubtitleCache(norm: norm, raw: line.text, lang: lang, eng: eng)
                    let wordCount = line.text.split(separator: " ").count
                    // Long dialogue/credit lines (>=14 chars or >=3 words) translate immediately on tick 1;
                    // short UI/HUD strings wait 1 extra tick (180ms) to filter out 1-frame combat flashes!
                    let instantTrigger = (cached == nil) && (line.text.count >= 14 || wordCount >= 3)

                    let entry = TrackedSubtitleLine(
                        normKey: norm,
                        original: line.text,
                        translated: cached,
                        box: line.box,
                        lineHeight: line.lineHeight,
                        scaleX: snap.scaleX,
                        scaleY: snap.scaleY,
                        seenTicks: 1,
                        missedTicks: 0,
                        isTranslating: instantTrigger,
                        retryAttempts: instantTrigger ? 1 : 0
                    )
                    self.trackedLines[norm] = entry
                    matchedKeys.insert(norm)

                    if instantTrigger {
                        toTranslate.append((key: norm, text: line.text))
                    }
                }
            }

            // Grace period for unmatched lines (2 missed ticks ~= 0.36s prevents flicker during bright effects)
            for key in Array(self.trackedLines.keys) where !matchedKeys.contains(key) {
                if var entry = self.trackedLines[key] {
                    entry.missedTicks += 1
                    if entry.missedTicks > 2 {
                        self.trackedLines.removeValue(forKey: key)
                    } else {
                        self.trackedLines[key] = entry
                    }
                }
            }

            self.publishTrackedSubtitleBlocks()

            // Fire async translation WITHOUT blocking the 180ms OCR tracking loop!
            if !toTranslate.isEmpty {
                self.dispatchAsyncSubtitleTranslation(toTranslate, sourceLang: lang, engine: eng, token: token)
            }
        }
    }

    @MainActor
    private func publishTrackedSubtitleBlocks() {
        let active = trackedLines.values
            .compactMap { entry -> TranslatedOverlayBlock? in
                guard let tr = entry.translated, !tr.isEmpty else { return nil }
                return TranslatedOverlayBlock(
                    id: "sub_\(entry.normKey)",
                    visionRect: entry.box,
                    lineHeight: entry.lineHeight,
                    scaleX: entry.scaleX,
                    scaleY: entry.scaleY,
                    original: entry.original,
                    translated: tr
                )
            }
            .sorted { $0.visionRect.maxY > $1.visionRect.maxY }

        if active != subtitleBlocks {
            subtitleBlocks = active
            subtitleText = active.map { $0.translated }.joined(separator: "\n")
            subtitleOriginal = active.map { $0.original }.joined(separator: "\n")
        }
    }

    @MainActor
    private func dispatchAsyncSubtitleTranslation(
        _ batch: [(key: String, text: String)],
        sourceLang: GameSourceLanguage,
        engine: TranslationEngineMode,
        token: UInt64
    ) {
        let texts = batch.map { $0.text }
        let preferFastDirect = (engine == .smart || engine == .googleOnly)
        let serverEngine = (engine == .ai) ? "ai" : "google"

        Task { [weak self] in
            guard let self = self else { return }
            let (translations, badge) = await self.translateTexts(
                texts,
                sourceLang: sourceLang,
                mode: "subtitle",
                serverEngine: serverEngine,
                preferDirectFastGoogle: preferFastDirect
            )
            if Task.isCancelled { return }

            await MainActor.run {
                guard self.isLiveSubEnabled, self.liveSessionToken == token else { return }
                self.lastEngineBadge = badge
                for (item, tr) in zip(batch, translations) {
                    let clean = tr.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        self.rememberSubtitleNorm(norm: item.key, translated: clean)
                    }
                    if var entry = self.trackedLines[item.key] {
                        entry.isTranslating = false
                        if !clean.isEmpty {
                            entry.translated = clean
                        }
                        self.trackedLines[item.key] = entry
                    }
                }
                self.publishTrackedSubtitleBlocks()
            }
        }
    }

    // MARK: - Apple Vision OCR

    private func performOCRAsync(
        pixelBuffer: CVPixelBuffer,
        roi: CGRect,
        accurate: Bool,
        languages: [String]
    ) async -> [OCRObservation] {
        await withCheckedContinuation { cont in
            ocrQueue.async {
                let results = Self.runVisionOCR(
                    pixelBuffer: pixelBuffer,
                    roi: roi,
                    accurate: accurate,
                    languages: languages
                )
                cont.resume(returning: results)
            }
        }
    }

    private static func runVisionOCR(
        pixelBuffer: CVPixelBuffer,
        roi: CGRect,
        accurate: Bool,
        languages: [String]
    ) -> [OCRObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = true
        request.regionOfInterest = roi
        request.recognitionLanguages = languages
        request.minimumTextHeight = 0.015

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        guard let list = request.results else { return [] }
        return list.compactMap { item in
            guard let top = item.topCandidates(1).first else { return nil }
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return OCRObservation(text: trimmed, box: item.boundingBox, confidence: top.confidence)
        }
    }

    // MARK: - Filtering, Similarity & Line/Block Grouping

    private static let hudNoiseWords: Set<String> = [
        "hp", "mp", "fp", "fps", "ms", "lv", "lvl", "exp", "xp", "ap", "sp",
        "l1", "l2", "l3", "r1", "r2", "r3", "ps", "opt", "mbps", "gb", "mb", "kb",
        "back", "close", "skip", "select", "options", "share", "menu"
    ]

    private static func isMeaningfulGameText(_ raw: String, strictForSub: Bool = false) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= (strictForSub ? 4 : 2) else { return false }

        var letterCount = 0
        var cjkCount = 0
        var digitOrSymCount = 0
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                letterCount += 1
                let v = scalar.value
                if (0x3040...0x30FF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v) {
                    cjkCount += 1
                }
            } else if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                digitOrSymCount += 1
            }
        }
        if cjkCount >= 2 { return true }
        if letterCount < (strictForSub ? 4 : 3) { return false }
        let nonSpace = letterCount + digitOrSymCount
        if nonSpace > 0 && Double(digitOrSymCount) / Double(nonSpace) > (strictForSub ? 0.40 : 0.55) {
            return false
        }
        let low = trimmed.lowercased()
        if hudNoiseWords.contains(low) { return false }
        return true
    }

    private static func normalizeForSimilarity(_ s: String) -> String {
        let lowered = s.lowercased()
        let allowed = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func diceSimilarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let ca = Array(a)
        let cb = Array(b)
        if ca.count < 2 || cb.count < 2 { return a == b ? 1.0 : 0.0 }
        var bigramsA: [String: Int] = [:]
        for i in 0..<(ca.count - 1) {
            let bg = String([ca[i], ca[i + 1]])
            bigramsA[bg, default: 0] += 1
        }
        var overlap = 0
        for i in 0..<(cb.count - 1) {
            let bg = String([cb[i], cb[i + 1]])
            if let cnt = bigramsA[bg], cnt > 0 {
                overlap += 1
                bigramsA[bg] = cnt - 1
            }
        }
        return (2.0 * Double(overlap)) / Double((ca.count - 1) + (cb.count - 1))
    }

    /// Groups ONLY horizontal fragments on the same line (used by `SUB` so each subtitle/credit line tracks independently).
    private static func groupIntoHorizontalLines(_ observations: [OCRObservation], maxLines: Int) -> [GroupedOCRBlock] {
        let valid = observations
            .filter { $0.confidence >= 0.40 && isMeaningfulGameText($0.text, strictForSub: true) }
            .sorted { a, b in
                if abs(a.box.midY - b.box.midY) > 0.018 {
                    return a.box.midY > b.box.midY
                }
                return a.box.minX < b.box.minX
            }

        var lines: [GroupedOCRBlock] = []
        for obs in valid {
            var mergedIdx: Int? = nil
            for i in lines.indices {
                let blk = lines[i]
                let maxH = max(blk.lineHeight, obs.box.height)
                let sameRow = abs(blk.lastLineBox.midY - obs.box.midY) <= maxH * 0.55
                let gapX = obs.box.minX - blk.lastLineBox.maxX
                if sameRow && gapX >= -0.02 && gapX <= 0.06 {
                    mergedIdx = i
                    break
                }
            }
            if let idx = mergedIdx {
                lines[idx].text += " " + obs.text
                lines[idx].box = lines[idx].box.union(obs.box)
                lines[idx].lastLineBox = obs.box
                lines[idx].lineHeight = max(lines[idx].lineHeight, obs.box.height)
            } else {
                lines.append(GroupedOCRBlock(text: obs.text, box: obs.box, lastLineBox: obs.box, lineHeight: obs.box.height))
            }
        }

        // Drop tiny isolated corner button prompts (< 10% width and single short word)
        lines = lines.filter { blk in
            let words = blk.text.split(separator: " ").count
            if words >= 2 || blk.text.count >= 10 { return true }
            return blk.box.width >= 0.10
        }

        if lines.count > maxLines {
            lines = Array(lines.sorted { $0.text.count > $1.text.count }.prefix(maxLines))
                .sorted { $0.box.maxY > $1.box.maxY }
        }
        return lines
    }

    /// Groups vertical paragraphs + columns (used by 1-tap `DỊCH` for quest/tutorial panels).
    private static func mergeObservationsIntoBlocks(_ observations: [OCRObservation], maxBlocks: Int = 18) -> [GroupedOCRBlock] {
        let valid = observations
            .filter { $0.confidence >= 0.35 && isMeaningfulGameText($0.text) }
            .sorted { a, b in
                if abs(a.box.maxY - b.box.maxY) > 0.015 {
                    return a.box.maxY > b.box.maxY
                }
                return a.box.minX < b.box.minX
            }

        var blocks: [GroupedOCRBlock] = []
        for obs in valid {
            var mergedIdx: Int? = nil
            for i in blocks.indices {
                let blk = blocks[i]
                let verticalGap = blk.box.minY - obs.box.maxY
                let maxLineH = max(blk.lineHeight, obs.box.height)

                let horizOverlap = min(blk.box.maxX, obs.box.maxX) - max(blk.box.minX, obs.box.minX)
                let minWidth = max(0.01, min(blk.box.width, obs.box.width))
                let sameColumn = (horizOverlap >= 0.45 * minWidth) || (abs(blk.box.minX - obs.box.minX) <= 0.03)

                let sameLine = abs(blk.lastLineBox.midY - obs.box.midY) <= maxLineH * 0.50 &&
                               (obs.box.minX - blk.lastLineBox.maxX) >= -0.015 &&
                               (obs.box.minX - blk.lastLineBox.maxX) <= 0.032

                if sameLine || (sameColumn && verticalGap >= -maxLineH * 0.30 && verticalGap <= maxLineH * 0.95) {
                    mergedIdx = i
                    break
                }
            }

            if let idx = mergedIdx {
                blocks[idx].text += (blocks[idx].text.hasSuffix("-") ? "" : " ") + obs.text
                blocks[idx].box = blocks[idx].box.union(obs.box)
                blocks[idx].lastLineBox = obs.box
                blocks[idx].lineHeight = max(blocks[idx].lineHeight, obs.box.height)
            } else {
                blocks.append(GroupedOCRBlock(text: obs.text, box: obs.box, lastLineBox: obs.box, lineHeight: obs.box.height))
            }
        }

        if blocks.count > maxBlocks {
            let scored = blocks.sorted { a, b in
                let sa = Double(a.box.width * a.box.height) * 0.4 + min(Double(a.text.count), 120.0) / 120.0 * 0.6
                let sb = Double(b.box.width * b.box.height) * 0.4 + min(Double(b.text.count), 120.0) / 120.0 * 0.6
                return sa > sb
            }
            blocks = Array(scored.prefix(maxBlocks)).sorted { $0.box.maxY > $1.box.maxY }
        }
        return blocks
    }

    // MARK: - On-Device LRU Cache & Fuzzy Subtitle Recall

    @MainActor
    private func cacheGet(_ key: String) -> String? {
        guard let val = cacheMap[key] else { return nil }
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(key)
        }
        return val
    }

    @MainActor
    private func cacheSet(_ key: String, value: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheOrder.append(key)
        cacheMap[key] = value
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cacheMap.removeValue(forKey: oldest)
        }
    }

    @MainActor
    private func rememberSubtitleNorm(norm: String, translated: String) {
        recentSubNorms.removeAll { $0.norm == norm }
        recentSubNorms.append((norm: norm, translated: translated))
        if recentSubNorms.count > 80 {
            recentSubNorms.removeFirst(recentSubNorms.count - 80)
        }
    }

    @MainActor
    private func lookupSubtitleCache(norm: String, raw: String, lang: GameSourceLanguage, eng: TranslationEngineMode) -> String? {
        let serverEng = (eng == .ai) ? "ai" : "google"
        let exactKey = "\(serverEng)|\(lang.rawValue)|subtitle|\(raw)"
        if let hit = cacheGet(exactKey) { return hit }
        // Fuzzy recall across recent 80 lines handles 1-char OCR variation during credit scroll at 0ms!
        for item in recentSubNorms.reversed() {
            if Self.diceSimilarity(norm, item.norm) >= 0.88 {
                return item.translated
            }
        }
        return nil
    }

    // MARK: - Fast Translation Network Client

    private func translateTexts(
        _ texts: [String],
        sourceLang: GameSourceLanguage,
        mode: String,
        serverEngine: String,
        preferDirectFastGoogle: Bool
    ) async -> ([String], String) {
        var results = Array(repeating: "", count: texts.count)
        var missingIndices: [Int] = []
        var missingTexts: [String] = []

        await MainActor.run {
            for (i, t) in texts.enumerated() {
                let key = "\(serverEngine)|\(sourceLang.rawValue)|\(mode)|\(t)"
                if let hit = self.cacheGet(key) {
                    results[i] = hit
                } else {
                    missingIndices.append(i)
                    missingTexts.append(t)
                }
            }
        }

        if missingTexts.isEmpty {
            return (results, "CACHE")
        }

        var fetched: [(text: String, ok: Bool)]? = nil
        var badge = "GG"

        // Ultra-fast direct path (~90ms warm keep-alive) for live subtitles & scrolling credits
        if preferDirectFastGoogle {
            let direct = await translateDirectGoogle(missingTexts, sourceLang: sourceLang)
            if direct.contains(where: { $0.ok }) {
                fetched = direct
                badge = "GG"
            }
        }

        // Server path (Gemini Flash Lite AI Game translation + LAN fallback)
        if fetched == nil {
            var candidateBases: [String] = []
            let primary = (UserDefaults.standard.string(forKey: Self.hubServerUrlKey) ?? Self.defaultHubUrl)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !primary.isEmpty { candidateBases.append(primary) }
            if !candidateBases.contains(Self.lanFallbackUrl) {
                candidateBases.append(Self.lanFallbackUrl)
            }

            struct ServerTranslateResp: Decodable {
                let ok: Bool?
                let engine: String?
                let translations: [String]?
            }

            for base in candidateBases {
                guard let url = URL(string: "\(base)/api/ps4/translate") else { continue }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = base.contains("192.168.") ? 4.0 : 5.0
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                let bodyObj: [String: Any] = [
                    "texts": missingTexts,
                    "sourceLang": sourceLang.rawValue,
                    "mode": mode,
                    "engine": serverEngine
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

                do {
                    let (data, resp) = try await urlSession.data(for: req)
                    guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { continue }
                    let decoded = try JSONDecoder().decode(ServerTranslateResp.self, from: data)
                    if decoded.ok == true, let trs = decoded.translations, trs.count == missingTexts.count {
                        fetched = trs.map { (text: $0, ok: !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                        switch decoded.engine ?? "" {
                        case "gemini": badge = "AI"
                        case "cache": badge = "CACHE"
                        default: badge = "GG"
                        }
                        break
                    }
                } catch {
                    continue
                }
            }
        }

        // Final fallback: direct Google Translate from iPhone
        if fetched == nil {
            fetched = await translateDirectGoogle(missingTexts, sourceLang: sourceLang)
            badge = "GG"
        }

        let finalMissing = fetched ?? missingTexts.map { (text: $0, ok: false) }
        await MainActor.run {
            for (j, origIdx) in missingIndices.enumerated() {
                let entry = j < finalMissing.count ? finalMissing[j] : (text: missingTexts[j], ok: false)
                results[origIdx] = entry.text
                if entry.ok {
                    let key = "\(serverEngine)|\(sourceLang.rawValue)|\(mode)|\(missingTexts[j])"
                    self.cacheSet(key, value: entry.text)
                }
            }
        }

        return (results, badge)
    }

    private func translateDirectGoogle(_ items: [String], sourceLang: GameSourceLanguage) async -> [(text: String, ok: Bool)] {
        let sl = sourceLang.googleCode
        return await withTaskGroup(of: (Int, String, Bool).self) { group in
            for (i, text) in items.enumerated() {
                group.addTask { [urlSession] in
                    var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
                    comps?.queryItems = [
                        URLQueryItem(name: "client", value: "gtx"),
                        URLQueryItem(name: "sl", value: sl),
                        URLQueryItem(name: "tl", value: "vi"),
                        URLQueryItem(name: "dt", value: "t"),
                        URLQueryItem(name: "q", value: text)
                    ]
                    guard let url = comps?.url else {
                        return (i, text, false)
                    }
                    do {
                        var req = URLRequest(url: url)
                        req.timeoutInterval = 3.5
                        let (data, resp) = try await urlSession.data(for: req)
                        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                              let arr = try JSONSerialization.jsonObject(with: data) as? [Any],
                              let segs = arr.first as? [Any] else {
                            return (i, text, false)
                        }
                        let joined = segs.compactMap { ($0 as? [Any])?.first as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        return joined.isEmpty ? (i, text, false) : (i, joined, true)
                    } catch {
                        return (i, text, false)
                    }
                }
            }
            var out = items.map { (text: $0, ok: false) }
            for await (idx, tr, ok) in group {
                if idx < out.count { out[idx] = (text: tr, ok: ok) }
            }
            return out
        }
    }
}
