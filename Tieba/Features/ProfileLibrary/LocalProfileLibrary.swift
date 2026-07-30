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
    let createdAt: Date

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

struct LocalFavoriteRecord: Codable, Identifiable, Hashable, Sendable {
    let snapshot: LocalThreadSnapshot
    let favoritedAt: Date
    var id: Int64 { snapshot.id }
}

protocol LocalProfileLibraryStoring: AnyObject {
    func loadBrowsingRecords() -> [LocalBrowsingRecord]
    func loadFavoriteRecords() -> [LocalFavoriteRecord]
    func saveBrowsingRecords(_ records: [LocalBrowsingRecord])
    func saveFavoriteRecords(_ records: [LocalFavoriteRecord])
}

final class UserDefaultsLocalProfileLibraryStore: LocalProfileLibraryStoring {
    enum Key {
        static let browsing = "tieba.local-profile-library.v1.browsing"
        static let favorites = "tieba.local-profile-library.v1.favorites"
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

    func loadFavoriteRecords() -> [LocalFavoriteRecord] {
        decode([LocalFavoriteRecord].self, forKey: Key.favorites) ?? []
    }

    func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) {
        save(records, forKey: Key.browsing)
    }

    func saveFavoriteRecords(_ records: [LocalFavoriteRecord]) {
        save(records, forKey: Key.favorites)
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
    private var favorites: [LocalFavoriteRecord]

    init(browsing: [LocalBrowsingRecord] = [], favorites: [LocalFavoriteRecord] = []) {
        self.browsing = browsing
        self.favorites = favorites
    }

    func loadBrowsingRecords() -> [LocalBrowsingRecord] { browsing }
    func loadFavoriteRecords() -> [LocalFavoriteRecord] { favorites }
    func saveBrowsingRecords(_ records: [LocalBrowsingRecord]) { browsing = records }
    func saveFavoriteRecords(_ records: [LocalFavoriteRecord]) { favorites = records }
}

@MainActor
@Observable
final class LocalProfileLibraryModel {
    private(set) var browsingRecords: [LocalBrowsingRecord]
    private(set) var favoriteRecords: [LocalFavoriteRecord]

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
        let loadedFavorites = store.loadFavoriteRecords()
        browsingRecords = Self.normalizedBrowsing(loadedBrowsing, limit: historyLimit)
        favoriteRecords = Self.normalizedFavorites(loadedFavorites)
        if browsingRecords != loadedBrowsing { store.saveBrowsingRecords(browsingRecords) }
        if favoriteRecords != loadedFavorites { store.saveFavoriteRecords(favoriteRecords) }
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

    func isFavorite(_ thread: ThreadSummary) -> Bool {
        favoriteRecords.contains { $0.id == thread.id }
    }

    func toggleFavorite(_ thread: ThreadSummary) {
        if isFavorite(thread) {
            favoriteRecords.removeAll { $0.id == thread.id }
        } else {
            favoriteRecords.removeAll { $0.id == thread.id }
            favoriteRecords.append(.init(snapshot: .init(thread: thread), favoritedAt: now()))
            favoriteRecords.sort { $0.favoritedAt > $1.favoritedAt }
        }
        store.saveFavoriteRecords(favoriteRecords)
    }

    func clearBrowsingRecords() {
        browsingRecords = []
        store.saveBrowsingRecords([])
    }

    func clearAllLocalData() {
        browsingRecords = []
        favoriteRecords = []
        store.saveBrowsingRecords([])
        store.saveFavoriteRecords([])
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

    private static func normalizedFavorites(_ records: [LocalFavoriteRecord]) -> [LocalFavoriteRecord] {
        let latestByID = records.reduce(into: [Int64: LocalFavoriteRecord]()) { result, record in
            guard let existing = result[record.id] else {
                result[record.id] = record
                return
            }
            if record.favoritedAt >= existing.favoritedAt { result[record.id] = record }
        }
        return latestByID.values.sorted {
            $0.favoritedAt == $1.favoritedAt ? $0.id > $1.id : $0.favoritedAt > $1.favoritedAt
        }
    }
}
