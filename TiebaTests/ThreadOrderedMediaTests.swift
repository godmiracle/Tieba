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
            .richText([.text("先"), .emoji(code: "image_emoticon99", fallback: "image_emoticon99"), .text("读")]), .image(0), .text("中间链接"), .video(video),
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
        #expect(ThreadReadingBlock.build(decodedPost.fragments) == [
            .richText([.text("哈哈"), .emoji(code: "image_emoticon99", fallback: "image_emoticon99")])
        ])
    }

    @Test func richLinksAndMentionKeepExactServerTextAndNeverGuessTargets() throws {
        let safe = "https://tieba.baidu.com/f?kw=%E6%91%84%E5%BD%B1"
        let invalid = "javascript:alert(1)"
        let content = [
            ProtoWire.message(5, ProtoWire.concat(ProtoWire.varint(1, 1), ProtoWire.string(2, "摄影吧"), ProtoWire.string(3, safe))),
            ProtoWire.message(5, ProtoWire.concat(ProtoWire.varint(1, 4), ProtoWire.string(2, "@同名用户"), ProtoWire.varint(15, 123))),
            ProtoWire.message(5, ProtoWire.concat(ProtoWire.varint(1, 1), ProtoWire.string(2, "不安全链接"), ProtoWire.string(3, invalid))),
            ProtoWire.message(5, ProtoWire.concat(ProtoWire.varint(1, 11), ProtoWire.string(2, "哈哈"), ProtoWire.string(11, "image_emoticon2")))
        ]
        var post = ProtoWire.varint(1, 100)
        for item in content { post.append(item) }
        let result = try TiebaReadOnlyResponseDecoder().decodePostPage(from: ProtoWire.message(2, ProtoWire.message(6, post)))
        let decoded = try #require(result.posts.first)
        #expect(ThreadReadingBlock.build(decoded.fragments) == [.richText([
            .link(text: "摄影吧", url: URL(string: safe)!),
            .text("@同名用户不安全链接"),
            .emoji(code: "image_emoticon2", fallback: "哈哈")
        ])])
        #expect(ThreadRichLinkPolicy.safeURL("http://tieba.baidu.com/p/123?q=1")?.absoluteString == "https://tieba.baidu.com/p/123?q=1")
        for value in ["http://example.test/path", "javascript:alert(1)", "file:///tmp/a", "https://secret@tieba.baidu.com/f", "https://tieba.baidu.com:8443/f", "/f?kw=abc", "https://"] {
            #expect(ThreadRichLinkPolicy.safeURL(value) == nil)
        }
        #expect(ThreadRichLinkPolicy.safeURL("https://example.test/path?q=1")?.absoluteString == "https://example.test/path?q=1")
    }

    @Test func emojiAllowlistIsExactAndUnknownCodeRemainsReadable() {
        for code in ["image_emoticon1","image_emoticon2","image_emoticon25","image_emoticon99"] {
            let url = ThreadEmojiAsset.url(for: code)
            #expect(url?.host == "tb2.bdstatic.com")
            #expect(url?.path == "/tb/editor/images/client/\(code).png")
        }
        for code in ["image_emoticon3", "image_emoticon01", "image_emoticon", "image_emoticon1000", "../x", "滑稽", "image_emoticon25?x"] {
            #expect(ThreadEmojiAsset.url(for: code) == nil)
        }
        #expect(ThreadReadingBlock.build([.emoji("image_emoticon1000"), .emoji("🙂"), .emoji("")]) == [.text("image_emoticon1000🙂[贴吧表情]")])
    }

}
