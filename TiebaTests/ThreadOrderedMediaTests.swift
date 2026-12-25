import Foundation
import Testing
@testable import Tieba

@Suite
struct ThreadOrderedMediaTests {
    @Test func directVideoOnlyFromVerifiedTypeAndCDN() throws {
        let candidates = [
            "http://tb-video.bdstatic.com/path/video.mp4?signature=fixture",
            "https://tb-video.bdstatic.com.evil.invalid/path/video.mp4",
            "https://tb-video.bdstatic.com/path/video.m3u8",
            "https://user@tb-video.bdstatic.com/path/video.mp4",
            "https://tb-video.bdstatic.com:8443/path/video.mp4",
            "https://tieba.baidu.com/p/123"
        ]
        // Independent wire fixture: do not invoke the existing hand-written
        // protobuf Message serializer (its default Equatable path recurses).
        let videos = candidates.map { link in
            ProtoWire.message(5, ProtoWire.concat(
                ProtoWire.varint(1, 5),
                ProtoWire.string(3, link)
            ))
        }
        let normalLink = ProtoWire.message(5, ProtoWire.concat(
            ProtoWire.varint(1, 1),
            ProtoWire.string(2, "链接"),
            ProtoWire.string(3, candidates[0])
        ))
        var post = ProtoWire.varint(1, 100)
        for video in videos { post.append(video) }
        post.append(normalLink)
        let wire = ProtoWire.message(2, ProtoWire.message(6, post))
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: wire)
        let decodedPost = try #require(decoded.posts.first)
        let fragments = decodedPost.fragments
        try #require(fragments.count == 7)
        #expect(fragments.first == .video(URL(string: "https://tb-video.bdstatic.com/path/video.mp4?signature=fixture")))
        #expect(Array(fragments.dropFirst().dropLast()) == Array(repeating: .video(nil), count: 5))
        if case .link? = fragments.last { } else { Issue.record("普通文本链接不得成为视频") }
    }

    @Test func preservesFragmentOrderAndDuplicateImageOccurrence() {
        let image = URL(string: "https://tiebapic.baidu.com/example.png")!
        let video = URL(string: "https://tb-video.bdstatic.com/example.mp4")!
        let fragments: [TiebaContentFragment] = [
            .text("先"), .emoji("image_emoticon99"), .text("读"), .image(image),
            .text("中间"), .link(text: "链接", url: nil), .video(video), .emoji("🙂"),
            .image(image), .text("最后"), .video(nil)
        ]
        #expect(ThreadReadingBlock.build(fragments) == [
            .text("先[贴吧表情]读"), .image(0), .text("中间链接"), .video(video),
            .text("🙂"), .image(1), .text("最后"), .video(nil)
        ])
    }

    @Test func emojiServerTextOrCodeFallback() throws {
        let wire = ProtoWire.message(2, ProtoWire.message(6, ProtoWire.concat(
            ProtoWire.varint(1, 100),
            ProtoWire.message(5, ProtoWire.concat(
                ProtoWire.varint(1, 2),
                ProtoWire.string(2, "哈哈")
            )),
            ProtoWire.message(5, ProtoWire.concat(
                ProtoWire.varint(1, 2),
                ProtoWire.string(11, "image_emoticon99")
            ))
        )))
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: wire)
        let decodedPost = try #require(decoded.posts.first)
        try #require(decodedPost.fragments.count == 2)
        #expect(ThreadReadingBlock.build(decodedPost.fragments) == [.text("哈哈[贴吧表情]")])
    }
}
