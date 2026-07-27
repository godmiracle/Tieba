import SwiftUI
import WebKit

/// 原生导航与状态外壳中的公开网页阅读器。
///
/// 内容规则和用户脚本只优化服务端已经返回的页面；它们不模拟贴吧客户端，也不会
/// 对受限页面发起额外请求或尝试绕过验证。
struct ThreadWebView: View {
    let thread: ThreadSummary

    @Environment(\.dismiss) private var dismiss
    @State private var state: ThreadReaderState = .loading
    @State private var reloadToken = UUID()

    var body: some View {
        Group {
            switch state {
            case .loading, .reader, .restricted:
                ZStack {
                    ThreadWebReadingSurface(
                        url: thread.webURL,
                        reloadToken: reloadToken,
                        state: $state
                    )

                    if state == .loading {
                        ProgressView("正在优化帖子阅读体验…")
                            .padding()
                            .background(.regularMaterial, in: .rect(cornerRadius: 14))
                            .accessibilityIdentifier("web-reading-loading")
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if state == .restricted {
                        restrictedOverlay
                            .accessibilityIdentifier("thread-reading-restricted")
                    } else {
                        Text("网页阅读模式")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.thinMaterial, in: .capsule)
                            .padding(.bottom, 6)
                            .accessibilityIdentifier("web-reading-surface")
                    }
                }
            case .failed:
                failedView
                    .accessibilityIdentifier("thread-reading-failed")
            }
        }
        .navigationTitle(thread.forumName + "吧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新", systemImage: "arrow.clockwise") {
                    state = .loading
                    reloadToken = UUID()
                }
                .accessibilityIdentifier("reload-thread-reader")
            }
        }
    }

    private var restrictedOverlay: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("当前帖子内容受限", systemImage: "lock.doc")
                .font(.subheadline.weight(.semibold))
            Text("贴吧没有返回可读正文。应用不会自动打开贴吧 App、下载页或外部浏览器。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("重试") {
                    state = .loading
                    reloadToken = UUID()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.bottom, 6)
    }

    private var failedView: some View {
        ContentUnavailableView {
            Label("帖子加载失败", systemImage: "exclamationmark.icloud")
        } description: {
            Text("请检查网络后重试。阅读器不会离开当前应用。")
        } actions: {
            Button("重试") {
                state = .loading
                reloadToken = UUID()
            }
            .buttonStyle(.borderedProminent)
            Button("返回发现") { dismiss() }
        }
    }
}

private enum ThreadReaderState: Equatable {
    case loading
    case reader
    case restricted
    case failed
}

private struct ThreadWebReadingSurface: UIViewRepresentable {
    let url: URL
    let reloadToken: UUID
    @Binding var state: ThreadReaderState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: $state)
    }

    func makeUIView(context: Context) -> ThreadReaderContainerView {
        let container = ThreadReaderContainerView()
        container.accessibilityIdentifier = "web-reading-surface"
        context.coordinator.configure(container: container, url: url, reloadToken: reloadToken)
        return container
    }

    func updateUIView(_ container: ThreadReaderContainerView, context: Context) {
        guard context.coordinator.reloadToken != reloadToken else { return }
        context.coordinator.load(url, reloadToken: reloadToken)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        @Binding private var state: ThreadReaderState
        private weak var container: ThreadReaderContainerView?
        private weak var webView: WKWebView?
        private var currentURL: URL?
        var reloadToken: UUID?
        private var navigationGeneration = 0
        private var timeoutWorkItem: DispatchWorkItem?

        init(state: Binding<ThreadReaderState>) {
            _state = state
        }

        func configure(container: ThreadReaderContainerView, url: URL, reloadToken: UUID) {
            self.container = container
            self.currentURL = url
            self.reloadToken = reloadToken

            ThreadWebReadingConfiguration.contentRuleList { [weak self, weak container] ruleList, _ in
                guard let self, let container else { return }
                self.installWebView(in: container, contentRuleList: ruleList)
                self.load(url, reloadToken: reloadToken)
            }
        }

        private func installWebView(in container: ThreadReaderContainerView, contentRuleList: WKContentRuleList?) {
            let userContentController = WKUserContentController()
            if let contentRuleList {
                userContentController.add(contentRuleList)
            }
            userContentController.addUserScript(ThreadWebReadingConfiguration.makeReaderScript())

            let configuration = WKWebViewConfiguration()
            configuration.userContentController = userContentController
            configuration.websiteDataStore = .nonPersistent()

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.allowsBackForwardNavigationGestures = true
            webView.accessibilityIdentifier = "web-reading-surface"
            container.install(webView)
            self.webView = webView
        }

        func load(_ url: URL, reloadToken: UUID) {
            guard ThreadNavigationPolicy.isAllowedThreadURL(url), let webView else {
                state = .failed
                return
            }
            self.reloadToken = reloadToken
            currentURL = url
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

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            let generation = navigationGeneration
            webView.evaluateJavaScript("document.documentElement.dataset.tiebaReaderState") { [weak self] result, _ in
                guard let self, self.navigationGeneration == generation else { return }
                self.timeoutWorkItem?.cancel()
                self.state = ThreadWebPageSignal.fromJavaScriptResult(result) == .restricted ? .restricted : .reader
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

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            switch ThreadNavigationPolicy.decision(
                for: navigationAction.request.url,
                opensNewWindow: navigationAction.targetFrame == nil,
                isDownload: navigationAction.shouldPerformDownload
            ) {
            case .allowInCurrentWindow:
                decisionHandler(.allow)
            case .loadInCurrentWindow:
                if let url = navigationAction.request.url {
                    load(url, reloadToken: UUID())
                }
                decisionHandler(.cancel)
            case .block:
                state = .restricted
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

private final class ThreadReaderContainerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityIdentifier = "web-reading-surface"
        accessibilityLabel = "受控网页阅读模式"
    }

    required init?(coder: NSCoder) {
        nil
    }

    func install(_ webView: WKWebView) {
        subviews.forEach { $0.removeFromSuperview() }
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
