import SwiftUI
import AVKit
import Combine

private enum ThreadVideoError: Error { case unavailable }

nonisolated private final class ThreadVideoNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private actor ThreadVideoPreflight {
    func validate(_ url: URL) async throws {
        guard ThreadVideoSource.directURL(url.absoluteString) == url else { throw ThreadVideoError.unavailable }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: ThreadVideoNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.mimeType?.lowercased() == "video/mp4" else { throw ThreadVideoError.unavailable }
    }
}

/// Player resources exist only while the explicitly opened full-screen view is
/// alive. AVKit controls start playback; no play() on prepare or resume.
@MainActor
struct ThreadVideoPlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var loadingAsset: AVURLAsset?
    @State private var failed = false
    @State private var revision = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Group {
                if failed {
                    VStack(spacing: 12) {
                        Text("视频加载失败").foregroundStyle(.white)
                        Button("重试") { failed = false; revision += 1 }
                            .accessibilityIdentifier("thread-video-retry")
                            .frame(minHeight: 44)
                    }
                } else if let player, let item = player.currentItem {
                    VideoPlayer(player: player)
                        .onReceive(item.publisher(for: \.status).receive(on: RunLoop.main)) { status in
                            if status == .failed { releasePlayer(); failed = true }
                        }
                        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime, object: item).receive(on: RunLoop.main)) { _ in
                            releasePlayer(); failed = true
                        }
                } else {
                    ProgressView().tint(.white)
                        .accessibilityLabel("正在加载视频")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button("关闭", systemImage: "xmark") {
                releasePlayer()
                dismiss()
            }
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(.white)
            .padding()
            .accessibilityIdentifier("thread-video-close")
        }
        .task(id: revision) { await prepare() }
        .task(id: revision) {
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard !Task.isCancelled, !failed, player?.currentItem?.status != .readyToPlay else { return }
            releasePlayer()
            failed = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { player?.pause() }
        }
        .onDisappear { releasePlayer() }
    }

    private func prepare() async {
        releasePlayer()
        let targetRevision = revision
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") &&
                (ProcessInfo.processInfo.arguments.contains("-ui-testing-ordered-media") ||
                 ProcessInfo.processInfo.arguments.contains("-ui-testing-list-media")) {
                throw ThreadVideoError.unavailable
            }
            #endif
            try await ThreadVideoPreflight().validate(url)
            try Task.checkCancellation()
            guard revision == targetRevision, !failed,
                  HTTPCookieStorage.shared.cookies(for: url)?.isEmpty != false else {
                throw ThreadVideoError.unavailable
            }
            // Empty additional cookies do not disable AVFoundation's default
            // storage, so fail closed if the direct CDN has applicable cookies.
            // Account-session credentials live in the independent account client.
            let asset = AVURLAsset(url: url, options: [
                AVURLAssetHTTPCookiesKey: [HTTPCookie](),
                AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)
            ])
            loadingAsset = asset
            guard try await asset.load(.isPlayable) else { throw ThreadVideoError.unavailable }
            try Task.checkCancellation()
            guard revision == targetRevision, !failed else { return }
            loadingAsset = nil
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        } catch {
            guard !Task.isCancelled, revision == targetRevision else { return }
            releasePlayer()
            failed = true
        }
    }

    private func releasePlayer() {
        loadingAsset?.cancelLoading()
        loadingAsset = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}
