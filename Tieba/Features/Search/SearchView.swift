import Foundation
import Observation
import SwiftUI

enum SearchMode: String, CaseIterable, Identifiable, Sendable {
    case all
    case forums
    case posts

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "综合"
        case .forums: "贴吧"
        case .posts: "帖子"
        }
    }
}

@MainActor
@Observable
final class SearchModel {
    private struct QuerySnapshot {
        let mode: SearchMode
        let forumName: String?
        let query: String
        let requestToken: UUID
    }

    private enum SectionResult<Payload> {
        case success(Payload)
        case failure(String)
    }

    var mode: SearchMode
    var forumName: String
    var query = ""

    private(set) var submittedQuery = ""
    private(set) var exactForum: TiebaForumSearchResult?
    private(set) var relatedForums: [TiebaForumSearchResult] = []
    private(set) var results: [TiebaThreadSearchResult] = []
    private(set) var forumState: FeedLoadState = .idle
    private(set) var postsState: FeedLoadState = .idle
    private(set) var state: FeedLoadState = .idle
    private(set) var isLoadingMore = false
    private(set) var appendError: String?
    private(set) var currentPage = 0
    private(set) var hasMore = false

    private let service: any TiebaReadOnlyServing
    private var requestToken = UUID()
    private var querySnapshot: QuerySnapshot?

    init(service: any TiebaReadOnlyServing, initialForumName: String? = nil) {
        self.service = service
        let normalizedForumName = Self.normalized(initialForumName ?? "")
        self.forumName = normalizedForumName
        self.mode = normalizedForumName.isEmpty ? .all : .posts
    }

    var canSubmit: Bool {
        !Self.normalized(query).isEmpty
    }

    func submit() async {
        let normalizedQuery = Self.normalized(query)
        query = normalizedQuery

        guard !normalizedQuery.isEmpty else {
            requestToken = UUID()
            querySnapshot = nil
            submittedQuery = ""
            resetResults(state: .failed("请输入搜索内容。"))
            return
        }

        let token = UUID()
        requestToken = token
        let normalizedForumName = Self.normalized(forumName)
        forumName = normalizedForumName
        querySnapshot = QuerySnapshot(
            mode: mode,
            forumName: normalizedForumName.isEmpty ? nil : normalizedForumName,
            query: normalizedQuery,
            requestToken: token
        )
        submittedQuery = normalizedQuery
        resetResultsForSubmission()

        switch mode {
        case .all:
            await searchAll(query: normalizedQuery, forumName: normalizedForumName, token: token)
        case .forums:
            await searchForums(query: normalizedQuery, token: token)
        case .posts:
            await searchPosts(
                query: normalizedQuery,
                forumName: normalizedForumName.isEmpty ? nil : normalizedForumName,
                page: 1,
                token: token
            )
        }
    }

    func retry() async {
        await submit()
    }

    func retryForums() async {
        guard let snapshot = querySnapshot,
              requestToken == snapshot.requestToken,
              !snapshot.query.isEmpty else { return }
        await searchForums(query: snapshot.query, token: snapshot.requestToken)
    }

    func retryPosts() async {
        guard let snapshot = querySnapshot,
              requestToken == snapshot.requestToken,
              !snapshot.query.isEmpty else { return }
        await searchPosts(
            query: snapshot.query,
            forumName: snapshot.forumName,
            page: 1,
            token: snapshot.requestToken
        )
    }

    func clearQuery() {
        query = ""
        reset()
    }

    func reset() {
        requestToken = UUID()
        querySnapshot = nil
        submittedQuery = ""
        resetResults(state: .idle)
    }

    func loadMore() async {
        guard (mode == .all || mode == .posts),
              postsState == .loaded,
              hasMore,
              !isLoadingMore,
              let snapshot = querySnapshot,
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
            let page = try await service.searchThreads(.init(
                query: snapshot.query,
                forumName: snapshot.forumName,
                page: nextPage,
                pageSize: 30
            ))
            guard requestToken == token else { return }

            let existingIDs = Set(results.map(\.id))
            results.append(contentsOf: page.results.filter { !existingIDs.contains($0.id) })
            currentPage = max(page.page.currentPage, nextPage)
            hasMore = page.page.hasMore
            postsState = results.isEmpty ? .empty : .loaded
            updateOverallState()
        } catch {
            guard requestToken == token else { return }
            appendError = searchErrorMessage(error, fallback: "加载更多失败，请稍后重试。")
        }
    }

    func threadSummary(for result: TiebaThreadSearchResult) -> ThreadSummary {
        let title = result.title.isEmpty ? result.text : result.title
        let summary = result.title.isEmpty ? "" : result.text
        let submittedForumName = querySnapshot?.forumName ?? forumName
        return ThreadSummary(
            id: result.threadID,
            forumName: result.forumName.isEmpty ? submittedForumName : result.forumName,
            forumID: result.forumID,
            title: title.isEmpty ? "未命名主题" : title,
            summary: summary,
            authorName: result.authorName.isEmpty ? "匿名用户" : result.authorName,
            avatarURL: nil,
            replyCount: 0,
            agreeCount: 0,
            createdAt: result.createdAt ?? .now
        )
    }

    private func searchAll(query: String, forumName: String, token: UUID) async {
        let service = self.service
        let forumTask = Task { () -> SectionResult<TiebaForumSearchPage> in
            do {
                return .success(try await service.searchForums(.init(query: query, page: 1, pageSize: 30)))
            } catch {
                return .failure(searchErrorMessage(error, fallback: "贴吧搜索失败，请稍后重试。"))
            }
        }
        let postsTask = Task { () -> SectionResult<TiebaThreadSearchPage> in
            do {
                return .success(try await service.searchThreads(.init(
                    query: query,
                    forumName: forumName.isEmpty ? nil : forumName,
                    page: 1,
                    pageSize: 30
                )))
            } catch {
                return .failure(searchErrorMessage(error, fallback: "帖子搜索失败，请稍后重试。"))
            }
        }

        let (forumResult, postsResult) = await (forumTask.value, postsTask.value)
        guard requestToken == token else { return }

        applyForumResult(forumResult)
        applyPostsResult(postsResult, page: 1, append: false)
        updateOverallState()
    }

    private func searchForums(query: String, token: UUID) async {
        guard requestToken == token else { return }
        forumState = .loading
        updateOverallState()

        do {
            let page = try await service.searchForums(.init(query: query, page: 1, pageSize: 30))
            guard requestToken == token else { return }
            applyForumPage(page)
            updateOverallState()
        } catch {
            guard requestToken == token else { return }
            forumState = .failed(searchErrorMessage(error, fallback: "贴吧搜索失败，请稍后重试。"))
            updateOverallState()
        }
    }

    private func searchPosts(
        query: String,
        forumName: String?,
        page: Int,
        token: UUID
    ) async {
        guard requestToken == token else { return }
        if page == 1 {
            postsState = .loading
            updateOverallState()
        }

        do {
            let response = try await service.searchThreads(.init(
                query: query,
                forumName: forumName,
                page: page,
                pageSize: 30
            ))
            guard requestToken == token else { return }
            applyPostsResult(.success(response), page: page, append: page > 1)
            updateOverallState()
        } catch {
            guard requestToken == token else { return }
            if page == 1 {
                postsState = .failed(searchErrorMessage(error, fallback: "帖子搜索失败，请稍后重试。"))
                updateOverallState()
            } else {
                appendError = searchErrorMessage(error, fallback: "加载更多失败，请稍后重试。")
            }
        }
    }

    private func applyForumResult(_ result: SectionResult<TiebaForumSearchPage>) {
        switch result {
        case .success(let page):
            applyForumPage(page)
        case .failure(let message):
            forumState = .failed(message)
        }
    }

    private func applyForumPage(_ page: TiebaForumSearchPage) {
        exactForum = page.exactMatch
        relatedForums = page.relatedForums
        forumState = page.exactMatch == nil && page.relatedForums.isEmpty ? .empty : .loaded
    }

    private func applyPostsResult(
        _ result: SectionResult<TiebaThreadSearchPage>,
        page requestedPage: Int,
        append: Bool
    ) {
        switch result {
        case .success(let page):
            if append {
                let existingIDs = Set(results.map(\.id))
                results.append(contentsOf: page.results.filter { !existingIDs.contains($0.id) })
            } else {
                results = page.results
            }
            currentPage = max(page.page.currentPage, requestedPage)
            hasMore = page.page.hasMore
            appendError = nil
            postsState = results.isEmpty ? .empty : .loaded
        case .failure(let message):
            postsState = .failed(message)
        }
    }

    private func updateOverallState() {
        switch mode {
        case .all:
            if forumState == .loading || postsState == .loading {
                state = .loading
            } else if case .failed(let forumMessage) = forumState,
                      case .failed(let postsMessage) = postsState {
                state = .failed("贴吧：\(forumMessage)\n帖子：\(postsMessage)")
            } else if forumState == .loaded || postsState == .loaded {
                state = .loaded
            } else if forumState == .empty && postsState == .empty {
                state = .empty
            } else if case .failed = forumState, postsState == .empty {
                state = .failed("贴吧搜索失败，帖子没有找到相关内容。")
            } else if case .failed = postsState, forumState == .empty {
                state = .failed("帖子搜索失败，贴吧没有找到相关内容。")
            } else {
                state = .idle
            }
        case .forums:
            state = forumState
        case .posts:
            state = postsState
        }
    }

    private func resetResultsForSubmission() {
        exactForum = nil
        relatedForums = []
        results = []
        currentPage = 0
        hasMore = false
        appendError = nil
        isLoadingMore = false
        switch mode {
        case .all:
            forumState = .loading
            postsState = .loading
        case .forums:
            forumState = .loading
            postsState = .idle
        case .posts:
            forumState = .idle
            postsState = .loading
        }
        state = .loading
    }

    private func resetResults(state: FeedLoadState) {
        exactForum = nil
        relatedForums = []
        results = []
        forumState = .idle
        postsState = .idle
        self.state = state
        isLoadingMore = false
        appendError = nil
        currentPage = 0
        hasMore = false
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private func searchErrorMessage(_ error: Error, fallback: String) -> String {
    if let error = error as? TiebaReadOnlyClientError, error == .emptyContent {
        return fallback
    }
    return (error as? LocalizedError)?.errorDescription ?? fallback
}

@MainActor
struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: SearchModel
    @FocusState private var focusedField: SearchField?
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }
    private var palette: ReadingThemePalette { theme.palette }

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
            searchBar(model: $model)
            modeTabs(model: $model)

            if model.mode == .posts {
                forumScopeField(model: $model)
            }

            content
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-view")
        .task {
            focusedField = .query
        }
        .onChange(of: model.mode) { _, _ in
            focusedField = .query
            if model.canSubmit {
                Task { await self.model.submit() }
            } else {
                model.reset()
            }
        }
    }

    private enum SearchField {
        case query
        case forum
    }

    private func searchBar(model: Bindable<SearchModel>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.secondaryText)

            TextField("贴吧、帖子", text: model.query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focusedField, equals: .query)
                .accessibilityIdentifier("search-query")
                .onSubmit {
                    Task { await self.model.submit() }
                }

            if !model.wrappedValue.query.isEmpty {
                Button("清除", systemImage: "xmark.circle.fill") {
                    self.model.clearQuery()
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(palette.tertiaryText)
                .accessibilityIdentifier("search-clear-query")
            }

            Button("搜索", systemImage: "arrow.right") {
                Task { await self.model.submit() }
            }
            .labelStyle(.iconOnly)
            .disabled(!model.wrappedValue.canSubmit || self.model.state == .loading)
            .accessibilityIdentifier("search-submit")

            Button("取消") {
                dismiss()
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
            .accessibilityIdentifier("search-cancel")
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.surface, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func modeTabs(model: Bindable<SearchModel>) -> some View {
        HStack(spacing: 0) {
            ForEach(SearchMode.allCases) { mode in
                let isSelected = model.wrappedValue.mode == mode
                Button {
                    model.wrappedValue.mode = mode
                } label: {
                    modeTabLabel(title: mode.title, isSelected: isSelected)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search-mode-\(mode.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(palette.pageBackground)
        .accessibilityElement(children: .contain)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)
        }
        .accessibilityIdentifier("search-mode-tabs")
    }

    private func modeTabLabel(title: String, isSelected: Bool) -> some View {
        VStack(spacing: 7) {
            Text(title)
                .font(.body.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? palette.primaryText : palette.secondaryText)
            Capsule()
                .fill(isSelected ? palette.accent : .clear)
                .frame(width: 32, height: 3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 9)
        .padding(.bottom, 8)
    }

    private func forumScopeField(model: Bindable<SearchModel>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "building.2")
                .foregroundStyle(palette.secondaryText)
            TextField("贴吧名称（可选）", text: model.forumName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .forum)
                .accessibilityIdentifier("search-forum-name")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.surface, in: .rect(cornerRadius: 14))
        .padding(.horizontal)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var content: some View {
        if model.submittedQuery.isEmpty {
            ContentUnavailableView(
                "搜索贴吧和帖子",
                systemImage: "magnifyingglass",
                description: Text("输入关键词后，查看贴吧、相关贴吧和帖子结果。")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if model.mode == .all || model.mode == .forums {
                        forumSection
                    }
                    if model.mode == .all || model.mode == .posts {
                        postsSection
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var forumSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchSectionTitle(title: "贴吧", query: model.submittedQuery, palette: palette)

            switch model.forumState {
            case .idle:
                EmptyView()
            case .loading:
                SearchSectionLoadingView(title: "正在搜索贴吧…", palette: palette)
            case .failed(let message):
                SearchSectionFailureView(message: message, palette: palette) {
                    Task { await model.retryForums() }
                }
            case .empty:
                SearchSectionEmptyView(message: "没有找到相关贴吧。", palette: palette)
            case .loaded:
                if let exactForum = model.exactForum {
                    NavigationLink {
                        forumDestination(exactForum)
                    } label: {
                        ForumSearchCard(forum: exactForum, query: model.submittedQuery, palette: palette)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search-forum-result-\(exactForum.id)")
                }

                if !model.relatedForums.isEmpty {
                    HStack {
                        Text("相关贴吧")
                            .font(.headline)
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Text("查看更多")
                            .font(.subheadline)
                            .foregroundStyle(palette.tertiaryText)
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(model.relatedForums) { forum in
                            NavigationLink {
                                forumDestination(forum)
                            } label: {
                                RelatedForumCard(forum: forum, query: model.submittedQuery, palette: palette)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("search-related-forum-\(forum.id)")
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-forum-section")
    }

    @ViewBuilder
    private var postsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchSectionTitle(title: "帖子", query: model.submittedQuery, palette: palette)

            switch model.postsState {
            case .idle:
                EmptyView()
            case .loading:
                SearchSectionLoadingView(title: "正在搜索帖子…", palette: palette)
            case .failed(let message):
                SearchSectionFailureView(message: message, palette: palette) {
                    Task { await model.retryPosts() }
                }
            case .empty:
                SearchSectionEmptyView(message: "没有找到相关帖子。", palette: palette)
            case .loaded:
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
                            SearchResultCard(result: result, query: model.submittedQuery, palette: palette)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(searchResultIdentifier(for: result))
                    } else {
                        SearchResultCard(result: result, query: model.submittedQuery, palette: palette)
                            .accessibilityIdentifier(searchResultIdentifier(for: result))
                    }
                }

                if model.hasMore {
                    Button(model.isLoadingMore ? "正在加载…" : "加载更多") {
                        Task { await model.loadMore() }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(model.isLoadingMore)
                    .accessibilityIdentifier("search-load-more")
                }

                if let appendError = model.appendError {
                    Button("加载更多失败：\(appendError)，重试") {
                        Task { await model.loadMore() }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("search-load-more-retry")
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-post-section")
    }

    private func forumDestination(_ forum: TiebaForumSearchResult) -> some View {
        ForumThreadsView(
            forum: TiebaRecommendedForum(
                id: forum.id,
                name: forum.name,
                avatarURL: forum.avatarURL,
                slogan: forum.slogan,
                memberCount: forum.memberCount,
                postCount: forum.postCount,
                sectionTitle: "搜索结果"
            ),
            model: ForumThreadsModel(forumName: forum.name, service: detailService),
            library: library,
            detailService: detailService,
            loginModel: loginModel,
            favoritesModel: favoritesModel,
            accountGeneration: accountGeneration
        )
    }

    private func searchResultIdentifier(for result: TiebaThreadSearchResult) -> String {
        let stableID = result.postID > 0 ? result.postID : result.threadID
        return "search-result-\(stableID)"
    }
}

private struct SearchSectionTitle: View {
    let title: String
    let query: String
    let palette: ReadingThemePalette

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryText)
            Spacer()
            Text(query)
                .font(.caption)
                .foregroundStyle(palette.tertiaryText)
                .lineLimit(1)
        }
    }
}

private struct SearchSectionLoadingView: View {
    let title: String
    let palette: ReadingThemePalette

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(title)
                .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 18)
    }
}

private struct SearchSectionEmptyView: View {
    let message: String
    let palette: ReadingThemePalette

    var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(palette.secondaryText)
            .padding(.vertical, 12)
    }
}

private struct SearchSectionFailureView: View {
    let message: String
    let palette: ReadingThemePalette
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
            Button("重试", action: onRetry)
                .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 8)
    }
}

private struct ForumSearchCard: View {
    let forum: TiebaForumSearchResult
    let query: String
    let palette: ReadingThemePalette

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForumAvatar(url: forum.avatarURL, palette: palette, size: 64)

            VStack(alignment: .leading, spacing: 5) {
                highlightedText(forum.name + "吧", query: query, palette: palette)
                    .font(.title3.weight(.semibold))
                if !forum.slogan.isEmpty {
                    Text(forum.slogan)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                }
                Text("关注 (forum.memberCount.formatted(.number.notation(.compactName))) · 帖子 (forum.postCount.formatted(.number.notation(.compactName)))")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

private struct RelatedForumCard: View {
    let forum: TiebaForumSearchResult
    let query: String
    let palette: ReadingThemePalette

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            ForumAvatar(url: forum.avatarURL, palette: palette, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                highlightedText(forum.name + "吧", query: query, palette: palette)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("关注 \(forum.memberCount.formatted(.number.notation(.compactName)))")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(palette.pageBackground, in: .rect(cornerRadius: 14))
    }
}

private struct ForumAvatar: View {
    let url: URL?
    let palette: ReadingThemePalette
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .resizable()
                .scaledToFit()
                .padding(size * 0.22)
                .foregroundStyle(palette.tertiaryText)
        }
        .frame(width: size, height: size)
        .background(palette.pageBackground, in: .rect(cornerRadius: size * 0.24))
        .clipShape(.rect(cornerRadius: size * 0.24))
    }
}

private struct SearchResultCard: View {
    let result: TiebaThreadSearchResult
    let query: String
    let palette: ReadingThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                highlightedText(
                    result.forumName.isEmpty ? "贴吧" : result.forumName + "吧",
                    query: query,
                    palette: palette
                )
                .font(.subheadline.weight(.semibold))
                Spacer()
                if let createdAt = result.createdAt {
                    Text(createdAt, style: .relative)
                        .font(.caption)
                        .foregroundStyle(palette.tertiaryText)
                }
            }

            highlightedText(
                result.title.isEmpty ? result.text : result.title,
                query: query,
                palette: palette
            )
            .font(.headline)
            .foregroundStyle(palette.primaryText)
            .lineLimit(3)

            if !result.text.isEmpty, result.text != result.title {
                highlightedText(result.text, query: query, palette: palette)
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

private func highlightedText(
    _ text: String,
    query: String,
    palette: ReadingThemePalette
) -> Text {
    let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedQuery.isEmpty else {
        return Text(text).foregroundStyle(palette.primaryText)
    }

    var output = Text("")
    var cursor = text.startIndex
    while cursor < text.endIndex,
          let range = text.range(
              of: normalizedQuery,
              options: [.caseInsensitive],
              range: cursor..<text.endIndex
          ) {
        if cursor < range.lowerBound {
            output = output + Text(String(text[cursor..<range.lowerBound]))
                .foregroundStyle(palette.primaryText)
        }
        output = output + Text(String(text[range]))
            .foregroundStyle(palette.accent)
        cursor = range.upperBound
    }

    if cursor < text.endIndex {
        output = output + Text(String(text[cursor..<text.endIndex]))
            .foregroundStyle(palette.primaryText)
    }
    return output
}
