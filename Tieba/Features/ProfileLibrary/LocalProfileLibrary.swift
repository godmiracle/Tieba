import Foundation
import Observation

struct LocalThreadSnapshot: Codable, Hashable, Sendable {
    let id: Int64
    let forumName: String
    let title: String
    let summary: String
    let authorName: String
    let avatarURL: URL?
    let replyCount: Int
    let agreeCount: Int
    let createdAt: Date?

    init(thread: ThreadSummary) {
        id = thread.id
        forumName = thread.forumName
        title = thread.title
        summary = thread.summary
        authorName = thread.authorName
        avatarURL = thread.avatarURL
        replyCount = thread.replyCount
        agreeCount = thread.agreeCount
        createdAt = thread.createdAt
    }

    var threadSummary: ThreadSummary {
        ThreadSummary(
            id: id, forumName: forumName, title: title, summary: summary,
            authorName: authorName, avatarURL: avatarURL, replyCount: replyCount,
            agreeCount: agreeCount, createdAt: createdAt
        )
    }
}

struct LocalBrowsingRecord: Codable, Identifiable, Hashable, Sendable {
    let snapshot: LocalThreadSnapshot
    let lastViewedAt: Date
    var id: Int64 { snapshot.id }
}

protocol LocalProfileLibraryStoring: AnyObject {
    func loadBrowsingRecords() -> [LocalBrowsingRecord]
    func saveBrowsingRecords(_ records: [LocalBrowsingRecord])
}

final class UserDefaultsLocalProfileLibraryStore: LocalProfileLibraryStoring {
    enum Key {
        static let browsing = "tieba.local-profile-library.v1.browsing"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadBrowsingRecords() -> [LocalBrowsingRecord] {
        decode([LocalBrowsingRecord].self, forKey: Key.browsing) ?? []
    }

    func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) {
        save(records, forKey: Key.browsing)
    }

    private func decode<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(Value.self, from: data)
    }

    private func save<Value: Encodable>(_ value: Value, forKey key: String) {
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}

final class InMemoryLocalProfileLibraryStore: LocalProfileLibraryStoring {
    private var browsing: [LocalBrowsingRecord]

    init(browsing: [LocalBrowsingRecord] = []) {
        self.browsing = browsing
    }

    func loadBrowsingRecords() -> [LocalBrowsingRecord] { browsing }
    func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) { browsing = records }
}

@MainActor
@Observable
final class LocalProfileLibraryModel {
    private(set) var browsingRecords: [LocalBrowsingRecord]

    private let store: any LocalProfileLibraryStoring
    private let now: () -> Date
    private let historyLimit: Int

    init(
        store: any LocalProfileLibraryStoring = UserDefaultsLocalProfileLibraryStore(),
        historyLimit: Int = 200,
        now: @escaping () -> Date = { .now }
    ) {
        self.store = store
        self.historyLimit = historyLimit
        self.now = now
        let loadedBrowsing = store.loadBrowsingRecords()
        browsingRecords = Self.normalizedBrowsing(loadedBrowsing, limit: historyLimit)
        if browsingRecords != loadedBrowsing { store.saveBrowsingRecords(browsingRecords) }
    }

    func recordVisit(_ thread: ThreadSummary) {
        let record = LocalBrowsingRecord(snapshot: .init(thread: thread), lastViewedAt: now())
        browsingRecords.removeAll { $0.id == thread.id }
        browsingRecords.append(record)
        browsingRecords.sort { $0.lastViewedAt > $1.lastViewedAt }
        if browsingRecords.count > historyLimit {
            browsingRecords.removeLast(browsingRecords.count - historyLimit)
        }
        store.saveBrowsingRecords(browsingRecords)
    }

    func browsingRecords(matching query: String) -> [LocalBrowsingRecord] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return browsingRecords }
        return browsingRecords.filter { record in
            [record.snapshot.title, record.snapshot.forumName, record.snapshot.authorName, record.snapshot.summary]
                .contains { $0.localizedStandardContains(term) }
        }
    }

    func removeBrowsingRecords(ids: Set<Int64>) {
        browsingRecords.removeAll { ids.contains($0.id) }
        store.saveBrowsingRecords(browsingRecords)
    }

    func clearBrowsingRecords() {
        browsingRecords = []
        store.saveBrowsingRecords([])
    }

    private static func normalizedBrowsing(_ records: [LocalBrowsingRecord], limit: Int) -> [LocalBrowsingRecord] {
        let latestByID = records.reduce(into: [Int64: LocalBrowsingRecord]()) { result, record in
            guard let existing = result[record.id] else {
                result[record.id] = record
                return
            }
            if record.lastViewedAt >= existing.lastViewedAt { result[record.id] = record }
        }
        return latestByID.values.sorted {
            $0.lastViewedAt == $1.lastViewedAt ? $0.id > $1.id : $0.lastViewedAt > $1.lastViewedAt
        }.prefix(limit).map { $0 }
    }

}
