import SwiftUI

@MainActor
struct HotFeedView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: HotFeedModel
    @State private var recommendedPostFeed: RecommendedPostFeedModel
    @State private var source: HomeSource = .recommendation
    @State private var isShowingRecommendationScrollToTop = false
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        model: HotFeedModel,
        recommendedPostFeed: RecommendedPostFeedModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil
    ) {
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
        _model = State(initialValue: model)
        _recommendedPostFeed = State(initialValue: recommendedPostFeed)
    }

    init(library: LocalProfileLibraryModel, detailService: any TiebaReadOnlyServing) {
        self.library = library
        self.detailService = detailService
        self.loginModel = nil
        self.favoritesModel = nil
        self.accountGeneration = nil
        _model = State(initialValue: HotFeedModel())
        _recommendedPostFeed = State(initialValue: RecommendedPostFeedModel())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavigationLink {
                    SearchView(
                        service: detailService,
                        library: library,
                        detailService: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(theme.palette.secondaryText)
                        Text("搜索贴吧、帖子")
                            .foregroundStyle(theme.palette.secondaryText)
                        Spacer()
                    }
                    .font(.body)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(theme.palette.surface, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-search-entry")
                .accessibilityLabel("搜索贴吧、帖子")
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 2)

                Picker("首页内容", selection: $source) {
                    ForEach(HomeSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("home-content-source")
                .padding(.horizontal)
                .padding(.vertical, 8)

                if source == .hot {
                    content
                        .refreshable { await model.refresh() }
                } else {
                    recommendedContent
                        .refreshable { await recommendedPostFeed.refresh() }
                }
            }
            .background(theme.palette.pageBackground)
            .navigationTitle("首页")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: source) { _, _ in
                isShowingRecommendationScrollToTop = false
            }
            // Keep the initial-load task outside the state-dependent content
            // branches. Changing from loading to loaded/failed replaces the
            // branch view; attaching the task there would cancel an in-flight
            // first-load retry exactly when the error state is rendered.
            .task(id: source) {
                switch source {
                case .hot:
                    await model.loadIfNeeded()
                case .recommendation:
                    await recommendedPostFeed.loadIfNeeded()
                }
            }
            .toolbar {
                if source == .hot {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("刷新", systemImage: "arrow.clockwise") {
                            Task { await model.refresh() }
                        }
                        .disabled(model.state == .loading || model.isRefreshing)
                        .accessibilityIdentifier("refresh-hot-feed")
                        .accessibilityLabel(
                            model.lastRefreshSucceeded == true ? "刷新，最近刷新成功" : "刷新"
                        )
                        .accessibilityValue(refreshAccessibilityValue)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle where model.threads.isEmpty,
             .loading where model.threads.isEmpty:
            ScrollView {
                HotFeedSkeleton()
                    .padding(.horizontal)
            }
            .accessibilityLabel("正在加载热门帖子")
        case .failed(let message) where model.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载热门内容", systemImage: "wifi.exclamationmark")
            } description: {
                VStack(spacing: 6) {
                    Text(message)
#if DEBUG
                    if let diagnosticSummary = model.diagnosticSummary {
                        Text(diagnosticSummary)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("hot-feed-diagnostic")
                    }
#endif
                }
            } actions: {
                Button("重试") {
                    Task { await model.retry() }
                }
                .buttonStyle(.borderedProminent)
            }
        case .empty:
            ContentUnavailableView(
                "暂无热门帖子",
                systemImage: "text.page.badge.magnifyingglass",
                description: Text("换个话题或稍后再试。")
            )
        default:
            feedList
        }
    }

    @ViewBuilder
    private var recommendedContent: some View {
        switch recommendedPostFeed.state {
        case .idle, .loading where recommendedPostFeed.threads.isEmpty:
            ScrollView { HotFeedSkeleton().padding(.horizontal) }
                .accessibilityLabel("正在加载推荐帖子")
        case .failed(let message) where recommendedPostFeed.threads.isEmpty:
            ContentUnavailableView {
                Label("无法加载推荐帖子", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await recommendedPostFeed.retry() } }
                    .buttonStyle(.borderedProminent)
            }
            .accessibilityIdentifier("recommended-posts-failed")
        case .empty:
            ContentUnavailableView("暂无推荐帖子", systemImage: "text.page.badge.magnifyingglass", description: Text("稍后再试。"))
                .accessibilityIdentifier("recommended-posts-empty")
        default:
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    List {
                        if let refreshError = recommendedPostFeed.refreshError {
                            Section {
                                FeedRefreshFailureView(
                                    message: refreshError,
                                    isRetrying: recommendedPostFeed.isRefreshing,
                                    onRetry: { Task { await recommendedPostFeed.retry() } },
                                    accessibilityID: "recommended-refresh-error"
                                )
                            }
                        }

                        Section("推荐帖子") {
                            ForEach(recommendedPostFeed.threads) { thread in
                                NavigationLink(value: thread) { ThreadRow(thread: thread) }
                                    .accessibilityIdentifier("recommended-thread-row-\(thread.id)")
                            }
                        }
                        if recommendedPostFeed.hasMore {
                            Section {
                                Button(recommendedPostFeed.isLoadingMore ? "正在加载…" : "加载更多") {
                                    Task { await recommendedPostFeed.loadMore() }
                                }
                                .disabled(recommendedPostFeed.isLoadingMore || recommendedPostFeed.appendError != nil)
                                .accessibilityIdentifier("recommended-load-more")
                                .accessibilityHint("继续下滑可自动加载更多推荐帖子")
                            }
                        }
                        if let message = recommendedPostFeed.appendError {
                            Section { Button("加载更多失败：\(message)，重试") { Task { await recommendedPostFeed.retry() } } }
                        }
                    }
                    .listStyle(.plain)
                    .readingListAppearance(theme)
                    // A row's `onAppear` is not a stable pagination trigger for a
                    // SwiftUI List: rows may be created eagerly or skipped during a
                    // fast drag. Use the list's geometry and prefetch before the
                    // viewport reaches the end instead.
                    .onScrollGeometryChange(for: RecommendationScrollState.self) { geometry in
                        let contentOffset = geometry.contentOffset.y + geometry.contentInsets.top
                        let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                        let contentBottom = geometry.contentSize.height - geometry.contentInsets.bottom
                        return RecommendationScrollState(
                            hasScrolled: contentOffset > 0,
                            nearBottom: visibleBottom >= contentBottom - Self.recommendationPrefetchDistance,
                            showScrollToTop: contentOffset > Self.recommendationScrollToTopThreshold
                        )
                    } action: { _, scrollState in
                        isShowingRecommendationScrollToTop = scrollState.showScrollToTop
                        guard scrollState.hasScrolled, scrollState.nearBottom else { return }
                        Task { await recommendedPostFeed.loadMore() }
                    }

                    if isShowingRecommendationScrollToTop,
                       let firstThreadID = recommendedPostFeed.threads.first?.id {
                        Button {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(firstThreadID, anchor: .top)
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(theme.palette.accent)
                                .frame(width: 44, height: 44)
                                .background(theme.palette.surface, in: Circle())
                                .overlay {
                                    Circle()
                                        .stroke(theme.palette.separator.opacity(0.8), lineWidth: 1)
                                }
                                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recommended-scroll-to-top")
                        .accessibilityLabel("回到顶部")
                        .accessibilityHint("返回推荐帖子列表顶部")
                        .padding(.trailing, 16)
                        .padding(.bottom, 76)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: isShowingRecommendationScrollToTop)
                .navigationDestination(for: ThreadSummary.self) {
                    NativeThreadDetailView(
                        thread: $0,
                        library: library,
                        service: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                }
            }
        }
    }

    private var feedList: some View {
        List {
            if let refreshError = model.refreshError {
                Section {
                    FeedRefreshFailureView(
                        message: refreshError,
                        isRetrying: model.isRefreshing,
                        onRetry: { Task { await model.retry() } },
                        accessibilityID: "hot-feed-refresh-error"
                    )
                }
            }

            if !model.topics.isEmpty {
                Section {
                    TopicStrip(
                        topics: model.topics,
                        selectedTopicID: model.selectedTopicID
                    ) { topic in
                        Task { await model.selectTopic(topic) }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }


            Section {
                ForEach(model.threads) { thread in
                    NavigationLink(value: thread) {
                        ThreadRow(thread: thread)
                    }
                    .accessibilityIdentifier("thread-row-\(thread.id)")
                }
            } header: {
                if let topic = model.selectedTopic {
                    Text(topic.title)
                } else {
                    Text("全站热帖")
                }
            }
        }
        .listStyle(.plain)
        .readingListAppearance(theme)
        .navigationDestination(for: ThreadSummary.self) { thread in
            NativeThreadDetailView(
                thread: thread,
                library: library,
                service: detailService,
                loginModel: loginModel,
                favoritesModel: favoritesModel,
                accountGeneration: accountGeneration
            )
        }
    }

    private static let recommendationPrefetchDistance: CGFloat = 600
    private static let recommendationScrollToTopThreshold: CGFloat = 600

    private struct RecommendationScrollState: Equatable {
        let hasScrolled: Bool
        let nearBottom: Bool
        let showScrollToTop: Bool
    }

    private var refreshAccessibilityValue: String {
        if model.isRefreshing {
            return "刷新中"
        }
        return model.lastRefreshSucceeded == true ? "刷新成功" : "可刷新"
    }
}

private struct FeedRefreshFailureView: View {
    let message: String
    let isRetrying: Bool
    let onRetry: () -> Void
    let accessibilityID: String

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
                .accessibilityIdentifier("\(accessibilityID)-retry")
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(accessibilityID)
    }
}

private struct TopicStrip: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let topics: [HotTopic]
    let selectedTopicID: HotTopic.ID?
    let onSelect: (HotTopic) -> Void

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(topics) { topic in
                    Button {
                        onSelect(topic)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            AsyncImage(url: topic.imageURL) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                Rectangle()
                                    .fill(palette.placeholder)
                            }
                            .frame(width: 180, height: 100)
                            .clipShape(.rect(cornerRadius: 16))

                            Text("#\(topic.rank) · \(topic.title)")
                                .font(.headline)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text(topic.discussionCount, format: .number.notation(.compactName))
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                                .contentTransition(.numericText())
                        }
                        .frame(width: 180, alignment: .leading)
                        .padding(10)
                        .background(
                            selectedTopicID == topic.id
                                ? palette.selectedSurface
                                : palette.surface,
                            in: .rect(cornerRadius: 22)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "热榜第 \(topic.rank) 名，\(topic.title)，\(topic.discussionCount) 次讨论"
                    )
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }
}

private struct ThreadRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let thread: ThreadSummary

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AsyncImage(url: thread.avatarURL) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle.fill")
                        .resizable()
                        .foregroundStyle(palette.tertiaryText)
                }
                .frame(width: 28, height: 28)
                .clipShape(.circle)

                Text(thread.forumName + "吧")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)

                Text("·")
                    .foregroundStyle(palette.tertiaryText)

                Text(thread.createdAt, style: .relative)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }

            Text(thread.title)
                .font(.headline)
                .foregroundStyle(palette.primaryText)
                .lineLimit(3)

            if !thread.summary.isEmpty {
                Text(thread.summary)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(3)
            }

            HStack {
                Text(thread.authorName)
                    .lineLimit(1)
                Spacer()
                Label(
                    thread.agreeCount.formatted(.number.notation(.compactName)),
                    systemImage: "hand.thumbsup"
                )
                Label(
                    thread.replyCount.formatted(.number.notation(.compactName)),
                    systemImage: "bubble"
                )
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct HotFeedSkeleton: View {
    @Environment(\.readingThemeStore) private var readingThemeStore

    private var placeholder: Color { readingThemeStore.theme.palette.placeholder }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 22)
                .fill(placeholder)
                .frame(height: 150)

            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(width: 120, height: 14)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(height: 22)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(placeholder)
                        .frame(width: 240, height: 16)
                }
            }
        }
        .redacted(reason: .placeholder)
    }
}

private enum HomeSource: String, CaseIterable, Identifiable {
    case recommendation
    case hot

    var id: Self { self }

    var title: String {
        switch self {
        case .hot: "热榜"
        case .recommendation: "推荐"
        }
    }
}
