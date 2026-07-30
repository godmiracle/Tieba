import SwiftUI

@MainActor
struct AppRootView: View {
    @State private var selection = AppTab.home
    @State private var library: LocalProfileLibraryModel
    @State private var accountLogin: AccountLoginModel
    private let hotFeedModel: HotFeedModel
    private let recommendedPostFeed: RecommendedPostFeedModel
    private let detailService: any TiebaReadOnlyServing

    init() {
        let library = LocalProfileLibraryModel()
        let detailService = URLSessionTiebaReadOnlyClient()
        self.init(
            hotFeedModel: HotFeedModel(),
            recommendedPostFeed: RecommendedPostFeedModel(),
            library: library,
            detailService: detailService,
            accountLogin: AccountLoginModel()
        )
    }

    init(
        hotFeedModel: HotFeedModel,
        recommendedPostFeed: RecommendedPostFeedModel,
        library: LocalProfileLibraryModel,
        detailService: any TiebaReadOnlyServing,
        accountLogin: AccountLoginModel
    ) {
        self.hotFeedModel = hotFeedModel
        self.recommendedPostFeed = recommendedPostFeed
        self.detailService = detailService
        _library = State(initialValue: library)
        _accountLogin = State(initialValue: accountLogin)
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("首页", systemImage: "house", value: .home) {
                HotFeedView(
                    model: hotFeedModel,
                    recommendedPostFeed: recommendedPostFeed,
                    library: library,
                    detailService: detailService
                )
                    .accessibilityIdentifier("tab-home")
            }

            Tab("关注", systemImage: "star", value: .following) {
                AccountGatedTabView(tab: .following, loginModel: accountLogin)
                    .accessibilityIdentifier("tab-following")
            }

            Tab("消息", systemImage: "bell", value: .messages) {
                AccountGatedTabView(tab: .messages, loginModel: accountLogin)
                    .accessibilityIdentifier("tab-messages")
            }

            Tab("我的", systemImage: "person", value: .profile) {
                ProfileLibraryView(library: library, detailService: detailService)
                    .accessibilityIdentifier("tab-profile")
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .task { await accountLogin.restoreIfNeeded() }
    }
}

private enum AppTab: Hashable {
    case home
    case following
    case messages
    case profile
}
