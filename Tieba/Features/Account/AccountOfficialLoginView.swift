import SwiftUI
import WebKit
import Observation

/// 提供账户官方登录专用的 WebKit 数据容器。
///
/// 生产实现延迟取得应用自己的 default store；测试可以注入固定的 non-persistent
/// store，而不需要打开真实官方页面或发起网络请求。
@MainActor
protocol AccountWebsiteDataStoreProviding: AnyObject {
    func makeStore() -> WKWebsiteDataStore
}

@MainActor
final class DefaultAccountWebsiteDataStoreProvider: AccountWebsiteDataStoreProviding {
    private lazy var store = WKWebsiteDataStore.default()

    func makeStore() -> WKWebsiteDataStore { store }
}

@MainActor
@Observable
final class AccountOfficialLoginPresenter: NSObject, AccountLoginPresenting {
    private(set) var activeConfiguration: VerifiedAccountLoginConfiguration?
    private var websiteDataStore: WKWebsiteDataStore?
    private var continuation: CheckedContinuation<AccountLoginPresentationResult, Never>?
    private var cookieCollectionTask: Task<Void, Never>?
    private var observedCookieStore: WKHTTPCookieStore?
    private var sessionToken = AccountLoginSessionToken()
    private(set) var needsUserVerification = false
    private(set) var cookieCollectionFailed = false
    /// 官方页可显示已登录，但 WebKit 未必向 app 容器发布可安全使用的字段。
    /// 该状态不包含字段名或值，避免把会话材料暴露给 UI。
    private(set) var sessionMaterialUnavailable = false
    private(set) var blockedNavigationHost: String?
    private(set) var blockedNavigationReason: String?
    private let websiteDataStoreProvider: any AccountWebsiteDataStoreProviding

    init(websiteDataStoreProvider: (any AccountWebsiteDataStoreProviding)? = nil) {
        // 用 nil 作为默认参数，避免在非隔离的默认实参上下文中构造 @MainActor
        // provider；实际默认 provider 在 presenter 的主 actor 初始化体内创建。
        self.websiteDataStoreProvider = websiteDataStoreProvider ?? DefaultAccountWebsiteDataStoreProvider()
    }

    var isPresented: Bool { activeConfiguration != nil }

    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult {
        guard activeConfiguration == nil, continuation == nil else { return .cancelled }
        invalidateCookieCollection()
        sessionToken = AccountLoginSessionToken()
        activeConfiguration = configuration
        needsUserVerification = false
        cookieCollectionFailed = false
        sessionMaterialUnavailable = false
        blockedNavigationHost = nil
        blockedNavigationReason = nil
        // 取消、失败和再次进入登录页都复用同一个 app 内 default store，以保留官方
        // WebKit 登录会话。当前项目唯一使用 default store 的容器就是本 presenter；
        // ThreadWebView 明确使用 nonPersistent，不会被退出清理波及。
        websiteDataStore = websiteDataStore ?? websiteDataStoreProvider.makeStore()
        observeCookieChanges(in: websiteDataStore!.httpCookieStore)
        return await withCheckedContinuation { continuation in self.continuation = continuation }
    }

    /// 不展示 WebView 的冷启动恢复。读取同一个 default data store，且只把严格
    /// collector 认可的候选交给账户模型；这里不更新 UI 诊断状态，也不输出材料。
    func recoverCandidate(configuration: VerifiedAccountLoginConfiguration) async -> AccountSessionCandidate? {
        let store = websiteDataStore ?? websiteDataStoreProvider.makeStore()
        websiteDataStore = store
        for attempt in 0..<AccountCookieCollectionRetryPolicy.maxAttempts {
            guard !Task.isCancelled else { return nil }
            let cookies = await withCheckedContinuation { continuation in
                store.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
            }
            guard !Task.isCancelled else { return nil }
            let observations = cookies.map { AccountCookieObservation(name: $0.name, value: $0.value, domain: $0.domain) }
            switch AccountCandidateCollector.collect(observations, configuration: configuration) {
            case .candidate(let candidate):
                return candidate
            case .ambiguous:
                return nil
            case .needsUserVerification:
                guard let delay = AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: attempt) else { return nil }
                do { try await Task.sleep(nanoseconds: delay) } catch { return nil }
            }
        }
        return nil
    }

    func cancel() { finish(.cancelled) }
    /// 非终端阻断只保留页面与取消按钮，避免把受限跳转误判为登录成功。
    func reportBlockedNavigation(url: URL?, reason: String) {
        blockedNavigationHost = url?.host?.lowercased() ?? "未知主机"
        blockedNavigationReason = reason
    }

    func reportPageFailure(url: URL?) {
        blockedNavigationHost = url?.host?.lowercased() ?? "未知主机"
        blockedNavigationReason = "页面加载失败"
        finish(.navigationFailed)
    }

    private func complete(with materials: [String: String], sourceDomains: [String: String], token: AccountLoginSessionToken) {
        guard isCurrent(token), let configuration = activeConfiguration else { return }
        guard configuration.allowedCookies.allSatisfy({ materials[$0.name]?.isEmpty == false && sourceDomains[$0.name] == $0.domain }) else {
            needsUserVerification = true
            return
        }
        finish(.candidateSession(.init(materials: materials, sourceDomains: sourceDomains)))
    }

    func clearTemporaryData() async {
        invalidateCookieCollection()
        // 过期恢复或显式退出可能发生在本次 app 进程尚未展示登录页时，因此仍需
        // 取得 default store 并清理；清理后保留同一实例，后续登录继续复用它。
        let store = websiteDataStore ?? websiteDataStoreProvider.makeStore()
        websiteDataStore = store
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { continuation.resume() }
        }
    }

    /// Candidate validation completes the same presentation without requiring an extra user cancellation.
    func finish(_ result: AccountLoginPresentationResult) {
        invalidateCookieCollection()
        observedCookieStore?.remove(self)
        observedCookieStore = nil
        activeConfiguration = nil
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(returning: result)
    }

    fileprivate func makeWebView() -> WKWebView? {
        guard let websiteDataStore else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        configuration.preferences.isElementFullscreenEnabled = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = false
        return webView
    }

    fileprivate func beginCandidateCookieCollection() {
        restartCookieCollection(using: sessionToken)
    }

    /// `WKHTTPCookieStore` can publish the final login fields after page completion.
    /// An observation starts a fresh bounded read immediately; it neither reads DOM data
    /// nor exposes cookie values, and it keeps the exact allowlist in the collector.
    private func restartCookieCollection(using token: AccountLoginSessionToken) {
        cookieCollectionTask?.cancel()
        cookieCollectionTask = Task { @MainActor [weak self, token] in
            await self?.collectCandidateCookiesWithRetry(token: token)
        }
    }

    private func observeCookieChanges(in cookieStore: WKHTTPCookieStore) {
        guard observedCookieStore !== cookieStore else { return }
        observedCookieStore?.remove(self)
        cookieStore.add(self)
        observedCookieStore = cookieStore
    }

    private func collectCandidateCookiesWithRetry(token: AccountLoginSessionToken) async {
        guard isCurrent(token), let configuration = activeConfiguration, let store = websiteDataStore else { return }
        for attempt in 0..<AccountCookieCollectionRetryPolicy.maxAttempts {
            guard isCurrent(token) else { return }
            let cookies = await withCheckedContinuation { continuation in
                store.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
            }
            guard isCurrent(token) else { return }
            let observations = cookies.map { AccountCookieObservation(name: $0.name, value: $0.value, domain: $0.domain) }
            switch AccountCandidateCollector.collect(observations, configuration: configuration) {
            case .candidate(let candidate):
                guard isCurrent(token) else { return }
                complete(with: candidate.allMaterials(), sourceDomains: candidate.allSourceDomains(), token: token)
                return
            case .ambiguous:
                guard isCurrent(token) else { return }
                cookieCollectionFailed = true
                return
            case .needsUserVerification:
                guard let delay = AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: attempt) else {
                    guard isCurrent(token) else { return }
                    needsUserVerification = true
                    sessionMaterialUnavailable = true
                    return
                }
                guard isCurrent(token) else { return }
                do {
                    try await Task.sleep(nanoseconds: delay)
                } catch {
                    return
                }
                guard isCurrent(token) else { return }
            }
        }
    }

    private func isCurrent(_ token: AccountLoginSessionToken) -> Bool {
        !Task.isCancelled && token == sessionToken && activeConfiguration != nil
    }

    private func invalidateCookieCollection() {
        cookieCollectionTask?.cancel()
        cookieCollectionTask = nil
        sessionToken = AccountLoginSessionToken()
    }

}

extension AccountOfficialLoginPresenter: WKHTTPCookieStoreObserver {
    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        guard cookieStore === observedCookieStore,
              activeConfiguration != nil else { return }
        restartCookieCollection(using: sessionToken)
    }
}

@MainActor
struct AccountOfficialLoginView: View {
    let presenter: AccountOfficialLoginPresenter

    var body: some View {
        NavigationStack {
            Group {
                if let configuration = presenter.activeConfiguration {
                    VStack(spacing: 8) {
                        AccountOfficialLoginWebView(presenter: presenter, configuration: configuration)
                            .accessibilityIdentifier("account-official-login-webview")
                        if presenter.sessionMaterialUnavailable {
                            Text("官方页面可能已登录，但本应用未取得可安全验证的会话材料；未保存登录状态。可保留此页后重试，或取消后稍后再打开。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("account-login-session-material-unavailable")
                        } else if presenter.needsUserVerification { Text("请继续在官方页面完成验证").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("account-login-needs-verification") }
                        if presenter.cookieCollectionFailed { Text("会话材料不一致，请取消后重新开始").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("account-login-candidate-failed") }
                        if let host = presenter.blockedNavigationHost, let reason = presenter.blockedNavigationReason {
                            VStack(spacing: 2) {
                                Text(reason).font(.footnote).foregroundStyle(.secondary)
                                Text(host).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                            }.accessibilityIdentifier("account-login-blocked-navigation")
                        }
                    }
                } else {
                    ProgressView("正在准备官方登录页")
                }
            }
            .navigationTitle("官方登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presenter.cancel() }
                        .accessibilityIdentifier("account-official-login-cancel")
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

private struct AccountOfficialLoginWebView: UIViewRepresentable {
    let presenter: AccountOfficialLoginPresenter
    let configuration: VerifiedAccountLoginConfiguration

    func makeCoordinator() -> Coordinator { Coordinator(presenter: presenter, configuration: configuration) }
    func makeUIView(context: Context) -> WKWebView {
        guard let webView = presenter.makeWebView() else {
            presenter.finish(.navigationFailed)
            return WKWebView()
        }
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: configuration.officialStartURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        return webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let presenter: AccountOfficialLoginPresenter
        private let configuration: VerifiedAccountLoginConfiguration
        init(presenter: AccountOfficialLoginPresenter, configuration: VerifiedAccountLoginConfiguration) { self.presenter = presenter; self.configuration = configuration }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                presenter.reportBlockedNavigation(url: nil, reason: "已阻止无法识别的跳转")
                decisionHandler(.cancel); return
            }
            guard AccountWebNavigationPolicy.decision(for: url, configuration: configuration, opensNewWindow: navigationAction.targetFrame == nil, isDownload: navigationAction.shouldPerformDownload) == .allowInCurrentWindow else {
                let reason = navigationAction.shouldPerformDownload ? "已阻止下载" : (navigationAction.targetFrame == nil ? "已阻止新窗口跳转" : "已阻止非官方跳转")
                presenter.reportBlockedNavigation(url: url, reason: reason)
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
            guard navigationResponse.canShowMIMEType, let url = navigationResponse.response.url,
                  AccountWebNavigationPolicy.decision(for: url, configuration: configuration) == .allowInCurrentWindow else {
                presenter.reportBlockedNavigation(url: navigationResponse.response.url, reason: navigationResponse.canShowMIMEType ? "已阻止非官方响应" : "已阻止下载响应")
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 登录后的官方落地页并不稳定；在完成主机上的任意 HTTPS 页面开始
            // 有界采集。是否形成会话仍由严格 Cookie collector 和 validator 决定。
            guard let url = webView.url, configuration.isCookieCollectionURL(url) else { return }
            presenter.beginCandidateCookieCollection()
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { presenter.reportPageFailure(url: webView.url) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { presenter.reportPageFailure(url: webView.url) }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}
