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
    // Keep the v1 numeric storage field readable by earlier builds. The
    // optional provenance bit distinguishes an unavailable count from zero.
    let agreeCount: Int
    let agreeCountKnown: Bool?
    let createdAt: Date?

    init(thread: ThreadSummary) {
        id = thread.id
        forumName = thread.forumName
        title = thread.title
        summary = thread.summary
        authorName = thread.authorName
        avatarURL = thread.avatarURL
        replyCount = thread.replyCount
        agreeCount = thread.agreeCount ?? 0
        agreeCountKnown = thread.agreeCount == nil ? false : nil
        createdAt = thread.createdAt
    }

    var threadSummary: ThreadSummary {
        ThreadSummary(
            id: id, forumName: forumName, title: title, summary: summary,
            authorName: authorName, avatarURL: avatarURL, replyCount: replyCount,
            agreeCount: agreeCountKnown == false ? nil : agreeCount, createdAt: createdAt
        )
    }
}

struct LocalBrowsingRecord: Codable, Identifiable, Hashable, Sendable {
    let snapshot: LocalThreadSnapshot
    let lastViewedAt: Date
    var id: Int64 { snapshot.id }
}

protocol LocalProfileLibraryStoring: AnyObject {
    var isReadOnly: Bool { get }
    func loadBrowsingRecords() -> [LocalBrowsingRecord]
    @discardableResult func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) -> Bool
}

final class UserDefaultsLocalProfileLibraryStore: LocalProfileLibraryStoring {
    enum Key {
        static let browsing = "tieba.local-profile-library.v1.browsing"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private(set) var isReadOnly = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadBrowsingRecords() -> [LocalBrowsingRecord] {
        guard let stored = defaults.object(forKey: Key.browsing) else {
            isReadOnly = false
            return []
        }
        guard let data = stored as? Data,
              let records = try? decoder.decode([LocalBrowsingRecord].self, from: data),
              records.allSatisfy({ $0.id > 0 }) else {
            isReadOnly = true
            return []
        }
        isReadOnly = false
        return records
    }

    @discardableResult func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) -> Bool {
        // A bad snapshot can also appear after this store was opened.
        guard !isReadOnly else { return false }
        _ = loadBrowsingRecords()
        guard !isReadOnly, records.allSatisfy({ $0.id > 0 }),
              let data = try? encoder.encode(records) else { return false }
        defaults.set(data, forKey: Key.browsing)
        return true
    }
}

final class InMemoryLocalProfileLibraryStore: LocalProfileLibraryStoring {
    private var browsing: [LocalBrowsingRecord]

    init(browsing: [LocalBrowsingRecord] = []) {
        self.browsing = browsing
    }

    var isReadOnly: Bool { false }
    func loadBrowsingRecords() -> [LocalBrowsingRecord] { browsing }
    @discardableResult func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) -> Bool {
        browsing = records
        return true
    }
}

@MainActor
@Observable
final class LocalProfileLibraryModel {
    private(set) var browsingRecords: [LocalBrowsingRecord]
    private(set) var isReadOnly = false

    private let store: any LocalProfileLibraryStoring
    private let now: () -> Date
    private let historyLimit: Int

    init(
        store: any LocalProfileLibraryStoring = UserDefaultsLocalProfileLibraryStore(),
        historyLimit: Int = 200,
        now: @escaping () -> Date = { .now }
    ) {
        self.store = store
        self.historyLimit = max(1, historyLimit)
        self.now = now
        let loadedBrowsing = store.loadBrowsingRecords()
        browsingRecords = Self.normalizedBrowsing(loadedBrowsing, limit: self.historyLimit)
        isReadOnly = store.isReadOnly
        if !isReadOnly, browsingRecords != loadedBrowsing,
           !store.saveBrowsingRecords(browsingRecords) { isReadOnly = true }
    }

    func recordVisit(_ thread: ThreadSummary) {
        guard !isReadOnly, thread.id > 0 else { return }
        let record = LocalBrowsingRecord(snapshot: .init(thread: thread), lastViewedAt: now())
        let updated = Self.normalizedBrowsing([record] + browsingRecords.filter { $0.id != thread.id }, limit: historyLimit)
        commit(updated)
    }

    func reloadBrowsingRecords() {
        let loaded = store.loadBrowsingRecords()
        isReadOnly = store.isReadOnly
        if !isReadOnly {
            browsingRecords = Self.normalizedBrowsing(loaded, limit: historyLimit)
        }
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
        commit(browsingRecords.filter { !ids.contains($0.id) })
    }

    func clearBrowsingRecords() {
        commit([])
    }

    private func commit(_ proposed: [LocalBrowsingRecord]) {
        guard !isReadOnly else { return }
        if store.saveBrowsingRecords(proposed) {
            browsingRecords = proposed
        } else {
            isReadOnly = true
        }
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
