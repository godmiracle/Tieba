import SwiftUI
import WebKit

struct ThreadWebView: View {
    let thread: ThreadSummary
    @Environment(\.openURL) private var openURL
    @State private var state = ThreadReaderState.loading
    @State private var reloadToken = UUID()

    var body: some View {
        Group {
            switch state {
            case .loading:
                ThreadReaderLoadingView()
                    .accessibilityIdentifier("native-thread-loading")
                    .overlay {
                        ThreadContentLoader(
                            url: thread.webURL,
                            fallbackTitle: thread.title,
                            reloadToken: reloadToken,
                            state: $state
                        )
                        .frame(width: 1, height: 1)
                        .opacity(0.01)
                        .accessibilityHidden(true)
                    }
            case .loaded(let detail):
                NativeThreadDetailView(detail: detail)
                    .accessibilityIdentifier("native-thread-detail")
            case .empty, .failed:
                unavailableView
                    .accessibilityIdentifier("native-thread-unavailable")
            }
        }
        .navigationTitle(thread.forumName + "吧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("在 Safari 中打开", systemImage: "safari") {
                    openURL(thread.webURL)
                }
            }
        }
    }

    private var unavailableView: some View {
        ContentUnavailableView {
            Label(
                state == .empty ? "暂时无法提取公开内容" : "帖子内容加载失败",
                systemImage: state == .empty ? "doc.text.magnifyingglass" : "exclamationmark.icloud"
            )
        } description: {
            Text("应用不会展示完整网页，也不会自动打开贴吧 App 或下载页面。")
        } actions: {
            Button("重试") {
                state = .loading
                reloadToken = UUID()
            }
            .buttonStyle(.borderedProminent)

            Button("在 Safari 中打开") {
                openURL(thread.webURL)
            }
        }
    }
}

private enum ThreadReaderState: Equatable {
    case loading
    case loaded(ThreadDetail)
    case empty
    case failed
}

private struct ThreadReaderLoadingView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.tertiary)
                    .frame(height: 30)
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 6).fill(.tertiary).frame(width: 140, height: 14)
                        RoundedRectangle(cornerRadius: 6).fill(.tertiary).frame(height: 18)
                        RoundedRectangle(cornerRadius: 6).fill(.tertiary).frame(height: 18)
                    }
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 20))
                }
            }
            .padding()
        }
        .redacted(reason: .placeholder)
        .overlay { ProgressView("正在提取帖子内容…") }
        .accessibilityLabel("正在提取帖子内容")
    }
}

private struct NativeThreadDetailView: View {
    let detail: ThreadDetail

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text(detail.title)
                    .font(.title2.weight(.bold))
                    .textSelection(.enabled)

                ForEach(detail.floors) { floor in
                    ThreadFloorView(floor: floor)
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .accessibilityIdentifier("native-thread-content")
    }
}

private struct ThreadFloorView: View {
    let floor: ThreadFloor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(floor.authorName ?? "匿名用户")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let floorLabel = floor.floorLabel {
                    Text(floorLabel)
                }
                if let timestamp = floor.timestamp {
                    Text(timestamp)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(floor.body)
                .font(.body)
                .textSelection(.enabled)

            ForEach(floor.imageURLs, id: \.self) { url in
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                .clipShape(.rect(cornerRadius: 14))
                .accessibilityLabel("帖子图片")
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }
}

private struct ThreadContentLoader: UIViewRepresentable {
    let url: URL
    let fallbackTitle: String
    let reloadToken: UUID
    @Binding var state: ThreadReaderState

    func makeCoordinator() -> Coordinator {
        Coordinator(fallbackTitle: fallbackTitle, state: $state)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        DispatchQueue.main.async {
            context.coordinator.load(url, in: webView)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.reloadToken != reloadToken else { return }
        context.coordinator.reloadToken = reloadToken
        DispatchQueue.main.async {
            context.coordinator.load(url, in: webView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let fallbackTitle: String
        @Binding private var state: ThreadReaderState
        var reloadToken: UUID?
        private var navigationGeneration = 0
        private var timeoutWorkItem: DispatchWorkItem?

        init(fallbackTitle: String, state: Binding<ThreadReaderState>) {
            self.fallbackTitle = fallbackTitle
            _state = state
        }

        func load(_ url: URL, in webView: WKWebView) {
            navigationGeneration += 1
            let generation = navigationGeneration
            state = .loading
            timeoutWorkItem?.cancel()

            let timeout = DispatchWorkItem { [weak self, weak webView] in
                guard let self, self.navigationGeneration == generation else { return }
                webView?.stopLoading()
                self.state = .failed
            }
            timeoutWorkItem = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 35, execute: timeout)

            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
            webView.load(request)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
            state = .loading
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            let finishedGeneration = navigationGeneration
            webView.evaluateJavaScript(ThreadContentExtractor.script) { [weak self] result, error in
                guard let self, finishedGeneration == self.navigationGeneration else { return }
                self.timeoutWorkItem?.cancel()
                guard error == nil, let rawJSON = result as? String else {
                    self.state = .failed
                    return
                }

                do {
                    self.state = .loaded(try ThreadContentExtractor.detail(from: rawJSON, fallbackTitle: self.fallbackTitle))
                } catch ThreadContentExtractionError.noReadableFloors {
                    self.state = .empty
                } catch {
                    self.state = .failed
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
            timeoutWorkItem?.cancel()
            state = .failed
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
            timeoutWorkItem?.cancel()
            state = .failed
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            switch ThreadNavigationPolicy.decision(for: navigationAction.request.url, opensNewWindow: navigationAction.targetFrame == nil, isDownload: navigationAction.shouldPerformDownload) {
            case .allowInCurrentWindow:
                decisionHandler(.allow)
            case .loadInCurrentWindow:
                if let url = navigationAction.request.url {
                    load(url, in: webView)
                }
                decisionHandler(.cancel)
            case .block:
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            nil
        }
    }
}
