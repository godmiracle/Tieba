import Foundation

enum ThreadNavigationDecision: Equatable {
    case allowInCurrentWindow
    case loadInCurrentWindow
    case block
}

enum ThreadNavigationPolicy {
    static func decision(
        for url: URL?,
        opensNewWindow: Bool,
        isDownload: Bool = false
    ) -> ThreadNavigationDecision {
        guard !isDownload, isAllowedTiebaPage(url) else {
            return .block
        }

        return opensNewWindow ? .loadInCurrentWindow : .allowInCurrentWindow
    }

    private static func isAllowedTiebaPage(_ url: URL?) -> Bool {
        guard
            let url,
            url.scheme?.lowercased() == "https",
            let host = url.host?.lowercased()
        else {
            return false
        }

        return host == "tieba.baidu.com" || host.hasSuffix(".tieba.baidu.com")
    }
}
