import Foundation
import Observation
import SwiftUI

enum LocalFilterOrigin: String, Codable, Hashable, Sendable {
    case recommendation, hot, forum, manual

    var title: String {
        switch self {
        case .recommendation: "首页推荐"
        case .hot: "热榜"
        case .forum: "吧内"
        case .manual: "手动添加"
        }
    }
}

enum LocalFilterTarget: Codable, Hashable, Sendable {
    case keyword(String)
    case userID(Int64)
    case forumID(Int64)
    case forumName(String)
}

struct LocalFilterRule: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let source: String
    let target: LocalFilterTarget
    let label: String
    let origin: LocalFilterOrigin

    var kindTitle: String {
        switch target {
        case .keyword: "关键词"
        case .userID: "用户"
        case .forumID, .forumName: "贴吧"
        }
    }

    var matchDescription: String {
        switch target {
        case .keyword: "标题及摘要匹配"
        case .userID: "精确用户身份"
        case .forumID: "精确贴吧身份"
        case .forumName: "完全相同的贴吧名称"
        }
    }
}

@MainActor
@Observable
final class LocalFilterStore {
    static let storageKey = "tieba.local-content-filters.v1"
    private static let limit = 200
    private struct Snapshot: Codable {
        let version: Int
        let enabled: Bool
        let rules: [LocalFilterRule]
    }

    private let defaults: UserDefaults?
    private(set) var rules: [LocalFilterRule] = []
    private(set) var isEnabled = true
    private(set) var isReadOnly = false
    private(set) var lastAddedRule: LocalFilterRule?

    /// A nil store provides isolated in-memory previews/Mock UI.
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        reload()
    }

    func reload() {
        guard let defaults else { return }
        lastAddedRule = nil
        guard let value = defaults.object(forKey: Self.storageKey) else {
            rules = []; isEnabled = true; isReadOnly = false
            return
        }
        guard let bytes = value as? Data,
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: bytes),
              snapshot.version == 1,
              snapshot.rules.count <= Self.limit,
              Set(snapshot.rules.map(\.id)).count == snapshot.rules.count,
              Set(snapshot.rules.map(\.target)).count == snapshot.rules.count,
              snapshot.rules.allSatisfy(Self.valid)
        else {
            // Preserve unknown-version, malformed and invalid bytes untouched.
            rules = []
            isReadOnly = true
            return
        }
        rules = snapshot.rules
        isEnabled = snapshot.enabled
        isReadOnly = false
    }

    static func normalizedKeyword(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func exactForumName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    private static func validText(_ value: String) -> Bool { !value.isEmpty && value.count <= 80 }

    private static func valid(_ rule: LocalFilterRule) -> Bool {
        guard rule.source == "tieba", validText(rule.label) else { return false }
        switch rule.target {
        case let .keyword(term): return validText(term) && normalizedKeyword(term) == term
        case let .userID(id), let .forumID(id): return id > 0
        case let .forumName(name): return validText(name) && exactForumName(name) == name
        }
    }

    var mayAdd: Bool { !isReadOnly && rules.count < Self.limit }

    func canAddKeyword(_ value: String) -> Bool {
        mayAdd && validTarget(.keyword(Self.normalizedKeyword(value)), label: value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func canAddForumName(_ value: String) -> Bool {
        let name = Self.exactForumName(value)
        return mayAdd && validTarget(.forumName(name), label: name)
    }

    private func validTarget(_ target: LocalFilterTarget, label: String) -> Bool {
        let draft = LocalFilterRule(id: UUID(), source: "tieba", target: target, label: label, origin: .manual)
        return Self.valid(draft) && !rules.contains { $0.target == target }
    }

    @discardableResult
    func addKeyword(_ value: String) -> Bool {
        let label = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return add(.keyword(Self.normalizedKeyword(value)), label: label, origin: .manual)
    }

    @discardableResult
    func addForumName(_ value: String) -> Bool {
        let name = Self.exactForumName(value)
        return add(.forumName(name), label: name, origin: .manual)
    }

    private func authorTarget(_ thread: ThreadSummary) -> LocalFilterTarget? {
        guard let id = thread.authorID, id > 0,
              Self.validText(thread.authorName.trimmingCharacters(in: .whitespacesAndNewlines)),
              !["匿名用户", "未知作者", "未知用户"].contains(thread.authorName.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return .userID(id)
    }

    func hasConfirmedAuthor(_ thread: ThreadSummary) -> Bool { authorTarget(thread) != nil }

    func canBlockAuthor(_ thread: ThreadSummary) -> Bool {
        guard mayAdd, let target = authorTarget(thread) else { return false }
        return validTarget(target, label: thread.authorName)
    }

    @discardableResult
    func blockAuthor(_ thread: ThreadSummary, origin: LocalFilterOrigin) -> Bool {
        guard let target = authorTarget(thread) else { return false }
        return add(target, label: thread.authorName, origin: origin)
    }

    private func forumTarget(_ thread: ThreadSummary) -> LocalFilterTarget? {
        let name = Self.exactForumName(thread.forumName)
        guard Self.validText(name) else { return nil }
        if let id = thread.forumID, id > 0 { return .forumID(id) }
        return .forumName(name)
    }

    func canBlockForum(_ thread: ThreadSummary) -> Bool {
        guard mayAdd, let target = forumTarget(thread) else { return false }
        return validTarget(target, label: Self.exactForumName(thread.forumName))
    }

    @discardableResult
    func blockForum(_ thread: ThreadSummary, origin: LocalFilterOrigin) -> Bool {
        guard let target = forumTarget(thread) else { return false }
        return add(target, label: Self.exactForumName(thread.forumName), origin: origin)
    }

    private func add(_ target: LocalFilterTarget, label: String, origin: LocalFilterOrigin) -> Bool {
        guard mayAdd, validTarget(target, label: label) else { return false }
        let rule = LocalFilterRule(id: UUID(), source: "tieba", target: target, label: label, origin: origin)
        guard persist(rules + [rule], enabled: isEnabled) else { return false }
        lastAddedRule = rule
        return true
    }

    @discardableResult
    func remove(_ ruleID: UUID) -> Bool {
        guard rules.contains(where: { $0.id == ruleID }),
              persist(rules.filter { $0.id != ruleID }, enabled: isEnabled) else { return false }
        if lastAddedRule?.id == ruleID { lastAddedRule = nil }
        return true
    }

    func undoLastAddition() {
        if let rule = lastAddedRule { _ = remove(rule.id) }
    }
    func dismissFeedback() { lastAddedRule = nil }

    func setEnabled(_ enabled: Bool) {
        _ = persist(rules, enabled: enabled)
    }

    private func persist(_ next: [LocalFilterRule], enabled: Bool) -> Bool {
        guard !isReadOnly,
              let bytes = try? JSONEncoder().encode(Snapshot(version: 1, enabled: enabled, rules: next)) else { return false }
        defaults?.set(bytes, forKey: Self.storageKey)
        rules = next
        isEnabled = enabled
        return true
    }

    func visibleThreads(_ threads: [ThreadSummary]) -> [ThreadSummary] {
        guard isEnabled, !isReadOnly, !rules.isEmpty else { return threads }
        // Precompute the rule indexes once per projection, not once per row.
        let users = Set<Int64>(rules.compactMap { if case let .userID(id) = $0.target { return id }; return nil })
        let forums = Set<Int64>(rules.compactMap { if case let .forumID(id) = $0.target { return id }; return nil })
        let names = Set<String>(rules.compactMap { if case let .forumName(name) = $0.target { return name }; return nil })
        let terms: [String] = rules.compactMap { if case let .keyword(term) = $0.target { return term }; return nil }
        return threads.filter { thread in
            if let authorID = thread.authorID, users.contains(authorID) { return false }
            if let forumID = thread.forumID, forums.contains(forumID) { return false }
            if names.contains(Self.exactForumName(thread.forumName)) { return false }
            guard !terms.isEmpty else { return true }
            let title = Self.normalizedKeyword(thread.title)
            let summary = Self.normalizedKeyword(thread.summary)
            return !terms.contains { title.contains($0) || summary.contains($0) }
        }
    }
}

private struct LocalFilterStoreEnvironmentKey: EnvironmentKey {
    static let defaultValue = LocalFilterStore(defaults: nil)
}

extension EnvironmentValues {
    var localFilterStore: LocalFilterStore {
        get { self[LocalFilterStoreEnvironmentKey.self] }
        set { self[LocalFilterStoreEnvironmentKey.self] = newValue }
    }
}
