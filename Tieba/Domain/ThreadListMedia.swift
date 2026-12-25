import Foundation

/// The list service supplies separate small previews, gallery previews and
/// explicitly designated originals. Never rewrite URLs to invent a size or
/// use a preview as an original.
nonisolated struct ThreadListImage: Hashable, Sendable {
    let thumbnail: URL?
    let galleryPreview: URL
    let original: URL?

    var galleryImage: ThreadGalleryImage { .init(preview: galleryPreview, original: original) }

    static func confirmed(thumbnail: String, galleryPreview: String, original: String) -> Self? {
        let small = ThreadListMedia.safeImageURL(thumbnail)
        let large = ThreadListMedia.safeImageURL(galleryPreview)
        let original = ThreadListMedia.safeImageURL(original)
        guard let best = large ?? small ?? original else { return nil }
        return .init(thumbnail: small, galleryPreview: best, original: original)
    }
}

nonisolated struct ThreadListVideo: Hashable, Sendable {
    let playbackURL: URL?
    let poster: URL?

    static func confirmed(playback: String, poster: String) -> Self? {
        let stream = ThreadVideoSource.directURL(playback)
        let cover = ThreadListMedia.safeImageURL(poster)
        guard stream != nil || cover != nil else { return nil }
        return .init(playbackURL: stream, poster: cover)
    }
}

nonisolated struct ThreadListMedia: Hashable, Sendable {
    var images: [ThreadListImage] = []
    var video: ThreadListVideo? = nil

    /// Maximum three independently tappable media tiles. The gallery itself
    /// retains all returned images, in their actual image-list order.
    var visibleImageIndices: [Int] {
        Array(images.indices.lazy.filter { images[$0].thumbnail != nil }.prefix(video == nil ? 3 : 2))
    }

    var hasVisibleMedia: Bool { video != nil || !visibleImageIndices.isEmpty }

    static func safeImageURL(_ value: String) -> URL? {
        guard let url = URL(string: value), ThreadGalleryImage.isTrustedOriginal(url),
              url.fragment == nil, !url.path.isEmpty else { return nil }
        return url
    }
}
