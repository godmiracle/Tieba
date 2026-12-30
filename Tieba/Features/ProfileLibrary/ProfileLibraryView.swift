import SwiftUI

@MainActor
struct ProfileLibraryView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @Environment(\.localFilterStore) private var localFilterStore
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel
    private let profileModel: AuthenticatedProfileModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?
    @State private var clearConfirmation: ClearConfirmation?
    @State private var showsLogoutConfirmation = false

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel,
        profileModel: AuthenticatedProfileModel? = nil,
        favoritesModel: AuthenticatedFavoritesModel? = nil,
        accountGeneration: Int? = nil
    ) {
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.profileModel = profileModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
    }

    var body: some View {
        NavigationStack {
            List {
                if let profileModel, let accountGeneration { AuthenticatedProfileHeader(model: profileModel, generation: accountGeneration) }
                Section("本机资料") {
                    NavigationLink {
                        PublicThreadLinkView(library: library, service: detailService,
                            loginModel: loginModel, favoritesModel: favoritesModel, accountGeneration: accountGeneration)
                    } label: {
                        Label("打开帖子链接", systemImage: "link")
                    }
                    .accessibilityIdentifier("profile-public-link-entry")
                    NavigationLink {
                        ProfileFavoritesView(
                            model: favoritesModel,
                            generation: accountGeneration,
                            loginModel: loginModel,
                            library: library,
                            detailService: detailService
                        )
                    } label: {
                        ProfileLibraryEntryRow(
                            title: "我的收藏",
                            systemImage: "bookmark",
                            count: favoritesModel.flatMap { model in
                                model.state == .loaded || model.state == .empty ? model.favorites.count : nil
                            },
                            description: favoritesModel == nil ? "登录后同步" :
                                (favoritesModel?.hasMore == true ? "已加载的贴吧收藏" : "贴吧收藏")
                        )
                    }
                    .accessibilityIdentifier("profile-favorites-entry")

                    NavigationLink {
                        LocalProfileRecordsView(
                            kind: .browsing,
                            library: library,
                            detailService: detailService,
                            loginModel: loginModel,
                            favoritesModel: favoritesModel,
                            accountGeneration: accountGeneration
                        )
                    } label: {
                        ProfileLibraryEntryRow(
                            title: "浏览记录",
                            systemImage: "clock",
                            count: library.isReadOnly ? nil : library.browsingRecords.count,
                            description: library.isReadOnly ? "本机记录无法读取，已保护" : "最近打开的帖子"
                        )
                    }
                    .accessibilityIdentifier("profile-browsing-entry")
                }

                Section("阅读设置") {
                    NavigationLink {
                        LocalFilterSettingsView()
                    } label: {
                        ProfileLibraryEntryRow(title: "本机屏蔽", systemImage: "eye.slash",
                            count: localFilterStore.isReadOnly ? nil : localFilterStore.rules.count, description: "关键词、用户和贴吧")
                    }
                    .accessibilityIdentifier("profile-local-filters-entry")

                    Picker("阅读主题", selection: themeSelection) {
                        ForEach(ReadingTheme.allCases) { theme in
                            Label(theme.title, systemImage: theme.systemImage)
                                .tag(theme)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("profile-reading-theme-picker")

                    Toggle("看图时自动加载原图", isOn: Binding(
                        get: { readingThemeStore.autoLoadOriginalImages },
                        set: { readingThemeStore.setAutoLoadOriginalImages($0) }
                    ))
                    .accessibilityIdentifier("profile-auto-original-images")
                    Text("仅打开大图且存在可确认的原图时加载当前页；失败时保留预览图。")
                        .font(.footnote).foregroundStyle(theme.palette.secondaryText)
                }

                Section("关于") {
                    TiebaVersionRow()
                }

                if loginModel.state == .authenticated {
                    Section("账户") {
                        Button("退出登录", role: .destructive) {
                            showsLogoutConfirmation = true
                        }
                        .accessibilityIdentifier("account-logout")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .readingListAppearance(theme)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("本机资料", systemImage: "ellipsis.circle") {
                        Button("清空浏览记录", role: .destructive) { clearConfirmation = .browsing }
                            .disabled(library.isReadOnly || library.browsingRecords.isEmpty)
                    }
                    .accessibilityIdentifier("profile-library-actions")
                }
            }
            .confirmationDialog(
                clearConfirmation?.title ?? "",
                isPresented: Binding(get: { clearConfirmation != nil }, set: { if !$0 { clearConfirmation = nil } }),
                titleVisibility: .visible
            ) {
                if let clearConfirmation {
                    Button(clearConfirmation.actionTitle, role: .destructive) {
                        switch clearConfirmation {
                        case .browsing: library.clearBrowsingRecords()
                        }
                        self.clearConfirmation = nil
                    }
                    .accessibilityIdentifier(clearConfirmation.accessibilityIdentifier)
                }
                Button("取消", role: .cancel) { clearConfirmation = nil }
            }
            .confirmationDialog("确认退出登录？", isPresented: $showsLogoutConfirmation, titleVisibility: .visible) {
                Button("确认退出登录", role: .destructive) {
                    Task { await loginModel.logout() }
                }
                .accessibilityIdentifier("confirm-account-logout")
                Button("取消", role: .cancel) {}
            } message: {
                Text("退出会删除已验证会话和账户网页数据（包括官方页面登录状态）。")
            }
        }
        .accessibilityIdentifier("profile-library")
    }

    private var themeSelection: Binding<ReadingTheme> {
        Binding(
            get: { readingThemeStore.theme },
            set: { readingThemeStore.setTheme($0) }
        )
    }

    private enum ClearConfirmation: Equatable {
        case browsing

        var title: String {
            switch self {
            case .browsing: "清空全部浏览记录？"
        }
        }
        var actionTitle: String { "清空浏览记录" }
        var accessibilityIdentifier: String { "confirm-clear-browsing" }
    }
}

private enum LocalProfileRecordsKind: Hashable {
    case browsing

    var title: String {
        switch self {
        case .browsing: "浏览记录"
        }
    }

    var listAccessibilityIdentifier: String {
        switch self {
        case .browsing: "profile-browsing-list"
        }
    }
}

@MainActor
private struct LocalProfileRecordsView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let kind: LocalProfileRecordsKind
    @State private var query = ""
    @State private var confirmsClear = false
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        kind: LocalProfileRecordsKind,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel,
        favoritesModel: AuthenticatedFavoritesModel?,
        accountGeneration: Int?
    ) {
        self.kind = kind
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
        self.accountGeneration = accountGeneration
    }

    var body: some View {
        List {
            browsingContent
        }
        .listStyle(.insetGrouped)
        .readingListAppearance(theme)
        .navigationTitle(kind.title)
        .searchable(text: $query, prompt: "搜索标题、贴吧或作者")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空", role: .destructive) { confirmsClear = true }
                    .disabled(library.isReadOnly || library.browsingRecords.isEmpty)
                    .accessibilityIdentifier("profile-browsing-clear")
            }
        }
        .confirmationDialog("清空全部浏览记录？", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("清空浏览记录", role: .destructive) { library.clearBrowsingRecords() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅清空浏览记录，不影响手动标记、自动阅读位置、屏蔽或贴吧收藏。")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(kind.listAccessibilityIdentifier)
    }

    @ViewBuilder
    private var browsingContent: some View {
        if library.isReadOnly {
            ContentUnavailableView {
                Label("本机浏览记录无法读取", systemImage: "exclamationmark.shield")
            } description: {
                Text("已停止写入以保护原数据。不会将不可读记录当作空记录。")
            } actions: {
                Button("重新读取") { library.reloadBrowsingRecords() }
            }
            .accessibilityIdentifier("profile-browsing-readonly")
        } else if library.browsingRecords.isEmpty {
            ContentUnavailableView("暂无浏览记录", systemImage: "clock", description: Text("成功打开的帖子会保存在本机。"))
                .accessibilityIdentifier("profile-browsing-empty")
        } else if library.browsingRecords(matching: query).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ForEach(library.browsingRecords(matching: query)) { record in
                NavigationLink {
                    NativeThreadDetailView(
                        thread: record.snapshot.threadSummary,
                        library: library,
                        service: detailService,
                        loginModel: loginModel,
                        favoritesModel: favoritesModel,
                        accountGeneration: accountGeneration
                    )
                } label: {
                    ProfileLibraryThreadRow(thread: record.snapshot.threadSummary, timestamp: record.lastViewedAt, kind: .reading)
                }
                .accessibilityIdentifier("profile-browsing-row-\(record.id)")
                .swipeActions {
                    Button("删除", role: .destructive) { library.removeBrowsingRecords(ids: [record.id]) }
                        .accessibilityLabel("删除此浏览记录")
                }
            }
        }
    }
}

private struct ProfileLibraryEntryRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let title: String
    let systemImage: String
    let count: Int?
    let description: String

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(palette.accent)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Text(count.map { "\($0) 条 · \(description)" } ?? description)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct ProfileFavoritesView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let model: AuthenticatedFavoritesModel?
    let generation: Int?
    let loginModel: AccountLoginModel
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        model: AuthenticatedFavoritesModel?,
        generation: Int?,
        loginModel: AccountLoginModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing
    ) {
        self.model = model
        self.generation = generation
        self.loginModel = loginModel
        self.library = library
        self.detailService = detailService
    }

    var body: some View {
        Group {
            if let model, let generation {
                remoteContent(model: model, generation: generation)
            } else {
                loginContent
            }
        }
        .navigationTitle("我的收藏")
        .task {
            if let model, let generation {
                await model.loadIfNeeded(generation: generation)
            }
        }
    }

    @ViewBuilder
    private func remoteContent(model: AuthenticatedFavoritesModel, generation: Int) -> some View {
        switch model.state {
        case .idle, .loading where model.favorites.isEmpty:
            ProgressView("正在加载贴吧收藏")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where model.favorites.isEmpty:
            ContentUnavailableView {
                Label("收藏加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload(generation: generation) } }
            }
        case .empty:
            ContentUnavailableView("暂无贴吧收藏", systemImage: "bookmark", description: Text("在帖子详情中收藏的内容会显示在这里。"))
                .accessibilityIdentifier("profile-favorites-empty")
        default:
            List {
                ForEach(model.favorites) { record in
                    NavigationLink {
                        NativeThreadDetailView(
                            thread: record.thread,
                            library: library,
                            service: detailService,
                            loginModel: loginModel,
                            favoritesModel: model,
                            accountGeneration: generation
                        )
                    } label: {
                        ProfileLibraryThreadRow(thread: record.thread, timestamp: record.savedAt, kind: .recorded)
                    }
                    .accessibilityIdentifier("profile-favorite-row-\(record.id)")
                }
                if model.hasMore {
                    Button(model.isLoadingMore ? "正在加载" : "加载更多") {
                        Task { await model.loadMore(generation: generation) }
                    }
                    .disabled(model.isLoadingMore)
                }
                if let appendError = model.appendError {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(appendError).foregroundStyle(.secondary)
                        Button("重试加载更多") { Task { await model.loadMore(generation: generation) } }
                    }
                }
            }
            .listStyle(.plain)
            .readingListAppearance(theme)
            .accessibilityIdentifier("profile-favorites-list")
            .refreshable { await model.reload(generation: generation) }
        }
    }

    private var loginContent: some View {
        VStack {
            ContentUnavailableView {
                Label("登录后查看我的收藏", systemImage: "person.crop.circle.badge.plus")
            } description: {
                Text("贴吧收藏属于登录账户，完成官方页面登录后即可同步。")
            } actions: {
                Button("使用官方页面登录") {
                    Task { await loginModel.startLogin() }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("login-for-favorites")
            }
        }
        .accessibilityIdentifier("profile-favorites-login")
    }
}

private struct ProfileLibraryThreadRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let thread: ThreadSummary
    let timestamp: Date?
    let kind: TiebaTimestampKind

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(thread.title).font(.headline).foregroundStyle(palette.primaryText).lineLimit(2)
            if !thread.summary.isEmpty { Text(thread.summary).font(.subheadline).foregroundStyle(palette.secondaryText).lineLimit(2) }
            HStack {
                if !thread.forumName.isEmpty { Text(thread.forumName + "吧") }
                Spacer()
                TiebaTimestampText(date: timestamp, kind: kind)
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
