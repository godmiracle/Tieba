import SwiftUI
import ImageIO
import UIKit

/// 保留系统分页，实际解码窗口仅当前页及两侧各一页。
nonisolated enum ThreadGalleryDisplayPolicy {
    static func isNear(_ page: Int, current: Int) -> Bool {
        page >= max(0, current - 1) && page <= current + 1
    }

    static func original(for image: ThreadGalleryImage, enabled: Bool, isCurrent: Bool) -> URL? {
        guard enabled, isCurrent, let original = image.original,
              original != image.preview, ThreadGalleryImage.isTrustedOriginal(original) else { return nil }
        return original
    }
}

/// 使用既有无凭据、无重定向、32 MB 单文件上限下载器；在 actor 中有界解码后立刻清理临时文件。
actor ThreadGalleryOriginalDecoder {
    private let service: any ThreadOriginalImageServing
    init(service: any ThreadOriginalImageServing = ThreadOriginalImageStore()) { self.service = service }
    func image(for url: URL) async throws -> CGImage {
        let file = try await service.download(url)
        defer { file.remove() }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithURL(file.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let result = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 4096,
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw ThreadOriginalImageError.invalidImage }
        try Task.checkCancellation()
        return result
    }
}

/// 预览始终可独立显示。仅当前页主动获取真实原图；换页、关闭或关闭设置时取消任务并释放原图栅格。
enum ThreadGalleryOriginalStatus: Equatable {
    case preview, loading, loaded, fallback
    var title: String? {
        switch self {
        case .preview: nil
        case .loading: "正在加载原图"
        case .loaded: "原图"
        case .fallback: "原图加载失败 · 预览图"
        }
    }
    var identifier: String {
        switch self {
        case .preview: "thread-gallery-original-preview"
        case .loading: "thread-gallery-original-loading"
        case .loaded: "thread-gallery-original-loaded"
        case .fallback: "thread-gallery-original-fallback"
        }
    }
}

struct ThreadGalleryDisplayImage<Content: View>: View {
    let preview: URL
    let original: URL?
    let onStatus: (ThreadGalleryOriginalStatus) -> Void
    @ViewBuilder let content: (ThreadImagePhase) -> Content
    @State private var raster: CGImage?
    @State private var loadedURL: URL?

    var body: some View {
        Group {
            if let original, loadedURL == original, let raster {
                content(.success(Image(decorative: raster, scale: 1)))
            } else {
                ThreadBoundedImage(url: preview, content: content)
            }
        }
        .task(id: original) {
            raster = nil; loadedURL = nil
            guard let original else { onStatus(.preview); return }
            onStatus(.loading)
            do {
                #if DEBUG
                let result: CGImage
                if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures"),
                   ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-originals"),
                   original.path.contains("fixture-original-") {
                    guard original.path.contains("fixture-original-1"),
                          let cg = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 300)).image(actions: { ctx in
                              UIColor.systemGreen.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
                          }).cgImage else { throw ThreadOriginalImageError.invalidImage }
                    result = cg
                } else { result = try await ThreadGalleryOriginalDecoder().image(for: original) }
                #else
                let result = try await ThreadGalleryOriginalDecoder().image(for: original)
                #endif
                try Task.checkCancellation()
                raster = result; loadedURL = original
                onStatus(.loaded)
            } catch {
                guard !Task.isCancelled else { return }
                onStatus(.fallback)
            }
        }
        .onDisappear { raster = nil; loadedURL = nil }
    }

}
