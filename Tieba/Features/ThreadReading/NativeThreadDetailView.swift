import SwiftUI

@MainActor
struct NativeThreadDetailView: View {
    private static let postPrefetchDistance: CGFloat = 600
    private static let scrollToTopThreshold: CGFloat = 600

    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: NativeThreadDetailModel
    @Bindable private var library: LocalProfileLibraryModel
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?
    @State private var favoriteError: String?
    @State private var isShowingScrollToTop = false

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        thread: ThreadSummary,
        library: LocalProfileLibraryModel,
        service: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil
    ) {
        _model = State(initialValue: NativeThreadDetailModel(thread: thread, service: service))
        self.library = library
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
    }

    init(model: NativeThreadDetailModel, library: LocalProfileLibraryModel) {
        _model = State(initialValue: model)
        self.library = library
        self.loginModel = nil
        self.favoritesModel = nil
        self.accountGeneration = nil
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(theme.palette.accent)
                    Text("正在加载帖子内容…")
                        .font(.body)
                        .foregroundStyle(theme.palette.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.palette.pageBackground)
                .accessibilityIdentifier("native-thread-detail")
                .accessibilityElement(children: .combine)
                .accessibilityLabel("正在加载帖子内容")
            case .loaded:
                postList
            case .empty:
                ContentUnavailableView(
                    "暂无可显示内容",
                    systemImage: "text.page.badge.magnifyingglass",
                    description: Text("该帖子暂时没有可读取的楼层。")
                )
                .accessibilityIdentifier("native-thread-detail")
            case let .failed(message):
                ContentUnavailableView {
                    Label("帖子加载失败", systemImage: "exclamationmark.icloud")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") { Task { await model.reload() } }
                        .buttonStyle(.borderedProminent)
                }
                .accessibilityIdentifier("native-thread-detail")
            }
        }
        .background(theme.palette.pageBackground.ignoresSafeArea())
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.palette.accent)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let favoritesModel, let accountGeneration {
                    let isFavorite = favoritesModel.isFavorite(model.summary)
                    Button(
                        isFavorite ? "取消收藏" : "收藏",
                        systemImage: isFavorite ? "bookmark.fill" : "bookmark"
                    ) {
                        Task {
                            favoriteError = await favoritesModel.toggle(
                                thread: model.summary,
                                postID: model.favoritePostID,
                                generation: accountGeneration
                            )
                        }
                    }
                    .disabled(
                        favoritesModel.isMutating
                            || (favoritesModel.state == .loading && favoritesModel.favorites.isEmpty)
                            || (!isFavorite && model.favoritePostID == nil)
                    )
                    .accessibilityIdentifier("toggle-favorite")
                    .accessibilityLabel(isFavorite ? "取消贴吧收藏" : "收藏到贴吧")
                } else if let loginModel {
                    Button("登录后收藏", systemImage: "bookmark") {
                        Task { await loginModel.startLogin() }
                    }
                    .accessibilityIdentifier("login-for-favorite")
                    .accessibilityLabel("登录后收藏")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.reload() }
                }
                .disabled(model.isRefreshing)
                .overlay {
                    if model.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .accessibilityIdentifier("reload-native-thread")
            }
        }
        .task {
            await model.loadIfNeeded()
            if let favoritesModel, let accountGeneration {
                await favoritesModel.loadIfNeeded(generation: accountGeneration)
            }
            recordSuccessfulVisitIfNeeded()
        }
        .onChange(of: model.state) { _, _ in recordSuccessfulVisitIfNeeded() }
        .alert(
            "收藏操作失败",
            isPresented: Binding(get: { favoriteError != nil }, set: { if !$0 { favoriteError = nil } })
        ) {
            Button("好") { favoriteError = nil }
        } message: {
            Text(favoriteError ?? "请稍后重试。")
        }
    }

    private func recordSuccessfulVisitIfNeeded() {
        if let thread = model.consumeSuccessfulVisit() {
            library.recordVisit(thread)
        }
    }

    private var postList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                List {
                    if let refreshError = model.refreshError {
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(refreshError)
                                    .font(.subheadline)
                                    .foregroundStyle(theme.palette.secondaryText)
                                Button("重试刷新") {
                                    Task { await model.reload() }
                                }
                                .buttonStyle(.bordered)
                                .disabled(model.isRefreshing)
                                .overlay {
                                    if model.isRefreshing {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                }
                                .accessibilityIdentifier("reload-native-thread-retry")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                        }
                    }

                    if let thread = model.thread, !thread.summary.isEmpty {
                        Section {
                            Text(thread.summary)
                                .font(.body)
                                .foregroundStyle(theme.palette.secondaryText)
                                .lineSpacing(4)
                                .padding(.vertical, 4)
                        }
                    }

                    Section {
                        ForEach(model.posts) { post in
                            NativeThreadPostRow(post: post)
                                .id(post.id)
                        }

                        if model.isLoadingMore {
                            ProgressView("正在加载更多楼层…")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .accessibilityIdentifier("native-thread-load-more")
                        } else if model.appendError != nil {
                            Button("加载更多失败，点击重试") {
                                Task { await model.loadMore() }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .accessibilityIdentifier("native-thread-load-more-retry")
                        }
                    }
                }
                .listStyle(.plain)
                .readingListAppearance(theme)
                .onScrollGeometryChange(for: ThreadDetailScrollState.self) { geometry in
                    let contentOffset = geometry.contentOffset.y + geometry.contentInsets.top
                    let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                    let contentBottom = geometry.contentSize.height - geometry.contentInsets.bottom
                    let nearBottom = visibleBottom >= contentBottom - Self.postPrefetchDistance
                    return ThreadDetailScrollState(
                        hasScrolled: contentOffset > 0,
                        nearBottom: nearBottom,
                        showScrollToTop: contentOffset > Self.scrollToTopThreshold
                    )
                } action: { _, scrollState in
                    isShowingScrollToTop = scrollState.showScrollToTop
                    guard scrollState.hasScrolled, scrollState.nearBottom else { return }
                    Task { await model.loadMore() }
                }
                .accessibilityIdentifier("native-thread-detail")

                if isShowingScrollToTop,
                   let firstPostID = model.posts.first?.id {
                    Button {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(firstPostID, anchor: .top)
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
                    .accessibilityIdentifier("native-thread-scroll-to-top")
                    .accessibilityLabel("回到顶部")
                    .accessibilityHint("返回帖子内容顶部")
                    .padding(.trailing, 16)
                    .padding(.bottom, 76)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: isShowingScrollToTop)
        }
    }
}

private struct ThreadDetailScrollState: Equatable {
    let hasScrolled: Bool
    let nearBottom: Bool
    let showScrollToTop: Bool
}

private struct NativeThreadPostRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let post: TiebaPost

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(post.authorName.isEmpty ? "匿名用户" : post.authorName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("\(post.floor) 楼")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }

            if !post.plainText.isEmpty {
                Text(post.plainText)
                    .font(.body)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(6)
                    .textSelection(.enabled)
            }

            ForEach(Array(post.fragments.enumerated()), id: \.offset) { _, fragment in
                if case let .image(url?) = fragment {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView()
                            .tint(palette.accent)
                    }
                    .clipShape(.rect(cornerRadius: 10))
                }
            }

            if let createdAt = post.createdAt {
                Text(createdAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(palette.tertiaryText)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("native-thread-post-floor-\(post.floor)")
    }
}
