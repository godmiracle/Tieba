import Foundation

/// A confirmed reading anchor; hand pins and actual visible reading
/// progression use separate stores. Never infer from row pre-rendering.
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

enum ReadingPositionKind: Hashable { case manual, automatic }

@MainActor
final class LocalReadingPositionStore {
    static let storageKey = "tieba.local-reading-position.v1"
    static let automaticStorageKey = "tieba.automatic-reading-position.v1"
    private let defaults: UserDefaults?
    private var memory: [ReadingPositionKind: [LocalReadingPosition]] = [:]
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

    func position(for threadID: Int64, kind: ReadingPositionKind = .manual) -> LocalReadingPosition? {
        read(kind)?.filter { $0.threadID == threadID && $0.isValid }
            .max(by: { $0.savedAt < $1.savedAt })
    }

    @discardableResult
    func save(_ position: LocalReadingPosition, kind: ReadingPositionKind = .manual) -> Bool {
        guard position.isValid, var records = read(kind), records.allSatisfy(\.isValid) else { return false }
        records.removeAll { $0.threadID == position.threadID }
        records.append(position)
        return write(Array(records.sorted { $0.savedAt > $1.savedAt }.prefix(limit)), kind: kind)
    }

    @discardableResult
    func remove(threadID: Int64, kind: ReadingPositionKind = .manual) -> Bool {
        guard var records = read(kind), records.allSatisfy(\.isValid) else { return false }
        records.removeAll { $0.threadID == threadID }
        return write(records, kind: kind)
    }

    private func key(_ kind: ReadingPositionKind) -> String {
        kind == .manual ? Self.storageKey : Self.automaticStorageKey
    }

    private func read(_ kind: ReadingPositionKind) -> [LocalReadingPosition]? {
        guard let defaults else { return memory[kind] ?? [] }
        guard let value = defaults.object(forKey: key(kind)) else { return [] }
        guard let data = value as? Data else { return nil }
        // Refuse to overwrite an undecodable snapshot (including a future format).
        return try? JSONDecoder().decode([LocalReadingPosition].self, from: data)
    }

    private func write(_ records: [LocalReadingPosition], kind: ReadingPositionKind) -> Bool {
        if let defaults {
            guard let data = try? JSONEncoder().encode(records) else { return false }
            defaults.set(data, forKey: key(kind))
        } else {
            memory[kind] = records
        }
        return true
    }
}
