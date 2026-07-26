import SwiftUI
import WebKit

struct ThreadWebView: View {
    let thread: ThreadSummary
    @Environment(\.openURL) private var openURL
    @State private var loadState = WebLoadState.loading
    @State private var reloadToken = UUID()

    var body: some View {
        ZStack {
            EmbeddedWebView(
                url: thread.webURL,
                reloadToken: reloadToken,
                loadState: $loadState
            )
            .ignoresSafeArea(edges: .bottom)

            if loadState == .loading {
                ProgressView("正在打开帖子…")
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 16))
            } else if loadState == .failed {
                ContentUnavailableView {
                    Label("帖子网页加载失败", systemImage: "exclamationmark.icloud")
                } description: {
                    Text("贴吧可能暂时不可用，或要求在浏览器中继续访问。")
                } actions: {
                    Button("重试") {
                        loadState = .loading
                        reloadToken = UUID()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("在 Safari 中打开") {
                        openURL(thread.webURL)
                    }
                }
                .background(.background)
            } else if loadState == .restricted {
                ContentUnavailableView {
                    Label("此帖子需要在其他环境中打开", systemImage: "hand.raised")
                } description: {
                    Text("网页没有提供可阅读的帖子内容。为保护你的选择，应用没有自动打开贴吧 App 或下载页面。")
                } actions: {
                    Button("重试") {
                        loadState = .loading
                        reloadToken = UUID()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("在 Safari 中打开") {
                        openURL(thread.webURL)
                    }
                }
                .background(.background)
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
}

private enum WebLoadState: Equatable {
    case loading
    case loaded
    case failed
    case restricted
}

private struct EmbeddedWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: UUID
    @Binding var loadState: WebLoadState

    func makeCoordinator() -> Coordinator {
        Coordinator(loadState: $loadState)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        load(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.reloadToken != reloadToken else { return }
        context.coordinator.reloadToken = reloadToken
        load(webView)
    }

    private func load(_ webView: WKWebView) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        webView.load(request)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        @Binding private var loadState: WebLoadState
        var reloadToken: UUID?
        private var navigationGeneration = 0

        init(loadState: Binding<WebLoadState>) {
            _loadState = loadState
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
            navigationGeneration += 1
            loadState = .loading
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            loadState = .loaded
            let finishedGeneration = navigationGeneration
            webView.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 4096) : ''") { [weak self] result, error in
                guard
                    let self,
                    error == nil,
                    finishedGeneration == self.navigationGeneration,
                    let visibleText = result as? String
                else {
                    return
                }

                if ThreadPageContentPolicy.decision(for: visibleText) == .restricted {
                    self.loadState = .restricted
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation?,
            withError error: Error
        ) {
            loadState = .failed
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation?,
            withError error: Error
        ) {
            loadState = .failed
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            let decision = ThreadNavigationPolicy.decision(
                for: navigationAction.request.url,
                opensNewWindow: navigationAction.targetFrame == nil,
                isDownload: navigationAction.shouldPerformDownload
            )

            switch decision {
            case .allowInCurrentWindow:
                decisionHandler(.allow)
            case .loadInCurrentWindow:
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
            case .block:
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
