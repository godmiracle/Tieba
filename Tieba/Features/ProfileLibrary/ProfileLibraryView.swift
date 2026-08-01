import SwiftUI

@MainActor
struct ProfileLibraryView: View {
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel
    private let profileModel: AuthenticatedProfileModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?
    @State private var clearConfirmation: ClearConfirmation?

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
                            count: favoritesModel?.favorites.count ?? 0,
                            description: favoritesModel == nil ? "登录后同步" : "贴吧收藏"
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
                            count: library.browsingRecords.count,
                            description: "最近打开的帖子"
                        )
                    }
                    .accessibilityIdentifier("profile-browsing-entry")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("本机资料", systemImage: "ellipsis.circle") {
                        Button("清空浏览记录", role: .destructive) { clearConfirmation = .browsing }
                            .disabled(library.browsingRecords.isEmpty)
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
        }
        .accessibilityIdentifier("profile-library")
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
    let kind: LocalProfileRecordsKind
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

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
        .navigationTitle(kind.title)
        .accessibilityIdentifier(kind.listAccessibilityIdentifier)
    }

    @ViewBuilder
    private var browsingContent: some View {
        if library.browsingRecords.isEmpty {
            ContentUnavailableView("暂无浏览记录", systemImage: "clock", description: Text("成功打开的帖子会保存在本机。"))
                .accessibilityIdentifier("profile-browsing-empty")
        } else {
            ForEach(library.browsingRecords) { record in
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
                    ProfileLibraryThreadRow(thread: record.snapshot.threadSummary, timestamp: record.lastViewedAt)
                }
                .accessibilityIdentifier("profile-browsing-row-\(record.id)")
            }
        }
    }
}

private struct ProfileLibraryEntryRow: View {
    let title: String
    let systemImage: String
    let count: Int
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text("\(count) 条 · \(description)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct ProfileFavoritesView: View {
    let model: AuthenticatedFavoritesModel?
    let generation: Int?
    let loginModel: AccountLoginModel
    @Bindable var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing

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
                        ProfileLibraryThreadRow(thread: record.thread, timestamp: record.savedAt)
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
    let thread: ThreadSummary
    let timestamp: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(thread.title).font(.headline).lineLimit(2)
            if !thread.summary.isEmpty { Text(thread.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            HStack {
                Text(thread.forumName + "吧")
                Spacer()
                Text(timestamp, style: .relative)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
