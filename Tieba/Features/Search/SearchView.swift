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

@MainActor
@Observable
final class SearchModel {
    private struct PostsQuerySnapshot {
        let forumName: String
        let query: String
        let requestToken: UUID
    }

    var mode: SearchMode
    var forumName: String
    var query = ""

    private(set) var forum: TiebaForumInfo?
    private(set) var results: [TiebaSearchResult] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isLoadingMore = false
    private(set) var appendError: String?
    private(set) var currentPage = 0
    private(set) var hasMore = false

    private let service: any TiebaReadOnlyServing
    private var requestToken = UUID()
    private var postsQuerySnapshot: PostsQuerySnapshot?

    init(service: any TiebaReadOnlyServing, initialForumName: String? = nil) {
        self.service = service
        let normalizedForumName = Self.normalized(initialForumName ?? "")
        self.forumName = normalizedForumName
        self.mode = normalizedForumName.isEmpty ? .forum : .posts
    }

    var canSubmit: Bool {
        guard !Self.normalized(query).isEmpty else { return false }
        if mode == .posts {
            return !Self.normalized(forumName).isEmpty
        }
        return true
    }

    func submit() async {
        let normalizedQuery = Self.normalized(query)
        query = normalizedQuery

        guard !normalizedQuery.isEmpty else {
            requestToken = UUID()
            resetResults(state: .failed("请输入搜索内容。"))
            return
        }

        let token = UUID()
        requestToken = token
        forum = nil
        results = []
        currentPage = 0
        hasMore = false
        appendError = nil
        isLoadingMore = false
        postsQuerySnapshot = nil
        state = .loading

        switch mode {
        case .forum:
            await searchForum(normalizedQuery, token: token)
        case .posts:
            let normalizedForumName = Self.normalized(forumName)
            forumName = normalizedForumName
            guard !normalizedForumName.isEmpty else {
                guard requestToken == token else { return }
                state = .failed("请输入贴吧名称。")
                return
            }
            postsQuerySnapshot = PostsQuerySnapshot(
                forumName: normalizedForumName,
                query: normalizedQuery,
                requestToken: token
            )
            await searchPosts(
                forumName: normalizedForumName,
                query: normalizedQuery,
                page: 1,
                token: token
            )
        }
    }

    func retry() async {
        await submit()
    }

    func reset() {
        requestToken = UUID()
        resetResults(state: .idle)
    }

    func loadMore() async {
        guard mode == .posts,
              state == .loaded,
              hasMore,
              !isLoadingMore,
              let snapshot = postsQuerySnapshot,
              requestToken == snapshot.requestToken else { return }

        let token = snapshot.requestToken
        let nextPage = max(currentPage, 1) + 1
        isLoadingMore = true
        appendError = nil
        defer {
            if requestToken == token {
                isLoadingMore = false
            }
        }

        do {
            let page = try await service.search(.init(
                forumName: snapshot.forumName,
                query: snapshot.query,
                page: nextPage,
                pageSize: 30,
                kind: .all,
                onlyThread: false
            ))
            guard requestToken == token else { return }

            let existingIDs = Set(results.map(\.id))
            results.append(contentsOf: page.results.filter { !existingIDs.contains($0.id) })
            currentPage = max(page.page.currentPage, nextPage)
            hasMore = page.page.hasMore
        } catch {
            guard requestToken == token else { return }
            appendError = Self.message(for: error)
        }
    }

    func threadSummary(for result: TiebaSearchResult) -> ThreadSummary {
        let title = result.title.isEmpty ? result.text : result.title
        let summary = result.title.isEmpty ? "" : result.text
        let submittedForumName = postsQuerySnapshot?.forumName ?? forumName
        return ThreadSummary(
            id: result.threadID,
            forumName: result.forumName.isEmpty ? submittedForumName : result.forumName,
            title: title.isEmpty ? "未命名主题" : title,
            summary: summary,
            authorName: result.authorName.isEmpty ? "匿名用户" : result.authorName,
            avatarURL: nil,
            replyCount: 0,
            agreeCount: 0,
            createdAt: result.createdAt ?? .now
        )
    }

    private func searchForum(_ forumName: String, token: UUID) async {
        do {
            let result = try await service.fetchForumInfo(.init(forumName: forumName))
            guard requestToken == token else { return }
            forum = result
            state = .loaded
        } catch {
            guard requestToken == token else { return }
            state = .failed(Self.message(for: error, fallback: "没有找到这个贴吧。"))
        }
    }

    private func searchPosts(
        forumName: String,
        query: String,
        page: Int,
        token: UUID
    ) async {
        do {
            let response = try await service.search(.init(
                forumName: forumName,
                query: query,
                page: page,
                pageSize: 30,
                kind: .all,
                onlyThread: false
            ))
            guard requestToken == token else { return }
            results = response.results
            currentPage = response.page.currentPage == 0 ? page : response.page.currentPage
            hasMore = response.page.hasMore
            state = results.isEmpty ? .empty : .loaded
        } catch {
            guard requestToken == token else { return }
            state = .failed(Self.message(for: error, fallback: "帖子搜索失败，请稍后重试。"))
        }
    }

    private func resetResults(state: FeedLoadState) {
        forum = nil
        results = []
        self.state = state
        isLoadingMore = false
        appendError = nil
        currentPage = 0
        hasMore = false
        postsQuerySnapshot = nil
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func message(for error: Error, fallback: String) -> String {
        if let error = error as? TiebaReadOnlyClientError, error == .emptyContent {
            return fallback
        }
        return (error as? LocalizedError)?.errorDescription ?? fallback
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "搜索失败，请稍后重试。"
    }
}

@MainActor
struct SearchView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: SearchModel
    @FocusState private var focusedField: SearchField?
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
                    Task { await model.submit() }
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
                    Task { await model.submit() }
                }
                .labelStyle(.iconOnly)
                .disabled(!model.canSubmit || model.state == .loading)
                .accessibilityIdentifier("search-submit")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(theme.palette.surface, in: .rect(cornerRadius: 14))
            .padding(.horizontal)
            .padding(.bottom, 8)

            content
        }
        .background(theme.palette.pageBackground.ignoresSafeArea())
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-view")
        .task {
            focusedField = .query
        }
        .onChange(of: model.mode) { _, _ in
            model.reset()
            focusedField = .query
        }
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
            ProgressView("正在搜索")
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
                .disabled(!model.canSubmit)
            }
        case .empty:
            ContentUnavailableView(
                "没有找到相关内容",
                systemImage: "text.page.badge.magnifyingglass",
                description: Text("换个关键词或确认贴吧名称后再试。")
            )
        case .loaded:
            if model.mode == .forum {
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
        }
    }

    private var postResults: some View {
        List {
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

            if model.hasMore {
                Section {
                    Button(model.isLoadingMore ? "正在加载…" : "加载更多") {
                        Task { await model.loadMore() }
                    }
                    .disabled(model.isLoadingMore)
                    .accessibilityIdentifier("search-load-more")
                }
            }

            if let appendError = model.appendError {
                Section {
                    Button("加载更多失败：\(appendError)，重试") {
                        Task { await model.loadMore() }
                    }
                    .accessibilityIdentifier("search-load-more-retry")
                }
            }
        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .accessibilityIdentifier("search-results")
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
