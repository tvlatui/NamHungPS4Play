import AVFoundation
import SwiftUI
import UIKit
import WebKit

// MARK: - Cinema API Models

struct CinemaSourceItem: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let url: String
    let builtIn: Bool?
}

struct CinemaSourcesResponse: Codable {
    let ok: Bool?
    let source: CinemaSourceItem?
    let sources: [CinemaSourceItem]?
    let error: String?
}

struct CinemaResolveURLResponse: Codable {
    let ok: Bool?
    let kind: String?
    let source: CinemaSourceItem?
    let sourceId: String?
    let slug: String?
    let title: String?
    let poster: String?
    let initialEp: String?
    let streamType: String?
    let streamUrl: String?
    let cleanStreamPath: String?
    let sources: [CinemaSourceItem]?
    let error: String?
}

struct CinemaMovieItem: Codable, Identifiable, Hashable {
    var id: String { "\(sourceId ?? "3d4k"):\(slug)" }
    let slug: String
    let sourceId: String?
    let sourceName: String?
    let title: String
    let originalTitle: String?
    let poster: String?
    let quality: String?
    let episodeText: String?
    let is4K: Bool?
}

struct CinemaEpisodeProgress: Codable, Hashable {
    let positionSec: Double?
    let durationSec: Double?
    let updatedAt: Double?
}

struct CinemaHistoryItem: Codable, Identifiable, Hashable {
    var id: String { "\(sourceId ?? "3d4k"):\(slug)" }
    let slug: String
    let sourceId: String?
    let sourceName: String?
    let postId: String?
    let title: String
    let poster: String?
    let ep: String
    let epLabel: String?
    let sv: String?
    let serverType: String?
    let positionSec: Double?
    let durationSec: Double?
    let episodePositions: [String: CinemaEpisodeProgress]?
    let updatedAt: Double?
}

// MARK: - Local Watch Progress Cache (Instant Resume + Synced with Server History)

enum CinemaProgressStore {
    private static let key = "nh_cinema_ep_progress_v1"

    struct Entry: Codable {
        let positionSec: Double
        let durationSec: Double
        let updatedAt: Double
    }

    private static func makeKey(sourceId: String, slug: String, ep: String) -> String {
        "\(sourceId)|\(slug)|\(ep)"
    }

    private static func readAll() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func save(sourceId: String, slug: String, ep: String, position: Double, duration: Double) {
        guard !slug.isEmpty, !ep.isEmpty, position >= 1 else { return }
        var map = readAll()
        let k = makeKey(sourceId: sourceId, slug: slug, ep: ep)
        map[k] = Entry(
            positionSec: max(0, position),
            durationSec: max(0, duration),
            updatedAt: Date().timeIntervalSince1970 * 1000.0
        )
        if map.count > 260 {
            let sortedKeys = map.keys.sorted { (map[$0]?.updatedAt ?? 0) > (map[$1]?.updatedAt ?? 0) }
            for dropKey in sortedKeys.dropFirst(220) {
                map.removeValue(forKey: dropKey)
            }
        }
        if let encoded = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    static func load(sourceId: String, slug: String, ep: String) -> Entry? {
        guard !slug.isEmpty, !ep.isEmpty else { return nil }
        return readAll()[makeKey(sourceId: sourceId, slug: slug, ep: ep)]
    }

    static func bestResumeSeconds(
        sourceId: String,
        slug: String,
        ep: String,
        serverEpisodes: [String: CinemaEpisodeProgress]? = nil,
        fallbackPos: Double? = nil,
        fallbackDur: Double? = nil
    ) -> Double {
        let local = load(sourceId: sourceId, slug: slug, ep: ep)
        let srv = serverEpisodes?[ep]
        var bestPos: Double = 0
        var bestDur: Double = 0
        var bestTs: Double = -1

        if let local, local.positionSec >= 5 {
            bestPos = local.positionSec
            bestDur = local.durationSec
            bestTs = local.updatedAt
        }
        if let srv, let pos = srv.positionSec, pos >= 5 {
            let ts = srv.updatedAt ?? 0
            if ts >= bestTs || bestPos < 5 {
                bestPos = pos
                bestDur = srv.durationSec ?? bestDur
                bestTs = ts
            }
        }
        if bestPos < 5, let fb = fallbackPos, fb >= 5 {
            bestPos = fb
            bestDur = fallbackDur ?? bestDur
        }
        guard bestPos >= 5 else { return 0 }
        if bestDur > 60 && bestPos >= bestDur - 15 {
            return 0
        }
        return bestPos
    }
}

private func formatCinemaClock(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded()))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%02d:%02d", m, s)
}

struct CinemaHomeResponse: Codable {
    let ok: Bool?
    let sourceId: String?
    let sources: [CinemaSourceItem]?
    let featured: CinemaMovieItem?
    let continueWatching: [CinemaHistoryItem]?
    let latest: [CinemaMovieItem]?
    let popular: [CinemaMovieItem]?
    let completed: [CinemaMovieItem]?
}

struct CinemaListResponse: Codable {
    let ok: Bool?
    let sourceId: String?
    let category: String?
    let page: Int?
    let items: [CinemaMovieItem]?
}

struct CinemaSearchResponse: Codable {
    let ok: Bool?
    let sourceId: String?
    let query: String?
    let items: [CinemaMovieItem]?
}

struct CinemaServerItem: Codable, Identifiable, Hashable {
    var id: String { type }
    let type: String
    let label: String
}

struct CinemaEpisodeItem: Codable, Identifiable, Hashable {
    var id: String { ep }
    let ep: String
    let label: String
    let postId: String?
    let sv: String?
    let number: Double?
}

struct CinemaDetailResponse: Codable {
    let ok: Bool?
    let slug: String
    let sourceId: String?
    let sourceName: String?
    let sources: [CinemaSourceItem]?
    let postId: String?
    let title: String
    let originalTitle: String?
    let poster: String?
    let synopsis: String?
    let genres: [String]?
    let episodeCount: Int?
    let latestEpisode: String?
    let servers: [CinemaServerItem]?
    let episodes: [CinemaEpisodeItem]?
}

struct CinemaStreamResponse: Codable {
    let ok: Bool?
    let streamType: String?
    let embedUrl: String?
    let streamUrl: String?
    let cleanStreamPath: String?
    let subtitleUrl: String?
    let serverType: String?
    let referer: String?
    let error: String?
}

struct CinemaHistoryResponse: Codable {
    let ok: Bool?
    let history: [CinemaHistoryItem]?
}

enum CinemaCategory: String, CaseIterable, Identifiable {
    case latest = "latest"
    case popular = "popular"
    case completed = "completed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .latest: return "Mới cập nhật"
        case .popular: return "Thịnh hành"
        case .completed: return "Hoàn thành"
        }
    }

    var icon: String {
        switch self {
        case .latest: return "sparkles"
        case .popular: return "flame.fill"
        case .completed: return "checkmark.seal.fill"
        }
    }
}

struct CinemaLaunchTarget: Identifiable, Hashable {
    let id = UUID()
    let slug: String
    let sourceId: String
    let sourceName: String?
    let sources: [CinemaSourceItem]
    let title: String
    let poster: String?
    let initialEp: String?
    let initialServerType: String?
    let initialPositionSec: Double?
    let initialDurationSec: Double?
    let episodePositions: [String: CinemaEpisodeProgress]?
    let directStreamURL: String?
    let directStreamType: String?

    init(
        slug: String,
        sourceId: String = "3d4k",
        sourceName: String? = nil,
        sources: [CinemaSourceItem] = [],
        title: String,
        poster: String? = nil,
        initialEp: String? = nil,
        initialServerType: String? = nil,
        initialPositionSec: Double? = nil,
        initialDurationSec: Double? = nil,
        episodePositions: [String: CinemaEpisodeProgress]? = nil,
        directStreamURL: String? = nil,
        directStreamType: String? = nil
    ) {
        self.slug = slug
        self.sourceId = sourceId
        self.sourceName = sourceName
        self.sources = sources
        self.title = title
        self.poster = poster
        self.initialEp = initialEp
        self.initialServerType = initialServerType
        self.initialPositionSec = initialPositionSec
        self.initialDurationSec = initialDurationSec
        self.episodePositions = episodePositions
        self.directStreamURL = directStreamURL
        self.directStreamType = directStreamType
    }
}

private func cinemaQueryEncode(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&+=?#/")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

private func shortCinemaSourceTag(_ rawName: String?, fallbackId: String? = nil) -> String {
    let trimmed = (rawName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
        let head = trimmed.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? trimmed
        if head.lowercased().contains("hoạt hình") { return "3D · 4K" }
        if head.count > 13 { return String(head.prefix(12)) + "…" }
        return head.uppercased()
    }
    switch fallbackId {
    case "3d4k": return "3D · 4K"
    case "motchill": return "MOTCHILL"
    default: return (fallbackId ?? "WEB").uppercased()
    }
}

// MARK: - Main Cinema Browse Screen (Netflix Style)

struct CinemaView: View {
    var showBackButton: Bool = false
    @EnvironmentObject private var store: HubStore
    @Environment(\.dismiss) private var dismiss

    @State private var sources: [CinemaSourceItem] = [
        CinemaSourceItem(id: "3d4k", name: "Hoạt Hình 3D · 4K", url: "", builtIn: true),
        CinemaSourceItem(id: "motchill", name: "Motchill · Phim Bộ & Lẻ", url: "https://motchillhay.net", builtIn: true)
    ]
    @State private var activeSourceId: String = UserDefaults.standard.string(forKey: "nh_cinema_active_source_v1") ?? "3d4k"

    @State private var featured: CinemaMovieItem? = nil
    @State private var continueWatching: [CinemaHistoryItem] = []
    @State private var latestItems: [CinemaMovieItem] = []
    @State private var popularItems: [CinemaMovieItem] = []
    @State private var completedItems: [CinemaMovieItem] = []

    @State private var activeCategory: CinemaCategory = .latest
    @State private var categoryPages: [CinemaCategory: Int] = [.latest: 1, .popular: 1, .completed: 1]
    @State private var isLoadingHome: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMsg: String? = nil

    @State private var searchText: String = ""
    @State private var searchResults: [CinemaMovieItem] = []
    @State private var searchSourceFilter: String = "all"
    @State private var isSearching: Bool = false
    @State private var searchTask: Task<Void, Never>? = nil

    @State private var showAddSourceSheet: Bool = false
    @State private var customURLInput: String = ""
    @State private var customNameInput: String = ""
    @State private var isResolvingLink: Bool = false
    @State private var linkErrorMsg: String? = nil

    private var cacheKey: String { "nh_cinema_home_cache_v2_\(activeSourceId)" }

    private var isURLQuery: Bool {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
    }

    private let threeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var activeGridItems: [CinemaMovieItem] {
        switch activeCategory {
        case .latest: return latestItems
        case .popular: return popularItems
        case .completed: return completedItems
        }
    }

    private var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(spacing: 0) {
                topBar
                sourceSwitcherBar
                searchBar

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if let err = errorMsg, latestItems.isEmpty && !isSearchActive {
                            errorCard(err)
                        }

                        if isSearchActive {
                            searchResultsSection
                        } else {
                            if let hero = featured {
                                heroFeaturedCard(hero)
                            } else if isLoadingHome {
                                heroSkeleton
                            }

                            if !continueWatching.isEmpty {
                                continueWatchingSection
                            }

                            if !popularItems.isEmpty {
                                trendingRailSection
                            }

                            categoryGridSection
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 34)
                }
                .refreshable {
                    await loadHome(silent: false)
                }
            }

            CyberScanlines(opacity: 0.06)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            restoreCachedHome()
        }
        .task {
            await loadHome(silent: !latestItems.isEmpty)
        }
        .onChange(of: searchText) { newValue in
            scheduleSearch(newValue)
        }
        .sheet(isPresented: $showAddSourceSheet) {
            addSourceSheet
        }
    }

    // MARK: - Top Navigation Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if showBackButton {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("LUI")
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.cyan)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("// HUNG.NEXUS · RẠP PHIM")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.red)
                Text("RẠP PHIM 4K")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(CyberTheme.headerInk)
            }

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(CyberTheme.green)
                    .frame(width: 6.5, height: 6.5)
                Text("KHÔNG QC")
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .foregroundStyle(CyberTheme.green)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(CyberChamferShape(cut: 7).fill(CyberTheme.cardBg))
            .overlay(CyberChamferShape(cut: 7).stroke(CyberTheme.green.opacity(0.45), lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - Multi-Source Web Switcher & Add-Link Strip

    private var sourceSwitcherBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sources) { src in
                    let isSelected = src.id == activeSourceId
                    Button {
                        switchSource(src.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: src.id == "3d4k" ? "cube.transparent.fill" : "film.fill")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(src.name)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? selectedPillInk : CyberTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(isSelected ? CyberTheme.cyan : CyberTheme.cardBg))
                        .overlay(Capsule().stroke(isSelected ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if src.builtIn != true {
                            Button(role: .destructive) {
                                Task { await removeSource(id: src.id) }
                            } label: {
                                Label("Xóa nguồn phim này", systemImage: "trash")
                            }
                        }
                    }
                }

                Button {
                    linkErrorMsg = nil
                    showAddSourceSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("Thêm web / Dán link")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(CyberTheme.red)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(CyberTheme.cardBg))
                    .overlay(Capsule().stroke(CyberTheme.red.opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 8)
    }

    // MARK: - Search & Paste-Link Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: isURLQuery ? "link" : "magnifyingglass")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isURLQuery ? CyberTheme.cyan : CyberTheme.muted)

            TextField("Tìm phim hoặc dán link web / link phim...", text: $searchText)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(CyberTheme.textPrimary)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.go)
                .onSubmit {
                    if isURLQuery {
                        Task { await resolvePastedURL(searchText) }
                    }
                }

            if isSearching || isResolvingLink {
                ProgressView()
                    .controlSize(.small)
                    .tint(CyberTheme.cyan)
            } else if !searchText.isEmpty {
                Button {
                    searchText = ""
                    searchResults = []
                    linkErrorMsg = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CyberTheme.muted)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    pasteFromClipboardAndResolve()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 11, weight: .bold))
                        Text("Dán link")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(CyberTheme.cyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(CyberTheme.cardAlt))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg))
        .overlay(CyberChamferShape(cut: 9).stroke(isURLQuery ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    // MARK: - Add Website / Direct Link Sheet

    private var addSourceSheet: some View {
        ZStack {
            SolarCyberBackdrop()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("// MỞ RỘNG KHO PHIM")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.cyan)
                        Text("THÊM TRANG WEB / DÁN LINK PHIM")
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .foregroundStyle(CyberTheme.headerInk)
                    }
                    Spacer()
                    Button {
                        showAddSourceSheet = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(CyberTheme.muted)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Đường dẫn trang phim hoặc tập phim")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(CyberTheme.textPrimary)

                    HStack(spacing: 8) {
                        TextField("https://motchillhay.net/ ...", text: $customURLInput)
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .keyboardType(.URL)

                        Button {
                            if let clip = UIPasteboard.general.string {
                                customURLInput = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Text("Dán")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(CyberTheme.cyan)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(CyberTheme.cardAlt))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg))
                    .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cardBorder, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Tên hiển thị (tùy chọn, bỏ trống sẽ tự nhận diện)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(CyberTheme.textPrimary)

                    TextField("Ví dụ: Motchill, Phim Mới...", text: $customNameInput)
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg))
                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cardBorder, lineWidth: 1))
                }

                if let err = linkErrorMsg {
                    Text(err)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CyberTheme.red)
                }

                Text("• Dán link trang chủ (ví dụ https://motchillhay.net/) để thêm nguồn phim mới vào danh sách.\n• Dán thẳng link bộ phim / tập phim hoặc link .m3u8 / .mp4 để mở xem ngay không quảng cáo.")
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(CyberTheme.muted)

                Button {
                    Task {
                        await resolvePastedURL(customURLInput, customName: customNameInput, closeSheetOnSuccess: true)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isResolvingLink {
                            ProgressView().controlSize(.small).tint(selectedPillInk)
                        } else {
                            Image(systemName: "play.rectangle.fill")
                                .font(.system(size: 14, weight: .bold))
                        }
                        Text(isResolvingLink ? "Đang kết nối trang web..." : "Thêm nguồn / Mở xem ngay")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(selectedPillInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(CyberChamferShape(cut: 9).fill(CyberTheme.cyan))
                }
                .buttonStyle(.plain)
                .disabled(isResolvingLink || customURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(16)
        }
        .presentationDetents([.medium])
    }

    // MARK: - Netflix Hero Banner

    private func heroFeaturedCard(_ movie: CinemaMovieItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            CachedAsyncImage(url: URL(string: movie.poster ?? ""), contentMode: .fill) {
                Rectangle()
                    .fill(CyberTheme.cardAlt)
                    .overlay(ProgressView().tint(CyberTheme.cyan))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 310)
            .clipped()

            LinearGradient(
                colors: [
                    Color.black.opacity(0.05),
                    Color.black.opacity(0.32),
                    Color.black.opacity(0.88)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("ĐỀ XUẤT HÔM NAY")
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(CyberTheme.red))

                    if movie.is4K == true {
                        Text("4K UHD")
                            .font(.system(size: 9.5, weight: .black, design: .monospaced))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.yellow))
                    }

                    if let ep = movie.episodeText, !ep.isEmpty {
                        Text(ep)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.white.opacity(0.20)))
                    }
                }

                Text(movie.title)
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)

                if let orig = movie.originalTitle, !orig.isEmpty {
                    Text(orig)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.78))
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    Button {
                        openMovie(movie)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .black))
                            Text("XEM NGAY")
                                .font(.system(size: 13, weight: .black, design: .rounded))
                        }
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                    }
                    .buttonStyle(.plain)

                    Button {
                        openMovie(movie)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 13, weight: .bold))
                            Text("Chọn tập")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.22)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.32), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(CyberTheme.cardBorder, lineWidth: 1)
        )
        .onTapGesture {
            openMovie(movie)
        }
    }

    private var heroSkeleton: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(CyberTheme.cardBg)
            .frame(height: 280)
            .overlay(
                VStack(spacing: 10) {
                    ProgressView().tint(CyberTheme.cyan)
                    Text("Đang tải kho phim 4K...")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CyberTheme.muted)
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(CyberTheme.cardBorder, lineWidth: 1))
    }

    // MARK: - Continue Watching Carousel

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            CyberSectionHeader(
                title: "// TIẾP TỤC XEM",
                trailing: "\(continueWatching.count) PHIM",
                accent: CyberTheme.cyan
            )

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 11) {
                    ForEach(continueWatching) { item in
                        Button {
                            store.hapticImpact(.light)
                            let targetSrc = item.sourceId ?? activeSourceId
                            presentCinemaPlayer(CinemaLaunchTarget(
                                slug: item.slug,
                                sourceId: targetSrc,
                                sourceName: item.sourceName ?? sources.first(where: { $0.id == targetSrc })?.name,
                                sources: sources,
                                title: item.title,
                                poster: item.poster,
                                initialEp: item.ep,
                                initialServerType: item.serverType,
                                initialPositionSec: item.positionSec,
                                initialDurationSec: item.durationSec,
                                episodePositions: item.episodePositions
                            ))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    CachedAsyncImage(url: URL(string: item.poster ?? ""), contentMode: .fill) {
                                        Rectangle().fill(CyberTheme.cardAlt)
                                    }
                                    .frame(width: 132, height: 184)
                                    .clipped()

                                    LinearGradient(
                                        colors: [.clear, Color.black.opacity(0.84)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )

                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 34))
                                        .foregroundStyle(Color.white.opacity(0.92))
                                        .shadow(radius: 6)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                                    VStack {
                                        HStack {
                                            Spacer()
                                            let badge = shortCinemaSourceTag(
                                                item.sourceName ?? sources.first(where: { $0.id == (item.sourceId ?? "") })?.name,
                                                fallbackId: item.sourceId
                                            )
                                            Text(badge)
                                                .font(.system(size: 8, weight: .black, design: .monospaced))
                                                .foregroundStyle(Color.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2.5)
                                                .background(Capsule().fill(Color.black.opacity(0.68)))
                                        }
                                        Spacer()
                                    }
                                    .padding(6)

                                    VStack(alignment: .leading, spacing: 4) {
                                        let targetSrc = item.sourceId ?? activeSourceId
                                        let localEntry = CinemaProgressStore.load(sourceId: targetSrc, slug: item.slug, ep: item.ep)
                                        let savedPos = max(localEntry?.positionSec ?? 0, item.positionSec ?? 0)
                                        let savedDur = max(localEntry?.durationSec ?? 0, item.durationSec ?? 0)
                                        let progressFrac: CGFloat = (savedPos > 0 && savedDur > 10)
                                            ? CGFloat(min(1.0, max(0.05, savedPos / savedDur)))
                                            : 0.12
                                        let epText = item.epLabel?.isEmpty == false ? (item.epLabel ?? item.ep) : item.ep

                                        Text(savedPos >= 5 ? "\(epText) · \(formatCinemaClock(savedPos))" : epText)
                                            .font(.system(size: 9.5, weight: .black, design: .rounded).monospacedDigit())
                                            .foregroundStyle(Color.white)
                                            .lineLimit(1)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(CyberTheme.red))

                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.white.opacity(0.28))
                                                Capsule().fill(CyberTheme.red).frame(width: geo.size.width * progressFrac)
                                            }
                                        }
                                        .frame(height: 3)
                                    }
                                    .padding(8)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(CyberTheme.cardBorder, lineWidth: 0.9)
                                )

                                Text(item.title)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 132, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                Task { await removeHistory(slug: item.slug, sourceId: item.sourceId ?? activeSourceId) }
                            } label: {
                                Label("Xóa khỏi lịch sử xem", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    // MARK: - Trending Top-10 Rail

    private var trendingRailSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            CyberSectionHeader(
                title: "// TOP XEM NHIỀU",
                trailing: "HOT",
                accent: CyberTheme.orange
            )

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 11) {
                    ForEach(Array(popularItems.prefix(10).enumerated()), id: \.element.slug) { idx, movie in
                        Button {
                            openMovie(movie)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                ZStack(alignment: .topLeading) {
                                    CachedAsyncImage(url: URL(string: movie.poster ?? ""), contentMode: .fill) {
                                        Rectangle().fill(CyberTheme.cardAlt)
                                    }
                                    .frame(width: 114, height: 162)
                                    .clipped()

                                    LinearGradient(
                                        colors: [.clear, Color.black.opacity(0.75)],
                                        startPoint: .center,
                                        endPoint: .bottom
                                    )

                                    Text("#\(idx + 1)")
                                        .font(.system(size: 11, weight: .black, design: .monospaced))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(idx < 3 ? CyberTheme.red : Color.black.opacity(0.68))
                                        )
                                        .padding(6)

                                    VStack {
                                        Spacer()
                                        HStack {
                                            if let ep = movie.episodeText, !ep.isEmpty {
                                                Text(ep)
                                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                                    .foregroundStyle(Color.white)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.bottom, 6)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(CyberTheme.cardBorder, lineWidth: 0.9)
                                )

                                Text(movie.title)
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 114, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    // MARK: - Category Filter Tabs + 3-Column Netflix Poster Grid

    private var categoryGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(CinemaCategory.allCases) { cat in
                    let selected = activeCategory == cat
                    Button {
                        store.hapticImpact(.light)
                        withAnimation(.easeInOut(duration: 0.18)) {
                            activeCategory = cat
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: cat.icon)
                                .font(.system(size: 11, weight: .bold))
                            Text(categoryTitle(cat))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(selected ? selectedPillInk : CyberTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(selected ? CyberTheme.cyan : CyberTheme.cardBg)
                        )
                        .overlay(
                            Capsule()
                                .stroke(selected ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if activeGridItems.isEmpty && isLoadingHome {
                HStack {
                    Spacer()
                    ProgressView().tint(CyberTheme.cyan)
                    Spacer()
                }
                .padding(.vertical, 30)
            } else {
                LazyVGrid(columns: threeColumns, spacing: 12) {
                    ForEach(activeGridItems) { movie in
                        posterGridTile(movie)
                    }
                }

                if !activeGridItems.isEmpty {
                    Button {
                        Task { await loadMoreCategory() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                            } else {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            Text(isLoadingMore ? "Đang tải thêm phim..." : "Tải thêm phim")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(CyberTheme.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CyberChamferShape(cut: 9).fill(CyberTheme.cardBg))
                        .overlay(CyberChamferShape(cut: 9).stroke(CyberTheme.cyan.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingMore)
                    .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - Search Results Grid

    private var filteredSearchResults: [CinemaMovieItem] {
        if searchSourceFilter == "all" { return searchResults }
        return searchResults.filter { ($0.sourceId ?? "3d4k") == searchSourceFilter }
    }

    private var searchSourceGroups: [(id: String, name: String, count: Int)] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for item in searchResults {
            let sid = item.sourceId ?? "3d4k"
            counts[sid, default: 0] += 1
            if let sn = item.sourceName, !sn.isEmpty {
                names[sid] = sn
            }
        }
        var out: [(id: String, name: String, count: Int)] = []
        for src in sources {
            if let c = counts[src.id], c > 0 {
                out.append((id: src.id, name: src.name, count: c))
            }
        }
        for (sid, c) in counts where !out.contains(where: { $0.id == sid }) && c > 0 {
            out.append((id: sid, name: names[sid] ?? sid.uppercased(), count: c))
        }
        return out
    }

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isURLQuery {
                Button {
                    Task { await resolvePastedURL(searchText) }
                } label: {
                    CyberPanelCard(accent: CyberTheme.cyan, cut: 11, paddingH: 14, paddingV: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "link.badge.plus")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(CyberTheme.cyan)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Mở trực tiếp từ đường dẫn đã dán")
                                    .font(.system(size: 13.5, weight: .black, design: .rounded))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(CyberTheme.cyan)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isResolvingLink {
                                ProgressView().controlSize(.small).tint(CyberTheme.cyan)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CyberTheme.cyan)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)

                if let err = linkErrorMsg {
                    Text(err)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CyberTheme.red)
                }
            }

            CyberSectionHeader(
                title: "// KẾT QUẢ TÌM KIẾM ĐA NGUỒN",
                trailing: isSearching ? "ĐANG TÌM..." : "\(filteredSearchResults.count) PHIM",
                accent: CyberTheme.cyan
            )

            if !searchResults.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        let allSel = searchSourceFilter == "all"
                        Button {
                            searchSourceFilter = "all"
                        } label: {
                            Text("Tất cả nguồn (\(searchResults.count))")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(allSel ? selectedPillInk : CyberTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(allSel ? CyberTheme.cyan : CyberTheme.cardBg))
                                .overlay(Capsule().stroke(allSel ? CyberTheme.cyan : CyberTheme.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        ForEach(searchSourceGroups, id: \.id) { grp in
                            let sel = searchSourceFilter == grp.id
                            Button {
                                searchSourceFilter = grp.id
                            } label: {
                                Text("\(grp.name) (\(grp.count))")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(sel ? selectedPillInk : CyberTheme.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(sel ? CyberTheme.orange : CyberTheme.cardBg))
                                    .overlay(Capsule().stroke(sel ? CyberTheme.orange : CyberTheme.cardBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if isSearching && searchResults.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        ProgressView().tint(CyberTheme.cyan)
                        Text("Đang tìm \"\(searchText)\" trên tất cả nguồn web...")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(CyberTheme.muted)
                    }
                    Spacer()
                }
                .padding(.vertical, 40)
            } else if filteredSearchResults.isEmpty && !isURLQuery {
                CyberPanelCard(accent: CyberTheme.muted, cut: 11, paddingH: 14, paddingV: 20) {
                    VStack(spacing: 6) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 26))
                            .foregroundStyle(CyberTheme.muted)
                        Text("Không tìm thấy phim phù hợp")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(CyberTheme.textPrimary)
                        Text("Thử từ khóa khác hoặc bấm \"Dán link\" ở thanh tìm kiếm để mở trang web / link phim bất kỳ")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(CyberTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else if !filteredSearchResults.isEmpty {
                LazyVGrid(columns: threeColumns, spacing: 12) {
                    ForEach(filteredSearchResults) { movie in
                        posterGridTile(movie, showSourceBadge: true)
                    }
                }
            }
        }
    }

    // MARK: - Reusable Movie Poster Tile

    private func posterGridTile(_ movie: CinemaMovieItem, showSourceBadge: Bool = false) -> some View {
        Button {
            openMovie(movie)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .bottomLeading) {
                    CachedAsyncImage(url: URL(string: movie.poster ?? ""), contentMode: .fill) {
                        Rectangle()
                            .fill(CyberTheme.cardAlt)
                            .overlay(
                                Image(systemName: "film")
                                    .font(.system(size: 18))
                                    .foregroundStyle(CyberTheme.muted.opacity(0.6))
                            )
                    }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .clipped()

                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.80)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    VStack {
                        HStack(spacing: 4) {
                            if movie.is4K == true {
                                Text("4K")
                                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(Color.black)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.yellow))
                            }
                            Spacer()
                            if showSourceBadge {
                                let badge = shortCinemaSourceTag(
                                    movie.sourceName ?? sources.first(where: { $0.id == (movie.sourceId ?? "") })?.name,
                                    fallbackId: movie.sourceId
                                )
                                Text(badge)
                                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(CyberTheme.cyan.opacity(0.90)))
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        HStack {
                            if let ep = movie.episodeText, !ep.isEmpty {
                                Text(ep.replacingOccurrences(of: " [4K]", with: ""))
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.white)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .padding(6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(CyberTheme.cardBorder, lineWidth: 0.8)
                )

                Text(movie.title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(CyberTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func errorCard(_ msg: String) -> some View {
        CyberPanelCard(accent: CyberTheme.red, cut: 10, paddingH: 12, paddingV: 12) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(CyberTheme.red)
                Text(msg)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(CyberTheme.textPrimary)
                Spacer()
                Button("Thử lại") {
                    Task { await loadHome(silent: false) }
                }
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(CyberTheme.cyan)
            }
        }
    }

    private var selectedPillInk: Color {
        let theme = AppThemeManager.current
        return (theme.isLightBackdrop || theme == .ps5) ? Color.white : CyberTheme.bg
    }

    // MARK: - Actions & Networking

    private func categoryTitle(_ cat: CinemaCategory) -> String {
        if activeSourceId == "3d4k" {
            return cat.title
        }
        switch cat {
        case .latest: return "Mới cập nhật"
        case .popular: return "Phim bộ"
        case .completed: return "Phim lẻ"
        }
    }

    private func switchSource(_ newId: String) {
        guard newId != activeSourceId else { return }
        store.hapticImpact(.light)
        activeSourceId = newId
        UserDefaults.standard.set(newId, forKey: "nh_cinema_active_source_v1")
        searchText = ""
        searchResults = []
        errorMsg = nil
        featured = nil
        latestItems = []
        popularItems = []
        completedItems = []
        restoreCachedHome()
        Task { await loadHome(silent: !latestItems.isEmpty) }
    }

    private func openMovie(_ movie: CinemaMovieItem) {
        store.hapticImpact(.light)
        let targetSource = movie.sourceId ?? activeSourceId
        let targetSrcName = movie.sourceName ?? sources.first(where: { $0.id == targetSource })?.name
        let saved = continueWatching.first(where: { $0.slug == movie.slug && ($0.sourceId ?? "3d4k") == targetSource })
        presentCinemaPlayer(CinemaLaunchTarget(
            slug: movie.slug,
            sourceId: targetSource,
            sourceName: targetSrcName,
            sources: sources,
            title: itemTitleClean(movie.title),
            poster: movie.poster,
            initialEp: saved?.ep,
            initialServerType: saved?.serverType,
            initialPositionSec: saved?.positionSec,
            initialDurationSec: saved?.durationSec,
            episodePositions: saved?.episodePositions
        ))
    }

    private func itemTitleClean(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func presentCinemaPlayer(_ target: CinemaLaunchTarget) {
        CinemaPresentationCoordinator.shared.present(
            target: target,
            store: store
        ) { updatedHistory in
            continueWatching = updatedHistory
        }
    }

    private func restoreCachedHome() {
        guard latestItems.isEmpty,
              let data = UserDefaults.standard.data(forKey: cacheKey),
              let cached = try? JSONDecoder().decode(CinemaHomeResponse.self, from: data) else {
            return
        }
        applyHome(cached)
    }

    private func applyHome(_ res: CinemaHomeResponse) {
        if let list = res.sources, !list.isEmpty {
            sources = list
        }
        featured = res.featured
        continueWatching = res.continueWatching ?? []
        latestItems = res.latest ?? []
        popularItems = res.popular ?? []
        completedItems = res.completed ?? []
        categoryPages = [.latest: 1, .popular: 1, .completed: 1]
    }

    private func loadHome(silent: Bool) async {
        if !silent { isLoadingHome = true }
        errorMsg = nil
        let srcEnc = cinemaQueryEncode(activeSourceId)
        do {
            let res: CinemaHomeResponse = try await store.api.get("/api/cinema/home?sourceId=\(srcEnc)")
            applyHome(res)
            if let data = try? JSONEncoder().encode(res) {
                UserDefaults.standard.set(data, forKey: cacheKey)
            }
        } catch {
            if latestItems.isEmpty {
                errorMsg = error.localizedDescription
            }
        }
        isLoadingHome = false
    }

    private func loadMoreCategory() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        let cat = activeCategory
        let nextPage = (categoryPages[cat] ?? 1) + 1
        let srcEnc = cinemaQueryEncode(activeSourceId)
        do {
            let res: CinemaListResponse = try await store.api.get("/api/cinema/list?sourceId=\(srcEnc)&category=\(cat.rawValue)&page=\(nextPage)")
            let incoming = res.items ?? []
            if !incoming.isEmpty {
                categoryPages[cat] = nextPage
                switch cat {
                case .latest:
                    let existing = Set(latestItems.map(\.slug))
                    latestItems.append(contentsOf: incoming.filter { !existing.contains($0.slug) })
                case .popular:
                    let existing = Set(popularItems.map(\.slug))
                    popularItems.append(contentsOf: incoming.filter { !existing.contains($0.slug) })
                case .completed:
                    let existing = Set(completedItems.map(\.slug))
                    completedItems.append(contentsOf: incoming.filter { !existing.contains($0.slug) })
                }
            }
        } catch {}
        isLoadingMore = false
    }

    private func scheduleSearch(_ raw: String) {
        searchTask?.cancel()
        linkErrorMsg = nil
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            isSearching = false
            searchResults = []
            searchSourceFilter = "all"
            return
        }
        if q.lowercased().hasPrefix("http://") || q.lowercased().hasPrefix("https://") {
            isSearching = false
            searchResults = []
            searchSourceFilter = "all"
            return
        }
        isSearching = true
        searchSourceFilter = "all"
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 340_000_000)
            guard !Task.isCancelled else { return }
            let encoded = cinemaQueryEncode(q)
            do {
                let res: CinemaSearchResponse = try await store.api.get("/api/cinema/search?sourceId=all&q=\(encoded)")
                guard !Task.isCancelled else { return }
                searchResults = res.items ?? []
            } catch {
                guard !Task.isCancelled else { return }
                searchResults = []
            }
            isSearching = false
        }
    }

    private func pasteFromClipboardAndResolve() {
        let clip = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if clip.lowercased().hasPrefix("http://") || clip.lowercased().hasPrefix("https://") {
            customURLInput = clip
            Task { await resolvePastedURL(clip) }
        } else {
            customURLInput = clip
            linkErrorMsg = nil
            showAddSourceSheet = true
        }
    }

    private func resolvePastedURL(_ rawURL: String, customName: String = "", closeSheetOnSuccess: Bool = false) async {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isResolvingLink else { return }
        isResolvingLink = true
        linkErrorMsg = nil
        do {
            let payload: [String: Any] = ["url": trimmed]
            let trimmedName = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedName.isEmpty {
                // Pre-register custom display name if adding a named website
                let added: CinemaSourcesResponse = try await store.api.post("/api/cinema/sources", body: ["url": trimmed, "name": trimmedName])
                if let list = added.sources, !list.isEmpty { sources = list }
            }
            let res: CinemaResolveURLResponse = try await store.api.post("/api/cinema/resolve-url", body: payload)
            if let list = res.sources, !list.isEmpty {
                sources = list
            }

            if res.kind == "direct_stream", let streamUrl = res.streamUrl {
                isResolvingLink = false
                if closeSheetOnSuccess { showAddSourceSheet = false }
                searchText = ""
                let directCleanURL = (res.cleanStreamPath.flatMap { store.api.url(for: $0)?.absoluteString }) ?? streamUrl
                presentCinemaPlayer(CinemaLaunchTarget(
                    slug: "direct",
                    sourceId: activeSourceId,
                    sourceName: sources.first(where: { $0.id == activeSourceId })?.name,
                    sources: sources,
                    title: res.title ?? "Video trực tiếp",
                    directStreamURL: directCleanURL,
                    directStreamType: res.streamType ?? "m3u8"
                ))
                return
            }

            if res.kind == "movie", let slug = res.slug, !slug.isEmpty {
                let resolvedSrcId = res.sourceId ?? res.source?.id ?? activeSourceId
                if closeSheetOnSuccess { showAddSourceSheet = false }
                searchText = ""
                customURLInput = ""
                customNameInput = ""
                isResolvingLink = false
                if resolvedSrcId != activeSourceId {
                    activeSourceId = resolvedSrcId
                    UserDefaults.standard.set(resolvedSrcId, forKey: "nh_cinema_active_source_v1")
                    Task { await loadHome(silent: true) }
                }
                presentCinemaPlayer(CinemaLaunchTarget(
                    slug: slug,
                    sourceId: resolvedSrcId,
                    sourceName: res.source?.name ?? sources.first(where: { $0.id == resolvedSrcId })?.name,
                    sources: sources,
                    title: res.title ?? slug,
                    poster: res.poster,
                    initialEp: res.initialEp,
                    initialServerType: nil
                ))
                return
            }

            // Website catalog source
            let newSourceId = res.sourceId ?? res.source?.id ?? activeSourceId
            isResolvingLink = false
            if closeSheetOnSuccess { showAddSourceSheet = false }
            searchText = ""
            customURLInput = ""
            customNameInput = ""
            activeSourceId = newSourceId
            UserDefaults.standard.set(newSourceId, forKey: "nh_cinema_active_source_v1")
            featured = nil
            latestItems = []
            popularItems = []
            completedItems = []
            await loadHome(silent: false)
        } catch {
            linkErrorMsg = error.localizedDescription
            isResolvingLink = false
        }
    }

    private func removeSource(id: String) async {
        let enc = cinemaQueryEncode(id)
        if let res: CinemaSourcesResponse = try? await store.api.delete("/api/cinema/sources?id=\(enc)"),
           let updated = res.sources, !updated.isEmpty {
            sources = updated
            if activeSourceId == id, let fallback = updated.first?.id {
                switchSource(fallback)
            }
        }
    }

    private func removeHistory(slug: String, sourceId: String) async {
        let encoded = cinemaQueryEncode(slug)
        let srcEnc = cinemaQueryEncode(sourceId)
        if let res: CinemaHistoryResponse = try? await store.api.delete("/api/cinema/history?slug=\(encoded)&sourceId=\(srcEnc)"),
           let updated = res.history {
            continueWatching = updated
        }
    }
}

enum CinemaSeekSide {
    case left
    case right
}

// MARK: - Locked-Landscape Cinema Presentation Controller

final class LandscapeCinemaHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var shouldAutorotate: Bool { true }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        isModalInPresentation = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        AppOrientationDelegate.lockLandscape()
        setNeedsUpdateOfSupportedInterfaceOrientations()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }
}

@MainActor
final class CinemaPresentationCoordinator {
    static let shared = CinemaPresentationCoordinator()
    private weak var presentedVC: UIViewController?
    private var wantsPresented: Bool = false

    private func findKeyRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let keyWin = scene.windows.first(where: { $0.isKeyWindow }), let root = keyWin.rootViewController {
                return root
            }
            if let firstWin = scene.windows.first, let root = firstWin.rootViewController {
                return root
            }
        }
        return nil
    }

    func present(
        target: CinemaLaunchTarget,
        store: HubStore,
        onHistoryUpdated: @escaping ([CinemaHistoryItem]) -> Void
    ) {
        wantsPresented = true
        if let existing = presentedVC, !existing.isBeingDismissed, existing.presentingViewController != nil {
            AppOrientationDelegate.lockLandscape()
            return
        }
        guard let root = findKeyRootViewController() else { return }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed {
            top = next
        }

        AppOrientationDelegate.lockLandscape()
        let content = CinemaDetailPlayerView(
            target: target,
            onHistoryUpdated: onHistoryUpdated,
            onClose: { [weak self] in
                self?.dismiss()
            }
        )
        .environmentObject(store)

        let vc = LandscapeCinemaHostingController(rootView: content)
        vc.modalPresentationStyle = .fullScreen
        presentedVC = vc
        top.present(vc, animated: false) {
            AppOrientationDelegate.lockLandscape()
        }
    }

    func dismiss() {
        wantsPresented = false
        AppOrientationDelegate.orientationLock = .allButUpsideDown

        let targetVC = presentedVC
        presentedVC = nil

        guard let vc = targetVC, !vc.isBeingDismissed else {
            AppOrientationDelegate.unlockToPortrait()
            return
        }

        let presenter = vc.presentingViewController
        (presenter ?? vc).dismiss(animated: false) { [weak self] in
            guard let self, !self.wantsPresented else { return }
            AppOrientationDelegate.unlockToPortrait()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, !self.wantsPresented, self.presentedVC == nil else { return }
            AppOrientationDelegate.unlockToPortrait()
        }
    }
}

// MARK: - Full-Screen Locked-Landscape Theatre Player Screen

struct CinemaDetailPlayerView: View {
    @EnvironmentObject private var store: HubStore

    let target: CinemaLaunchTarget
    let onHistoryUpdated: ([CinemaHistoryItem]) -> Void
    let onClose: () -> Void

    @State private var activeSourceId: String = ""
    @State private var activeSourceName: String = ""
    @State private var activeSlug: String = ""
    @State private var availableSources: [CinemaSourceItem] = []

    @State private var detail: CinemaDetailResponse? = nil
    @State private var isLoadingDetail: Bool = true
    @State private var detailError: String? = nil

    @State private var currentEpisode: CinemaEpisodeItem? = nil
    @State private var currentServerType: String = "vip4k"
    @State private var currentStreamType: String = "embed"
    @State private var subtitleURLString: String? = nil
    @State private var embedURL: URL? = nil
    @State private var embedReferer: String? = nil
    @State private var playerReloadNonce: UUID = UUID()
    @State private var resumeAtSeconds: Double = 0
    @State private var lastPlaybackSeconds: Double = 0
    @State private var videoDurationSeconds: Double = 0
    @State private var seekNonce: UUID = UUID()
    @State private var seekDeltaSeconds: Double = 0
    @State private var seekTargetSeconds: Double? = nil
    @State private var isFastForwarding: Bool = false
    @State private var isLoadingStream: Bool = false
    @State private var streamError: String? = nil

    @State private var showTopHUD: Bool = true
    @State private var showDrawer: Bool = false
    @State private var showFullSynopsis: Bool = false
    @State private var sortAscending: Bool = false
    @State private var selectedChunkIndex: Int = 0

    // Screen Lock (top-right corner)
    @State private var isScreenLocked: Bool = false
    @State private var showUnlockChip: Bool = false
    @State private var unlockHideTask: Task<Void, Never>? = nil

    // Horizontal Velocity Swipe-to-Seek & Bottom Progress Scrubbing
    @State private var isSwipeSeeking: Bool = false
    @State private var swipeStartSeconds: Double = 0
    @State private var swipeDeltaSeconds: Double = 0
    @State private var isScrubbingBar: Bool = false
    @State private var scrubTargetSeconds: Double = 0

    // Watch Timestamp Persistence
    @State private var serverEpisodePositions: [String: CinemaEpisodeProgress] = [:]
    @State private var lastServerSaveTime: Double = 0
    @State private var lastServerSaveDate: Date = .distantPast
    @State private var lastLocalSaveTime: Double = 0

    @State private var reconnectToast: String? = nil
    @State private var lastAutoRecoverDate: Date = .distantPast

    @State private var seekOverlaySide: CinemaSeekSide? = nil
    @State private var seekOverlayAccumulated: Int = 0
    @State private var pendingSeekDelta: Double = 0
    @State private var seekDebounceTask: Task<Void, Never>? = nil
    @State private var seekHideTask: Task<Void, Never>? = nil

    private let chunkSize = 40
    private let drawerEpisodeColumns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 4)

    private var sortedServers: [CinemaServerItem] {
        let raw = detail?.servers ?? []
        return raw.sorted { a, b in
            serverPriority(a.type) < serverPriority(b.type)
        }
    }

    private func serverPriority(_ type: String) -> Int {
        switch type.lowercased() {
        case "vip4k": return 0
        case "vip4kv2": return 1
        case "pro": return 2
        case "tiktik": return 3
        case "main": return 4
        case "vs": return 5
        case "embed": return 6
        case "embed_vs": return 7
        default: return 10
        }
    }

    private var currentServerLabel: String {
        sortedServers.first(where: { $0.type == currentServerType })?.label
            ?? currentServerType.uppercased()
    }

    private var ascendingEpisodes: [CinemaEpisodeItem] {
        let eps = detail?.episodes ?? []
        if eps.count <= 1 { return eps }
        let firstNum = eps.first?.number ?? 0
        let lastNum = eps.last?.number ?? 0
        return firstNum > lastNum ? Array(eps.reversed()) : eps
    }

    private var displayEpisodes: [CinemaEpisodeItem] {
        sortAscending ? ascendingEpisodes : Array(ascendingEpisodes.reversed())
    }

    private var episodeChunks: [[CinemaEpisodeItem]] {
        let list = displayEpisodes
        guard list.count > chunkSize else { return list.isEmpty ? [] : [list] }
        var out: [[CinemaEpisodeItem]] = []
        var i = 0
        while i < list.count {
            let end = min(i + chunkSize, list.count)
            out.append(Array(list[i..<end]))
            i = end
        }
        return out
    }

    private var visibleEpisodes: [CinemaEpisodeItem] {
        let chunks = episodeChunks
        guard !chunks.isEmpty else { return [] }
        let idx = min(max(0, selectedChunkIndex), chunks.count - 1)
        return chunks[idx]
    }

    private var previousEpisode: CinemaEpisodeItem? {
        guard let cur = currentEpisode,
              let idx = ascendingEpisodes.firstIndex(where: { $0.ep == cur.ep }),
              idx > 0 else { return nil }
        return ascendingEpisodes[idx - 1]
    }

    private var nextEpisode: CinemaEpisodeItem? {
        guard let cur = currentEpisode,
              let idx = ascendingEpisodes.firstIndex(where: { $0.ep == cur.ep }),
              idx + 1 < ascendingEpisodes.count else { return nil }
        return ascendingEpisodes[idx + 1]
    }

    private var effectiveSourceId: String {
        activeSourceId.isEmpty ? target.sourceId : activeSourceId
    }

    private var effectiveSlug: String {
        activeSlug.isEmpty ? target.slug : activeSlug
    }

    private var effectiveSources: [CinemaSourceItem] {
        if let list = detail?.sources, !list.isEmpty { return list }
        if !availableSources.isEmpty { return availableSources }
        return target.sources
    }

    private var effectiveSourceName: String {
        if !activeSourceName.isEmpty { return activeSourceName }
        if let n = detail?.sourceName, !n.isEmpty { return n }
        if let n = effectiveSources.first(where: { $0.id == effectiveSourceId })?.name, !n.isEmpty { return n }
        if let n = target.sourceName, !n.isEmpty { return n }
        return shortCinemaSourceTag(nil, fallbackId: effectiveSourceId)
    }

    private var clampedSwipeTargetSeconds: Double {
        let raw = swipeStartSeconds + swipeDeltaSeconds
        if videoDurationSeconds > 2 {
            return min(max(0, raw), max(0, videoDurationSeconds - 1))
        }
        return max(0, raw)
    }

    private var displayedSeconds: Double {
        if isScrubbingBar { return scrubTargetSeconds }
        if isSwipeSeeking { return clampedSwipeTargetSeconds }
        return lastPlaybackSeconds
    }

    private var progressRatio: Double {
        guard videoDurationSeconds > 1 else { return 0 }
        return min(max(displayedSeconds / videoDurationSeconds, 0), 1)
    }

    private var activeBtnInk: Color {
        let theme = AppThemeManager.current
        return (theme.isLightBackdrop || theme == .ps5) ? Color.white : CyberTheme.bg
    }

    var body: some View {
        ZStack {
            // 1. Edge-to-Edge Full-Screen Landscape Video Player
            Color.black.ignoresSafeArea()

            if let url = embedURL {
                CinemaPlayerWebView(
                    embedURL: url,
                    referer: embedReferer,
                    apiBaseURL: store.api.url(for: "/"),
                    streamType: currentStreamType,
                    subtitleURL: subtitleURLString,
                    reloadNonce: playerReloadNonce,
                    resumeSeconds: resumeAtSeconds,
                    seekNonce: seekNonce,
                    seekDeltaSeconds: seekDeltaSeconds,
                    seekTargetSeconds: seekTargetSeconds,
                    isFastForwarding: isFastForwarding,
                    onPlaybackTime: { secs, dur in
                        handlePlaybackTimeUpdate(secs: secs, dur: dur)
                    },
                    onAutoRecover: { secs in
                        handleAutoRecover(at: secs)
                    }
                )
                .ignoresSafeArea()
            } else {
                CachedAsyncImage(url: URL(string: detail?.poster ?? target.poster ?? ""), contentMode: .fill) {
                    Color.black
                }
                .opacity(0.28)
                .ignoresSafeArea()
            }

            // 1b. Protective Touch Overlay (Velocity Horizontal Swipe Seek, Double-Tap ±10s, 2.0x Hold, Lock-Safe)
            if embedURL != nil && !isLoadingStream && !isLoadingDetail && streamError == nil {
                CinemaTouchGestureOverlay(
                    isLocked: isScreenLocked,
                    onSingleTap: {
                        if isScreenLocked {
                            revealUnlockChipTemporarily()
                        } else {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showTopHUD.toggle()
                            }
                        }
                    },
                    onDoubleTapSeek: { delta in
                        guard !isScreenLocked else { return }
                        handleDoubleTapSeek(delta: delta)
                    },
                    onFastForwardChanged: { active in
                        guard !isScreenLocked || !active else { return }
                        if active != isFastForwarding {
                            if active {
                                store.hapticImpact(.medium)
                            }
                            withAnimation(.easeInOut(duration: 0.14)) {
                                isFastForwarding = active
                            }
                        }
                    },
                    onSwipeSeekBegan: {
                        guard !isScreenLocked else { return }
                        isFastForwarding = false
                        swipeStartSeconds = lastPlaybackSeconds
                        swipeDeltaSeconds = 0
                        withAnimation(.easeOut(duration: 0.12)) {
                            isSwipeSeeking = true
                        }
                        store.hapticImpact(.light)
                    },
                    onSwipeSeekDelta: { deltaStep in
                        guard !isScreenLocked, isSwipeSeeking else { return }
                        let nextDelta = swipeDeltaSeconds + deltaStep
                        if videoDurationSeconds > 2 {
                            let minDelta = -swipeStartSeconds
                            let maxDelta = max(0, videoDurationSeconds - 1 - swipeStartSeconds)
                            swipeDeltaSeconds = min(max(nextDelta, minDelta), maxDelta)
                        } else {
                            swipeDeltaSeconds = max(-swipeStartSeconds, nextDelta)
                        }
                    },
                    onSwipeSeekEnded: { committed in
                        guard isSwipeSeeking else { return }
                        let finalTarget = clampedSwipeTargetSeconds
                        let movedEnough = abs(finalTarget - swipeStartSeconds) >= 0.8
                        withAnimation(.easeOut(duration: 0.16)) {
                            isSwipeSeeking = false
                        }
                        if committed && !isScreenLocked && movedEnough {
                            commitSeekTo(finalTarget)
                            store.hapticImpact(.light)
                        }
                    }
                )
                .ignoresSafeArea()
            }

            // 1c. Gesture Feedback Badges (Swipe/Scrub Live Time Pill + 2.0x Hold-Right + Double-Tap ±10s)
            if (isSwipeSeeking || isScrubbingBar) && !isScreenLocked {
                let previewSec = isScrubbingBar ? scrubTargetSeconds : clampedSwipeTargetSeconds
                let deltaSec = isScrubbingBar ? (scrubTargetSeconds - lastPlaybackSeconds) : (clampedSwipeTargetSeconds - swipeStartSeconds)
                let isForward = deltaSec >= 0
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: isForward ? "forward.fill" : "backward.fill")
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(Color.yellow)
                        Text(formatClock(previewSec))
                            .font(.system(size: 24, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(Color.white)
                        if videoDurationSeconds > 1 {
                            Text("/ \(formatClock(videoDurationSeconds))")
                                .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.74))
                        }
                    }
                    Text("\(isForward ? "+" : "-")\(formatClock(abs(deltaSec)))")
                        .font(.system(size: 12.5, weight: .black, design: .monospaced).monospacedDigit())
                        .foregroundStyle(isForward ? Color.yellow : CyberTheme.cyan)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.76)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.24), lineWidth: 1))
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if isFastForwarding && !isScreenLocked {
                VStack {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 12, weight: .black))
                        Text("Đang tua nhanh 2.0x")
                            .font(.system(size: 12.5, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.76)))
                    .overlay(Capsule().stroke(Color.yellow.opacity(0.75), lineWidth: 1))
                    .padding(.top, showTopHUD ? 92 : 18)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if let side = seekOverlaySide, seekOverlayAccumulated != 0, !isScreenLocked, !isSwipeSeeking {
                HStack {
                    if side == .right { Spacer() }
                    VStack(spacing: 5) {
                        Image(systemName: side == .left ? "gobackward.10" : "goforward.10")
                            .font(.system(size: 26, weight: .bold))
                        Text(side == .left ? "-\(abs(seekOverlayAccumulated)) giây" : "+\(abs(seekOverlayAccumulated)) giây")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.66)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 1))
                    .padding(.horizontal, 48)
                    if side == .left { Spacer() }
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            // 2. Loading / Error Overlays
            if isLoadingStream || isLoadingDetail {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.large)
                            .tint(Color.white)
                        Text(isLoadingDetail ? "Đang mở phim..." : "Đang kết nối luồng phát...")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                    }
                }
                .allowsHitTesting(false)
            } else if let streamError {
                ZStack {
                    Color.black.opacity(0.80).ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "play.slash.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(CyberTheme.orange)
                        Text(streamError)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                        HStack(spacing: 12) {
                            Button {
                                if let ep = currentEpisode {
                                    Task { await playEpisode(ep, serverType: currentServerType, forceReload: true, resumeAt: lastPlaybackSeconds) }
                                }
                            } label: {
                                Text("Thử tải lại")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.black)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(Color.white))
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    showDrawer = true
                                }
                            } label: {
                                Text("Đổi máy chủ")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(Color.white.opacity(0.22)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 3. Subtle Auto-Reconnect Toast Pill
            if let toast = reconnectToast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.white)
                        Text(toast)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.78)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                    .padding(.bottom, 54)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // 4. Compact Floating Top HUD Bar (with Top-Right Screen Lock Button)
            VStack(spacing: 6) {
                if isScreenLocked {
                    if showUnlockChip {
                        lockedTopRightChip
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                } else if showTopHUD {
                    expandedTopHUD
                    if effectiveSources.count > 1 || sortedServers.count > 1 {
                        quickServerAndSourceStrip
                    }
                } else {
                    collapsedTopCornerChips
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            // 4b. Full-Screen-Width Bottom Progress Ruler & Scrubbable Timeline
            if embedURL != nil && streamError == nil {
                VStack(spacing: 0) {
                    Spacer()
                    bottomScreenRulerTimeline
                }
                .ignoresSafeArea()
            }

            // 5. Slide-Over Right Drawer (Episodes, Sources/Servers, Synopsis)
            if showDrawer && !isScreenLocked {
                HStack(spacing: 0) {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.20)) {
                                showDrawer = false
                            }
                        }

                    landscapeDrawerPanel
                        .frame(width: 340)
                        .transition(.move(edge: .trailing))
                }
                .ignoresSafeArea(edges: .vertical)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            configureAudioSessionForPlayback()
            UIApplication.shared.isIdleTimerDisabled = true
            AppOrientationDelegate.lockLandscape()
        }
        .onDisappear {
            flushCurrentWatchProgress(syncServer: true)
            seekDebounceTask?.cancel()
            seekHideTask?.cancel()
            unlockHideTask?.cancel()
            isFastForwarding = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .task {
            await loadDetail()
        }
    }

    // MARK: - Floating Top HUD (Landscape)

    private var expandedTopHUD: some View {
        HStack(spacing: 8) {
            // Close -> save timestamp, dismiss & unlock back to Portrait
            Button {
                store.hapticImpact(.light)
                flushCurrentWatchProgress(syncServer: true)
                onClose()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .black))
                    Text("ĐÓNG")
                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.black.opacity(0.62)))
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Title & Episode badge
            HStack(spacing: 6) {
                Text(shortCinemaSourceTag(effectiveSourceName, fallbackId: effectiveSourceId))
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(CyberTheme.cyan.opacity(0.88)))

                Text(detail?.title ?? target.title)
                    .font(.system(size: 13.5, weight: .black, design: .rounded))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)

                if let ep = currentEpisode {
                    Text("· \(ep.label)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.yellow)
                        .lineLimit(1)
                }

                Text(currentServerLabel)
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.yellow))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.55)))

            Spacer(minLength: 6)

            // Prev / Next Episode quick buttons
            if let prev = previousEpisode {
                Button {
                    store.hapticImpact(.light)
                    Task { await playEpisode(prev, serverType: currentServerType) }
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.black.opacity(0.62)))
                        .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if let next = nextEpisode {
                Button {
                    store.hapticImpact(.medium)
                    Task { await playEpisode(next, serverType: currentServerType) }
                } label: {
                    HStack(spacing: 4) {
                        Text("Tập tiếp")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.92)))
                }
                .buttonStyle(.plain)
            }

            // Episodes & 4K Server Drawer toggle
            Button {
                store.hapticImpact(.light)
                withAnimation(.easeInOut(duration: 0.22)) {
                    showDrawer.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("Tập & 4K")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.black.opacity(0.62)))
                .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Reload at current timestamp
            Button {
                guard let ep = currentEpisode else { return }
                store.hapticImpact(.light)
                Task { await playEpisode(ep, serverType: currentServerType, forceReload: true, resumeAt: lastPlaybackSeconds) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.62)))
                    .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isLoadingStream || currentEpisode == nil)

            // Collapse HUD for clean view
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showTopHUD = false
                }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Top-Right Screen Lock Button
            Button {
                lockScreen()
            } label: {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.yellow)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.65)))
                    .overlay(Circle().stroke(Color.yellow.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Khóa màn hình")
        }
    }

    private var lockedTopRightChip: some View {
        HStack {
            Spacer()
            Button {
                unlockScreen()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12.5, weight: .black))
                    Text("MỞ KHÓA")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.yellow))
                .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.55), radius: 8)
            }
            .buttonStyle(.plain)
        }
    }

    private var collapsedTopCornerChips: some View {
        HStack {
            Button {
                store.hapticImpact(.light)
                flushCurrentWatchProgress(syncServer: true)
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .black))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 7) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showTopHUD = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Menu")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.45)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Button {
                    lockScreen()
                } label: {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.yellow)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .overlay(Circle().stroke(Color.yellow.opacity(0.45), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Khóa màn hình")
            }
        }
    }

    private var quickServerAndSourceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if effectiveSources.count > 1 {
                    Text("NGUỒN WEB:")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.75))

                    ForEach(effectiveSources) { src in
                        let isSel = src.id == effectiveSourceId
                        Button {
                            guard !isSel else { return }
                            store.hapticImpact(.light)
                            Task { await switchWebsiteSource(src) }
                        } label: {
                            Text(shortCinemaSourceTag(src.name, fallbackId: src.id))
                                .font(.system(size: 10, weight: .black, design: .rounded))
                                .foregroundStyle(isSel ? Color.white : Color.white.opacity(0.9))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(isSel ? CyberTheme.cyan : Color.black.opacity(0.55)))
                                .overlay(Capsule().stroke(isSel ? CyberTheme.cyan : Color.white.opacity(0.22), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if effectiveSources.count > 1 && sortedServers.count > 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.25))
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)
                }

                if sortedServers.count > 1 {
                    Text("SERVER:")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.75))

                    ForEach(sortedServers) { srv in
                        let isActive = srv.type == currentServerType
                        Button {
                            guard let ep = currentEpisode, !isActive else { return }
                            store.hapticImpact(.light)
                            let keepSec = lastPlaybackSeconds
                            Task { await playEpisode(ep, serverType: srv.type, forceReload: true, resumeAt: keepSec) }
                        } label: {
                            Text(srv.label)
                                .font(.system(size: 10, weight: .black, design: .rounded))
                                .foregroundStyle(isActive ? Color.black : Color.white.opacity(0.92))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(isActive ? Color.yellow : Color.black.opacity(0.55)))
                                .overlay(Capsule().stroke(isActive ? Color.yellow : Color.white.opacity(0.22), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.45)))
        }
    }

    private var bottomScreenRulerTimeline: some View {
        let canScrub = showTopHUD && !isScreenLocked && videoDurationSeconds > 1
        return VStack(spacing: 0) {
            if (showTopHUD || isSwipeSeeking || isScrubbingBar) && !isScreenLocked {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill((isFastForwarding || isSwipeSeeking || isScrubbingBar) ? Color.yellow : CyberTheme.red)
                            .frame(width: 7, height: 7)
                        Text(formatClock(displayedSeconds))
                            .font(.system(size: 12, weight: .black, design: .monospaced).monospacedDigit())
                            .foregroundStyle(Color.white)
                        if videoDurationSeconds > 1 {
                            Text("/ \(formatClock(videoDurationSeconds))")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.76))
                        }
                    }

                    Spacer(minLength: 8)

                    if videoDurationSeconds > 1 {
                        let remaining = max(0, videoDurationSeconds - displayedSeconds)
                        let pct = Int((progressRatio * 100).rounded())
                        HStack(spacing: 6) {
                            Text("Còn \(formatClock(remaining))")
                                .font(.system(size: 12, weight: .black, design: .rounded).monospacedDigit())
                                .foregroundStyle(Color.yellow)
                            Text("(\(pct)%)")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.78))
                        }
                    } else if displayedSeconds > 0.5 {
                        Text("Đã phát \(formatClock(displayedSeconds))")
                            .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.82))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.72)))
                .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.8))
                .padding(.horizontal, 22)
                .padding(.bottom, 4)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            GeometryReader { geo in
                let totalW = max(1, geo.size.width)
                let fillW = totalW * progressRatio
                let barHeight: CGFloat = (showTopHUD || isSwipeSeeking || isScrubbingBar) && !isScreenLocked ? 6 : 2.5
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.white.opacity((showTopHUD || isSwipeSeeking) && !isScreenLocked ? 0.30 : 0.14))
                        if fillW > 0 {
                            Rectangle()
                                .fill((isFastForwarding || isSwipeSeeking || isScrubbingBar) ? Color.yellow : CyberTheme.red)
                                .frame(width: fillW)
                        }
                        if (showTopHUD || isSwipeSeeking || isScrubbingBar) && !isScreenLocked && videoDurationSeconds > 1 {
                            Circle()
                                .fill(Color.yellow)
                                .frame(width: isScrubbingBar ? 14 : 11, height: isScrubbingBar ? 14 : 11)
                                .shadow(color: Color.black.opacity(0.75), radius: 3)
                                .offset(x: min(max(0, fillW - (isScrubbingBar ? 7 : 5.5)), totalW - (isScrubbingBar ? 14 : 11)))
                        }
                    }
                    .frame(height: barHeight)
                    .padding(.bottom, (showTopHUD && !isScreenLocked) ? 8 : 2)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard canScrub else { return }
                            let ratio = min(max(0, val.location.x / totalW), 1)
                            scrubTargetSeconds = ratio * videoDurationSeconds
                            if !isScrubbingBar {
                                isScrubbingBar = true
                                store.hapticImpact(.light)
                            }
                        }
                        .onEnded { val in
                            guard isScrubbingBar else { return }
                            let ratio = min(max(0, val.location.x / totalW), 1)
                            let targetSec = min(max(0, ratio * videoDurationSeconds), max(0, videoDurationSeconds - 1))
                            isScrubbingBar = false
                            commitSeekTo(targetSec)
                            store.hapticImpact(.light)
                        }
                )
            }
            .frame(height: canScrub ? 30 : 8)
            .allowsHitTesting(canScrub)
        }
    }

    // MARK: - Slide-Over Landscape Drawer (Theme-Adaptive)

    private var landscapeDrawerPanel: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(detail?.title ?? target.title)
                        .font(.system(size: 14.5, weight: .black, design: .rounded))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .lineLimit(1)
                    if let count = detail?.episodeCount, count > 0 {
                        Text("Tổng \(count) tập · \(currentEpisode?.label ?? "")")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(CyberTheme.cyan)
                    }
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        showDrawer = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(CyberTheme.muted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(CyberTheme.cardAlt)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let detailError {
                        Text(detailError)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(CyberTheme.red)
                    }

                    // Website Source Switcher (when duplicate movies exist across sites)
                    if effectiveSources.count > 1 {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("NGUỒN WEB PHIM (ĐỔI WEB KHI TRÙNG PHIM)")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                                ForEach(effectiveSources) { src in
                                    let isActiveSrc = src.id == effectiveSourceId
                                    Button {
                                        guard !isActiveSrc else { return }
                                        store.hapticImpact(.light)
                                        withAnimation(.easeInOut(duration: 0.18)) { showDrawer = false }
                                        Task { await switchWebsiteSource(src) }
                                    } label: {
                                        Text(src.name)
                                            .font(.system(size: 11, weight: .black, design: .rounded))
                                            .lineLimit(1)
                                            .foregroundStyle(isActiveSrc ? activeBtnInk : CyberTheme.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 8)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isActiveSrc ? CyberTheme.cyan : CyberTheme.cardAlt)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .stroke(isActiveSrc ? Color.clear : CyberTheme.cardBorder, lineWidth: 0.9)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Server / Quality Selector
                    if !sortedServers.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("CHẤT LƯỢNG & MÁY CHỦ")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                                ForEach(sortedServers) { srv in
                                    let isActive = srv.type == currentServerType
                                    let is4KServer = srv.label.uppercased().contains("4K")
                                    Button {
                                        guard let ep = currentEpisode else { return }
                                        store.hapticImpact(.light)
                                        let keepSec = lastPlaybackSeconds
                                        withAnimation(.easeInOut(duration: 0.18)) { showDrawer = false }
                                        Task { await playEpisode(ep, serverType: srv.type, forceReload: true, resumeAt: keepSec) }
                                    } label: {
                                        HStack(spacing: 4) {
                                            if is4KServer {
                                                Image(systemName: "4k.tv.fill")
                                                    .font(.system(size: 10.5, weight: .bold))
                                            }
                                            Text(srv.label)
                                                .font(.system(size: 11.5, weight: .black, design: .rounded))
                                        }
                                        .foregroundStyle(isActive ? activeBtnInk : CyberTheme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isActive ? (is4KServer ? CyberTheme.orange : CyberTheme.cyan) : CyberTheme.cardAlt)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(isActive ? Color.clear : CyberTheme.cardBorder, lineWidth: 0.9)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Episodes Header + Sort
                    HStack {
                        Text("DANH SÁCH TẬP")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.muted)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                sortAscending.toggle()
                                syncChunkToCurrentEpisode()
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(sortAscending ? "Từ tập 1" : "Mới nhất")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(CyberTheme.cyan)
                        }
                        .buttonStyle(.plain)
                    }

                    if episodeChunks.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(episodeChunks.enumerated()), id: \.offset) { idx, chunk in
                                    let isSel = idx == selectedChunkIndex
                                    Button {
                                        selectedChunkIndex = idx
                                    } label: {
                                        Text("\(shortEpLabel(chunk.first))–\(shortEpLabel(chunk.last))")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(isSel ? activeBtnInk : CyberTheme.textPrimary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(isSel ? CyberTheme.red : CyberTheme.cardAlt))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    LazyVGrid(columns: drawerEpisodeColumns, spacing: 7) {
                        ForEach(visibleEpisodes) { ep in
                            let isPlaying = ep.ep == currentEpisode?.ep
                            Button {
                                store.hapticImpact(.light)
                                withAnimation(.easeInOut(duration: 0.18)) { showDrawer = false }
                                Task { await playEpisode(ep, serverType: currentServerType) }
                            } label: {
                                HStack(spacing: 2) {
                                    if isPlaying {
                                        Image(systemName: "waveform")
                                            .font(.system(size: 9, weight: .black))
                                    }
                                    Text(shortEpLabel(ep))
                                        .font(.system(size: 12, weight: isPlaying ? .black : .bold, design: .rounded).monospacedDigit())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .foregroundStyle(isPlaying ? Color.white : CyberTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isPlaying ? CyberTheme.red : CyberTheme.cardAlt)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isPlaying ? CyberTheme.red : CyberTheme.cardBorder, lineWidth: isPlaying ? 1.3 : 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let synopsis = detail?.synopsis, !synopsis.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("NỘI DUNG")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.muted)
                            Text(synopsis)
                                .font(.system(size: 12, weight: .regular, design: .rounded))
                                .foregroundStyle(CyberTheme.softText)
                                .lineLimit(showFullSynopsis ? nil : 4)
                            Button(showFullSynopsis ? "Thu gọn" : "Xem thêm") {
                                withAnimation { showFullSynopsis.toggle() }
                            }
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(CyberTheme.cyan)
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(14)
            }
        }
        .background(CyberTheme.cardBg)
        .overlay(
            Rectangle()
                .fill(CyberTheme.cardBorder)
                .frame(width: 1),
            alignment: .leading
        )
    }

    // MARK: - Helpers & Recovery

    private func configureAudioSessionForPlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private func formatClock(_ seconds: Double) -> String {
        formatCinemaClock(seconds)
    }

    private func lockScreen() {
        store.hapticImpact(.medium)
        withAnimation(.easeInOut(duration: 0.18)) {
            isScreenLocked = true
            showTopHUD = false
            showDrawer = false
            isFastForwarding = false
            isSwipeSeeking = false
            isScrubbingBar = false
            showUnlockChip = true
        }
        scheduleUnlockChipAutoHide(seconds: 2.2)
    }

    private func unlockScreen() {
        store.hapticImpact(.light)
        unlockHideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            isScreenLocked = false
            showUnlockChip = false
            showTopHUD = true
        }
    }

    private func revealUnlockChipTemporarily() {
        withAnimation(.easeInOut(duration: 0.16)) {
            showUnlockChip.toggle()
        }
        if showUnlockChip {
            scheduleUnlockChipAutoHide(seconds: 3.0)
        } else {
            unlockHideTask?.cancel()
        }
    }

    private func scheduleUnlockChipAutoHide(seconds: Double) {
        unlockHideTask?.cancel()
        unlockHideTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                showUnlockChip = false
            }
        }
    }

    private func commitSeekTo(_ targetSeconds: Double) {
        let clamped: Double = {
            if videoDurationSeconds > 2 {
                return min(max(0, targetSeconds), max(0, videoDurationSeconds - 1))
            }
            return max(0, targetSeconds)
        }()
        lastPlaybackSeconds = clamped
        seekDeltaSeconds = 0
        seekTargetSeconds = clamped
        seekNonce = UUID()
        flushCurrentWatchProgress(syncServer: true)
    }

    private func handlePlaybackTimeUpdate(secs: Double, dur: Double) {
        if dur > 1 {
            videoDurationSeconds = dur
        }
        if secs > 0.5 && !isSwipeSeeking && !isScrubbingBar {
            lastPlaybackSeconds = secs
            if let ep = currentEpisode {
                if abs(secs - lastLocalSaveTime) >= 2.0 {
                    lastLocalSaveTime = secs
                    CinemaProgressStore.save(
                        sourceId: effectiveSourceId,
                        slug: effectiveSlug,
                        ep: ep.ep,
                        position: secs,
                        duration: videoDurationSeconds
                    )
                }
                let now = Date()
                if abs(secs - lastServerSaveTime) >= 4.0 && now.timeIntervalSince(lastServerSaveDate) >= 10.0 {
                    lastServerSaveTime = secs
                    lastServerSaveDate = now
                    let pid = (ep.postId?.isEmpty == false ? ep.postId : detail?.postId) ?? ""
                    let posSnap = secs
                    let durSnap = videoDurationSeconds
                    Task {
                        await saveWatchHistory(
                            ep: ep,
                            serverType: currentServerType,
                            postId: pid,
                            positionSec: posSnap,
                            durationSec: durSnap
                        )
                    }
                }
            }
        }
    }

    private func flushCurrentWatchProgress(syncServer: Bool) {
        guard let ep = currentEpisode, lastPlaybackSeconds >= 1 else { return }
        let pos = lastPlaybackSeconds
        let dur = videoDurationSeconds
        CinemaProgressStore.save(
            sourceId: effectiveSourceId,
            slug: effectiveSlug,
            ep: ep.ep,
            position: pos,
            duration: dur
        )
        serverEpisodePositions[ep.ep] = CinemaEpisodeProgress(
            positionSec: pos,
            durationSec: dur,
            updatedAt: Date().timeIntervalSince1970 * 1000.0
        )
        if syncServer {
            lastServerSaveTime = pos
            lastServerSaveDate = Date()
            let pid = (ep.postId?.isEmpty == false ? ep.postId : detail?.postId) ?? ""
            Task {
                await saveWatchHistory(
                    ep: ep,
                    serverType: currentServerType,
                    postId: pid,
                    positionSec: pos,
                    durationSec: dur
                )
            }
        }
    }

    private func handleDoubleTapSeek(delta: Double) {
        store.hapticImpact(.light)
        let side: CinemaSeekSide = delta < 0 ? .left : .right
        withAnimation(.easeOut(duration: 0.14)) {
            if seekOverlaySide == side {
                seekOverlayAccumulated += Int(delta)
            } else {
                seekOverlaySide = side
                seekOverlayAccumulated = Int(delta)
            }
        }

        pendingSeekDelta += delta
        seekDebounceTask?.cancel()
        seekDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled else { return }
            let totalDelta = pendingSeekDelta
            pendingSeekDelta = 0
            guard totalDelta != 0 else { return }
            let targetSec = max(0, lastPlaybackSeconds + totalDelta)
            if videoDurationSeconds > 2 {
                commitSeekTo(min(videoDurationSeconds - 1, targetSec))
            } else {
                seekTargetSeconds = nil
                seekDeltaSeconds = totalDelta
                seekNonce = UUID()
            }
        }

        seekHideTask?.cancel()
        seekHideTask = Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                seekOverlaySide = nil
                seekOverlayAccumulated = 0
            }
        }
    }

    private func handleAutoRecover(at reportedSeconds: Double) {
        let now = Date()
        guard now.timeIntervalSince(lastAutoRecoverDate) >= 4.0 else { return }
        guard let ep = currentEpisode, !isLoadingStream else { return }
        lastAutoRecoverDate = now

        let resumeTarget = max(reportedSeconds, lastPlaybackSeconds)
        let msg = resumeTarget > 2
            ? "Đang nối lại luồng tại \(formatClock(resumeTarget))..."
            : "Đang tự động kết nối lại luồng phát..."
        withAnimation(.easeInOut(duration: 0.18)) {
            reconnectToast = msg
        }
        Task {
            await playEpisode(ep, serverType: currentServerType, forceReload: true, resumeAt: resumeTarget)
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            withAnimation(.easeInOut(duration: 0.25)) {
                reconnectToast = nil
            }
        }
    }

    private func shortEpLabel(_ ep: CinemaEpisodeItem?) -> String {
        guard let ep else { return "?" }
        let cleaned = ep.label
            .replacingOccurrences(of: "Tập ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Tap ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? ep.ep : cleaned
    }

    private func syncChunkToCurrentEpisode() {
        guard let cur = currentEpisode else {
            selectedChunkIndex = 0
            return
        }
        for (idx, chunk) in episodeChunks.enumerated() {
            if chunk.contains(where: { $0.ep == cur.ep }) {
                selectedChunkIndex = idx
                return
            }
        }
        selectedChunkIndex = 0
    }

    private func loadDetail() async {
        activeSourceId = target.sourceId
        activeSlug = target.slug
        if let eps = target.episodePositions {
            serverEpisodePositions = eps
        }
        if !target.sources.isEmpty {
            availableSources = target.sources
        }
        if let name = target.sourceName, !name.isEmpty {
            activeSourceName = name
        }

        if let directStr = target.directStreamURL, let directUrl = URL(string: directStr) {
            isLoadingDetail = false
            detailError = nil
            let sType = target.directStreamType ?? "m3u8"
            currentStreamType = sType
            subtitleURLString = nil
            embedReferer = nil
            if sType == "m3u8", !directStr.contains("/api/cinema/hls-clean"),
               let clean = store.api.url(for: "/api/cinema/hls-clean?url=\(cinemaQueryEncode(directStr))") {
                embedURL = clean
            } else {
                embedURL = directUrl
            }
            playerReloadNonce = UUID()
            return
        }

        isLoadingDetail = true
        detailError = nil
        let slugEnc = cinemaQueryEncode(effectiveSlug)
        let srcEnc = cinemaQueryEncode(effectiveSourceId)
        do {
            async let detailTask: CinemaDetailResponse = store.api.get("/api/cinema/detail?sourceId=\(srcEnc)&slug=\(slugEnc)")
            async let histTask: CinemaHistoryResponse? = try? store.api.get("/api/cinema/history")
            let res = try await detailTask
            if let hist = await histTask?.history,
               let match = hist.first(where: { $0.slug == res.slug && ($0.sourceId ?? "3d4k") == (res.sourceId ?? effectiveSourceId) }) {
                if let epMap = match.episodePositions {
                    for (k, v) in epMap {
                        serverEpisodePositions[k] = v
                    }
                }
                if let pos = match.positionSec, pos > 0, !match.ep.isEmpty, serverEpisodePositions[match.ep] == nil {
                    serverEpisodePositions[match.ep] = CinemaEpisodeProgress(
                        positionSec: pos,
                        durationSec: match.durationSec,
                        updatedAt: match.updatedAt
                    )
                }
            }
            applyLoadedDetail(res, sourceId: res.sourceId ?? effectiveSourceId, sourceName: res.sourceName)

            let preferredServer: String = {
                if let initSrv = target.initialServerType,
                   sortedServers.contains(where: { $0.type == initSrv }) {
                    return initSrv
                }
                return sortedServers.first?.type ?? "vip4k"
            }()
            currentServerType = preferredServer

            let allEps = res.episodes ?? []
            let startEp: CinemaEpisodeItem? = {
                if let initEp = target.initialEp,
                   let match = allEps.first(where: { $0.ep == initEp }) {
                    return match
                }
                return allEps.first
            }()
            isLoadingDetail = false

            if let ep = startEp {
                let isInitialEp = (target.initialEp == nil || target.initialEp == ep.ep)
                let savedSec = CinemaProgressStore.bestResumeSeconds(
                    sourceId: effectiveSourceId,
                    slug: effectiveSlug,
                    ep: ep.ep,
                    serverEpisodes: serverEpisodePositions,
                    fallbackPos: isInitialEp ? target.initialPositionSec : nil,
                    fallbackDur: isInitialEp ? target.initialDurationSec : nil
                )
                await playEpisode(ep, serverType: preferredServer, resumeAt: savedSec)
            }
        } catch {
            detailError = error.localizedDescription
            isLoadingDetail = false
        }
    }

    private func applyLoadedDetail(_ res: CinemaDetailResponse, sourceId: String, sourceName: String?) {
        detail = res
        activeSourceId = sourceId
        activeSlug = res.slug
        if let s = res.sources, !s.isEmpty {
            availableSources = s
        }
        if let n = sourceName, !n.isEmpty {
            activeSourceName = n
        } else if let n = effectiveSources.first(where: { $0.id == sourceId })?.name {
            activeSourceName = n
        }
    }

    private func switchWebsiteSource(_ newSource: CinemaSourceItem) async {
        guard newSource.id != effectiveSourceId, !isLoadingDetail else { return }
        let wantedNumber = currentEpisode?.number
        let movieTitle = detail?.title ?? target.title
        isLoadingDetail = true
        detailError = nil
        streamError = nil

        var resolvedDetail: CinemaDetailResponse? = nil
        let slugEnc = cinemaQueryEncode(effectiveSlug)
        let srcEnc = cinemaQueryEncode(newSource.id)
        if let directMatch: CinemaDetailResponse = try? await store.api.get("/api/cinema/detail?sourceId=\(srcEnc)&slug=\(slugEnc)"),
           !(directMatch.episodes ?? []).isEmpty {
            resolvedDetail = directMatch
        }

        if resolvedDetail == nil {
            let qEnc = cinemaQueryEncode(movieTitle)
            if let searchRes: CinemaSearchResponse = try? await store.api.get("/api/cinema/search?sourceId=\(srcEnc)&only=1&q=\(qEnc)"),
               let items = searchRes.items, !items.isEmpty {
                let normTitle = movieTitle.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                let best = items.first(where: {
                    $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normTitle
                }) ?? items.first
                if let match = best {
                    let mSlugEnc = cinemaQueryEncode(match.slug)
                    if let dRes: CinemaDetailResponse = try? await store.api.get("/api/cinema/detail?sourceId=\(srcEnc)&slug=\(mSlugEnc)"),
                       !(dRes.episodes ?? []).isEmpty {
                        resolvedDetail = dRes
                    }
                }
            }
        }

        guard let res = resolvedDetail else {
            isLoadingDetail = false
            detailError = "Không tìm thấy \"\(movieTitle)\" trên \(newSource.name)"
            reconnectToast = "Không có trên \(newSource.name)"
            Task {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                withAnimation { reconnectToast = nil }
            }
            return
        }

        videoDurationSeconds = 0
        lastPlaybackSeconds = 0
        applyLoadedDetail(res, sourceId: newSource.id, sourceName: newSource.name)
        let nextServer = sortedServers.first?.type ?? "vip4k"
        currentServerType = nextServer

        let allEps = res.episodes ?? []
        let targetEp: CinemaEpisodeItem? = {
            if let num = wantedNumber, let epMatch = allEps.first(where: { $0.number == num }) {
                return epMatch
            }
            return allEps.first
        }()
        isLoadingDetail = false

        if let ep = targetEp {
            await playEpisode(ep, serverType: nextServer, forceReload: true)
        }
    }

    private func playEpisode(
        _ ep: CinemaEpisodeItem,
        serverType: String,
        forceReload: Bool = false,
        resumeAt: Double? = nil
    ) async {
        if !forceReload && currentEpisode?.ep == ep.ep && currentServerType == serverType && embedURL != nil {
            return
        }
        let switchingEpisode = (currentEpisode != nil && currentEpisode?.ep != ep.ep)
        if switchingEpisode {
            flushCurrentWatchProgress(syncServer: true)
            lastPlaybackSeconds = 0
            videoDurationSeconds = 0
            lastLocalSaveTime = 0
            lastServerSaveTime = 0
        }
        let resolvedResume: Double = {
            if let explicit = resumeAt {
                return max(0, explicit)
            }
            return CinemaProgressStore.bestResumeSeconds(
                sourceId: effectiveSourceId,
                slug: effectiveSlug,
                ep: ep.ep,
                serverEpisodes: serverEpisodePositions
            )
        }()
        resumeAtSeconds = resolvedResume
        if resolvedResume >= 5 {
            lastPlaybackSeconds = resolvedResume
            if !forceReload {
                withAnimation(.easeInOut(duration: 0.18)) {
                    reconnectToast = "Tiếp tục từ \(formatClock(resolvedResume))"
                }
                Task {
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    withAnimation(.easeInOut(duration: 0.25)) {
                        if reconnectToast?.hasPrefix("Tiếp tục từ") == true {
                            reconnectToast = nil
                        }
                    }
                }
            }
        } else if switchingEpisode {
            lastPlaybackSeconds = 0
        }
        isFastForwarding = false
        isSwipeSeeking = false
        isScrubbingBar = false
        pendingSeekDelta = 0
        seekDebounceTask?.cancel()
        seekHideTask?.cancel()
        seekOverlaySide = nil
        seekOverlayAccumulated = 0

        currentEpisode = ep
        currentServerType = serverType
        syncChunkToCurrentEpisode()
        isLoadingStream = true
        streamError = nil

        let pid = (ep.postId?.isEmpty == false ? ep.postId : detail?.postId) ?? ""
        let sv = ep.sv ?? "1"
        let epEnc = cinemaQueryEncode(ep.ep)
        let slugEnc = cinemaQueryEncode(effectiveSlug)
        let srcEnc = cinemaQueryEncode(effectiveSourceId)
        let typeEnc = cinemaQueryEncode(serverType)

        do {
            let res: CinemaStreamResponse = try await store.api.get(
                "/api/cinema/stream?sourceId=\(srcEnc)&postId=\(pid)&ep=\(epEnc)&type=\(typeEnc)&sv=\(sv)&slug=\(slugEnc)"
            )
            let rawStreamUrl = res.streamUrl ?? res.embedUrl
            guard let urlStr = rawStreamUrl, let rawUrl = URL(string: urlStr) else {
                streamError = res.error ?? "Không tìm thấy luồng phát cho tập này."
                isLoadingStream = false
                return
            }
            if let resolvedType = res.serverType, !resolvedType.isEmpty {
                currentServerType = resolvedType
            }
            let sType = res.streamType ?? "embed"
            currentStreamType = sType
            subtitleURLString = (res.subtitleUrl?.isEmpty == false) ? res.subtitleUrl : nil
            embedReferer = res.referer

            if sType == "m3u8" {
                if let cleanPath = res.cleanStreamPath, !cleanPath.isEmpty,
                   let cleanUrl = store.api.url(for: cleanPath) {
                    embedURL = cleanUrl
                } else if !urlStr.contains("/api/cinema/hls-clean"),
                          let fallbackClean = store.api.url(for: "/api/cinema/hls-clean?url=\(cinemaQueryEncode(urlStr))&referer=\(cinemaQueryEncode(res.referer ?? ""))") {
                    embedURL = fallbackClean
                } else {
                    embedURL = rawUrl
                }
            } else {
                embedURL = rawUrl
            }

            playerReloadNonce = UUID()
            isLoadingStream = false

            let initPos = resolvedResume > 0 ? resolvedResume : nil
            Task {
                await saveWatchHistory(ep: ep, serverType: currentServerType, postId: pid, positionSec: initPos, durationSec: nil)
            }
        } catch {
            streamError = error.localizedDescription
            isLoadingStream = false
        }
    }

    private func saveWatchHistory(
        ep: CinemaEpisodeItem,
        serverType: String,
        postId: String,
        positionSec: Double? = nil,
        durationSec: Double? = nil
    ) async {
        var payload: [String: Any] = [
            "slug": effectiveSlug,
            "sourceId": effectiveSourceId,
            "sourceName": effectiveSourceName,
            "postId": postId,
            "title": detail?.title ?? target.title,
            "poster": detail?.poster ?? target.poster ?? "",
            "ep": ep.ep,
            "epLabel": ep.label,
            "sv": ep.sv ?? "1",
            "serverType": serverType
        ]
        if let pos = positionSec, pos >= 0 {
            payload["positionSec"] = Int(pos.rounded())
        }
        if let dur = durationSec, dur > 0 {
            payload["durationSec"] = Int(dur.rounded())
        }
        if let res: CinemaHistoryResponse = try? await store.api.post("/api/cinema/history", body: payload),
           let updated = res.history {
            onHistoryUpdated(updated)
        }
    }
}

// MARK: - Leak-Free WKScriptMessageHandler Proxy

private final class WeakCinemaScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Protective UIKit Touch Overlay (Velocity Horizontal Swipe Seek, Double-Tap ±10s, 2.0x Hold, Lock-Safe)

struct CinemaTouchGestureOverlay: UIViewRepresentable {
    let isLocked: Bool
    let onSingleTap: () -> Void
    let onDoubleTapSeek: (Double) -> Void
    let onFastForwardChanged: (Bool) -> Void
    let onSwipeSeekBegan: () -> Void
    let onSwipeSeekDelta: (Double) -> Void
    let onSwipeSeekEnded: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isLocked: isLocked,
            onSingleTap: onSingleTap,
            onDoubleTapSeek: onDoubleTapSeek,
            onFastForwardChanged: onFastForwardChanged,
            onSwipeSeekBegan: onSwipeSeekBegan,
            onSwipeSeekDelta: onSwipeSeekDelta,
            onSwipeSeekEnded: onSwipeSeekEnded
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.require(toFail: pan)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.28
        longPress.allowableMovement = 18
        longPress.delegate = context.coordinator
        longPress.require(toFail: pan)

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(longPress)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.isLocked = isLocked
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onDoubleTapSeek = onDoubleTapSeek
        context.coordinator.onFastForwardChanged = onFastForwardChanged
        context.coordinator.onSwipeSeekBegan = onSwipeSeekBegan
        context.coordinator.onSwipeSeekDelta = onSwipeSeekDelta
        context.coordinator.onSwipeSeekEnded = onSwipeSeekEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isLocked: Bool
        var onSingleTap: () -> Void
        var onDoubleTapSeek: (Double) -> Void
        var onFastForwardChanged: (Bool) -> Void
        var onSwipeSeekBegan: () -> Void
        var onSwipeSeekDelta: (Double) -> Void
        var onSwipeSeekEnded: (Bool) -> Void

        private var lastPanX: CGFloat = 0
        private var isPanActive: Bool = false

        init(
            isLocked: Bool,
            onSingleTap: @escaping () -> Void,
            onDoubleTapSeek: @escaping (Double) -> Void,
            onFastForwardChanged: @escaping (Bool) -> Void,
            onSwipeSeekBegan: @escaping () -> Void,
            onSwipeSeekDelta: @escaping (Double) -> Void,
            onSwipeSeekEnded: @escaping (Bool) -> Void
        ) {
            self.isLocked = isLocked
            self.onSingleTap = onSingleTap
            self.onDoubleTapSeek = onDoubleTapSeek
            self.onFastForwardChanged = onFastForwardChanged
            self.onSwipeSeekBegan = onSwipeSeekBegan
            self.onSwipeSeekDelta = onSwipeSeekDelta
            self.onSwipeSeekEnded = onSwipeSeekEnded
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if isLocked {
                return false
            }
            if let pan = gestureRecognizer as? UIPanGestureRecognizer, let v = pan.view {
                let loc = pan.location(in: v)
                if loc.y < 24 || loc.y > v.bounds.height - 24 {
                    return false
                }
                let vel = pan.velocity(in: v)
                return abs(vel.x) > abs(vel.y) * 1.15 && abs(vel.x) > 12
            }
            return true
        }

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended else { return }
            onSingleTap()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard !isLocked, gesture.state == .ended, let v = gesture.view else { return }
            let width = max(1, v.bounds.width)
            let x = gesture.location(in: v).x
            if x < width * 0.45 {
                onDoubleTapSeek(-10)
            } else if x > width * 0.55 {
                onDoubleTapSeek(10)
            } else {
                onSingleTap()
            }
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            if isLocked {
                onFastForwardChanged(false)
                return
            }
            switch gesture.state {
            case .began:
                let v = gesture.view
                let width = max(1, v?.bounds.width ?? 1)
                let x = gesture.location(in: v).x
                if x >= width * 0.45 {
                    onFastForwardChanged(true)
                }
            case .ended, .cancelled, .failed:
                onFastForwardChanged(false)
            default:
                break
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let v = gesture.view else { return }
            if isLocked {
                if isPanActive {
                    isPanActive = false
                    onSwipeSeekEnded(false)
                }
                return
            }

            switch gesture.state {
            case .began:
                lastPanX = gesture.location(in: v).x
                isPanActive = true
                onSwipeSeekBegan()

            case .changed:
                guard isPanActive else { return }
                let curX = gesture.location(in: v).x
                let dx = curX - lastPanX
                lastPanX = curX
                guard abs(dx) > 0.1 else { return }

                // Velocity-sensitive seek speed (slow = precise ~0.12s/pt, fast swipe = rapid up to 2.4s/pt)
                let absV = Double(abs(gesture.velocity(in: v).x))
                let secondsPerPoint: Double
                if absV <= 100.0 {
                    secondsPerPoint = 0.12
                } else if absV <= 500.0 {
                    secondsPerPoint = 0.12 + ((absV - 100.0) / 400.0) * 0.43
                } else {
                    let boost = min(1.85, ((absV - 500.0) / 1000.0) * 1.85)
                    secondsPerPoint = 0.55 + boost
                }
                onSwipeSeekDelta(Double(dx) * secondsPerPoint)

            case .ended:
                guard isPanActive else { return }
                isPanActive = false
                onSwipeSeekEnded(true)

            case .cancelled, .failed:
                guard isPanActive else { return }
                isPanActive = false
                onSwipeSeekEnded(false)

            default:
                break
            }
        }
    }
}

// MARK: - Strict Zero-Ad WKWebView Video Player (Iframe Wrapper + StreamFree/JW/HLS Seek + Auto-Resume)

struct CinemaPlayerWebView: UIViewRepresentable {
    let embedURL: URL
    let referer: String?
    let apiBaseURL: URL?
    let streamType: String
    let subtitleURL: String?
    let reloadNonce: UUID
    let resumeSeconds: Double
    let seekNonce: UUID
    let seekDeltaSeconds: Double
    let seekTargetSeconds: Double?
    let isFastForwarding: Bool
    let onPlaybackTime: (Double, Double) -> Void
    let onAutoRecover: (Double) -> Void

    private static let bridgeName = "cinemaBridge"

    private var isDirectMedia: Bool {
        streamType == "m3u8" || streamType == "mp4"
    }

    func makeCoordinator() -> Coordinator {
        let refHost = referer.flatMap { URL(string: $0)?.host?.lowercased() }
        return Coordinator(
            allowedEmbedHost: embedURL.host?.lowercased(),
            allowedParentHost: refHost,
            allowedApiHost: apiBaseURL?.host?.lowercased(),
            onPlaybackTime: onPlaybackTime,
            onAutoRecover: onAutoRecover
        )
    }

    private static func buildDocumentStartScript(resumeSeconds: Int, isDirectMedia: Bool) -> WKUserScript {
        let directFlag = isDirectMedia ? "true" : "false"
        let js = """
        (function() {
          try {
            window.open = function() { return null; };
            var isDirect = \(directFlag);
            if (window.self === window.top && !isDirect) return;

            var origAdd = EventTarget.prototype.addEventListener;
            EventTarget.prototype.addEventListener = function(type, fn, opts) {
              if (type === 'endstreaming') return;
              return origAdd.call(this, type, fn, opts);
            };
            if (window.ManagedMediaSource && window.ManagedMediaSource.prototype && window.ManagedMediaSource.prototype.addEventListener && window.ManagedMediaSource.prototype.addEventListener !== origAdd) {
              var origMmsAdd = window.ManagedMediaSource.prototype.addEventListener;
              window.ManagedMediaSource.prototype.addEventListener = function(type, fn, opts) {
                if (type === 'endstreaming') return;
                return origMmsAdd.call(this, type, fn, opts);
              };
            }

            var resumeTarget = \(resumeSeconds);
            if (resumeTarget > 0) {
              var applyStart = function() {
                var el = document.getElementById('hrm-player');
                if (el) {
                  el.setAttribute('data-starttime', String(resumeTarget));
                  return true;
                }
                return false;
              };
              if (!applyStart() && typeof MutationObserver === 'function') {
                var obs = new MutationObserver(function() {
                  if (applyStart()) obs.disconnect();
                });
                obs.observe(document.documentElement || document, { childList: true, subtree: true });
              }
              document.addEventListener('DOMContentLoaded', applyStart, { once: true });
            }
          } catch(e) {}
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    private static func buildDocumentEndScript(resumeSeconds: Int, isDirectMedia: Bool) -> WKUserScript {
        let directFlag = isDirectMedia ? "true" : "false"
        let js = """
        (function() {
          try {
            window.open = function() { return null; };
            var isDirect = \(directFlag);
            var nativeVideoEl = document.getElementById('nh-video');
            if (window.self === window.top && !isDirect && !nativeVideoEl) return;

            var st = document.createElement('style');
            st.textContent = 'html,body,#root,#player-mount,.player,#hrm-player,.jwplayer{margin:0!important;padding:0!important;width:100vw!important;height:100vh!important;max-width:100%!important;max-height:100%!important;overflow:hidden!important;background:#000!important;} video{width:100%!important;height:100%!important;object-fit:contain!important;background:#000!important;} [id*="ads"],[class*="ads-"],.popup-ad,.banner-ad,.jw-controlbar,.jw-display,.jw-Menus,.jw-nextup-container,.vp-bar,.vp-display,.vp-step,.vp-skip,.vp-popover,.vp-menu,.vp-shortcuts,.vp-stats,.vp-context,.vp-poster{display:none!important;visibility:hidden!important;opacity:0!important;pointer-events:none!important;}';
            document.head && document.head.appendChild(st);

            var resumeTarget = \(resumeSeconds);
            var resumeSettled = resumeTarget < 5;
            var resumeAppliedAt = 0;
            var resumeAttempts = 0;
            var didInitialPlay = false;
            var lastTime = resumeTarget > 0 ? resumeTarget : 0;
            var lastDur = 0;
            var lastReported = 0;
            var recoverSent = false;

            function postBridge(payload) {
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(bridgeName)) {
                  window.webkit.messageHandlers.\(bridgeName).postMessage(payload);
                }
              } catch(e) {}
            }

            function triggerRecover(reason) {
              if (recoverSent) return;
              recoverSent = true;
              postBridge({ type: 'recover', seconds: lastTime, reason: reason || 'error' });
            }

            function getPlayer() {
              try {
                if (typeof jwplayer === 'function') {
                  var cand = jwplayer();
                  if (cand && typeof cand.on === 'function') return cand;
                }
              } catch(e) {}
              return null;
            }

            function findVideo() {
              var v = document.querySelector('video');
              if (v) return v;
              var all = document.querySelectorAll('*');
              for (var i = 0; i < all.length; i++) {
                if (all[i].shadowRoot) {
                  var sv = all[i].shadowRoot.querySelector('video');
                  if (sv) return sv;
                }
              }
              return null;
            }

            function getDuration(v, p) {
              try {
                if (v && isFinite(v.duration) && v.duration > 1) return v.duration;
              } catch(e) {}
              try {
                if (p && typeof p.getDuration === 'function') {
                  var d = Number(p.getDuration());
                  if (isFinite(d) && d > 1) return d;
                }
              } catch(e) {}
              return lastDur;
            }

            function reportProgress(v, p, force) {
              var dur = getDuration(v, p);
              if (dur > 1) lastDur = dur;
              var now = Date.now();
              if (force || now - lastReported >= 900) {
                lastReported = now;
                postBridge({ type: 'time', seconds: lastTime, duration: lastDur });
              }
            }

            function performSeek(targetSec) {
              var v = findVideo();
              var p = getPlayer();
              var dur = getDuration(v, p);
              if (dur > 1) lastDur = dur;
              var target = Math.max(0, Number(targetSec) || 0);
              if (dur > 2) target = Math.min(dur - 1, target);

              resumeSettled = true;
              lastTime = target;
              postBridge({ type: 'time', seconds: target, duration: lastDur });

              try {
                if (p && typeof p.seek === 'function') {
                  p.seek(target);
                } else if (v) {
                  v.currentTime = target;
                  if (v.paused) {
                    var pr = v.play();
                    if (pr && pr.catch) pr.catch(function(){});
                  }
                  setTimeout(function() {
                    try {
                      var v2 = findVideo();
                      if (v2 && v2.readyState >= 1 && !v2.seeking && Math.abs((v2.currentTime || 0) - target) > 3.5) {
                        v2.currentTime = target;
                      }
                    } catch(e) {}
                  }, 220);
                }
              } catch(e) {}
            }

            function applyResumeSeek(playerObj, videoEl) {
              if (resumeSettled || resumeTarget < 5) return;
              var dur = getDuration(videoEl, playerObj);
              if (dur <= 2 && (!videoEl || videoEl.readyState < 1)) return;
              var target = (dur > 5) ? Math.min(resumeTarget, dur - 2) : resumeTarget;
              if (target < 5) {
                resumeSettled = true;
                return;
              }
              var cur = (videoEl && isFinite(videoEl.currentTime)) ? videoEl.currentTime : 0;
              if (Math.abs(cur - target) < 4) {
                resumeSettled = true;
                return;
              }
              var now = Date.now();
              if (resumeAppliedAt && (now - resumeAppliedAt) < 450) return;
              if (resumeAttempts >= 5) {
                resumeSettled = true;
                return;
              }
              resumeAttempts++;
              resumeAppliedAt = now;
              try {
                if (playerObj && typeof playerObj.seek === 'function') {
                  playerObj.seek(target);
                } else if (videoEl) {
                  videoEl.currentTime = target;
                }
              } catch(e) {}
            }

            window.addEventListener('message', function(ev) {
              var d = ev && ev.data;
              if (!d || typeof d !== 'object' || !d.cmd) return;

              // Recursively forward to any nested child iframes
              try {
                var frames = document.querySelectorAll('iframe');
                for (var i = 0; i < frames.length; i++) {
                  if (frames[i].contentWindow && frames[i].contentWindow !== window) {
                    frames[i].contentWindow.postMessage(d, '*');
                  }
                }
              } catch(e) {}

              var v = findVideo();
              var p = getPlayer();

              if (d.cmd === 'rate') {
                var r = Number(d.rate) || 1.0;
                try {
                  if (v) {
                    v.playbackRate = r;
                    if (v.paused) {
                      var pr = v.play();
                      if (pr && pr.catch) pr.catch(function(){});
                    }
                  }
                } catch(e) {}
                try {
                  if (p && typeof p.setPlaybackRate === 'function') {
                    p.setPlaybackRate(r);
                  }
                } catch(e) {}
              } else if (d.cmd === 'seekTo') {
                performSeek(Number(d.time) || 0);
              } else if (d.cmd === 'seekBy') {
                var delta = Number(d.delta) || 0;
                if (!delta) return;
                var cur = (v && isFinite(v.currentTime) && v.currentTime > 0) ? v.currentTime : lastTime;
                performSeek(cur + delta);
              }
            });

            function hookVideoElement(v, p) {
              if (!v || v.__nhHooked) return;
              v.__nhHooked = true;
              v.setAttribute('playsinline', '');
              v.setAttribute('webkit-playsinline', '');

              v.addEventListener('loadedmetadata', function() {
                applyResumeSeek(p, v);
                reportProgress(v, p, true);
              });

              v.addEventListener('durationchange', function() {
                applyResumeSeek(p, v);
                reportProgress(v, p, true);
              });

              v.addEventListener('timeupdate', function() {
                if (!resumeSettled && resumeTarget >= 5 && v.readyState >= 1) {
                  applyResumeSeek(p, v);
                }
                if (isFinite(v.currentTime) && v.currentTime > 0.5) {
                  if (resumeSettled || v.currentTime >= Math.max(0, resumeTarget - 5)) {
                    lastTime = v.currentTime;
                  }
                }
                reportProgress(v, p, false);
              });

              v.addEventListener('canplay', function() {
                applyResumeSeek(p, v);
                if (!didInitialPlay && v.paused) {
                  try {
                    var pr = v.play();
                    if (pr && pr.catch) pr.catch(function(){});
                  } catch(e) {}
                }
                reportProgress(v, p, true);
              });

              v.addEventListener('playing', function() {
                didInitialPlay = true;
                applyResumeSeek(p, v);
                reportProgress(v, p, true);
              });

              v.addEventListener('seeked', function() {
                if (isFinite(v.currentTime)) lastTime = v.currentTime;
                reportProgress(v, p, true);
                if (v.paused) {
                  try {
                    var pr = v.play();
                    if (pr && pr.catch) pr.catch(function(){});
                  } catch(e) {}
                }
              });

              v.addEventListener('error', function() {
                triggerRecover('video_error');
              });
            }

            var hookedJW = false;
            var pollCount = 0;
            var iv = setInterval(function() {
              pollCount++;
              var v = findVideo();
              var p = getPlayer();

              if (v) {
                hookVideoElement(v, p);
                if (!resumeSettled && resumeTarget >= 5 && v.readyState >= 1) {
                  applyResumeSeek(p, v);
                }
              }

              if (p && !hookedJW) {
                hookedJW = true;
                try {
                  p.on('time', function(ev) {
                    if (ev && isFinite(ev.position) && ev.position > 0.5) {
                      if (resumeSettled || ev.position >= Math.max(0, resumeTarget - 5)) {
                        lastTime = ev.position;
                      }
                    }
                    if (ev && isFinite(ev.duration) && ev.duration > 1) {
                      lastDur = ev.duration;
                    }
                    reportProgress(findVideo(), p, false);
                  });
                  p.on('firstFrame', function() {
                    didInitialPlay = true;
                    var vNow = findVideo();
                    applyResumeSeek(p, vNow);
                    reportProgress(vNow, p, true);
                  });
                  p.on('error', function() {
                    triggerRecover('jw_error');
                  });
                  p.on('setupError', function() {
                    triggerRecover('jw_setup_error');
                  });
                } catch(e) {}
              }

              // Trigger initial autoplay ONCE across JWPlayer, StreamFree, and direct HLS/MP4
              if (p && !didInitialPlay) {
                try {
                  var s = p.getState ? p.getState() : '';
                  if (s === 'idle') {
                    p.play(true);
                  } else if (s === 'playing' || s === 'buffering') {
                    didInitialPlay = true;
                  }
                } catch(e) {}
              } else if (!didInitialPlay && v && v.paused && v.readyState >= 1) {
                try {
                  var pr0 = v.play();
                  if (pr0 && pr0.catch) pr0.catch(function(){});
                } catch(e) {}
              }

              // Detect disconnect/error overlay rendered by player page (e.g. "mất kết nối" / "Thử lại")
              if (!recoverSent && pollCount > 3) {
                try {
                  var bodyText = (document.body && document.body.innerText) ? document.body.innerText.toLowerCase() : '';
                  if (bodyText.indexOf('mất kết nối') !== -1 || bodyText.indexOf('không thể phát') !== -1 || bodyText.indexOf('lỗi tải') !== -1) {
                    if (bodyText.indexOf('chỉ có thể phát trong iframe') === -1) {
                      triggerRecover('dom_disconnect_msg');
                    }
                  }
                } catch(e) {}
              }
            }, 500);
          } catch(e) {}
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(
            WeakCinemaScriptMessageHandler(context.coordinator),
            name: Self.bridgeName
        )
        config.userContentController.addUserScript(Self.buildDocumentStartScript(resumeSeconds: Int(resumeSeconds), isDirectMedia: isDirectMedia))
        config.userContentController.addUserScript(Self.buildDocumentEndScript(resumeSeconds: Int(resumeSeconds), isDirectMedia: isDirectMedia))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isUserInteractionEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let refBaseURL = referer.flatMap { URL(string: $0) }
        let loadBaseURL = isDirectMedia ? (apiBaseURL ?? refBaseURL) : refBaseURL
        context.coordinator.allowedEmbedHost = embedURL.host?.lowercased()
        context.coordinator.allowedParentHost = refBaseURL?.host?.lowercased()
        context.coordinator.allowedApiHost = apiBaseURL?.host?.lowercased()
        context.coordinator.onPlaybackTime = onPlaybackTime
        context.coordinator.onAutoRecover = onAutoRecover

        if context.coordinator.lastLoadedNonce != reloadNonce || context.coordinator.lastLoadedURL != embedURL {
            context.coordinator.lastLoadedNonce = reloadNonce
            context.coordinator.lastLoadedURL = embedURL
            context.coordinator.lastFastForward = false

            webView.configuration.userContentController.removeAllUserScripts()
            webView.configuration.userContentController.addUserScript(Self.buildDocumentStartScript(resumeSeconds: Int(resumeSeconds), isDirectMedia: isDirectMedia))
            webView.configuration.userContentController.addUserScript(Self.buildDocumentEndScript(resumeSeconds: Int(resumeSeconds), isDirectMedia: isDirectMedia))

            let escapedSrc = embedURL.absoluteString
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")

            let wrapperHTML: String
            if isDirectMedia {
                let hasSub = (subtitleURL?.isEmpty == false)
                let subTrackTag: String = {
                    guard let sub = subtitleURL, !sub.isEmpty else { return "" }
                    let escSub = sub
                        .replacingOccurrences(of: "&", with: "&amp;")
                        .replacingOccurrences(of: "\"", with: "&quot;")
                        .replacingOccurrences(of: "<", with: "&lt;")
                        .replacingOccurrences(of: ">", with: "&gt;")
                    return "<track kind=\"subtitles\" srclang=\"vi\" label=\"Tiếng Việt\" src=\"\(escSub)\" default />"
                }()
                let corsAttr = hasSub ? " crossorigin=\"anonymous\"" : ""
                wrapperHTML = """
                <!DOCTYPE html>
                <html>
                <head>
                  <meta charset="utf-8">
                  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
                  <style>
                    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
                    video { position: fixed; inset: 0; width: 100%; height: 100%; object-fit: contain; background: #000; display: block; }
                  </style>
                  <script>
                    window.__nhPostToPlayer = function(msg) {
                      window.postMessage(msg, '*');
                    };
                  </script>
                </head>
                <body>
                  <video id="nh-video" src="\(escapedSrc)" autoplay playsinline webkit-playsinline preload="auto"\(corsAttr)>
                    \(subTrackTag)
                  </video>
                </body>
                </html>
                """
            } else {
                wrapperHTML = """
                <!DOCTYPE html>
                <html>
                <head>
                  <meta charset="utf-8">
                  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
                  <meta name="referrer" content="origin">
                  <style>
                    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
                    iframe { position: fixed; inset: 0; width: 100%; height: 100%; border: 0; background: #000; display: block; }
                  </style>
                  <script>
                    window.__nhPostToPlayer = function(msg) {
                      var f = document.querySelector('iframe');
                      if (f && f.contentWindow) f.contentWindow.postMessage(msg, '*');
                    };
                  </script>
                </head>
                <body>
                  <iframe src="\(escapedSrc)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen webkitallowfullscreen referrerpolicy="origin" scrolling="no"></iframe>
                </body>
                </html>
                """
            }
            webView.loadHTMLString(wrapperHTML, baseURL: loadBaseURL)
            return
        }

        if context.coordinator.lastFastForward != isFastForwarding {
            context.coordinator.lastFastForward = isFastForwarding
            let rateStr = isFastForwarding ? "2.0" : "1.0"
            webView.evaluateJavaScript(
                "window.__nhPostToPlayer && window.__nhPostToPlayer({ cmd: 'rate', rate: \(rateStr) });",
                completionHandler: nil
            )
        }

        if context.coordinator.lastSeekNonce != seekNonce {
            context.coordinator.lastSeekNonce = seekNonce
            if let targetVal = seekTargetSeconds {
                webView.evaluateJavaScript(
                    "window.__nhPostToPlayer && window.__nhPostToPlayer({ cmd: 'seekTo', time: \(targetVal) });",
                    completionHandler: nil
                )
            } else if seekDeltaSeconds != 0 {
                let deltaVal = seekDeltaSeconds
                webView.evaluateJavaScript(
                    "window.__nhPostToPlayer && window.__nhPostToPlayer({ cmd: 'seekBy', delta: \(deltaVal) });",
                    completionHandler: nil
                )
            }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeName)
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var allowedEmbedHost: String?
        var allowedParentHost: String?
        var allowedApiHost: String?
        var lastLoadedURL: URL?
        var lastLoadedNonce: UUID?
        var lastSeekNonce: UUID?
        var lastFastForward: Bool = false
        var lastReportedTime: Double = 0
        var onPlaybackTime: (Double, Double) -> Void
        var onAutoRecover: (Double) -> Void

        init(
            allowedEmbedHost: String?,
            allowedParentHost: String?,
            allowedApiHost: String?,
            onPlaybackTime: @escaping (Double, Double) -> Void,
            onAutoRecover: @escaping (Double) -> Void
        ) {
            self.allowedEmbedHost = allowedEmbedHost
            self.allowedParentHost = allowedParentHost
            self.allowedApiHost = allowedApiHost
            self.onPlaybackTime = onPlaybackTime
            self.onAutoRecover = onAutoRecover
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            let secs = (body["seconds"] as? Double) ?? Double(body["seconds"] as? Int ?? 0)
            let dur = (body["duration"] as? Double) ?? Double(body["duration"] as? Int ?? 0)
            if secs > 0.5 {
                lastReportedTime = secs
            }
            if type == "time" {
                DispatchQueue.main.async { [weak self] in
                    self?.onPlaybackTime(secs, dur)
                }
            } else if type == "recover" {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.onAutoRecover(max(secs, self.lastReportedTime))
                }
            }
        }

        // Recover automatically if iOS WebKit terminates 4K WebContent process
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onAutoRecover(self.lastReportedTime)
            }
        }

        // Block 100% of popup windows / ad tabs
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            return nil
        }

        // Allow only our iframe wrapper parent host, API host, and embed host; block external ad redirects
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            if isMainFrame {
                if navigationAction.navigationType == .linkActivated {
                    decisionHandler(.cancel)
                    return
                }
                let host = url.host?.lowercased() ?? ""
                let matchesParent = allowedParentHost.map { !$0.isEmpty && (host == $0 || host.hasSuffix("." + $0)) } ?? false
                let matchesEmbed = allowedEmbedHost.map { !$0.isEmpty && (host == $0 || host.hasSuffix("." + $0)) } ?? false
                let matchesApi = allowedApiHost.map { !$0.isEmpty && (host == $0 || host.hasSuffix("." + $0)) } ?? false
                decisionHandler((matchesParent || matchesEmbed || matchesApi) ? .allow : .cancel)
                return
            }
            // Subframe / media subrequests: block obvious ad networks
            let lower = url.absoluteString.lowercased()
            let blockedTokens = ["doubleclick", "googlesyndication", "popads", "popcash", "adsterra", "exoclick", "propeller", "bet88", "8xbet", "kubet", "fb88"]
            if blockedTokens.contains(where: { lower.contains($0) }) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
