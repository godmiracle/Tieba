import Foundation

/// 账户网页登录仅用于将来经过真机确认的官方配置；禁止应用 Scheme、下载和非白名单跳转。
enum AccountWebNavigationDecision: Equatable {
    case allowInCurrentWindow
    case block
}

enum AccountWebNavigationPolicy {
    static func decision(
        for url: URL,
        configuration: VerifiedAccountLoginConfiguration,
        opensNewWindow: Bool = false,
        isDownload: Bool = false
    ) -> AccountWebNavigationDecision {
        guard !isDownload,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              configuration.allowedHTTPSHosts.contains(host) else {
            return .block
        }
        // 新窗口也只能留在当前受限容器，不允许系统或外部应用接管。
        _ = opensNewWindow
        return .allowInCurrentWindow
    }
}
