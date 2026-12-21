import SwiftUI
import UIKit

final class HubImageCache {
    static let shared = HubImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 120
        cache.totalCostLimit = 40 * 1024 * 1024 // 40 MB
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 30 * 1024 * 1024, diskCapacity: 80 * 1024 * 1024)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.httpCookieStorage = .shared
        cfg.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: cfg)

        let liveCfg = URLSessionConfiguration.default
        liveCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        liveCfg.urlCache = nil
        liveCfg.httpCookieStorage = .shared
        liveCfg.timeoutIntervalForRequest = 8
        self.liveSession = URLSession(configuration: liveCfg)
    }

    private let liveSession: URLSession

    func loadLiveSnapshot(url: URL) async -> UIImage? {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, resp) = try await liveSession.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 { return nil }
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    func image(for url: URL) -> UIImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    func load(url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let hit = cache.object(forKey: key) {
            return hit
        }
        do {
            let (data, resp) = try await session.data(from: url)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 { return nil }
            guard let img = UIImage(data: data) else { return nil }
            let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
            cache.setObject(img, forKey: key, cost: cost)
            return img
        } catch {
            return nil
        }
    }
}

struct CachedAsyncImage<Placeholder: View>: View {
    let url: URL?
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?
    @State private var failed: Bool = false

    init(
        url: URL?,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder
        if let url, let cached = HubImageCache.shared.image(for: url) {
            _loadedImage = State(initialValue: cached)
        }
    }

    var body: some View {
        Group {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Color(uiColor: .tertiarySystemFill)
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let cached = HubImageCache.shared.image(for: url) {
                loadedImage = cached
                return
            }
            if let img = await HubImageCache.shared.load(url: url) {
                loadedImage = img
            } else {
                failed = true
            }
        }
    }
}

/// Flicker-free live camera snapshot view: retains the previous frame while loading the next tick.
struct LiveCameraFrameView: View {
    let url: URL?
    var fallbackURL: URL? = nil

    @State private var currentImage: UIImage?
    @State private var failedInitial = false

    var body: some View {
        ZStack {
            if let img = currentImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if failedInitial {
                CyberTheme.cardAlt
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "video.slash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("NO SIGNAL")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    )
            } else {
                CyberTheme.cardAlt
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let img = await HubImageCache.shared.loadLiveSnapshot(url: url) {
                currentImage = img
                failedInitial = false
                return
            }
            if currentImage == nil, let fb = fallbackURL, let img = await HubImageCache.shared.load(url: fb) {
                currentImage = img
                failedInitial = false
                return
            }
            if currentImage == nil {
                failedInitial = true
            }
        }
    }
}
