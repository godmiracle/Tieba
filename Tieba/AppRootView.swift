import SwiftUI

struct AppRootView: View {
    @State private var selection = AppTab.home
    private let home: HotFeedView

    init() {
        self.init(home: HotFeedView())
    }

    init(home: HotFeedView) {
        self.home = home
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
                AccountGatedTabView(tab: .profile)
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
