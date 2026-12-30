import SwiftUI
import ImageIO

/// The detail link and media buttons are siblings, not nested controls.
struct ThreadListMediaCard<Content: View>: View {
    let thread: ThreadSummary
    @ViewBuilder let content: () -> Content

    var body: some View {
        if thread.listMedia.hasVisibleMedia {
            VStack(alignment: .leading, spacing: 8) {
                content().buttonStyle(.plain)
                ThreadListMediaPreview(media: thread.listMedia, threadID: thread.id)
            }
        } else {
            content()
        }
    }
}

private struct ThreadListMediaPreview: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let media: ThreadListMedia
    let threadID: Int64
    @State private var presentation: Presentation?

    private enum Presentation: Identifiable {
        case image(Int)
        case video(URL)

        var id: String {
            switch self {
            case .image(let index): "image-\(index)"
            case .video: "video"
            }
        }
    }

    var body: some View {
        let indices = media.visibleImageIndices
        HStack(spacing: 6) {
            ForEach(indices, id: \.self) { index in
                if let thumbnail = media.images[index].thumbnail {
                    Button {
                        presentation = .image(index)
                    } label: {
                        tile(thumbnail)
                            .overlay(alignment: .bottomTrailing) {
                                if index == indices.last, media.images.count > indices.count {
                                    Text("+\(media.images.count - indices.count)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(5)
                                        .background(.black.opacity(0.7), in: Capsule())
                                        .padding(5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看帖子图片 \(index + 1)，共 \(media.images.count) 张")
                    .accessibilityIdentifier("list-media-image-\(threadID)-\(index)")
                }
            }
            if let video = media.video {
                if let playback = video.playbackURL {
                    Button {
                        presentation = .video(playback)
                    } label: {
                        videoTile(video.poster, isPlayable: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放帖子视频")
                    .accessibilityIdentifier("list-media-video-\(threadID)")
                } else {
                    videoTile(video.poster, isPlayable: false)
                        .accessibilityLabel("视频暂无法播放")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .fullScreenCover(item: $presentation) { item in
            switch item {
            case .image(let index):
                ThreadImageGallery(images: media.images.map(\.galleryImage), index: index)
                    .environment(\.readingThemeStore, readingThemeStore)
            case .video(let url):
                ThreadVideoPlayerView(url: url)
            }
        }
    }

    private func tile(_ url: URL?) -> some View {
        ListMediaThumbnail(url: url)
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(Rectangle())
    }

    private func videoTile(_ poster: URL?, isPlayable: Bool) -> some View {
        tile(poster)
            .overlay {
                Image(systemName: isPlayable ? "play.circle.fill" : "video.slash")
                    .font(.system(size: 30))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(.black.opacity(0.6), in: Circle())
            }
    }
}

private struct ListMediaThumbnail: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let url: URL?
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        let palette = readingThemeStore.theme.palette
        GeometryReader { geometry in
            ZStack {
                palette.placeholder
                #if DEBUG
                if isFixture {
                    Color.blue
                } else {
                    content
                }
                #else
                content
                #endif
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { return }
            #if DEBUG
            if isFixture { return }
            #endif
            do {
                let loaded = try await ListMediaThumbnailLoader.shared.image(for: url)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        } else if failed || url == nil {
            Image(systemName: failed ? "photo.badge.exclamationmark" : "photo")
                .foregroundStyle(readingThemeStore.theme.palette.secondaryText)
        } else {
            ProgressView().accessibilityLabel("正在加载图片")
        }
    }

    #if DEBUG
    private var isFixture: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures")
            && ProcessInfo.processInfo.arguments.contains("-ui-testing-list-media")
            && url?.host == "fixture.invalid"
    }
    #endif
}

nonisolated private final class ListMediaNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The feed loads only explicit small variants. Limit response bytes, decode
/// one downsampled frame on this actor, and bound the decoded in-memory cache.
/// No Cookie/credentials, persistent cache, autoplay or per-card detail calls.
actor ListMediaThumbnailLoader {
    static let shared = ListMediaThumbnailLoader()
    /// Detail inline previews need more resolution than a feed tile,
    /// but never decode the original bitmap into the scrolling document.
    static let inline = ListMediaThumbnailLoader(byteLimit: 8 * 1024 * 1024,
        maximumPixel: 1280, cacheCount: 24, cacheCost: 32 * 1024 * 1024,
        connectionsPerHost: 2, rejectAnimation: true)
    private let cache = NSCache<NSURL, CGImage>()
    private let session: URLSession
    private struct Pending {
        let task: Task<CGImage, Error>
        var subscribers: Set<UUID>
    }
    private var pending: [URL: Pending] = [:]
    private let byteLimit: Int
    private let maximumPixel: Int
    private let rejectAnimation: Bool

    // Session injection is for deterministic URLProtocol tests; production
    // instances always use the anonymous, no-redirect configuration below.
    init(byteLimit: Int = 2 * 1024 * 1024, maximumPixel: Int = 420,
         cacheCount: Int = 96, cacheCost: Int = 24 * 1024 * 1024,
         connectionsPerHost: Int = 4, rejectAnimation: Bool = false,
         session injectedSession: URLSession? = nil) {
        self.byteLimit = byteLimit
        self.maximumPixel = maximumPixel
        self.rejectAnimation = rejectAnimation
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.httpMaximumConnectionsPerHost = connectionsPerHost
        session = injectedSession ?? URLSession(configuration: config, delegate: ListMediaNoRedirect(), delegateQueue: nil)
        cache.countLimit = cacheCount
        cache.totalCostLimit = cacheCost
    }

    func image(for url: URL) async throws -> CGImage {
        guard ThreadListMedia.safeImageURL(url.absoluteString) == url else { throw ThreadPreviewImageFailure.unavailable }
        try Task.checkCancellation()
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let subscriber = UUID()
        let task: Task<CGImage, Error>
        if var active = pending[url] {
            active.subscribers.insert(subscriber)
            pending[url] = active
            task = active.task
        } else {
            task = Task { try await fetch(url) }
            pending[url] = .init(task: task, subscribers: [subscriber])
        }
        return try await withTaskCancellationHandler {
            defer { unsubscribe(subscriber, from: url) }
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            Task { await self.unsubscribe(subscriber, from: url) }
        }
    }

    private func unsubscribe(_ subscriber: UUID, from url: URL) {
        guard var active = pending[url], active.subscribers.remove(subscriber) != nil else { return }
        if active.subscribers.isEmpty {
            pending.removeValue(forKey: url)
            active.task.cancel()
        } else {
            pending[url] = active
        }
    }

    private func fetch(_ url: URL) async throws -> CGImage {
        let (bytes, response) = try await session.bytes(from: url)
        // Explicitly terminate the transport on a bad header, size overflow or
        // cancellation; never collect the whole response then check its size.
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.mimeType?.lowercased().hasPrefix("image/") == true else {
            throw ThreadPreviewImageFailure.unavailable
        }
        guard http.expectedContentLength <= Int64(byteLimit) else { throw ThreadPreviewImageFailure.tooLarge }
        let data = try await withTaskCancellationHandler {
            var data = Data()
            for try await byte in bytes {
                guard data.count < byteLimit else { throw ThreadPreviewImageFailure.tooLarge }
                data.append(byte)
                if data.count % 16_384 == 0 { try Task.checkCancellation() }
            }
            return data
        } onCancel: { bytes.task.cancel() }
        try Task.checkCancellation()
        let thumbnail = try ThreadPreviewRaster.decode(data, maximumPixel: maximumPixel, rejectAnimation: rejectAnimation)
        try Task.checkCancellation()
        cache.setObject(thumbnail, forKey: url as NSURL, cost: thumbnail.bytesPerRow * thumbnail.height)
        return thumbnail
    }
}


/// ImageIO materializes only a bounded first-frame preview. Keep this pure seam
/// so pixel limits can be verified with local synthetic data, no media request.
nonisolated enum ThreadPreviewImageFailure: Error, Equatable {
    case unavailable, tooLarge, animatedImage
}

nonisolated enum ThreadPreviewRaster {
    static func decode(_ data: Data, maximumPixel: Int, rejectAnimation: Bool = false) throws -> CGImage {
        guard maximumPixel > 0,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ThreadPreviewImageFailure.unavailable
        }
        if rejectAnimation && CGImageSourceGetCount(source) > 1 {
            throw ThreadPreviewImageFailure.animatedImage
        }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixel,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) else { throw ThreadPreviewImageFailure.unavailable }
        return image
    }
}
