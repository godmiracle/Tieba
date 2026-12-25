import SwiftUI
import Observation

@MainActor
struct ForumThreadsView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.localFilterStore) private var localFilterStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private enum ForumTab: Hashable { case latest, featured }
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
        VStack(spacing: 0) {
            categoryToolbar
            Divider()
            TabView(selection: tabSelection) {
                ZStack {
                    content(for: .latestReply)
                        .opacity(model.latestCategory == .latestReply ? 1 : 0)
                        .accessibilityHidden(model.latestCategory != .latestReply || model.category == .featured)
                        .allowsHitTesting(model.category == .latestReply)
                    content(for: .latestPublished)
                        .opacity(model.latestCategory == .latestPublished ? 1 : 0)
                        .accessibilityHidden(model.latestCategory != .latestPublished || model.category == .featured)
                        .allowsHitTesting(model.category == .latestPublished)
                }
                .tag(ForumTab.latest)
                content(for: .featured)
                    .accessibilityHidden(model.category != .featured)
                    .allowsHitTesting(model.category == .featured)
                    .tag(ForumTab.featured)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .accessibilityIdentifier("forum-category-pages")
        }
            .safeAreaInset(edge: .top, spacing: 0) { LocalFilterFeedback() }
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
                        let selected = model.category
                        Task { await model.reload(for: selected) }
                    }
                    .disabled(model.state == .loading || model.isRefreshing)
                }
            }
            .task { await model.loadIfNeeded() }
            .onDisappear { model.cancelLoading() }
    }

    private var tabSelection: Binding<ForumTab> {
        Binding {
            model.category == .featured ? .featured : .latest
        } set: { tab in
            select(tab == .featured ? .featured : model.latestCategory)
        }
    }

    private func select(_ category: TiebaForumThreadCategory) {
        guard model.activate(category) else { return }
        Task { await model.loadIfNeeded(for: category) }
    }

    private var categoryToolbar: some View {
        let picker = Picker("帖子分类", selection: tabSelection) {
            Text("最新").tag(ForumTab.latest)
            Text("精华").tag(ForumTab.featured)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("forum-category-picker")

        let sort = sortingMenu
            .opacity(model.category == .featured ? 0 : 1)
            .accessibilityHidden(model.category == .featured)
            .allowsHitTesting(model.category != .featured)

        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    picker
                    if model.category != .featured { sort }
                }
            } else {
                HStack(spacing: 12) { picker; sort }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(theme.palette.pageBackground)
    }

    private var sortingMenu: some View {
        Menu {
            ForEach([TiebaForumThreadCategory.latestReply, .latestPublished], id: \.self) { category in
                Button {
                    select(category)
                } label: {
                    if model.latestCategory == category {
                        Label(category.title, systemImage: "checkmark")
                    } else {
                        Text(category.title)
                    }
                }
                .accessibilityIdentifier("forum-sort-\(category.rawValue)")
            }
        } label: {
            Label(model.latestCategory.title, systemImage: "arrow.up.arrow.down")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("forum-sort-menu")
        .accessibilityLabel("排序：\(model.latestCategory.title)")
    }

    @ViewBuilder
    private func content(for category: TiebaForumThreadCategory) -> some View {
        let listing = model.listing(for: category)
        switch listing.state {
        case .idle, .loading where listing.threads.isEmpty:
            ProgressView("正在加载帖子")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where listing.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载帖子", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload(for: category) } }
            }
        case .empty:
            ContentUnavailableView {
                Label(category == .featured ? "暂无精华帖" : "暂无帖子", systemImage: "text.page")
            } description: {
                Text("稍后再试。")
            } actions: {
                Button("刷新") { Task { await model.reload(for: category) } }
            }
        default:
            let visible = localFilterStore.visibleThreads(listing.threads)
            List {
                if visible.count < listing.threads.count {
                    LocalFilteredRowsNotice(hiddenCount: listing.threads.count - visible.count, allHidden: visible.isEmpty)
                }
                ForEach(visible) { thread in
                    ThreadListMediaCard(thread: thread) {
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
                            ForumThreadRow(thread: thread, category: category)
                        }
                        .accessibilityIdentifier("forum-thread-row-\(thread.id)")
                        .contextMenu { LocalFilterThreadMenu(thread: thread, origin: .forum) }
                    }
                }
                if listing.isLoadingMore || listing.isRefreshing {
                    ProgressView().accessibilityLabel(listing.isLoadingMore ? "加载更多帖子" : "正在刷新")
                } else if let error = listing.appendError {
                    Text(error).foregroundStyle(theme.palette.secondaryText)
                    Button("重试加载更多") { Task { await model.loadMore(for: category) } }
                        .accessibilityIdentifier("forum-threads-more")
                } else if let error = listing.refreshError {
                    Text(error).foregroundStyle(theme.palette.secondaryText)
                    Button("重试刷新") { Task { await model.reload(for: category) } }
                } else if listing.hasMore {
                    Button("加载更多帖子") { Task { await model.loadMore(for: category) } }
                        .accessibilityIdentifier("forum-threads-more")
                }
            }
            .listStyle(.plain)
            .readingListAppearance(theme)
            .refreshable { await model.reload(for: category) }
            .accessibilityIdentifier("forum-thread-list-\(category.rawValue)")
        }
    }
}

@MainActor
@Observable
final class ForumThreadsModel {
    struct Listing {
        var threads: [ThreadSummary] = []
        var state: FeedLoadState = .idle
        var hasMore = false
        var currentPage = 0
        var isLoadingMore = false
        var isRefreshing = false
        var appendError: String?
        var refreshError: String?
    }

    private let forumName: String
    private let service: any TiebaReadOnlyServing
    private var listings: [TiebaForumThreadCategory: Listing] = [:]
    private(set) var category: TiebaForumThreadCategory = .latestReply
    private(set) var latestCategory: TiebaForumThreadCategory = .latestReply
    private var generation = UUID()
    private var requestTask: Task<Void, Never>?

    init(forumName: String, service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) {
        self.forumName = forumName
        self.service = service
    }

    func listing(for category: TiebaForumThreadCategory) -> Listing { listings[category] ?? .init() }
    private var current: Listing { listing(for: category) }
    var threads: [ThreadSummary] { current.threads }
    var state: FeedLoadState { current.state }
    var hasMore: Bool { current.hasMore }
    var currentPage: Int { current.currentPage }
    var isLoadingMore: Bool { current.isLoadingMore }
    var isRefreshing: Bool { current.isRefreshing }
    var appendError: String? { current.appendError }
    var refreshError: String? { current.refreshError }

    /// Synchronously select, cancel the old request, and retain each mode's
    /// own successful pages/errors. UI-triggered Tasks cannot select out of order.
    @discardableResult
    func activate(_ newCategory: TiebaForumThreadCategory) -> Bool {
        guard category != newCategory else { return false }
        invalidateRequest()
        category = newCategory
        if newCategory != .featured { latestCategory = newCategory }
        return true
    }

    func loadIfNeeded(for requestedCategory: TiebaForumThreadCategory? = nil) async {
        let requestedCategory = requestedCategory ?? category
        guard requestedCategory == category, current.state == .idle else { return }
        await reload(for: requestedCategory)
    }

    func reload(for requestedCategory: TiebaForumThreadCategory? = nil) async {
        let requestedCategory = requestedCategory ?? category
        guard requestedCategory == category, !Task.isCancelled else { return }
        invalidateRequest()
        let token = generation
        var listing = current
        listing.state = listing.threads.isEmpty ? .loading : .loaded
        listing.isRefreshing = true
        listing.appendError = nil
        listing.refreshError = nil
        listings[requestedCategory] = listing
        await performRequest(category: requestedCategory, page: 1, token: token)
    }

    func loadMore(for requestedCategory: TiebaForumThreadCategory? = nil) async {
        let requestedCategory = requestedCategory ?? category
        guard requestedCategory == category, current.state == .loaded, current.hasMore,
              !current.isLoadingMore, !current.isRefreshing,
              current.refreshError == nil, !Task.isCancelled else { return }
        let requestedPage = current.currentPage + 1
        generation = UUID()
        let token = generation
        listings[requestedCategory, default: .init()].isLoadingMore = true
        listings[requestedCategory, default: .init()].appendError = nil
        await performRequest(category: requestedCategory, page: requestedPage, token: token)
    }

    func cancelLoading() { invalidateRequest() }

    private func invalidateRequest() {
        generation = UUID()
        requestTask?.cancel()
        requestTask = nil
        if var previous = listings[category] {
            previous.isLoadingMore = false
            previous.isRefreshing = false
            if previous.state == .loading && previous.threads.isEmpty { previous.state = .idle }
            listings[category] = previous
        }
    }

    private func performRequest(category requestedCategory: TiebaForumThreadCategory, page: Int, token: UUID) async {
        let task = Task { [weak self] in
            guard let self else { return }
            await self.fetchPage(category: requestedCategory, page: page, token: token)
        }
        requestTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func fetchPage(category requestedCategory: TiebaForumThreadCategory, page: Int, token: UUID) async {
        defer {
            if ownsRequest(category: requestedCategory, token: token) {
                requestTask = nil
                listings[requestedCategory, default: .init()].isLoadingMore = false
                listings[requestedCategory, default: .init()].isRefreshing = false
                if listings[requestedCategory]?.state == .loading {
                    listings[requestedCategory, default: .init()].state = .idle
                }
            }
        }
        do {
            let result = try await service.fetchThreads(.init(forumName: forumName, page: page, pageSize: 30, category: requestedCategory))
            guard ownsRequest(category: requestedCategory, token: token), !Task.isCancelled else { return }
            let validRows = result.threads.filter { $0.id > 0 }
            // An unexpected non-featured response must not be presented as
            // 精华. Keep the last good page and expose a retry, never locally fake it.
            if requestedCategory == .featured && validRows.contains(where: { !$0.isGood }) {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            guard result.page.currentPage == page || result.page.currentPage == 0 else {
                if page > 1 {
                    listings[requestedCategory, default: .init()].hasMore = false
                    return
                }
                throw TiebaReadOnlyClientError.invalidResponse
            }
            var listing = self.listing(for: requestedCategory)
            var seen = Set(page == 1 ? [] : listing.threads.map(\.id))
            let additions = validRows.filter { seen.insert($0.id).inserted }.map(summary)
            if page == 1 { listing.threads = additions } else { listing.threads += additions }
            listing.currentPage = page
            listing.hasMore = result.page.hasMore && !additions.isEmpty
            listing.state = listing.threads.isEmpty ? .empty : .loaded
            listings[requestedCategory] = listing
        } catch {
            guard ownsRequest(category: requestedCategory, token: token), !Task.isCancelled else { return }
            var listing = self.listing(for: requestedCategory)
            let message = (error as? LocalizedError)?.errorDescription
                ?? (page == 1 ? "帖子加载失败，请稍后重试。" : "加载更多失败，请重试。")
            if page > 1 { listing.appendError = message }
            else if listing.threads.isEmpty { listing.state = .failed(message) }
            else { listing.state = .loaded; listing.refreshError = message }
            listings[requestedCategory] = listing
        }
    }

    private func ownsRequest(category requestedCategory: TiebaForumThreadCategory, token: UUID) -> Bool {
        category == requestedCategory && generation == token
    }

    private func summary(_ thread: TiebaReadOnlyThread) -> ThreadSummary {
        ThreadSummary(
            id: thread.id, forumName: thread.forumName.isEmpty ? forumName : thread.forumName,
            forumID: thread.forumID, title: thread.title, summary: thread.summary,
            authorName: thread.authorName, authorID: thread.authorID,
            avatarURL: nil, replyCount: thread.replyCount,
            agreeCount: 0, createdAt: thread.createdAt, updatedAt: thread.updatedAt, listMedia: thread.listMedia
        )
    }
}

private struct ForumThreadRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let thread: ThreadSummary
    let category: TiebaForumThreadCategory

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
                TiebaTimestampText(date: category == .latestReply ? thread.updatedAt : thread.createdAt,
                                   kind: category == .latestReply ? .latestReply : .publication)
                Label(thread.replyCount.formatted(.number.notation(.compactName)), systemImage: "bubble.right")
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 4)
    }
}
