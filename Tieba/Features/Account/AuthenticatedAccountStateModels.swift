import Foundation
import Observation

@MainActor
@Observable
final class AuthenticatedProfileModel {
    private(set) var profile: AuthenticatedProfileSummary?
    private(set) var state: FeedLoadState = .idle
    private var loadedGeneration: Int?
    private var activeGeneration: Int?
    /// 每次清理或新请求都会推进。异步结果只有仍属于当前代次时才可写入。
    private var requestGeneration = 0
    private let service: any AuthenticatedTiebaServing
    private let onExpired: @MainActor () async -> Void
    private let isAccountGenerationCurrent: @MainActor (Int) -> Bool

    init(service: any AuthenticatedTiebaServing, onExpired: @escaping @MainActor () async -> Void, isAccountGenerationCurrent: @escaping @MainActor (Int) -> Bool = { _ in true }) { self.service = service; self.onExpired = onExpired; self.isAccountGenerationCurrent = isAccountGenerationCurrent }

    func loadIfNeeded(generation: Int) async {
        guard loadedGeneration != generation else { return }
        loadedGeneration = generation
        await reload(generation: generation)
    }
    func reload(generation: Int) async {
        requestGeneration &+= 1
        let request = requestGeneration
        activeGeneration = generation
        state = profile == nil ? .loading : .loaded
        do {
            let fetched = try await service.fetchCurrentProfile()
            guard isCurrent(request, generation: generation) else { return }
            profile = fetched
            state = .loaded
            loadedGeneration = generation
        } catch AuthenticatedTiebaClientError.expired {
            guard isCurrent(request, generation: generation) else { return }
            clear()
            await onExpired()
        } catch {
            guard isCurrent(request, generation: generation) else { return }
            if profile == nil { state = .failed((error as? LocalizedError)?.errorDescription ?? "资料暂时无法加载，请稍后重试。") }
        }
    }
    func clear() { requestGeneration &+= 1; activeGeneration = nil; profile = nil; state = .idle; loadedGeneration = nil }
    private func isCurrent(_ request: Int, generation: Int) -> Bool { request == requestGeneration && activeGeneration == generation && isAccountGenerationCurrent(generation) }
}

@MainActor
@Observable
final class FollowedForumsModel {
    private(set) var forums: [FollowedForum] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isRefreshing = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var appendError: String?
    private var page = 0
    private var loadedGeneration: Int?
    private var activeGeneration: Int?
    /// 防止 logout、过期或账户切换后的旧网络结果重新填充内容。
    private var requestGeneration = 0
    private let service: any AuthenticatedTiebaServing
    private let onExpired: @MainActor () async -> Void
    private let isAccountGenerationCurrent: @MainActor (Int) -> Bool

    init(service: any AuthenticatedTiebaServing, onExpired: @escaping @MainActor () async -> Void, isAccountGenerationCurrent: @escaping @MainActor (Int) -> Bool = { _ in true }) { self.service = service; self.onExpired = onExpired; self.isAccountGenerationCurrent = isAccountGenerationCurrent }

    func loadIfNeeded(generation: Int) async { guard loadedGeneration != generation else { return }; await reload(generation: generation) }
    func reload(generation: Int) async {
        guard !isRefreshing, !isLoadingMore else { return }
        requestGeneration &+= 1
        let request = requestGeneration
        activeGeneration = generation
        isRefreshing = true; appendError = nil; state = forums.isEmpty ? .loading : .loaded
        defer { if isCurrent(request, generation: generation) { isRefreshing = false } }
        do {
            let result = try await service.fetchFollowedForums(page: 1, pageSize: 30)
            guard isCurrent(request, generation: generation) else { return }
            forums = deduplicated(result.forums); page = result.page; hasMore = result.hasMore; loadedGeneration = generation
            state = forums.isEmpty ? .empty : .loaded
        } catch AuthenticatedTiebaClientError.expired {
            guard isCurrent(request, generation: generation) else { return }
            clear()
            await onExpired()
        } catch {
            guard isCurrent(request, generation: generation) else { return }
            if forums.isEmpty {
                // 预加载失败后保留错误态，进入“关注”页时由用户显式点击重试，
                // 避免页面出现的 task 把预加载失败静默重试掉。
                loadedGeneration = generation
                state = .failed((error as? LocalizedError)?.errorDescription ?? "关注吧暂时无法加载，请稍后重试。")
            }
        }
    }
    func loadMore(generation: Int) async {
        guard loadedGeneration == generation, hasMore, !isRefreshing, !isLoadingMore else { return }
        requestGeneration &+= 1
        let request = requestGeneration
        isLoadingMore = true; appendError = nil
        defer { if isCurrent(request, generation: generation) { isLoadingMore = false } }
        do {
            let result = try await service.fetchFollowedForums(page: page + 1, pageSize: 30)
            guard isCurrent(request, generation: generation) else { return }
            forums = deduplicated(forums + result.forums); page = result.page; hasMore = result.hasMore
        } catch AuthenticatedTiebaClientError.expired {
            guard isCurrent(request, generation: generation) else { return }
            clear()
            await onExpired()
        } catch {
            guard isCurrent(request, generation: generation) else { return }
            appendError = (error as? LocalizedError)?.errorDescription ?? "加载更多失败，请重试。"
        }
    }
    func clear() { requestGeneration &+= 1; activeGeneration = nil; forums = []; state = .idle; isRefreshing = false; isLoadingMore = false; hasMore = false; appendError = nil; page = 0; loadedGeneration = nil }
    private func isCurrent(_ request: Int, generation: Int) -> Bool { request == requestGeneration && activeGeneration == generation && isAccountGenerationCurrent(generation) }
    private func deduplicated(_ values: [FollowedForum]) -> [FollowedForum] { var ids = Set<Int64>(); return values.filter { ids.insert($0.id).inserted } }
}

@MainActor
@Observable
final class AuthenticatedFavoritesModel {
    private(set) var favorites: [AuthenticatedFavoriteThread] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isRefreshing = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var appendError: String?
    private(set) var isMutating = false

    private var nextOffset = 0
    private var loadedGeneration: Int?
    private var activeGeneration: Int?
    private var requestGeneration = 0
    private let service: any AuthenticatedTiebaServing
    private let onExpired: @MainActor () async -> Void
    private let isAccountGenerationCurrent: @MainActor (Int) -> Bool

    init(
        service: any AuthenticatedTiebaServing,
        onExpired: @escaping @MainActor () async -> Void,
        isAccountGenerationCurrent: @escaping @MainActor (Int) -> Bool = { _ in true }
    ) {
        self.service = service
        self.onExpired = onExpired
        self.isAccountGenerationCurrent = isAccountGenerationCurrent
    }

    func loadIfNeeded(generation: Int) async {
        guard loadedGeneration != generation else { return }
        await reload(generation: generation)
    }

    func reload(generation: Int) async {
        guard !isRefreshing, !isLoadingMore else { return }
        requestGeneration &+= 1
        let request = requestGeneration
        activeGeneration = generation
        isRefreshing = true
        appendError = nil
        state = favorites.isEmpty ? .loading : .loaded

        defer {
            if isCurrent(request, generation: generation) {
                isRefreshing = false
            }
        }

        do {
            let result = try await service.fetchFavoriteThreads(offset: 0, pageSize: 30)
            guard isCurrent(request, generation: generation) else { return }
            favorites = deduplicated(result.threads)
            nextOffset = result.offset + result.threads.count
            hasMore = result.hasMore
            loadedGeneration = generation
            state = favorites.isEmpty ? .empty : .loaded
        } catch AuthenticatedTiebaClientError.expired {
            guard isCurrent(request, generation: generation) else { return }
            clear()
            await onExpired()
        } catch {
            guard isCurrent(request, generation: generation) else { return }
            if favorites.isEmpty {
                state = .failed(Self.message(for: error, fallback: "收藏暂时无法加载，请稍后重试。"))
            }
        }
    }

    func loadMore(generation: Int) async {
        guard loadedGeneration == generation, hasMore, !isRefreshing, !isLoadingMore else { return }
        requestGeneration &+= 1
        let request = requestGeneration
        isLoadingMore = true
        appendError = nil

        defer {
            if isCurrent(request, generation: generation) {
                isLoadingMore = false
            }
        }

        do {
            let result = try await service.fetchFavoriteThreads(offset: nextOffset, pageSize: 30)
            guard isCurrent(request, generation: generation) else { return }
            favorites = deduplicated(favorites + result.threads)
            nextOffset = result.offset + result.threads.count
            hasMore = result.hasMore
        } catch AuthenticatedTiebaClientError.expired {
            guard isCurrent(request, generation: generation) else { return }
            clear()
            await onExpired()
        } catch {
            guard isCurrent(request, generation: generation) else { return }
            appendError = Self.message(for: error, fallback: "加载更多收藏失败，请重试。")
        }
    }

    func isFavorite(_ thread: ThreadSummary) -> Bool {
        favorites.contains { $0.id == thread.id }
    }

    /// 返回 nil 表示服务端已经成功；失败时只返回展示文案，不改变当前收藏状态。
    func toggle(thread: ThreadSummary, postID: Int64?, generation: Int) async -> String? {
        guard !isMutating else { return nil }
        guard isAccountGenerationCurrent(generation) else { return "登录状态已变化，请重新打开帖子。" }

        if loadedGeneration != generation {
            await loadIfNeeded(generation: generation)
            guard loadedGeneration == generation else { return Self.message(for: state, fallback: "收藏状态暂时无法确认，请重试。") }
        }

        isMutating = true
        defer { isMutating = false }

        do {
            if isFavorite(thread) {
                try await service.removeFavorite(threadID: thread.id, forumID: thread.forumID)
                favorites.removeAll { $0.id == thread.id }
                state = favorites.isEmpty ? .empty : .loaded
            } else {
                guard let postID, postID > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
                try await service.addFavorite(threadID: thread.id, postID: postID)
                favorites.removeAll { $0.id == thread.id }
                favorites.insert(.init(thread: thread, postID: postID, savedAt: .now), at: 0)
                state = .loaded
            }
            return nil
        } catch AuthenticatedTiebaClientError.expired {
            clear()
            await onExpired()
            return AuthenticatedTiebaClientError.expired.errorDescription
        } catch {
            return Self.message(for: error, fallback: "收藏操作失败，请重试。")
        }
    }

    func clear() {
        requestGeneration &+= 1
        activeGeneration = nil
        favorites = []
        state = .idle
        isRefreshing = false
        isLoadingMore = false
        hasMore = false
        appendError = nil
        isMutating = false
        nextOffset = 0
        loadedGeneration = nil
    }

    private func isCurrent(_ request: Int, generation: Int) -> Bool {
        request == requestGeneration
            && activeGeneration == generation
            && isAccountGenerationCurrent(generation)
    }

    private func deduplicated(_ values: [AuthenticatedFavoriteThread]) -> [AuthenticatedFavoriteThread] {
        var ids = Set<Int64>()
        return values.filter { ids.insert($0.id).inserted }
    }

    private static func message(for error: Error, fallback: String) -> String {
        (error as? LocalizedError)?.errorDescription ?? fallback
    }

    private static func message(for state: FeedLoadState, fallback: String) -> String {
        if case let .failed(message) = state { return message }
        return fallback
    }
}
