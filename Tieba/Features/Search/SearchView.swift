import Foundation
import Observation
import SwiftUI

enum SearchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case forum
    case posts

    var id: Self { self }

    var title: String {
        switch self {
        case .forum: "贴吧"
        case .posts: "帖子"
        }
    }
}

/// only_thread=1 is the verified server-side topic filter. Replies use
/// the existing mixed endpoint and are openly filtered by real is_floor data.
enum SearchCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case all, topics, replies
    var id: Self { self }
    var title: String {
        switch self { case .all: "全部"; case .topics: "主题"; case .replies: "回复" }
    }
    func includes(_ item: TiebaSearchResult) -> Bool {
        switch self {
        case .all: true
        case .topics: !item.isComment
        case .replies: item.isComment
        }
    }
    func adjacent(_ direction: HomeSwipeDirection) -> Self? {
        guard let index = Self.allCases.firstIndex(of: self) else { return nil }
        let target = index + (direction == .next ? 1 : -1)
        return Self.allCases.indices.contains(target) ? Self.allCases[target] : nil
    }
}

/// Immutable parameters of one explicit search. Pagination, refresh/retry and
/// navigation all refer to this value, never the mutable text fields.
struct SearchSubmission: Hashable, Codable, Sendable {
    let mode: SearchMode
    let forumName: String
    let query: String
    let category: SearchCategory

    init(mode: SearchMode, forumName: String, query: String, category: SearchCategory = .all) {
        self.mode = mode
        self.forumName = forumName
        self.query = query
        self.category = category
    }

    func postRequest(page: Int) -> TiebaSearchRequest {
        .init(forumName: forumName, query: query, page: page, pageSize: 30, kind: .all, onlyThread: category == .topics)
    }

    var title: String {
        mode == .forum ? "已提交：\(query)" : "已提交：\(forumName)吧 · \(query) · \(category.title)"
    }

    func hasSameScope(as other: Self) -> Bool {
        mode == other.mode && forumName == other.forumName && query == other.query
    }
}

/// Device-local MRU only. Never sends terms or associates them with account IDs.
@MainActor
protocol SearchHistoryStoring {
    func load() -> [SearchSubmission]
    func save(_ history: [SearchSubmission])
}

@MainActor
final class LocalSearchHistoryStore: SearchHistoryStoring {
    private let defaults: UserDefaults?
    private let key = "tieba.local-search-history.v1"
    private var memory: [SearchSubmission] = []
    init(defaults: UserDefaults? = nil) { self.defaults = defaults }
    func load() -> [SearchSubmission] {
        guard let defaults else { return memory }
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SearchSubmission].self, from: data)) ?? []
    }
    func save(_ history: [SearchSubmission]) {
        if let defaults {
            if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
        } else { memory = history }
    }
}

@MainActor
@Observable
final class SearchModel {
    var mode: SearchMode {
        didSet { if oldValue != mode { reset() } }
    }
    var forumName: String
    private(set) var category: SearchCategory = .all
    var query = "" {
        didSet {
            if !Self.normalized(oldValue).isEmpty && Self.normalized(query).isEmpty { reset() }
        }
    }

    private(set) var submitted: SearchSubmission?
    private(set) var forum: TiebaForumInfo?
    private(set) var results: [TiebaSearchResult] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isLoadingMore = false
    private(set) var isRefreshing = false
    private(set) var appendError: String?
    private(set) var refreshError: String?
    private(set) var paginationNotice: String?
    private(set) var currentPage = 0
    private(set) var hasMore = false
    private(set) var history: [SearchSubmission] = []

    /// At most three snapshots for the current submitted scope. No unbounded
    /// cross-keyword result cache; raw IDs track page progress independently.
    private struct CachedCategory {
        let results: [TiebaSearchResult]
        let rawIDs: Set<Int64>
        let state: FeedLoadState
        let currentPage: Int
        let hasMore: Bool
        let appendError: String?
        let refreshError: String?
        let paginationNotice: String?
    }
    @ObservationIgnored private var cachedCategories: [SearchCategory: CachedCategory] = [:]
    @ObservationIgnored private var rawIDs = Set<Int64>()
    private let historyStore: any SearchHistoryStoring
    private let service: any TiebaReadOnlyServing
    @ObservationIgnored private var requestToken = UUID()
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    init(service: any TiebaReadOnlyServing, initialForumName: String? = nil,
         historyStore: (any SearchHistoryStoring)? = nil) {
        let historyStore = historyStore ?? LocalSearchHistoryStore()
        self.service = service
        self.historyStore = historyStore
        let normalizedForumName = Self.normalized(initialForumName ?? "")
        self.forumName = normalizedForumName
        self.mode = normalizedForumName.isEmpty ? .forum : .posts
        var seen = Set<SearchSubmission>()
        history = Array(historyStore.load().filter {
            !$0.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && ($0.mode == .forum || !$0.forumName.isEmpty)
            && seen.insert($0).inserted
        }.prefix(30))
    }

    private var draft: SearchSubmission? {
        let term = Self.normalized(query)
        guard !term.isEmpty else { return nil }
        let scope = mode == .posts ? Self.normalized(forumName) : ""
        guard mode != .posts || !scope.isEmpty else { return nil }
        return .init(mode: mode, forumName: scope, query: term, category: mode == .posts ? category : .all)
    }

    var canSubmit: Bool { draft != nil }
    var draftDiffersFromSubmitted: Bool { submitted != nil && submitted != draft }
    var canSubmitNow: Bool { canSubmit && (state != .loading || draftDiffersFromSubmitted) }

    func submit() async {
        guard let selection = draft else {
            invalidate()
            submitted = nil
            cachedCategories.removeAll()
            resetResults(state: .failed(Self.normalized(query).isEmpty ? "请输入搜索内容。" : "请输入贴吧名称。"))
            return
        }
        query = selection.query
        if selection.mode == .posts { forumName = selection.forumName }
        if submitted?.hasSameScope(as: selection) != true { cachedCategories.removeAll() }
        recordHistory(selection)
        await start(selection, preserve: selection == submitted && (state == .loaded || state == .empty))
    }

    /// Retry and refresh explicitly target the last submitted scope. Editing
    /// draft fields cannot accidentally update a different search.
    func retry() async {
        guard let submitted else { await submit(); return }
        await start(submitted, preserve: state == .loaded || state == .empty)
    }

    func refresh() async {
        guard let submitted, !isRefreshing, state != .loading else { return }
        await start(submitted, preserve: state == .loaded || state == .empty)
    }

    func reset() {
        invalidate()
        submitted = nil
        cachedCategories.removeAll()
        resetResults(state: .idle)
    }

    func selectCategory(_ next: SearchCategory) async {
        guard mode == .posts, next != category else { return }
        category = next
        guard let previous = submitted, previous.mode == .posts else { return }
        if state == .loaded || state == .empty || currentPage > 0 {
            cachedCategories[previous.category] = .init(
                results: results, rawIDs: rawIDs, state: state, currentPage: currentPage,
                hasMore: hasMore, appendError: appendError, refreshError: refreshError,
                paginationNotice: paginationNotice)
        }
        let target = SearchSubmission(mode: previous.mode, forumName: previous.forumName, query: previous.query, category: next)
        if let cached = cachedCategories.removeValue(forKey: next) {
            invalidate()
            submitted = target
            resetResults(state: cached.state)
            results = cached.results
            rawIDs = cached.rawIDs
            currentPage = cached.currentPage
            hasMore = cached.hasMore
            appendError = cached.appendError
            refreshError = cached.refreshError
            paginationNotice = cached.paginationNotice
        } else {
            await start(target, preserve: false)
        }
    }

    private func recordHistory(_ selection: SearchSubmission) {
        history.removeAll { $0 == selection }
        history.insert(selection, at: 0)
        history = Array(history.prefix(30))
        historyStore.save(history)
    }

    /// A history tap restores only draft fields; the user explicitly submits.
    func useHistory(_ entry: SearchSubmission) {
        reset()
        mode = entry.mode
        forumName = entry.forumName
        category = entry.category
        query = entry.query
    }

    func deleteHistory(_ entry: SearchSubmission) {
        history.removeAll { $0 == entry }
        historyStore.save(history)
    }

    func clearHistory() {
        history = []
        historyStore.save([])
    }

    private func invalidate() {
        activeTask?.cancel()
        activeTask = nil
        requestToken = UUID()
    }

    private func start(_ selection: SearchSubmission, preserve: Bool) async {
        invalidate()
        let token = requestToken
        submitted = selection
        if preserve {
            isLoadingMore = false
            isRefreshing = true
            appendError = nil
            refreshError = nil
        } else {
            resetResults(state: .loading)
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.loadInitial(selection, token: token, preserve: preserve)
        }
        activeTask = task
        await task.value
        if requestToken == token { activeTask = nil }
    }

    private func loadInitial(_ selection: SearchSubmission, token: UUID, preserve: Bool) async {
        defer {
            if requestToken == token { isRefreshing = false }
        }
        do {
            switch selection.mode {
            case .forum:
                let response = try await service.fetchForumInfo(.init(forumName: selection.query))
                guard owns(token) else { return }
                forum = response
                state = .loaded
            case .posts:
                let response = try await service.search(selection.postRequest(page: 1))
                guard owns(token) else { return }
                guard response.page.currentPage == 1 || response.page.currentPage == 0 else {
                    recordInitialFailure("服务器返回了不匹配的搜索页，请重试。", preserve: preserve)
                    return
                }
                let raw = Self.uniqueResults(response.results)
                rawIDs = Set(raw.map(\.id))
                results = raw.filter(selection.category.includes)
                currentPage = 1
                hasMore = response.page.hasMore
                paginationNotice = nil
                state = results.isEmpty ? .empty : .loaded
            }
        } catch {
            guard owns(token) else { return }
            let fallback = selection.mode == .forum ? "没有找到这个贴吧。" : "帖子搜索失败，请稍后重试。"
            recordInitialFailure(Self.message(for: error, fallback: fallback), preserve: preserve)
        }
    }

    private func recordInitialFailure(_ message: String, preserve: Bool) {
        if preserve { refreshError = message }
        else { state = .failed(message) }
    }

    func loadMore() async {
        guard let selection = submitted, selection.mode == .posts,
              state == .loaded || state == .empty, hasMore,
              !isLoadingMore, !isRefreshing else { return }

        // Each operation owns its cleanup as well as its result. Even if the
        // initial caller resumes late, it cannot clear the new append handle.
        invalidate()
        let token = requestToken
        let nextPage = currentPage + 1
        isLoadingMore = true
        appendError = nil
        let task = Task { [weak self] in
            guard let self else { return }
            await self.loadNext(selection, page: nextPage, token: token)
        }
        activeTask = task
        await task.value
        if requestToken == token { activeTask = nil }
    }

    private func loadNext(_ selection: SearchSubmission, page: Int, token: UUID) async {
        defer { if requestToken == token { isLoadingMore = false } }
        do {
            let response = try await service.search(selection.postRequest(page: page))
            guard owns(token) else { return }
            guard response.page.currentPage == page || response.page.currentPage == 0 else {
                appendError = "服务器返回了不匹配的搜索页，请重试。"
                return
            }
            let rawAdded = response.results.filter { $0.id > 0 && rawIDs.insert($0.id).inserted }
            results += rawAdded.filter(selection.category.includes)
            currentPage = page
            hasMore = response.page.hasMore && !rawAdded.isEmpty
            paginationNotice = response.page.hasMore && rawAdded.isEmpty ? "本页没有新增原始结果，已暂停分页。可刷新后重试。" : nil
            state = results.isEmpty ? .empty : .loaded
        } catch {
            guard owns(token) else { return }
            appendError = Self.message(for: error, fallback: "加载更多失败，请稍后重试。")
        }
    }

    func threadSummary(for result: TiebaSearchResult) -> ThreadSummary {
        let title = result.title.isEmpty ? result.text : result.title
        let summary = result.title.isEmpty ? "" : result.text
        return ThreadSummary(
            id: result.threadID,
            forumName: result.forumName.isEmpty ? (submitted?.forumName ?? "") : result.forumName,
            title: title.isEmpty ? "未命名主题" : title,
            summary: summary,
            authorName: result.authorName.isEmpty ? "匿名用户" : result.authorName,
            avatarURL: nil,
            replyCount: 0,
            agreeCount: 0,
            createdAt: result.createdAt ?? .now
        )
    }

    private func owns(_ token: UUID) -> Bool {
        requestToken == token && !Task.isCancelled
    }

    private func resetResults(state: FeedLoadState) {
        forum = nil
        results = []
        rawIDs = []
        self.state = state
        isLoadingMore = false
        isRefreshing = false
        appendError = nil
        refreshError = nil
        paginationNotice = nil
        currentPage = 0
        hasMore = false
    }

    private static func uniqueResults(_ results: [TiebaSearchResult]) -> [TiebaSearchResult] {
        var seen = Set<Int64>()
        return results.filter { $0.id > 0 && seen.insert($0.id).inserted }
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func message(for error: Error, fallback: String) -> String {
        if let error = error as? TiebaReadOnlyClientError, error == .emptyContent { return fallback }
        return (error as? LocalizedError)?.errorDescription ?? fallback
    }
}

@MainActor
struct SearchView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: SearchModel
    @FocusState private var focusedField: SearchField?
    @State private var focusedInitially = false
    @State private var confirmClearHistory = false
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        service: any TiebaReadOnlyServing,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil,
        initialForumName: String? = nil
    ) {
        #if DEBUG
        let historyStore = ProcessInfo.processInfo.arguments.contains("-ui-testing-fixtures")
            ? LocalSearchHistoryStore() : LocalSearchHistoryStore(defaults: .standard)
        #else
        let historyStore = LocalSearchHistoryStore(defaults: .standard)
        #endif
        _model = State(initialValue: SearchModel(service: service, initialForumName: initialForumName, historyStore: historyStore))
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
    }

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            Picker("搜索范围", selection: $model.mode) {
                ForEach(SearchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("search-kind")
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 8)

            if model.mode == .posts {
                HStack(spacing: 10) {
                    Image(systemName: "building.2")
                        .foregroundStyle(theme.palette.secondaryText)
                    TextField("输入贴吧名称", text: $model.forumName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("search-forum-name")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(theme.palette.surface, in: .rect(cornerRadius: 14))
                .padding(.horizontal)
                .padding(.bottom, 8)
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.palette.secondaryText)
                TextField(
                    model.mode == .forum ? "输入贴吧名称" : "输入帖子关键词",
                    text: $model.query
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focusedField, equals: .query)
                .accessibilityIdentifier("search-query")
                .onSubmit {
                    if model.canSubmitNow { focusedField = nil; Task { await model.submit() } }
                }

                if !model.query.isEmpty {
                    Button("清除", systemImage: "xmark.circle.fill") {
                        model.query = ""
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(theme.palette.tertiaryText)
                    .accessibilityIdentifier("search-clear-query")
                }

                Button("搜索", systemImage: "arrow.right") {
                    focusedField = nil
                    Task { await model.submit() }
                }
                .labelStyle(.iconOnly)
                .disabled(!model.canSubmitNow)
                .accessibilityIdentifier("search-submit")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(theme.palette.surface, in: .rect(cornerRadius: 14))
            .padding(.horizontal)
            .padding(.bottom, 8)

            if model.draftDiffersFromSubmitted, let submitted = model.submitted {
                VStack(alignment: .leading, spacing: 4) {
                    Text(submitted.title).font(.caption.weight(.medium))
                    Text("输入已更改，提交后搜索新内容。").font(.caption)
                }
                .foregroundStyle(theme.palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal).padding(.bottom, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("search-submitted-context")
            }
            if model.mode == .posts {
                Picker("帖子类型", selection: Binding(get: { model.category }, set: { category in
                    Task { await model.selectCategory(category) }
                })) {
                    ForEach(SearchCategory.allCases) { category in Text(category.title).tag(category) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("search-post-category")
                .padding(.horizontal).padding(.bottom, 8)
                if model.category == .replies {
                    Text("本机仅筛选已加载的真实回复，可继续加载更多。")
                        .font(.caption).foregroundStyle(theme.palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal).padding(.bottom, 6)
                        .accessibilityIdentifier("search-local-reply-filter")
                }
            }
            content
                .contentShape(Rectangle())
                .gesture(HomeChannelPanGesture(enabled: model.mode == .posts && model.submitted != nil) { direction in
                    guard let next = model.category.adjacent(direction) else { return }
                    Task { await model.selectCategory(next) }
                })
        }
        .background(theme.palette.pageBackground.ignoresSafeArea())
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-view")
        .task {
            guard !focusedInitially else { return }
            focusedInitially = true
            focusedField = .query
        }
        .onChange(of: model.mode) { _, _ in focusedField = .query }
        .confirmationDialog("清空本机搜索历史？", isPresented: $confirmClearHistory) {
            Button("清空搜索历史", role: .destructive) { model.clearHistory() }
            Button("取消", role: .cancel) {}
        }
    }

    private enum SearchField {
        case query
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            if model.history.isEmpty {
                ContentUnavailableView(
                    model.mode == .forum ? "搜索贴吧" : "搜索帖子",
                    systemImage: "magnifyingglass",
                    description: Text(model.mode == .forum ? "输入贴吧名称后开始搜索。" : "输入贴吧名称和关键词后开始搜索。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { historyContent }
        case .loading:
            ProgressView().accessibilityLabel("正在搜索")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("搜索失败", systemImage: "magnifyingglass.circle")
            } description: {
                Text(message)
            } actions: {
                Button("重试") {
                    Task { await model.retry() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.submitted == nil && !model.canSubmit)
            }
        case .empty:
            VStack {
                ContentUnavailableView(
                    model.submitted?.category == .replies ? "已加载结果暂无匹配回复" : (model.hasMore ? "当前页没有相关内容" : "没有找到相关内容"),
                    systemImage: "text.page.badge.magnifyingglass",
                    description: Text(model.hasMore ? "可以继续加载，或重新搜索。" : (model.submitted?.category == .replies ? "这是本机筛选结果，不表示服务器不存在相关回复。" : "换个关键词或确认贴吧名称后再试。"))
                )
                searchStatus
                paginationControls
                if model.submitted != nil && !model.isLoadingMore && !model.isRefreshing {
                    Button("刷新结果") { Task { await model.refresh() } }
                }
            }
        case .loaded:
            if model.submitted?.mode == .forum {
                forumResult
            } else {
                postResults
            }
        }
    }

    private var historyContent: some View {
        List {
            Section {
                ForEach(model.history, id: \.self) { entry in
                    HStack {
                        Button {
                            model.useHistory(entry)
                            focusedField = .query
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.query).foregroundStyle(theme.palette.primaryText)
                                Text(entry.mode == .forum ? "贴吧" : "\(entry.forumName)吧 · \(entry.category.title)")
                                    .font(.caption).foregroundStyle(theme.palette.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search-history-entry-\(entry.query)")
                        Button("删除", systemImage: "xmark") { model.deleteHistory(entry) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                            .accessibilityLabel("删除搜索历史 \(entry.query)")
                            .accessibilityIdentifier("search-history-delete-\(entry.query)")
                    }
                }
            } header: {
                HStack {
                    Text("本机搜索历史")
                    Spacer()
                    Button("清空") { confirmClearHistory = true }
                        .accessibilityIdentifier("search-history-clear")
                }
            } footer: {
                Text("仅保存在此设备，不同步账户。选择历史只回填搜索参数，不自动发送请求。")
            }
        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-history-list")
    }

    @ViewBuilder
    private var forumResult: some View {
        if let forum = model.forum {
            List {
                searchStatus
                Section("贴吧结果") {
                    NavigationLink {
                        ForumThreadsView(
                            forum: recommendedForum(from: forum),
                            model: ForumThreadsModel(forumName: forum.name, service: detailService),
                            library: library,
                            detailService: detailService,
                            loginModel: loginModel,
                            favoritesModel: favoritesModel,
                            accountGeneration: accountGeneration
                        )
                    } label: {
                        ForumSearchResultRow(forum: forum)
                    }
                    .accessibilityIdentifier("search-forum-result-\(forum.id)")
                }
            }
            .listStyle(.plain)
            .readingListAppearance(theme)
            .refreshable { await model.refresh() }
        }
    }

    private var postResults: some View {
        List {
            searchStatus
            Section {
                ForEach(model.results) { result in
                    if result.threadID > 0 {
                        NavigationLink {
                            NativeThreadDetailView(
                                thread: model.threadSummary(for: result),
                                library: library,
                                service: detailService,
                                loginModel: loginModel,
                                favoritesModel: favoritesModel,
                                accountGeneration: accountGeneration
                            )
                        } label: {
                            SearchResultRow(result: result)
                        }
                        .accessibilityIdentifier("search-result-\(result.id)")
                    } else {
                        SearchResultRow(result: result)
                            .accessibilityIdentifier("search-result-\(result.id)")
                    }
                }
            } header: {
                Text("搜索结果")
            } footer: {
                Text("共 \(model.results.count) 条已加载结果")
            }

            paginationControls

        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-results")
        .refreshable { await model.refresh() }
    }

    @ViewBuilder private var searchStatus: some View {
        if let error = model.refreshError {
            Button("刷新失败：\(error)，重试") { Task { await model.retry() } }
                .accessibilityIdentifier("search-refresh-retry")
        }
    }

    @ViewBuilder private var paginationControls: some View {
        if model.isLoadingMore {
            ProgressView().accessibilityLabel("正在加载更多")
        } else if let appendError = model.appendError {
            Button("加载更多失败：\(appendError)，重试") { Task { await model.loadMore() } }
                .accessibilityIdentifier("search-load-more-retry")
                .disabled(model.isRefreshing)
        } else if model.hasMore {
            Button("加载更多") { Task { await model.loadMore() } }
                .accessibilityIdentifier("search-load-more")
                .disabled(model.isRefreshing)
        } else if let notice = model.paginationNotice {
            Text(notice).font(.footnote).foregroundStyle(theme.palette.secondaryText)
        }
    }

    private func recommendedForum(from forum: TiebaForumInfo) -> TiebaRecommendedForum {
        TiebaRecommendedForum(
            id: forum.id,
            name: forum.name,
            avatarURL: forum.avatarURL,
            slogan: forum.slogan,
            memberCount: forum.memberCount,
            postCount: forum.postCount,
            sectionTitle: "搜索结果"
        )
    }
}

private struct ForumSearchResultRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let forum: TiebaForumInfo

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: forum.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(11)
                    .foregroundStyle(palette.tertiaryText)
            }
            .frame(width: 52, height: 52)
            .background(palette.surface, in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 5) {
                Text(forum.name + "吧")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                if !forum.slogan.isEmpty {
                    Text(forum.slogan)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                }
                Text("\(forum.memberCount.formatted(.number.notation(.compactName))) 人关注 · \(forum.threadCount.formatted(.number.notation(.compactName))) 个主题")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SearchResultRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let result: TiebaSearchResult

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(result.forumName.isEmpty ? "贴吧" : result.forumName + "吧")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text(result.isComment ? "回复" : "主题")
                    .font(.caption)
                    .foregroundStyle(palette.accent)
                Spacer()
                if let createdAt = result.createdAt {
                    Text(createdAt, style: .relative)
                        .font(.caption)
                        .foregroundStyle(palette.tertiaryText)
                }
            }

            Text(result.title.isEmpty ? result.text : result.title)
                .font(.headline)
                .foregroundStyle(palette.primaryText)
                .lineLimit(3)

            if !result.text.isEmpty, result.text != result.title {
                Text(result.text)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(3)
            }

            if !result.authorName.isEmpty {
                Text(result.authorName)
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
