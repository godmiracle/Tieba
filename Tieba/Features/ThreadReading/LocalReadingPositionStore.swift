import Foundation

/// A user-confirmed reading anchor, not a claim about every row SwiftUI
/// pre-renders. Only stable server IDs and a successfully requested page.
struct LocalReadingPosition: Codable, Equatable, Sendable {
    let threadID: Int64
    let postID: Int64
    let floor: Int
    let page: Int
    let savedAt: Date

    var isValid: Bool {
        threadID > 0 && postID > 0 && floor > 0 && page > 0 && page <= Int(Int32.max)
    }
}

@MainActor
final class LocalReadingPositionStore {
    static let storageKey = "tieba.local-reading-position.v1"
    private let defaults: UserDefaults?
    private var memory: [LocalReadingPosition] = []
    private let limit: Int

    init(defaults: UserDefaults? = nil, limit: Int = 200) {
        self.defaults = defaults
        self.limit = max(1, limit)
    }

    #if DEBUG
    private static let fixture = LocalReadingPositionStore()
    #endif

    static func appStore() -> LocalReadingPositionStore {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures") { return fixture }
        #endif
        return .init(defaults: .standard)
    }

    func position(for threadID: Int64) -> LocalReadingPosition? {
        read()?.filter { $0.threadID == threadID && $0.isValid }
            .max(by: { $0.savedAt < $1.savedAt })
    }

    @discardableResult
    func save(_ position: LocalReadingPosition) -> Bool {
        guard position.isValid, var records = read(), records.allSatisfy(\.isValid) else { return false }
        records.removeAll { $0.threadID == position.threadID }
        records.append(position)
        return write(Array(records.sorted { $0.savedAt > $1.savedAt }.prefix(limit)))
    }

    @discardableResult
    func remove(threadID: Int64) -> Bool {
        guard var records = read(), records.allSatisfy(\.isValid) else { return false }
        records.removeAll { $0.threadID == threadID }
        return write(records)
    }

    private func read() -> [LocalReadingPosition]? {
        guard let defaults else { return memory }
        guard let value = defaults.object(forKey: Self.storageKey) else { return [] }
        guard let data = value as? Data else { return nil }
        // Refuse to overwrite an undecodable snapshot (including a future format).
        return try? JSONDecoder().decode([LocalReadingPosition].self, from: data)
    }

    private func write(_ records: [LocalReadingPosition]) -> Bool {
        if let defaults {
            guard let data = try? JSONEncoder().encode(records) else { return false }
            defaults.set(data, forKey: Self.storageKey)
        } else {
            memory = records
        }
        return true
    }
}
