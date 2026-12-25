import SwiftUI
import Observation
import UIKit

struct GalleryOriginalShare: Identifiable {
    let id = UUID()
    let file: ThreadOriginalFile
}

@MainActor
@Observable
final class GalleryOriginalActionsModel {
    private(set) var isBusy = false
    private(set) var progress = ""
    private(set) var share: GalleryOriginalShare?
    var message: String?
    private let service: any ThreadOriginalImageServing

    init(service: (any ThreadOriginalImageServing)? = nil) {
        if let service { self.service = service }
        else {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") &&
                ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-originals") {
                self.service = GalleryOriginalFixture()
            } else { self.service = ThreadOriginalImageStore() }
            #else
            self.service = ThreadOriginalImageStore()
            #endif
        }
    }

    func prepareShare(_ url: URL) async {
        guard !isBusy, share == nil else { return }
        isBusy = true
        progress = "正在获取原图"
        defer { isBusy = false }
        do {
            let file = try await service.download(url)
            if Task.isCancelled { file.remove(); return }
            share = .init(file: file)
        } catch {
            guard !Task.isCancelled else { return }
            message = (error as? ThreadOriginalImageError)?.errorDescription ?? "原图获取失败，请重试。"
        }
    }

    func clearShare() {
        share?.file.remove()
        share = nil
    }

    func save(_ originals: [URL?]) async {
        guard !isBusy, !originals.isEmpty else { return }
        let unavailable = originals.filter { $0 == nil }.count
        let urls = originals.compactMap { $0 }
        guard !urls.isEmpty else { message = "没有可确认的原图。"; return }
        isBusy = true
        progress = "正在准备保存"
        defer { isBusy = false }

        do { try await service.authorizeSaving() }
        catch {
            guard !Task.isCancelled else { return }
            message = (error as? ThreadOriginalImageError)?.errorDescription ?? "相册权限不可用。"
            return
        }
        var successes = 0
        var failures = 0
        for (index, url) in urls.enumerated() {
            guard !Task.isCancelled else { break }
            progress = "正在保存 \(index + 1)/\(urls.count)"
            do {
                let file = try await service.download(url)
                defer { file.remove() }
                try Task.checkCancellation()
                // Once committed PhotoKit may finish even if the user cancels;
                // count only operations whose completion was confirmed.
                try await service.save(file)
                successes += 1
            } catch {
                if Task.isCancelled { break }
                failures += 1
            }
        }
        let remaining = urls.count - successes - failures
        var receipt = "已保存 \(successes) 张"
        if failures > 0 { receipt += "，\(failures) 张失败" }
        if unavailable > 0 { receipt += "，\(unavailable) 张无可确认原图" }
        if remaining > 0 { receipt += "，\(remaining) 张未完成" }
        message = receipt + "。"
    }
}

struct GalleryOriginalShareView: View {
    let item: GalleryOriginalShare
    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") &&
            ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-originals") {
            GalleryMockShareContent()
        } else { GalleryActivitySheet(url: item.file.url) }
        #else
        GalleryActivitySheet(url: item.file.url)
        #endif
    }
}

#if DEBUG
private struct GalleryMockShareContent: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack {
            Text("测试原图已准备")
            Button("关闭测试分享") { dismiss() }
        }
    }
}
private struct GalleryOriginalFixture: ThreadOriginalImageServing {
    func download(_ url: URL) async throws -> ThreadOriginalFile {
        guard url.path.contains("fixture-original-1") else { throw ThreadOriginalImageError.invalidImage }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let file = directory.appendingPathComponent("fixture.png")
        // Local synthetic PNG, never an HTTP request.
        let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")!
        try bytes.write(to: file)
        return .init(url: file, directory: directory)
    }
    func authorizeSaving() async throws {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-gallery-denied") {
            throw ThreadOriginalImageError.permissionDenied
        }
    }
    func save(_ file: ThreadOriginalFile) async throws { }
}
#endif

private struct GalleryActivitySheet: UIViewControllerRepresentable {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            Task { @MainActor in dismiss() }
        }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
