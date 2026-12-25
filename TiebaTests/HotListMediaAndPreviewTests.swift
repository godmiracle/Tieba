import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import Testing
@testable import Tieba

@MainActor
struct HotListMediaAndPreviewTests {
    @Test func hotJSONUsesExplicitVariantsAndIsolatesMalformedMediaWithoutOriginalGuess() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HotAndPreviewFixtureProtocol.self]
        let service = TiebaAPIClient(session: URLSession(configuration: configuration))
        let topic = HotTopic(id: "fixture-media", title: "合成", summary: "", imageURL: nil, discussionCount: 0, rank: 1)
        let rows = try await service.fetchThreads(topic: topic, page: 1)
        #expect(rows.map(\.id) == [701, 702, 703])
        try #require(rows.count == 3)
        let media = try #require(rows.first?.listMedia)
        #expect(media.images.map { $0.thumbnail?.lastPathComponent } == ["small1.jpg", "small2.jpg"])
        #expect(media.images.map(\.galleryPreview.lastPathComponent) == ["big1.jpg", "small2.jpg"])
        #expect(media.images.allSatisfy { $0.original == nil })
        #expect(media.video?.playbackURL?.absoluteString == "https://tb-video.bdstatic.com/test.mp4")
        #expect(media.video?.poster?.lastPathComponent == "poster.jpg")
        #expect(rows[0].title == "首条合成热帖")
        #expect(rows[1].listMedia.images.isEmpty)
        #expect(rows[1].listMedia.video?.playbackURL == nil)
        #expect(rows[1].listMedia.video?.poster?.lastPathComponent == "poster2.jpg")
        #expect(!rows[2].listMedia.hasVisibleMedia)
    }

    @Test func actualStreamAndDeclaredSizeBothFailAtConfiguredByteBudget() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HotAndPreviewFixtureProtocol.self]
        let loader = ListMediaThumbnailLoader(byteLimit: 32, session: URLSession(configuration: configuration))
        for filename in ["stream-oversize.png", "header-oversize.png"] {
            let url = try #require(URL(string: "https://tiebapic.baidu.com/\(filename)"))
            do {
                _ = try await loader.image(for: url)
                Issue.record("Exceeding the byte limit must never produce a usable preview")
            } catch let error as ThreadPreviewImageFailure {
                #expect(error == .tooLarge)
            }
        }
    }

    @Test func syntheticLargePhotoDownsamplesWithoutChangingAspectAndRejectsMultiFrameForInline() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 800), format: format)
            .pngData { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1600, height: 800))
            }
        let inline = try ThreadPreviewRaster.decode(png, maximumPixel: 1280, rejectAnimation: true)
        #expect(inline.width == 1280)
        #expect(inline.height == 640)
        let tile = try ThreadPreviewRaster.decode(png, maximumPixel: 420)
        #expect(tile.width == 420)
        #expect(tile.height == 210)

        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, UTType.gif.identifier as CFString, 2, nil))
        CGImageDestinationAddImage(destination, tile, nil)
        CGImageDestinationAddImage(destination, tile, nil)
        #expect(CGImageDestinationFinalize(destination))
        #expect(throws: ThreadPreviewImageFailure.animatedImage) {
            try ThreadPreviewRaster.decode(data as Data, maximumPixel: 1280, rejectAnimation: true)
        }
        // Existing list still takes a bounded first-frame preview.
        let gifPoster = try ThreadPreviewRaster.decode(data as Data, maximumPixel: 420)
        #expect(gifPoster.width <= 420)
    }
}

private final class HotAndPreviewFixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let client, let url = request.url else { return }
        let body: Data
        let headers: [String: String]
        if url.path == "/mo/q/hotMessage/thread" {
            body = Data("""
            {"error":"","data":{"thread_list":[
              {"thread_id":701,"title":"首条合成热帖","forum_name":"合成吧","media":[
                {"type":"pic","small_pic":"https://tiebapic.baidu.com/small1.jpg","big_pic":"https://tiebapic.baidu.com/big1.jpg","water_pic":"https://tiebapic.baidu.com/water.jpg","origin_pic":"https://tiebapic.baidu.com/unverified.jpg"},
                {"type":"flash","small_pic":"https://tiebapic.baidu.com/flash-cover.jpg","src":"https://tb1.bdstatic.com/webplayer"},
                {},
                42,
                {"type":"pic","small_pic":"https://tiebapic.baidu.com/small2.jpg","big_pic":"https://evil.invalid/large.jpg"},
                {"type":"pic","small_pic":"https://other.invalid/bad.jpg","big_pic":"https://user@tiebapic.baidu.com/bad.jpg"}
              ],"video_info":{"video_url":"https://tb-video.bdstatic.com/test.mp4","thumbnail_url":"https://tiebapic.baidu.com/poster.jpg"}},
              {"thread_id":702,"title":"仍然可读","media":{"invalid":true},"video_info":{"video_url":"https://evil.invalid/test.mp4","thumbnail_url":"https://tiebapic.baidu.com/poster2.jpg"}},
              {"thread_id":703,"title":"正常文本","media":[{"type":"other","small_pic":"https://tiebapic.baidu.com/notimage.jpg"}],"video_info":false}
            ]}}
            """.utf8)
            headers = ["Content-Type": "application/json"]
        } else if url.lastPathComponent == "stream-oversize.png" {
            // An anonymous image response with no declared length: real
            // byte collection must stop instead of waiting to decode.
            body = Data(repeating: 0x45, count: 33)
            headers = ["Content-Type": "image/png"]
        } else if url.lastPathComponent == "header-oversize.png" {
            body = Data([0])
            headers = ["Content-Type": "image/png", "Content-Length": "100"]
        } else {
            client.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: body)
        client.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
