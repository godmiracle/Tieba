import Foundation
import Testing
import SwiftProtobuf
@testable import Tieba

@MainActor
@Suite
struct GalleryOriginalActionsTests {
    private let original = URL(string: "https://tiebapic.baidu.com/original.png")!
    private let other = URL(string: "https://tiebapic.baidu.com/fails.png")!

    @Test func explicitOriginalFieldOnly() throws {
        var image = TBProtoPbContent()
        image.type = 3
        image.cdnSrc = "https://tiebapic.baidu.com/preview.png"
        image.originSrc = original.absoluteString
        var unknown = image
        unknown.originSrc = ""
        unknown.bigCdnSrc = original.absoluteString
        var invalid = image
        invalid.originSrc = "https://tiebapic.baidu.com.evil.invalid/fake.png"
        var post = TBProtoPost()
        post.id = 200
        post.content = [image, unknown, invalid]
        var proto = TBProtoPbPageResIdl()
        proto.data.postList = [post]
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: proto.serializedData())
        let decodedPost = try #require(decoded.posts.first)
        let items = decodedPost.fragments.compactMap(ThreadGalleryImage.from)
        try #require(items.count == 3)
        #expect(items.map(\.original) == [original, nil, nil])
        let first = try #require(items.first)
        #expect(first.preview.absoluteString.hasSuffix("preview.png"))
        #expect(!ThreadGalleryImage.isTrustedOriginal(URL(string: "https://user@tiebapic.baidu.com/a")!))
        #expect(!ThreadGalleryImage.isTrustedOriginal(URL(string: "https://tiebapic.baidu.com:444/a")!))
    }

    @Test func serialSaveReportsPartialFailureAndUnavailable() async {
        let fake = OriginalActionFake(failingURL: other)
        let model = GalleryOriginalActionsModel(service: fake)
        await model.save([original, nil, other])
        #expect(model.message == "已保存 1 张，1 张失败，1 张无可确认原图。")
        #expect(await fake.savedCount == 1)
        #expect(await fake.downloads == [original, other])
        let files = await fake.files
        #expect(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(!model.isBusy)
    }

    @Test func permissionDeniedNeverDownloads() async {
        let fake = OriginalActionFake(denied: true)
        let model = GalleryOriginalActionsModel(service: fake)
        await model.save([original])
        #expect(model.message?.contains("授权") == true)
        #expect(await fake.downloads.isEmpty)
        #expect(await fake.savedCount == 0)
    }

    @Test func sharePreparesFileAndCleanupWithoutPhotoPermission() async {
        let fake = OriginalActionFake(denied: true)
        let model = GalleryOriginalActionsModel(service: fake)
        await model.prepareShare(original)
        let item = model.share
        #expect(item != nil)
        #expect(await fake.savedCount == 0)
        if let item {
            #expect(FileManager.default.fileExists(atPath: item.file.url.path))
            model.clearShare()
            #expect(!FileManager.default.fileExists(atPath: item.file.directory.path))
        }
        #expect(model.share == nil)
    }
}

private actor OriginalActionFake: ThreadOriginalImageServing {
    let failingURL: URL?
    let denied: Bool
    private(set) var downloads: [URL] = []
    private(set) var files: [URL] = []
    private(set) var savedCount = 0
    init(failingURL: URL? = nil, denied: Bool = false) {
        self.failingURL = failingURL
        self.denied = denied
    }
    func download(_ url: URL) async throws -> ThreadOriginalFile {
        downloads.append(url)
        if url == failingURL { throw ThreadOriginalImageError.invalidImage }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let file = dir.appendingPathComponent("synthetic.png")
        try Data([1, 2, 3]).write(to: file)
        files.append(dir)
        return .init(url: file, directory: dir)
    }
    func authorizeSaving() async throws {
        if denied { throw ThreadOriginalImageError.permissionDenied }
    }
    func save(_ file: ThreadOriginalFile) async throws { savedCount += 1 }
}
