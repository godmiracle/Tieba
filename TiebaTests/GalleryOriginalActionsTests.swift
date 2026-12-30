import Foundation
import Testing
import SwiftProtobuf
import UIKit
@testable import Tieba

@MainActor
@Suite
struct GalleryOriginalActionsTests {
    private let original = URL(string: "https://tiebapic.baidu.com/original.png")!
    private let other = URL(string: "https://tiebapic.baidu.com/fails.png")!

    @Test func explicitOriginalFieldOnly() throws {
        func image(origin: String, bigCDN: String = "") -> Data {
            ProtoWire.message(5, ProtoWire.concat(
                ProtoWire.varint(1, 3),
                ProtoWire.string(8, "https://tiebapic.baidu.com/preview.png"),
                ProtoWire.string(9, bigCDN),
                ProtoWire.string(25, origin)
            ))
        }
        // Independent wire fixture avoids recursive default equality in the
        // existing hand-written SwiftProtobuf Message serialization path.
        let wire = ProtoWire.message(2, ProtoWire.message(6, ProtoWire.concat(
            ProtoWire.varint(1, 200),
            image(origin: original.absoluteString),
            image(origin: "", bigCDN: original.absoluteString),
            image(origin: "https://tiebapic.baidu.com.evil.invalid/fake.png")
        )))
        let decoded = try TiebaReadOnlyResponseDecoder().decodePostPage(from: wire)
        let decodedPost = try #require(decoded.posts.first)
        let items = decodedPost.fragments.compactMap(ThreadGalleryImage.from)
        try #require(items.count == 3)
        #expect(items.map(\.original) == [original, nil, nil])
        let first = try #require(items.first)
        #expect(first.preview.absoluteString.hasSuffix("preview.png"))
        #expect(!ThreadGalleryImage.isTrustedOriginal(URL(string: "https://user@tiebapic.baidu.com/a")!))
        #expect(!ThreadGalleryImage.isTrustedOriginal(URL(string: "https://tiebapic.baidu.com:444/a")!))
    }

    @Test func galleryDecodeWindowAndOriginalPolicy() {
        let preview = URL(string: "https://tiebapic.baidu.com/preview.png")!
        let item = ThreadGalleryImage(preview: preview, original: original)
        #expect((0..<10).filter { ThreadGalleryDisplayPolicy.isNear($0, current: 5) } == [4, 5, 6])
        #expect((0..<10).filter { ThreadGalleryDisplayPolicy.isNear($0, current: 0) } == [0, 1])
        #expect(ThreadGalleryDisplayPolicy.original(for: item, enabled: true, isCurrent: true) == original)
        #expect(ThreadGalleryDisplayPolicy.original(for: item, enabled: false, isCurrent: true) == nil)
        #expect(ThreadGalleryDisplayPolicy.original(for: item, enabled: true, isCurrent: false) == nil)
        #expect(ThreadGalleryDisplayPolicy.original(for: .init(preview: preview, original: nil), enabled: true, isCurrent: true) == nil)
        #expect(ThreadGalleryDisplayPolicy.original(for: .init(preview: original, original: original), enabled: true, isCurrent: true) == nil)
        #expect(ThreadGalleryDisplayPolicy.original(for: .init(preview: preview, original: URL(string: "https://evil.invalid/image.png")), enabled: true, isCurrent: true) == nil)
    }

    @Test func originalDecoderBoundsRasterAndRemovesTemporaryFile() async throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 5000, height: 8), format: format).image { ctx in
            UIColor.black.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 5000, height: 8))
        }
        let png = try #require(image.pngData())
        let service = GalleryDecoderFixture(data: png)
        let raster = try await ThreadGalleryOriginalDecoder(service: service).image(for: original)
        #expect(raster.width == 4096)
        let file = try #require(await service.downloaded)
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
    }

    @Test func originalDecoderInvalidDataCleansTemporaryFile() async throws {
        let service = GalleryDecoderFixture(data: Data([1,2,3]))
        await #expect(throws: ThreadOriginalImageError.invalidImage) {
            try await ThreadGalleryOriginalDecoder(service: service).image(for: original)
        }
        let file = try #require(await service.downloaded)
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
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

/// 只提供合成文件，不进行真实下载或访问相册。
private actor GalleryDecoderFixture: ThreadOriginalImageServing {
    let data: Data
    private(set) var downloaded: ThreadOriginalFile?
    init(data: Data) { self.data = data }
    func download(_ url: URL) async throws -> ThreadOriginalFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let file = dir.appendingPathComponent("synthetic.png")
        try data.write(to: file)
        let result = ThreadOriginalFile(url: file, directory: dir)
        downloaded = result
        return result
    }
    func authorizeSaving() async throws { throw ThreadOriginalImageError.permissionDenied }
    func save(_ file: ThreadOriginalFile) async throws { throw ThreadOriginalImageError.permissionDenied }
}
