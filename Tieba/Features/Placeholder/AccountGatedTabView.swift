import SwiftUI

enum AccountGatedTab: CaseIterable {
    case following
    case messages
    case profile

    var title: String {
        switch self {
        case .following: "关注"
        case .messages: "消息"
        case .profile: "我的"
        }
    }

    var symbol: String {
        switch self {
        case .following: "star.slash"
        case .messages: "bell.slash"
        case .profile: "person.crop.circle.badge.questionmark"
        }
    }

    var message: String {
        switch self {
        case .following:
            "登录后可查看已关注贴吧的新帖。"
        case .messages:
            "登录后可查看回复、@、赞和系统通知。"
        case .profile:
            "登录后可管理关注吧、粉丝、会贴或个人内容、收藏和浏览记录。"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .following: "account-gate-following"
        case .messages: "account-gate-messages"
        case .profile: "account-gate-profile"
        }
    }
}

struct AccountGatedTabView: View {
    let tab: AccountGatedTab

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                tab.title,
                systemImage: tab.symbol,
                description: Text(tab.message)
            )
            .accessibilityIdentifier(tab.accessibilityIdentifier)
            .accessibilityLabel("\(tab.title)，需要登录")
            .navigationTitle(tab.title)
        }
    }
}
