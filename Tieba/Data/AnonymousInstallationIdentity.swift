import Foundation

/// Owns the app-local, resettable identifier used by anonymous protocol
/// probes. It deliberately has no access to account, browser, or device IDs.
protocol AnonymousInstallationIdentityProviding: Sendable {
    var installationID: String { get }
}

struct LocalAnonymousInstallationIdentityProvider: AnonymousInstallationIdentityProviding {
    private static let storageKey = "tieba.anonymousInstallationID"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var installationID: String {
        if let existing = defaults.string(forKey: Self.storageKey), !existing.isEmpty {
            return existing
        }

        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: Self.storageKey)
        return generated
    }
}
