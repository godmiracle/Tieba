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
        for phrase in guidancePhrases {
            remainingText = remainingText.replacingOccurrences(of: phrase, with: " ")
        }

        let contentCharacters = remainingText.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0.properties.isIdeographic
        }.count

        return contentCharacters < 48 ? .restricted : .readable
    }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
