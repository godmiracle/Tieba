import Foundation

enum AccountWebNavigationDecision: Equatable { case allowInCurrentWindow, block }
enum AccountWebNavigationPolicy {
    static func decision(for url: URL, configuration: VerifiedAccountLoginConfiguration, opensNewWindow: Bool = false, isDownload: Bool = false) -> AccountWebNavigationDecision {
        guard !opensNewWindow, !isDownload, url.scheme?.lowercased() == "https", url.port == nil || url.port == 443, let host = url.host?.lowercased(), configuration.allowedHTTPSHosts.contains(host) else { return .block }
        return .allowInCurrentWindow
    }
}
