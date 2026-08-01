import SwiftUI

@MainActor
struct RecommendedForumListView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    @State private var model: RecommendedForumListModel
    private let library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing
    private let loginModel: AccountLoginModel?
    private let favoritesModel: AuthenticatedFavoritesModel?
    private let accountGeneration: Int?

    private var theme: ReadingTheme { readingThemeStore.theme }

    init(
        model: RecommendedForumListModel,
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
    }

    var body: some View {
        content
            .background(theme.palette.pageBackground.ignoresSafeArea())
            .refreshable { await model.reload() }
            .task { await model.loadIfNeeded() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading where model.forums.isEmpty:
            ScrollView {
                ProgressView("正在加载推荐贴吧")
                    .frame(maxWidth: .infinity, minHeight: 260)
            }
        case .failed(let message) where model.forums.isEmpty:
            ContentUnavailableView {
                Label("无法加载推荐内容", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload() } }
                    .buttonStyle(.borderedProminent)
            }
        case .empty:
            ContentUnavailableView(
                "暂无推荐贴吧",
                systemImage: "safari",
                description: Text("下拉刷新后再试。")
            )
        default:
            List {
                Section {
                    ForEach(model.forums) { forum in
                        NavigationLink {
                            ForumThreadsView(
                                forum: forum,
                                model: model.makeForumThreadsModel(for: forum),
                                library: library,
                                detailService: detailService,
                                loginModel: loginModel,
                                favoritesModel: favoritesModel,
                                accountGeneration: accountGeneration
                            )
                        } label: {
                            RecommendedForumRow(forum: forum)
                        }
                        .accessibilityIdentifier("recommended-forum-\(forum.id)")
                    }
                } header: {
                    Text("系统推荐贴吧")
                } footer: {
                    Text("系统推荐由贴吧匿名接口提供，不需要登录。")
                }
            }
            .listStyle(.plain)
            .readingListAppearance(theme)
            .accessibilityIdentifier("system-recommended-forums")
        }
    }
}

private struct RecommendedForumRow: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let forum: TiebaRecommendedForum

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: forum.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.3.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(10)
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
                Text("\(forum.memberCount.formatted(.number.notation(.compactName))) 人关注")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryText)
            }
        }
        .padding(.vertical, 3)
    }
}
