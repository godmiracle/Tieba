import Foundation
import Testing
@testable import Tieba

struct ThreadListMediaTests {
    @Test
    func verifiedMediaVariantsAndVideoDecodeThroughBothActualEnvelopes() throws {
        let first = image("1")
        let second = image("2")
        let clip = ProtoWire.concat(
            ProtoWire.string(2, "http://tb-video.bdstatic.com/demo.mp4"),
            ProtoWire.string(6, "https://tiebapic.baidu.com/poster.jpg"))
        let row = ProtoWire.concat(ProtoWire.varint(1, 123), ProtoWire.string(3, "测试帖"),
            ProtoWire.message(22, first), ProtoWire.message(22, ProtoWire.varint(1, 5)),
            ProtoWire.message(22, second), ProtoWire.message(79, clip),
            // The same images in first-post content must not be appended again.
            ProtoWire.message(142, ProtoWire.concat(ProtoWire.varint(1, 3),
                ProtoWire.string(9, "https://tiebapic.baidu.com/large-1.jpg"),
                ProtoWire.string(25, "https://tiebapic.baidu.com/original-1.jpg"))))
        let decoder = TiebaReadOnlyResponseDecoder()
        let forum = try decoder.decodeThreadPage(from: ProtoWire.message(2, ProtoWire.message(7, row)))
        let recommended = try decoder.decodePersonalizedPostPage(from: ProtoWire.message(2, ProtoWire.message(2, row)), page: 1)
        let media = try #require(forum.threads.first?.listMedia)
        #expect(media.images.map { $0.thumbnail?.lastPathComponent } == ["thumb-1.jpg", "thumb-2.jpg"])
        #expect(media.images.map { $0.galleryPreview.lastPathComponent } == ["large-1.jpg", "large-2.jpg"])
        #expect(media.images.map { $0.original?.lastPathComponent } == ["original-1.jpg", "original-2.jpg"])
        #expect(media.video?.playbackURL?.absoluteString == "https://tb-video.bdstatic.com/demo.mp4")
        #expect(media.video?.poster?.lastPathComponent == "poster.jpg")
        #expect(recommended.threads.first?.listMedia == media)
        #expect(recommended.threads.first?.withForumID(1).listMedia == media)
    }

    @Test
    func malformedAndUnknownMediaDoNotPoisonReadableThreadOrInventOriginal() throws {
        let previewOnly = ProtoWire.concat(ProtoWire.varint(1, 3),
            ProtoWire.string(3, "https://tiebapic.baidu.com/preview.jpg"),
            ProtoWire.string(15, "https://evil.example/original.jpg"))
        let unsafe = ProtoWire.concat(ProtoWire.varint(1, 3),
            ProtoWire.string(3, "https://other.example/preview.jpg"),
            ProtoWire.string(8, "https://user@tiebapic.baidu.com/large.jpg"))
        let unknownType = ProtoWire.concat(ProtoWire.varint(1, 5),
            ProtoWire.string(3, "https://tiebapic.baidu.com/video-poster.jpg"))
        let clip = ProtoWire.concat(ProtoWire.string(2, "https://untrusted.example/demo.mp4"),
            ProtoWire.string(6, "https://tiebapic.baidu.com/poster.jpg"))
        let row = ProtoWire.concat(ProtoWire.varint(1, 123), ProtoWire.string(3, "测试帖"),
            ProtoWire.message(22, Data([0xff])), ProtoWire.message(22, previewOnly),
            ProtoWire.message(22, unsafe), ProtoWire.message(22, unknownType), ProtoWire.message(79, clip))
        let decoder = TiebaReadOnlyResponseDecoder()
        let page = try decoder.decodeThreadPage(from: ProtoWire.message(2, ProtoWire.message(7, row)))
        let thread = try #require(page.threads.first)
        #expect(thread.title == "测试帖")
        #expect(thread.listMedia.images.count == 1)
        #expect(thread.listMedia.images.first?.original == nil)
        #expect(thread.listMedia.video?.playbackURL == nil)
        #expect(thread.listMedia.video?.poster != nil)
        #expect(ThreadListMediaDecoder.decode(media: [Data([0xff])], video: nil).hasVisibleMedia == false)
    }

    @Test
    func compactTilesRetainEntireOrderedGalleryAndDoNotFetchUntargetedOriginals() {
        var media = ThreadListMediaDecoder.decode(media: (1...5).map { image(String($0)) }, video: nil)
        #expect(media.visibleImageIndices == [0, 1, 2])
        #expect(media.images.count == 5)
        media.video = .confirmed(playback: "http://tb-video.bdstatic.com/demo.mp4", poster: "")
        #expect(media.visibleImageIndices == [0, 1])
        // A large image without an explicit small variant is gallery-only.
        let galleryOnly = ThreadListImage.confirmed(thumbnail: "", galleryPreview: "https://tiebapic.baidu.com/large.jpg", original: "")
        #expect(galleryOnly != nil)
        #expect(galleryOnly?.thumbnail == nil)
        if let galleryOnly { media.images.insert(galleryOnly, at: 0) }
        #expect(media.visibleImageIndices == [1, 2])
        #expect(media.images.count == 6)
    }

    private func image(_ index: String) -> Data {
        ProtoWire.concat(ProtoWire.varint(1, 3),
            ProtoWire.string(3, "https://tiebapic.baidu.com/thumb-\(index).jpg"),
            ProtoWire.string(8, "https://tiebapic.baidu.com/large-\(index).jpg"),
            ProtoWire.string(15, "https://tiebapic.baidu.com/original-\(index).jpg"))
    }
}
