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
        case .topics: item.classificationKnown && !item.isComment
        case .replies: item.classificationKnown && item.isComment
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
        mode == .forum ? "已提交：\(query)" : "已提交：\(forumName.isEmpty ? "本机历史" : SearchPresentation.forumTitle(forumName)) · \(query) · \(category.title)"
    }

    func hasSameScope(as other: Self) -> Bool {
        mode == other.mode && forumName == other.forumName && query == other.query
    }
}

/// Reference-inspired search presentation; only locally known data and the
/// existing exact-forum lookup are promoted to native results.
enum SearchPresentation {
    static let officialSearch = URL(string: "https://tieba.baidu.com/mo/q/searchpage?page=index")!

    static func forumName(_ input: String, knownNames: [String] = []) -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = knownNames.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            return known
        }
        // User-entered display names often contain the conventional suffix.
        // An actual saved canonical name always takes precedence.
        if value.count > 1, value.hasSuffix("吧") {
            let bare = String(value.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            return knownNames.first(where: { $0.caseInsensitiveCompare(bare) == .orderedSame }) ?? bare
        }
        return value
    }

    static func forumTitle(_ name: String) -> String {
        name.hasSuffix("吧") ? name : name + "吧"
    }

    static func plainText(_ source: String) -> String {
        // Remove only recognized search highlighting markup, not arbitrary
        // angle-bracket text (for example Swift generic syntax).
        var value = source.replacingOccurrences(
            of: "(?i)</?(?:em|strong|b|font|span)(?:\\s+[^>]*?)?>", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        for (entity, literal) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            value = value.replacingOccurrences(of: entity, with: literal)
        }
        return value
    }

    static func highlighted(_ source: String, keyword: String, color: Color) -> AttributedString {
        let text = plainText(source)
        guard !keyword.isEmpty else { return AttributedString(text) }
        var result = AttributedString()
        var start = text.startIndex
        while start < text.endIndex,
              let match = text.range(of: keyword, options: [.caseInsensitive, .diacriticInsensitive],
                                     range: start..<text.endIndex) {
            guard match.lowerBound < match.upperBound else { break }
            result += AttributedString(String(text[start..<match.lowerBound]))
            var emphasis = AttributedString(String(text[match]))
            emphasis.foregroundColor = color
            result += emphasis
            start = match.upperBound
        }
        result += AttributedString(String(text[start...]))
        return result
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
    private(set) var localThreads: [ThreadSummary] = []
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
    private let initialScopeName: String
    private let localRecords: () -> [LocalBrowsingRecord]
    @ObservationIgnored private var requestToken = UUID()
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    init(service: any TiebaReadOnlyServing, initialForumName: String? = nil,
         historyStore: (any SearchHistoryStoring)? = nil,
         localRecords: @escaping () -> [LocalBrowsingRecord] = { [] }) {
        let historyStore = historyStore ?? LocalSearchHistoryStore()
        self.service = service
        self.historyStore = historyStore
        self.localRecords = localRecords
        let normalizedForumName = Self.normalized(initialForumName ?? "")
        self.initialScopeName = normalizedForumName
        self.forumName = normalizedForumName
        self.mode = normalizedForumName.isEmpty ? .forum : .posts
        var seen = Set<SearchSubmission>()
        history = Array(historyStore.load().filter {
            !$0.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && seen.insert($0).inserted
        }.prefix(30))
    }

    private var draft: SearchSubmission? {
        let term = Self.normalized(query)
        guard !term.isEmpty else { return nil }
        let scope = mode == .posts ? SearchPresentation.forumName(forumName, knownNames: knownForumNames) : ""
        return .init(mode: mode, forumName: scope, query: term, category: mode == .posts && !scope.isEmpty ? category : .all)
    }

    private var knownForumNames: [String] {
        [initialScopeName] + localRecords().map(\.snapshot.forumName) + history.filter { $0.mode == .posts }.map(\.forumName)
    }

    var localForumMatches: [String] {
        let term = SearchPresentation.forumName(query, knownNames: knownForumNames)
        guard mode == .forum, !term.isEmpty else { return [] }
        var seen = Set<String>()
        return Array(knownForumNames.filter {
            !$0.isEmpty && $0.localizedStandardContains(term) && seen.insert($0.lowercased()).inserted
        }.prefix(6))
    }

    var isLocalGlobalSearch: Bool { submitted?.mode == .posts && submitted?.forumName.isEmpty == true }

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
        // Preserve the user's draft label; the immutable submission contains canonical scope.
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
        guard mode == .posts, !forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              submitted?.forumName.isEmpty != true, next != category else { return }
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
                let canonical = SearchPresentation.forumName(selection.query, knownNames: knownForumNames)
                let response = try await service.fetchForumInfo(.init(forumName: canonical))
                guard owns(token) else { return }
                guard response.id > 0, !response.name.isEmpty else {
                    recordInitialFailure("未能确认贴吧名称，请重试。", preserve: preserve)
                    return
                }
                forum = response
                state = .loaded
            case .posts:
                if selection.forumName.isEmpty {
                    // The available service has a proven in-forum search contract,
                    // not a global one. Search the device's history without a request.
                    var seen = Set<Int64>()
                    localThreads = localRecords().map(\.snapshot.threadSummary).filter {
                        $0.id > 0 && [$0.title, $0.summary, $0.forumName, $0.authorName]
                            .contains { $0.localizedStandardContains(selection.query) } && seen.insert($0.id).inserted
                    }
                    currentPage = 1
                    hasMore = false
                    state = .loaded
                    return
                }
                let response = try await service.search(selection.postRequest(page: 1))
                guard owns(token) else { return }
                guard response.page.currentPage == 1 || response.page.currentPage == 0 else {
                    recordInitialFailure("服务器返回了不匹配的搜索页，请重试。", preserve: preserve)
                    return
                }
                let raw = Self.uniqueResults(response.results)
                if !response.results.isEmpty && raw.isEmpty {
                    recordInitialFailure("搜索结果缺少有效标识，暂不能打开。", preserve: preserve)
                    return
                }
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
        let title = SearchPresentation.plainText(result.title.isEmpty ? result.text : result.title)
        let summary = result.title.isEmpty ? "" : SearchPresentation.plainText(result.text)
        return ThreadSummary(
            id: result.threadID,
            forumName: result.forumName.isEmpty ? (submitted?.forumName ?? "") : result.forumName,
            title: title.isEmpty ? "未命名主题" : title,
            summary: summary,
            authorName: result.authorName.isEmpty ? "匿名用户" : result.authorName,
            avatarURL: nil,
            replyCount: 0,
            agreeCount: nil,
            createdAt: result.classificationKnown && !result.isComment ? result.createdAt : nil
        )
    }

    private func owns(_ token: UUID) -> Bool {
        requestToken == token && !Task.isCancelled
    }

    private func resetResults(state: FeedLoadState) {
        forum = nil
        results = []
        localThreads = []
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
    @Environment(\.localFilterStore) private var localFilterStore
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
        _model = State(initialValue: SearchModel(service: service, initialForumName: initialForumName, historyStore: historyStore,
            localRecords: { library.browsingRecords }))
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
    }

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.palette.secondaryText)
                TextField(
                    model.mode == .forum ? "搜索贴吧名称" : "搜索帖子或回复",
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
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(theme.palette.tertiaryText)
                    .accessibilityIdentifier("search-clear-query")
                }

                Button("搜索", systemImage: "arrow.right") {
                    focusedField = nil
                    Task { await model.submit() }
                }
                .labelStyle(.titleOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!model.canSubmitNow)
                .accessibilityIdentifier("search-submit")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(theme.palette.surface, in: .rect(cornerRadius: 14))
            .padding(.horizontal)
            .padding(.vertical, 6)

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
                    TextField("指定贴吧（留空搜索本机历史）", text: $model.forumName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("search-forum-name")
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(theme.palette.surface, in: .rect(cornerRadius: 14))
                .padding(.horizontal)
                .padding(.bottom, 8)
            }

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
            if model.mode == .posts && !model.forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !model.isLocalGlobalSearch {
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
            Divider()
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
            if !model.localForumMatches.isEmpty {
                List {
                    localForumSuggestions
                    officialSearchLink
                }
                .listStyle(.plain)
                .readingListAppearance(theme)
            } else if model.history.isEmpty {
                ContentUnavailableView(
                    model.mode == .forum ? "搜索贴吧" : "搜索帖子",
                    systemImage: "magnifyingglass",
                    description: Text(model.mode == .forum ? "输入贴吧名称（可带吧字）后开始搜索。" : "指定贴吧可搜索吧内帖子；留空仅检索本机已浏览记录。")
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
                officialSearchLink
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
                officialSearchLink
                if model.submitted != nil && !model.isLoadingMore && !model.isRefreshing {
                    Button("刷新结果") { Task { await model.refresh() } }
                }
            }
        case .loaded:
            if model.submitted?.mode == .forum {
                forumResult
            } else if model.isLocalGlobalSearch {
                localPostResults
            } else {
                postResults
            }
        }
    }

    private var officialSearchLink: some View {
        Link(destination: SearchPresentation.officialSearch) {
            Label("在百度贴吧官网搜索", systemImage: "safari")
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("search-official-web")
    }

    @ViewBuilder private var localForumSuggestions: some View {
        Section("本机记录中的贴吧") {
            ForEach(model.localForumMatches, id: \.self) { name in
                Button {
                    model.query = name
                    focusedField = nil
                    Task { await model.submit() }
                } label: {
                    Label(SearchPresentation.forumTitle(name), systemImage: "clock")
                }
                .accessibilityIdentifier("search-local-forum-\(name)")
            }
        }
    }

    private var localPostResults: some View {
        List {
            Section("本机历史 · 并非全站服务器搜索") {
                if localFilterStore.visibleThreads(model.localThreads).isEmpty {
                    Text("本机没有匹配的已浏览帖子。").foregroundStyle(theme.palette.secondaryText)
                }
                ForEach(localFilterStore.visibleThreads(model.localThreads)) { thread in
                    NavigationLink {
                        NativeThreadDetailView(thread: thread, library: library, service: detailService,
                            loginModel: loginModel, favoritesModel: favoritesModel, accountGeneration: accountGeneration)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(SearchPresentation.forumTitle(thread.forumName)).font(.caption).foregroundStyle(theme.palette.secondaryText)
                            Text(SearchPresentation.highlighted(thread.title, keyword: model.submitted?.query ?? "", color: theme.palette.accent))
                                .font(.headline)
                            if !thread.summary.isEmpty { Text(thread.summary).font(.subheadline).lineLimit(3) }
                        }
                    }
                    .accessibilityIdentifier("search-local-thread-\(thread.id)")
                }
            }
            Section("全站搜索") {
                Text("当前原生接口只确认支持吧内帖子搜索。可指定贴吧，或在官网查找全部内容。")
                    .font(.footnote).foregroundStyle(theme.palette.secondaryText)
                officialSearchLink
            }
        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .accessibilityIdentifier("search-global-local-results")
        .refreshable { await model.refresh() }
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
                                Text(entry.mode == .forum ? "贴吧" : "\(entry.forumName.isEmpty ? "本机历史" : SearchPresentation.forumTitle(entry.forumName)) · \(entry.category.title)")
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
                officialSearchLink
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
                                accountGeneration: accountGeneration,
                                initialSearchPostID: result.classificationKnown && result.isComment && result.postID > 0 ? result.postID : nil
                            )
                        } label: {
                            SearchResultRow(result: result, keyword: model.submitted?.query ?? "")
                        }
                        .accessibilityIdentifier("search-result-\(result.id)")
                    } else {
                        SearchResultRow(result: result, keyword: model.submitted?.query ?? "")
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
                Text(SearchPresentation.forumTitle(forum.name))
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                if !forum.slogan.isEmpty {
                    Text(forum.slogan)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                }
                if forum.memberCount > 0 || forum.threadCount > 0 {
                    Text([forum.memberCount > 0 ? "\(forum.memberCount.formatted(.number.notation(.compactName))) 人关注" : nil,
                          forum.threadCount > 0 ? "\(forum.threadCount.formatted(.number.notation(.compactName))) 个主题" : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SearchResultRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let result: TiebaSearchResult
    let keyword: String

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(result.forumName.isEmpty ? "贴吧" : SearchPresentation.forumTitle(result.forumName))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text(result.classificationKnown ? (result.isComment ? "回复" : "主题") : "帖子")
                    .font(.caption)
                    .foregroundStyle(palette.accent)
                Spacer()
                TiebaTimestampText(date: result.classificationKnown ? result.createdAt : nil, kind: result.isComment ? .reply : .publication)
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }

            Text(SearchPresentation.highlighted(result.title.isEmpty ? result.text : result.title, keyword: keyword, color: palette.accent))
                .font(.headline)
                .foregroundStyle(palette.primaryText)
                .lineLimit(3)

            if !result.text.isEmpty, result.text != result.title {
                Text(SearchPresentation.highlighted(result.text, keyword: keyword, color: palette.accent))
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
