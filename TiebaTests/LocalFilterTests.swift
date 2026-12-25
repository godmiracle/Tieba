import Foundation
import Testing
@testable import Tieba

@MainActor
struct LocalFilterTests {
    private func thread(_ id: Int64, author: String = "同名", authorID: Int64? = nil,
                        forum: String = "测试吧", forumID: Int64? = nil,
                        title: String = "标题", summary: String = "") -> ThreadSummary {
        ThreadSummary(id: id, forumName: forum, forumID: forumID, title: title, summary: summary,
            authorName: author, authorID: authorID, avatarURL: nil, replyCount: 0, agreeCount: 0, createdAt: .now)
    }

    @Test func authorRulesUseOnlyConfirmedIdentityAndUndoIsReversible() {
        let store = LocalFilterStore(defaults: nil)
        let blocked = thread(1, authorID: 101)
        let renamed = thread(2, author: "不同昵称", authorID: 101)
        let sameName = thread(3, authorID: 202)
        let absentID = thread(4)
        let unknown = thread(5, author: "匿名用户", authorID: 303)
        #expect(!store.blockAuthor(absentID, origin: .hot))
        #expect(!store.blockAuthor(unknown, origin: .forum))
        #expect(store.blockAuthor(blocked, origin: .recommendation))
        #expect(store.rules.first?.origin == .recommendation)
        #expect(!store.blockAuthor(renamed, origin: .forum))
        let rows = [blocked, renamed, sameName, absentID]
        #expect(store.visibleThreads(rows).map(\.id) == [3, 4])
        store.undoLastAddition()
        #expect(store.rules.isEmpty)
        #expect(store.visibleThreads(rows) == rows)
    }

    @Test func forumStableIDAndExactNameRulesNeverUsePartialNames() {
        let store = LocalFilterStore(defaults: nil)
        let a = thread(1, forum: "甲吧", forumID: 11)
        let renamed = thread(2, forum: "改名吧", forumID: 11)
        let sameLabelDifferentID = thread(3, forum: "甲吧", forumID: 12)
        let missing = thread(4, forum: "甲吧")
        let exact = thread(5, forum: "乙吧")
        let similar = thread(6, forum: "乙吧二")
        #expect(store.blockForum(a, origin: .forum))
        #expect(store.addForumName(" 乙吧 "))
        let rows = [a, renamed, sameLabelDifferentID, missing, exact, similar]
        #expect(store.visibleThreads(rows).map(\.id) == [3, 4, 6])
        #expect(store.remove(store.rules.first!.id))
        #expect(store.visibleThreads(rows).map(\.id) == [1, 2, 3, 4, 6])
    }

    @Test func keywordsNormalizePersistPauseAndDoNotModifyOriginalRows() throws {
        let suite = "tieba-local-filter-test-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let historyBytes = Data("unrelated-browsing-fixture".utf8)
        defaults.set(historyBytes, forKey: "tieba.local-profile-library.v1.browsing")
        let store = LocalFilterStore(defaults: defaults)
        #expect(store.addKeyword("  ＢＬＯＣＫ   ＭＥ "))
        #expect(!store.addKeyword("block me"))
        #expect(!store.addKeyword("   "))
        let rows = [thread(1, title: "Block Me now"), thread(2, summary: "x BLOCK   ME y"),
                    thread(3, title: "block", summary: "me"), thread(4, title: "unrelated")]
        #expect(store.visibleThreads(rows).map(\.id) == [3, 4])
        let restored = LocalFilterStore(defaults: defaults)
        #expect(restored.visibleThreads(rows).map(\.id) == [3, 4])
        #expect(restored.rules.first?.source == "tieba")
        restored.setEnabled(false)
        #expect(LocalFilterStore(defaults: defaults).visibleThreads(rows) == rows)
        restored.setEnabled(true)
        #expect(restored.visibleThreads(rows).map(\.id) == [3, 4])
        #expect(defaults.data(forKey: "tieba.local-profile-library.v1.browsing") == historyBytes)
    }

    @Test func malformedAndFutureSnapshotsStayByteIdenticalOnAnyAttemptedWrite() throws {
        let suite = "tieba-local-filter-corrupt-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for data in [Data("not-json".utf8), Data(#"{"version":999,"enabled":true,"rules":[]}"#.utf8)] {
            defaults.set(data, forKey: LocalFilterStore.storageKey)
            let store = LocalFilterStore(defaults: defaults)
            #expect(store.isReadOnly)
            #expect(!store.addKeyword("word"))
            #expect(!store.blockForum(thread(1, forumID: 8), origin: .forum))
            #expect(!store.remove(UUID()))
            store.setEnabled(false)
            store.undoLastAddition()
            store.reload()
            #expect(store.isReadOnly)
            #expect(defaults.data(forKey: LocalFilterStore.storageKey) == data)
        }
    }

    @Test func verifiedWireIdentityPropagatesAndConflictingIDsAreNotAccepted() throws {
        func protoThread(_ rowID: Int, _ embeddedID: Int, embeddedField: Int = 2) -> Data {
            ProtoWire.concat(ProtoWire.varint(1, 77), ProtoWire.string(3, "合成主题"),
                ProtoWire.varint(27, 88), ProtoWire.string(28, "合成吧"), ProtoWire.varint(56, rowID),
                ProtoWire.message(18, ProtoWire.concat(ProtoWire.varint(embeddedField, embeddedID), ProtoWire.string(4, "合成用户"))))
        }
        let decoder = TiebaReadOnlyResponseDecoder()
        func forumThread(_ row: Int, _ embedded: Int) throws -> TiebaReadOnlyThread? {
            let data = ProtoWire.message(2, ProtoWire.message(7, protoThread(row, embedded)))
            return try decoder.decodeThreadPage(from: data).threads.first
        }
        #expect(try forumThread(66, 66)?.authorID == 66)
        #expect(try forumThread(66, 0)?.authorID == 66)
        #expect(try forumThread(0, 66)?.authorID == 66)
        #expect(try forumThread(66, 67)?.authorID == nil)
        #expect(try forumThread(0, 0)?.authorID == nil)

        let data = ProtoWire.message(2, ProtoWire.message(2, protoThread(66, 66)))
        let recommended = try #require(decoder.decodePersonalizedPostPage(from: data, page: 1).threads.first)
        #expect(recommended.authorID == 66)
        #expect(recommended.forumID == 88)
        #expect(recommended.withForumID(90).authorID == 66)
        let embeddedOnly = ProtoWire.message(2, ProtoWire.message(2, protoThread(0, 66)))
        #expect(try decoder.decodePersonalizedPostPage(from: embeddedOnly, page: 1).threads.first?.authorID == 66)
        let conflict = ProtoWire.message(2, ProtoWire.message(2, protoThread(66, 67)))
        #expect(try decoder.decodePersonalizedPostPage(from: conflict, page: 1).threads.first?.authorID == nil)
        // Field 1 is not the User.id contract and must never create an identity.
        let unrelatedField = protoThread(0, 66, embeddedField: 1)
        let unrelatedForum = ProtoWire.message(2, ProtoWire.message(7, unrelatedField))
        let unrelatedRecommendation = ProtoWire.message(2, ProtoWire.message(2, unrelatedField))
        #expect(try decoder.decodeThreadPage(from: unrelatedForum).threads.first?.authorID == nil)
        #expect(try decoder.decodePersonalizedPostPage(from: unrelatedRecommendation, page: 1).threads.first?.authorID == nil)
    }
}
