import SwiftUI
import ImageIO
import UIKit

struct ThreadOrderedContentView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let fragments: [TiebaContentFragment]
    let identity: String
    let postID: Int64
    var onPresentOverlay: () -> Void = {}
    @State private var presentation: Presentation?

    private enum Presentation: Identifiable {
        case images(Int)
        case video(URL)
        var id: String {
            switch self {
            case .images(let index): "image-\(index)"
            case .video: "video"
            }
        }
    }

    private var images: [ThreadGalleryImage] { fragments.compactMap(ThreadGalleryImage.from) }

    var body: some View {
        let palette = readingThemeStore.theme.palette
        let images = self.images
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ThreadReadingBlock.build(fragments).enumerated()), id: \.offset) { offset, block in
                switch block {
                case .text(let text):
                    Text(text)
                        .font(.body)
                        .foregroundStyle(palette.primaryText)
                        .lineSpacing(6)
                        .textSelection(.enabled)
                case .richText(let runs):
                    ThreadRichParagraph(runs: runs, onPresentOverlay: onPresentOverlay)
                        .accessibilityIdentifier("\(identity)-rich-\(postID)-\(offset)")
                case .image(let index):
                    if images.indices.contains(index) {
                        Button { onPresentOverlay(); presentation = .images(index) } label: {
                            ThreadBoundedImage(url: images[index].preview, useInlinePreview: true) { phase in
                                switch phase {
                                case .empty: ProgressView().tint(palette.accent)
                                case .success(let image): image.resizable().scaledToFit()
                                case .failure:
                                    Label("预览加载失败，点击查看图片", systemImage: "photo.badge.exclamationmark")
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(identity == "thread" ? "查看楼层图片 \(index + 1)" : "查看楼中楼图片 \(index + 1)")
                        .accessibilityIdentifier("\(identity)-image-\(postID)-\(index)")
                    }
                case .video(let url):
                    if let url {
                        Button { onPresentOverlay(); presentation = .video(url) } label: {
                            Label("播放视频", systemImage: "play.circle.fill")
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("\(identity)-video-\(postID)-\(offset)")
                    } else {
                        Label("暂无法播放此视频", systemImage: "video.slash")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
        }
        .fullScreenCover(item: $presentation) { item in
            switch item {
            case .images(let index): ThreadImageGallery(images: images, index: index)
                    .environment(\.readingThemeStore, readingThemeStore)
            case .video(let url): ThreadVideoPlayerView(url: url)
            }
        }
    }
}


/// Native inline rendering; selection remains enabled. The environment only
/// handles the validated links in this paragraph, and never opens on load.
private struct ThreadRichParagraph: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.openURL) private var systemOpenURL
    let runs: [ThreadInlineRun]
    let onPresentOverlay: () -> Void
    @State private var images: [String: UIImage] = [:]
    @State private var requestedLink: URL?

    private var composed: Text {
        runs.reduce(Text("")) { output, run in
            switch run {
            case .text(let text): return output + Text(text)
            case .link(let text, let url):
                var label = AttributedString(text)
                label.link = url
                return output + Text(label)
            case .emoji(let code, let fallback):
                guard !voiceOver, let image = images[code] else { return output + Text(fallback) }
                return output + Text(Image(uiImage: image))
            }
        }
    }

    private var codes: [String] {
        var seen = Set<String>()
        return runs.compactMap { run in
            guard case let .emoji(code, _) = run, seen.insert(code).inserted else { return nil }
            return code
        }
    }

    var body: some View {
        composed
            .font(.body)
            .foregroundStyle(readingThemeStore.theme.palette.primaryText)
            .tint(readingThemeStore.theme.palette.accent)
            .lineSpacing(6)
            .textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { url in
                guard let checked = ThreadRichLinkPolicy.safeURL(url.absoluteString),
                      runs.contains(where: { run in
                          guard case let .link(_, link) = run else { return false }
                          return link == checked
                      }) else { return .discarded }
                onPresentOverlay()
                requestedLink = checked
                return .handled
            })
            .alert("打开网页？", isPresented: Binding(get: { requestedLink != nil }, set: { if !$0 { requestedLink = nil } }), presenting: requestedLink) { url in
                Button("打开网页") { requestedLink = nil; systemOpenURL(url) }
                Button("取消", role: .cancel) { requestedLink = nil }
            } message: { url in
                Text(url.absoluteString)
            }
            .task(id: codes) {
                images = [:]
                for code in codes {
                    guard !Task.isCancelled else { return }
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") {
                        if ProcessInfo.processInfo.arguments.contains("-ui-testing-rich-body"), code == "image_emoticon25" {
                            let synthetic = UIGraphicsImageRenderer(size: CGSize(width: 18, height: 18)).image { context in
                                UIColor.systemYellow.setFill()
                                context.fill(CGRect(x: 1, y: 1, width: 16, height: 16))
                            }
                            images[code] = synthetic
                        }
                        continue // Never network for Mock emoji fixtures.
                    }
                    #endif
                    if let cg = await ThreadEmojiImageLoader.shared.image(for: code), !Task.isCancelled {
                        images[code] = UIImage(cgImage: cg, scale: max(2, CGFloat(cg.width) / 20), orientation: .up)
                    }
                }
            }
    }
}

nonisolated private final class ThreadEmojiNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// At most four known keys, small bounded PNG input and thumbnails, anonymous
/// ephemeral transport with no redirects. The actor coalesces repeated tokens.
private actor ThreadEmojiImageLoader {
    static let shared = ThreadEmojiImageLoader()
    private var cache: [String: CGImage] = [:]
    private var failures: [String: Date] = [:]
    private var pending: [String: Task<CGImage?, Never>] = [:]
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        session = URLSession(configuration: config, delegate: ThreadEmojiNoRedirect(), delegateQueue: nil)
    }

    func image(for code: String) async -> CGImage? {
        guard let url = ThreadEmojiAsset.url(for: code) else { return nil }
        if let cached = cache[code] { return cached }
        if let failed = failures[code], Date().timeIntervalSince(failed) < 60 { return nil }
        if let active = pending[code] { return await active.value }
        let task = Task { await self.fetch(url) }
        pending[code] = task
        let image = await task.value
        pending[code] = nil
        if let image { cache[code] = image; failures[code] = nil } else { failures[code] = Date() }
        return image
    }

    private func fetch(_ url: URL) async -> CGImage? {
        do {
            let limit = 128 * 1024
            let (bytes, response) = try await session.bytes(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == url, http.mimeType?.lowercased() == "image/png",
                  http.expectedContentLength <= Int64(limit) else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { return nil }
                data.append(byte)
            }
            guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetCount(source) == 1,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, width <= 512, height <= 512 else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 48,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary)
        } catch { return nil }
    }
}
