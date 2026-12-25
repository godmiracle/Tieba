import Foundation

/// The installed bundle, never a hard-coded newest version, is authoritative.
nonisolated struct TiebaAppVersion: Equatable {
    let version: String
    let build: String

    init(bundle: Bundle = .main) {
        self.init(version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString"),
                  build: bundle.object(forInfoDictionaryKey: "CFBundleVersion"))
    }

    init(version: Any?, build: Any?) {
        self.version = Self.validDigits(version, maximumComponents: 3) ?? "未知"
        if let value = Self.validDigits(build, maximumComponents: 1),
           let number = UInt64(value), number > 0 {
            self.build = value
        } else {
            self.build = "未知"
        }
    }

    var display: String { "\(version) (\(build))" }

    private static func validDigits(_ value: Any?, maximumComponents: Int) -> String? {
        guard let text = value as? String, !text.isEmpty, text.utf8.count <= 32 else { return nil }
        let components = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !components.isEmpty, components.count <= maximumComponents,
              components.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        return text
    }
}
