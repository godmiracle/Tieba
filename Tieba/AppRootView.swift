import SwiftUI

@MainActor
struct AppRootView: View {
    @State private var selection = AppTab.home
    private let home: HotFeedView
    @State private var library: LocalProfileLibraryModel
    private let detailService: any TiebaReadOnlyServing

    init() {
        let library = LocalProfileLibraryModel()
        let detailService = URLSessionTiebaReadOnlyClient()
        self.init(home: HotFeedView(library: library, detailService: detailService), library: library, detailService: detailService)
    }

    init(home: HotFeedView, library: LocalProfileLibraryModel, detailService: any TiebaReadOnlyServing) {
        self.home = home
        self.detailService = detailService
        _library = State(initialValue: library)
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("首页", systemImage: "house", value: .home) {
                home
                    .accessibilityIdentifier("tab-home")
            }

            Tab("关注", systemImage: "star", value: .following) {
                AccountGatedTabView(tab: .following)
                    .accessibilityIdentifier("tab-following")
            }

            Tab("消息", systemImage: "bell", value: .messages) {
                AccountGatedTabView(tab: .messages)
                    .accessibilityIdentifier("tab-messages")
            }

            Tab("我的", systemImage: "person", value: .profile) {
                ProfileLibraryView(library: library, detailService: detailService)
                    .accessibilityIdentifier("tab-profile")
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

private enum AppTab: Hashable {
    case home
    case following
    case messages
    case profile
}
