import SwiftUI
import Observation

@MainActor
struct ForumThreadsView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let forum: TiebaRecommendedForum
    @State private var model: ForumThreadsModel
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        forum: TiebaRecommendedForum,
        model: ForumThreadsModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil
    ) {
        self.forum = forum
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .background(theme.palette.pageBackground.ignoresSafeArea())
            .navigationTitle(forum.name + "吧")
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("forum-threads-\(forum.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SearchView(
                            service: detailService,
                            library: library,
                            detailService: detailService,
                            loginModel: loginModel,
                            favoritesModel: favoritesModel,
                            accountGeneration: accountGeneration,
                            initialForumName: forum.name
                        )
                    } label: {
                        Label("吧内搜索", systemImage: "magnifyingglass")
                    }
                    .accessibilityIdentifier("forum-search")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("刷新", systemImage: "arrow.clockwise") {
                        Task { await model.reload() }
                    }
                    .disabled(model.state == .loading)
                }
            }
            .refreshable { await model.reload() }
            .task { await model.loadIfNeeded() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading where model.threads.isEmpty:
            ProgressView("正在加载帖子")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where model.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载帖子", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload() } }
            }
        case .empty:
            ContentUnavailableView("暂无帖子", systemImage: "text.page", description: Text("稍后再试。"))
        default:
            List {
                ForEach(model.threads) { thread in
                NavigationLink {
                    NativeThreadDetailView(
                        thread: thread,
                        library: library,
                        service: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                } label: {
                    ForumThreadRow(thread: thread)
                }
                .accessibilityIdentifier("forum-thread-row-\(thread.id)")
                }
                if model.isLoadingMore || model.isRefreshing {
                    ProgressView().accessibilityLabel("加载更多帖子")
                } else if let error = model.appendError {
                    Text(error).foregroundStyle(theme.palette.secondaryText)
                    Button("重试加载更多") { Task { await model.loadMore() } }
                        .accessibilityIdentifier("forum-threads-more")
                } else if let error = model.refreshError {
                    Text(error).foregroundStyle(theme.palette.secondaryText)
                    Button("重试刷新") { Task { await model.reload() } }
                } else if model.hasMore {
                    Button("加载更多帖子") { Task { await model.loadMore() } }
                        .accessibilityIdentifier("forum-threads-more")
                }
            }
            .listStyle(.plain)
            .readingListAppearance(theme)
        }
    }
}

@MainActor
@Observable
final class ForumThreadsModel {
    private(set) var threads: [ThreadSummary] = []
    private(set) var state: FeedLoadState = .idle
    private let forumName: String
    private let service: any TiebaReadOnlyServing
    private var hasLoaded = false
    private(set) var hasMore = false
    private(set) var currentPage = 0
    private(set) var isLoadingMore = false
    private(set) var isRefreshing = false
    private(set) var appendError: String?
    private(set) var refreshError: String?
    private var generation = UUID()

    init(forumName: String, service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) {
        self.forumName = forumName
        self.service = service
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let token = UUID()
        generation = token
        isRefreshing = true
        defer { if generation == token { isRefreshing = false } }
        state = threads.isEmpty ? .loading : .loaded
        isLoadingMore = false
        appendError = nil
        refreshError = nil
        do {
            let result = try await service.fetchThreads(.init(forumName: forumName, page: 1, pageSize: 30))
            guard generation == token, !Task.isCancelled else { return }
            var seen = Set<Int64>()
            threads = result.threads.filter { $0.id > 0 && seen.insert($0.id).inserted }.map(summary)
            currentPage = 1
            hasMore = result.page.hasMore && result.page.currentPage <= 1 && !threads.isEmpty
            state = threads.isEmpty ? .empty : .loaded
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? "帖子加载失败，请稍后重试。"
            if threads.isEmpty { state = .failed(message) } else {
                state = .loaded
                refreshError = message
            }
        }
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore, !isRefreshing, refreshError == nil else { return }
        let token = generation
        let requested = currentPage + 1
        isLoadingMore = true
        appendError = nil
        defer { if generation == token { isLoadingMore = false } }
        do {
            let result = try await service.fetchThreads(.init(forumName: forumName, page: requested, pageSize: 30))
            guard generation == token, !Task.isCancelled else { return }
            guard result.page.currentPage == requested || result.page.currentPage == 0 else {
                hasMore = false
                return
            }
            var seen = Set(threads.map(\.id))
            let additions = result.threads.filter { $0.id > 0 && seen.insert($0.id).inserted }.map(summary)
            threads += additions
            currentPage = requested
            hasMore = result.page.hasMore && !additions.isEmpty
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            appendError = (error as? LocalizedError)?.errorDescription ?? "加载更多失败，请重试。"
        }
    }

    private func summary(_ thread: TiebaReadOnlyThread) -> ThreadSummary {
        ThreadSummary(
            id: thread.id, forumName: thread.forumName.isEmpty ? forumName : thread.forumName,
            forumID: thread.forumID, title: thread.title, summary: thread.summary,
            authorName: thread.authorName, avatarURL: nil, replyCount: thread.replyCount,
            agreeCount: 0, createdAt: thread.updatedAt ?? thread.createdAt ?? .now
        )
    }
}

private struct ForumThreadRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let thread: ThreadSummary

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(thread.title)
                .font(.headline)
                .foregroundStyle(palette.primaryText)
                .lineLimit(3)
            if !thread.summary.isEmpty {
                Text(thread.summary)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
            }
            HStack {
                Text(thread.authorName)
                Spacer()
                Label(thread.replyCount.formatted(.number.notation(.compactName)), systemImage: "bubble.right")
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 4)
    }
}
