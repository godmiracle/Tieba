import SwiftUI
import Observation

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

@MainActor
struct AccountGatedTabView: View {
    @Environment(\.readingThemeStore) private var readingThemeStore
    let tab: AccountGatedTab
    let loginModel: AccountLoginModel
    @State private var showsLogoutConfirmation = false

    private var palette: ReadingThemePalette { readingThemeStore.theme.palette }

    var body: some View {
        @Bindable var loginModel = loginModel
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 40))
                    .foregroundStyle(palette.tertiaryText)
                Text(tab.title)
                    .font(.title2.bold())
                    .foregroundStyle(palette.primaryText)
                Text(tab.message)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                VStack(spacing: 6) {
                    Text(loginModel.state.title)
                        .font(.headline)
                    Text(loginModel.state.detail)
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                }
                if loginModel.state == .authenticated {
                    Text("已验证，功能即将开放")
                        .foregroundStyle(palette.secondaryText)
                        .accessibilityIdentifier("account-gate-authenticated")
                    Button("退出登录", role: .destructive) {
                        showsLogoutConfirmation = true
                    }
                    .accessibilityIdentifier("account-logout")
                } else if loginModel.state == .locked {
                    Button("解锁后重新检查") {
                        Task { await loginModel.restore() }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("account-restore")
                } else {
                    Button("使用官方页面登录") {
                        Task { await loginModel.startLogin() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(loginModel.state == .presenting || loginModel.state == .validating)
                    .accessibilityIdentifier("account-login")
                    .accessibilityHint("仅在官方登录配置已验证时打开专用官方页面")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.pageBackground.ignoresSafeArea())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(tab.accessibilityIdentifier)
            .accessibilityLabel("\(tab.title)，\(loginModel.state.title)")
            .accessibilityValue(loginModel.state.detail)
            .navigationTitle(tab.title)
            .navigationBarTitleDisplayMode(.inline)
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
    }
}
