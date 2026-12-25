import Foundation
import Testing
import SwiftProtobuf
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
        var post = TBProtoPost()
        post.id = 100
        post.content = candidates.map {
            var value = TBProtoPbContent()
            value.type = 5
            value.link = $0
            return value
        }
        var normalLink = TBProtoPbContent()
        normalLink.type = 1
        normalLink.link = candidates[0]
        normalLink.text = "链接"
        post.content.append(normalLink)
        var envelope = TBProtoPbPageResIdl()
        envelope.data.postList = [post]
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: envelope.serializedData())
        let fragments = decoded.posts[0].fragments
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
        var label = TBProtoPbContent()
        label.type = 2
        label.text = "哈哈"
        var code = TBProtoPbContent()
        code.type = 2
        code.c = "image_emoticon99"
        var envelope = TBProtoPbPageResIdl()
        var post = TBProtoPost()
        post.id = 100
        post.content = [label, code]
        envelope.data.postList = [post]
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: envelope.serializedData())
        #expect(ThreadReadingBlock.build(decoded.posts[0].fragments) == [.text("哈哈[贴吧表情]")])
    }
}
