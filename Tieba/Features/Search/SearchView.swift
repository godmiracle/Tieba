import Foundation
import Observation
import SwiftUI

enum SearchMode: String, CaseIterable, Identifiable, Sendable {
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

/// Immutable parameters of one explicit search. Pagination, refresh/retry and
/// navigation all refer to this value, never the mutable text fields.
struct SearchSubmission: Equatable, Sendable {
    let mode: SearchMode
    let forumName: String
    let query: String

    func postRequest(page: Int) -> TiebaSearchRequest {
        .init(forumName: forumName, query: query, page: page, pageSize: 30, kind: .all, onlyThread: false)
    }

    var title: String {
        mode == .forum ? "已提交：\(query)" : "已提交：\(forumName)吧 · \(query)"
    }
}

@MainActor
@Observable
final class SearchModel {
    var mode: SearchMode {
        didSet { if oldValue != mode { reset() } }
    }
    var forumName: String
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

    private let service: any TiebaReadOnlyServing
    @ObservationIgnored private var requestToken = UUID()
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    init(service: any TiebaReadOnlyServing, initialForumName: String? = nil) {
        self.service = service
        let normalizedForumName = Self.normalized(initialForumName ?? "")
        self.forumName = normalizedForumName
        self.mode = normalizedForumName.isEmpty ? .forum : .posts
    }

    private var draft: SearchSubmission? {
        let term = Self.normalized(query)
        guard !term.isEmpty else { return nil }
        let scope = mode == .posts ? Self.normalized(forumName) : ""
        guard mode != .posts || !scope.isEmpty else { return nil }
        return .init(mode: mode, forumName: scope, query: term)
    }

    var canSubmit: Bool { draft != nil }
    var draftDiffersFromSubmitted: Bool { submitted != nil && submitted != draft }
    var canSubmitNow: Bool { canSubmit && (state != .loading || draftDiffersFromSubmitted) }

    func submit() async {
        guard let selection = draft else {
            invalidate()
            submitted = nil
            resetResults(state: .failed(Self.normalized(query).isEmpty ? "请输入搜索内容。" : "请输入贴吧名称。"))
            return
        }
        query = selection.query
        if selection.mode == .posts { forumName = selection.forumName }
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
        resetResults(state: .idle)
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
                results = Self.uniqueResults(response.results)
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
            var existingIDs = Set(results.map(\.id))
            let added = response.results.filter { existingIDs.insert($0.id).inserted }
            results += added
            currentPage = page
            hasMore = response.page.hasMore && !added.isEmpty
            paginationNotice = response.page.hasMore && added.isEmpty ? "本页没有新增结果，已暂停分页。可刷新后重试。" : nil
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
        return results.filter { seen.insert($0.id).inserted }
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
        _model = State(initialValue: SearchModel(service: service, initialForumName: initialForumName))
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
            content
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
    }

    private enum SearchField {
        case query
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            ContentUnavailableView(
                model.mode == .forum ? "搜索贴吧" : "搜索帖子",
                systemImage: "magnifyingglass",
                description: Text(
                    model.mode == .forum
                        ? "输入贴吧名称后开始搜索。"
                        : "输入贴吧名称和关键词后开始搜索。"
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    model.hasMore ? "当前页没有相关内容" : "没有找到相关内容",
                    systemImage: "text.page.badge.magnifyingglass",
                    description: Text(model.hasMore ? "可以继续加载，或重新搜索。" : "换个关键词或确认贴吧名称后再试。")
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
