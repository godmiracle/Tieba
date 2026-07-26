import SwiftUI

struct AppRootView: View {
    @State private var selection = AppTab.explore

    var body: some View {
        TabView(selection: $selection) {
            Tab("关注", systemImage: "star", value: .following) {
                PlaceholderTabView(
                    title: "关注",
                    symbol: "star.slash",
                    message: "登录功能尚未加入，关注内容将在后续版本提供。"
                )
            }

            Tab("发现", systemImage: "safari", value: .explore) {
                HotFeedView()
            }

            Tab("消息", systemImage: "bell", value: .messages) {
                PlaceholderTabView(
                    title: "消息",
                    symbol: "bell.slash",
                    message: "消息功能需要登录，目前暂未开放。"
                )
            }

            Tab("我的", systemImage: "person", value: .profile) {
                PlaceholderTabView(
                    title: "我的",
                    symbol: "person.crop.circle.badge.questionmark",
                    message: "个人设置和浏览历史将在后续版本提供。"
                )
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

private enum AppTab: Hashable {
    case following
    case explore
    case messages
    case profile
}
