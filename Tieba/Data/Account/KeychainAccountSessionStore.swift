import Foundation
import Security

final class KeychainAccountSessionStore: AccountSessionStoring {
    private enum Key {
        static let service = "com.godmiracle.tieba.account-session"
        static let account = "verified-session-v1"
    }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    func load() throws -> AccountSession? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Key.service,
            kSecAttrAccount: Key.account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw map(status) }
        guard let session = try? decoder.decode(AccountSession.self, from: data) else {
            try remove()
            throw AccountSessionStoreError.unavailable
        }
        return session
    }

    func save(_ session: AccountSession) throws {
        let data: Data
        do {
            data = try encoder.encode(session)
        } catch {
            throw AccountSessionStoreError.unavailable
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Key.service,
            kSecAttrAccount: Key.account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw map(updateStatus) }
        var add = query
        attributes.forEach { add[$0.key] = $0.value }
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw map(addStatus) }
    }

    func remove() throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Key.service,
            kSecAttrAccount: Key.account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw map(status) }
    }

    private func map(_ status: OSStatus) -> AccountSessionStoreError {
        status == errSecInteractionNotAllowed ? .locked : .unavailable
    }
}
