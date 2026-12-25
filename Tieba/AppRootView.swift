import SwiftUI

@MainActor
struct AppRootView: View {
    @State private var selection = AppTab.home
    @State private var homeReselectRevision = 0
    @State private var readingThemeStore = ReadingThemeStore()
    @State private var localFilterStore: LocalFilterStore
    @State private var library: LocalProfileLibraryModel
    @State private var accountLogin: AccountLoginModel
    @State private var authenticatedProfile: AuthenticatedProfileModel
    @State private var followedForums: FollowedForumsModel
    @State private var authenticatedFavorites: AuthenticatedFavoritesModel
    @State private var authenticatedMessages: AuthenticatedMessagesModel
    @State private var activatedAccountGeneration: Int?
    private let hotFeedModel: HotFeedModel
    private let recommendedPostFeed: RecommendedPostFeedModel
    private let detailService: any TiebaReadOnlyServing

    init() {
        let library = LocalProfileLibraryModel()
        let detailService = URLSessionTiebaReadOnlyClient()
        let accountLogin = Self.makeProductionAccountLoginModel()
        let accountService = URLSessionAuthenticatedTiebaClient(sessionAccessor: accountLogin)
        self.init(hotFeedModel: HotFeedModel(), recommendedPostFeed: RecommendedPostFeedModel(), library: library, detailService: detailService, accountLogin: accountLogin, accountService: accountService)
    }

    private static func makeProductionAccountLoginModel() -> AccountLoginModel {
        AccountLoginModel(
            configuration: .tiebaLiteProduction,
            presenter: AccountOfficialLoginPresenter(),
            validator: AccountOnlySessionValidator(),
            store: KeychainAccountSessionStore()
        )
    }

    init(
        hotFeedModel: HotFeedModel,
        recommendedPostFeed: RecommendedPostFeedModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        accountLogin: AccountLoginModel,
        accountService: (any AuthenticatedTiebaServing)? = nil,
        localFilterStore: LocalFilterStore? = nil
    ) {
        self.hotFeedModel = hotFeedModel
        self.recommendedPostFeed = recommendedPostFeed
        self.detailService = detailService
        _library = State(initialValue: library)
        _localFilterStore = State(initialValue: localFilterStore ?? LocalFilterStore())
        _accountLogin = State(initialValue: accountLogin)
        let service = accountService ?? URLSessionAuthenticatedTiebaClient(sessionAccessor: accountLogin)
        _authenticatedProfile = State(initialValue: AuthenticatedProfileModel(service: service, onExpired: { await accountLogin.expire() }, isAccountGenerationCurrent: { generation in accountLogin.state == .authenticated && accountLogin.sessionGeneration == generation }))
        _followedForums = State(initialValue: FollowedForumsModel(service: service, onExpired: { await accountLogin.expire() }, isAccountGenerationCurrent: { generation in accountLogin.state == .authenticated && accountLogin.sessionGeneration == generation }))
        _authenticatedFavorites = State(initialValue: AuthenticatedFavoritesModel(service: service, onExpired: { await accountLogin.expire() }, isAccountGenerationCurrent: { generation in accountLogin.state == .authenticated && accountLogin.sessionGeneration == generation }))
        _authenticatedMessages = State(initialValue: AuthenticatedMessagesModel(service: service, onExpired: { await accountLogin.expire() }, isAccountGenerationCurrent: { generation in accountLogin.state == .authenticated && accountLogin.sessionGeneration == generation }))
    }

    var body: some View {
        TabView(selection: Binding(get: { selection }, set: { next in
            if next == .home, selection == .home { homeReselectRevision &+= 1 }
            else { selection = next }
        })) {
            Tab("首页", systemImage: "house", value: .home) {
                HotFeedView(
                    model: hotFeedModel,
                    recommendedPostFeed: recommendedPostFeed,
                    library: library,
                    detailService: detailService,
                    loginModel: accountLogin,
                    favoritesModel: accountLogin.state == .authenticated ? authenticatedFavorites : nil,
                    accountGeneration: accountLogin.state == .authenticated ? accountLogin.sessionGeneration : nil,
                    isHomeSelected: selection == .home,
                    reselectRevision: homeReselectRevision
                )
                    .accessibilityIdentifier("tab-home")
            }

            Tab("关注", systemImage: "star", value: .following) {
                if accountLogin.state == .authenticated {
                    NavigationStack {
                        FollowedForumsView(
                            model: followedForums,
                            generation: accountLogin.sessionGeneration,
                            library: library,
                            detailService: detailService,
                            loginModel: accountLogin,
                            favoritesModel: authenticatedFavorites
                        )
                    }
                } else { AccountGatedTabView(tab: .following, loginModel: accountLogin) }
            }.accessibilityIdentifier("tab-following")

            Tab("消息", systemImage: "bell", value: .messages) {
                if accountLogin.state == .authenticated {
                    NavigationStack {
                        AuthenticatedMessagesView(
                            model: authenticatedMessages,
                            generation: accountLogin.sessionGeneration,
                            library: library,
                            detailService: detailService,
                            loginModel: accountLogin,
                            favoritesModel: authenticatedFavorites
                        )
                    }
                } else {
                    AccountGatedTabView(tab: .messages, loginModel: accountLogin)
                }
            }.accessibilityIdentifier("tab-messages")

            Tab("我的", systemImage: "person", value: .profile) {
                ProfileLibraryView(
                    library: library,
                    detailService: detailService,
                    loginModel: accountLogin,
                    profileModel: accountLogin.state == .authenticated ? authenticatedProfile : nil,
                    favoritesModel: accountLogin.state == .authenticated ? authenticatedFavorites : nil,
                    accountGeneration: accountLogin.state == .authenticated ? accountLogin.sessionGeneration : nil
                )
                // 退出登录或切换账户时回到资料库根页，避免保留已失效的
                // “我的收藏/浏览记录”导航栈。
                .id(accountLogin.sessionGeneration)
            }.accessibilityIdentifier("tab-profile")
        }
        .tint(readingThemeStore.theme.palette.accent)
        .preferredColorScheme(readingThemeStore.theme.preferredColorScheme)
        .environment(\.readingThemeStore, readingThemeStore)
        .environment(\.localFilterStore, localFilterStore)
        .onChange(of: accountLogin.sessionGeneration) { _, _ in
            authenticatedProfile.clear()
            followedForums.clear()
            authenticatedFavorites.clear()
            authenticatedMessages.clear()
            activatedAccountGeneration = nil
            guard accountLogin.state == .authenticated else { return }
            Task { await activateAuthenticatedAccount() }
        }
        .task {
            await accountLogin.restoreIfNeeded()
            await activateAuthenticatedAccount()
        }
        .fullScreenCover(isPresented: Binding(get: { accountLogin.officialLoginPresenter?.isPresented ?? false }, set: { if !$0 { accountLogin.officialLoginPresenter?.cancel() } })) {
            if let presenter = accountLogin.officialLoginPresenter { AccountOfficialLoginView(presenter: presenter) }
        }
    }

    /// 已验证的恢复会话不改变冷启动的首页推荐入口，并并发预取账户只读内容。
    /// 网络失败由各模型显示重试状态，绝不把会话误清为过期。
    private func activateAuthenticatedAccount() async {
        guard accountLogin.state == .authenticated else { return }
        let generation = accountLogin.sessionGeneration
        guard activatedAccountGeneration != generation else { return }
        activatedAccountGeneration = generation
        async let profile: Void = authenticatedProfile.loadIfNeeded(generation: generation)
        async let forums: Void = followedForums.loadIfNeeded(generation: generation)
        async let favorites: Void = authenticatedFavorites.loadIfNeeded(generation: generation)
        _ = await (profile, forums, favorites)
    }
}

private enum AppTab: Hashable {
    case home
    case following
    case messages
    case profile
}
