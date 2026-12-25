import Foundation
import ImageIO
import UniformTypeIdentifiers
import Photos

nonisolated enum ThreadOriginalImageError: LocalizedError {
    case unavailable, tooLarge, invalidImage, permissionDenied
    var errorDescription: String? {
        switch self {
        case .unavailable: "原图链接不可用。"
        case .tooLarge: "原图超过单张 32 MB 的安全限制。"
        case .invalidImage: "服务端没有返回有效图片。"
        case .permissionDenied: "无法添加至相册，请在系统设置中授权后重试。"
        }
    }
}

/// Each call owns one temporary directory; callers remove it after save/share.
nonisolated struct ThreadOriginalFile: Sendable {
    let url: URL
    let directory: URL
    func remove() { try? FileManager.default.removeItem(at: directory) }
}

nonisolated protocol ThreadOriginalImageServing: Sendable {
    func download(_ url: URL) async throws -> ThreadOriginalFile
    func authorizeSaving() async throws
    func save(_ file: ThreadOriginalFile) async throws
}

nonisolated private final class NoImageRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// No credentials/cookies, no redirect, no decoding full-size pixels.
actor ThreadOriginalImageStore: ThreadOriginalImageServing {
    nonisolated static let maximumBytes = 32 * 1024 * 1024

    func download(_ url: URL) async throws -> ThreadOriginalFile {
        guard ThreadGalleryImage.isTrustedOriginal(url) else { throw ThreadOriginalImageError.unavailable }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 90
        let session = URLSession(configuration: configuration, delegate: NoImageRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.mimeType?.lowercased().hasPrefix("image/") == true else {
            throw ThreadOriginalImageError.invalidImage
        }
        guard http.expectedContentLength <= Int64(Self.maximumBytes) else { throw ThreadOriginalImageError.tooLarge }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            let partial = directory.appendingPathComponent("download")
            guard FileManager.default.createFile(atPath: partial.path, contents: nil) else { throw ThreadOriginalImageError.unavailable }
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            var buffer = Data()
            buffer.reserveCapacity(64 * 1024)
            var count = 0
            for try await byte in bytes {
                count += 1
                guard count <= Self.maximumBytes else { throw ThreadOriginalImageError.tooLarge }
                buffer.append(byte)
                if buffer.count == 64 * 1024 {
                    try Task.checkCancellation()
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            try Task.checkCancellation()
            if !buffer.isEmpty { try handle.write(contentsOf: buffer) }
            try handle.synchronize()
            guard http.expectedContentLength < 0 || http.expectedContentLength == Int64(count),
                  let source = CGImageSourceCreateWithURL(partial as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetStatus(source) == .statusComplete,
                  CGImageSourceGetCount(source) > 0,
                  let kind = CGImageSourceGetType(source),
                  let type = UTType(kind as String), type.conforms(to: .image),
                  let ext = type.preferredFilenameExtension else { throw ThreadOriginalImageError.invalidImage }
            let original = directory.appendingPathComponent("原图").appendingPathExtension(ext)
            try FileManager.default.moveItem(at: partial, to: original)
            return .init(url: original, directory: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func authorizeSaving() async throws {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else { throw ThreadOriginalImageError.permissionDenied }
    }

    func save(_ file: ThreadOriginalFile) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file.url, options: nil)
        }
    }
}
