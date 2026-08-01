import SwiftUI

@MainActor
struct AuthenticatedProfileHeader: View {
    let model: AuthenticatedProfileModel
    let generation: Int

    var body: some View {
        Section("账户资料") {
            switch model.state {
            case .idle, .loading where model.profile == nil:
                HStack { ProgressView(); Text("正在加载账户资料") }
            case .failed(let message) where model.profile == nil:
                VStack(alignment: .leading, spacing: 8) { Text(message).foregroundStyle(.secondary); Button("重试") { Task { await model.reload(generation: generation) } } }
            default:
                if let profile = model.profile {
                    HStack(spacing: 12) {
                        AsyncImage(url: profile.portraitURL) { $0.resizable().scaledToFill() } placeholder: { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.tertiary) }
                            .frame(width: 48, height: 48).clipShape(.circle)
                        VStack(alignment: .leading) { Text(profile.displayName).font(.headline); Text("UID: \(profile.userID)").font(.caption).foregroundStyle(.secondary) }
                    }
                    let counts = [("关注", profile.followCount), ("粉丝", profile.fanCount), ("贴吧", profile.forumCount)].compactMap { label, value in value.map { "\(label) \($0)" } }
                    if !counts.isEmpty { Text(counts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .task { await model.loadIfNeeded(generation: generation) }
        .accessibilityIdentifier("authenticated-profile-summary")
    }
}

@MainActor
struct FollowedForumsView: View {
    @State private var model: FollowedForumsModel
    let generation: Int
    let library: LocalProfileLibraryModel
    let detailService: any TiebaReadOnlyServing
    let loginModel: AccountLoginModel
    let favoritesModel: AuthenticatedFavoritesModel

    init(
        model: FollowedForumsModel,
        generation: Int,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        loginModel: AccountLoginModel,
        favoritesModel: AuthenticatedFavoritesModel
    ) {
        _model = State(initialValue: model)
        self.generation = generation
        self.library = library
        self.detailService = detailService
        self.loginModel = loginModel
        self.favoritesModel = favoritesModel
    }

    var body: some View {
        content.navigationTitle("关注").refreshable { await model.reload(generation: generation) }.task { await model.loadIfNeeded(generation: generation) }.accessibilityIdentifier("authenticated-followed-forums")
    }
    @ViewBuilder private var content: some View {
        switch model.state {
        case .idle, .loading where model.forums.isEmpty: ProgressView("正在加载关注吧").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message) where model.forums.isEmpty:
            ContentUnavailableView { Label("无法加载关注吧", systemImage: "wifi.exclamationmark") } description: { Text(message) } actions: { Button("重试") { Task { await model.reload(generation: generation) } } }
        case .empty: ContentUnavailableView("暂无关注吧", systemImage: "star", description: Text("下拉刷新后再试。"))
        default:
            List {
                ForEach(model.forums) { forum in
                    NavigationLink {
                        ForumThreadsView(
                            forum: forum.forumNavigationValue,
                            model: .init(forumName: forum.name, service: detailService),
                            library: library,
                            detailService: detailService,
                            loginModel: loginModel,
                            favoritesModel: favoritesModel,
                            accountGeneration: generation
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) { Text(forum.name + "吧").font(.headline); if let slogan = forum.slogan, !slogan.isEmpty { Text(slogan).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }; if let level = forum.levelName, !level.isEmpty { Text(level).font(.caption).foregroundStyle(.tertiary) } }
                    }.accessibilityIdentifier("followed-forum-\(forum.id)")
                }
                if model.hasMore { Button(model.isLoadingMore ? "正在加载" : "加载更多") { Task { await model.loadMore(generation: generation) } }.disabled(model.isLoadingMore) }
                if let error = model.appendError { VStack(alignment: .leading) { Text(error).foregroundStyle(.secondary); Button("重试加载更多") { Task { await model.loadMore(generation: generation) } } } }
            }.listStyle(.plain)
        }
    }
}
