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
                    .disabled(model.state == .loading || model.isRefreshing)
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
                if let refreshError = model.refreshError {
                    Section {
                        ForumThreadsRefreshFailureView(
                            message: refreshError,
                            isRetrying: model.isRefreshing,
                            onRetry: { Task { await model.reload() } }
                        )
                    }
                }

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
    private var requestGeneration = 0
    private(set) var isRefreshing = false
    private(set) var refreshError: String?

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
        guard !isRefreshing else { return }
        requestGeneration &+= 1
        let generation = requestGeneration
        isRefreshing = true
        defer {
            if requestGeneration == generation {
                isRefreshing = false
            }
        }
        state = threads.isEmpty ? .loading : .loaded
        do {
            let result = try await service.fetchThreads(.init(forumName: forumName, page: 1, pageSize: 30))
            guard requestGeneration == generation else { return }
            threads = result.threads.map { thread in
                ThreadSummary(
                    id: thread.id,
                    forumName: thread.forumName.isEmpty ? forumName : thread.forumName,
                    forumID: thread.forumID,
                    title: thread.title,
                    summary: thread.summary,
                    authorName: thread.authorName,
                    avatarURL: nil,
                    replyCount: thread.replyCount,
                    agreeCount: 0,
                    createdAt: thread.updatedAt ?? thread.createdAt ?? .now
                )
            }
            state = threads.isEmpty ? .empty : .loaded
            refreshError = nil
        } catch {
            guard requestGeneration == generation else { return }
            if threads.isEmpty {
                let message = (error as? LocalizedError)?.errorDescription ?? "帖子加载失败，请稍后重试。"
                state = .failed(message)
            } else {
                refreshError = (error as? LocalizedError)?.errorDescription ?? "刷新帖子失败，请稍后重试。"
                state = .loaded
            }
        }
    }
}

private struct ForumThreadsRefreshFailureView: View {
    let message: String
    let isRetrying: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("刷新失败", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(isRetrying ? "正在重试…" : "重试", action: onRetry)
                .buttonStyle(.bordered)
                .disabled(isRetrying)
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("forum-threads-refresh-error")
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
