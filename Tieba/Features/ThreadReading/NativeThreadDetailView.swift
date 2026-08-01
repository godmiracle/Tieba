import SwiftUI

@MainActor
struct NativeThreadDetailView: View {
    @State private var model: NativeThreadDetailModel
    @Bindable private var library: LocalProfileLibraryModel
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?
    @State private var favoriteError: String?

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
                ProgressView("正在加载帖子内容…")
                    .accessibilityIdentifier("native-thread-detail")
            case .loaded:
                postList
                    .accessibilityIdentifier("native-thread-detail")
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
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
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
                .disabled(model.state == .loading)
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
        List {
            if let thread = model.thread, !thread.summary.isEmpty {
                Section {
                    Text(thread.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(model.posts) { post in
                    NativeThreadPostRow(post: post)
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("native-thread-content")
    }
}

private struct NativeThreadPostRow: View {
    let post: TiebaPost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(post.authorName.isEmpty ? "匿名用户" : post.authorName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(post.floor) 楼")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !post.plainText.isEmpty {
                Text(post.plainText)
                    .textSelection(.enabled)
            }

            ForEach(Array(post.fragments.enumerated()), id: \.offset) { _, fragment in
                if case let .image(url?) = fragment {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView()
                    }
                    .clipShape(.rect(cornerRadius: 10))
                }
            }

            if let createdAt = post.createdAt {
                Text(createdAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
