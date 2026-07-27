import Foundation

enum ThreadNavigationDecision: Equatable {
    case allowInCurrentWindow
    case loadInCurrentWindow
    case block
}

enum ThreadNavigationPolicy {
    /// Safari 阅读器的入口比页面内导航更严格：只接受由 `ThreadSummary` 生成的
    /// 公开帖子地址，避免把 App Store、下载或任意贴吧页面作为读帖目标。
    static func isAllowedThreadURL(_ url: URL) -> Bool {
        guard
            url.scheme?.lowercased() == "https",
            url.host?.lowercased() == "tieba.baidu.com"
        else {
            return false
        }

        let components = url.pathComponents
        guard components.count == 3, components[1] == "p" else {
            return false
        }
        return !components[2].isEmpty && components[2].allSatisfy(\.isNumber)
    }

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

enum ThreadPageContentDecision: Equatable {
    case readable
    case restricted
    case unknown
}

enum ThreadPageContentPolicy {
    private static let guidancePhrases = [
        "打开百度贴吧",
        "打开贴吧app",
        "打开 app",
        "打开app",
        "下载百度贴吧",
        "下载贴吧app",
        "下载 app",
        "下载app",
        "立即下载",
        "前往 app",
        "去 app 查看",
        "请在 app 内打开",
        "open baidu tieba",
        "open the app",
        "open in app",
        "download the app",
        "download app",
        "get the app",
        "continue in app"
    ]

    /// 只用于识别“纯引导页”的页面骨架词。只要移除引导语后仍有正文语义字符，
    /// 就保持当前页面，避免将讨论 App 的短帖子误判为受限。
    private static let guidanceScaffoldingPhrases = [
        "百度贴吧",
        "贴吧",
        "app",
        "查看完整内容",
        "完整内容",
        "完整",
        "内容",
        "立即",
        "请",
        "在",
        "内",
        "打开",
        "下载",
        "前往",
        "去",
        "查看",
        "open",
        "baidu",
        "tieba",
        "the",
        "to",
        "continue",
        "in",
        "download",
        "get",
        "view",
        "this",
        "thread",
        "please",
        "now"
    ]

    static func decision(for visibleText: String?) -> ThreadPageContentDecision {
        guard let visibleText else {
            return .unknown
        }

        let normalizedText = normalized(visibleText)
        guard !normalizedText.isEmpty else {
            return .restricted
        }

        let lowercasedText = normalizedText.lowercased()
        guard guidancePhrases.contains(where: lowercasedText.contains) else {
            return .readable
        }

        var remainingText = lowercasedText
        for phrase in guidancePhrases + guidanceScaffoldingPhrases {
            remainingText = remainingText.replacingOccurrences(of: phrase, with: " ")
        }

        let contentCharacters = remainingText.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0.properties.isIdeographic
        }.count

        return contentCharacters == 0 ? .restricted : .readable
    }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
