import Foundation

struct AppVersionInfo: Equatable {
    let marketingVersion: String
    let buildNumber: String

    init(bundle: Bundle = .main) {
        self.init(
            marketingVersion: Self.value(forKey: "CFBundleShortVersionString", in: bundle),
            buildNumber: Self.value(forKey: "CFBundleVersion", in: bundle)
        )
    }

    init(marketingVersion: String, buildNumber: String) {
        self.marketingVersion = marketingVersion.isEmpty ? "未知" : marketingVersion
        self.buildNumber = buildNumber.isEmpty ? "未知" : buildNumber
    }

    var displayValue: String {
        guard buildNumber != "未知" else { return marketingVersion }
        return "\(marketingVersion) (\(buildNumber))"
    }

    private static func value(forKey key: String, in bundle: Bundle) -> String {
        (bundle.object(forInfoDictionaryKey: key) as? String) ?? "未知"
    }
}
